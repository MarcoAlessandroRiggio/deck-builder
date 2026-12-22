import Foundation
import Testing
@testable import DeckCore

private let spire = Card(
    name: "Spire", slug: "spire",
    engine: .init(
        type: "Site", category: "Site", rarity: "Ordinary", rules: nil, cost: nil, attack: nil, defense: nil,
        life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
    printings: [])

private func offer(_ id: Int, _ cents: Int, condition: String = "Near Mint", foil: Bool = false, extra: String = "")
    -> String
{
    """
    {"id":\(id),"name_en":"Spire","price":{"cents":\(cents),"currency":"EUR"},
     "properties_hash":{"condition":"\(condition)","sorcery_foil":\(foil),"signed":false},
     "user":{"country_code":"IT","can_sell_via_hub":true}\(extra)}
    """
}

private let server = URL(string: "https://esempio.lambda-url.on.aws/")!

private func trader(_ folder: URL, _ transport: @escaping DiscordClient.Transport) -> CardTrader {
    CardTrader(server: server, folder: folder, token: { _ in "secret" }, transport: transport)
}

private func serve(_ offers: [String]) -> DiscordClient.Transport {
    { request in
        #expect(request.httpMethod == "GET")
        #expect(request.url?.host() == server.host())
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        let body: String
        switch request.url!.lastPathComponent {
        case "games": body = #"{"array":[{"id":1,"name":"Magic"},{"id":9,"name":"Sorcery: Contested Realm"}]}"#
        case "expansions": body = #"[{"id":5,"game_id":9,"name":"Beta"},{"id":6,"game_id":1,"name":"Beta"}]"#
        case "export":
            #expect(request.url!.query() == "expansion_id=5")
            body = #"[{"id":77,"name":"Spire"},{"id":78,"name":"Spire Lich"}]"#
        default:
            #expect(request.url!.query()!.hasPrefix("blueprint_id=77"))
            body = #"{"77":[\#(offers.joined(separator: ","))]}"#
        }
        return (Data(body.utf8), 200)
    }
}

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "ct-\(UUID().uuidString)")
}

@Test func cardTraderShowsTheCheapestOfferAndTheCheapestNearMint() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let offers = [
        offer(1, 50, condition: "Played"), offer(2, 120), offer(3, 200), offer(4, 900, foil: true),
        offer(5, 1, extra: #","graded":true"#), offer(6, 2, extra: #","on_vacation":true"#),
        offer(7, 3, extra: #","bundle_size":4"#),
    ]
    let trader = trader(folder, serve(offers))
    let quotes = try await trader.quotes(for: spire)
    #expect(quotes.map(\.amount) == [Decimal(string: "0.5"), Decimal(string: "1.2"), 9])
    #expect(quotes.map(\.foil) == [false, false, true])
    #expect(quotes.allSatisfy { $0.set == "Beta" && $0.source == .cardTrader })
    #expect(quotes.first?.note == "Played, da IT, CardTrader Zero")
    #expect(quotes.first?.url?.absoluteString == "https://www.cardtrader.com/en/cards/77")
}

@Test func cardTraderShowsTheServerReason() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let refused: DiscordClient.Transport = { _ in (Data(#"{"message":"Token rifiutato."}"#.utf8), 502) }
    let trader = trader(folder, refused)
    await #expect(throws: CardTrader.Failure(status: 502, message: "Token rifiutato.")) {
        try await trader.quotes(for: spire)
    }
}

@Test func cardTraderRenewsTheDiscordTokenOnlyOnce() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let expired: DiscordClient.Transport = { _ in (Data(), 401) }
    let trader = trader(folder, expired)
    await #expect(throws: DiscordError.loginAgain) { try await trader.quotes(for: spire) }
}

@Test func cardTraderSetNamesMatchTheOtherSources() {
    #expect(CardTrader.set("Promotional") == "Promo")
    #expect(CardTrader.set("arthurian legends") == "Arthurian Legends")
    #expect(CardTrader.set("Box Topper") == "Box Topper")
}
