import Foundation
import Observation

/// Il ruolo nell'app. Lo decide il server: qui serve solo a mostrare o no la gestione dei team.
public enum AppRole: String, Decodable, Equatable, Sendable {
    case grandmaster, apprendice

    /// Un ruolo che questa versione non conosce non dà nulla in più.
    public init(from decoder: any Decoder) throws {
        self = AppRole(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .apprendice
    }

    public var label: String {
        switch self {
        case .grandmaster: "Grandmaster"
        case .apprendice: "Apprendice"
        }
    }
}

/// Un team di cui si fa parte.
public struct TeamMembership: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Con chi è condiviso un mazzo: una cosa sola per volta.
public enum DeckAudience: Hashable, Sendable {
    case personal
    /// Tutti gli utenti: vale solo per i mazzi condivisi prima dei team, non si sceglie più.
    case everyone
    case team(String)

    public func label(among teams: [TeamMembership]) -> String {
        switch self {
        case .personal: "Nessuno"
        case .everyone: "Tutti"
        case .team(let id): teams.first { $0.id == id }?.name ?? "Altro team"
        }
    }

    /// Il nome di una scelta di *Condividi con*: chi smette di condividere deve sapere che agli altri il mazzo sparisce.
    public func label(choosing choice: DeckAudience, among teams: [TeamMembership]) -> String {
        choice == .personal && self != .personal ? "Nessuno (sparisce agli altri)" : choice.label(among: teams)
    }

    /// Le scelte di *Condividi con*; vuote se non c'è niente da scegliere. `self` è quella di adesso.
    public func choices(among teams: [TeamMembership]) -> [DeckAudience] {
        var choices = [DeckAudience.personal]
        choices += teams.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { .team($0.id) }
        // «Tutti», o un team da cui si è appena usciti: si vede com'è adesso, ma lasciato non si sceglie di nuovo.
        if !choices.contains(self) { choices.append(self) }
        return choices.count > 1 ? choices : []
    }
}

extension Deck {
    public var audience: DeckAudience {
        get { team.map { .team($0) } ?? (shared == true ? .everyone : .personal) }
        set {
            shared = newValue == .everyone ? true : nil
            if case .team(let id) = newValue { team = id } else { team = nil }
        }
    }

    public var isShared: Bool { audience != .personal }
}

/// Tutti i team e le persone, come li vede un Grandmaster.
public struct TeamsOverview: Decodable, Equatable, Sendable {
    public struct Person: Decodable, Hashable, Sendable, Identifiable {
        public var name: String
        public var role: AppRole
        public var id: String { name }
    }

    public struct Team: Decodable, Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var members: [String]

        /// Falso per l'ultimo membro rimasto: un team ne ha sempre almeno uno.
        public func canToggle(_ person: String) -> Bool { members != [person] }
    }

    public var people: [Person]
    public var teams: [Team]
}

public enum TeamsError: LocalizedError, Equatable {
    case server(String)

    public var errorDescription: String? {
        switch self { case .server(let message): message }
    }
}

public enum TeamChange: Equatable, Sendable {
    case create(name: String, people: [String])
    case rename(team: String, name: String)
    case add(team: String, person: String)
    case remove(team: String, person: String)
    case delete(team: String)

    var body: [String: Any] {
        switch self {
        case .create(let name, let people): ["action": "create", "name": name, "people": people]
        case .rename(let team, let name): ["action": "rename", "team": team, "name": name]
        case .add(let team, let person): ["action": "add", "team": team, "people": [person]]
        case .remove(let team, let person): ["action": "remove", "team": team, "people": [person]]
        case .delete(let team): ["action": "delete", "team": team]
        }
    }
}

/// Le richieste alla Lambda `TeamsAdmin`, che controlla il ruolo ogni volta e risponde con la situazione aggiornata.
public struct TeamsClient: Sendable {
    private let server: URL
    private let token: PSOClient.Token
    private let transport: DiscordClient.Transport

    public init(
        server: URL, token: @escaping PSOClient.Token, transport: @escaping DiscordClient.Transport = DiscordClient.network
    ) {
        self.server = server
        self.token = token
        self.transport = transport
    }

    public func overview() async throws -> TeamsOverview { try await send(nil) }
    public func apply(_ change: TeamChange) async throws -> TeamsOverview {
        try await send(JSONSerialization.data(withJSONObject: change.body, options: .sortedKeys))
    }

    private func send(_ body: Data?) async throws -> TeamsOverview {
        // Il token Discord non viaggia mai in chiaro.
        guard server.scheme == "https" else { throw TeamsError.server("Indirizzo del server dei team non valido.") }
        for renew in [false, true] {
            var request = URLRequest(url: server)
            request.httpMethod = body == nil ? "GET" : "POST"
            request.timeoutInterval = 20
            request.httpBody = body
            request.setValue("Bearer \(try await token(renew))", forHTTPHeaderField: "Authorization")
            if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            let (data, status) = try await transport(request)
            switch status {
            case 200: return try JSONDecoder().decode(TeamsOverview.self, from: data)
            // Il token può essere stato revocato prima della scadenza: si rinnova una volta.
            case 401: continue
            default:
                let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String
                throw TeamsError.server(message ?? "Il server dei team non risponde (HTTP \(status)).")
            }
        }
        throw DiscordError.loginAgain
    }
}

/// Lo stato della schermata dei team: una modifica alla volta, e dopo ognuna vale ciò che risponde il server.
@MainActor @Observable
public final class TeamsEditor {
    public private(set) var overview: TeamsOverview?
    public private(set) var isWorking = false
    public private(set) var error: String?
    /// È riuscita almeno una modifica.
    public private(set) var hasChanged = false

    @ObservationIgnored private let client: TeamsClient

    public init(client: TeamsClient) { self.client = client }

    public func load() async { await run { try await $0.overview() } }

    /// Vero se la modifica è riuscita.
    @discardableResult
    public func apply(_ change: TeamChange) async -> Bool {
        let done = await run { try await $0.apply(change) }
        if done { hasChanged = true }
        return done
    }

    @discardableResult
    private func run(_ request: (TeamsClient) async throws -> TeamsOverview) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            overview = try await request(client)
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
