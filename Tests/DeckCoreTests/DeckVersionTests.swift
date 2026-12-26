import Foundation
import Testing
@testable import DeckCore

private func deck(_ cards: [(String, Zone, Int)], name: String = "Fuoco") -> Deck {
    var deck = Deck(name: name)
    deck.entries = cards.map { DeckEntry(card: $0.0, zone: $0.1, count: $0.2) }
    return deck
}

private let day = Date(timeIntervalSince1970: 1_800_000_000)

private func link(_ revision: String, at date: Date = day) -> DeckVersionLink {
    DeckVersionLink(account: "42", deckID: "abc", revision: revision, date: date)
}

@Test func aVersionIgnoresMaybeboardAndOrder() {
    let one = deck([("b", .spellbook, 2), ("a", .atlas, 1), ("x", .maybeboard, 1)])
    let two = deck([("a", .atlas, 1), ("b", .spellbook, 2)], name: "Altro nome")
    let version = DeckVersion(deck: one, name: "  ")
    #expect(version.name == nil)
    #expect(version.entries.map(\.card) == ["a", "b"])
    #expect(version.matches(two))
    #expect(!version.matches(deck([("a", .atlas, 2), ("b", .spellbook, 2)])))
}

@Test func savingTwiceTheSameListMakesOneVersion() throws {
    var current = deck([("a", .atlas, 1)])
    let first = try #require([DeckVersion]().saving(current, name: nil, at: day))
    #expect([first].saving(current, name: nil) == nil)
    let named = try #require([first].saving(current, name: "Torneo", at: day.addingTimeInterval(1)))
    #expect(named.id == first.id && named.name == "Torneo")
    #expect([named].saving(current, name: "Altro") == nil)
    current.adjust("a", in: .atlas, by: 1)
    #expect([named].saving(current, name: nil)?.id != first.id)
    // Prima di sostituire la lista basta che sia in una versione qualunque.
    #expect([named].preserving(deck([("a", .atlas, 1)])) == nil)
    #expect([named].preserving(current) != nil)
    #expect([DeckVersion]().preserving(deck([("x", .maybeboard, 1)])) == nil)
}

@Test func aPSORevisionGoesOnTheVersionWithThatList() throws {
    let current = deck([("a", .atlas, 1)])
    let created = try #require([DeckVersion]().recording(link("1"), for: current))
    #expect(created.pso == [link("1")])
    #expect([created].recording(link("1", at: day.addingTimeInterval(9)), for: current) == nil)
    let again = try #require([created].recording(link("2"), for: current))
    #expect(again.id == created.id && again.pso?.map(\.revision) == ["1", "2"])
    #expect(again.updatedAt > created.updatedAt)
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

private func version(_ number: Int?, age: TimeInterval, pso: Bool = false) -> DeckVersion {
    var version = DeckVersion(deck: deck([("a", .atlas, 1)]), at: day.addingTimeInterval(age))
    version.number = number
    if pso { version.addLinks([link("1")]) }
    return version
}

@Test func oldVersionsAreNumberedByAge() {
    let newer = version(nil, age: 2), older = version(nil, age: 1)
    let changed = [newer, older].numbering(after: 0)
    #expect(changed.map(\.id) == [older.id, newer.id])
    #expect(changed.map(\.number) == [1, 2])
    #expect([version(1, age: 1), version(2, age: 2)].numbering(after: 2).isEmpty)
}

@Test func aDuplicatedNumberStaysWithTheVersionOnPSO() {
    let older = version(2, age: 1), sent = version(2, age: 2, pso: true)
    let changed = [older, sent].numbering(after: 5)
    #expect(changed.map(\.id) == [older.id])
    #expect(changed.map(\.number) == [6])
    #expect(changed[0].title == "v6")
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
    #expect(library.saveVersion(of: mine.id, name: "Prima"))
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
    mac.saveVersion(of: mine.id, name: "Prima")
    try await mac.sync(table: client(table), user: "io")
    try await phone.sync(table: client(table), user: "io")
    #expect(phone.versions(of: mine.id).map(\.name) == ["Prima"])

    // Ognuno aggiunge un riferimento PSO: si sommano.
    let shown = try #require(mac.deck(mine.id))
    mac.recordPSO(PSOLink(deckID: "abc", revision: "1", fingerprint: ""), account: "42", deck: shown)
    phone.recordPSO(PSOLink(deckID: "abc", revision: "2", fingerprint: ""), account: "42", deck: shown)
    try await mac.sync(table: client(table), user: "io")
    try await phone.sync(table: client(table), user: "io")
    try await mac.sync(table: client(table), user: "io")
    #expect(Set(mac.versions(of: mine.id).first?.pso?.map(\.revision) ?? []) == ["1", "2"])
    #expect(mac.versions(of: mine.id) == phone.versions(of: mine.id))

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

@MainActor @Test func numbersAreNotReusedAndARestoredListKeepsItsOwn() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let mine = deck([("a", .atlas, 1)])
    library.insert(mine)
    library.saveVersion(of: mine.id)
    library.update(mine.id) { $0.adjust("a", in: .atlas, by: 1) }
    library.saveVersion(of: mine.id)
    #expect(library.versions(of: mine.id).map(\.number) == [2, 1])
    library.restore(try #require(library.versions(of: mine.id).last))
    let restored = try #require(library.deck(mine.id))
    #expect(library.versionNumber(for: restored) == 1)
    #expect(library.versions(of: mine.id).label(for: restored) == "v1")
    #expect(!library.saveVersion(of: mine.id))

    library.delete(try #require(library.versions(of: mine.id).first))
    let reloaded = DeckLibrary(folder: root)
    reloaded.update(mine.id) { $0.adjust("a", in: .atlas, by: 3) }
    reloaded.saveVersion(of: mine.id)
    #expect(reloaded.versions(of: mine.id).compactMap(\.number).sorted() == [1, 3])
}

@MainActor @Test func twoDevicesThatGaveTheSameNumberAgreeAfterSyncing() async throws {
    let one = folder(), two = folder()
    defer { for url in [one, two] { try? FileManager.default.removeItem(at: url) } }
    let table = Table()
    let mac = DeckLibrary(folder: one), phone = DeckLibrary(folder: two)
    let mine = deck([("a", .atlas, 1)])
    mac.insert(mine)
    try await mac.sync(table: client(table), user: "io")
    try await phone.sync(table: client(table), user: "io")
    mac.saveVersion(of: mine.id, name: "Mac")
    phone.update(mine.id) { $0.adjust("a", in: .atlas, by: 1) }
    phone.saveVersion(of: mine.id, name: "Telefono")
    try await mac.sync(table: client(table), user: "io")
    try await phone.sync(table: client(table), user: "io")
    try await mac.sync(table: client(table), user: "io")
    #expect(mac.versions(of: mine.id) == phone.versions(of: mine.id))
    #expect(mac.versions(of: mine.id).compactMap(\.number).sorted() == [1, 2])

    // Il numero di una versione eliminata non torna, nemmeno su un dispositivo che non l'ha mai avuta.
    mac.delete(try #require(mac.versions(of: mine.id).first { $0.number == 2 }))
    try await mac.sync(table: client(table), user: "io")
    let third = folder()
    defer { try? FileManager.default.removeItem(at: third) }
    let tablet = DeckLibrary(folder: third)
    try await tablet.sync(table: client(table), user: "io")
    tablet.update(mine.id) { $0.adjust("a", in: .atlas, by: 3) }
    let shown = try #require(tablet.deck(mine.id))
    #expect(tablet.versionNumber(for: shown) == 3)
}
