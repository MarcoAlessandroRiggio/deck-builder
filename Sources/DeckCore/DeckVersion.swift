import Foundation

/// Il riferimento di una versione a ciò che PSO aveva in quel momento.
public struct DeckVersionLink: Codable, Hashable, Sendable {
    public var account: String
    public var deckID: String
    public var revision: String
    public var date: Date

    public init(account: String, deckID: String, revision: String, date: Date) {
        self.account = account
        self.deckID = deckID
        self.revision = revision
        self.date = date
    }

    /// Due riferimenti alla stessa revisione sono lo stesso, qualunque sia la data in cui si sono visti.
    var key: String { "\(account)/\(deckID)/\(revision)" }
}

/// La fotografia di una lista: Avatar, Spellbook, Atlas e Collection. Il contenuto non cambia mai; si cambiano
/// nome e nota, e si aggiungono i riferimenti a PSO. Sta fuori da `Deck`, con un file e un elemento in tabella
/// per conto suo.
public struct DeckVersion: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var deckID: UUID
    /// v1, v2, … nel mazzo, senza riusi. Manca solo nelle versioni di un'app che non le numerava.
    public var number: Int?
    public var createdAt: Date
    /// L'ultima modifica a nome, nota o riferimenti: decide quale copia vince nella sincronizzazione.
    public var updatedAt: Date
    public var entries: [DeckEntry]
    public var name: String?
    public var note: String?
    public var pso: [DeckVersionLink]?
    /// Campi scritti da una versione più recente dell'app: si conservano e si riscrivono.
    public var unknownFields: [String: JSONValue] = [:]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id, deckID, number, createdAt, updatedAt, entries, name, note, pso
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        deckID = try values.decode(UUID.self, forKey: .deckID)
        number = try values.decodeIfPresent(Int.self, forKey: .number)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        entries = try values.decode([DeckEntry].self, forKey: .entries)
        name = try values.decodeIfPresent(String.self, forKey: .name)
        note = try values.decodeIfPresent(String.self, forKey: .note)
        pso = try values.decodeIfPresent([DeckVersionLink].self, forKey: .pso)
        let known = Set(CodingKeys.allCases.map(\.stringValue))
        let all = try decoder.container(keyedBy: AnyKey.self)
        for key in all.allKeys where !known.contains(key.stringValue) {
            unknownFields[key.stringValue] = try all.decode(JSONValue.self, forKey: key)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(deckID, forKey: .deckID)
        try values.encodeIfPresent(number, forKey: .number)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(entries, forKey: .entries)
        try values.encodeIfPresent(name, forKey: .name)
        try values.encodeIfPresent(note, forKey: .note)
        try values.encodeIfPresent(pso, forKey: .pso)
        var extra = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in unknownFields { try extra.encode(value, forKey: AnyKey(stringValue: key)) }
    }

    public init(deck: Deck, name: String? = nil, at date: Date = .now) {
        id = UUID()
        deckID = deck.id
        createdAt = date
        updatedAt = date
        entries = Self.content(deck.entries)
        self.name = Self.cleaned(name)
    }

    /// Come si mostra: il numero, con il nome se c'è. Senza numero, il nome o la data.
    public var title: String {
        guard let number else { return name ?? createdAt.formatted(date: .abbreviated, time: .shortened) }
        return name.map { "v\(number) · \($0)" } ?? "v\(number)"
    }

    /// Data (se non è già nel titolo), carte per zona e da quanti account PSO è stata vista.
    public var summary: String {
        func total(_ zone: Zone) -> Int { entries.filter { $0.zone == zone }.reduce(0) { $0 + $1.count } }
        var parts = number == nil && name == nil ? [] : [createdAt.formatted(date: .abbreviated, time: .shortened)]
        parts.append("Spellbook \(total(.spellbook)) · Atlas \(total(.atlas)) · Collection \(total(.collection))")
        if let pso, !pso.isEmpty { parts.append("PSO") }
        return parts.joined(separator: " · ")
    }

    // MARK: Contenuto

    /// Ciò che una versione ricorda: senza Maybeboard, in un ordine fisso.
    public static func content(_ entries: [DeckEntry]) -> [DeckEntry] {
        entries.filter { $0.zone != .maybeboard }.sorted { $0.id < $1.id }
    }

    /// L'impronta di una lista: non dipende dal catalogo, dal nome del mazzo né dall'ordine delle carte.
    public static func fingerprint(_ entries: [DeckEntry]) -> String {
        Decklist.hash(content(entries).map { "\($0.id)/\($0.count)" }.joined(separator: "\n"))
    }

    public var fingerprint: String { Self.fingerprint(entries) }

    /// Se la lista del mazzo è ancora questa.
    public func matches(_ deck: Deck) -> Bool { fingerprint == Self.fingerprint(deck.entries) }

    /// La versione come mazzo a sé, per confrontarla.
    public func asDeck(named name: String) -> Deck {
        var deck = Deck(name: name)
        deck.entries = entries
        deck.updatedAt = createdAt
        return deck
    }

    static func cleaned(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// Aggiunge i riferimenti che mancano; dice se ha aggiunto qualcosa.
    @discardableResult
    public mutating func addLinks(_ links: [DeckVersionLink]) -> Bool {
        var known = Set((pso ?? []).map(\.key))
        let new = links.filter { known.insert($0.key).inserted }
        if !new.isEmpty { pso = ((pso ?? []) + new).sorted { ($0.date, $0.key) < ($1.date, $1.key) } }
        return !new.isEmpty
    }
}

extension [DeckVersion] {
    /// Dalla più recente.
    public var newestFirst: [DeckVersion] {
        sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    /// La versione con la lista del mazzo; se ce n'è più d'una, quella col numero più basso.
    public func matching(_ deck: Deck) -> DeckVersion? {
        newestFirst.filter { $0.matches(deck) }.min { ($0.number ?? .max) < ($1.number ?? .max) }
    }

    /// Cosa dire della lista attuale: il suo numero, o che non è salvata. Nil se non ci sono versioni.
    public func label(for deck: Deck) -> String? {
        if isEmpty { return nil }
        guard let found = matching(deck) else { return "Modifiche non salvate" }
        return found.number.map { "v\($0)" }
    }

    /// Dà un numero alle versioni (di un solo mazzo) che non l'hanno o l'hanno doppio, e restituisce solo
    /// quelle cambiate. Fra doppioni il numero resta a quella già vista su PSO, altrimenti alla più vecchia.
    /// - Parameter used: il numero più alto mai usato nel mazzo: i nuovi partono da lì.
    public func numbering(after used: Int) -> [DeckVersion] {
        func age(_ a: DeckVersion, _ b: DeckVersion) -> Bool {
            (a.createdAt, a.id.uuidString) < (b.createdAt, b.id.uuidString)
        }
        let onPSO = filter { $0.pso?.isEmpty == false }.sorted(by: age)
        let others = filter { $0.pso?.isEmpty != false }.sorted(by: age)
        var taken: Set<Int> = []
        var waiting: [DeckVersion] = []
        for version in onPSO + others {
            if let number = version.number, taken.insert(number).inserted { continue }
            waiting.append(version)
        }
        var next = Swift.max(used, taken.max() ?? 0)
        return waiting.sorted(by: age).map { version in
            var changed = version
            next += 1
            changed.number = next
            changed.updatedAt = changed.updatedAt.addingTimeInterval(0.001)
            return changed
        }
    }

    /// La versione da scrivere per *Salva versione*, o nil se non c'è nulla da fare: una lista già salvata
    /// non diventa un doppione (al più le si dà il nome, se non ne ha).
    public func saving(_ deck: Deck, name: String?, at date: Date = .now) -> DeckVersion? {
        guard var found = matching(deck) else { return DeckVersion(deck: deck, name: name, at: date) }
        guard found.name == nil, let name = DeckVersion.cleaned(name) else { return nil }
        found.name = name
        found.updatedAt = date
        return found
    }

    /// La versione da scrivere prima di sostituire la lista: nil se quella lista è già salvata o è vuota.
    public func preserving(_ deck: Deck, at date: Date = .now) -> DeckVersion? {
        guard !DeckVersion.content(deck.entries).isEmpty, !contains(where: { $0.matches(deck) }) else { return nil }
        return DeckVersion(deck: deck, at: date)
    }

    /// La versione da scrivere dopo un allineamento con PSO: quella con la stessa lista riceve il riferimento,
    /// o ne nasce una. Nil se il riferimento c'è già.
    public func recording(_ link: DeckVersionLink, for deck: Deck) -> DeckVersion? {
        guard var version = matching(deck) else {
            var new = DeckVersion(deck: deck, at: link.date)
            new.addLinks([link])
            return new
        }
        guard version.addLinks([link]) else { return nil }
        version.updatedAt = Swift.max(link.date, version.updatedAt.addingTimeInterval(0.001))
        return version
    }
}

extension Deck {
    /// Riporta Avatar, Spellbook, Atlas e Collection a quelli della versione; il resto non cambia.
    public mutating func restoreList(from version: DeckVersion) {
        entries = version.entries + entries.filter { $0.zone == .maybeboard }
    }
}
