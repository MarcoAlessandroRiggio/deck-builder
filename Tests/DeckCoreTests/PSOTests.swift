import Foundation
import Testing
@testable import DeckCore

private func card(_ name: String, type: String = "Minion", category: String = "Spell") -> Card {
    let slug = name.lowercased().replacingOccurrences(of: " ", with: "_")
    return Card(
        name: name, slug: slug,
        engine: .init(
            type: type, category: category, rarity: "Ordinary", rules: nil, cost: 2, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private let avatar = card("Sparkmage", type: "Avatar", category: "Avatar")
private let butcher = card("Pudge Butcher")
private let desert = card("Arid Desert", type: "Site", category: "Site")
private let wave = card("Flame Wave", type: "Magic")
private let catalog = CardCatalog(cards: [avatar, butcher, desert, wave])
private let account = "247563860746305536"

private func deck() -> Deck {
    var deck = Deck(name: "Sparkmage burn")
    deck.add(avatar)
    deck.add(butcher, count: 2)
    deck.add(desert, count: 4)
    deck.add(wave, to: .collection)
    return deck
}

private func remote(
    revision: String = "1", title: String = "Sparkmage burn", kind: String = "constructed", cards: [PSOCard]? = nil
) -> PSODeck {
    PSODeck(id: "mdVuxFMk7MkV", title: title, kind: kind, revision: revision, editable: true, cards: cards)
}

private func remoteCards(butchers: Int = 2) -> [PSOCard] {
    [
        PSOCard(name: "Sparkmage", quantity: 1, zone: "avatar"),
        PSOCard(name: "Pudge Butcher", quantity: butchers, zone: "spellbook"),
        PSOCard(name: "Arid Desert", quantity: 4, zone: "atlas"),
        PSOCard(name: "Flame Wave", quantity: 1, zone: "collection"),
    ]
}

private func linked(_ deck: Deck, revision: String = "1") -> Deck {
    var deck = deck
    deck.pso = [account: .synced(with: remote(revision: revision), deck: deck, catalog: catalog)]
    return deck
}

/// Gli esempi della documentazione di PSO.
@Test func decodesTheDocumentedDeckAnswers() throws {
    let list = #"""
        {"decks":[{"id":"mdVuxFMk7MkV","title":"Sparkmage burn","kind":"constructed","revision":"1765459200000",
        "editable":true,"cardCount":60}]}
        """#
    let decks = try JSONDecoder().decode(PSODeckList.self, from: Data(list.utf8)).decks
    #expect(decks.first?.revision == "1765459200000")
    #expect(decks.first?.cards == nil)

    let one = #"""
        {"id":"mdVuxFMk7MkV","title":"Sparkmage burn","kind":"constructed","visibility":"private",
        "revision":"1765459200000","createdAt":"2026-12-11T12:00:00.000Z","updatedAt":"2026-12-11T12:00:00.000Z",
        "editable":true,"cardCount":3,"url":"https://playsorcery.online/?deck=mdVuxFMk7MkV","cards":[
        {"cardId":"bet:sparkmage","name":"Sparkmage","variantSlug":"bet-sparkmage-b-s","foil":false,"quantity":1,
        "zone":"avatar"}]}
        """#
    let deck = try JSONDecoder().decode(PSODeck.self, from: Data(one.utf8))
    #expect(deck.cards?.first?.variantSlug == "bet-sparkmage-b-s")
    #expect(deck.isWritable)
}

@Test func newDeckIsPrivateAndLeavesOutTheMaybeboard() throws {
    var local = deck()
    local.add(butcher, to: .maybeboard)
    let body = try PSOSync.body(for: local, current: nil, catalog: catalog)
    #expect(body.title == "Sparkmage burn" && body.visibility == "private")
    #expect(body.cards == [
        PSOCard(name: "Sparkmage", quantity: 1),
        PSOCard(name: "Pudge Butcher", quantity: 2),
        PSOCard(name: "Arid Desert", quantity: 4),
        PSOCard(name: "Flame Wave", quantity: 1, zone: "collection"),
    ])
}

@Test func updateKeepsThePrintingsChosenOnPSO() throws {
    let current = remote(cards: [
        PSOCard(name: "Pudge Butcher", variantSlug: "alp", quantity: 1, zone: "spellbook"),
        PSOCard(name: "Pudge Butcher", variantSlug: "bet", quantity: 1, zone: "spellbook"),
        PSOCard(name: "Pudge Butcher", variantSlug: "bet", foil: true, quantity: 1, zone: "spellbook"),
    ])
    var local = Deck(name: "x")
    local.add(butcher, count: 2)
    let fewer = try PSOSync.body(for: local, current: current, catalog: catalog)
    #expect(fewer.visibility == nil)
    #expect(fewer.cards == [PSOCard(variantSlug: "alp", quantity: 1), PSOCard(variantSlug: "bet", quantity: 1)])

    local.add(butcher, count: 3)
    let more = try PSOSync.body(for: local, current: current, catalog: catalog)
    #expect(more.cards == [PSOCard(variantSlug: "alp", quantity: 3), PSOCard(variantSlug: "bet", quantity: 2)])
}

@Test func refusesWhatPSOCannotTake() {
    var unknown = deck()
    unknown.adjust("missing", in: .spellbook, by: 1)
    #expect(throws: PSOError.unknownCards(["missing"])) {
        try PSOSync.body(for: unknown, current: nil, catalog: catalog)
    }
    var big = Deck(name: "x")
    big.add(butcher, count: 201)
    #expect(throws: PSOError.tooManyCards(201)) { try PSOSync.body(for: big, current: nil, catalog: catalog) }
    #expect(throws: PSOError.missingCards) { try PSOSync.body(for: deck(), current: remote(), catalog: catalog) }
}

@Test func statusComparesBothSides() {
    let local = linked(deck())
    func status(_ deck: Deck, _ list: [PSODeck]?) -> PSOStatus {
        PSOSync.status(of: deck, account: account, remote: list, catalog: catalog)
    }
    var changed = local
    changed.add(butcher)
    #expect(status(deck(), []) == .notLinked)
    #expect(status(local, [remote()]) == .upToDate)
    #expect(status(local, nil) == .upToDate)
    #expect(status(changed, [remote()]) == .localChanged)
    #expect(status(local, [remote(revision: "2")]) == .remoteChanged)
    #expect(status(changed, [remote(revision: "2")]) == .conflict)
    #expect(status(local, []) == .missing)
    #expect(status(local, [remote(kind: "draft")]) == .readOnly)
}

@Test func onlyNameAndCardsSentToPSOCountAsChanges() {
    var local = linked(deck())
    local.add(butcher, to: .maybeboard)
    local.notes = "note"
    local.setTag("Danno", on: [butcher.slug], enabled: true)
    #expect(PSOSync.status(of: local, account: account, remote: [remote()], catalog: catalog) == .upToDate)
    local.name = "Altro"
    #expect(PSOSync.status(of: local, account: account, remote: [remote()], catalog: catalog) == .localChanged)
}

@Test func aChangeOnPSOIsNeverOverwrittenWithoutAsking() {
    #expect(PSOStatus.remoteChanged.action == .ask)
    #expect(PSOStatus.conflict.action == .ask)
    #expect(PSOStatus.localChanged.action == .update)
    #expect(PSOStatus.missing.action == .create)
    #expect(PSOStatus.upToDate.action == .nothing)
}

@Test func linkingAnExistingDeckAsksWhenItIsDifferent() {
    var local = deck()
    let same = remote(cards: remoteCards())
    local.pso = [account: .adopting(same, deck: local, catalog: catalog)]
    #expect(PSOSync.status(of: local, account: account, remote: [same], catalog: catalog) == .upToDate)

    let different = remote(cards: remoteCards(butchers: 3))
    local.pso = [account: .adopting(different, deck: local, catalog: catalog)]
    #expect(PSOSync.status(of: local, account: account, remote: [different], catalog: catalog) == .conflict)
    #expect(PSOSync.status(of: local, account: account, remote: nil, catalog: catalog) == .conflict)
}

@Test func takingThePSOVersionKeepsMaybeboardAndTags() throws {
    var local = deck()
    local.add(wave, to: .maybeboard)
    local.setTag("Danno", on: [butcher.slug], enabled: true)
    local.notes = "note"
    let result = try PSOSync.applying(
        remote(title: "Nuovo", cards: remoteCards(butchers: 3)), to: local, catalog: catalog)
    #expect(result.unknown.isEmpty)
    #expect(result.deck.id == local.id && result.deck.name == "Nuovo" && result.deck.notes == "note")
    #expect(result.deck.count(of: butcher.slug, in: .spellbook) == 3)
    #expect(result.deck.count(of: wave.slug, in: .maybeboard) == 1)
    #expect(result.deck.cardTags == local.cardTags)
}

@Test func unknownCardsFromPSOAreReportedAndNeverMatch() throws {
    let strange = remote(cards: remoteCards() + [PSOCard(name: "Carta nuova", quantity: 1)])
    let result = try PSOSync.applying(strange, to: deck(), catalog: catalog)
    #expect(result.unknown == ["Carta nuova"])
    #expect(!PSOSync.matches(strange, deck(), catalog: catalog))
    #expect(throws: PSOError.missingCards) { try PSOSync.applying(remote(), to: deck(), catalog: catalog) }
}

@Test func linkCandidatesPreferTheSameNameAndSkipTakenDecks() {
    let other = PSODeck(id: "b", title: "Altro", kind: "constructed", revision: "1")
    let draft = PSODeck(id: "c", title: "Sparkmage burn", kind: "draft", revision: "1")
    let all = [other, draft, remote()]
    let free = PSOSync.linkCandidates(for: deck(), account: account, remote: all, library: [])
    #expect(free.map(\.id) == ["mdVuxFMk7MkV", "b"])
    let taken = PSOSync.linkCandidates(for: deck(), account: account, remote: all, library: [linked(deck())])
    #expect(taken.map(\.id) == ["b"])
}

@Test func theVersionNumberGoesInTheTitleOnly() {
    #expect(PSOSync.title("Fuoco", version: 3) == "Fuoco · v3")
    #expect(PSOSync.title("Fuoco", version: nil) == "Fuoco")
    #expect(PSOSync.baseName("Fuoco · v12") == "Fuoco")
    #expect(PSOSync.versionNumber(in: "Fuoco · v12") == 12)
    #expect(PSOSync.baseName("Fuoco v2") == "Fuoco v2")
    #expect(PSOSync.versionNumber(in: "Fuoco v2") == nil)
}
