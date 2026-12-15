import Foundation

public struct CardFilter: Equatable, Sendable {
    public var text = ""
    public var elements: Set<Element> = []
    public var type: String?
    public var rarity: String?
    public var set: String?
    public var cost: Int?
    /// Forza ("body") dei minion: l'attacco o la difesa.
    public var power: Int?

    public init() {}

    public var isEmpty: Bool { self == CardFilter() }

    public func matches(_ card: Card) -> Bool {
        if let type, card.engine.type != type { return false }
        if let rarity, card.rarity != rarity { return false }
        if let set, !card.printings.contains(where: { $0.set.name == set }) { return false }
        // 7 significa "7 o più".
        if let cost {
            guard let c = card.cost, cost >= 7 ? c >= 7 : c == cost else { return false }
        }
        // Anche qui 7 significa "7 o più". Basta uno dei due valori, per le carte con attacco e difesa diversi.
        if let power {
            let values = [card.engine.attack, card.engine.defense].compactMap { $0 }
            guard card.engine.type == "Minion", values.contains(where: { power >= 7 ? $0 >= 7 : $0 == power })
            else { return false }
        }
        if !elements.isEmpty, elements.isDisjoint(with: card.elements) { return false }

        let query = CardCatalog.normalize(text)
        if query.isEmpty { return true }
        let haystack = CardCatalog.normalize(
            ([card.name, card.engine.rules ?? "", card.typeline] + card.engine.subtypes + card.engine.keywords)
                .joined(separator: " "))
        return query.split(separator: " ").allSatisfy { haystack.contains($0) }
    }
}

/// Copia locale del catalogo: l'API va sincronizzata di tanto in tanto, non usata come backend.
public struct CardCatalog: Sendable {
    public let cards: [Card]
    private let bySlug: [String: Card]
    private let byName: [String: Card]

    public static let endpoint = URL(string: "https://api.sorcerytcg.com/api/cards")!

    public init(cards: [Card] = []) {
        let sorted = cards.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        self.cards = sorted
        bySlug = Dictionary(sorted.map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        byName = Dictionary(sorted.map { (Self.normalize($0.name), $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Una carta che non si legge (campo nuovo o inatteso) viene saltata: le altre restano. Se non se ne legge
    /// nessuna, il formato è cambiato davvero e l'errore si segnala, così il catalogo in cache non si perde.
    public static func decode(_ data: Data) throws -> CardCatalog {
        struct Lossy: Decodable {
            var card: Card?
            init(from decoder: Decoder) throws { card = try? Card(from: decoder) }
        }
        let cards = try JSONDecoder().decode([Lossy].self, from: data).compactMap(\.card)
        if cards.isEmpty { _ = try JSONDecoder().decode([Card].self, from: data) }
        return CardCatalog(cards: cards)
    }

    public subscript(slug: String) -> Card? { bySlug[slug] }

    /// Ricerca per nome tollerante a maiuscole, accenti e punteggiatura.
    public func card(named name: String) -> Card? { byName[Self.normalize(name)] }

    public func search(_ filter: CardFilter) -> [Card] { cards.filter(filter.matches) }

    public var types: [String] { Set(cards.map(\.engine.type)).sorted() }
    public var sets: [String] { Set(cards.flatMap(\.setNames)).sorted() }

    public static func normalize(_ string: String) -> String {
        string
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }
}
