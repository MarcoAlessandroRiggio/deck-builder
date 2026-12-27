import Foundation

/// L'«indice di Merlino»: dice se Merlin è ragionevolmente giocabile in un mazzo.
///
/// Merlin, durante il proprio turno, guarda la prossima magia dello Spellbook e può lanciarla se è una magic.
/// Quindi contano due cose: riuscire a metterlo in gioco (la sua soglia e il suo costo con l'Atlas del mazzo) e
/// quante volte la carta in cima allo Spellbook è una magic che, con Merlin in gioco, si riesce anche a lanciare.
///
/// Modello: probabilità di soglia di `ThresholdOdds`, senza mulligan, con i siti in gioco scelti dalla persona (di
/// più per le magic che costano di più). Il mana speso nel turno e il resto del testo delle carte non contano.
/// Merlin stesso non è fra le carte che si possono trovare in cima; il mazzo non deve per forza contenerlo.
public struct MerlinIndex: Hashable, Sendable {
    public enum Verdict: Int, Hashable, Sendable, Comparable {
        case unplayable, borderline, playable

        public var label: String {
            switch self {
            case .unplayable: "Sconsigliato"
            case .borderline: "Al limite"
            case .playable: "Giocabile"
            }
        }

        public static func < (a: Verdict, b: Verdict) -> Bool { a.rawValue < b.rawValue }
    }

    public static let slug = "merlin"
    /// Siti in gioco con cui si fanno i conti: li sceglie la persona. Meno di 3 non bastano mai a pagare Merlin.
    public static let defaultSites = 5
    public static let siteCounts = 3...10
    /// Probabilità di poterlo lanciare: soglie per «giocabile» e «al limite».
    public static let goodAccess = 0.6
    public static let minimumAccess = 0.4
    /// Quota dello Spellbook che è una magic lanciabile. La soglia per «giocabile» la sceglie la persona, in
    /// percentuale e a passi di `shareStep`; quella per «al limite» è il 20% (o la soglia scelta, se più bassa).
    public static let defaultSharePercent = 35
    public static let sharePercents = 5...100
    public static let shareStep = 5
    public static let minimumSharePercent = 20

    /// `percent` riportato a un passo valido (un valore salvato potrebbe non esserlo).
    public static func sharePercent(_ percent: Int) -> Int {
        let range = sharePercents
        let clamped = min(max(percent, range.lowerBound), range.upperBound)
        return (clamped + shareStep / 2) / shareStep * shareStep
    }

    /// `count` riportato fra i valori che si possono scegliere.
    public static func sites(_ count: Int) -> Int {
        min(max(count, siteCounts.lowerBound), siteCounts.upperBound)
    }

    /// I siti in gioco usati da questo indice.
    public let sites: Int
    /// Le soglie usate da questo indice.
    public let goodShare: Double
    public let minimumShare: Double

    /// Probabilità di avere soglia e mana per Merlin con `sites` siti in gioco.
    public let access: Double
    /// Probabilità che la prossima magia sia una magic che si riesce a lanciare.
    public let share: Double
    /// Le magic nello Spellbook e le carte in cui cercarle (Merlin escluso).
    public let magics: Int
    public let spells: Int
    /// Il mazzo contiene già Merlin nello Spellbook.
    public let inDeck: Bool

    /// Da 0 a 100: 100 quando entrambe le condizioni sono da «giocabile». Vale la più debole delle due.
    public var score: Int {
        let ratio = min(1, access / Self.goodAccess, share / goodShare)
        return Int((ratio * 100 + 1e-9).rounded(.down))
    }

    public var verdict: Verdict { min(accessVerdict, shareVerdict) }
    public var accessVerdict: Verdict { Self.verdict(access, good: Self.goodAccess, minimum: Self.minimumAccess) }
    public var shareVerdict: Verdict { Self.verdict(share, good: goodShare, minimum: minimumShare) }

    private static func verdict(_ value: Double, good: Double, minimum: Double) -> Verdict {
        if value >= good - 1e-9 { return .playable }
        return value >= minimum - 1e-9 ? .borderline : .unplayable
    }

    /// nil se Merlin non è nel catalogo o lo Spellbook non ha altre carte.
    public init?(
        deck: Deck, catalog: CardCatalog, sharePercent: Int = defaultSharePercent, sites: Int = defaultSites
    ) {
        let inPlay = Self.sites(sites)
        guard let merlin = catalog[Self.slug] else { return nil }
        let spellbook = deck.entries.filter { $0.zone == .spellbook }
        let others = spellbook.filter { $0.card != Self.slug }
        let spells = others.reduce(0) { $0 + $1.count }
        guard spells > 0 else { return nil }

        let profile = AtlasProfile(deck: deck, catalog: catalog)
        let summon = ThresholdRequirement(card: merlin)
        func odds(_ requirement: ThresholdRequirement, sites: Int) -> Double {
            ThresholdOdds.probability(of: requirement, sites: min(sites, profile.total), in: profile)
        }

        var magics = 0
        var castable = 0.0
        for entry in others {
            guard let card = catalog[entry.card], card.engine.type == "Magic" else { continue }
            magics += entry.count
            // Con Merlin in gioco: la sua soglia c'è già, quindi si conta quella della magic sapendo di avere la sua.
            var both = ThresholdRequirement(card: card)
            both.cost = max(both.cost, summon.cost)
            for element in Element.allCases { both[element] = max(both[element], summon[element]) }
            let sites = max(inPlay, both.cost)
            let base = odds(summon, sites: sites)
            if base > 0 { castable += Double(entry.count) * min(1, odds(both, sites: sites) / base) }
        }

        access = odds(summon, sites: inPlay)
        self.sites = inPlay
        share = castable / Double(spells)
        self.magics = magics
        self.spells = spells
        inDeck = others.count < spellbook.count
        let good = Self.sharePercent(sharePercent)
        goodShare = Double(good) / 100
        minimumShare = Double(min(good, Self.minimumSharePercent)) / 100
    }
}
