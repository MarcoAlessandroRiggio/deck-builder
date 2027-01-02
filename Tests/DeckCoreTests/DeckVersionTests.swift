import Foundation
import Testing
@testable import DeckCore

private func deck(_ cards: [(String, Zone, Int)], name: String = "Fuoco") -> Deck {
    var deck = Deck(name: name)
    deck.entries = cards.map { DeckEntry(card: $0.0, zone: $0.1, count: $0.2) }
    return deck
}

private let day = Date(timeIntervalSince1970: 1_800_000_000)

@Test func aVersionIgnoresMaybeboardAndOrder() {
    let one = deck([("b", .spellbook, 2), ("a", .atlas, 1), ("x", .maybeboard, 1)])
    let two = deck([("a", .atlas, 1), ("b", .spellbook, 2)], name: "Altro nome")
    let version = DeckVersion(deck: one)
    #expect(version.entries.map(\.card) == ["a", "b"])
    #expect(version.matches(two))
    #expect(!version.matches(deck([("a", .atlas, 2), ("b", .spellbook, 2)])))
}

@Test func savingTwiceTheSameListMakesOneVersion() throws {
    var current = deck([("a", .atlas, 1)])
    let first = try #require([DeckVersion]().saving(current, at: day))
    #expect([first].saving(current) == nil)
    current.adjust("a", in: .atlas, by: 1)
    let second = try #require([first].saving(current, at: day.addingTimeInterval(1)))
    #expect([first, second].previous(of: second) == first)
    #expect([first, second].previous(of: first) == nil)
    // Prima di un ripristino basta che la lista sia in una versione qualunque.
    #expect([first].preserving(deck([("a", .atlas, 1)])) == nil)
    #expect([first].preserving(current) != nil)
    #expect([DeckVersion]().preserving(deck([("x", .maybeboard, 1)])) == nil)
}

@Test func twoVersionsOfADeckCanBeCompared() throws {
    var current = deck([("a", .atlas, 1)])
    let first = DeckVersion(deck: current, at: day)
    current.adjust("a", in: .atlas, by: 1)
    let second = DeckVersion(deck: current, at: day.addingTimeInterval(60))
    current.adjust("a", in: .atlas, by: 1)
    let versions = [second, first], decks = [current]
    let catalog = CardCatalog(cards: [])

    var comparison = Comparison()
    comparison.compareVersions(of: current.id, from: first.id, to: second.id)
    #expect(comparison.diff(among: decks, versions: versions, catalog: catalog)?.added == 1)
    comparison.toVersionID = nil
    #expect(comparison.diff(among: decks, versions: versions, catalog: catalog)?.added == 2)
    comparison.fromVersionID = nil
    #expect(comparison.diff(among: decks, versions: versions, catalog: catalog) == nil)
    // Una versione eliminata vale come la lista attuale.
    comparison.fromVersionID = first.id
    comparison.toVersionID = UUID()
    #expect(comparison.diff(among: decks, versions: versions, catalog: catalog)?.added == 2)
}

@Test func restoringKeepsMaybeboardTagsAndNotes() {
    let version = DeckVersion(deck: deck([("a", .atlas, 4)]))
    var current = deck([("b", .spellbook, 1), ("x", .maybeboard, 2)])
    current.notes = "note"
    current.addTag("Rimozioni")
    current.restoreList(from: version)
    #expect(current.entries.map(\.id) == ["atlas/a", "maybeboard/x"])
    #expect(current.notes == "note" && current.tags == ["Rimozioni"])
}

@Test func versionKeysAreInvisibleToAppsThatOnlyKnowDecks() throws {
    let version = DeckVersion(deck: deck([("a", .atlas, 1)]))
    let remote = try RemoteVersion(version, partition: "SHARED")
    #expect(RemoteDeck(attributes: remote.attributes) == nil)
    #expect(RemoteVersion(attributes: remote.attributes) == remote)
    #expect(remote.value == version)
    #expect(RemoteVersion(attributes: try RemoteDeck(deck: deck([]), partition: "SHARED").attributes) == nil)
}

@Test func unknownFieldsOfAVersionSurvive() throws {
    var object = try #require(try JSONSerialization.jsonObject(
        with: JSONEncoder().encode(DeckVersion(deck: deck([])))) as? [String: Any])
    object["futuro"] = "sì"
    let decoded = try JSONDecoder().decode(DeckVersion.self, from: JSONSerialization.data(withJSONObject: object))
    let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any]
    #expect(again?["futuro"] as? String == "sì")
}

// MARK: Libreria e sincronizzazione

/// Una tabella finta che conserva gli elementi così come arrivano.
private actor Table {
    var items: [String: [String: [String: String]]] = [:]

    func answer(_ request: URLRequest) throws -> (Data, Int) {
        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        if request.value(forHTTPHeaderField: "X-Amz-Target")?.hasSuffix("PutItem") == true {
            let item = try #require(body["Item"] as? [String: [String: String]])
            items["\(item["pk"]!["S"]!)|\(item["sk"]!["S"]!)"] = item
            return (Data("{}".utf8), 200)
        }
        let values = try #require(body["ExpressionAttributeValues"] as? [String: [String: String]])
        let page = items.values.filter { $0["pk"]?["S"] == values[":pk"]?["S"] }
        return (try JSONSerialization.data(withJSONObject: ["Items": Array(page)]), 200)
    }

    /// Le chiavi con contenuto di una partizione.
    func live(_ partition: String) -> [String] {
        items.values.filter { $0["pk"]?["S"] == partition && $0["body"] != nil }.compactMap { $0["sk"]?["S"] }
    }
}

private func client(_ table: Table) -> DeckTable {
    var client = DeckTable(credentials: AWSCredentials(accessKeyID: "test", secretAccessKey: "test"))
    client.transport = { try await table.answer($0) }
    return client
}

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "versions-\(UUID())")
}

@MainActor @Test func versionsAreSavedReloadedAndFollowARecoveredDeck() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let mine = deck([("a", .atlas, 1)])
    library.insert(mine)
    #expect(library.saveVersion(of: mine.id))
    library.update(mine.id) { $0.adjust("a", in: .atlas, by: 1) }
    library.restore(try #require(library.versions(of: mine.id).first))
    #expect(library.deck(mine.id)?.count(of: "a") == 1)
    // La lista che il ripristino ha sostituito è diventata una versione.
    #expect(library.versions(of: mine.id).count == 2)

    let reloaded = DeckLibrary(folder: root)
    #expect(reloaded.versions(of: mine.id).count == 2)
    #expect(reloaded.decks.count == 1)
    reloaded.trash(try #require(reloaded.deck(mine.id)))
    #expect(reloaded.versions(of: mine.id).count == 2)
    let recovered = reloaded.recover(try #require(reloaded.backups().first { $0.reason == .deleted }))
    #expect(reloaded.versions(of: recovered.id).count == 2)
}

@MainActor @Test func versionsTravelBetweenTwoDevicesAndDeletionsToo() async throws {
    let one = folder(), two = folder()
    defer { for url in [one, two] { try? FileManager.default.removeItem(at: url) } }
    let table = Table()
    let mac = DeckLibrary(folder: one), phone = DeckLibrary(folder: two)
    let mine = deck([("a", .atlas, 1)])
    mac.insert(mine)
    mac.saveVersion(of: mine.id)
    try await mac.sync(table: client(table), user: "io")
    try await phone.sync(table: client(table), user: "io")
    #expect(phone.versions(of: mine.id) == mac.versions(of: mine.id))

    phone.delete(try #require(phone.versions(of: mine.id).first))
    try await phone.sync(table: client(table), user: "io")
    try await mac.sync(table: client(table), user: "io")
    #expect(mac.versions(of: mine.id).isEmpty)
    #expect(phone.versionDeletions.isEmpty)
}

@MainActor @Test func versionsFollowTheDeckWhenItIsShared() async throws {
    let one = folder(), two = folder()
    defer { for url in [one, two] { try? FileManager.default.removeItem(at: url) } }
    let table = Table()
    let owner = DeckLibrary(folder: one), friend = DeckLibrary(folder: two)
    let mine = deck([("a", .atlas, 1)])
    owner.insert(mine)
    owner.saveVersion(of: mine.id)
    try await owner.sync(table: client(table), user: "io")
    #expect(await table.live("USER#io").count == 2)

    owner.update(mine.id) { $0.shared = true }
    try await owner.sync(table: client(table), user: "io")
    #expect(await table.live("USER#io").isEmpty)
    #expect(await table.live("SHARED").count == 2)
    try await friend.sync(table: client(table), user: "tu")
    #expect(friend.versions(of: mine.id).count == 1)

    // Tornato personale: all'altro spariscono mazzo e versioni, senza ricomparire nel suo spazio.
    owner.update(mine.id) { $0.shared = nil }
    try await owner.sync(table: client(table), user: "io")
    try await friend.sync(table: client(table), user: "tu")
    #expect(friend.decks.isEmpty && friend.versions(of: mine.id).isEmpty)
    #expect(await table.live("USER#tu").isEmpty)
    #expect(await table.live("USER#io").count == 2)
}

@MainActor @Test func aTeamDeckReachesOnlyItsMembersAndLeavesWithThem() async throws {
    let folders = (0..<3).map { _ in folder() }
    defer { for url in folders { try? FileManager.default.removeItem(at: url) } }
    let table = Table()
    let owner = DeckLibrary(folder: folders[0]), friend = DeckLibrary(folder: folders[1])
    let stranger = DeckLibrary(folder: folders[2])
    let mine = deck([("a", .atlas, 1)])
    owner.insert(mine)
    owner.saveVersion(of: mine.id)
    owner.update(mine.id) { $0.audience = .team("r") }
    try await owner.sync(table: client(table), user: "io", teams: ["r"])
    try await friend.sync(table: client(table), user: "tu", teams: ["r", "b"])
    try await stranger.sync(table: client(table), user: "altri", teams: ["b"])
    #expect(await table.live("TEAM#r").count == 2)
    #expect(await table.live("SHARED").isEmpty)
    #expect(friend.deck(mine.id)?.audience == .team("r") && friend.versions(of: mine.id).count == 1)
    #expect(stranger.decks.isEmpty)

    // Un server che non conosce i team non fa sparire né riscrivere nulla.
    friend.update(mine.id) { $0.notes = "mie" }
    try await friend.sync(table: client(table), user: "tu", teams: nil)
    #expect(friend.deck(mine.id)?.notes == "mie" && friend.versions(of: mine.id).count == 1)
    #expect(await table.live("USER#tu").isEmpty)

    // Uscito dal team: mazzo e versioni spariscono da qui, con una copia di riserva, e al team restano.
    try await friend.sync(table: client(table), user: "tu", teams: ["b"])
    #expect(friend.decks.isEmpty && friend.versions(of: mine.id).isEmpty)
    #expect(friend.backups().first?.deck.notes == "mie")
    #expect(await table.live("USER#tu").isEmpty)
    #expect(await table.live("TEAM#r").count == 2)
}
