import Foundation
import Testing
@testable import DeckCore

/// Un registro inventato, nella forma di *Download .txt*.
private func text(date: String = "26/12/2026, 16:41:27") -> String {
    """
    Tavolo 1
    Players: Anna vs Bruno vs Carla
    Recorded by: Anna
    Date: \(date)
    Result: Win

    00:12 Anna rolled 18 to see who goes first
    00:16 Anna Anna goes first.
    00:16 Anna drew 3 cards from spellbook [to Anna's hand: Uno, Due, Tre]

    --- 00:39 Turn 1: Anna (life: Anna 20, Bruno vs Carla 20) ---
    00:44 Anna: "Good luck"
    00:52 Anna tapped Necromancer to play a site
    01:03 Bruno vs Carla tapped Archimago to play a site
    08:12 Bruno vs Carla changed Anna's life 20 → 14

    --- 08:59 Turn 17: Anna (life: Anna 14, Bruno vs Carla 2) ---
    09:00 Bruno vs Carla changed Bruno vs Carla's life 2 → 0
    10:25 Anna moved Uno
    """
}

private let utc = TimeZone(identifier: "UTC")!

@Test func aPSOLogBecomesAGame() throws {
    let log = try GameLog(text(), timeZone: utc)
    #expect(log.player == "Anna" && log.opponent == "Bruno vs Carla")
    #expect(log.outcome == .win && log.wentFirst == true)
    #expect(log.avatar == "Necromancer" && log.opponentAvatar == "Archimago")
    #expect(log.turns == 17 && log.life == 14 && log.opponentLife == 0 && log.duration == 625)
    #expect(log.playedAt == Date(timeIntervalSince1970: 1_798_303_287))
    #expect(try GameLog(text(date: "12/26/2026, 4:41:27 PM"), timeZone: utc).playedAt == log.playedAt)
    #expect(try GameLog(text(date: "boh"), timeZone: utc).playedAt == nil)
    #expect(throws: GameLog.NotALog.self) { try GameLog("Una lista qualunque") }
}

@Test func onlyPSOReplayLinksAreAccepted() {
    #expect(Game.replayLink(" https://playsorceryonline.com/replays/replay_abc ") != nil)
    #expect(Game.replayLink("https://playsorcery.online/replays/replay_abc") != nil)
    #expect(Game.replayLink("http://playsorceryonline.com/replays/replay_abc") == nil)
    #expect(Game.replayLink("https://esempio.it/replays/replay_abc") == nil)
    #expect(Game.replayLink("https://playsorceryonline.com/altro") == nil)
}

private func game(_ deck: UUID, result: Game.Outcome?, at: TimeInterval, avatar: String? = "A") -> Game {
    var game = Game(deckID: deck, playedAt: Date(timeIntervalSince1970: at), player: "io", opponent: "tu")
    game.outcome = result
    game.opponentAvatar = avatar
    return game
}

@Test func gamesAreGroupedByDeck() {
    let first = UUID(), second = UUID()
    let groups = GameGroup.group(
        [
            game(second, result: .win, at: 1), game(first, result: .win, at: 3),
            game(first, result: .loss, at: 4, avatar: "B"),
        ], decks: [first, second])
    #expect(groups.map(\.deckID) == [first, second])
    #expect(groups[0].record.text == "1 vinte · 1 perse")
    #expect(groups[0].byOpponentAvatar == "A 1-0 · B 0-1")
}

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
}

private func client(_ table: Table) -> DeckTable {
    var client = DeckTable(credentials: AWSCredentials(accessKeyID: "test", secretAccessKey: "test"))
    client.transport = { try await table.answer($0) }
    return client
}

private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "games-\(UUID())") }

@MainActor @Test func aLogImportedTwiceIsOneGameAndItTravels() async throws {
    let one = folder(), two = folder()
    defer { for url in [one, two] { try? FileManager.default.removeItem(at: url) } }
    let table = Table()
    let mac = DeckLibrary(folder: one), other = DeckLibrary(folder: two)
    let mine = Deck(name: "Fuoco")
    mac.insert(mine)
    let log = try GameLog(text(), timeZone: utc)
    #expect(mac.saveGame(log.game(deck: mine.id)))
    #expect(!mac.saveGame(log.game(deck: mine.id)))
    #expect(DeckLibrary(folder: one).games.count == 1)

    try await mac.sync(table: client(table), user: "io")
    try await other.sync(table: client(table), user: "io")
    #expect(other.games == mac.games)
    let remote = try RemoteGame(try #require(mac.games.first), partition: "USER#io")
    #expect(RemoteDeck(attributes: remote.attributes) == nil)

    other.delete(try #require(other.games.first))
    try await other.sync(table: client(table), user: "io")
    try await mac.sync(table: client(table), user: "io")
    #expect(mac.games.isEmpty && other.gameDeletions.isEmpty)
}

@MainActor @Test func gamesFollowARecoveredDeckWithoutBeingCountedTwice() throws {
    let root = folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let library = DeckLibrary(folder: root)
    let mine = Deck(name: "Fuoco")
    library.insert(mine)
    library.saveGame(try GameLog(text(), timeZone: utc).game(deck: mine.id))
    library.trash(try #require(library.deck(mine.id)))
    let recovered = library.recover(try #require(library.backups().first { $0.reason == .deleted }))
    #expect(library.games.map(\.deckID) == [recovered.id])
}
