import Foundation
import Testing
@testable import DeckCore

private func card(
    _ name: String, type: String = "Minion", category: String = "Spell", rarity: String? = "Ordinary",
    cost: Int? = 2, fire: Int = 0, water: Int = 0, elements: [String] = []
) -> Card {
    let slug = name.lowercased().replacingOccurrences(of: " ", with: "_")
    return Card(
        name: name, slug: slug,
        engine: .init(
            type: type, category: category, rarity: rarity, rules: nil, cost: cost, attack: nil, defense: nil,
            life: nil, water: water, earth: 0, fire: fire, air: 0, elements: elements, subtypes: [], keywords: []),
        printings: [])
}

private let avatar = card("Flamecaller", type: "Avatar", category: "Avatar", rarity: nil, cost: nil)
private let bolt = card("Lightning Bolt", type: "Magic", cost: 3, fire: 2, elements: ["Fire"])
private let tower = card("Dark Tower", type: "Site", category: "Site", cost: nil, fire: 1)
private let unique = card("Merlin's Staff", type: "Artifact", rarity: "Unique", cost: 9)
private let catalog = CardCatalog(cards: [avatar, bolt, tower, unique])

private func sampleDeck() -> Deck {
    var deck = Deck(name: "Test")
    deck.add(avatar)
    deck.add(bolt, count: 4)
    deck.add(tower, count: 3)
    deck.add(unique, to: .collection)
    deck.add(bolt, to: .maybeboard)
    return deck
}

@Test func cardsGoToTheirNaturalZone() {
    let deck = sampleDeck()
    #expect(deck.total(in: .avatar) == 1)
    #expect(deck.total(in: .spellbook) == 4)
    #expect(deck.total(in: .atlas) == 3)
}

@Test func onlyOneAvatarAndRemovalAtZero() {
    var deck = sampleDeck()
    deck.add(avatar)
    #expect(deck.total(in: .avatar) == 1)
    deck.adjust(bolt.slug, in: .spellbook, by: -4)
    #expect(deck.count(of: bolt.slug, in: .spellbook) == 0)
    #expect(!deck.entries.contains { $0.zone == .spellbook })
}

@Test func exportPutsCollectionInSideboardAndSkipsMaybeboard() {
    #expect(Decklist.export(sampleDeck(), catalog: catalog) == """
        1 Flamecaller
        4 Lightning Bolt
        3 Dark Tower

        Sideboard
        1 Merlin's Staff
        """)
}

@Test func exportThenImportKeepsTheSameList() {
    let text = Decklist.export(sampleDeck(), catalog: catalog)
    let result = Decklist.parse(text, name: "Copia", catalog: catalog)
    #expect(result.unknown.isEmpty)
    #expect(Decklist.export(result.deck, catalog: catalog) == text)
}

@Test func importIsTolerantAndReportsUnknownLines() {
    let result = Decklist.parse(
        "Spellbook (2)\n2x lightning bolt\nMerlins Staff\n1 Nessuna Carta\nMaybeboard:\n1 Dark Tower",
        name: "x", catalog: catalog)
    #expect(result.deck.count(of: bolt.slug, in: .spellbook) == 2)
    #expect(result.deck.count(of: unique.slug, in: .spellbook) == 1)
    #expect(result.deck.count(of: tower.slug, in: .maybeboard) == 1)
    #expect(result.unknown == ["1 Nessuna Carta"])
}

@Test func fingerprintIgnoresTagsAndMaybeboard() {
    var deck = sampleDeck()
    let before = Decklist.fingerprint(deck, catalog: catalog)
    deck.setTag("Rimozioni", on: [bolt.slug], enabled: true)
    deck.add(unique, to: .maybeboard)
    #expect(Decklist.fingerprint(deck, catalog: catalog) == before)
    deck.add(bolt)
    #expect(Decklist.fingerprint(deck, catalog: catalog) != before)
}

@Test func tagsGroupCardsAndCanBeRenamedAndDeleted() {
    var deck = sampleDeck()
    deck.setTag("Rimozioni", on: [bolt.slug], enabled: true)
    deck.setTag("Danno", on: [bolt.slug], enabled: true)
    let groups = deck.grouped(by: .tag, catalog: catalog)
    #expect(groups.map(\.title) == ["Rimozioni", "Danno", Deck.untagged, "Collection", "Maybeboard"])
    #expect(Set(groups.flatMap(\.items).map(\.id)).count == groups.flatMap(\.items).count)

    deck.renameTag("Danno", to: "Rimozioni")
    #expect(deck.tags == ["Rimozioni"])
    #expect(deck.cardTags[bolt.slug] == ["Rimozioni"])
    deck.deleteTag("Rimozioni")
    #expect(deck.tags.isEmpty && deck.cardTags.isEmpty)
}

@Test func statsAndRules() {
    var deck = sampleDeck()
    deck.add(unique, count: 2)
    let stats = DeckStats(deck: deck, catalog: catalog)
    #expect(stats.manaCurve == [3: 4, 7: 2])
    #expect(stats.maxThreshold[.fire] == 2)
    #expect(stats.siteThreshold[.fire] == 3)
    let issues = DeckRules.issues(for: deck, catalog: catalog)
    #expect(issues.contains { $0.contains("Merlin's Staff: 3 copie") })
    #expect(!issues.contains { $0.contains("Lightning Bolt") })  // il maybeboard non conta
}

@Test func filtersCombine() {
    var filter = CardFilter()
    filter.text = "bolt"
    filter.elements = [.fire]
    #expect(catalog.search(filter) == [bolt])
    filter = CardFilter()
    filter.cost = 7
    #expect(catalog.search(filter) == [unique])
}

@Test func sampleHandDrawsThreeAndThree() {
    var hand = SampleHand(deck: sampleDeck())
    #expect(hand.cards.count == 6)
    #expect(hand.remaining(.spellbook) == 1)
    hand.draw(.atlas)  // atlas esaurito
    #expect(hand.cards.count == 6)
    #expect(hand.canMulligan)
}

@Test func decksSurviveARoundTripOnDisk() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let storage = DeckStorage(folder: folder)
    let deck = sampleDeck()
    try storage.save(deck)
    try Data("rotto".utf8).write(to: folder.appending(path: "rotto.json"))
    let loaded = storage.load()
    #expect(loaded.decks == [deck])
    #expect(loaded.unreadable == ["rotto.json"])
}

/// Con SORCERY_CARDS=/percorso/cards.json verifica il modello sui dati reali dell'API.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SORCERY_CARDS"] != nil))
func realCatalogDecodesAndNamesRoundTrip() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SORCERY_CARDS"])
    let real = try CardCatalog.decode(Data(contentsOf: URL(filePath: path)))
    #expect(real.cards.count > 1000)
    let ambiguous = real.cards.filter { real.card(named: $0.name)?.slug != $0.slug }
    #expect(ambiguous.isEmpty, "\(ambiguous.map(\.name))")
}

@Test func sectionsSplitTheDeckAndKeepSideZonesWhenGroupingByTag() {
    var deck = sampleDeck()
    deck.setTag("Danno", on: [bolt.slug, tower.slug], enabled: true)
    let tagged = deck.sections(by: .tag, catalog: catalog)
    #expect(tagged.main.map(\.title) == ["Avatar", "Danno"])
    #expect(tagged.side.map(\.title) == ["Atlas", "Collection", "Maybeboard"])
    let typed = deck.sections(by: .type, catalog: catalog)
    #expect(typed.side.map(\.title) == ["Site", "Collection", "Maybeboard"])
}

@Test func theAvatarAlwaysComesFirstInItsOwnSection() {
    var deck = sampleDeck()
    deck.setTag("Avatar", on: [bolt.slug], enabled: true)
    for grouping in Grouping.allCases {
        let main = deck.sections(by: grouping, catalog: catalog).main
        #expect(main.first?.title == "Avatar", "\(grouping)")
        #expect(main.first?.items.map(\.entry.card) == [avatar.slug], "\(grouping)")
        #expect(Set(main.map(\.id)).count == main.count, "\(grouping)")
    }
}

@Test func entriesCanBeDraggedOutOfTheDeckAndBack() {
    var deck = sampleDeck()  // il maybeboard ha già un Bolt, la Collection il bastone
    deck.adjust(bolt.slug, in: .spellbook, by: -1)  // entro il limite di 4 anche col Bolt del maybeboard
    func drag(_ id: String, _ zone: Zone, _ copies: Int? = nil) -> Bool {
        deck.drag(id, to: zone, catalog: catalog, copies: copies)
    }
    let out = drag("spellbook/\(bolt.slug)", .collection, 1)
    #expect(out && deck.count(of: bolt.slug, in: .spellbook) == 2)
    let sites = drag("atlas/\(tower.slug)", .maybeboard)
    #expect(sites && deck.total(in: .atlas) == 0)
    let across = drag("maybeboard/\(bolt.slug)", .collection)
    #expect(across && deck.count(of: bolt.slug, in: .collection) == 2)

    let before = deck
    let siteInSpellbook = drag("maybeboard/\(tower.slug)", .spellbook)
    let spellInAtlas = drag("collection/\(bolt.slug)", .atlas)
    let avatarOut = drag("avatar/\(avatar.slug)", .maybeboard)
    let samePlace = drag("collection/\(bolt.slug)", .collection)
    let junk = drag("testo qualsiasi", .collection)
    #expect(!siteInSpellbook && !spellInAtlas && !avatarOut && !samePlace && !junk && deck == before)

    let siteBack = drag("maybeboard/\(tower.slug)", .atlas)
    #expect(siteBack && deck.total(in: .atlas) == 3)
    let spellBack = drag("collection/\(bolt.slug)", .spellbook)
    #expect(spellBack && deck.count(of: bolt.slug, in: .spellbook) == 4)
}

@Test func decksAreGroupedByAvatarWithTheRestLast() {
    let other = card("Archimago", type: "Avatar", category: "Avatar", rarity: nil, cost: nil)
    let cards = CardCatalog(cards: [avatar, other])
    var first = Deck(name: "Primo")
    first.add(avatar)
    var second = Deck(name: "Secondo")
    second.add(other)
    var third = Deck(name: "Terzo")
    third.add(avatar)
    let empty = Deck(name: "Vuoto")
    let groups = AvatarGroup.group([empty, first, second, third], catalog: cards)
    #expect(groups.map(\.title) == ["Archimago", "Flamecaller", AvatarGroup.none])
    #expect(groups.map { $0.decks.map(\.name) } == [["Secondo"], ["Primo", "Terzo"], ["Vuoto"]])
}

@Test func eachCardLinksToItsCuriosaPage() {
    #expect(bolt.pageURL.absoluteString == "https://curiosa.io/cards/lightning_bolt")
}

@Test func rarityLimitsTheCopiesInTheDeckAndInTheMaybeboardSeparately() {
    var deck = Deck(name: "Limiti")
    deck.add(unique, to: .maybeboard, count: 3)
    #expect(deck.room(for: unique, in: .spellbook) == 1)
    #expect(deck.room(for: unique, in: .maybeboard) == 0)
    deck.move(deck.entries[0], to: .spellbook, catalog: catalog)
    #expect(deck.count(of: unique.slug, in: .spellbook) == 1)
    #expect(deck.count(of: unique.slug, in: .maybeboard) == 2)
    #expect(deck.room(for: unique, in: .collection) == 0)

    let blocked = deck.drag("maybeboard/\(unique.slug)", to: .collection, catalog: catalog)
    let within = deck.drag("spellbook/\(unique.slug)", to: .collection, catalog: catalog)
    #expect(!blocked && within && deck.count(of: unique.slug, in: .collection) == 1)

    // Il Maybeboard ha il suo limite: verso di esso si sposta solo ciò che ci sta.
    var candidates = Deck(name: "Candidate")
    candidates.add(bolt, count: 3)
    candidates.add(bolt, to: .maybeboard, count: 3)
    #expect(candidates.room(for: bolt, in: .maybeboard) == 1)
    let toMaybeboard = candidates.drag("spellbook/\(bolt.slug)", to: .maybeboard, catalog: catalog)
    #expect(toMaybeboard)
    #expect(candidates.count(of: bolt.slug, in: .maybeboard) == 4 && candidates.count(of: bolt.slug, in: .spellbook) == 2)
    #expect(!candidates.canDrag("spellbook/\(bolt.slug)", to: .maybeboard, catalog: catalog))

    var many = card("Grey Wolves")
    many.engine.rules = "Your spellbook may include any number of Grey Wolves."
    #expect(DeckRules.copyLimit(for: many) == nil)
    #expect(DeckRules.copyLimit(for: bolt) == 4)
    #expect(DeckRules.copyLimit(for: avatar) == nil)
}

@Test func theCollectionTakesSpaceBeforeTheMaybeboard() {
    func share(_ collection: Double, in available: Double = 500) -> [Double] {
        let result = ZoneHeights.share(available, collection: collection, minimum: 100)
        return [result.collection, result.maybeboard]
    }
    #expect(share(150) == [150, 350])  // ci sta: il resto va al maybeboard
    #expect(share(900) == [400, 100])  // il maybeboard resta almeno al minimo
    #expect(share(0) == [100, 400])
    #expect(share(900, in: 150) == [75, 75])
}

@Test func cardsMoveBetweenTagsAndEmptyTagsStayVisible() {
    var deck = sampleDeck()
    deck.setTag("Danno", on: [bolt.slug], enabled: true)
    deck.addTag("Rimozioni")
    func titles() -> [String] { deck.sections(by: .tag, catalog: catalog).main.map(\.title) }
    #expect(titles() == ["Avatar", "Danno", "Rimozioni"])  // "Rimozioni" è vuoto ma c'è

    deck.retag([bolt.slug], from: "Danno", to: "Rimozioni")
    #expect(deck.cardTags[bolt.slug] == ["Rimozioni"])
    #expect(titles() == ["Avatar", "Danno", "Rimozioni"])  // "Danno" ora è vuoto

    deck.retag([bolt.slug], from: "Rimozioni", to: "Danno", keepSource: true)
    #expect(deck.cardTags[bolt.slug] == ["Danno", "Rimozioni"])
    deck.retag([bolt.slug], from: "Danno", to: nil)  // "Senza tag": toglie solo il tag d'origine
    #expect(deck.cardTags[bolt.slug] == ["Rimozioni"])
    deck.retag([bolt.slug], from: nil, to: nil)
    #expect(deck.cardTags[bolt.slug] == nil)
}

@Test func powerFilterMatchesAttackOrDefenseOfMinions() {
    func unit(_ type: String, _ attack: Int?, _ defense: Int?) -> Card {
        var unit = card("\(type) \(attack ?? -1) \(defense ?? -1)", type: type)
        unit.engine.attack = attack
        unit.engine.defense = defense
        return unit
    }
    let catalog = CardCatalog(cards: [
        unit("Minion", 2, 2), unit("Minion", 1, 3), unit("Minion", 8, 8), unit("Magic", 2, 2), unit("Minion", nil, nil),
    ])
    var filter = CardFilter()
    filter.power = 2
    #expect(catalog.search(filter).map(\.name) == ["Minion 2 2"])
    filter.power = 3
    #expect(catalog.search(filter).map(\.name) == ["Minion 1 3"])
    filter.power = 7
    #expect(catalog.search(filter).map(\.name) == ["Minion 8 8"])
    #expect(!filter.isEmpty)
}

@Test func droppingOnTheDeckPicksTheNaturalZone() {
    let catalog = CardCatalog(cards: [avatar, bolt, tower])
    var deck = Deck(name: "x")
    deck.adjust(bolt.slug, in: .maybeboard, by: 1)
    deck.adjust(tower.slug, in: .collection, by: 1)
    deck.adjust(avatar.slug, in: .maybeboard, by: 1)
    #expect(deck.mainZone(forEntry: "maybeboard/\(bolt.slug)", catalog: catalog) == .spellbook)
    #expect(deck.mainZone(forEntry: "collection/\(tower.slug)", catalog: catalog) == .atlas)
    #expect(deck.mainZone(forEntry: "maybeboard/\(avatar.slug)", catalog: catalog) == nil)
    #expect(deck.mainZone(forEntry: "spellbook/assente", catalog: catalog) == nil)
}

@Test func sidePaneSplitsTheSpellbookByType() {
    let catalog = CardCatalog(cards: [avatar, bolt, tower, unique])
    var deck = Deck(name: "x")
    for card in [avatar, bolt, unique] { deck.adjust(card.slug, in: Zone.natural(for: card), by: 1) }
    deck.adjust(tower.slug, in: .atlas, by: 2)
    deck.adjust(bolt.slug, in: .collection, by: 1)
    let groups = deck.typeSections(catalog: catalog)
    #expect(groups.map(\.title) == ["Avatar", "Artifact", "Magic", "Atlas"])
    #expect(groups.map(\.count) == [1, 1, 1, 2])
}

@Test func manaCurveIsSplitByType() {
    let catalog = CardCatalog(cards: [
        card("Bestia", cost: 2), card("Fulmine", type: "Magic", cost: 2), card("Gigante", cost: 9),
    ])
    var deck = Deck(name: "Prova")
    deck.entries = [
        DeckEntry(card: "bestia", zone: .spellbook, count: 3),
        DeckEntry(card: "fulmine", zone: .spellbook, count: 2),
        DeckEntry(card: "gigante", zone: .spellbook, count: 1),
        DeckEntry(card: "bestia", zone: .collection, count: 1),
    ]
    #expect(DeckStats(deck: deck, catalog: catalog).curveSlices == [
        .init(cost: 2, type: "Magic", count: 2), .init(cost: 2, type: "Minion", count: 3),
        .init(cost: 7, type: "Minion", count: 1),
    ])
}
