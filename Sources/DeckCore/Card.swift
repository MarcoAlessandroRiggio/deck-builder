import Foundation

/// Carta come restituita da https://api.sorcerytcg.com/api/cards
public struct Card: Codable, Identifiable, Hashable, Sendable {
    public struct Engine: Codable, Hashable, Sendable {
        public var type: String
        public var category: String
        public var rarity: String?
        public var rules: String?
        public var cost: Int?
        public var attack: Int?
        public var defense: Int?
        public var life: Int?
        public var water: Int
        public var earth: Int
        public var fire: Int
        public var air: Int
        public var elements: [String]
        public var subtypes: [String]
        public var keywords: [String]
    }

    public struct Printing: Codable, Hashable, Sendable {
        public struct CardSet: Codable, Hashable, Sendable {
            public var name: String
            public var code: String
        }
        public struct Meta: Codable, Hashable, Sendable {
            public var finish: String
            public var product: String
            public var typeline: String?
        }
        public var slug: String
        public var set: CardSet
        public var meta: Meta
    }

    public var name: String
    public var slug: String
    public var engine: Engine
    public var printings: [Printing]

    /// Lo slug è l'identificatore stabile usato nei mazzi salvati.
    public var id: String { slug }

    /// Pagina della carta su Curiosa, con le FAQ. L'app la apre nel browser, non la legge.
    public var pageURL: URL { URL(string: "https://curiosa.io/cards")!.appending(path: slug) }

    public var rarity: String? { engine.rarity }
    public var cost: Int? { engine.cost }
    public var typeline: String { printings.lazy.compactMap(\.meta.typeline).first ?? engine.type }
    public var setNames: [String] { Array(Set(printings.map(\.set.name))).sorted() }

    public func threshold(_ element: Element) -> Int {
        switch element {
        case .air: engine.air
        case .earth: engine.earth
        case .fire: engine.fire
        case .water: engine.water
        }
    }

    public var elements: [Element] {
        engine.elements.compactMap { Element(rawValue: $0.lowercased()) }
    }

    /// Stampe in ordine di preferenza per l'immagine: Standard prima di Foil, Booster prima del resto.
    public var preferredPrintings: [Printing] {
        func rank(_ p: Printing) -> (Int, Int, String) {
            (p.meta.finish == "Standard" ? 0 : 1, p.meta.product == "Booster" ? 0 : 1, p.set.code)
        }
        return printings.sorted { rank($0) < rank($1) }
    }
}

public enum Element: String, CaseIterable, Codable, Sendable, Identifiable {
    case air, earth, fire, water
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .air: "Aria"
        case .earth: "Terra"
        case .fire: "Fuoco"
        case .water: "Acqua"
        }
    }
}
