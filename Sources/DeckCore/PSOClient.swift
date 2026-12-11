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

    /// La pagina di PSO su cui autorizzare l'app.
    public func authorizationURL() async throws -> URL {
        struct Response: Decodable { var url: URL }
        return try await send("POST", "link", as: Response.self).url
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
        _ = try await data("DELETE", "accounts/\(account)")
    }

    // MARK: Mazzi

    public func decks(of account: String) async throws -> [PSODeck] {
        try await send("GET", "accounts/\(account)/decks", as: PSODeckList.self).decks
    }

    public func deck(_ id: String, of account: String) async throws -> PSODeck {
        try await send("GET", "accounts/\(account)/decks/\(id)", as: PSODeck.self)
    }

    public func create(_ deck: PSODeckBody, for account: String) async throws -> PSODeck {
        try await send("POST", "accounts/\(account)/decks", body: JSONEncoder().encode(deck), as: PSODeck.self)
    }

    public func replace(
        _ id: String, of account: String, with deck: PSODeckBody, revision: String
    ) async throws -> PSODeck {
        try await send(
            "PUT", "accounts/\(account)/decks/\(id)", body: JSONEncoder().encode(deck), revision: revision,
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
            var request = URLRequest(url: server.appending(path: path))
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
