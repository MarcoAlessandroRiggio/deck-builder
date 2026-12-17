import Foundation

public enum Grouping: String, CaseIterable, Sendable, Identifiable {
    case zone, tag, type, cost, element, rarity
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .zone: "Zona"
        case .tag: "Tag"
        case .type: "Tipo"
        case .cost: "Costo"
        case .element: "Elemento"
        case .rarity: "Rarità"
        }
    }
}

public struct DeckGroup: Identifiable, Sendable {
    public struct Item: Identifiable, Sendable {
        public var entry: DeckEntry
        public var card: Card?
        /// Unico anche quando la stessa carta compare in più gruppi (più tag).
        public var id: String
        public var name: String { card?.name ?? entry.card }
    }
    public var title: String
    public var items: [Item]
    /// Quando la sezione è spezzata fra due colonne: il totale dell'intera sezione e se questa è la seconda parte.
    public var wholeCount: Int?
    public var continued = false
    public init(title: String, items: [Item]) {
        self.title = title
        self.items = items
    }
    /// La zona distingue, per esempio, la sezione Avatar da un tag chiamato "Avatar".
    public var id: String { "\(title)|\(items.first?.entry.zone.rawValue ?? "")" }
    public var count: Int { items.reduce(0) { $0 + $1.entry.count } }

    /// Una parte della sezione (per spezzarla fra due colonne): titolo e totale restano quelli dell'intera.
    public func part(_ range: Range<Int>, continued: Bool) -> DeckGroup {
        var part = DeckGroup(title: title, items: Array(items[range]))
        part.wholeCount = wholeCount ?? count
        part.continued = continued
        return part
    }
}

extension Deck {
    public static let untagged = "Senza tag"

    public func grouped(by grouping: Grouping, catalog: CardCatalog) -> [DeckGroup] {
        var buckets: [String: (order: Int, items: [DeckGroup.Item])] = [:]

        for entry in entries {
            let card = catalog[entry.card]
            // Raggruppando per altro che la zona, le carte fuori dal mazzo restano separate.
            let outside = entry.zone == .collection || entry.zone == .maybeboard
            let keys: [(String, Int)]
            if grouping == .zone || outside {
                let order = Zone.allCases.firstIndex(of: entry.zone)!
                keys = [(entry.zone.label, grouping == .zone ? order : 10_000 + order)]
            } else {
                switch grouping {
                case .tag:
                    let assigned = cardTags[entry.card] ?? []
                    keys = assigned.isEmpty
                        ? [(Self.untagged, 9_999)]
                        : assigned.map { ($0, tags.firstIndex(of: $0) ?? 9_998) }
                case .type:
                    keys = [(card?.engine.type ?? "Sconosciuto", 0)]
                case .cost:
                    keys = [card?.cost.map { ("Costo \($0)", $0) } ?? ("Senza costo", 9_999)]
                case .element:
                    let elements = card?.elements ?? []
                    keys = elements.count > 1
                        ? [("Multi-elemento", 10)]
                        : [elements.first.map { ($0.label, Element.allCases.firstIndex(of: $0)!) } ?? ("Neutre", 11)]
                case .rarity:
                    let order = ["Unique", "Elite", "Exceptional", "Ordinary"]
                    let rarity = card?.rarity ?? "Senza rarità"
                    keys = [(rarity, order.firstIndex(of: rarity) ?? 9_999)]
                case .zone:
                    keys = []
                }
            }
            for (title, order) in keys {
                let item = DeckGroup.Item(entry: entry, card: card, id: "\(title)|\(entry.id)")
                buckets[title, default: (order, [])].items.append(item)
            }
        }

        // Un tag senza carte resta una sezione vuota: ci si può comunque trascinare dentro.
        if grouping == .tag {
            for (order, tag) in tags.enumerated() where buckets[tag] == nil { buckets[tag] = (order, []) }
        }

        return buckets
            .sorted { ($0.value.order, $0.key) < ($1.value.order, $1.key) }
            .map { title, bucket in
                DeckGroup(title: title, items: bucket.items.sorted {
                    ($0.card?.cost ?? -1, $0.name) < ($1.card?.cost ?? -1, $1.name)
                })
            }
    }
}

extension Deck {
    /// Zone raggruppate nella parte principale (le sole a cui si applica il raggruppamento per tag).
    public static let mainZones: Set<Zone> = [.avatar, .spellbook]

    /// Il mazzo diviso in due parti: Avatar e Spellbook, poi Atlas, Collection e Maybeboard.
    /// L'Avatar ha sempre la sua sezione in cima, con qualsiasi raggruppamento.
    /// Raggruppando per tag, la seconda parte resta divisa per zona.
    public func sections(by grouping: Grouping, catalog: CardCatalog) -> (main: [DeckGroup], side: [DeckGroup]) {
        let side = Set(Zone.allCases).subtracting(Self.mainZones)
        return (
            groups(in: [.avatar], by: .zone, catalog: catalog) + groups(in: [.spellbook], by: grouping, catalog: catalog),
            groups(in: side, by: grouping == .tag ? .zone : grouping, catalog: catalog))
    }

    /// Il riquadro «Mazzo» di *Aggiungi carte*: l'Avatar, lo Spellbook diviso per tipo e l'Atlas (tutto di siti).
    public func typeSections(catalog: CardCatalog) -> [DeckGroup] {
        groups(in: [.avatar], by: .zone, catalog: catalog)
            + groups(in: [.spellbook], by: .type, catalog: catalog)
            + groups(in: [.atlas], by: .zone, catalog: catalog)
    }

    /// I gruppi delle sole voci che stanno nelle zone indicate.
    public func groups(in zones: Set<Zone>, by grouping: Grouping, catalog: CardCatalog) -> [DeckGroup] {
        var part = self
        part.entries = entries.filter { zones.contains($0.zone) }
        return part.grouped(by: grouping, catalog: catalog)
    }
}
