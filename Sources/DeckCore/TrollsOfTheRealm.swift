import Foundation

/// I prezzi del negozio trollsoftherealm.com, dall'API pubblica del suo WooCommerce. Si chiede solo la carta
/// che la persona apre; niente scaricamento del catalogo.
public struct TrollsOfTheRealm: Sendable {
    public static let host = "trollsoftherealm.com"
    private static let api = URL(string: "https://trollsoftherealm.com/wp-json/wc/store/v1/products")!
    /// Oltre le 300 inserzioni per un nome non si va avanti.
    private static let maxPages = 3
    private static let pageSize = 100

    private let transport: DiscordClient.Transport

    public init(transport: @escaping DiscordClient.Transport = DiscordClient.network) {
        self.transport = transport
    }

    public struct Failure: LocalizedError, Equatable {
        public var status: Int
        public var errorDescription: String? { "Trolls of the Realm non ha risposto (codice \(status))." }
    }

    public static func searchPage(_ name: String) -> URL {
        URL(string: "https://trollsoftherealm.com/")!
            .appending(queryItems: [.init(name: "s", value: name), .init(name: "post_type", value: "product")])
    }

    public func quotes(for card: Card) async throws -> [PriceQuote] {
        var products: [Product] = []
        for page in 1...Self.maxPages {
            let url = Self.api.appending(queryItems: [
                .init(name: "search", value: card.name), .init(name: "per_page", value: "\(Self.pageSize)"),
                .init(name: "page", value: "\(page)"),
            ])
            var request = URLRequest(url: url)
            request.setValue("DeckBuilder", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 20
            let (data, status) = try await transport(request)
            guard status == 200 else { throw Failure(status: status) }
            let found = try JSONDecoder().decode([Product].self, from: data)
            products += found
            if found.count < Self.pageSize { break }
        }
        return Self.quotes(products, cardNamed: card.name)
    }

    // MARK: Lettura delle risposte

    struct Product: Decodable {
        struct Named: Decodable { var name: String }
        struct Attribute: Decodable {
            var name: String
            var terms: [Named]
        }
        struct Prices: Decodable {
            var price: String
            var currency_code: String
            var currency_minor_unit: Int
        }
        var name: String
        var permalink: String
        var is_in_stock: Bool
        var prices: Prices
        var categories: [Named]
        var attributes: [Attribute]

        func attribute(_ name: String) -> String? {
            attributes.first { $0.name == name }?.terms.first.map { TrollsOfTheRealm.unescape($0.name) }
        }
    }

    static func quotes(_ products: [Product], cardNamed name: String) -> [PriceQuote] {
        products.compactMap { product in
            // Solo carte: niente tappetini, sigillati, segnalini e playset.
            let categories = product.categories.map { unescape($0.name) }
            guard categories.contains(where: { $0.contains("Singles") || $0.hasPrefix("Promo") || $0.hasPrefix("Curios") || $0 == "Graded" })
            else { return nil }
            let title = unescape(product.name)
            guard isListing(title, of: name) else { return nil }
            let lower = title.lowercased()
            let finish = product.attribute("Finish")
            let foil = finish == "Foil" || (finish != "Non Foil" && lower.contains("foil") && !lower.contains("non foil"))
            var set = product.attribute("Set") ?? "Altro"
            if set.hasPrefix("Promo") { set = "Promo" }
            let minor = Int(product.prices.price) ?? 0
            let amount = minor > 0
                ? Decimal(sign: .plus, exponent: -product.prices.currency_minor_unit, significand: Decimal(minor)) : nil
            let url = URL(string: product.permalink).flatMap { $0.scheme == "https" && $0.host() == host ? $0 : nil }
            return PriceQuote(
                source: .trollsOfTheRealm, title: title.split(separator: " ").joined(separator: " "), set: set,
                foil: foil, note: note(lower), amount: amount, currency: product.prices.currency_code,
                available: product.is_in_stock && amount != nil, url: url)
        }
    }

    /// Sigle di set, rarità e parole che il negozio mette dopo il nome della carta.
    private static let marks: Set<String> = [
        "α", "β", "al", "fvl", "ord", "exc", "el", "un", "foil", "promo", "store", "kit", "gencon", "essen", "pcg",
        "graded",
    ]

    /// «Spire α Ord.» e «Spire (foil) – Dust Reward Promo» sono Spire; «Spire Lich» no.
    static func isListing(_ title: String, of name: String) -> Bool {
        var base = title.replacingOccurrences(of: #"\([^)]*\)?"#, with: " ", options: .regularExpression)
        if let dash = base.range(of: #"\s[–-]\s"#, options: .regularExpression) {
            base = String(base[..<dash.lowerBound])
        }
        let words = CardCatalog.normalize(base).split(separator: " ").map(String.init)
        let wanted = CardCatalog.normalize(name).split(separator: " ").map(String.init)
        guard !wanted.isEmpty, words.starts(with: wanted) else { return false }
        return words.dropFirst(wanted.count).allSatisfy { marks.contains($0) || Int($0) != nil }
    }

    private static func note(_ title: String) -> String? {
        if title.contains("graded") { return "Gradata" }
        if title.contains("lightly played") { return "Lightly played" }
        if title.contains("set of") || title.contains("package") || title.contains("4 foils") { return "Più carte" }
        return nil
    }

    /// I nomi arrivano con le entità HTML (`&#8211;`, `&amp;`).
    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else {
                result.append(rest.removeFirst())
                continue
            }
            let entity = rest[rest.index(after: start)..<end]
            let number = entity.hasPrefix("#x") ? UInt32(entity.dropFirst(2), radix: 16)
                : entity.hasPrefix("#") ? UInt32(entity.dropFirst()) : nil
            if let number, let scalar = Unicode.Scalar(number) {
                result.unicodeScalars.append(scalar)
            } else if let known = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " "][String(entity)] {
                result += known
            } else {
                result += rest[...end]
            }
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }
}
