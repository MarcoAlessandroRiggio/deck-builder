import Foundation
import Testing
@testable import DeckCore

private func card(_ name: String, printings: [(set: String, finish: String)] = []) -> Card {
    Card(
        name: name, slug: name.lowercased(),
        engine: .init(
            type: "Site", category: "Site", rarity: "Ordinary", rules: nil, cost: nil, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: printings.map {
            .init(slug: "p", set: .init(name: $0.set, code: ""), meta: .init(finish: $0.finish, product: "Booster", typeline: nil))
        })
}

private let products = """
    {"products":[{"idProduct":1,"name":"Spire","idExpansion":6775},{"idProduct":2,"name":"Spire","idExpansion":6780},
     {"idProduct":3,"name":"Spire Lich","idExpansion":6775},{"idProduct":4,"name":"Spire","idExpansion":9999}]}
    """
private let guide = """
    {"createdAt":"2026-12-22T02:47:32+0100","priceGuides":[
     {"idProduct":1,"low":0.05,"trend":0.14,"avg30":0.16,"low-foil":null,"trend-foil":0,"avg30-foil":null},
     {"idProduct":2,"low":29.99,"trend":null,"avg30":null,"low-foil":29.99,"trend-foil":null,"avg30-foil":null},
     {"idProduct":3,"low":1,"trend":1},
     {"idProduct":4,"low":null,"trend":null,"avg30":2}]}
    """

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "mkm-\(UUID().uuidString)")
}

private let serve: DiscordClient.Transport = { request in
    (Data((request.url!.path.contains("productList") ? products : guide).utf8), 200)
}

@Test func cardmarketFilesBecomeQuotesForTheExactCard() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let spire = card("Spire", printings: [("Beta", "Standard"), ("Promo", "Foil")])
    let found = try await Cardmarket(folder: folder, transport: serve).quotes(for: spire)
    #expect(found.map(\.set) == ["Beta", "Promo", "Altro set"])
    #expect(found.map(\.foil) == [false, true, false])
    #expect(found.map(\.valueLabel) == ["Tendenza", "Minimo", "Media 30 giorni"])
    #expect(found[0].amount == Decimal(string: "0.14"))
    #expect(found[0].low == Decimal(string: "0.05"))
    #expect(found[1].low == nil)
    #expect(found[0].asOf != nil)
    #expect(found[0].url?.absoluteString == "https://www.cardmarket.com/en/Sorcery/Products?idProduct=1")
}

@Test func cardmarketFilesAreDownloadedOnceADay() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try await Cardmarket(folder: folder, transport: serve).quotes(for: card("Spire"))
    let offline = Cardmarket(folder: folder, transport: { _ in (Data(), 500) })
    let again = try await offline.quotes(for: card("Spire Lich"))
    #expect(!again.isEmpty)
    await #expect(throws: Cardmarket.Failure(status: 500)) {
        try await offline.quotes(for: card("Spire"), now: .now.addingTimeInterval(2 * 86_400))
    }
}
