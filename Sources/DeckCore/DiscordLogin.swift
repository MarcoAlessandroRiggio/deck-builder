import CryptoKit
import Foundation

/// Accesso con Discord. L'app è un client pubblico (OAuth2 con PKCE, nessun segreto): ottiene un token Discord e
/// lo scambia con la Lambda di `deck-builder-infra` per credenziali AWS temporanee, limitate ai propri mazzi.
public struct DiscordConfig: Sendable {
    public var applicationID: String
    /// Indirizzo della Lambda (output `BrokerUrl` dello stack); nil finché non è configurato.
    public var broker: URL?

    public init(applicationID: String, broker: URL?) {
        self.applicationID = applicationID
        self.broker = broker
    }

    public static let standard = DiscordConfig(
        applicationID: "1580580273588797532",
        broker: URL(string: "https://6dxtyhhcjqoplfrxdopoxysi6a0hmjrq.lambda-url.eu-central-1.on.aws/"))

    /// Lo schema con cui il browser torna nell'app. Il redirect va registrato nell'applicazione Discord.
    public var callbackScheme: String { "discord-\(applicationID)" }
    public var redirectURI: String { "\(callbackScheme):/authorize/callback" }
}

public enum DiscordError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case cancelled(String)
    case loginAgain
    case notAllowed(String)
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "L’accesso con Discord non è ancora configurato in questa versione."
        case .cancelled(let reason): "Accesso non completato: \(reason)."
        case .loginAgain: "L’accesso Discord è scaduto: accedi di nuovo."
        case .notAllowed(let message): message
        case .server(let message): message
        }
    }
}

/// Un tentativo di accesso: l'indirizzo da aprire nel browser e come leggere la risposta.
public struct DiscordAuthorization: Sendable {
    public let url: URL
    let state: String
    let verifier: String

    public init(config: DiscordConfig = .standard) {
        self.init(config: config, state: Self.random(), verifier: Self.random())
    }

    init(config: DiscordConfig, state: String, verifier: String) {
        self.state = state
        self.verifier = verifier
        var components = URLComponents(string: "https://discord.com/oauth2/authorize")!
        components.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: config.applicationID),
            .init(name: "redirect_uri", value: config.redirectURI),
            .init(name: "scope", value: "identify"),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
        ]
        url = components.url!
    }

    /// Il codice contenuto nell'indirizzo di ritorno, solo se risponde a questo tentativo.
    public func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw DiscordError.cancelled("risposta non riconosciuta") }
        if let error = value("error") {
            throw DiscordError.cancelled(error == "access_denied" ? "autorizzazione negata" : error)
        }
        guard let code = value("code"), !code.isEmpty else { throw DiscordError.cancelled("manca il codice") }
        return code
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// I token Discord di un dispositivo: vanno solo nel Portachiavi.
public struct DiscordSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

/// Le credenziali temporanee restituite dalla Lambda.
public struct CloudLease: Decodable, Equatable, Sendable {
    public var user: String
    public var accessKeyID: String
    public var secretAccessKey: String
    public var sessionToken: String
    public var expiration: Date
    /// Dove ascoltare gli avvisi in tempo reale; nil se il server li ha spenti.
    public var events: LiveEndpoint?
    /// Il ruolo di chi accede e i team di cui fa parte; nil da un server che non li conosce ancora.
    public var role: AppRole?
    public var teams: [TeamMembership]?
    /// Dove gestire i team: il server lo dà solo a un Grandmaster.
    public var teamsAdmin: URL?

    public var credentials: AWSCredentials {
        AWSCredentials(accessKeyID: accessKeyID, secretAccessKey: secretAccessKey, sessionToken: sessionToken)
    }
}

/// Le richieste a Discord e alla Lambda. `transport` si sostituisce nei test.
public struct DiscordClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public var config: DiscordConfig
    private let transport: Transport

    public init(config: DiscordConfig = .standard, transport: @escaping Transport = DiscordClient.network) {
        self.config = config
        self.transport = transport
    }

    public static let network: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public func signIn(_ authorization: DiscordAuthorization, callback: URL) async throws -> DiscordSession {
        try await token([
            "grant_type": "authorization_code",
            "code": authorization.code(from: callback),
            "redirect_uri": config.redirectURI,
            "code_verifier": authorization.verifier,
        ])
    }

    /// Discord cambia anche il token di rinnovo: la sessione restituita va salvata.
    public func refresh(_ session: DiscordSession) async throws -> DiscordSession {
        try await token(["grant_type": "refresh_token", "refresh_token": session.refreshToken])
    }

    public func lease(for session: DiscordSession) async throws -> CloudLease {
        guard let broker = config.broker else { throw DiscordError.notConfigured }
        var request = URLRequest(url: broker)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await transport(request)
        let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String
        switch status {
        case 200:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CloudLease.self, from: data)
        case 401: throw DiscordError.loginAgain
        case 403: throw DiscordError.notAllowed(message ?? "Questo account Discord non è abilitato.")
        default: throw DiscordError.server(message ?? "Il servizio di accesso non risponde (HTTP \(status)).")
        }
    }

    private func token(_ fields: [String: String]) async throws -> DiscordSession {
        var request = URLRequest(url: URL(string: "https://discord.com/api/oauth2/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields.merging(["client_id": config.applicationID]) { first, _ in first }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
        request.httpBody = Data(body.joined(separator: "&").utf8)

        let (data, status) = try await transport(request)
        struct Response: Decodable {
            var access_token: String
            var refresh_token: String
            var expires_in: Double
        }
        guard status == 200 else {
            let error = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
            if error == "invalid_grant" { throw DiscordError.loginAgain }
            throw DiscordError.server("Discord ha rifiutato la richiesta (\(error ?? "HTTP \(status)")).")
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return DiscordSession(
            accessToken: response.access_token, refreshToken: response.refresh_token,
            expiresAt: .now.addingTimeInterval(response.expires_in))
    }
}

/// L'account collegato: dà credenziali valide, rinnovando da solo token Discord e credenziali quando stanno per
/// scadere. Le richieste contemporanee aspettano lo stesso rinnovo (un token di rinnovo si usa una volta sola).
public actor CloudAccount {
    private let client: DiscordClient
    private let save: @Sendable (DiscordSession) throws -> Void
    private let now: @Sendable () -> Date
    private var session: DiscordSession
    private var current: CloudLease?
    private var pending: Task<CloudLease, Error>?
    private var refreshing: Task<Void, Error>?

    public init(
        session: DiscordSession, client: DiscordClient = DiscordClient(),
        now: @escaping @Sendable () -> Date = { .now },
        save: @escaping @Sendable (DiscordSession) throws -> Void
    ) {
        self.session = session
        self.client = client
        self.now = now
        self.save = save
    }

    /// Le prossime credenziali si chiedono di nuovo al server, per esempio perché sono cambiati i team.
    public func forgetLease() { current = nil }

    public func lease() async throws -> CloudLease {
        if let current, current.expiration > now().addingTimeInterval(5 * 60) { return current }
        if let pending { return try await pending.value }
        let task = Task { try await renew() }
        pending = task
        defer { pending = nil }
        return try await task.value
    }

    /// Il token Discord, per i servizi che controllano chi sei (PSO). Con `renew` ne chiede uno nuovo.
    public func accessToken(renew: Bool = false) async throws -> String {
        if renew || session.expiresAt <= now().addingTimeInterval(60) { try await refreshSession() }
        return session.accessToken
    }

    private func renew() async throws -> CloudLease {
        var refreshed = false
        if session.expiresAt <= now().addingTimeInterval(60 * 60) {
            try await refreshSession()
            refreshed = true
        }
        do {
            current = try await client.lease(for: session)
        } catch DiscordError.loginAgain where !refreshed {
            // Il token può essere stato revocato prima della scadenza: si prova a rinnovarlo una volta.
            try await refreshSession()
            current = try await client.lease(for: session)
        }
        return current!
    }

    /// Uno alla volta: il token di rinnovo si usa una volta sola.
    private func refreshSession() async throws {
        if let refreshing { return try await refreshing.value }
        let task = Task {
            session = try await client.refresh(session)
            try save(session)
        }
        refreshing = task
        defer { refreshing = nil }
        try await task.value
    }
}
