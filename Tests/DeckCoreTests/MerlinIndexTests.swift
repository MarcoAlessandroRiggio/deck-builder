import Testing
@testable import DeckCore

private func card(_ slug: String, type: String, cost: Int? = 2, air: Int = 0, fire: Int = 0) -> Card {
    Card(
        name: slug, slug: slug,
        engine: .init(
            type: type, category: type == "Site" ? "Site" : "Spell", rarity: "Ordinary", rules: nil, cost: cost,
            attack: nil, defense: nil, life: nil, water: 0, earth: 0, fire: fire, air: air, elements: [],
            subtypes: [], keywords: []),
        printings: [])
}

private let catalog = CardCatalog(cards: [
    card("merlin", type: "Minion", cost: 3, air: 3),
    card("zap", type: "Magic", air: 1),
    card("fireball", type: "Magic", fire: 1),
    card("meteor", type: "Magic", cost: 7, air: 1),
    card("grunt", type: "Minion"),
    card("sky", type: "Site", cost: nil, air: 1),
    card("lava", type: "Site", cost: nil, fire: 1),
])

private func deck(_ spells: [String: Int], sites: [String: Int] = ["sky": 30]) -> Deck {
    var deck = Deck(name: "Prova")
    deck.entries = spells.map { DeckEntry(card: $0.key, zone: .spellbook, count: $0.value) }
        + sites.map { DeckEntry(card: $0.key, zone: .atlas, count: $0.value) }
    return deck
}

@Test func airDeckFullOfMagicCanPlayMerlin() throws {
    let index = try #require(MerlinIndex(deck: deck(["zap": 21, "grunt": 39]), catalog: catalog))
    #expect(index.access == 1)
    #expect(abs(index.share - 0.35) < 1e-9)
    #expect(index.score == 100)
    #expect(index.verdict == .playable)
    #expect(!index.inDeck)
}

@Test func fewMagicsMakeMerlinBorderlineOrBad() throws {
    let limit = try #require(MerlinIndex(deck: deck(["zap": 15, "grunt": 45]), catalog: catalog))
    #expect(limit.verdict == .borderline)
    #expect(limit.score == 71)
    let bad = try #require(MerlinIndex(deck: deck(["zap": 6, "grunt": 54]), catalog: catalog))
    #expect(bad.verdict == .unplayable)
}

@Test func withoutAirThresholdMerlinIsNotPlayable() throws {
    let index = try #require(MerlinIndex(deck: deck(["zap": 30, "grunt": 30], sites: ["lava": 30]), catalog: catalog))
    #expect(index.access == 0)
    #expect(index.share == 0)
    #expect(index.score == 0)
    #expect(index.verdict == .unplayable)
}

@Test func magicsOffColourCountOnlyWhenTheirThresholdIsThere() throws {
    let sites = ["sky": 27, "lava": 3]
    let index = try #require(MerlinIndex(deck: deck(["fireball": 30, "grunt": 30], sites: sites), catalog: catalog))
    #expect(index.accessVerdict == .playable)
    #expect(index.magics == 30)
    #expect(index.share > 0)
    #expect(index.share < 0.25)
}

@Test func expensiveMagicsAreCountedWithMoreSites() throws {
    let index = try #require(MerlinIndex(deck: deck(["meteor": 20, "grunt": 40]), catalog: catalog))
    #expect(abs(index.share - 1.0 / 3) < 1e-9)
}

@Test func merlinItselfIsNotAmongTheNextSpells() throws {
    let index = try #require(MerlinIndex(deck: deck(["merlin": 1, "zap": 20, "grunt": 39]), catalog: catalog))
    #expect(index.inDeck)
    #expect(index.spells == 59)
}

@Test func noIndexWithoutSpellsOrWithoutMerlinInTheCatalog() {
    #expect(MerlinIndex(deck: deck([:]), catalog: catalog) == nil)
    #expect(MerlinIndex(deck: deck(["zap": 4]), catalog: CardCatalog(cards: [])) == nil)
}

@Test func theShareThresholdCanBeChosen() throws {
    let list = deck(["zap": 15, "grunt": 45])
    let easy = try #require(MerlinIndex(deck: list, catalog: catalog, sharePercent: 25))
    #expect(easy.verdict == .playable)
    #expect(easy.score == 100)
    let hard = try #require(MerlinIndex(deck: list, catalog: catalog, sharePercent: 50))
    #expect(hard.verdict == .borderline)
    #expect(hard.score == 50)
    // Sotto il 20% la soglia «al limite» segue quella scelta.
    let low = try #require(MerlinIndex(deck: list, catalog: catalog, sharePercent: 10))
    #expect(low.minimumShare == 0.1)
}

@Test func theShareThresholdMovesInStepsOfFive() {
    #expect(MerlinIndex.sharePercent(35) == 35)
    #expect(MerlinIndex.sharePercent(37) == 35)
    #expect(MerlinIndex.sharePercent(38) == 40)
    #expect(MerlinIndex.sharePercent(0) == 5)
    #expect(MerlinIndex.sharePercent(130) == 100)
}

@Test func theSitesInPlayCanBeChosen() throws {
    let list = deck(["zap": 30, "grunt": 30], sites: ["sky": 15, "lava": 15])
    let few = try #require(MerlinIndex(deck: list, catalog: catalog, sites: 3))
    let standard = try #require(MerlinIndex(deck: list, catalog: catalog))
    let many = try #require(MerlinIndex(deck: list, catalog: catalog, sites: 8))
    #expect(standard.sites == 5)
    #expect(few.access < standard.access && standard.access < many.access)
}

@Test func theSitesInPlayStayInRange() {
    #expect(MerlinIndex.sites(1) == 3)
    #expect(MerlinIndex.sites(7) == 7)
    #expect(MerlinIndex.sites(40) == 10)
}
