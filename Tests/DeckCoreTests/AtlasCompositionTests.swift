import Testing
@testable import DeckCore

private func card(_ slug: String, _ type: String, air: Int = 0, earth: Int = 0, fire: Int = 0, water: Int = 0) -> Card {
    Card(
        name: slug, slug: slug,
        engine: .init(
            type: type, category: type == "Site" ? "Site" : "Spell", rarity: nil, rules: nil, cost: nil, attack: nil,
            defense: nil, life: nil, water: water, earth: earth, fire: fire, air: air, elements: [], subtypes: [],
            keywords: []),
        printings: [])
}

private let catalog = CardCatalog(cards: [
    card("gust", "Magic", air: 1), card("blaze", "Magic", fire: 2),
    card("spire", "Site", air: 1), card("volcano", "Site", fire: 1), card("delta", "Site", air: 1, water: 1),
    card("waste", "Site"), card("valley_of_delight", "Site"),
])

private func composition(spells: [String: Int] = [:], sites: [String: Int] = [:]) -> AtlasComposition {
    var deck = Deck(name: "Prova")
    deck.entries = spells.map { DeckEntry(card: $0.key, zone: .spellbook, count: $0.value) }
        + sites.map { DeckEntry(card: $0.key, zone: .atlas, count: $0.value) }
        + [DeckEntry(card: "volcano", zone: .collection, count: 3), DeckEntry(card: "blaze", zone: .maybeboard, count: 4)]
    return AtlasComposition(deck: deck, catalog: catalog)
}

private func short(_ composition: AtlasComposition) -> [Element] {
    composition.rows.filter(\.isShort).map(\.element)
}

@Test func atlasSitesAreCountedByElement() {
    let atlas = composition(sites: ["spire": 10, "volcano": 6, "delta": 4, "waste": 5, "unknown": 1, "valley_of_delight": 2])
    #expect(atlas.total == 28)
    #expect(atlas.rows.map(\.element) == Element.allCases)
    #expect(atlas.rows.map(\.sites) == [14, 0, 6, 4])
    #expect(atlas.multiple == 4)
    #expect(atlas.none == 6)
    #expect(atlas.fromText == 2)
    #expect(atlas.share(14) == 0.5)
}

@Test func atlasSharesCompareWhatIsAskedAndGiven() {
    // Chiesti 10 Aria e 10 Fuoco; dati 15 Aria e 5 Fuoco.
    let atlas = composition(spells: ["gust": 10, "blaze": 5], sites: ["spire": 15, "volcano": 5])
    #expect(atlas.rows.map(\.askedShare) == [0.5, 0, 0.5, 0])
    #expect(atlas.rows.map(\.givenShare) == [0.75, 0, 0.25, 0])
    #expect(short(atlas) == [.fire])
}

@Test func atlasIsShortFromTenPointsBelow() {
    #expect(short(composition(spells: ["gust": 10, "blaze": 5], sites: ["spire": 12, "volcano": 8])) == [.fire])
    #expect(short(composition(spells: ["gust": 10, "blaze": 5], sites: ["spire": 59, "volcano": 41])).isEmpty)
}

@Test func atlasIsShortWhenNoSiteGivesAnElement() {
    // Il Fuoco è poco più del 3% di ciò che serve, ma nessun sito lo dà.
    #expect(short(composition(spells: ["gust": 60, "blaze": 1], sites: ["spire": 30])) == [.fire])
    #expect(short(composition(spells: ["gust": 1], sites: ["waste": 30])) == [.air])
}

@Test func emptyAtlasIsNeverShort() {
    let atlas = composition(spells: ["gust": 4])
    #expect(atlas.total == 0)
    #expect(atlas.share(0) == 0)
    #expect(short(atlas).isEmpty)
}
