import Foundation

/// La fotografia di una lista: Avatar, Spellbook, Atlas e Collection. Si salva a mano e non cambia più. Sta fuori da `Deck`, con un file e un elemento in tabella
/// per conto suo.
public struct DeckVersion: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var deckID: UUID
    public var createdAt: Date
    /// Decide quale copia vince nella sincronizzazione.
    public var updatedAt: Date
    public var entries: [DeckEntry]
    /// Campi che questa app non conosce (anche nome, nota e PSO delle versioni di prima): si riscrivono.
    public var unknownFields: [String: JSONValue] = [:]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id, deckID, createdAt, updatedAt, entries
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
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        entries = try values.decode([DeckEntry].self, forKey: .entries)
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
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(entries, forKey: .entries)
        var extra = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in unknownFields { try extra.encode(value, forKey: AnyKey(stringValue: key)) }
    }

    public init(deck: Deck, at date: Date = .now) {
        id = UUID()
        deckID = deck.id
        createdAt = date
        updatedAt = date
        entries = Self.content(deck.entries)
    }

    /// Come si mostra: quando è stata salvata.
    public var title: String { createdAt.formatted(date: .abbreviated, time: .shortened) }

    /// Carte per zona.
    public var summary: String {
        func total(_ zone: Zone) -> Int { entries.filter { $0.zone == zone }.reduce(0) { $0 + $1.count } }
        return "Spellbook \(total(.spellbook)) · Atlas \(total(.atlas)) · Collection \(total(.collection))"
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
}

extension [DeckVersion] {
    /// Dalla più recente.
    public var newestFirst: [DeckVersion] {
        sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    /// La versione da scrivere per *Salva versione*; nil se la lista è uguale all'ultima salvata.
    public func saving(_ deck: Deck, at date: Date = .now) -> DeckVersion? {
        newestFirst.first?.matches(deck) == true ? nil : DeckVersion(deck: deck, at: date)
    }

    /// La versione da scrivere prima di un ripristino: nil se quella lista è già salvata o è vuota.
    public func preserving(_ deck: Deck, at date: Date = .now) -> DeckVersion? {
        guard !DeckVersion.content(deck.entries).isEmpty, !contains(where: { $0.matches(deck) }) else { return nil }
        return DeckVersion(deck: deck, at: date)
    }

    /// La versione salvata prima di questa; nil per la prima.
    public func previous(of version: DeckVersion) -> DeckVersion? {
        let list = newestFirst
        guard let index = list.firstIndex(where: { $0.id == version.id }), index + 1 < list.count else { return nil }
        return list[index + 1]
    }
}

extension Deck {
    /// Riporta Avatar, Spellbook, Atlas e Collection a quelli della versione; il resto non cambia.
    public mutating func restoreList(from version: DeckVersion) {
        entries = version.entries + entries.filter { $0.zone == .maybeboard }
    }
}
