import Testing
@testable import DeckCore

private func card(_ slug: String, rarity: String, type: String = "Minion") -> Card {
    Card(
        name: slug, slug: slug,
        engine: .init(
            type: type, category: type == "Site" ? "Site" : "Spell", rarity: rarity, rules: nil, cost: 2, attack: nil,
            defense: nil, life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private let catalog = CardCatalog(cards: [
    card("plain", rarity: "Ordinary"), card("elite", rarity: "Elite"), card("unique", rarity: "Unique"),
    card("court", rarity: "Elite", type: "Site"),
])

private func deck(_ spells: [String: Int]) -> Deck {
    var deck = Deck(name: "Prova")
    deck.entries = spells.map { DeckEntry(card: $0.key, zone: .spellbook, count: $0.value) }
    return deck
}

@Test func courtTaxCountsElitesOnceAndUniquesTwice() throws {
    let index = try #require(CourtIndex(deck: deck(["plain": 48, "elite": 8, "unique": 4]), catalog: catalog))
    #expect(index.elites == 8)
    #expect(index.uniques == 4)
    #expect(abs(index.tax - 16.0 / 60) < 1e-9)
    #expect(index.score == 73)
    #expect(index.verdict == .borderline)
}

@Test func courtVerdictsFollowTheTax() throws {
    let light = try #require(CourtIndex(deck: deck(["plain": 45, "elite": 15]), catalog: catalog))
    #expect(light.verdict == .sustainable)
    #expect(light.score == 75)
    let heavy = try #require(CourtIndex(deck: deck(["plain": 30, "unique": 30]), catalog: catalog))
    #expect(heavy.verdict == .unsustainable)
    #expect(heavy.score == 0)
}

@Test func sitesAndOtherZonesDoNotPayTheCourts() throws {
    var list = deck(["plain": 10])
    list.entries += [
        DeckEntry(card: "court", zone: .atlas, count: 2), DeckEntry(card: "unique", zone: .collection, count: 1),
    ]
    let index = try #require(CourtIndex(deck: list, catalog: catalog))
    #expect(index.score == 100)
    #expect(CourtIndex(deck: deck([:]), catalog: catalog) == nil)
}
