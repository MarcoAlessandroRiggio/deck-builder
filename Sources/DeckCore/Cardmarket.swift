import Foundation

/// I prezzi di Cardmarket, dai due file che pubblica ogni giorno: il catalogo dei prodotti e il listino. Sono valori
/// aggregati (tendenza, minimo, medie), non le singole offerte. Il sito non si legge.
public struct Cardmarket: Sendable {
    /// Il numero con cui Cardmarket indica Sorcery: Contested Realm.
    private static let game = 25
    private static let base = URL(string: "https://downloads.s3.cardmarket.com/productCatalog/")!
    public static let maxAge: TimeInterval = 24 * 3600

    /// Il catalogo dà solo il numero dell'espansione. Una nuova va aggiunta qui; intanto risulta «Altro set».
    private static let expansions = [
        6771: "Alpha", 6775: "Beta", 6778: "Arthurian Legends", 6779: "Gothic", 6780: "Promo", 6781: "Dragonlord",
        6782: "Frost Mage vs Lavamancer",
    ]

    private let folder: URL
    private let transport: DiscordClient.Transport

    public init(folder: URL, transport: @escaping DiscordClient.Transport = DiscordClient.network) {
        self.folder = folder
        self.transport = transport
    }

    public struct Failure: LocalizedError, Equatable {
        public var status: Int
        public var errorDescription: String? { "Cardmarket non ha dato il listino (codice \(status))." }
    }

    public static func searchPage(_ name: String) -> URL {
        URL(string: "https://www.cardmarket.com/en/Sorcery/Products/Search")!
            .appending(queryItems: [.init(name: "searchString", value: name)])
    }

    public func quotes(for card: Card, now: Date = .now) async throws -> [PriceQuote] {
        let catalog: Catalog = try await file("productList/products_singles_\(Self.game).json", now: now)
        let guide: Guide = try await file("priceGuide/price_guide_\(Self.game).json", now: now)
        return Self.quotes(catalog, guide, card: card)
    }

    /// Il file salvato se ha meno di un giorno, altrimenti quello nuovo. Si salva solo ciò che si legge.
    private func file<File: Decodable>(_ path: String, now: Date) async throws -> File {
        let url = Self.base.appending(path: path)
        let local = folder.appending(path: url.lastPathComponent)
        let saved = (try? local.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let saved, now.timeIntervalSince(saved) < Self.maxAge, let data = try? Data(contentsOf: local),
            let file = try? JSONDecoder().decode(File.self, from: data)
        {
            return file
        }
        var request = URLRequest(url: url)
        request.setValue("DeckBuilder", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let (data, status) = try await transport(request)
        guard status == 200 else { throw Failure(status: status) }
        let file = try JSONDecoder().decode(File.self, from: data)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: local, options: .atomic)
        return file
    }

    // MARK: Lettura dei file

    struct Catalog: Decodable {
        struct Product: Decodable {
            var idProduct: Int
            var name: String
            var idExpansion: Int
        }
        var products: [Product]
    }

    struct Guide: Decodable {
        struct Row: Decodable {
            var idProduct: Int
            var low: Decimal?
            var trend: Decimal?
            var avg30: Decimal?
            var lowFoil: Decimal?
            var trendFoil: Decimal?
            var avg30Foil: Decimal?

            enum CodingKeys: String, CodingKey {
                case idProduct, low, trend, avg30
                case lowFoil = "low-foil"
                case trendFoil = "trend-foil"
                case avg30Foil = "avg30-foil"
            }
        }
        var createdAt: String?
        var priceGuides: [Row]
    }

    static func quotes(_ catalog: Catalog, _ guide: Guide, card: Card) -> [PriceQuote] {
        let wanted = CardCatalog.normalize(card.name)
        let products = catalog.products.filter { CardCatalog.normalize($0.name) == wanted }
        guard !products.isEmpty else { return [] }
        let rows = Dictionary(guide.priceGuides.map { ($0.idProduct, $0) }, uniquingKeysWith: { a, _ in a })
        let date = guide.createdAt.flatMap {
            try? Date($0, strategy: .iso8601)
        }
        return products.flatMap { product -> [PriceQuote] in
            guard let row = rows[product.idProduct] else { return [] }
            let set = expansions[product.idExpansion] ?? "Altro set"
            // Il listino ripete il minimo anche per finiture che non esistono: decide il catalogo ufficiale.
            let finishes = Set(card.printings
                .filter { CardCatalog.normalize($0.set.name) == CardCatalog.normalize(set) }
                .map(\.meta.finish))
            func quote(foil: Bool, trend: Decimal?, low: Decimal?, average: Decimal?) -> PriceQuote? {
                guard finishes.isEmpty || finishes.contains(foil ? "Foil" : "Standard") else { return nil }
                func positive(_ value: Decimal?) -> Decimal? { value.flatMap { $0 > 0 ? $0 : nil } }
                let trend = positive(trend), low = positive(low), average = positive(average)
                guard let amount = trend ?? low ?? average else { return nil }
                let label = trend != nil ? "Tendenza" : low != nil ? "Minimo" : "Media 30 giorni"
                return PriceQuote(
                    source: .cardmarket, title: product.name, set: set, foil: foil, amount: amount, available: true,
                    url: URL(string: "https://www.cardmarket.com/en/Sorcery/Products?idProduct=\(product.idProduct)"),
                    valueLabel: label, low: label == "Minimo" ? nil : low,
                    average30: label == "Media 30 giorni" ? nil : average, asOf: date)
            }
            return [
                quote(foil: false, trend: row.trend, low: row.low, average: row.avg30),
                quote(foil: true, trend: row.trendFoil, low: row.lowFoil, average: row.avg30Foil),
            ].compactMap { $0 }
        }
    }
}
