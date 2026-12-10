import Foundation
import Testing
@testable import DeckCore

private let config = DiscordConfig(applicationID: "42", broker: URL(string: "https://broker.test/")!)
private let start = Date(timeIntervalSince1970: 1_900_000_000)

/// Discord e la Lambda finti: le risposte si consumano in ordine, per indirizzo.
private actor Server {
    private var tokenReplies: [(Int, String)]
    private var leaseReplies: [(Int, String)]
    private(set) var tokenBodies: [String] = []
    private(set) var leaseTokens: [String] = []

    init(token: [(Int, String)] = [], lease: [(Int, String)] = []) {
        tokenReplies = token
        leaseReplies = lease
    }

    func reply(_ request: URLRequest) -> (Data, Int) {
        let next: (Int, String)
        if request.url?.host() == "discord.com" {
            tokenBodies.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            next = tokenReplies.isEmpty ? (500, "{}") : tokenReplies.removeFirst()
        } else {
            leaseTokens.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
            next = leaseReplies.isEmpty ? (500, "{}") : leaseReplies.removeFirst()
        }
        return (Data(next.1.utf8), next.0)
    }

    nonisolated var client: DiscordClient {
        DiscordClient(config: config) { await self.reply($0) }
    }
}

private final class Saved: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [DiscordSession] = []
    var all: [DiscordSession] { lock.withLock { sessions } }
    func add(_ session: DiscordSession) { lock.withLock { sessions.append(session) } }
}

private func tokens(_ access: String, _ refresh: String) -> (Int, String) {
    (200, #"{"access_token":"\#(access)","refresh_token":"\#(refresh)","expires_in":604800,"token_type":"Bearer"}"#)
}

private func lease(_ key: String, expiresIn seconds: TimeInterval = 3600) -> (Int, String) {
    let date = start.addingTimeInterval(seconds).formatted(.iso8601)
    return (200, """
        {"user":"deckbuilder-a","accessKeyID":"\(key)","secretAccessKey":"s","sessionToken":"t","expiration":"\(date)"}
        """)
}

private func session(expiresIn seconds: TimeInterval = 600_000) -> DiscordSession {
    DiscordSession(accessToken: "access", refreshToken: "refresh", expiresAt: start.addingTimeInterval(seconds))
}

private func account(_ server: Server, _ saved: Saved, _ session: DiscordSession) -> CloudAccount {
    CloudAccount(session: session, client: server.client, now: { start }, save: { saved.add($0) })
}

// MARK: Autorizzazione

@Test func theAuthorizationUrlAsksOnlyForTheIdentityWithPkce() throws {
    let attempt = DiscordAuthorization(config: config, state: "stato", verifier: "verificatore")
    let items = try #require(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?.queryItems)
    let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    #expect(query["client_id"] == "42")
    #expect(query["redirect_uri"] == "discord-42:/authorize/callback")
    #expect(query["scope"] == "identify")
    #expect(query["state"] == "stato")
    #expect(query["code_challenge_method"] == "S256")
    #expect(query["code_challenge"] == DiscordAuthorization.challenge(for: "verificatore"))
}

@Test func theChallengeMatchesTheExampleOfTheStandard() {
    // RFC 7636, appendice B.
    #expect(DiscordAuthorization.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}

@Test func everyAttemptHasItsOwnStateAndVerifier() {
    let first = DiscordAuthorization(config: config)
    let second = DiscordAuthorization(config: config)
    #expect(first.state != second.state)
    #expect(first.verifier != second.verifier)
    #expect(first.verifier.count >= 43)
}

@Test func onlyTheAnswerToThisAttemptGivesACode() throws {
    let attempt = DiscordAuthorization(config: config, state: "stato", verifier: "v")
    func callback(_ query: String) -> URL { URL(string: "discord-42:/authorize/callback?\(query)")! }
    #expect(try attempt.code(from: callback("code=abc&state=stato")) == "abc")
    #expect(throws: DiscordError.self) { try attempt.code(from: callback("code=abc&state=altro")) }
    #expect(throws: DiscordError.self) { try attempt.code(from: callback("code=abc")) }
    #expect(throws: DiscordError.self) { try attempt.code(from: callback("state=stato")) }
    #expect(throws: DiscordError.cancelled("autorizzazione negata")) {
        try attempt.code(from: callback("error=access_denied&state=stato"))
    }
}

@Test func signingInExchangesTheCodeWithoutAnySecret() async throws {
    let server = Server(token: [tokens("a1", "r1")])
    let attempt = DiscordAuthorization(config: config, state: "stato", verifier: "v")
    let callback = URL(string: "discord-42:/authorize/callback?code=abc&state=stato")!
    let result = try await server.client.signIn(attempt, callback: callback)
    #expect(result.accessToken == "a1")
    #expect(result.refreshToken == "r1")
    let body = await server.tokenBodies.first ?? ""
    #expect(body.contains("grant_type=authorization_code"))
    #expect(body.contains("code_verifier=v"))
    #expect(body.contains("redirect_uri=discord-42%3A%2Fauthorize%2Fcallback"))
    #expect(!body.contains("client_secret"))
}

// MARK: Credenziali

@Test func credentialsAreReusedUntilTheyAreAboutToExpire() async throws {
    let server = Server(lease: [lease("K1")])
    let saved = Saved()
    let account = account(server, saved, session())
    let first = try await account.lease()
    let second = try await account.lease()
    #expect(first == second)
    #expect(first.user == "deckbuilder-a")
    #expect(first.credentials.sessionToken == "t")
    #expect(await server.leaseTokens == ["Bearer access"])
    #expect(saved.all.isEmpty)
}

@Test func expiringCredentialsAreAskedAgain() async throws {
    let server = Server(lease: [lease("K1", expiresIn: 60), lease("K2")])
    let account = account(server, Saved(), session())
    _ = try await account.lease()
    let renewed = try await account.lease()
    #expect(renewed.accessKeyID == "K2")
}

@Test func anExpiringDiscordSessionIsRefreshedAndSaved() async throws {
    let server = Server(token: [tokens("a2", "r2")], lease: [lease("K1")])
    let saved = Saved()
    _ = try await account(server, saved, session(expiresIn: 60)).lease()
    #expect(saved.all.map(\.refreshToken) == ["r2"])
    #expect(await server.leaseTokens == ["Bearer a2"])
}

@Test func aRevokedAccessTokenIsRefreshedOnce() async throws {
    let server = Server(token: [tokens("a2", "r2")], lease: [(401, "{}"), lease("K1")])
    let result = try await account(server, Saved(), session()).lease()
    #expect(result.accessKeyID == "K1")
    #expect(await server.leaseTokens == ["Bearer access", "Bearer a2"])
}

@Test func aDeadSessionAsksToSignInAgain() async {
    let server = Server(token: [(400, #"{"error":"invalid_grant"}"#)])
    let account = account(server, Saved(), session(expiresIn: 0))
    await #expect(throws: DiscordError.loginAgain) { try await account.lease() }
}

@Test func simultaneousRequestsShareOneRefresh() async throws {
    let server = Server(token: [tokens("a2", "r2")], lease: [lease("K1")])
    let account = account(server, Saved(), session(expiresIn: 0))
    async let first = account.lease()
    async let second = account.lease()
    let results = try await [first, second]
    #expect(results[0] == results[1])
    #expect(await server.tokenBodies.count == 1)
}

@Test func theBrokerRefusalIsReportedWithItsMessage() async {
    let server = Server(lease: [(403, #"{"message":"Non sei in elenco."}"#), (502, "")])
    await #expect(throws: DiscordError.notAllowed("Non sei in elenco.")) {
        try await server.client.lease(for: session())
    }
    await #expect(throws: DiscordError.server("Il servizio di accesso non risponde (HTTP 502).")) {
        try await server.client.lease(for: session())
    }
}

@Test func withoutABrokerNothingIsRequested() async {
    let client = DiscordClient(config: DiscordConfig(applicationID: "42", broker: nil)) { _ in
        Issue.record("nessuna richiesta attesa")
        return (Data(), 500)
    }
    await #expect(throws: DiscordError.notConfigured) { try await client.lease(for: session()) }
}
