import Foundation
import Testing
@testable import DeckCore

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())")
}

@MainActor @Test func editsAreSavedAndSurviveAReload() {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    var deck = Deck(name: "Fuoco")
    deck.addTag("Rimozioni")
    library.insert(deck)
    library.update(deck.id) { $0.name = "Fuoco 2" }

    let reloaded = DeckLibrary(folder: root)
    #expect(reloaded.decks.map(\.name) == ["Fuoco 2"])
    #expect(reloaded.decks.first?.tags == ["Rimozioni"])
}

@MainActor @Test func aChangeThatChangesNothingIsNotSavedOrReported() {
    let library = DeckLibrary(folder: folder())
    let deck = Deck(name: "A")
    library.insert(deck)
    var changes = 0
    library.didChange = { changes += 1 }
    library.update(deck.id) { _ in }
    library.update(UUID()) { $0.name = "x" }
    #expect(changes == 0)
    library.update(deck.id) { $0.notes = "n" }
    #expect(changes == 1)
}

@MainActor @Test func undoRestoresThePreviousDeck() {
    let library = DeckLibrary(folder: folder())
    let undo = UndoManager()
    undo.groupsByEvent = false
    let deck = Deck(name: "Prima")
    library.insert(deck)
    undo.beginUndoGrouping()
    library.update(deck.id, undo: undo) { $0.name = "Dopo" }
    undo.endUndoGrouping()
    #expect(library.deck(deck.id)?.name == "Dopo")
    undo.undo()
    #expect(library.deck(deck.id)?.name == "Prima")
}

@MainActor @Test func deletingRemovesTheFileAndRemembersTheDeletion() {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let deck = Deck(name: "Da eliminare")
    library.insert(deck)
    library.trash(deck)
    #expect(library.decks.isEmpty)
    #expect(library.deletions[deck.id] != nil)

    let reloaded = DeckLibrary(folder: root)
    #expect(reloaded.decks.isEmpty)
    #expect(reloaded.deletions[deck.id] != nil)
}

@MainActor @Test func duplicatingCreatesAnIndependentPersonalCopy() {
    let library = DeckLibrary(folder: folder())
    var deck = Deck(name: "Base")
    deck.shared = true
    deck.published = ["Bar": "x"]
    deck.pso = ["42": PSOLink(deckID: "abc", revision: "1", fingerprint: "x")]
    library.insert(deck)
    let copy = library.duplicate(deck)
    #expect(copy.id != deck.id)
    #expect(copy.name == "Base (copia)")
    #expect(copy.shared == nil && copy.published.isEmpty && copy.pso == nil)
    #expect(library.decks.count == 2)
}

@MainActor @Test func unreadableFilesAreLeftAloneAndReported() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let decks = root.appending(path: "decks")
    try FileManager.default.createDirectory(at: decks, withIntermediateDirectories: true)
    let id = UUID()
    try Data("non è json".utf8).write(to: decks.appending(path: "\(id.uuidString).json"))
    let library = DeckLibrary(folder: root)
    #expect(library.decks.isEmpty)
    #expect(library.unreadable == [id])
    #expect(library.errorMessage != nil)
}

@MainActor @Test func theSyncPlanDownloadsNewDecksAndSkipsDeletedOnes() throws {
    let library = DeckLibrary(folder: folder())
    let remoteDeck = Deck(name: "Remoto")
    let item = try RemoteDeck(deck: remoteDeck, partition: RemoteDeck.sharedPartition)
    let plan = try SyncPlan(local: [], deletions: [:], remote: [item], user: "u")
    try library.apply(plan, snapshot: [:])
    #expect(library.decks.map(\.name) == ["Remoto"])
    #expect(library.deck(remoteDeck.id)?.shared == true)
}

@Test func undoDoesNotOverwriteChangesArrivedFromElsewhere() {
    var before = Deck(name: "Prima")
    before.shared = true
    var after = before
    after.entries = [DeckEntry(card: "a", zone: .spellbook, count: 1)]
    var synced = after
    synced.entries = [DeckEntry(card: "a", zone: .spellbook, count: 1), DeckEntry(card: "b", zone: .spellbook, count: 2)]
    #expect(Deck.restoring(before, undoing: after, from: synced) == synced)
}

@Test func undoKeepsFieldsTheActionDidNotTouch() {
    let before = Deck(name: "Prima")
    var after = before
    after.name = "Dopo"
    var current = after
    current.notes = "scritte dopo"
    current.entries = [DeckEntry(card: "b", zone: .spellbook, count: 2)]
    let restored = Deck.restoring(before, undoing: after, from: current)
    #expect(restored.name == "Prima")
    #expect(restored.notes == "scritte dopo" && restored.entries == current.entries)
}

@Test func storageKeepsReplacedAndDeletedDecks() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = DeckStorage(folder: root.appending(path: "decks"))
    var deck = Deck(name: "Vecchio")
    deck.shared = true

    var touched = deck
    touched.updatedAt = .now
    try storage.backup(deck, ifReplacedBy: touched)
    #expect(storage.backups().isEmpty)

    var newer = deck
    newer.name = "Nuovo"
    try storage.backup(deck, ifReplacedBy: newer)
    let backup = try #require(storage.backups().first)
    #expect(backup.reason == .replaced && backup.deck.name == "Vecchio")

    let copy = backup.recovered()
    #expect(copy.id != deck.id && copy.shared == nil && copy.name == "Vecchio (recuperato)")
}

@Test func storageKeepsOnlyTheLatestBackups() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = DeckStorage(folder: root.appending(path: "decks"))
    let deck = Deck(name: "Mazzo")
    for second in 1...12 {
        try storage.backup(deck, reason: .deleted, at: Date(timeIntervalSince1970: Double(second)))
    }
    let dates = storage.backups().map(\.savedAt.timeIntervalSince1970)
    #expect(dates.count == DeckStorage.backupsPerDeck)
    #expect(dates.first == 12 && dates.last == 3)
}

/// Una tabella finta: risponde alle letture con gli elementi dati e conta le scritture.
private actor FakeTable {
    var items: [RemoteDeck]
    private(set) var puts = 0
    /// Le chiavi scritte, in ordine.
    private(set) var written: [String] = []
    /// Chiave → codice dell'errore con cui se ne rifiuta la scrittura (solo se ha un contenuto).
    private let refusals: [String: String]
    init(_ items: [RemoteDeck], refusals: [String: String] = [:]) {
        self.items = items
        self.refusals = refusals
    }

    func answer(_ request: URLRequest) throws -> (Data, Int) {
        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        guard let values = json["ExpressionAttributeValues"] as? [String: [String: String]],
            let partition = values[":pk"]?["S"]
        else {
            let item = try #require(json["Item"] as? [String: [String: String]])
            let key = item["sk"]?["S"] ?? ""
            if item["body"] != nil, let code = refusals[key] {
                return (Data(#"{"__type":"x#\#(code)","message":"no"}"#.utf8), 400)
            }
            puts += 1
            written.append(key)
            return (Data("{}".utf8), 200)
        }
        let page = items.filter { $0.partition == partition }.map { item in
            var attributes = ["pk": ["S": item.partition], "sk": ["S": item.id.uuidString], "ver": ["N": "\(item.version)"]]
            if let body = item.body { attributes["body"] = ["S": body] }
            return attributes
        }
        return (try JSONSerialization.data(withJSONObject: ["Items": page]), 200)
    }
}

private func table(_ fake: FakeTable) -> DeckTable {
    var table = DeckTable(credentials: AWSCredentials(accessKeyID: "test", secretAccessKey: "test"))
    table.transport = { try await fake.answer($0) }
    return table
}

@MainActor @Test func syncKeepsACopyOfTheVersionItReplaces() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let local = Deck(name: "Sul Mac")
    library.insert(local)

    var newer = try #require(library.deck(local.id))
    newer.name = "Da iPhone"
    newer.updatedAt = newer.updatedAt.addingTimeInterval(60)
    let fake = FakeTable([try RemoteDeck(deck: newer, partition: RemoteDeck.partition(user: "io"))])
    try await library.sync(table: table(fake), user: "io")

    #expect(library.deck(local.id)?.name == "Da iPhone")
    #expect(library.backups().map(\.deck.name) == ["Sul Mac"])
    #expect(await fake.puts == 0)
}

@MainActor @Test func syncUploadsNewDecksAndRemovesDeletedOnes() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let kept = Deck(name: "Nuovo")
    let gone = Deck(name: "Eliminato altrove")
    library.insert(kept)
    library.insert(gone)

    let version = RemoteDeck.version(of: Date.now.addingTimeInterval(60))
    let fake = FakeTable([
        RemoteDeck(partition: RemoteDeck.partition(user: "io"), id: gone.id, version: version, body: nil)
    ])
    try await library.sync(table: table(fake), user: "io")

    #expect(library.decks.map(\.id) == [kept.id])
    #expect(library.backups().first?.deck.id == gone.id)
    #expect(await fake.puts == 1)
}

@MainActor @Test func aRejectedDeckDoesNotStopTheOthers() async throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    var big = Deck(name: "Enorme")
    // Era personale e ora è condiviso: la copia vecchia in tabella non va segnata come eliminata.
    let old = try RemoteDeck(deck: big, partition: RemoteDeck.partition(user: "io"))
    big.shared = true
    big.updatedAt += 1
    let fine = Deck(name: "Normale")
    library.insert(big)
    library.insert(fine)
    let bigVersion = library.saveVersion(of: big.id)
    #expect(bigVersion)
    let new = Deck(name: "Da iPhone")
    let fake = FakeTable(
        [old, try RemoteDeck(deck: new, partition: RemoteDeck.partition(user: "io"))],
        refusals: [big.id.uuidString: "ValidationException"])

    await #expect(throws: SyncRejected(names: ["Enorme"])) { try await library.sync(table: table(fake), user: "io") }
    #expect(Set(library.decks.map(\.name)) == ["Enorme", "Normale", "Da iPhone"])
    #expect(await fake.written == [fine.id.uuidString])
    #expect(library.syncOwner == "io")
}

@MainActor @Test func anErrorThatConcernsEveryoneStopsTheSync() async throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let deck = Deck(name: "Mio")
    library.insert(deck)
    let fake = FakeTable([], refusals: [deck.id.uuidString: "ThrottlingException"])
    await #expect(throws: AWSError.self) { try await library.sync(table: table(fake), user: "io") }
    #expect(library.syncOwner == nil)
}

@MainActor @Test func aRejectedVersionDoesNotStopTheSync() async throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let deck = Deck(name: "Mio")
    library.insert(deck)
    library.saveVersion(of: deck.id)
    let version = try #require(library.versions(of: deck.id).first)
    let key = RemoteVersion.key(deck: deck.id, version: version.id)
    let fake = FakeTable([], refusals: [key: "ValidationException"])
    await #expect(throws: SyncRejected(names: ["Mio"])) { try await library.sync(table: table(fake), user: "io") }
    #expect(await fake.written == [deck.id.uuidString])
    #expect(library.versions(of: deck.id).count == 1)
}

@Test func twoBackupsInTheSameMillisecondBothSurvive() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let storage = DeckStorage(folder: folder.appending(path: "decks"))
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    var deck = Deck(name: "uno")
    try storage.backup(deck, reason: .replaced, at: at)
    deck.name = "due"
    try storage.backup(deck, reason: .replaced, at: at)
    #expect(Set(storage.backups().map(\.deck.name)) == ["uno", "due"])
}

@MainActor @Test func aClockInTheFutureIsBroughtBackToNow() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var wrong = Deck(name: "futuro")
    wrong.updatedAt = now.addingTimeInterval(86_400)
    var fine = Deck(name: "ok")
    fine.updatedAt = now.addingTimeInterval(60)  // dentro la tolleranza
    library.insert(wrong)
    library.insert(fine)

    #expect(library.healClock(now: now) == 1)
    #expect(library.deck(wrong.id)?.updatedAt == now)
    #expect(library.deck(fine.id)?.updatedAt == fine.updatedAt)
    // Anche su disco, e una seconda volta non c'è più nulla da correggere.
    #expect(DeckLibrary(folder: root).deck(wrong.id)?.updatedAt == now)
    #expect(library.healClock(now: now) == 0)
}

@MainActor @Test func decksBelongToTheLastUserAndSwitchingNeedsAConfirmation() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    library.insert(Deck(name: "mio"))
    #expect(library.syncOwner == nil)
    #expect(SyncOwner.decision(saved: library.syncOwner, signingIn: "ada", hasDecks: true) == .proceed)

    library.adoptOwner("ada")
    #expect(DeckLibrary(folder: root).syncOwner == "ada")
    #expect(SyncOwner.decision(saved: "ada", signingIn: "ada", hasDecks: true) == .proceed)
    #expect(SyncOwner.decision(saved: "ada", signingIn: "bea", hasDecks: true) == .confirm(previous: "ada"))
    // Senza mazzi non c'è nulla da caricare nello spazio sbagliato.
    #expect(SyncOwner.decision(saved: "ada", signingIn: "bea", hasDecks: false) == .proceed)

    // Le eliminazioni in sospeso erano di Ada: Bea non le eredita.
    library.trash(library.decks[0])
    #expect(!library.deletions.isEmpty)
    library.adoptOwner("bea")
    #expect(library.deletions.isEmpty && library.syncOwner == "bea")
}

@MainActor @Test func changesWinOverADeviceWhoseClockIsAhead() {
    let library = DeckLibrary(folder: folder())
    let ahead = Date.now.addingTimeInterval(120)  // dentro la tolleranza: `healClock` non la corregge
    var deck = Deck(name: "Scaricato")
    deck.updatedAt = ahead
    library.insert(deck)
    library.update(deck.id) { $0.name = "Mio" }
    let edited = library.deck(deck.id)!.updatedAt
    #expect(RemoteDeck.version(of: edited) > RemoteDeck.version(of: ahead))
    library.trash(deck)
    #expect(RemoteDeck.version(of: library.deletions[deck.id]!) > RemoteDeck.version(of: edited))
}

@MainActor @Test func theLastOpenedDeckIsShownAgainAtLaunch() {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    #expect(library.startingDeck == nil)
    let decks = ["A", "B", "C"].map { Deck(name: $0) }
    decks.forEach(library.insert)
    library.lastOpened = decks[1].id

    #expect(DeckLibrary(folder: root).startingDeck?.name == "B")
}

@MainActor @Test func withoutALastOpenedDeckTheLastModifiedIsShown() {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let decks = ["A", "B", "C"].map { Deck(name: $0) }
    decks.forEach(library.insert)
    library.update(decks[1].id) { $0.notes = "n" }
    #expect(library.startingDeck?.name == "B")

    // Aperto un mazzo che poi sparisce (anche da un altro dispositivo): si torna all'ultimo modificato.
    library.lastOpened = decks[2].id
    library.trash(decks[2])
    #expect(library.startingDeck?.name == "B")
}
