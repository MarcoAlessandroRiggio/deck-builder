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

    /// Zone del menu «Sposta in» per una carta che sta in `zone`: quelle in cui può stare, tranne dov'è e l'Avatar
    /// (l'Avatar si cambia aggiungendone un altro).
    public static func moveTargets(for card: Card?, from zone: Zone) -> [Zone] {
        allowed(forAll: [card]).filter { $0 != zone && $0 != .avatar }
    }
}

public struct DeckEntry: Codable, Hashable, Sendable, Identifiable {
    public var card: String  // slug
    public var zone: Zone
    public var count: Int
    /// Campi scritti da una versione più recente dell'app: si conservano e si riscrivono, come quelli del mazzo.
    public var unknownFields: [String: JSONValue] = [:]

    public var id: String { "\(zone.rawValue)/\(card)" }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case card, zone, count
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        card = try values.decode(String.self, forKey: .card)
        zone = try values.decode(Zone.self, forKey: .zone)
        count = try values.decode(Int.self, forKey: .count)
        unknownFields = try decoder.unknownFields(besides: CodingKeys.allCases.map(\.stringValue))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(card, forKey: .card)
        try values.encode(zone, forKey: .zone)
        try values.encode(count, forKey: .count)
        try encoder.encode(unknownFields: unknownFields)
    }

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
    /// true se il mazzo è condiviso con tutti gli utenti (si faceva prima dei team); assente (nil) altrimenti.
    public var shared: Bool?
    /// Il team con cui è condiviso. Chi lo cambia usa `audience`.
    public var team: String?
    /// Account PSO (id Discord) -> mazzo collegato là; assente se non ce ne sono.
    public var pso: [String: PSOLink]?
    /// Cartella scelta dall'utente, mostrata dentro il gruppo dell'Avatar; assente se il mazzo è fuori.
    public var folder: String?
    /// Campi di primo livello scritti da una versione più recente dell'app: si conservano e si riscrivono così
    /// come sono, perché un iPhone o un Mac non aggiornato non li faccia sparire alla prima modifica.
    public var unknownFields: [String: JSONValue] = [:]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, notes, entries, tags, cardTags, published, updatedAt, shared, team, pso, folder
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        notes = try values.decode(String.self, forKey: .notes)
        entries = try values.decode([DeckEntry].self, forKey: .entries)
        tags = try values.decode([String].self, forKey: .tags)
        cardTags = try values.decode([String: [String]].self, forKey: .cardTags)
        published = try values.decode([String: String].self, forKey: .published)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        shared = try values.decodeIfPresent(Bool.self, forKey: .shared)
        team = try values.decodeIfPresent(String.self, forKey: .team)
        pso = try values.decodeIfPresent([String: PSOLink].self, forKey: .pso)
        folder = try values.decodeIfPresent(String.self, forKey: .folder)
        unknownFields = try decoder.unknownFields(besides: CodingKeys.allCases.map(\.stringValue))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(notes, forKey: .notes)
        try values.encode(entries, forKey: .entries)
        try values.encode(tags, forKey: .tags)
        try values.encode(cardTags, forKey: .cardTags)
        try values.encode(published, forKey: .published)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encodeIfPresent(shared, forKey: .shared)
        try values.encodeIfPresent(team, forKey: .team)
        try values.encodeIfPresent(pso, forKey: .pso)
        try values.encodeIfPresent(folder, forKey: .folder)
        try encoder.encode(unknownFields: unknownFields)
    }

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

    /// Mette il mazzo in una cartella; un nome vuoto (o nil) lo toglie.
    public mutating func setFolder(_ name: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        folder = name.isEmpty ? nil : name
    }

    /// Il mazzo da ripristinare annullando il passaggio `before` → `after`, partendo da `current`.
    ///
    /// Si riportano indietro solo i campi toccati da quel passaggio: note, caricamenti e il resto cambiato
    /// dopo restano. Se uno di quei campi nel frattempo è cambiato ancora (per esempio con la sincronizzazione)
    /// non si annulla nulla, per non sovrascrivere il lavoro altrui.
    public static func restoring(_ before: Deck, undoing after: Deck, from current: Deck) -> Deck {
        var restored = current
        var conflict = false
        func revert<Value: Equatable>(_ field: WritableKeyPath<Deck, Value>) {
            guard before[keyPath: field] != after[keyPath: field] else { return }
            if current[keyPath: field] == after[keyPath: field] {
                restored[keyPath: field] = before[keyPath: field]
            } else {
                conflict = true
            }
        }
        revert(\.name)
        revert(\.notes)
        revert(\.entries)
        revert(\.tags)
        revert(\.cardTags)
        revert(\.published)
        revert(\.audience)
        revert(\.folder)
        if conflict { return current }
        // Un caricamento su PSO fatto nel frattempo non si dimentica, e non impedisce di annullare.
        if before.pso != after.pso, current.pso == after.pso { restored.pso = before.pso }
        return restored
    }

    // MARK: Carte

    public func count(of slug: String, in zone: Zone? = nil) -> Int {
        entries.filter { $0.card == slug && (zone == nil || $0.zone == zone) }.reduce(0) { $0 + $1.count }
    }

    public func total(in zone: Zone) -> Int {
        entries.filter { $0.zone == zone }.reduce(0) { $0 + $1.count }
    }

    /// Tutte le copie, di tutte le zone (Avatar e Maybeboard compresi).
    public var cardCount: Int { entries.reduce(0) { $0 + $1.count } }

    /// Quante copie si possono ancora mettere nella zona secondo la rarità; nil se non c'è limite.
    /// Il limite vale per le copie del mazzo (Spellbook, Atlas e Collection insieme) e, a parte,
    /// per quelle del Maybeboard.
    public func room(for card: Card, in zone: Zone) -> Int? {
        guard let limit = DeckRules.copyLimit(for: card) else { return nil }
        let outside = zone == .maybeboard
        let used = entries.filter { $0.card == card.slug && ($0.zone == .maybeboard) == outside }
            .reduce(0) { $0 + $1.count }
        return max(0, limit - used)
    }

    /// Quante delle `copies` possono passare da una zona all'altra. Fra zone del mazzo il totale non cambia.
    private func movable(_ copies: Int, of slug: String, from: Zone, to: Zone, catalog: CardCatalog) -> Int {
        guard (from == .maybeboard) != (to == .maybeboard), let card = catalog[slug],
            let room = room(for: card, in: to)
        else { return copies }
        return min(copies, room)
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
            var avatar = DeckEntry(card: card.slug, zone: .avatar, count: 1)
            avatar.unknownFields = entries.first { $0.id == avatar.id }?.unknownFields ?? [:]
            entries.removeAll { $0.zone == .avatar }
            entries.append(avatar)
        } else {
            adjust(card.slug, in: target, by: count)
        }
    }

    /// Sposta tutte le copie; da e verso il Maybeboard solo quelle che il limite consente.
    public mutating func move(_ entry: DeckEntry, to zone: Zone, catalog: CardCatalog) {
        guard entry.zone != zone else { return }
        let moved = movable(entry.count, of: entry.card, from: entry.zone, to: zone, catalog: catalog)
        guard moved > 0 else { return }
        transfer(entry, to: zone, copies: moved)
    }

    /// I campi che non conosciamo seguono la carta solo se si spostano tutte le copie: di una parte non si sa se
    /// valgano. Dove la carta c'è già, vincono i campi di là.
    private mutating func transfer(_ entry: DeckEntry, to zone: Zone, copies: Int) {
        adjust(entry.card, in: entry.zone, by: -copies)
        adjust(entry.card, in: zone, by: copies)
        guard copies == entry.count,
            let i = entries.firstIndex(where: { $0.card == entry.card && $0.zone == zone })
        else { return }
        entries[i].unknownFields.merge(entry.unknownFields) { own, _ in own }
    }

    /// Se la voce identificata da `DeckEntry.id` può essere trascinata nella zona: fra Spellbook,
    /// Atlas, Collection e Maybeboard. In Spellbook e Atlas entrano solo le carte di quel tipo;
    /// l'Avatar non si sposta.
    public func canDrag(_ entryID: String, to zone: Zone, catalog: CardCatalog) -> Bool {
        guard let entry = entries.first(where: { $0.id == entryID }),
            entry.zone != zone, entry.zone != .avatar, zone != .avatar
        else { return false }
        guard movable(1, of: entry.card, from: entry.zone, to: zone, catalog: catalog) > 0 else { return false }
        return zone == .collection || zone == .maybeboard
            || catalog[entry.card].map({ Zone.natural(for: $0) == zone }) == true
    }

    /// La zona del mazzo (Spellbook o Atlas) in cui finisce la voce, per chi la rilascia sul «Mazzo» senza
    /// distinguere le due; nil per l'Avatar e per le carte sconosciute.
    public func mainZone(forEntry entryID: String, catalog: CardCatalog) -> Zone? {
        guard let entry = entries.first(where: { $0.id == entryID }), let card = catalog[entry.card] else { return nil }
        let zone = Zone.natural(for: card)
        return zone == .avatar ? nil : zone
    }

    /// Sposta per trascinamento. Senza `copies` si spostano tutte.
    /// Restituisce false se lo spostamento non è possibile.
    @discardableResult
    public mutating func drag(_ entryID: String, to zone: Zone, catalog: CardCatalog, copies: Int? = nil) -> Bool {
        guard canDrag(entryID, to: zone, catalog: catalog),
            let entry = entries.first(where: { $0.id == entryID })
        else { return false }
        let wanted = max(0, min(copies ?? entry.count, entry.count))
        let moved = movable(wanted, of: entry.card, from: entry.zone, to: zone, catalog: catalog)
        guard moved > 0 else { return false }
        transfer(entry, to: zone, copies: moved)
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

    /// Sposta carte da un tag all'altro: `source` è il tag da cui arrivano, `target` quello di destinazione
    /// (nil = senza tag). Con `keepSource` il tag d'origine resta: la carta ne ha uno in più.
    /// Senza `source` (carte che non arrivano da un tag) e senza `target` si tolgono tutti i tag.
    public mutating func retag(_ slugs: [String], from source: String?, to target: String?, keepSource: Bool = false) {
        if let target { setTag(target, on: slugs, enabled: true) }
        guard !keepSource else { return }
        if let source {
            if source != target { setTag(source, on: slugs, enabled: false) }
        } else if target == nil {
            for tag in tags { setTag(tag, on: slugs, enabled: false) }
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
