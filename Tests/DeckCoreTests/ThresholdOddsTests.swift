import Foundation
import Testing
@testable import DeckCore

private func card(
    _ name: String, type: String = "Minion", category: String = "Spell", cost: Int? = 2,
    air: Int = 0, earth: Int = 0, fire: Int = 0, water: Int = 0
) -> Card {
    Card(
        name: name, slug: name.lowercased().replacingOccurrences(of: " ", with: "_"),
        engine: .init(
            type: type, category: category, rarity: "Ordinary", rules: nil, cost: cost, attack: nil, defense: nil,
            life: nil, water: water, earth: earth, fire: fire, air: air, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private func site(_ name: String, air: Int = 0, earth: Int = 0, fire: Int = 0, water: Int = 0) -> Card {
    card(name, type: "Site", category: "Site", cost: nil, air: air, earth: earth, fire: fire, water: water)
}

private func need(_ threshold: [Element: Int], cost: Int = 0) -> ThresholdRequirement {
    ThresholdRequirement(threshold: threshold, cost: cost)
}

private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

/// 10 siti di fuoco e 20 d'acqua.
private let fireAndWater = AtlasProfile(sites: [([.fire: 1], 10), ([.water: 1], 20)])

@Test func oneElementFollowsTheHypergeometricFormula() {
    // Almeno 2 fuochi su 3 siti: (C(10,2)·C(20,1) + C(10,3)) / C(30,3)
    let p = ThresholdOdds.probability(of: need([.fire: 2]), sites: 3, in: fireAndWater)
    #expect(close(p, 1020.0 / 4060.0))
    // Con 4 siti: 1 − P(0 o 1 fuoco)
    let p4 = ThresholdOdds.probability(of: need([.fire: 2]), sites: 4, in: fireAndWater)
    let miss = ThresholdOdds.binomial(20, 4) + 10 * ThresholdOdds.binomial(20, 3)
    #expect(close(p4, 1 - miss / ThresholdOdds.binomial(30, 4)))
}

@Test func withFewerSitesThanTheOpeningHandTheBestOnesArePlayed() {
    // Un sito in gioco ma tre in mano: basta un fuoco fra i tre.
    let one = ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: fireAndWater)
    #expect(close(one, 1 - 1140.0 / 4060.0))
    // Due siti in gioco, un fuoco e un'acqua: i tre in mano non devono essere tutti uguali.
    let two = ThresholdOdds.probability(of: need([.fire: 1, .water: 1]), sites: 2, in: fireAndWater)
    #expect(close(two, 1 - (120.0 + 1140.0) / 4060.0))
    // Senza mano iniziale il primo sito è solo quello pescato.
    let plain = ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: fireAndWater, openingSites: 0)
    #expect(close(plain, 10.0 / 30.0))
}

@Test func costAndAtlasSizeLimitTheSitesInPlay() {
    #expect(ThresholdOdds.probability(of: need([:]), sites: 3, in: fireAndWater) == 1)
    #expect(ThresholdOdds.probability(of: need([:], cost: 4), sites: 3, in: fireAndWater) == 0)
    #expect(ThresholdOdds.probability(of: need([:], cost: 4), sites: 4, in: fireAndWater) == 1)
    #expect(ThresholdOdds.probability(of: need([.fire: 1]), sites: 31, in: fireAndWater) == 0)
    #expect(ThresholdOdds.probability(of: need([.air: 1]), sites: 10, in: fireAndWater) == 0)
    // Tutto l'Atlas in gioco: il fuoco c'è di sicuro.
    #expect(close(ThresholdOdds.probability(of: need([.fire: 10]), sites: 30, in: fireAndWater), 1))
    #expect(ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: AtlasProfile(sites: [])) == 0)
}

/// Confronto con tutte le mani possibili su un Atlas piccolo con siti doppi e senza soglia.
@Test func matchesEveryPossibleDrawOnASmallAtlas() {
    let sites: [[Element: Int]] = [
        [.fire: 1], [.fire: 1], [.water: 1], [.earth: 1], [.fire: 1, .air: 1], [:], [.water: 2],
    ]
    let profile = AtlasProfile(sites: sites.map { ($0, 1) })
    let requirements = [
        need([.fire: 1]), need([.fire: 2]), need([.fire: 1, .water: 1]), need([.water: 2, .air: 1]),
        need([.fire: 2, .water: 2], cost: 4), need([.earth: 1, .air: 1]),
    ]

    /// Tutti i sottoinsiemi di `size` indici fra 0 e `n` − 1.
    func subsets(_ size: Int, of n: Int, from start: Int = 0) -> [[Int]] {
        if size == 0 { return [[]] }
        guard start < n else { return [] }
        return subsets(size - 1, of: n, from: start + 1).map { [start] + $0 } + subsets(size, of: n, from: start + 1)
    }
    func covers(_ chosen: [Int], _ r: ThresholdRequirement) -> Bool {
        Element.allCases.allSatisfy { e in chosen.reduce(0) { $0 + (sites[$1][e] ?? 0) } >= r[e] }
    }

    for r in requirements {
        for played in 1...sites.count {
            let hands = subsets(max(played, 3), of: sites.count)
            let good = played < r.cost ? 0 : hands.filter { hand in
                subsets(played, of: hand.count).contains { covers($0.map { hand[$0] }, r) }
            }.count
            let expected = Double(good) / Double(hands.count)
            let p = ThresholdOdds.probability(of: r, sites: played, in: profile)
            #expect(close(p, expected), "requisito \(r), \(played) siti")
        }
    }
}

@Test func theProfileComesFromTheAtlasOnly() {
    let volcano = site("Volcano", fire: 1)
    let spring = site("Spring", water: 1)
    let catalog = CardCatalog(cards: [volcano, spring])
    var deck = Deck(name: "D")
    deck.add(volcano, to: .atlas, count: 3)
    deck.add(spring, to: .atlas, count: 2)
    deck.add(spring, to: .maybeboard, count: 4)
    deck.entries.append(DeckEntry(card: "unknown_site", zone: .atlas, count: 1))

    let profile = AtlasProfile(deck: deck, catalog: catalog)
    #expect(profile.total == 6)
    // Il sito sconosciuto occupa un posto ma non dà soglia.
    #expect(profile.groups.first { $0.threshold == [0, 0, 0, 0] }?.count == 1)
    #expect(profile.groups.first { $0.threshold == [0, 0, 1, 0] }?.count == 3)
}

@Test func theTableSummarisesTheDeckAndListsEachThresholdOnce() {
    let volcano = site("Volcano", fire: 1)
    let spring = site("Spring", water: 1)
    let imp = card("Fire Imp", cost: 1, fire: 1)
    let torch = card("Torch", cost: 1, fire: 1)
    let wall = card("Wall", cost: 2)
    let squid = card("Squid", cost: 3, water: 2)
    let dragon = card("Dragon", cost: 6, fire: 3)
    let catalog = CardCatalog(cards: [volcano, spring, imp, torch, wall, squid, dragon])
    var deck = Deck(name: "D")
    deck.add(volcano, to: .atlas, count: 10)
    deck.add(spring, to: .atlas, count: 10)
    deck.add(imp, to: .spellbook, count: 4)
    deck.add(torch, to: .spellbook, count: 2)
    deck.add(wall, to: .spellbook, count: 2)
    deck.add(squid, to: .spellbook, count: 1)
    deck.add(dragon, to: .spellbook, count: 1)
    deck.add(card("Ghost", cost: 1, air: 4), to: .maybeboard)

    let table = ThresholdTable(deck: deck, catalog: catalog)
    let profile = AtlasProfile(deck: deck, catalog: catalog)
    func p(_ r: ThresholdRequirement, _ sites: Int) -> Double {
        ThresholdOdds.probability(of: r, sites: sites, in: profile)
    }
    #expect(table.sites == Array(1...10))
    #expect(table.rows.map(\.kind) == [.allThresholds, .castAtCost, .threshold, .threshold, .threshold])

    let all = table.rows[0]
    #expect(all.requirement == need([.fire: 3, .water: 2]))
    #expect(all.values[4] == p(need([.fire: 3, .water: 2]), 5))

    // Una colonna per costo: con 1 sito le carte da 1, con 2 il Wall; senza carte di quel costo, niente valore.
    let atCost = table.rows[1].values
    #expect(atCost[0] == p(need([.fire: 1]), 1))
    #expect(atCost[1] == 1)
    #expect(atCost[2] == p(need([.water: 2]), 3))
    #expect(atCost[3] == nil)
    #expect(atCost[5] == p(need([.fire: 3]), 6))
    #expect(atCost[9] == nil)

    // Una riga per soglia, senza ripetere Fire Imp e Torch, dalla più bassa.
    #expect(table.rows.dropFirst(2).map(\.requirement.label) == ["1 Fuoco", "2 Acqua", "3 Fuoco"])
}

@Test func theCastAtCostRowWeighsCardsByCopies() {
    let volcano = site("Volcano", fire: 1)
    let spring = site("Spring", water: 1)
    let imp = card("Fire Imp", cost: 1, fire: 1)
    let drop = card("Drop", cost: 1, water: 1)
    let catalog = CardCatalog(cards: [volcano, spring, imp, drop])
    var deck = Deck(name: "D")
    deck.add(volcano, to: .atlas, count: 10)
    deck.add(spring, to: .atlas, count: 20)
    deck.add(imp, to: .spellbook, count: 3)
    deck.add(drop, to: .spellbook, count: 1)
    let value = ThresholdTable(deck: deck, catalog: catalog).rows.first { $0.kind == .castAtCost }?.values[0]
    let fire = ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: fireAndWater)
    let water = ThresholdOdds.probability(of: need([.water: 1]), sites: 1, in: fireAndWater)
    #expect(value.flatMap { $0 }.map { close($0, (3 * fire + water) / 4) } == true)
}

@Test func thresholdsAreOrderedByTotalThenSingleElement() {
    let catalog = CardCatalog(cards: [
        site("Volcano", fire: 1), site("Hill", earth: 1),
        card("A", fire: 2), card("B", earth: 1, fire: 1), card("C", earth: 2), card("D", fire: 1), card("E", earth: 1),
    ])
    var deck = Deck(name: "D")
    deck.entries = [DeckEntry(card: "volcano", zone: .atlas, count: 10), DeckEntry(card: "hill", zone: .atlas, count: 10)]
        + ["a", "b", "c", "d", "e"].map { DeckEntry(card: $0, zone: .spellbook, count: 1) }
    let labels = ThresholdTable(deck: deck, catalog: catalog).rows.filter { $0.kind == .threshold }
        .map(\.requirement.label)
    #expect(labels == ["1 Terra", "1 Fuoco", "2 Terra", "2 Fuoco", "1 Terra + 1 Fuoco"])
}

@Test func anEmptyAtlasOrSpellbookGivesAnEmptyTable() {
    let volcano = site("Volcano", fire: 1)
    let imp = card("Fire Imp", cost: 1, fire: 1)
    let catalog = CardCatalog(cards: [volcano, imp])
    var noSites = Deck(name: "D")
    noSites.add(imp, to: .spellbook)
    #expect(ThresholdTable(deck: noSites, catalog: catalog).rows.isEmpty)
    var noSpells = Deck(name: "D")
    noSpells.add(volcano, to: .atlas, count: 4)
    let table = ThresholdTable(deck: noSpells, catalog: catalog)
    #expect(table.sites == [1, 2, 3, 4])
    #expect(table.rows.isEmpty)
}

@Test func theCalculatorOffersEachSpellbookCardOnceByName() {
    let imp = card("Fire Imp", cost: 1, fire: 1)
    let bolt = card("Bolt", cost: 2, fire: 1)
    let volcano = site("Volcano", fire: 1)
    let catalog = CardCatalog(cards: [imp, bolt, volcano])
    var deck = Deck(name: "D")
    deck.add(imp, to: .spellbook, count: 3)
    deck.add(bolt, to: .spellbook)
    deck.add(bolt, to: .maybeboard)
    deck.add(volcano, to: .atlas)
    #expect(ThresholdOdds.spellbookCards(in: deck, catalog: catalog).map(\.name) == ["Bolt", "Fire Imp"])
}

@Test func theChartStopsAtTheAtlasOrTheLimit() {
    #expect(ThresholdOdds.chartRange(for: fireAndWater) == 1...12)
    #expect(ThresholdOdds.chartRange(for: AtlasProfile(sites: [([.fire: 1], 5)])) == 1...5)
    #expect(ThresholdOdds.chartRange(for: AtlasProfile(sites: [])) == nil)
}

@Test func theSiteStepperFollowsTheAtlas() {
    let small = AtlasProfile(sites: [([.fire: 1], 5)])
    #expect(ThresholdOdds.siteRange(for: small) == 1...5)
    #expect(ThresholdOdds.siteRange(for: AtlasProfile(sites: [])) == 1...1)
    #expect(ThresholdOdds.sitesInPlay(8, for: small) == 5)
    #expect(ThresholdOdds.sitesInPlay(0, for: small) == 1)
    #expect(ThresholdOdds.sitesInPlay(3, for: fireAndWater) == 3)
}

@Test func aRequirementDropsZeroesAndKeepsTheCost() {
    var r = ThresholdRequirement(card: card("Imp", cost: 1, fire: 1))
    #expect(r == need([.fire: 1], cost: 1))
    r[.fire] = 0
    #expect(r.threshold.isEmpty)
    #expect(!r.isEmpty)
    #expect(ThresholdRequirement().isEmpty)
    #expect(need([.water: 2, .air: 1, .fire: 3]).label == "1 Aria + 3 Fuoco + 2 Acqua")
    #expect(need([.water: 2, .air: 1]).pips == 3)
}
