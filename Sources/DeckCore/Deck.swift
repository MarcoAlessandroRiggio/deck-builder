import Foundation

public enum Zone: String, Codable, CaseIterable, Sendable, Identifiable {
    case avatar, spellbook, atlas, collection, maybeboard
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .avatar: "Avatar"
        case .spellbook: "Spellbook"
        case .atlas: "Atlas"
        case .collection: "Collection"
        case .maybeboard: "Maybeboard"
        }
    }

    public static func natural(for card: Card) -> Zone {
        switch card.engine.category {
        case "Avatar": .avatar
        case "Site": .atlas
        default: .spellbook
        }
    }

    /// Zone in cui la carta può stare.
    public static func allowed(for card: Card) -> [Zone] {
        [natural(for: card), .collection, .maybeboard]
    }
}

public struct DeckEntry: Codable, Hashable, Sendable, Identifiable {
    public var card: String  // slug
    public var zone: Zone
    public var count: Int

    public var id: String { "\(zone.rawValue)/\(card)" }

    public init(card: String, zone: Zone, count: Int) {
        self.card = card
        self.zone = zone
        self.count = count
    }
}

public struct Deck: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var notes: String
    public var entries: [DeckEntry]
    /// Tag personalizzati del mazzo, nell'ordine in cui sono mostrati.
    public var tags: [String]
    /// Slug carta -> tag assegnati.
    public var cardTags: [String: [String]]
    /// Account -> impronta della lista caricata l'ultima volta.
    public var published: [String: String]
    public var updatedAt: Date

    public init(name: String) {
        id = UUID()
        self.name = name
        notes = ""
        entries = []
        tags = []
        cardTags = [:]
        published = [:]
        updatedAt = .now
    }

    // MARK: Carte

    public func count(of slug: String, in zone: Zone? = nil) -> Int {
        entries.filter { $0.card == slug && (zone == nil || $0.zone == zone) }.reduce(0) { $0 + $1.count }
    }

    public func total(in zone: Zone) -> Int {
        entries.filter { $0.zone == zone }.reduce(0) { $0 + $1.count }
    }

    /// Aggiunge (o toglie, con `delta` negativo) copie; a zero la voce sparisce.
    public mutating func adjust(_ slug: String, in zone: Zone, by delta: Int) {
        if let i = entries.firstIndex(where: { $0.card == slug && $0.zone == zone }) {
            entries[i].count += delta
            if entries[i].count <= 0 { entries.remove(at: i) }
        } else if delta > 0 {
            entries.append(DeckEntry(card: slug, zone: zone, count: delta))
        }
    }

    public mutating func add(_ card: Card, to zone: Zone? = nil, count: Int = 1) {
        let target = zone ?? Zone.natural(for: card)
        // Un mazzo ha un solo Avatar: il nuovo sostituisce il precedente.
        if target == .avatar {
            entries.removeAll { $0.zone == .avatar }
            entries.append(DeckEntry(card: card.slug, zone: .avatar, count: 1))
        } else {
            adjust(card.slug, in: target, by: count)
        }
    }

    public mutating func move(_ entry: DeckEntry, to zone: Zone) {
        guard entry.zone != zone else { return }
        entries.removeAll { $0.id == entry.id }
        adjust(entry.card, in: zone, by: entry.count)
    }

    /// Se la voce identificata da `DeckEntry.id` può essere trascinata nella zona: fra Spellbook,
    /// Atlas, Collection e Maybeboard. In Spellbook e Atlas entrano solo le carte di quel tipo;
    /// l'Avatar non si sposta.
    public func canDrag(_ entryID: String, to zone: Zone, catalog: CardCatalog) -> Bool {
        guard let entry = entries.first(where: { $0.id == entryID }),
            entry.zone != zone, entry.zone != .avatar, zone != .avatar
        else { return false }
        return zone == .collection || zone == .maybeboard
            || catalog[entry.card].map({ Zone.natural(for: $0) == zone }) == true
    }

    /// Sposta per trascinamento. Senza `copies` si spostano tutte.
    /// Restituisce false se lo spostamento non è possibile.
    @discardableResult
    public mutating func drag(_ entryID: String, to zone: Zone, catalog: CardCatalog, copies: Int? = nil) -> Bool {
        guard canDrag(entryID, to: zone, catalog: catalog),
            let entry = entries.first(where: { $0.id == entryID })
        else { return false }
        let moved = max(0, min(copies ?? entry.count, entry.count))
        guard moved > 0 else { return false }
        adjust(entry.card, in: entry.zone, by: -moved)
        adjust(entry.card, in: zone, by: moved)
        return true
    }

    // MARK: Tag

    public mutating func addTag(_ name: String) {
        let tag = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tag.isEmpty, !tags.contains(tag) { tags.append(tag) }
    }

    public mutating func setTag(_ tag: String, on slugs: [String], enabled: Bool) {
        if enabled { addTag(tag) }
        for slug in slugs {
            var current = Set(cardTags[slug] ?? [])
            if enabled { current.insert(tag) } else { current.remove(tag) }
            cardTags[slug] = current.isEmpty ? nil : tags.filter(current.contains)
        }
    }

    public mutating func renameTag(_ old: String, to name: String) {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, new != old, let i = tags.firstIndex(of: old) else { return }
        if tags.contains(new) { tags.remove(at: i) } else { tags[i] = new }
        for (slug, list) in cardTags where list.contains(old) {
            let renamed = Set(list.map { $0 == old ? new : $0 })
            cardTags[slug] = tags.filter(renamed.contains)
        }
    }

    public mutating func deleteTag(_ tag: String) {
        setTag(tag, on: Array(cardTags.keys), enabled: false)
        tags.removeAll { $0 == tag }
    }
}
