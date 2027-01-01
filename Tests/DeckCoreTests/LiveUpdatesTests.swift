import Foundation
import Testing

@testable import DeckCore

/// Un server di avvisi finto: accetta il collegamento e i canali, e manda ciò che gli si chiede.
private final class Socket: LiveSocket, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [String] = []
    private var waiting: CheckedContinuation<String, any Error>?
    private var closed = false
    private var messages: [String] = []
    let protocols: [String]
    private let refusing: Bool

    init(protocols: [String], refusing: Bool) {
        self.protocols = protocols
        self.refusing = refusing
    }

    var sent: [String] { lock.withLock { messages } }
    var isClosed: Bool { lock.withLock { closed } }

    func push(_ text: String) {
        let resumed: CheckedContinuation<String, any Error>? = lock.withLock {
            guard let waiting else {
                queue.append(text)
                return nil
            }
            self.waiting = nil
            return waiting
        }
        resumed?.resume(returning: text)
    }

    func change(_ id: String, _ version: Int) {
        push(#"{"type":"data","id":"decks-0","event":"{\"changes\":[{\"id\":\"\#(id)\",\"ver\":\#(version)}]}"}"#)
    }

    func send(_ text: String) async throws {
        lock.withLock { messages.append(text) }
        let json = try JSONDecoder().decode([String: JSONValue].self, from: Data(text.utf8))
        if json["type"] == .string("connection_init") { push(#"{"type":"connection_ack","connectionTimeoutMs":300000}"#) }
        guard json["type"] == .string("subscribe"), case .string(let id) = json["id"] else { return }
        push(refusing
            ? #"{"type":"subscribe_error","id":"\#(id)","errors":[{"errorType":"UnauthorizedException"}]}"#
            : #"{"type":"subscribe_success","id":"\#(id)"}"#)
    }

    func receive() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let result: Result<String, any Error>? = lock.withLock {
                if closed { return .failure(URLError(.networkConnectionLost)) }
                if !queue.isEmpty { return .success(queue.removeFirst()) }
                waiting = continuation
                return nil
            }
            if let result { continuation.resume(with: result) }
        }
    }

    func close() {
        let resumed = lock.withLock {
            closed = true
            defer { waiting = nil }
            return waiting
        }
        resumed?.resume(throwing: URLError(.networkConnectionLost))
    }
}

private final class Sockets: @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [Socket] = []
    private let refusing: Bool
    init(refusing: Bool = false) { self.refusing = refusing }
    var all: [Socket] { lock.withLock { opened } }
    func open(_ url: URL, _ protocols: [String]) -> any LiveSocket {
        let socket = Socket(protocols: protocols, refusing: refusing)
        lock.withLock { opened.append(socket) }
        return socket
    }
}

/// Conta le sincronizzazioni (letture della partizione condivisa).
private actor Table {
    private(set) var reads = 0
    func answer(_ request: URLRequest, events: Bool) -> (Data, Int) {
        if request.url?.host() == "broker.test" {
            let live = events ? #","events":{"host":"api.test","realtime":"rt.test"}"# : ""
            return (Data(#"{"user":"ada","accessKeyID":"k","secretAccessKey":"s","sessionToken":"t","expiration":"2099-01-01T00:00:00Z"\#(live)}"#.utf8), 200)
        }
        if String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains(#""SHARED""#) { reads += 1 }
        return (Data(#"{"Items":[]}"#.utf8), 200)
    }
}

private final class Keychain: DiscordSessionStore, @unchecked Sendable {
    func load() -> DiscordSession? { .init(accessToken: "ada", refreshToken: "r", expiresAt: .now + 600_000) }
    func save(_ session: DiscordSession) {}
    func delete() {}
}

@MainActor
private struct Device {
    let sockets: Sockets
    let table = Table()
    let library: DeckLibrary
    let session: CloudSession

    init(events: Bool = true, refusing: Bool = false, retry: Duration = .milliseconds(5)) {
        let sockets = Sockets(refusing: refusing)
        self.sockets = sockets
        let id = UUID().uuidString
        library = DeckLibrary(folder: FileManager.default.temporaryDirectory.appending(path: id))
        library.adoptOwner("ada")
        let defaults = UserDefaults(suiteName: "test-\(id)")!
        defaults.set("ada", forKey: "cloudUser")
        defaults.set(true, forKey: "cloudDiscord")
        session = CloudSession(
            library: library, store: Keychain(), isEnabled: true, defaults: defaults,
            client: DiscordClient(config: .init(applicationID: "42", broker: URL(string: "https://broker.test/")!)) {
                [table] in await table.answer($0, events: events)
            },
            table: { [table] credentials in
                var value = DeckTable(credentials: credentials)
                value.transport = { await table.answer($0, events: events) }
                return value
            },
            delay: .milliseconds(20), socket: { sockets.open($0, $1) }, liveRetry: { _ in retry })
        defaults.removePersistentDomain(forName: "test-\(id)")
    }

    /// Collegato e con la sincronizzazione del collegamento già finita.
    func connect() async throws {
        session.startListening()
        try await until { session.isLive && session.lastSync != nil && !session.isSyncing }
    }

    func until(_ condition: () async -> Bool) async throws {
        while !(await condition()) { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// Il tempo per accorgersi di una sincronizzazione che non dovrebbe esserci.
    func pause() async throws { try await Task.sleep(for: .milliseconds(150)) }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct LiveUpdatesTests {
    @Test func connectingSubscribesToOwnAndSharedDecksAndSyncs() async throws {
        let device = Device()
        try await device.connect()
        let socket = try #require(device.sockets.all.first)
        #expect(socket.protocols.last == "aws-appsync-event-ws" && socket.protocols[0].hasPrefix("header-"))
        let channels = try socket.sent.dropFirst().map {
            try JSONDecoder().decode([String: JSONValue].self, from: Data($0.utf8))["channel"]
        }
        #expect(channels == [.string("/decks/ada"), .string("/decks/shared")])
        #expect(await device.table.reads == 1)
        device.session.stopListening()
    }

    @Test func aChangeMadeElsewhereSyncsAndOneMadeHereDoesNot() async throws {
        let device = Device()
        try await device.connect()
        device.library.insert(Deck(name: "Mio"))
        try await device.until { await device.table.reads == 2 && !device.session.isSyncing }
        let deck = device.library.decks[0]
        let socket = device.sockets.all[0]
        let version = RemoteDeck.version(of: deck.updatedAt)
        socket.change(deck.id.uuidString, version)
        try await device.pause()
        #expect(await device.table.reads == 2)
        socket.change(deck.id.uuidString, version + 1)
        try await device.until { await device.table.reads == 3 }
        socket.change(UUID().uuidString, 1)
        try await device.until { await device.table.reads >= 4 }
        device.session.stopListening()
    }

    @Test func aDroppedConnectionComesBackAndSyncsAgain() async throws {
        let device = Device()
        try await device.connect()
        device.sockets.all[0].close()
        try await device.until { device.sockets.all.count == 2 && device.session.isLive }
        try await device.until { await device.table.reads == 2 }
        device.session.stopListening()
    }

    @Test func goingBackToTheAppRetriesWithoutWaiting() async throws {
        let device = Device(retry: .seconds(600))
        try await device.connect()
        device.sockets.all[0].close()
        try await device.until { !device.session.isLive }
        device.session.startListening()
        try await device.until { device.session.isLive }
        #expect(device.sockets.all.count == 2)
        // Già collegati: non se ne apre un altro.
        device.session.startListening()
        try await device.pause()
        #expect(device.sockets.all.count == 2)
        device.session.stopListening()
    }

    @Test func stoppingOrDisconnectingClosesTheConnection() async throws {
        for stop in [{ $0.stopListening() }, { $0.disconnect() }] as [@MainActor (CloudSession) -> Void] {
            let device = Device()
            try await device.connect()
            stop(device.session)
            #expect(!device.session.isLive)
            try await device.until { device.sockets.all[0].isClosed }
            try await device.pause()
            #expect(device.sockets.all.count == 1)
        }
    }

    @Test func withoutAnAddressFromTheServerNothingIsOpened() async throws {
        let device = Device(events: false)
        device.session.startListening()
        await device.session.sync()
        try await device.pause()
        #expect(device.sockets.all.isEmpty && !device.session.isLive && device.session.error == nil)
    }

    @Test func aRefusedChannelDoesNotTouchTheSyncState() async throws {
        let device = Device(refusing: true, retry: .seconds(600))
        device.session.startListening()
        try await device.until { device.sockets.all.first?.isClosed == true }
        await device.session.sync()
        #expect(!device.session.isLive && device.session.error == nil && device.session.lastSync != nil)
        device.session.stopListening()
    }

    @Test func versionsAreRecognisedToo() {
        let device = Device()
        device.library.insert(Deck(name: "Mio"))
        let deck = device.library.decks[0].id
        #expect(device.library.saveVersion(of: deck))
        let version = device.library.versions(of: deck)[0]
        let key = RemoteVersion.key(deck: deck, version: version.id)
        let number = RemoteDeck.version(of: version.updatedAt)
        #expect(device.library.knows(.init(id: key, ver: number)))
        #expect(!device.library.knows(.init(id: key, ver: number + 1)))
        #expect(!device.library.knows(.init(id: "\(deck)#r#\(UUID())", ver: 1)))
    }

    @Test func waitsGrowUpToFiveMinutes() {
        #expect(LiveProtocol.retryDelay(attempt: 0, chance: 0) == .milliseconds(500))
        #expect(LiveProtocol.retryDelay(attempt: 3, chance: 1) == .seconds(8))
        #expect(LiveProtocol.retryDelay(attempt: 1000, chance: 1) == .seconds(300))
    }
}
