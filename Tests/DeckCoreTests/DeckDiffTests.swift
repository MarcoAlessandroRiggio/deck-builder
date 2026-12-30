import Foundation
import Testing

@testable import DeckCore

private func card(_ name: String, category: String = "Spell") -> Card {
    Card(
        name: name, slug: name.lowercased(),
        engine: .init(
            type: "Minion", category: category, rarity: "Ordinary", rules: nil, cost: 1, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private let catalog = CardCatalog(cards: [card("Bolt"), card("Axe"), card("Tower", category: "Site")])

private func deck(_ entries: [(String, Zone, Int)]) -> Deck {
    var deck = Deck(name: "x")
    for (slug, zone, count) in entries { deck.adjust(slug, in: zone, by: count) }
    return deck
}

@Test func diffListsCopiesByZone() {
    let diff = DeckDiff(
        deck([("bolt", .spellbook, 4), ("tower", .atlas, 2)]),
        deck([("bolt", .spellbook, 2), ("axe", .spellbook, 3), ("tower", .atlas, 2)]),
        catalog: catalog)

    #expect(diff.sections.map(\.zone) == [.spellbook, .atlas])
    #expect(diff.sections[0].rows.map(\.name) == ["Axe", "Bolt"])
    #expect(diff.sections[0].rows.map(\.delta) == [3, -2])
    #expect(diff.sections[0].mine == 4)
    #expect(diff.sections[0].theirs == 5)
    #expect(diff.added == 3)
    #expect(diff.removed == 2)
    #expect(diff.visibleSections(includingEqual: false).map(\.zone) == [.spellbook])
    #expect(diff.visibleSections(includingEqual: true).map(\.zone) == [.spellbook, .atlas])
}

@Test func zoneTotalsCountTheWholeZoneWhenEqualCardsAreHidden() {
    let diff = DeckDiff(
        deck([("bolt", .spellbook, 4), ("axe", .spellbook, 3)]),
        deck([("bolt", .spellbook, 4), ("axe", .spellbook, 1)]),
        catalog: catalog)
    let shown = diff.visibleSections(includingEqual: false)

    #expect(shown[0].rows.map(\.card) == ["axe"])
    #expect(shown[0].mine == 7 && shown[0].theirs == 5)
}

@Test func diffShowsCardMovedBetweenZonesInBoth() {
    let diff = DeckDiff(
        deck([("bolt", .spellbook, 1)]), deck([("bolt", .collection, 1)]), catalog: catalog)

    #expect(diff.sections.map(\.zone) == [.spellbook, .collection])
    let ids = diff.sections.flatMap(\.rows).map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(diff.added == 1)
    #expect(diff.removed == 1)
    #expect(!diff.isIdentical)
}

@Test func diffIgnoresMaybeboard() {
    let diff = DeckDiff(
        deck([("bolt", .spellbook, 2), ("axe", .maybeboard, 1)]), deck([("bolt", .spellbook, 2)]), catalog: catalog)

    #expect(diff.isIdentical)
    #expect(diff.visibleSections(includingEqual: false).isEmpty)
}

@Test func diffAgainstPastedList() {
    let pasted = Decklist.parse("3 Bolt\n\nSideboard\n1 Axe", name: "x", catalog: catalog)
    let diff = DeckDiff(deck([("bolt", .spellbook, 3)]), pasted.deck, catalog: catalog)

    #expect(diff.visibleSections(includingEqual: false).map(\.zone) == [.collection])
    #expect(diff.added == 1)
}

@Test func comparisonAgainstAnotherDeckExcludesTheStartingOne() {
    let a = deck([("bolt", .spellbook, 2)])
    let b = deck([("bolt", .spellbook, 1)])
    var comparison = Comparison(deckID: a.id)
    comparison.otherID = a.id
    #expect(comparison.candidates(among: [a, b]).map(\.id) == [b.id])
    #expect(comparison.diff(among: [a, b], catalog: catalog) == nil)

    comparison.otherID = b.id
    #expect(comparison.diff(among: [a, b], catalog: catalog)?.removed == 1)
}

@Test func comparisonAgainstPastedTextIgnoresUnknownLines() {
    let a = deck([("bolt", .spellbook, 2)])
    var comparison = Comparison(deckID: a.id)
    comparison.source = .text
    #expect(comparison.diff(among: [a], catalog: catalog) == nil)

    comparison.text = "3 Bolt\n1 Nessuna Carta"
    #expect(comparison.unknown(catalog: catalog) == ["1 Nessuna Carta"])
    #expect(comparison.diff(among: [a], catalog: catalog)?.added == 1)
}

@Test func comparisonWithLinkWaitsForTheDownloadAndForgetsItWhenTextChanges() {
    let a = deck([("bolt", .spellbook, 2)])
    var comparison = Comparison(deckID: a.id)
    comparison.source = .text
    comparison.text = "https://sorcerytcg.com/decks/abc123"
    #expect(comparison.link == "abc123")
    #expect(comparison.diff(among: [a], catalog: catalog) == nil)

    comparison.downloaded = Decklist.parse("4 Bolt", name: "x", catalog: catalog)
    #expect(comparison.diff(among: [a], catalog: catalog)?.added == 2)
    comparison.textChanged()
    #expect(comparison.diff(among: [a], catalog: catalog) == nil)
}

@Test func aCardThatCannotBeReadDoesNotLoseTheCatalog() throws {
    let good = try JSONEncoder().encode([card("Bolt"), card("Axe")])
    var list = try #require(JSONSerialization.jsonObject(with: good) as? [[String: Any]])
    list.insert(["name": "Rotta", "slug": 5], at: 1)
    let mixed = try JSONSerialization.data(withJSONObject: list)
    #expect(try CardCatalog.decode(mixed).cards.map(\.name) == ["Axe", "Bolt"])

    // Se non se ne legge nessuna il formato è cambiato: errore, e si tiene il catalogo che c'era.
    let broken = try JSONSerialization.data(withJSONObject: [["name": "Rotta"], ["slug": 1]])
    #expect(throws: (any Error).self) { try CardCatalog.decode(broken) }
    #expect(try CardCatalog.decode(Data("[]".utf8)).cards.isEmpty)
}
