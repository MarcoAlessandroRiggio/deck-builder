import Foundation

public struct CardTraderConfig: Sendable {
    /// Indirizzo della Lambda (output `CardTraderUrl` dello stack); nil se non è configurata.
    public var server: URL?

    public init(server: URL?) {
        self.server = server
    }

    public static let standard = CardTraderConfig(
        server: URL(string: "https://d7d3cqoarouubtwkwdmkmp55ha0thqli.lambda-url.eu-central-1.on.aws/"))
}

/// Le offerte di CardTrader, chieste al nostro server (la Lambda di `deck-builder-infra`), che le inoltra all'API
/// ufficiale: il token di CardTrader vale per tutto l'account e resta là. Da qui parte solo il token Discord.
public struct CardTrader: Sendable {
    /// Il token Discord; con `true` va rinnovato perché il server lo ha rifiutato.
    public typealias Token = @Sendable (Bool) async throws -> String
    /// Giochi, espansioni e schede delle carte cambiano solo quando esce un set.
    public static let catalogMaxAge: TimeInterval = 7 * 24 * 3600

    private static let sets = [
        "Alpha", "Beta", "Arthurian Legends", "Dragonlord", "Gothic", "Frost Mage vs Lavamancer",
    ]

    private let server: URL
    private let token: Token
    private let folder: URL
    private let transport: DiscordClient.Transport

    public init(
        server: URL, folder: URL, token: @escaping Token,
        transport: @escaping DiscordClient.Transport = CardTrader.network
    ) {
        self.server = server
        self.token = token
        self.folder = folder
        self.transport = transport
    }

    public static let network: DiscordClient.Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request, delegate: NoRedirect())
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    public struct Failure: LocalizedError, Equatable {
        public var status: Int
        /// Il motivo, come lo scrive il server.
        public var message: String?
        public var errorDescription: String? { message ?? "CardTrader non ha risposto (codice \(status))." }

        public init(status: Int, message: String? = nil) {
            self.status = status
            self.message = message
        }
    }

    public struct MissingGame: LocalizedError, Equatable {
        public var errorDescription: String? { "CardTrader non elenca Sorcery fra i suoi giochi." }
    }

    public static func searchPage() -> URL {
        URL(string: "https://www.cardtrader.com/en/sorcery")!
    }

    public func quotes(for card: Card, now: Date = .now) async throws -> [PriceQuote] {
        let wanted = CardCatalog.normalize(card.name)
        var quotes: [PriceQuote] = []
        for expansion in try await expansions(now: now) {
            let blueprints: [Blueprint] = try await cached("blueprints-\(expansion.id)", now: now) {
                try await get("blueprints/export", ["expansion_id": "\(expansion.id)"], as: Listing<Blueprint>.self).items
            }
            for blueprint in blueprints where CardCatalog.normalize(blueprint.name) == wanted {
                var offers: [Int: Offer] = [:]
                // La risposta ha solo le 25 offerte meno care: le foil si chiedono a parte, o non comparirebbero.
                for foil in ["false", "true"] {
                    let found = try await get(
                        "marketplace/products", ["blueprint_id": "\(blueprint.id)", "foil": foil],
                        as: [String: [Offer]].self)
                    for offer in found.values.joined() { offers[offer.id] = offer }
                }
                quotes += Self.quotes(Array(offers.values), blueprint: blueprint.id, set: Self.set(expansion.name))
            }
        }
        return quotes
    }

    // MARK: Catalogo

    private func expansions(now: Date) async throws -> [Expansion] {
        try await cached("expansions", now: now) {
            let games = try await get("games", as: Listing<Game>.self).items
            guard let game = games.first(where: { CardCatalog.normalize($0.name).contains("sorcery") }) else {
                throw MissingGame()
            }
            return try await get("expansions", as: Listing<Expansion>.self).items.filter { $0.gameID == game.id }
        }
    }

    /// Ciò che è stato scaricato da meno di una settimana, altrimenti lo richiede e lo salva (se non è vuoto).
    private func cached<Item: Codable>(_ name: String, now: Date, load: () async throws -> [Item]) async throws -> [Item] {
        let local = folder.appending(path: "\(name).json")
        let saved = (try? local.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let saved, now.timeIntervalSince(saved) < Self.catalogMaxAge, let data = try? Data(contentsOf: local),
            let items = try? JSONDecoder().decode([Item].self, from: data)
        {
            return items
        }
        let items = try await load()
        if !items.isEmpty {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(items).write(to: local, options: .atomic)
        }
        return items
    }

    private func get<Response: Decodable>(
        _ path: String, _ query: [String: String] = [:], as type: Response.Type
    ) async throws -> Response {
        var url = server.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var renew = false
        while true {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(try await token(renew))", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 30
            let (data, status) = try await transport(request)
            if status == 200 { return try JSONDecoder().decode(Response.self, from: data) }
            // Il token Discord può essere stato revocato prima della scadenza: si rinnova una volta.
            if status == 401 {
                if renew { throw DiscordError.loginAgain }
                renew = true
                continue
            }
            let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw Failure(status: status, message: answer?["message"] as? String)
        }
    }

    // MARK: Lettura delle risposte

    /// Un elenco, diretto o dentro `array`.
    struct Listing<Item: Decodable>: Decodable {
        var items: [Item]

        private enum CodingKeys: String, CodingKey { case array }

        init(from decoder: Decoder) throws {
            if let wrapped = try? decoder.container(keyedBy: CodingKeys.self) {
                items = try wrapped.decode([Item].self, forKey: .array)
            } else {
                items = try [Item](from: decoder)
            }
        }
    }

    struct Game: Decodable {
        var id: Int
        var name: String
    }

    struct Expansion: Codable {
        var id: Int
        var gameID: Int
        var name: String

        enum CodingKeys: String, CodingKey {
            case id, name
            case gameID = "game_id"
        }
    }

    struct Blueprint: Codable {
        var id: Int
        var name: String
    }

    struct Offer: Decodable {
        struct Price: Decodable {
            var cents: Int
            var currency: String
        }
        struct Seller: Decodable {
            var countryCode: String?
            var viaHub: Bool?

            enum CodingKeys: String, CodingKey {
                case countryCode = "country_code"
                case viaHub = "can_sell_via_hub"
            }
        }
        var id: Int
        var name: String?
        var price: Price
        var properties: [String: JSONValue]?
        var seller: Seller?
        var graded: Bool?
        var onVacation: Bool?
        var bundleSize: Int?

        enum CodingKeys: String, CodingKey {
            case id, price, graded
            case name = "name_en"
            case properties = "properties_hash"
            case seller = "user"
            case onVacation = "on_vacation"
            case bundleSize = "bundle_size"
        }

        /// La proprietà si chiama in modo diverso per ogni gioco (`mtg_foil`, …): conta come finisce.
        var foil: Bool {
            properties?.contains { $0.key.hasSuffix("foil") && $0.value == .bool(true) } ?? false
        }

        var condition: String? {
            if case .string(let condition) = properties?["condition"] { condition } else { nil }
        }
    }

    /// Il nome dell'espansione riportato a quello usato dalle altre fonti.
    static func set(_ expansion: String) -> String {
        let name = CardCatalog.normalize(expansion)
        if name.contains("promo") { return "Promo" }
        return sets.first { CardCatalog.normalize($0) == name } ?? expansion
    }

    /// Per ogni finitura l'offerta meno cara e, se è in condizioni peggiori, anche la meno cara Near Mint o Mint.
    /// Si saltano le gradate, le confezioni di più copie e chi è in vacanza.
    static func quotes(_ offers: [Offer], blueprint: Int, set: String) -> [PriceQuote] {
        let usable = offers.filter {
            $0.price.cents > 0 && $0.graded != true && $0.onVacation != true && ($0.bundleSize ?? 1) == 1
        }
        .sorted { ($0.price.cents, $0.id) < ($1.price.cents, $1.id) }
        return [false, true].flatMap { foil -> [PriceQuote] in
            let finish = usable.filter { $0.foil == foil }
            guard let cheapest = finish.first else { return [] }
            var chosen = [cheapest]
            if let mint = finish.first(where: { ["Mint", "Near Mint"].contains($0.condition) }), mint.id != cheapest.id {
                chosen.append(mint)
            }
            return chosen.map { offer in
                let country = offer.seller?.countryCode.map { "da \($0)" }
                let zero = offer.seller?.viaHub == true ? "CardTrader Zero" : nil
                let note = [offer.condition, country, zero].compactMap { $0 }.joined(separator: ", ")
                return PriceQuote(
                    source: .cardTrader, title: offer.name ?? "Offerta", set: set, foil: foil,
                    note: note.isEmpty ? nil : note, amount: Decimal(offer.price.cents) / 100,
                    currency: offer.price.currency, available: true,
                    url: URL(string: "https://www.cardtrader.com/en/cards/\(blueprint)"))
            }
        }
    }
}
