import Foundation

/// La composizione dell'Atlas: quali elementi danno i siti e se bastano per le soglie chieste dallo Spellbook.
///
/// Conta la soglia stampata. I siti che la danno per effetto del testo (`SiteKind.textSites`) stanno a parte: non
/// si sa in anticipo quale elemento daranno. Un sito assente dal catalogo conta fra quelli senza soglia.
public struct AtlasComposition: Equatable, Sendable {
    /// Un elemento non è abbastanza coperto quando la quota data dai siti è sotto a quella chiesta di almeno
    /// un decimo del totale, o quando nessun sito lo dà.
    static let tolerance = 10

    public struct Row: Equatable, Sendable {
        public var element: Element
        /// Siti che danno l'elemento, anche insieme ad altri.
        public var sites = 0
        /// Soglia dell'elemento stampata sullo Spellbook e sui siti, sommando le copie.
        public var asked = 0
        public var given = 0
        /// Le stesse, come quota di quella di tutti gli elementi.
        public var askedShare = 0.0
        public var givenShare = 0.0
        /// I siti ne danno poco rispetto a quanto lo Spellbook ne chiede.
        public var isShort = false
    }

    /// Una riga per elemento, nell'ordine di `Element.allCases`.
    public private(set) var rows: [Row]
    /// Tutti i siti dell'Atlas.
    public private(set) var total = 0
    /// Siti che danno più di un elemento.
    public private(set) var multiple = 0
    /// Siti che non danno soglia.
    public private(set) var none = 0
    /// Siti che danno soglia per effetto del testo.
    public private(set) var fromText = 0

    public init(deck: Deck, catalog: CardCatalog) {
        rows = Element.allCases.map { Row(element: $0) }
        for entry in deck.entries where entry.count > 0 {
            let threshold = Element.allCases.map { catalog[entry.card]?.threshold($0) ?? 0 }
            if entry.zone == .spellbook {
                for index in rows.indices { rows[index].asked += threshold[index] * entry.count }
            }
            guard entry.zone == .atlas else { continue }
            total += entry.count
            guard SiteKind(slug: entry.card) == .printed else {
                fromText += entry.count
                continue
            }
            for index in rows.indices where threshold[index] > 0 {
                rows[index].sites += entry.count
                rows[index].given += threshold[index] * entry.count
            }
            switch threshold.count(where: { $0 > 0 }) {
            case 0: none += entry.count
            case 1: break
            default: multiple += entry.count
            }
        }
        let asked = rows.reduce(0) { $0 + $1.asked }
        let given = rows.reduce(0) { $0 + $1.given }
        for index in rows.indices {
            let row = rows[index]
            rows[index].askedShare = asked == 0 ? 0 : Double(row.asked) / Double(asked)
            rows[index].givenShare = given == 0 ? 0 : Double(row.given) / Double(given)
            // Con gli interi il confronto al limite è esatto.
            rows[index].isShort = total > 0 && row.asked > 0 && (row.given == 0
                || Self.tolerance * (row.asked * given - row.given * asked) >= asked * given)
        }
    }

    /// La quota di `count` siti sull'Atlas.
    public func share(_ count: Int) -> Double { total == 0 ? 0 : Double(count) / Double(total) }
}
