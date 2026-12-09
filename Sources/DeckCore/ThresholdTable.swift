import Foundation

/// Tabella delle probabilità di soglia di un mazzo: una colonna per numero di siti in gioco, una riga per
/// requisito. Le prime due righe riassumono il mazzo; le altre sono le soglie chieste dalle carte dello Spellbook.
public struct ThresholdTable: Sendable {
    public enum Kind: Hashable, Sendable {
        /// La soglia più alta di ogni elemento, tutte insieme.
        case allThresholds
        /// Le carte che costano quanto i siti in gioco: si possono lanciare appena si può pagarle?
        case castAtCost
        /// La soglia di almeno una carta dello Spellbook.
        case threshold
    }

    public struct Row: Identifiable, Hashable, Sendable {
        public var kind: Kind
        /// Solo soglia, senza costo. Vuoto per `castAtCost`.
        public var requirement: ThresholdRequirement
        /// Un valore per colonna; nil se non ha senso (nessuna carta di quel costo).
        public var values: [Double?]
        public var id: String { "\(kind)/\(requirement.label)" }
    }

    public static let maxSites = 10

    /// I numeri di siti in gioco delle colonne: da 1 al più piccolo fra `maxSites` e i siti dell'Atlas.
    public let sites: [Int]
    public let rows: [Row]

    public init(deck: Deck, catalog: CardCatalog, maxSites: Int = maxSites) {
        let profile = AtlasProfile(deck: deck, catalog: catalog)
        let sites = ThresholdOdds.chartRange(for: profile, limit: maxSites).map(Array.init) ?? []
        self.sites = sites

        var copies: [String: Int] = [:]
        for entry in deck.entries where entry.zone == .spellbook { copies[entry.card, default: 0] += entry.count }
        let cards = copies.compactMap { slug, count in catalog[slug].map { ($0, count) } }
        guard !sites.isEmpty, !cards.isEmpty else {
            rows = []
            return
        }

        func odds(_ requirement: ThresholdRequirement) -> [Double?] {
            sites.map { ThresholdOdds.probability(of: requirement, sites: $0, in: profile) }
        }
        func onlyThreshold(_ card: Card) -> ThresholdRequirement {
            ThresholdRequirement(threshold: ThresholdRequirement(card: card).threshold)
        }

        var rows: [Row] = []
        var highest = ThresholdRequirement()
        for (card, _) in cards {
            for element in Element.allCases { highest[element] = max(highest[element], card.threshold(element)) }
        }
        if !highest.threshold.isEmpty {
            rows.append(Row(kind: .allThresholds, requirement: highest, values: odds(highest)))
        }

        // Le carte da 0 contano con un sito: prima non si gioca nulla.
        let atCost: [Double?] = sites.map { count in
            let group = cards.filter { card, _ in card.cost.map { max($0, 1) == count } ?? false }
            let total = group.reduce(0) { $0 + $1.1 }
            guard total > 0 else { return nil }
            return group.reduce(0.0) { sum, item in
                sum + Double(item.1) * ThresholdOdds.probability(
                    of: onlyThreshold(item.0), sites: count, in: profile)
            } / Double(total)
        }
        rows.append(Row(kind: .castAtCost, requirement: ThresholdRequirement(), values: atCost))

        let distinct = Set(cards.map { onlyThreshold($0.0) }).filter { !$0.threshold.isEmpty }
        func key(_ r: ThresholdRequirement) -> [Int] {
            // Prima le soglie più basse, poi quelle di un solo elemento, poi per ordine degli elementi.
            [r.pips, r.threshold.count] + Element.allCases.map { -r[$0] }
        }
        for requirement in distinct.sorted(by: { key($0).lexicographicallyPrecedes(key($1)) }) {
            rows.append(Row(kind: .threshold, requirement: requirement, values: odds(requirement)))
        }
        self.rows = rows
    }
}
