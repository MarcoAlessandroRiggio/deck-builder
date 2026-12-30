import Foundation

/// La mano di prova: 3 siti e 3 incantesimi, un mulligan facoltativo, poi si pesca da dove si vuole e si spostano le
/// carte fra mano, cimitero ed esilio.
public struct SampleHand: Sendable {
    /// Una carta in mano. Le copie uguali restano distinte, ognuna con il suo numero.
    public struct Held: Identifiable, Hashable, Sendable {
        public let id: Int
        public let card: String  // slug
        public let zone: Zone
    }

    /// Dove può stare una carta pescata.
    public enum Place: String, CaseIterable, Sendable {
        case hand, cemetery, banished

        public var label: String {
            switch self {
            case .hand: "Mano"
            case .cemetery: "Cimitero"
            case .banished: "Esilio"
            }
        }

        /// Il comando che ci porta una carta.
        public var command: String {
            switch self {
            case .hand: "Riprendi in mano"
            case .cemetery: "Metti nel cimitero"
            case .banished: "Metti in esilio"
            }
        }
    }

    /// Quante carte si possono cambiare con il mulligan.
    public static let mulliganLimit = 3

    /// Le carte in mano.
    public private(set) var cards: [Held] = []
    private var away: [Place: [Held]] = [:]
    /// Le carte arrivate con l'ultima pescata o con il mulligan, da mettere in risalto; nessuna nella mano iniziale.
    public private(set) var latest: Set<Int> = []
    /// Si cambia una volta sola, prima di pescare o di spostare carte.
    public private(set) var canMulligan = false
    /// In cima c'è l'ultima carta dell'elenco.
    private var piles: [Zone: [String]]
    private var nextID = 0

    public init(deck: Deck) {
        func pile(_ zone: Zone) -> [String] {
            deck.entries.filter { $0.zone == zone }
                .flatMap { Array(repeating: $0.card, count: $0.count) }
                .shuffled()
        }
        self.init(atlas: pile(.atlas), spellbook: pile(.spellbook))
    }

    /// Da due mazzi già in ordine, con la prima carta in cima.
    init(atlas: [String], spellbook: [String]) {
        piles = [.atlas: atlas.reversed(), .spellbook: spellbook.reversed()]
        for zone in [Zone.atlas, .spellbook] {
            for _ in 0..<3 { if let card = take(from: zone) { cards.append(card) } }
        }
        canMulligan = !cards.isEmpty
    }

    public func remaining(_ zone: Zone) -> Int { piles[zone]?.count ?? 0 }

    public func cards(from zone: Zone) -> [Held] { cards.filter { $0.zone == zone } }

    /// Le carte di un posto, nell'ordine in cui ci sono arrivate.
    public func cards(in place: Place) -> [Held] { place == .hand ? cards : away[place] ?? [] }

    public func place(of id: Int) -> Place? {
        Place.allCases.first { cards(in: $0).contains { $0.id == id } }
    }

    /// Il mazzo ha dato almeno una carta di questa zona, dovunque sia adesso.
    public func hasDrawn(from zone: Zone) -> Bool {
        Place.allCases.contains { cards(in: $0).contains { $0.zone == zone } }
    }

    /// Sposta una carta in fondo a un altro posto; se c'è già, o non esiste, non fa nulla.
    public mutating func move(_ id: Int, to place: Place) {
        guard let old = self.place(of: id), old != place, let card = cards(in: old).first(where: { $0.id == id })
        else { return }
        if old == .hand { cards.removeAll { $0.id == id } } else { away[old]?.removeAll { $0.id == id } }
        if place == .hand { cards.append(card) } else { away[place, default: []].append(card) }
        latest.remove(id)
        canMulligan = false
    }

    public mutating func draw(_ zone: Zone) {
        guard let card = take(from: zone) else { return }
        cards.append(card)
        latest = [card.id]
        canMulligan = false
    }

    /// Mette le carte scelte in fondo al loro mazzo e ne pesca altrettante, che prendono il loro posto.
    /// Non fa nulla se il mulligan non si può più fare o se le carte sono troppe.
    public mutating func mulligan(_ chosen: Set<Int>) {
        let indices = cards.indices.filter { chosen.contains(cards[$0].id) }
        guard canMulligan, !indices.isEmpty, indices.count <= Self.mulliganLimit else { return }
        for index in indices { piles[cards[index].zone, default: []].insert(cards[index].card, at: 0) }
        latest = []
        for index in indices {
            guard let card = take(from: cards[index].zone) else { continue }
            cards[index] = card
            latest.insert(card.id)
        }
        canMulligan = false
    }

    /// La scelta delle carte da cambiare dopo un clic su una di esse: oltre il limite non se ne aggiungono.
    public static func toggling(_ id: Int, in chosen: Set<Int>) -> Set<Int> {
        if chosen.contains(id) { return chosen.subtracting([id]) }
        return chosen.count < mulliganLimit ? chosen.union([id]) : chosen
    }

    private mutating func take(from zone: Zone) -> Held? {
        guard let card = piles[zone]?.popLast() else { return nil }
        defer { nextID += 1 }
        return Held(id: nextID, card: card, zone: zone)
    }
}

/// Le misure delle carte nella mano di prova: siti orizzontali in alto, incantesimi verticali sotto.
public enum HandLayout {
    public static let spacing = 12.0
    /// Larghezza di una carta divisa per l'altezza.
    public static let ratio = 0.716
    static let sides = 128...300

    /// Il lato lungo più grande con cui le due sezioni stanno in `width` × `height` (lo spazio delle sole carte);
    /// sotto il minimo le carte restano leggibili e si scorre.
    public static func side(sites: Int, spells: Int, width: Double, height: Double) -> Double {
        let least = Double(sides.lowerBound)
        return sides.reversed().lazy.map(Double.init).first { side in
            side <= width
                && tall(sites, wide: side, high: side * ratio, in: width)
                    + tall(spells, wide: side * ratio, high: side, in: width) <= height
        } ?? least
    }

    private static func tall(_ count: Int, wide: Double, high: Double, in width: Double) -> Double {
        guard count > 0 else { return 0 }
        let columns = max(1, Int((width + spacing) / (wide + spacing)))
        let rows = (count + columns - 1) / columns
        return Double(rows) * high + Double(rows - 1) * spacing
    }
}
