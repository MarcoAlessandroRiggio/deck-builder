import Foundation

// Le richieste al nostro server (la Lambda di `deck-builder-infra`), che le inoltra alla Deck API di PSO.
// Client secret e token di PSO restano sul server: da qui parte solo il token Discord dell'accesso.

public struct PSOConfig: Sendable {
    /// Indirizzo della Lambda (output `PsoUrl` dello stack); nil se non è configurata.
    public var server: URL?

    public init(server: URL?) {
        self.server = server
    }

    public static let standard = PSOConfig(
        server: URL(string: "https://rhigygktm5sbe3dsmcrvwvfigi0puxna.lambda-url.eu-central-1.on.aws/"))
    /// Lo schema con cui il browser torna nell'app dopo il collegamento.
    public static let callbackScheme = "deckbuilder-pso"
}

public struct PSOAccount: Decodable, Hashable, Sendable, Identifiable {
    /// L'ID Discord con cui si accede a PSO.
    public var id: String
    public var name: String
}

public struct PSOClient: Sendable {
    /// Il token Discord; con `true` va rinnovato perché il server lo ha rifiutato.
    public typealias Token = @Sendable (Bool) async throws -> String

    private let server: URL
    private let token: Token
    private let transport: DiscordClient.Transport

    public init(server: URL, token: @escaping Token, transport: @escaping DiscordClient.Transport = DiscordClient.network) {
        self.server = server
        self.token = token
        self.transport = transport
    }

    // MARK: Account

    /// Il sito di PSO: la pagina di autorizzazione dev'essere qui, in https.
    /// Il secondo è il dominio di prima: si accetta finché server e app non sono tutti aggiornati.
    static let hosts = ["playsorcery.online", "playsorceryonline.com"]

    /// La pagina di PSO su cui autorizzare l'app. Un indirizzo che non sia di PSO (server compromesso o
    /// risposta sbagliata) non si apre nel browser.
    public func authorizationURL() async throws -> URL {
        struct Response: Decodable { var url: URL }
        let url = try await send("POST", "link", as: Response.self).url
        guard Self.isAuthorizationPage(url) else {
            throw PSOError.server("Il server ha indicato una pagina che non è di PSO: collegamento annullato.")
        }
        return url
    }

    static func isAuthorizationPage(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return Self.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Un identificativo preso da una risposta o da un mazzo scaricato diventa un segmento dell'indirizzo:
    /// niente `/`, `..` o altro che porti a un'altra richiesta.
    static func segment(_ id: String) throws -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        guard !id.isEmpty, id != ".", id != "..", id.count <= 128,
            let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed)
        else { throw PSOError.server("Identificativo PSO non valido.") }
        return encoded
    }

    /// Completa il collegamento con l'indirizzo a cui è tornato il browser aperto su `authorization`.
    public func completeLink(callback: URL, authorization: URL) async throws -> PSOAccount {
        func value(_ name: String, _ url: URL) -> String? {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }
        if value("error", callback) != nil { throw PSOError.server("Collegamento non autorizzato su PSO.") }
        guard let code = value("code", callback), let state = value("state", callback),
            state == value("state", authorization)
        else { throw PSOError.server("Risposta di PSO non riconosciuta: riprova.") }
        let body = try JSONEncoder().encode(["code": code, "state": state])
        return try await send("POST", "accounts", body: body, as: PSOAccount.self)
    }

    public func accounts() async throws -> [PSOAccount] {
        struct Response: Decodable { var accounts: [PSOAccount] }
        return try await send("GET", "accounts", as: Response.self).accounts
    }

    public func unlink(_ account: String) async throws {
        _ = try await data("DELETE", "accounts/\(Self.segment(account))")
    }

    // MARK: Mazzi

    public func decks(of account: String) async throws -> [PSODeck] {
        try await send("GET", "accounts/\(Self.segment(account))/decks", as: PSODeckList.self).decks
    }

    public func deck(_ id: String, of account: String) async throws -> PSODeck {
        try await send("GET", "accounts/\(Self.segment(account))/decks/\(Self.segment(id))", as: PSODeck.self)
    }

    public func create(_ deck: PSODeckBody, for account: String) async throws -> PSODeck {
        try await send(
            "POST", "accounts/\(Self.segment(account))/decks", body: JSONEncoder().encode(deck), as: PSODeck.self)
    }

    public func replace(
        _ id: String, of account: String, with deck: PSODeckBody, revision: String
    ) async throws -> PSODeck {
        try await send(
            "PUT", "accounts/\(Self.segment(account))/decks/\(Self.segment(id))", body: JSONEncoder().encode(deck), revision: revision,
            as: PSODeck.self)
    }

    // MARK: Richieste

    private func send<T: Decodable>(
        _ method: String, _ path: String, body: Data? = nil, revision: String? = nil, as type: T.Type
    ) async throws -> T {
        try JSONDecoder().decode(type, from: await data(method, path, body: body, revision: revision))
    }

    private func data(_ method: String, _ path: String, body: Data? = nil, revision: String? = nil) async throws -> Data {
        var renew = false
        while true {
            guard var components = URLComponents(url: server, resolvingAgainstBaseURL: false) else {
                throw PSOError.server("Indirizzo del server PSO non valido.")
            }
            // `path` ha già i segmenti codificati da `segment`.
            var base = components.percentEncodedPath
            while base.hasSuffix("/") { base.removeLast() }
            components.percentEncodedPath = base + "/" + path
            guard let url = components.url else { throw PSOError.server("Indirizzo del server PSO non valido.") }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.timeoutInterval = 30
            request.httpBody = body
            request.setValue("Bearer \(try await token(renew))", forHTTPHeaderField: "Authorization")
            if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            if let revision { request.setValue("\"\(revision)\"", forHTTPHeaderField: "If-Match") }

            let (data, status) = try await transport(request)
            if (200..<300).contains(status) { return data }
            let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let code = answer?["error"] as? String
            let message = answer?["message"] as? String
            switch status {
            case 401 where code == "relink": throw PSOError.relink
            case 401:
                // Il token Discord può essere stato revocato prima della scadenza: si rinnova una volta.
                if renew { throw DiscordError.loginAgain }
                renew = true
            case 404: throw PSOError.notFound
            case 409: throw PSOError.conflict
            case 429: throw PSOError.server("Troppe richieste a PSO: riprova fra un po’.")
            default: throw PSOError.server(message ?? "PSO non risponde (HTTP \(status)).")
            }
        }
    }
}

// MARK: Caricamento

/// Com'è andato un caricamento.
public enum PSOPush: Equatable, Sendable {
    case done(PSOLink)
    /// Su PSO è cambiato: bisogna scegliere quale versione vale.
    case needsChoice
    /// Su PSO non c'è più.
    case missing
}

extension PSOClient {
    /// Crea il mazzo sull'account, collegato o no.
    public func upload(_ deck: Deck, to account: String, catalog: CardCatalog) async throws -> PSOLink {
        let saved = try await create(PSOSync.body(for: deck, current: nil, catalog: catalog), for: account)
        return .synced(with: saved, deck: deck, catalog: catalog)
    }

    /// Porta su PSO il mazzo. Senza `overwrite` non sovrascrive ciò che là è cambiato.
    public func push(
        _ deck: Deck, to account: String, overwrite: Bool = false, catalog: CardCatalog
    ) async throws -> PSOPush {
        guard let link = deck.pso?[account] else {
            return .done(try await upload(deck, to: account, catalog: catalog))
        }
        let current: PSODeck
        do { current = try await self.deck(link.deckID, of: account) } catch PSOError.notFound { return .missing }
        guard current.isWritable else { throw PSOError.server("Su PSO questo mazzo non è modificabile.") }
        if !overwrite, current.revision != link.revision {
            return PSOSync.matches(current, deck, catalog: catalog)
                ? .done(.synced(with: current, deck: deck, catalog: catalog))
                : .needsChoice
        }
        do {
            let body = try PSOSync.body(for: deck, current: current, catalog: catalog)
            let saved = try await replace(current.id, of: account, with: body, revision: current.revision)
            return .done(.synced(with: saved, deck: deck, catalog: catalog))
        } catch PSOError.conflict {
            return .needsChoice
        }
    }
}
