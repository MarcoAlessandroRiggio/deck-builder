import Foundation

/// Le analytics di due liste, una accanto all'altra (sezione Confronto, Mac e iPhone).
public struct StatsComparison: Sendable {
    /// Una misura delle due liste. `delta` è «altra − mia», come nel confronto delle carte.
    public struct Metric: Identifiable, Sendable {
        public var title: String
        public var mine: Double
        public var theirs: Double
        /// Con decimali (la media del costo) o intera.
        public var isDecimal = false
        public var id: String { title }
        public var delta: Double { theirs - mine }
        public var isEqual: Bool { abs(delta) < 0.005 }
    }

    public struct Section: Identifiable, Sendable {
        public var title: String
        public var metrics: [Metric]
        public var id: String { title }
    }

    public let sections: [Section]
    /// I controlli Constructed di ciascuna lista.
    public let mineIssues: [String]
    public let theirIssues: [String]

    public init(_ mine: Deck, _ theirs: Deck, catalog: CardCatalog) {
        let a = DeckStats(deck: mine, catalog: catalog)
        let b = DeckStats(deck: theirs, catalog: catalog)
        func metric(_ title: String, _ x: Int, _ y: Int) -> Metric {
            Metric(title: title, mine: Double(x), theirs: Double(y))
        }

        var result: [Section] = []
        result.append(Section(title: "Carte", metrics: [Zone.spellbook, .atlas, .collection].map {
            metric($0.label, mine.total(in: $0), theirs.total(in: $0))
        }))
        result.append(Section(title: "Curva di mana", metrics: [
            Metric(title: "Costo medio", mine: a.averageCost, theirs: b.averageCost, isDecimal: true)
        ] + (0..<8).map { cost in
            metric(cost == 7 ? "Costo 7+" : "Costo \(cost)", a.manaCurve[cost] ?? 0, b.manaCurve[cost] ?? 0)
        }))
        let types = Set(a.types.keys).union(b.types.keys).sorted()
        result.append(Section(title: "Tipi nello Spellbook", metrics: types.map {
            metric($0, a.types[$0] ?? 0, b.types[$0] ?? 0)
        }))
        for element in Element.allCases {
            result.append(Section(title: element.label, metrics: [
                metric("Carte", a.elementCards[element] ?? 0, b.elementCards[element] ?? 0),
                metric("Soglia max", a.maxThreshold[element] ?? 0, b.maxThreshold[element] ?? 0),
                metric("Dai siti", a.siteThreshold[element] ?? 0, b.siteThreshold[element] ?? 0),
            ]))
        }
        sections = result
        mineIssues = DeckRules.issues(for: mine, catalog: catalog)
        theirIssues = DeckRules.issues(for: theirs, catalog: catalog)
    }

    /// Le sezioni da mostrare: senza le misure uguali (e le sezioni rimaste vuote) se non si chiedono.
    public func visibleSections(includingEqual: Bool) -> [Section] {
        guard !includingEqual else { return sections }
        return sections.compactMap { section in
            let metrics = section.metrics.filter { !$0.isEqual }
            return metrics.isEmpty ? nil : Section(title: section.title, metrics: metrics)
        }
    }
}
