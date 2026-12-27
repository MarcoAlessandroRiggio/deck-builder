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

// MARK: Siti dal testo e mulligan

/// Un sito per il controllo a forza bruta: soglia stampata o come la dà il testo.
private struct TestSite {
    var threshold: [Element: Int] = [:]
    var kind: SiteKind = .printed
}

private func profile(_ sites: [TestSite]) -> AtlasProfile {
    AtlasProfile(kinds: sites.map { (threshold: $0.threshold, kind: $0.kind, count: 1) })
}

/// Tutti i sottoinsiemi di `size` indici presi da `items`.
private func subsets(_ size: Int, of items: [Int]) -> [[Int]] {
    if size == 0 { return [[]] }
    guard let first = items.first else { return [] }
    let rest = Array(items.dropFirst())
    return subsets(size - 1, of: rest).map { [first] + $0 } + subsets(size, of: rest)
}

/// Copre il requisito provando ogni elemento per Valley of Delight e ogni sito da copiare per Mirror Realm.
private func covers(_ chosen: [Int], _ sites: [TestSite], _ r: ThresholdRequirement) -> Bool {
    let printed = chosen.filter { sites[$0].kind == .printed }.map { sites[$0].threshold }
    let valleys = chosen.filter { sites[$0].kind == .anyElement }.count
    let mirrors = chosen.filter { sites[$0].kind == .mirror }.count
    // Ciò che un Mirror Realm può diventare: un sito stampato o un'altra Valley.
    let copies: [[Element: Int]?] = printed.map { $0 } + (valleys > 0 ? [nil] : [])
    func check(_ have: [Element: Int], _ wild: Int, _ mirrorsLeft: Int) -> Bool {
        if mirrorsLeft > 0, !copies.isEmpty {
            return copies.contains { copy in
                guard let copy else { return check(have, wild + 1, mirrorsLeft - 1) }
                return check(have.merging(copy, uniquingKeysWith: +), wild, mirrorsLeft - 1)
            }
        }
        if wild > 0 {
            return Element.allCases.contains { e in check(have.merging([e: 1], uniquingKeysWith: +), wild - 1, 0) }
        }
        return Element.allCases.allSatisfy { (have[$0] ?? 0) >= r[$0] }
    }
    let base = printed.reduce(into: [Element: Int]()) { $0.merge($1, uniquingKeysWith: +) }
    return check(base, valleys, mirrors)
}

@Test func valleyAndMirrorMatchEveryPossibleDraw() {
    let sites = [
        TestSite(threshold: [.fire: 1]), TestSite(threshold: [.fire: 1]), TestSite(threshold: [.water: 1]),
        TestSite(threshold: [.fire: 1, .air: 1]), TestSite(), TestSite(kind: .anyElement),
        TestSite(kind: .anyElement), TestSite(kind: .mirror),
    ]
    let requirements = [
        need([.fire: 2]), need([.fire: 3]), need([.fire: 1, .water: 1]), need([.water: 2]), need([.earth: 1]),
        need([.fire: 2, .air: 2]), need([.earth: 2, .water: 1], cost: 4), need([.fire: 4]),
    ]
    let all = Array(sites.indices)
    for r in requirements {
        for played in 1...sites.count {
            let hands = subsets(max(played, 3), of: all)
            let good = played < r.cost ? 0 : hands.filter { hand in
                subsets(played, of: hand).contains { covers($0, sites, r) }
            }.count
            let p = ThresholdOdds.probability(of: r, sites: played, in: profile(sites))
            #expect(close(p, Double(good) / Double(hands.count)), "requisito \(r), \(played) siti")
        }
    }
}

@Test func valleyGivesTheElementThatIsMissing() {
    // Atlas di 4 siti: una Valley e tre fuochi. Per un'acqua serve la Valley fra i 3 in mano.
    let atlas = profile([TestSite(kind: .anyElement)] + Array(repeating: TestSite(threshold: [.fire: 1]), count: 3))
    #expect(close(ThresholdOdds.probability(of: need([.water: 1]), sites: 1, in: atlas), 3.0 / 4.0))
    // Con tutti in gioco, la Valley fa il quarto fuoco.
    #expect(close(ThresholdOdds.probability(of: need([.fire: 4]), sites: 4, in: atlas), 1))
}

@Test func mirrorRealmCopiesTheBestSiteOrGivesNothing() {
    let mirror = TestSite(kind: .mirror)
    // Mirror, un fuoco e due siti incolori; due siti in gioco scelti fra i tre in mano.
    let atlas = profile([mirror, TestSite(threshold: [.fire: 1]), TestSite(), TestSite()])
    // 2 fuochi: servono in mano sia il Mirror sia il fuoco (2 mani su 4).
    #expect(close(ThresholdOdds.probability(of: need([.fire: 2]), sites: 2, in: atlas), 0.5))
    // Con solo siti incolori il Mirror non dà nulla.
    let colourless = profile([mirror, TestSite(), TestSite(), TestSite()])
    #expect(ThresholdOdds.probability(of: need([.fire: 1]), sites: 4, in: colourless) == 0)
    // Copia il sito migliore: un sito Fuoco+Acqua basta, con il Mirror, per 2 Fuoco e 2 Acqua.
    let dual = profile([mirror, TestSite(threshold: [.fire: 1, .water: 1]), TestSite(threshold: [.fire: 1])])
    #expect(close(ThresholdOdds.probability(of: need([.fire: 2, .water: 2]), sites: 3, in: dual), 1))
}

@Test func theDeckProfileCountsTheTextSites() {
    let valley = site("Valley of Delight")
    let mirror = site("Mirror Realm")
    let volcano = site("Volcano", fire: 1)
    let catalog = CardCatalog(cards: [valley, mirror, volcano])
    var deck = Deck(name: "D")
    deck.add(volcano, to: .atlas, count: 3)
    deck.add(valley, to: .atlas, count: 2)
    deck.add(mirror, to: .atlas)
    deck.add(mirror, to: .maybeboard)
    let atlas = AtlasProfile(deck: deck, catalog: catalog)
    #expect(atlas.total == 6)
    #expect(atlas.groups.first { $0.kind == .anyElement }?.count == 2)
    #expect(atlas.groups.first { $0.kind == .mirror }?.count == 1)
    #expect(ThresholdOdds.textSites(in: deck, catalog: catalog).map(\.name) == ["Mirror Realm", "Valley of Delight"])
    // Con tutti e 6 in gioco: 3 fuochi stampati, 2 Valley, e il Mirror che copia un fuoco.
    #expect(close(ThresholdOdds.probability(of: need([.fire: 6]), sites: 6, in: atlas), 1))
    #expect(ThresholdOdds.probability(of: need([.fire: 7]), sites: 6, in: atlas) == 0)
}

@Test func mulliganSwapsAUselessSiteForTheMissingOne() {
    // Un fuoco e tre siti incolori: senza mulligan il fuoco è in mano 3 volte su 4; cambiando un sito arriva sempre.
    let atlas = profile([TestSite(threshold: [.fire: 1]), TestSite(), TestSite(), TestSite()])
    #expect(close(ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: atlas), 0.75))
    for k in 1...3 {
        #expect(close(ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: atlas, mulligan: k), 1))
    }
}

/// Mulligan a forza bruta: ogni mano iniziale, la scelta dei siti da tenere fatta a mano per un requisito di un
/// fuoco e un'acqua (si tiene un fuoco e un'acqua, se ci sono, poi i siti colorati, poi gli incolori), ogni pescata.
@Test func mulliganMatchesEveryPossibleDraw() {
    let sites = Array(repeating: TestSite(threshold: [.fire: 1]), count: 3)
        + Array(repeating: TestSite(threshold: [.water: 1]), count: 2) + Array(repeating: TestSite(), count: 4)
    let r = need([.fire: 1, .water: 1])
    let all = Array(sites.indices)
    func useful(_ i: Int) -> Bool { !sites[i].threshold.isEmpty }

    for k in 0...3 {
        for played in 1...6 {
            let seen = max(played, 3)
            var good = 0.0
            var cases = 0.0
            for hand in subsets(3, of: all) {
                var kept: [Int] = []
                for element in [Element.fire, .water] {
                    if let i = hand.first(where: { sites[$0].threshold[element] != nil }) { kept.append(i) }
                }
                let rest = hand.filter { !kept.contains($0) }.sorted { useful($0) && !useful($1) }
                kept += rest.prefix(max(0, 3 - k - kept.count))
                let pool = all.filter { !hand.contains($0) }
                for drawn in subsets(seen - kept.count, of: pool) {
                    let cards = kept + drawn
                    let ok = played == seen ? covers(cards, sites, r)
                        : subsets(played, of: cards).contains { covers($0, sites, r) }
                    // Ogni mano iniziale pesa allo stesso modo, qualunque sia il numero di pescate.
                    let weight = 1.0 / ThresholdOdds.binomial(pool.count, seen - kept.count)
                    good += ok ? weight : 0
                }
                cases += 1
            }
            let p = ThresholdOdds.probability(of: r, sites: played, in: profile(sites), mulligan: k)
            #expect(close(p, good / cases), "mulligan \(k), \(played) siti")
        }
    }
}

@Test func mulliganNeverLowersTheOdds() {
    let atlas = AtlasProfile(kinds: [
        (threshold: [.fire: 1], kind: .printed, count: 8), (threshold: [.water: 1], kind: .printed, count: 6),
        (threshold: [.fire: 1, .water: 1], kind: .printed, count: 2), (threshold: [.earth: 1], kind: .printed, count: 8),
        (threshold: [:], kind: .anyElement, count: 2), (threshold: [:], kind: .mirror, count: 1),
        (threshold: [:], kind: .printed, count: 3),
    ])
    for r in [need([.fire: 2]), need([.fire: 1, .water: 1]), need([.water: 3]), need([.fire: 2, .water: 2, .earth: 1])] {
        for sites in 1...8 {
            var previous = ThresholdOdds.probability(of: r, sites: sites, in: atlas)
            #expect(previous == ThresholdOdds.probability(of: r, sites: sites, in: atlas, mulligan: 0))
            for k in 1...ThresholdOdds.maxMulligan {
                let p = ThresholdOdds.probability(of: r, sites: sites, in: atlas, mulligan: k)
                #expect(p >= previous - 1e-12, "requisito \(r.label), \(sites) siti, mulligan \(k)")
                previous = p
            }
        }
    }
}

@Test func theTableAppliesTheMulligan() {
    let volcano = site("Volcano", fire: 1)
    let spring = site("Spring", water: 1)
    let imp = card("Fire Imp", cost: 1, fire: 1)
    let squid = card("Squid", cost: 3, fire: 1, water: 2)
    let catalog = CardCatalog(cards: [volcano, spring, imp, squid])
    var deck = Deck(name: "D")
    deck.add(volcano, to: .atlas, count: 10)
    deck.add(spring, to: .atlas, count: 20)
    deck.add(imp, to: .spellbook, count: 4)
    deck.add(squid, to: .spellbook, count: 2)
    let table = ThresholdTable(deck: deck, catalog: catalog, mulligan: 2)
    #expect(table.mulligan == 2)
    for row in table.rows where row.kind != .castAtCost {
        for (column, sites) in table.sites.enumerated() {
            let expected = ThresholdOdds.probability(of: row.requirement, sites: sites, in: fireAndWater, mulligan: 2)
            #expect(row.values[column].map { close($0, expected) } == true)
        }
    }
    let atCost = table.rows.first { $0.kind == .castAtCost }!.values
    #expect(atCost[0].map {
        close($0, ThresholdOdds.probability(of: need([.fire: 1]), sites: 1, in: fireAndWater, mulligan: 2))
    } == true)
    // Con il mulligan la tabella non va mai sotto quella senza.
    let plain = ThresholdTable(deck: deck, catalog: catalog)
    for (a, b) in zip(table.rows, plain.rows) {
        for (x, y) in zip(a.values, b.values) { #expect((x ?? 0) >= (y ?? 0) - 1e-12) }
    }
}

@Test func manySiteCountsAtOnceMatchOneAtATime() {
    let atlas = AtlasProfile(kinds: [
        (threshold: [.fire: 1], kind: .printed, count: 9), (threshold: [.water: 1], kind: .printed, count: 7),
        (threshold: [.fire: 1, .water: 1], kind: .printed, count: 3), (threshold: [:], kind: .anyElement, count: 2),
        (threshold: [:], kind: .mirror, count: 1), (threshold: [:], kind: .printed, count: 3),
    ])
    let r = need([.fire: 2, .water: 2], cost: 3)
    for k in 0...3 {
        let all = ThresholdOdds.probabilities(of: r, sites: [0, 1, 2, 3, 5, 8, 25, 26], in: atlas, mulligan: k)
        let one = [0, 1, 2, 3, 5, 8, 25, 26].map { ThresholdOdds.probability(of: r, sites: $0, in: atlas, mulligan: k) }
        #expect(all == one)
        #expect(all[0] == 0 && all[1] == 0 && all[7] == 0)
    }
}

@Test func theCalculatorComparesEachMulligan() {
    let values = ThresholdOdds.probabilities(of: need([.fire: 2]), sites: 3, in: fireAndWater, mulligans: [0, 1, 2, 3])
    #expect(values.count == 4)
    #expect(values[0] == ThresholdOdds.probability(of: need([.fire: 2]), sites: 3, in: fireAndWater))
    #expect(values[3] == ThresholdOdds.probability(of: need([.fire: 2]), sites: 3, in: fireAndWater, mulligan: 3))
    #expect(values[1] > values[0])
    #expect(ThresholdOdds.mulliganLabel(0) == "Nessun mulligan")
    #expect(ThresholdOdds.mulliganLabel(1) == "1 sito")
    #expect(ThresholdOdds.mulliganLabel(3) == "3 siti")
    #expect(!ThresholdOdds.modelSummary(textSites: []).contains("Contati dal testo"))
    #expect(ThresholdOdds.modelSummary(textSites: ["Mirror Realm", "Valley of Delight"])
        .hasSuffix("Contati dal testo in questo mazzo: Mirror Realm, Valley of Delight."))
}

@Test func tableHighlightsOnlyWeakValues() {
    #expect(ThresholdTable.weakness(0) == 0)
    #expect(ThresholdTable.weakness(0.75) == 0)
    #expect(ThresholdTable.weakness(0.99) == 0)
    let low = ThresholdTable.weakness(0.2)
    let lessLow = ThresholdTable.weakness(0.6)
    #expect(low > lessLow && lessLow > 0)
}
