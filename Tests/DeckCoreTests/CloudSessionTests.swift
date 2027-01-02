import Foundation
import Testing

@testable import DeckCore

private final class Store: DiscordSessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: DiscordSession?
    private var broken = false
    init(_ session: DiscordSession? = nil) { self.session = session }
    /// Il Portachiavi rifiuta di scrivere.
    func fail() { lock.withLock { broken = true } }
    func load() -> DiscordSession? { lock.withLock { session } }
    func save(_ new: DiscordSession) throws {
        try lock.withLock {
            if broken { throw CocoaError(.fileWriteNoPermission) }
            session = new
        }
    }
    func delete() { lock.withLock { session = nil } }
}

/// Discord, la Lambda e la tabella finti. Il token di accesso è il nome dell'utente; un rinnovo lo lascia uguale e
/// cambia quello di rinnovo in `nuovo`.
private actor Cloud {
    private(set) var items: [String: [String: [String: String]]] = [:]
    private(set) var requests = 0
    private var refusing: Set<String> = []
    private var grandmaster: String?
    private var held: String?
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func refuse(_ user: String) { refusing.insert(user) }
    func promote(_ user: String) { grandmaster = user }
    /// Da ora le richieste il cui corpo contiene `text` aspettano `release`.
    func hold(_ text: String) { held = text }
    func release() {
        held = nil
        waiting.forEach { $0.resume() }
        waiting = []
    }
    /// Aspetta che una richiesta sia ferma.
    func reached() async { while waiting.isEmpty { await Task.yield() } }

    func names(_ partition: String) -> [String] {
        items.values.filter { $0["pk"]?["S"] == partition }.compactMap { $0["body"]?["S"] }
            .compactMap { try? JSONDecoder().decode(Deck.self, from: Data($0.utf8)).name }.sorted()
    }

    func put(_ deck: Deck, for user: String) throws {
        let item = try RemoteDeck(deck: deck, partition: RemoteDeck.partition(user: user))
        items["\(item.partition)|\(item.id)"] = try JSONDecoder().decode(
            [String: [String: String]].self, from: JSONEncoder().encode(item.attributes))
    }

    func answer(_ request: URLRequest) async throws -> (Data, Int) {
        requests += 1
        let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        if let held, text.contains(held) { await withCheckedContinuation { waiting.append($0) } }
        switch request.url?.host() {
        case "discord.com":
            let code = text.split(separator: "&").first { $0.hasPrefix("code=") }?.dropFirst(5)
            let user = code.map(String.init) ?? "ada"
            let json = #"{"access_token":"\#(user)","refresh_token":"\#(code == nil ? "nuovo" : "r")","expires_in":604800}"#
            return (Data(json.utf8), 200)
        case "broker.test":
            let user = String(request.value(forHTTPHeaderField: "Authorization")!.dropFirst("Bearer ".count))
            if refusing.contains(user) { return (Data(#"{"message":"Non sei in elenco."}"#.utf8), 403) }
            let roles = user == grandmaster
                ? #","role":"grandmaster","teams":[{"id":"r","name":"Rossi"}],"teamsAdmin":"https://admin.test/""#
                : #","role":"apprendice","teams":[]"#
            let json = #"{"user":"\#(user)","accessKeyID":"k","secretAccessKey":"s","sessionToken":"t","expiration":"2099-01-01T00:00:00Z"\#(roles)}"#
            return (Data(json.utf8), 200)
        default:
            let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
            if let item = body["Item"] as? [String: [String: String]] {
                items["\(item["pk"]!["S"]!)|\(item["sk"]!["S"]!)"] = item
                return (Data("{}".utf8), 200)
            }
            let values = try #require(body["ExpressionAttributeValues"] as? [String: [String: String]])
            let page = items.values.filter { $0["pk"]?["S"] == values[":pk"]?["S"] }
            return (try JSONSerialization.data(withJSONObject: ["Items": Array(page)]), 200)
        }
    }
}

private func saved(_ user: String, expiresIn seconds: TimeInterval = 600_000) -> DiscordSession {
    DiscordSession(accessToken: user, refreshToken: "r", expiresAt: .now + seconds)
}

@MainActor
private struct Device {
    let cloud = Cloud()
    let store: Store
    let library: DeckLibrary
    let defaults: UserDefaults
    let session: CloudSession

    /// `user`: chi è già collegato, e a cui appartengono i mazzi.
    /// `delay`: quanto aspetta una modifica prima di sincronizzarsi da sola.
    init(
        user: String? = nil, session stored: DiscordSession? = nil, decks: [String] = [], isEnabled: Bool = true,
        delay: Duration = .milliseconds(20)
    ) {
        let id = UUID().uuidString
        store = Store(stored ?? user.map { saved($0) })
        library = DeckLibrary(folder: FileManager.default.temporaryDirectory.appending(path: id))
        defaults = UserDefaults(suiteName: "test-\(id)")!
        if let user {
            library.adoptOwner(user)
            defaults.set(user, forKey: "cloudUser")
            defaults.set(true, forKey: "cloudDiscord")
        }
        for name in decks { library.insert(Deck(name: name)) }
        session = CloudSession(
            library: library, store: store, isEnabled: isEnabled, defaults: defaults,
            client: DiscordClient(config: .init(applicationID: "42", broker: URL(string: "https://broker.test/")!)) {
                [cloud] in try await cloud.answer($0)
            },
            table: { [cloud] credentials in
                var table = DeckTable(credentials: credentials)
                table.transport = { try await cloud.answer($0) }
                return table
            }, delay: delay)
    }

    func signIn(_ user: String) async throws {
        let attempt = DiscordAuthorization(config: .init(applicationID: "42", broker: nil), state: "s", verifier: "v")
        try await session.signIn(attempt, callback: URL(string: "discord-42:/authorize/callback?code=\(user)&state=s")!)
    }

    func clean() { defaults.dictionaryRepresentation().keys.forEach { defaults.removeObject(forKey: $0) } }
}

@MainActor @Suite struct CloudSessionTests {
    // MARK: Accesso

    @Test func signingInSavesTheSessionAndSyncs() async throws {
        let device = Device(decks: ["Fuoco"])
        defer { device.clean() }
        try await device.signIn("ada")
        #expect(device.session.user == "ada" && device.session.usesDiscord)
        #expect(device.session.lastSync != nil && device.session.error == nil && !device.session.isSyncing)
        #expect(device.store.load()?.accessToken == "ada")
        #expect(device.library.syncOwner == "ada")
        #expect(await device.cloud.names("USER#ada") == ["Fuoco"])
        // Al riavvio si riparte da qui.
        let again = CloudSession(library: device.library, store: device.store, isEnabled: true, defaults: device.defaults)
        #expect(again.user == "ada" && again.usesDiscord)
    }

    @Test func onlyAGrandmasterLearnsWhereTeamsAreManaged() async throws {
        let device = Device()
        defer { device.clean() }
        await device.cloud.promote("ada")
        try await device.signIn("ada")
        #expect(device.session.role == .grandmaster && device.session.teamsAdmin?.host() == "admin.test")
        #expect(device.session.teams == [TeamMembership(id: "r", name: "Rossi")])
        // I nomi dei team servono anche senza connessione.
        let again = CloudSession(library: device.library, store: device.store, isEnabled: true, defaults: device.defaults)
        #expect(again.teams.map(\.name) == ["Rossi"])
        // Cambiando utente il ruolo di prima non resta.
        try await device.signIn("bea")
        #expect(device.session.role == .apprendice && device.session.teamsAdmin == nil && device.session.teams.isEmpty)
        device.session.disconnect()
        #expect(device.session.role == nil)
    }

    @Test func changedTeamsAreReadAgainWithoutWaiting() async throws {
        let device = Device()
        defer { device.clean() }
        try await device.signIn("ada")
        #expect(device.session.teams.isEmpty)
        await device.cloud.promote("ada")
        await device.session.sync()
        #expect(device.session.teams.isEmpty, "le credenziali di prima valgono ancora")
        await device.session.refreshTeams()
        #expect(device.session.teams.map(\.id) == ["r"])
    }

    @Test func aRefusedSignInLeavesThePreviousOne() async throws {
        let device = Device(user: "ada", decks: ["Fuoco"])
        defer { device.clean() }
        await device.cloud.refuse("bea")
        await #expect(throws: DiscordError.notAllowed("Non sei in elenco.")) { try await device.signIn("bea") }
        #expect(device.session.user == "ada" && device.session.accountSwitch == nil)
        #expect(device.store.load()?.accessToken == "ada")
        await device.session.sync()
        #expect(await device.cloud.names("USER#ada") == ["Fuoco"])
    }

    @Test func aKeychainThatRefusesTheSessionLeavesThePreviousOne() async throws {
        let device = Device(user: "ada")
        defer { device.clean() }
        device.store.fail()
        await #expect(throws: CocoaError.self) { try await device.signIn("bea") }
        #expect(device.session.user == "ada" && device.store.load()?.accessToken == "ada")
    }

    @Test func signingInAgainAsTheSameUserAsksNothing() async throws {
        let device = Device(user: "ada", decks: ["Fuoco"])
        defer { device.clean() }
        try await device.signIn("ada")
        #expect(device.session.accountSwitch == nil && device.session.lastSync != nil)
    }

    // MARK: Cambio di utente

    @Test func anotherUserWaitsForConfirmationWithoutTouchingAnything() async throws {
        let device = Device(user: "ada", decks: ["Fuoco"])
        defer { device.clean() }
        try await device.signIn("bea")
        #expect(device.session.accountSwitch == AccountSwitch(previous: "ada", new: "bea"))
        #expect(device.session.user == "ada")
        // Se l'app si chiude adesso, utente e sessione sono ancora della stessa persona.
        #expect(device.store.load()?.accessToken == "ada")
        #expect(await device.cloud.items.isEmpty)

        device.session.cancelAccountSwitch()
        #expect(device.session.accountSwitch == nil)
        await device.session.sync()
        #expect(await device.cloud.names("USER#ada") == ["Fuoco"])
        #expect(await device.cloud.names("USER#bea").isEmpty)
    }

    @Test func confirmingGivesTheDecksToTheNewUser() async throws {
        // L'eliminazione deve restare in sospeso: con l'attesa breve, su un computer lento Ada si sincronizza prima
        // che entri Bea.
        let device = Device(user: "ada", decks: ["Fuoco", "Vecchio"], delay: .seconds(600))
        defer { device.clean() }
        device.library.trash(device.library.decks[1])
        #expect(!device.library.deletions.isEmpty)
        try await device.signIn("bea")
        await device.session.confirmAccountSwitch()
        #expect(device.session.user == "bea" && device.session.accountSwitch == nil && device.session.error == nil)
        #expect(device.store.load()?.accessToken == "bea")
        #expect(device.library.syncOwner == "bea")
        #expect(await device.cloud.names("USER#bea") == ["Fuoco"])
        // Le eliminazioni in sospeso erano di Ada.
        #expect(await device.cloud.items.count == 1)
    }

    @Test func ifTheConfirmedSessionCannotBeSavedNothingChangesHands() async throws {
        let device = Device(user: "ada", decks: ["Fuoco"])
        defer { device.clean() }
        try await device.signIn("bea")
        device.store.fail()
        await device.session.confirmAccountSwitch()
        #expect(device.session.user == "ada" && device.session.error != nil)
        #expect(device.library.syncOwner == "ada")
        #expect(await device.cloud.items.isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func aSyncStillRunningCannotGiveItsDecksToTheNextUser() async throws {
        // Ada ha i mazzi solo in tabella; si scollega mentre arrivano, e subito entra Bea.
        let device = Device(user: "ada")
        defer { device.clean() }
        try await device.cloud.put(Deck(name: "Di Ada"), for: "ada")
        await device.cloud.hold("SHARED")
        let first = Task { await device.session.sync() }
        await device.cloud.reached()
        device.session.disconnect()
        let second = Task { try await device.signIn("bea") }
        for _ in 0..<200 { await Task.yield() }
        await device.cloud.release()
        await first.value
        try await second.value
        #expect(device.session.accountSwitch == AccountSwitch(previous: "ada", new: "bea"))
        #expect(await device.cloud.names("USER#bea").isEmpty)
    }

    @Test func aSessionOfSomeoneElseNeverSyncs() async throws {
        let device = Device(user: "ada", session: saved("bea"), decks: ["Fuoco"])
        defer { device.clean() }
        await device.session.sync()
        #expect(device.session.needsLogin && device.session.lastSync == nil)
        #expect(await device.cloud.items.isEmpty)
    }

    // MARK: Scollegarsi

    @Test(.timeLimit(.minutes(1))) func aLateRefreshDoesNotBringBackADisconnectedSession() async throws {
        let device = Device(user: "ada", session: saved("ada", expiresIn: 0))
        defer { device.clean() }
        await device.cloud.hold("refresh_token")
        let sync = Task { await device.session.sync() }
        await device.cloud.reached()
        device.session.disconnect()
        await device.cloud.release()
        await sync.value
        #expect(device.store.load() == nil)
        #expect(device.session.user == nil && device.session.error == nil && !device.session.needsLogin)
        #expect(device.defaults.string(forKey: "cloudUser") == nil)
    }

    @Test func aRefreshedSessionIsSaved() async throws {
        let device = Device(user: "ada", session: saved("ada", expiresIn: 0))
        defer { device.clean() }
        await device.session.sync()
        #expect(device.store.load()?.refreshToken == "nuovo" && device.session.lastSync != nil)
    }

    // MARK: Sincronizzazione

    @Test func withoutASessionItAsksToSignInAgain() async throws {
        let device = Device(user: "ada")
        defer { device.clean() }
        device.store.delete()
        await device.session.sync()
        #expect(device.session.needsLogin && device.session.error != nil)
        try await device.signIn("ada")
        #expect(!device.session.needsLogin && device.session.error == nil)
    }

    @Test(.timeLimit(.minutes(1))) func anEditIsSyncedAfterAPause() async throws {
        let device = Device(user: "ada")
        defer { device.clean() }
        device.library.insert(Deck(name: "Nuovo"))
        while device.session.lastSync == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await device.cloud.names("USER#ada") == ["Nuovo"])
    }

    @Test func aTestInstanceNeverTouchesTheCloud() async throws {
        let device = Device(user: "ada", decks: ["Fuoco"], isEnabled: false)
        defer { device.clean() }
        #expect(device.session.user == nil)
        await device.session.sync()
        await #expect(throws: DiscordError.notConfigured) { try await device.signIn("ada") }
        await #expect(throws: DiscordError.loginAgain) { _ = try await device.session.accessToken(renew: false) }
        device.session.disconnect()
        #expect(await device.cloud.requests == 0)
        // Le preferenze e il Portachiavi sono in comune con l'app vera.
        #expect(device.store.load() != nil && device.defaults.string(forKey: "cloudUser") == "ada")
    }
}
