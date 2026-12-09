import Foundation

/// Ciò che serve per lanciare una carta: soglia per elemento e costo (un mana per sito in gioco).
public struct ThresholdRequirement: Hashable, Sendable {
    public var threshold: [Element: Int]
    public var cost: Int

    public init(threshold: [Element: Int] = [:], cost: Int = 0) {
        self.threshold = threshold.filter { $0.value > 0 }
        self.cost = max(cost, 0)
    }

    /// La soglia e il costo stampati sulla carta (il testo è ignorato).
    public init(card: Card) {
        self.init(
            threshold: Dictionary(uniqueKeysWithValues: Element.allCases.map { ($0, card.threshold($0)) }),
            cost: card.cost ?? 0)
    }

    public subscript(element: Element) -> Int {
        get { threshold[element] ?? 0 }
        set { threshold[element] = newValue > 0 ? newValue : nil }
    }

    public var isEmpty: Bool { threshold.isEmpty && cost == 0 }

    /// Soglia totale richiesta, sommando gli elementi.
    public var pips: Int { threshold.values.reduce(0, +) }

    /// La soglia a parole, per esempio «1 Terra + 2 Fuoco» (il costo non c'è).
    public var label: String {
        Element.allCases.filter { self[$0] > 0 }.map { "\(self[$0]) \($0.label)" }.joined(separator: " + ")
    }
}

/// I siti dell'Atlas raggruppati per la soglia che danno.
public struct AtlasProfile: Hashable, Sendable {
    public struct Group: Hashable, Sendable {
        /// Soglia data da un sito, nell'ordine di `Element.allCases`.
        public var threshold: [Int]
        public var count: Int
    }

    public private(set) var groups: [Group]

    public var total: Int { groups.reduce(0) { $0 + $1.count } }

    /// `sites`: per ogni sito la soglia data e quante copie ci sono.
    public init(sites: [(threshold: [Element: Int], count: Int)]) {
        var counts: [[Int]: Int] = [:]
        for site in sites where site.count > 0 {
            counts[Element.allCases.map { site.threshold[$0] ?? 0 }, default: 0] += site.count
        }
        groups = counts.map { Group(threshold: $0.key, count: $0.value) }
            .sorted { ($0.threshold.lexicographicallyPrecedes($1.threshold)) }
    }

    /// I siti dell'Atlas del mazzo. Un sito assente dal catalogo conta come sito senza soglia:
    /// occupa comunque un posto nell'Atlas.
    public init(deck: Deck, catalog: CardCatalog) {
        self.init(sites: deck.entries.filter { $0.zone == .atlas }.map { entry in
            let card = catalog[entry.card]
            return (Dictionary(uniqueKeysWithValues: Element.allCases.map { ($0, card?.threshold($0) ?? 0) }),
                    entry.count)
        })
    }
}

/// Probabilità di avere soglia e mana con un certo numero di siti in gioco.
///
/// Modello (prima versione): la mano iniziale ha `openingSites` siti; i siti in gioco sono i primi pescati
/// dall'Atlas, e finché se ne giocano meno di quelli in mano si sceglie il migliore. Ignorati: testo delle
/// carte, altre fonti di soglia (Avatar, artefatti…), ricerche nell'Atlas e mulligan.
public enum ThresholdOdds {
    public static let openingSites = 3
    /// Probabilità che con `sites` siti in gioco si possa pagare `requirement`.
    /// Zero se l'Atlas non ha abbastanza siti o se i siti non bastano per il costo.
    public static func probability(
        of requirement: ThresholdRequirement, sites: Int, in profile: AtlasProfile,
        openingSites: Int = openingSites
    ) -> Double {
        let total = profile.total
        guard sites >= requirement.cost, sites <= total, sites >= 0 else { return 0 }
        let need = Element.allCases.map { requirement[$0] }
        if need.allSatisfy({ $0 == 0 }) { return 1 }
        let seen = min(max(sites, openingSites), total)
        let ways = seen == sites
            ? allPlayed(need: need, drawn: seen, groups: profile.groups)
            : bestOfHand(need: need, drawn: seen, played: sites, groups: profile.groups)
        return min(1, ways / binomial(total, seen))
    }

    /// Soglia massima e costo massimo proposti dagli stepper del calcolatore.
    public static let maxThreshold = 6
    public static let maxCost = 12

    /// I valori dello stepper dei siti in gioco: da 1 ai siti dell'Atlas (almeno 1, anche con l'Atlas vuoto).
    public static func siteRange(for profile: AtlasProfile) -> ClosedRange<Int> { 1...max(profile.total, 1) }

    /// I siti in gioco da usare quando l'Atlas è cambiato: `wanted` riportato dentro `siteRange`.
    public static func sitesInPlay(_ wanted: Int, for profile: AtlasProfile) -> Int {
        let range = siteRange(for: profile)
        return min(max(wanted, range.lowerBound), range.upperBound)
    }

    /// I numeri di siti da mostrare nel grafico: da 1 al più piccolo fra `limit` e i siti dell'Atlas.
    public static func chartRange(for profile: AtlasProfile, limit: Int = 12) -> ClosedRange<Int>? {
        let upper = min(profile.total, limit)
        return upper >= 1 ? 1...upper : nil
    }

    /// Le carte dello Spellbook, una volta sola e in ordine di nome: le propone il calcolatore.
    public static func spellbookCards(in deck: Deck, catalog: CardCatalog) -> [Card] {
        let slugs = Set(deck.entries.filter { $0.zone == .spellbook }.map(\.card))
        return catalog.cards.filter { slugs.contains($0.slug) }
    }

    // MARK: Calcolo

    /// Combinazioni di `drawn` siti la cui soglia totale copre `need`. Programmazione dinamica sui gruppi:
    /// lo stato è (siti presi, soglia accumulata fermata a quella richiesta).
    private static func allPlayed(need: [Int], drawn: Int, groups: [AtlasProfile.Group]) -> Double {
        struct State: Hashable {
            var taken: Int
            var have: [Int]
        }
        var states: [State: Double] = [State(taken: 0, have: need.map { _ in 0 }): 1]
        for group in groups {
            var next: [State: Double] = [:]
            for (state, ways) in states {
                for take in 0...min(group.count, drawn - state.taken) {
                    let have = zip(state.have, zip(group.threshold, need)).map { min($0 + $1.0 * take, $1.1) }
                    next[State(taken: state.taken + take, have: have), default: 0]
                        += ways * binomial(group.count, take)
                }
            }
            states = next
        }
        return states.filter { $0.key.taken == drawn && $0.key.have == need }.values.reduce(0, +)
    }

    /// Combinazioni di `drawn` siti in mano fra cui se ne possono scegliere `played` che coprono `need`.
    /// Serve solo con pochi siti in mano: le enumera tutte.
    private static func bestOfHand(need: [Int], drawn: Int, played: Int, groups: [AtlasProfile.Group]) -> Double {
        var total = 0.0
        func visit(_ index: Int, _ hand: [Int], _ left: Int, _ ways: Double) {
            if index == groups.count {
                if left == 0, canChoose(played, from: hand, groups: groups, need: need) { total += ways }
                return
            }
            for take in 0...min(groups[index].count, left) {
                visit(index + 1, hand + [take], left - take, ways * binomial(groups[index].count, take))
            }
        }
        visit(0, [], drawn, 1)
        return total
    }

    private static func canChoose(_ played: Int, from hand: [Int], groups: [AtlasProfile.Group], need: [Int]) -> Bool {
        func search(_ index: Int, _ left: Int, _ have: [Int]) -> Bool {
            if zip(have, need).allSatisfy({ $0 >= $1 }) { return true }
            guard index < hand.count, left > 0 else { return false }
            for take in stride(from: min(hand[index], left), through: 0, by: -1) {
                let next = zip(have, groups[index].threshold).map { $0 + $1 * take }
                if search(index + 1, left - take, next) { return true }
            }
            return false
        }
        return search(0, played, need.map { _ in 0 })
    }

    static func binomial(_ n: Int, _ k: Int) -> Double {
        guard k >= 0, k <= n else { return 0 }
        let k = min(k, n - k)
        var result = 1.0
        for i in 0..<k { result = result * Double(n - i) / Double(i + 1) }
        return result.rounded()
    }
}
