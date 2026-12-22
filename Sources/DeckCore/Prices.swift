import Foundation

// I prezzi di una carta: il modello comune a tutte le fonti, il raggruppamento per stampa e la cache.

public enum PriceSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case trollsOfTheRealm
    case cardmarket
    case cardTrader
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .trollsOfTheRealm: "Trolls of the Realm"
        case .cardmarket: "Cardmarket"
        case .cardTrader: "CardTrader"
        }
    }

    /// La ricerca della carta sul sito della fonte, da aprire nel browser.
    public func searchPage(for card: Card) -> URL {
        switch self {
        case .trollsOfTheRealm: TrollsOfTheRealm.searchPage(card.name)
        case .cardmarket: Cardmarket.searchPage(card.name)
        case .cardTrader: CardTrader.searchPage()
        }
    }
}

/// Un prezzo trovato per una carta.
public struct PriceQuote: Codable, Hashable, Sendable, Identifiable {
    public var source: PriceSource
    /// Il titolo dell'inserzione così come lo scrive la fonte.
    public var title: String
    public var set: String
    public var foil: Bool
    /// Condizione o particolarità che cambiano il prezzo (usata, gradata, confezione di più carte).
    public var note: String?
    /// Nil se la fonte non indica un prezzo.
    public var amount: Decimal?
    public var currency: String
    public var available: Bool
    public var url: URL?
    /// Che valore è `amount` quando non è un prezzo di vendita (tendenza, minimo, media).
    public var valueLabel: String?
    public var low: Decimal?
    public var average30: Decimal?
    /// La data del listino, se la fonte la dice.
    public var asOf: Date?

    public var id: String { [source.rawValue, title, set, foil ? "f" : "n", url?.absoluteString ?? ""].joined(separator: "|") }

    public init(
        source: PriceSource, title: String, set: String, foil: Bool, note: String? = nil, amount: Decimal?,
        currency: String = "EUR", available: Bool, url: URL? = nil, valueLabel: String? = nil, low: Decimal? = nil,
        average30: Decimal? = nil, asOf: Date? = nil
    ) {
        self.source = source
        self.title = title
        self.set = set
        self.foil = foil
        self.note = note
        self.amount = amount
        self.currency = currency
        self.available = available
        self.url = url
        self.valueLabel = valueLabel
        self.low = low
        self.average30 = average30
        self.asOf = asOf
    }
}

/// I prezzi di una stampa (set e finitura).
public struct PriceGroup: Hashable, Sendable, Identifiable {
    public var set: String
    public var foil: Bool
    public var quotes: [PriceQuote]

    public var id: String { "\(set)|\(foil)" }
    public var title: String { foil ? "\(set) · Foil" : set }

    private static let setOrder = [
        "Alpha", "Beta", "Arthurian Legends", "Dragonlord", "Gothic", "Frost Mage vs Lavamancer",
    ]

    /// Per set in ordine di uscita (quelli non in elenco in coda, per nome), prima le normali poi le foil; dentro,
    /// per fonte (valori di natura diversa non si confrontano) e, nella stessa, prima ciò che si può comprare, dal
    /// meno caro.
    public static func group(_ quotes: [PriceQuote]) -> [PriceGroup] {
        func rank(_ set: String) -> (Int, String) { (setOrder.firstIndex(of: set) ?? setOrder.count, set) }
        let grouped = Dictionary(grouping: quotes) { "\($0.set)|\($0.foil)" }
        return grouped.values.map { quotes in
            let sorted = quotes.sorted { a, b in
                if a.source != b.source {
                    return PriceSource.allCases.firstIndex(of: a.source)! < PriceSource.allCases.firstIndex(of: b.source)!
                }
                if a.available != b.available { return a.available }
                if a.amount != b.amount {
                    return (a.amount ?? .greatestFiniteMagnitude) < (b.amount ?? .greatestFiniteMagnitude)
                }
                return a.title < b.title
            }
            return PriceGroup(set: quotes[0].set, foil: quotes[0].foil, quotes: sorted)
        }
        .sorted { a, b in
            if a.set != b.set { return rank(a.set) < rank(b.set) }
            return !a.foil && b.foil
        }
    }
}

/// Quali prezzi mostrare: un'edizione (set) e una finitura per volta.
public struct EditionChoice: Equatable, Sendable {
    /// Le edizioni con almeno un prezzo, in ordine di uscita.
    public var sets: [String]
    public var set: String?
    public var foil: Bool
    /// Falso se quell'edizione ha una sola finitura: l'interruttore non si può muovere.
    public var canToggle: Bool
    public var quotes: [PriceQuote]

    /// Senza un'edizione scelta (`wantsSet` nil) si parte dalla più economica.
    public init(_ all: [PriceQuote], wantsSet: String?, wantsFoil: Bool) {
        let groups = PriceGroup.group(all)
        let editions: [String] = groups.map(\.set).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        let chosen = wantsSet.flatMap { editions.contains($0) ? $0 : nil } ?? Self.cheapest(all) ?? editions.first
        sets = editions
        let edition = groups.filter { $0.set == chosen }
        set = chosen
        canToggle = edition.count == 2
        let finish = edition.count == 2 ? wantsFoil : edition.first?.foil ?? false
        foil = finish
        quotes = edition.first(where: { $0.foil == finish })?.quotes ?? []
    }

    /// Il set con il prezzo più basso fra le copie che si possono comprare, guardando le normali; le foil solo se
    /// di normali non ce ne sono.
    private static func cheapest(_ quotes: [PriceQuote]) -> String? {
        let priced = quotes.filter { $0.available && $0.amount != nil }
        let normal = priced.filter { !$0.foil }
        return (normal.isEmpty ? priced : normal).min { ($0.amount!, $0.set) < ($1.amount!, $1.set) }?.set
    }
}

/// I prezzi già chiesti, su disco: per non ripetere la richiesta ogni volta che si apre la stessa carta.
public struct PriceCache: Sendable {
    public struct Entry: Codable, Sendable {
        public var date: Date
        public var quotes: [PriceQuote]
    }

    public static let maxAge: TimeInterval = 6 * 3600

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private func file(_ source: PriceSource, _ slug: String) -> URL {
        let name = slug.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        return folder.appending(path: "\(source.rawValue)-\(name).json")
    }

    /// Anche scaduta: chi chiama decide con `isFresh`, e senza rete meglio un prezzo vecchio con la sua data.
    public func entry(_ source: PriceSource, slug: String) -> Entry? {
        guard let data = try? Data(contentsOf: file(source, slug)) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    public static func isFresh(_ entry: Entry, now: Date = .now) -> Bool {
        let age = now.timeIntervalSince(entry.date)
        return age >= 0 && age < maxAge
    }

    public func store(_ entry: Entry, _ source: PriceSource, slug: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(entry).write(to: file(source, slug), options: .atomic)
    }
}

/// L'esito della richiesta a una fonte: i prezzi (anche vecchi, se la richiesta di ora non è riuscita).
public struct PriceResult: Sendable {
    public var entry: PriceCache.Entry?
    public var error: String?

    /// La cache se è recente, altrimenti la richiesta; `force` la rifà comunque. Se non riesce restano i prezzi
    /// salvati, con l'errore accanto.
    public static func load(
        _ source: PriceSource, slug: String, cache: PriceCache, force: Bool = false, now: Date = .now,
        fetch: @Sendable () async throws -> [PriceQuote]
    ) async -> PriceResult {
        let saved = cache.entry(source, slug: slug)
        if !force, let saved, PriceCache.isFresh(saved, now: now) { return PriceResult(entry: saved) }
        do {
            let entry = PriceCache.Entry(date: now, quotes: try await fetch())
            cache.store(entry, source, slug: slug)
            return PriceResult(entry: entry)
        } catch {
            return PriceResult(entry: saved, error: error.localizedDescription)
        }
    }
}
