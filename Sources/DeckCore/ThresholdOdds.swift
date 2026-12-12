import Foundation

/// Ciò che serve per lanciare una carta: soglia per elemento e costo (un mana per sito in gioco).
public struct ThresholdRequirement: Hashable, Sendable {
    public var threshold: [Element: Int]
    public var cost: Int

    public init(threshold: [Element: Int] = [:], cost: Int = 0) {
        self.threshold = threshold.filter { $0.value > 0 }
        self.cost = max(cost, 0)
    }

    /// La soglia e il costo stampati sulla carta (il testo è ignorato).
    public init(card: Card) {
        self.init(
            threshold: Dictionary(uniqueKeysWithValues: Element.allCases.map { ($0, card.threshold($0)) }),
            cost: card.cost ?? 0)
    }

    public subscript(element: Element) -> Int {
        get { threshold[element] ?? 0 }
        set { threshold[element] = newValue > 0 ? newValue : nil }
    }

    public var isEmpty: Bool { threshold.isEmpty && cost == 0 }

    /// Soglia totale richiesta, sommando gli elementi.
    public var pips: Int { threshold.values.reduce(0, +) }

    /// La soglia a parole, per esempio «1 Terra + 2 Fuoco» (il costo non c'è).
    public var label: String {
        Element.allCases.filter { self[$0] > 0 }.map { "\(self[$0]) \($0.label)" }.joined(separator: " + ")
    }
}


/// Come un sito dà soglia. Quasi tutti danno quella stampata; alcuni la danno per effetto del testo.
public enum SiteKind: Int, Hashable, Sendable, Comparable {
    /// La soglia stampata sulla carta.
    case printed
    /// Un elemento a scelta, quello che serve di più (Valley of Delight).
    case anyElement
    /// La copia del sito migliore in gioco; senza siti in gioco, o con solo siti incolori, nessuna soglia
    /// (Mirror Realm).
    case mirror

    /// I siti contati per effetto del testo, per slug. Gli altri danno la soglia stampata.
    public static let textSites: [String: SiteKind] = [
        "valley_of_delight": .anyElement,
        "mirror_realm": .mirror,
    ]

    public init(slug: String) { self = Self.textSites[slug] ?? .printed }

    public static func < (a: SiteKind, b: SiteKind) -> Bool { a.rawValue < b.rawValue }
}

/// I siti dell'Atlas raggruppati per la soglia che danno.
public struct AtlasProfile: Hashable, Sendable {
    public struct Group: Hashable, Sendable {
        /// Soglia stampata di un sito, nell'ordine di `Element.allCases` (zero per i siti dal testo).
        public var threshold: [Int]
        public var kind: SiteKind = .printed
        public var count: Int
    }

    public private(set) var groups: [Group]

    public var total: Int { groups.reduce(0) { $0 + $1.count } }

    /// `sites`: per ogni sito la soglia data e quante copie ci sono.
    public init(sites: [(threshold: [Element: Int], count: Int)]) {
        self.init(kinds: sites.map { (threshold: $0.threshold, kind: SiteKind.printed, count: $0.count) })
    }

    /// `sites`: per ogni sito la soglia stampata, come la dà e quante copie ci sono.
    public init(kinds sites: [(threshold: [Element: Int], kind: SiteKind, count: Int)]) {
        struct Key: Hashable {
            var threshold: [Int]
            var kind: SiteKind
        }
        var counts: [Key: Int] = [:]
        for site in sites where site.count > 0 {
            let threshold = site.kind == .printed ? Element.allCases.map { site.threshold[$0] ?? 0 } : [0, 0, 0, 0]
            counts[Key(threshold: threshold, kind: site.kind), default: 0] += site.count
        }
        groups = counts.map { Group(threshold: $0.key.threshold, kind: $0.key.kind, count: $0.value) }
            .sorted { $0.kind != $1.kind ? $0.kind < $1.kind : $0.threshold.lexicographicallyPrecedes($1.threshold) }
    }

    /// I siti dell'Atlas del mazzo. Un sito assente dal catalogo conta come sito senza soglia:
    /// occupa comunque un posto nell'Atlas.
    public init(deck: Deck, catalog: CardCatalog) {
        self.init(kinds: deck.entries.filter { $0.zone == .atlas }.map { entry in
            let card = catalog[entry.card]
            return (threshold: Dictionary(uniqueKeysWithValues: Element.allCases.map { ($0, card?.threshold($0) ?? 0) }),
                    kind: SiteKind(slug: entry.card), count: entry.count)
        })
    }
}

/// Probabilità di avere soglia e mana con un certo numero di siti in gioco. Calcolo esatto, senza simulazione.
///
/// Modello: la mano iniziale ha `openingSites` siti; i siti in gioco sono i primi pescati dall'Atlas, e finché
/// se ne giocano meno di quelli in mano si sceglie il migliore. Ogni sito dà un mana. Valley of Delight dà
/// l'elemento che serve di più; Mirror Realm copia il sito migliore in gioco (senza siti con soglia non dà nulla).
///
/// Mulligan (`mulligan` = k, da 0 a 3): vista la mano iniziale, il giocatore rimette in fondo all'Atlas al più k
/// siti, solo quelli che non servono per il requisito (nessun elemento richiesto, o elementi già coperti dagli
/// altri siti tenuti), e ne pesca altrettanti. I siti rimessi in fondo non tornano. Con k = 0 non cambia nulla; il mulligan non abbassa mai
/// la probabilità. Lo Spellbook è ignorato.
///
/// Ignorati: il resto del testo delle carte, altre fonti di soglia (Avatar, artefatti…) e ricerche nell'Atlas.
public enum ThresholdOdds {
    public static let openingSites = 3
    /// Il massimo di carte che il mulligan permette di cambiare.
    public static let maxMulligan = 3

    /// Probabilità che con `sites` siti in gioco si possa pagare `requirement`, dopo aver cambiato al mulligan
    /// al più `mulligan` siti. Zero se l'Atlas non ha abbastanza siti o se i siti non bastano per il costo.
    public static func probability(
        of requirement: ThresholdRequirement, sites: Int, in profile: AtlasProfile,
        openingSites: Int = openingSites, mulligan: Int = 0
    ) -> Double {
        probabilities(of: requirement, sites: [sites], in: profile, openingSites: openingSites, mulligan: mulligan)[0]
    }

    /// Come `probability`, per più numeri di siti in gioco insieme: lo stesso calcolo serve a tutti, quindi costa
    /// poco più di uno solo. Un valore per elemento di `sites`, nello stesso ordine.
    public static func probabilities(
        of requirement: ThresholdRequirement, sites: [Int], in profile: AtlasProfile,
        openingSites: Int = openingSites, mulligan: Int = 0
    ) -> [Double] {
        let total = profile.total
        let need = Element.allCases.map { requirement[$0] }
        let valid = sites.filter { $0 >= requirement.cost && $0 <= total && $0 >= 0 }
        guard !valid.isEmpty else { return sites.map { _ in 0 } }
        if need.allSatisfy({ $0 == 0 }) { return sites.map { valid.contains($0) ? 1 : 0 } }

        let model = Model(profile: profile, need: need)
        let hand = min(max(openingSites, 0), total)
        let swaps = min(max(mulligan, 0), hand)
        let empty = model.counts.map { _ in 0 }
        // Con meno siti in gioco che in mano si scelgono i migliori fra quelli in mano; altrimenti tutti i siti
        // visti sono in gioco.
        let few = Set(valid.filter { $0 < hand })
        let maxSeen = valid.max().map { max($0, hand) } ?? hand
        var result: [Int: Double] = [:]

        if swaps == 0 {
            let byDraw = model.ways(pool: model.counts, start: empty, upTo: maxSeen)
            for count in valid {
                let ways = few.contains(count)
                    ? model.ways(pool: model.counts, start: empty, draw: hand, played: count) : byDraw[count]
                result[count] = ways / binomial(total, max(count, hand))
            }
        } else {
            // Per ogni mano iniziale possibile: i siti tenuti, poi il resto pescato fra quelli non visti. Se
            // l'Atlas finisce tornano i siti rimessi in fondo: non servivano, quindi basta pescare quelli che
            // restano.
            let rest = total - hand
            for start in model.compositions(of: hand, from: model.counts) {
                let weight = zip(model.counts, start).reduce(1.0) { $0 * binomial($1.0, $1.1) }
                    / binomial(total, hand)
                let kept = model.keep(start, swaps: swaps)
                let size = kept.reduce(0, +)
                let pool = zip(model.counts, start).map { $0 - $1 }
                let byDraw = model.ways(pool: pool, start: kept, upTo: min(maxSeen - size, rest))
                for count in valid {
                    let draw = min(max(count, hand) - size, rest)
                    let ways = few.contains(count)
                        ? model.ways(pool: pool, start: kept, draw: draw, played: count) : byDraw[draw]
                    result[count, default: 0] += weight * ways / binomial(rest, draw)
                }
            }
        }
        return sites.map { min(1, result[$0] ?? 0) }
    }

    /// La probabilità con `sites` siti in gioco per ogni valore di `mulligans`, nello stesso ordine: il calcolatore
    /// mostra il confronto.
    public static func probabilities(
        of requirement: ThresholdRequirement, sites: Int, in profile: AtlasProfile, mulligans: [Int]
    ) -> [Double] {
        mulligans.map { probability(of: requirement, sites: sites, in: profile, mulligan: $0) }
    }

    /// Il nome di un valore del mulligan: «Nessun mulligan», «1 sito», «2 siti»…
    public static func mulliganLabel(_ count: Int) -> String {
        switch count {
        case ...0: "Nessun mulligan"
        case 1: "1 sito"
        default: "\(count) siti"
        }
    }

    /// Cosa conta il calcolo, in breve, con i siti del mazzo contati per effetto del testo.
    public static func modelSummary(textSites: [String]) -> String {
        var text = "La mano iniziale ha \(openingSites) siti; poi ogni sito pescato va in gioco. "
            + "Al mulligan si cambiano al più i siti scelti, solo quelli che non servono per la soglia. "
            + "Valley of Delight dà l'elemento che serve; Mirror Realm copia il sito migliore in gioco. "
            + "Il resto del testo delle carte e le altre fonti di soglia non sono considerati."
        if !textSites.isEmpty {
            text += " Contati dal testo in questo mazzo: \(textSites.joined(separator: ", "))."
        }
        return text
    }

    /// Soglia massima e costo massimo proposti dagli stepper del calcolatore.
    public static let maxThreshold = 6
    public static let maxCost = 12

    /// I valori dello stepper dei siti in gioco: da 1 ai siti dell'Atlas (almeno 1, anche con l'Atlas vuoto).
    public static func siteRange(for profile: AtlasProfile) -> ClosedRange<Int> { 1...max(profile.total, 1) }

    /// I siti in gioco da usare quando l'Atlas è cambiato: `wanted` riportato dentro `siteRange`.
    public static func sitesInPlay(_ wanted: Int, for profile: AtlasProfile) -> Int {
        let range = siteRange(for: profile)
        return min(max(wanted, range.lowerBound), range.upperBound)
    }

    /// I numeri di siti da mostrare nel grafico: da 1 al più piccolo fra `limit` e i siti dell'Atlas.
    public static func chartRange(for profile: AtlasProfile, limit: Int = 12) -> ClosedRange<Int>? {
        let upper = min(profile.total, limit)
        return upper >= 1 ? 1...upper : nil
    }

    /// Le carte dello Spellbook, una volta sola e in ordine di nome: le propone il calcolatore.
    public static func spellbookCards(in deck: Deck, catalog: CardCatalog) -> [Card] {
        let slugs = Set(deck.entries.filter { $0.zone == .spellbook }.map(\.card))
        return catalog.cards.filter { slugs.contains($0.slug) }
    }

    /// I siti dell'Atlas contati per effetto del testo, una volta sola e in ordine di nome.
    public static func textSites(in deck: Deck, catalog: CardCatalog) -> [Card] {
        let slugs = Set(deck.entries.filter { $0.zone == .atlas && SiteKind(slug: $0.card) != .printed }.map(\.card))
        return catalog.cards.filter { slugs.contains($0.slug) }
    }

    // MARK: Calcolo

    /// L'Atlas ridotto a ciò che conta per un requisito: la soglia stampata è fermata a quella richiesta e i siti
    /// che danno lo stesso contributo stanno in un solo gruppo (tutti quelli inutili insieme).
    struct Model {
        struct Slot: Hashable {
            var kind: SiteKind
            var gives: SIMD4<Int>
        }

        let need: SIMD4<Int>
        let pips: Int
        let slots: [Slot]
        let counts: [Int]
        /// Per ogni gruppo stampato che un Mirror Realm può copiare, il suo bit; -1 per gli altri (o senza Mirror).
        let bits: [Int]
        /// Il contributo di ogni bit.
        let targets: [SIMD4<Int>]
        /// Per ogni bit, i bit dei contributi che supera (inutile copiarli).
        let dominated: [Int]

        init(profile: AtlasProfile, need: [Int]) {
            let need = SIMD4(need)
            self.need = need
            pips = need.wrappedSum()
            var merged: [Slot: Int] = [:]
            for group in profile.groups {
                let gives = group.kind == .printed ? pointwiseMin(SIMD4(group.threshold), need) : .zero
                merged[Slot(kind: group.kind, gives: gives), default: 0] += group.count
            }
            let sorted = merged.sorted { a, b in
                a.key.kind != b.key.kind ? a.key.kind < b.key.kind
                    : a.key.gives.indices.map { a.key.gives[$0] }
                        .lexicographicallyPrecedes(b.key.gives.indices.map { b.key.gives[$0] })
            }
            slots = sorted.map(\.key)
            counts = sorted.map(\.value)

            let hasMirror = slots.contains { $0.kind == .mirror }
            var bits: [Int] = []
            var targets: [SIMD4<Int>] = []
            for slot in slots {
                if hasMirror, slot.kind == .printed, slot.gives != .zero {
                    bits.append(targets.count)
                    targets.append(slot.gives)
                } else {
                    bits.append(-1)
                }
            }
            self.bits = bits
            self.targets = targets
            dominated = targets.map { v in
                targets.indices.reduce(0) { mask, j in
                    targets[j] != v && all(targets[j] .<= v) ? mask | 1 << j : mask
                }
            }
        }

        /// Ciò che serve sapere di un insieme di siti per dire se copre il requisito.
        struct State: Hashable {
            var taken = 0
            /// Soglia stampata, fermata a quella richiesta.
            var have = SIMD4<Int>.zero
            /// Siti a scelta (Valley of Delight), fermati ai punti di soglia richiesti.
            var wild = 0
            var mirrors = 0
            /// Contributi stampati che un Mirror Realm può copiare (bit di `bits`), solo quelli non superati.
            var targets = 0
        }

        func adding(_ slot: Int, _ count: Int, to state: State) -> State {
            guard count > 0 else { return state }
            var next = state
            next.taken += count
            let s = slots[slot]
            switch s.kind {
            case .printed:
                next.have = pointwiseMin(state.have &+ s.gives &* count, need)
                let bit = bits[slot]
                if bit >= 0 {
                    let mask = state.targets | 1 << bit
                    next.targets = mask & ~covered(mask)
                }
            case .anyElement:
                next.wild = min(state.wild + count, pips)
            case .mirror:
                next.mirrors = min(state.mirrors + count, pips)
            }
            return next
        }

        /// I bit superati da un altro bit della maschera.
        private func covered(_ mask: Int) -> Int {
            var result = 0
            var rest = mask
            while rest != 0 {
                let bit = rest.trailingZeroBitCount
                result |= dominated[bit]
                rest &= rest - 1
            }
            return result
        }

        /// Punti di soglia che mancano, scegliendo al meglio le copie dei Mirror Realm e gli elementi delle Valley.
        func missing(_ state: State) -> Int {
            let targets = self.targets.indices.filter { state.targets & 1 << $0 != 0 }.map { self.targets[$0] }
            func search(_ have: SIMD4<Int>, _ wild: Int, _ mirrors: Int) -> Int {
                let short = max(0, (need &- have).wrappedSum() - wild)
                guard mirrors > 0, short > 0 else { return short }
                var best = short
                for target in targets {
                    best = min(best, search(pointwiseMin(have &+ target, need), wild, mirrors - 1))
                }
                // Una copia di Valley of Delight è un altro elemento a scelta.
                if state.wild > 0 { best = min(best, search(have, wild + 1, mirrors - 1)) }
                return best
            }
            return search(state.have, state.wild, state.mirrors)
        }

        func state(of counts: [Int]) -> State {
            counts.indices.reduce(State()) { adding($1, counts[$1], to: $0) }
        }

        /// I siti tenuti al mulligan: se ne cambiano al più `swaps`, solo quelli che non servono più, cioè siti
        /// stampati i cui elementi sono già coperti dalla soglia stampata dei siti tenuti (o che non danno nessun
        /// elemento richiesto). Valley of Delight e Mirror Realm si tengono sempre. Fra le scelte possibili, quella
        /// che cambia più siti; a parità, quella che tiene più soglia.
        func keep(_ hand: [Int], swaps: Int) -> [Int] {
            let size = hand.reduce(0, +)
            for kept in max(size - swaps, 0)...size {
                let options = compositions(of: kept, from: hand).filter { kept in
                    let have = state(of: kept).have
                    return slots.indices.allSatisfy { slot in
                        hand[slot] == kept[slot] || slots[slot].kind == .printed
                            && all((slots[slot].gives .== 0) .| (have .== need))
                    }
                }
                if let best = options.max(by: { value($0) < value($1) }) { return best }
            }
            return hand
        }

        private func value(_ counts: [Int]) -> Int {
            zip(slots, counts).reduce(0) { $0 + ($1.0.kind == .printed ? $1.0.gives.wrappedSum() : 1) * $1.1 }
        }

        /// Modi di pescare `draw` siti da `pool` fra cui, aggiunti a `start`, se ne possono scegliere `played` che
        /// coprono il requisito. Serve con pochi siti in mano: le enumera tutte.
        func ways(pool: [Int], start: [Int], draw: Int, played: Int) -> Double {
            compositions(of: draw, from: pool).reduce(0.0) { sum, drawn in
                let hand = zip(start, drawn).map { $0 + $1 }
                let chosen = compositions(of: min(played, hand.reduce(0, +)), from: hand)
                    .contains { missing(state(of: $0)) == 0 }
                return chosen ? sum + zip(pool, drawn).reduce(1.0) { $0 * binomial($1.0, $1.1) } : sum
            }
        }

        /// Per ogni numero di siti pescati da `pool`, fino a `limit`, i modi che, aggiunti a `start` e tutti in
        /// gioco, coprono il requisito. Programmazione dinamica sui gruppi: lo stato è (siti pescati, soglia
        /// accumulata fermata a quella richiesta, siti a scelta, Mirror Realm e contributi copiabili).
        func ways(pool: [Int], start: [Int], upTo limit: Int) -> [Double] {
            var initial = state(of: start)
            initial.taken = 0
            var states: [State: Double] = [initial: 1]
            for slot in slots.indices where pool[slot] > 0 {
                var next: [State: Double] = [:]
                next.reserveCapacity(states.count * 2)
                for (state, ways) in states {
                    for take in 0...min(pool[slot], max(limit - state.taken, 0)) {
                        next[adding(slot, take, to: state), default: 0] += ways * binomial(pool[slot], take)
                    }
                }
                states = next
            }
            var result = Array(repeating: 0.0, count: max(limit, 0) + 1)
            for (state, ways) in states where missing(state) == 0 { result[state.taken] += ways }
            return result
        }

        /// Tutti i modi di prendere `size` siti da gruppi con `limits` siti ciascuno, come numero per gruppo.
        func compositions(of size: Int, from limits: [Int]) -> [[Int]] {
            var result: [[Int]] = []
            func visit(_ index: Int, _ current: [Int], _ left: Int) {
                if index == limits.count {
                    if left == 0 { result.append(current) }
                    return
                }
                for take in 0...min(limits[index], left) { visit(index + 1, current + [take], left - take) }
            }
            visit(0, [], size)
            return result
        }
    }

    static func binomial(_ n: Int, _ k: Int) -> Double {
        guard k >= 0, k <= n else { return 0 }
        let k = min(k, n - k)
        var result = 1.0
        for i in 0..<k { result = result * Double(n - i) / Double(i + 1) }
        return result.rounded()
    }
}
