import Foundation

/// L'«indice delle corti»: quanto il mazzo regge una Court of Equity (le magie Elite costano 1 in più, le Unique 2) o
/// una Mobbed Court (lanciandole si perdono 1 e 2 vite). Le due tasse hanno gli stessi numeri, quindi l'indice è uno.
///
/// Conta lo Spellbook: i siti non si lanciano, e Avatar, Collection e Maybeboard non si pescano.
public struct CourtIndex: Hashable, Sendable {
    public enum Verdict: Hashable, Sendable {
        case unsustainable, borderline, sustainable

        public var label: String {
            switch self {
            case .unsustainable: "Insostenibile"
            case .borderline: "Al limite"
            case .sustainable: "Sostenibile"
            }
        }
    }

    /// Tassa media per magia (mana o vite) fino a cui le corti sono «sostenibili» e «al limite».
    public static let sustainableTax = 0.25
    public static let borderlineTax = 0.5

    public let elites: Int
    public let uniques: Int
    public let spells: Int

    /// Mana (o vite) in più per ogni magia lanciata, in media.
    public var tax: Double { Double(elites + 2 * uniques) / Double(spells) }

    /// Da 0 a 100: 100 senza Elite né Unique; ogni centesimo di tassa media toglie un punto.
    public var score: Int { Int((max(0, 1 - tax) * 100 + 1e-9).rounded(.down)) }

    public var verdict: Verdict {
        if tax <= Self.sustainableTax + 1e-9 { return .sustainable }
        return tax <= Self.borderlineTax + 1e-9 ? .borderline : .unsustainable
    }

    /// nil se lo Spellbook è vuoto.
    public init?(deck: Deck, catalog: CardCatalog) {
        var elites = 0
        var uniques = 0
        var spells = 0
        for entry in deck.entries where entry.zone == .spellbook {
            spells += entry.count
            switch catalog[entry.card]?.rarity {
            case "Elite": elites += entry.count
            case "Unique": uniques += entry.count
            default: break
            }
        }
        guard spells > 0 else { return nil }
        self.elites = elites
        self.uniques = uniques
        self.spells = spells
    }
}
