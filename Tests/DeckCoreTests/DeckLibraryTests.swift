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
