import Foundation

/// Confronto fra due liste, zona per zona: cosa ha «l'altra» rispetto a quella di partenza.
///
/// Si confrontano Avatar, Spellbook, Atlas e Collection; il Maybeboard non fa parte della lista (come
/// nell'esportazione). Una carta passata da una zona all'altra compare in tutte e due.
public struct DeckDiff: Equatable, Sendable {
    public static let zones: [Zone] = [.avatar, .spellbook, .atlas, .collection]

    public struct Row: Equatable, Sendable, Identifiable {
        public var zone: Zone
        public var card: String  // slug
        public var name: String
        public var mine: Int
        public var theirs: Int
        /// Positivo se l'altra lista ha più copie.
        public var delta: Int { theirs - mine }
        /// Con la zona: la stessa carta può avere una riga in più zone, e le righe di una `List` devono
        /// avere identificativi diversi.
        public var id: String { "\(zone.rawValue)/\(card)" }
    }

    public struct Section: Equatable, Sendable, Identifiable {
        public var zone: Zone
        public var rows: [Row]
        /// Le carte di tutta la zona nelle due liste, anche quando `rows` tiene solo le differenze.
        public let mine: Int
        public let theirs: Int
        public var id: Zone { zone }

        init(zone: Zone, rows: [Row]) {
            self.zone = zone
            self.rows = rows
            mine = rows.reduce(0) { $0 + $1.mine }
            theirs = rows.reduce(0) { $0 + $1.theirs }
        }
    }

    /// Le zone con almeno una carta in una delle due liste, con tutte le carte (anche quelle uguali).
    public var sections: [Section]

    public init(_ mine: Deck, _ theirs: Deck, catalog: CardCatalog) {
        sections = Self.zones.compactMap { zone in
            func copies(_ deck: Deck) -> [String: Int] {
                Dictionary(deck.entries.filter { $0.zone == zone }.map { ($0.card, $0.count) }, uniquingKeysWith: +)
            }
            let (a, b) = (copies(mine), copies(theirs))
            let rows = Set(a.keys).union(b.keys)
                .map { Row(zone: zone, card: $0, name: catalog[$0]?.name ?? $0, mine: a[$0] ?? 0, theirs: b[$0] ?? 0) }
                .sorted { ($0.name, $0.card) < ($1.name, $1.card) }
            return rows.isEmpty ? nil : Section(zone: zone, rows: rows)
        }
    }

    /// Copie che l'altra lista ha in più.
    public var added: Int { sections.flatMap(\.rows).reduce(0) { $0 + max(0, $1.delta) } }
    /// Copie che l'altra lista ha in meno.
    public var removed: Int { sections.flatMap(\.rows).reduce(0) { $0 + max(0, -$1.delta) } }
    public var isIdentical: Bool { added == 0 && removed == 0 }

    /// Le sezioni da mostrare: di norma solo le differenze, senza le zone uguali.
    public func visibleSections(includingEqual: Bool) -> [Section] {
        if includingEqual { return sections }
        return sections.compactMap { section in
            var changed = section
            changed.rows.removeAll { $0.delta == 0 }
            return changed.rows.isEmpty ? nil : changed
        }
    }
}
