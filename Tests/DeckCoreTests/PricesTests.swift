import Foundation
import Testing
@testable import DeckCore

private func card(_ name: String) -> Card {
    Card(
        name: name, slug: name.lowercased().replacingOccurrences(of: " ", with: "_"),
        engine: .init(
            type: "Minion", category: "Spell", rarity: "Ordinary", rules: nil, cost: 1, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private func product(
    _ name: String, price: String = "150", set: String = "Alpha", finish: String = "Non Foil",
    category: String = "Singles", inStock: Bool = true, link: String = "https://trollsoftherealm.com/product/x/"
) -> String {
    """
    {"name":"\(name)","permalink":"\(link)","is_in_stock":\(inStock),
     "prices":{"price":"\(price)","currency_code":"EUR","currency_minor_unit":2},
     "categories":[{"name":"\(category)"}],
     "attributes":[{"name":"Set","terms":[{"name":"\(set)"}]},{"name":"Finish","terms":[{"name":"\(finish)"}]}]}
    """
}

private func quotes(_ products: [String], of name: String) async throws -> [PriceQuote] {
    let body = Data("[\(products.joined(separator: ","))]".utf8)
    return try await TrollsOfTheRealm(transport: { _ in (body, 200) }).quotes(for: card(name))
}

private func quote(_ set: String, foil: Bool = false, amount: Decimal?, available: Bool = true) -> PriceQuote {
    PriceQuote(
        source: .trollsOfTheRealm, title: "\(set) \(amount.map { "\($0)" } ?? "-")", set: set, foil: foil,
        amount: amount, available: available)
}

@Test func storeTitlesAreMatchedToTheExactCard() {
    for title in [
        "Spire α Ord.", "Spire  (foil α) Ord.", "Spire   β Ord.", "Spire (foil ⛧) Un.", "Spire AL Un.",
        "Spire FvL Exc.", "Spire – Dragonlord NF Un.", "Spire (foil) – Dust Reward Promo", "Spire Foil Store Kit Promo",
        "Spire (AL Curio) PCG Graded 8.5",
    ] {
        #expect(TrollsOfTheRealm.isListing(title, of: "Spire"), "\(title)")
    }
    #expect(!TrollsOfTheRealm.isListing("Spire Lich α Exc.", of: "Spire"))
    #expect(!TrollsOfTheRealm.isListing("Defiler Spire ⛧ Un.", of: "Spire"))
    #expect(TrollsOfTheRealm.isListing("Death’s Door – Foil (α pledge pack)", of: "Death's Door"))
}

@Test func storeProductsBecomeQuotes() async throws {
    let found = try await quotes(
        [
            product("Flood α Exc.", price: "100"),
            product("Flood (foil β) Exc.", price: "0", set: "Beta", finish: "Foil", inStock: false),
            product("Floodplain α Exc."),
            product("Flood Playmat", category: "Accessories"),
            product("Flood – Dust Reward Promo", set: "Promo&#8217;s &amp; Others", category: "Promo&#8217;s &amp; Others"),
        ], of: "Flood")
    #expect(found.map(\.set) == ["Alpha", "Beta", "Promo"])
    #expect(found[0].amount == 1)
    #expect(found[0].url?.host() == "trollsoftherealm.com")
    #expect(found[1].foil && found[1].amount == nil && !found[1].available)
    #expect(found[2].title == "Flood – Dust Reward Promo")
}

@Test func storeLinksOutsideTheStoreAreDropped() async throws {
    let found = try await quotes([product("Flood α Exc.", link: "https://example.com/x")], of: "Flood")
    #expect(found.first?.url == nil)
}

@Test func aRefusedStoreRequestIsAnError() async {
    let store = TrollsOfTheRealm(transport: { _ in (Data(), 403) })
    await #expect(throws: TrollsOfTheRealm.Failure(status: 403)) { try await store.quotes(for: card("Flood")) }
}

@Test func htmlEntitiesInStoreNamesAreDecoded() {
    #expect(TrollsOfTheRealm.unescape("Death&#8217;s Door &#8211; A &amp; B &x") == "Death’s Door – A & B &x")
}

@Test func pricesAreGroupedByPrintingCheapestAvailableFirst() {
    let groups = PriceGroup.group([
        quote("Promo", amount: 3), quote("Beta", amount: 2), quote("Alpha", foil: true, amount: 9),
        quote("Alpha", amount: 1, available: false), quote("Alpha", amount: 5), quote("Alpha", amount: 4),
    ])
    #expect(groups.map(\.title) == ["Alpha", "Alpha · Foil", "Beta", "Promo"])
    #expect(groups[0].quotes.map(\.amount) == [4, 5, 1])
}

@Test func cachedPricesExpireButStayReadable() {
    let folder = FileManager.default.temporaryDirectory.appending(path: "prices-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = PriceCache(folder: folder)
    let now = Date.now
    cache.store(.init(date: now, quotes: [quote("Alpha", amount: 1.5)]), .trollsOfTheRealm, slug: "flood")
    let entry = cache.entry(.trollsOfTheRealm, slug: "flood")
    #expect(entry?.quotes.first?.amount == 1.5)
    #expect(entry.map { PriceCache.isFresh($0, now: now.addingTimeInterval(60)) } == true)
    #expect(entry.map { PriceCache.isFresh($0, now: now.addingTimeInterval(7 * 3600)) } == false)
    #expect(cache.entry(.trollsOfTheRealm, slug: "other") == nil)
}

@Test func aFailedRequestKeepsTheSavedPrices() async {
    let folder = FileManager.default.temporaryDirectory.appending(path: "prices-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = PriceCache(folder: folder)
    let then = Date.now
    let first = await PriceResult.load(.trollsOfTheRealm, slug: "flood", cache: cache, now: then) {
        [quote("Alpha", amount: 1)]
    }
    #expect(first.error == nil)
    let failing: @Sendable () async throws -> [PriceQuote] = { throw TrollsOfTheRealm.Failure(status: 500) }
    let fresh = await PriceResult.load(.trollsOfTheRealm, slug: "flood", cache: cache, now: then, fetch: failing)
    #expect(fresh.error == nil && fresh.entry?.quotes.count == 1)
    let forced = await PriceResult.load(
        .trollsOfTheRealm, slug: "flood", cache: cache, force: true, now: then, fetch: failing)
    #expect(forced.error != nil && forced.entry?.quotes.count == 1)
}

@Test func oneEditionAndFinishAreShownStartingFromTheCheapest() {
    let all = [
        quote("Alpha", amount: 2), quote("Alpha", foil: true, amount: 9), quote("Beta", amount: 1),
        quote("Beta", foil: true, amount: 30), quote("Promo", foil: true, amount: Decimal(string: "0.1")),
        quote("Gothic", amount: 0, available: false),
    ]
    let start = EditionChoice(all, wantsSet: nil, wantsFoil: false)
    #expect(start.sets == ["Alpha", "Beta", "Gothic", "Promo"])
    #expect(start.set == "Beta" && !start.foil && start.canToggle && start.quotes.map(\.amount) == [1])
    #expect(EditionChoice(all, wantsSet: nil, wantsFoil: true).quotes.map(\.amount) == [30])
    #expect(EditionChoice(all, wantsSet: "Alpha", wantsFoil: false).quotes.map(\.amount) == [2])
    let promo = EditionChoice(all, wantsSet: "Promo", wantsFoil: false)
    #expect(promo.foil && !promo.canToggle && promo.quotes.count == 1)
    #expect(EditionChoice(all, wantsSet: "Dragonlord", wantsFoil: false).set == "Beta")
    #expect(EditionChoice([], wantsSet: nil, wantsFoil: false).set == nil)
}
