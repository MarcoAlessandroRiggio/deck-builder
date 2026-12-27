import Foundation

public struct DeckStats: Sendable {
    /// Costo (7 = 7 o più) -> carte nello Spellbook.
    public var manaCurve: [Int: Int] = [:]
    public var types: [String: Int] = [:]
    /// Costo (come in `manaCurve`) -> tipo -> carte nello Spellbook.
    public var curveByType: [Int: [String: Int]] = [:]
    /// Carte dello Spellbook che richiedono l'elemento.
    public var elementCards: [Element: Int] = [:]
    /// Soglia più alta richiesta nello Spellbook.
    public var maxThreshold: [Element: Int] = [:]
    /// Soglia totale fornita dai siti dell'Atlas.
    public var siteThreshold: [Element: Int] = [:]
    public var averageCost: Double = 0

    /// I tipi dello Spellbook in ordine alfabetico, con le copie.
    public var typeCounts: [(type: String, count: Int)] {
        types.sorted { $0.key < $1.key }.map { (type: $0.key, count: $0.value) }
    }

    /// Un pezzo di barra della curva di mana: le carte di un tipo a un costo.
    public struct CurveSlice: Hashable, Sendable {
        public var cost: Int
        public var type: String
        public var count: Int

        public init(cost: Int, type: String, count: Int) {
            self.cost = cost
            self.type = type
            self.count = count
        }
    }

    /// La curva divisa per tipo, per costo e poi per tipo in ordine alfabetico.
    public var curveSlices: [CurveSlice] {
        curveByType.sorted { $0.key < $1.key }.flatMap { cost, types in
            types.sorted { $0.key < $1.key }.map { CurveSlice(cost: cost, type: $0.key, count: $0.value) }
        }
    }

    public init(deck: Deck, catalog: CardCatalog) {
        var costSum = 0
        var costCount = 0
        for entry in deck.entries {
            guard let card = catalog[entry.card] else { continue }
            if entry.zone == .atlas {
                for element in Element.allCases {
                    siteThreshold[element, default: 0] += card.threshold(element) * entry.count
                }
            }
            guard entry.zone == .spellbook else { continue }
            types[card.engine.type, default: 0] += entry.count
            if let cost = card.cost {
                manaCurve[min(cost, 7), default: 0] += entry.count
                curveByType[min(cost, 7), default: [:]][card.engine.type, default: 0] += entry.count
                costSum += cost * entry.count
                costCount += entry.count
            }
            for element in Element.allCases where card.threshold(element) > 0 {
                elementCards[element, default: 0] += entry.count
                maxThreshold[element] = max(maxThreshold[element] ?? 0, card.threshold(element))
            }
        }
        averageCost = costCount == 0 ? 0 : Double(costSum) / Double(costCount)
    }
}

/// Controlli per il Constructed. Sono avvisi: non impediscono di salvare.
public enum DeckRules {
    public static let minimumSpellbook = 60
    public static let minimumAtlas = 30
    public static let maximumCollection = 10
    public static let copyLimits = ["Ordinary": 4, "Exceptional": 3, "Elite": 2, "Unique": 1]

    /// Copie consentite fuori dal Maybeboard; nil se non c'è limite.
    /// Alcune carte (per esempio Grey Wolves) lo tolgono nel proprio testo.
    public static func copyLimit(for card: Card) -> Int? {
        if card.engine.rules?.localizedCaseInsensitiveContains("may include any number of") == true { return nil }
        return card.rarity.flatMap { copyLimits[$0] }
    }

    public static func issues(for deck: Deck, catalog: CardCatalog) -> [String] {
        var issues: [String] = []
        if deck.total(in: .avatar) != 1 { issues.append("Serve un Avatar.") }
        let spells = deck.total(in: .spellbook)
        if spells < minimumSpellbook { issues.append("Spellbook: \(spells) carte, minimo \(minimumSpellbook).") }
        let sites = deck.total(in: .atlas)
        if sites < minimumAtlas { issues.append("Atlas: \(sites) siti, minimo \(minimumAtlas).") }
        let collection = deck.total(in: .collection)
        if collection > maximumCollection {
            issues.append("Collection: \(collection) carte, massimo \(maximumCollection).")
        }

        var copies: [String: Int] = [:]
        for entry in deck.entries where entry.zone != .maybeboard {
            copies[entry.card, default: 0] += entry.count
        }
        for (slug, count) in copies.sorted(by: { $0.key < $1.key }) {
            guard let card = catalog[slug] else {
                issues.append("Carta non presente nel catalogo: \(slug).")
                continue
            }
            if let rarity = card.rarity, let limit = copyLimit(for: card), count > limit {
                issues.append("\(card.name): \(count) copie, massimo \(limit) (\(rarity)).")
            }
        }
        return issues
    }
}

public struct SampleHand: Sendable {
    public private(set) var hand: [String] = []
    private var atlas: [String]
    private var spellbook: [String]

    /// Mano iniziale: 3 siti e 3 incantesimi.
    public init(deck: Deck) {
        func pile(_ zone: Zone) -> [String] {
            deck.entries.filter { $0.zone == zone }
                .flatMap { Array(repeating: $0.card, count: $0.count) }
                .shuffled()
        }
        atlas = pile(.atlas)
        spellbook = pile(.spellbook)
        for _ in 0..<3 { draw(.atlas) }
        for _ in 0..<3 { draw(.spellbook) }
    }

    public func remaining(_ zone: Zone) -> Int { zone == .atlas ? atlas.count : spellbook.count }

    public mutating func draw(_ zone: Zone) {
        if zone == .atlas, let card = atlas.popLast() { hand.append(card) }
        if zone == .spellbook, let card = spellbook.popLast() { hand.append(card) }
    }
}
