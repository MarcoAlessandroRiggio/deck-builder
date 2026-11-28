import Foundation
import Testing
@testable import DeckCore

@Test func recognizesOnlyCuriosaDeckLinks() {
    #expect(Curiosa.deckID(from: " https://sorcerytcg.com/decks/abc123 \n") == "abc123")
    #expect(Curiosa.deckID(from: "https://curiosa.io/decks/abc123?tab=x") == "abc123")
    #expect(Curiosa.deckID(from: "http://sorcerytcg.com/decks/abc123") == nil)
    #expect(Curiosa.deckID(from: "https://esempio.it/decks/abc123") == nil)
    #expect(Curiosa.deckID(from: "https://sorcerytcg.com/cards/abc123") == nil)
    #expect(Curiosa.deckID(from: "4 Lightning Bolt") == nil)
}

/// Pagina ridotta, con la stessa struttura di quella vera: il JSON è dentro stringhe JavaScript.
private func page(_ payload: String) -> String {
    let half = payload.index(payload.startIndex, offsetBy: payload.count / 2)
    return [payload[..<half], payload[half...]].map { chunk in
        let literal = String(decoding: try! JSONEncoder().encode(String(chunk)), as: UTF8.self)
        return "<script>self.__next_f.push([1,\(literal)])</script>"
    }.joined()
}

private func card(_ name: String, category: String) -> Card {
    Card(
        name: name, slug: name.lowercased().replacingOccurrences(of: " ", with: "_"),
        engine: .init(
            type: category, category: category, rarity: nil, rules: nil, cost: nil, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private let catalog = CardCatalog(cards: [
    card("Flamecaller", category: "Avatar"), card("Dark Tower", category: "Site"), card("Bolt", category: "Spell"),
])

@Test func readsNameZonesAndQuantitiesFromThePage() throws {
    func entry(_ board: String, _ quantity: Int, _ slug: String) -> String {
        #"{"board":"\#(board)","quantity":\#(quantity),"card":{"name":"\#(slug)","slug":"\#(slug)","rules":"] } \" ["}}"#
    }
    let entries = [
        entry("Avatar", 1, "flamecaller"), entry("Main", 3, "dark_tower"), entry("Main", 4, "bolt"),
        entry("Sideboard", 2, "bolt"), entry("Main", 1, "sconosciuta"),
    ].joined(separator: ",")
    let payload = #"32:{"json":{"id":"abc","createdAt":"x","updatedAt":"y","name":"Fuoco \"rapido\""}}"#
        + "\n" + #"34:{"decklist":[\#(entries)]}"#

    let result = try Curiosa.parse(html: page(payload), deckID: "abc", catalog: catalog)
    #expect(result.deck.name == "Fuoco \"rapido\"")
    #expect(result.deck.count(of: "flamecaller", in: .avatar) == 1)
    #expect(result.deck.count(of: "dark_tower", in: .atlas) == 3)
    #expect(result.deck.count(of: "bolt", in: .spellbook) == 4)
    #expect(result.deck.count(of: "bolt", in: .collection) == 2)
    #expect(result.unknown == ["1 sconosciuta"])
}

@Test func aPageWithoutADecklistIsReported() {
    #expect(throws: Curiosa.Failure.unreadable) {
        try Curiosa.parse(html: "<html></html>", deckID: "abc", catalog: catalog)
    }
}

/// Con CURIOSA_PAGE=/percorso/pagina.html e SORCERY_CARDS verifica una pagina vera già scaricata.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CURIOSA_PAGE"] != nil))
func readsASavedRealPage() throws {
    let env = ProcessInfo.processInfo.environment
    let real = try CardCatalog.decode(Data(contentsOf: URL(filePath: try #require(env["SORCERY_CARDS"]))))
    let html = try String(contentsOfFile: try #require(env["CURIOSA_PAGE"]), encoding: .utf8)
    let id = try #require(env["CURIOSA_ID"])
    let result = try Curiosa.parse(html: html, deckID: id, catalog: real)
    print("REAL", result.deck.name, result.deck.total(in: .avatar), result.deck.total(in: .spellbook),
          result.deck.total(in: .atlas), result.deck.total(in: .collection), result.unknown)
}
