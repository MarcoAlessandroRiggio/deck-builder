import Foundation
import Testing
@testable import DeckCore

private func card(
    _ name: String, type: String = "Minion", category: String = "Spell", rarity: String? = "Ordinary",
    cost: Int? = 2
) -> Card {
    Card(
        name: name, slug: name.lowercased().replacingOccurrences(of: " ", with: "_"),
        engine: .init(
            type: type, category: category, rarity: rarity, rules: nil, cost: cost, attack: nil, defense: nil,
            life: nil, water: 0, earth: 0, fire: 0, air: 0, elements: [], subtypes: [], keywords: []),
        printings: [])
}

private let hero = card("Flamecaller", type: "Avatar", category: "Avatar", rarity: nil, cost: nil)
private let other = card("Sparkmage", type: "Avatar", category: "Avatar", rarity: nil, cost: nil)
private let bolt = card("Lightning Bolt", type: "Magic", cost: 3)
private let imp = card("Fire Imp", cost: 1)
private let tower = card("Dark Tower", type: "Site", category: "Site", cost: nil)
private let ring = card("Lone Ring", type: "Artifact", rarity: "Unique", cost: 5)
private let catalog = CardCatalog(cards: [hero, other, bolt, imp, tower, ring])

private func deck(_ name: String = "D", avatar: Card? = hero) -> Deck {
    var deck = Deck(name: name)
    if let avatar { deck.add(avatar) }
    return deck
}

// MARK: Sezioni

@Test func theMaybeboardSplitsSpellsFromSitesAndDropsEmptyOnes() {
    var d = deck()
    d.add(bolt, to: .maybeboard)
    d.add(tower, to: .maybeboard, count: 2)
    d.add(imp, to: .maybeboard)
    let groups = d.groups(in: [.maybeboard], by: .zone, catalog: catalog)
    let split = DeckGroup.separatedByKind(groups)
    #expect(split.map(\.title) == ["Spell", "Site"])
    #expect(split[0].items.count == 2)
    #expect(split[1].count == 2)

    var spellsOnly = deck()
    spellsOnly.add(bolt, to: .maybeboard)
    let only = DeckGroup.separatedByKind(spellsOnly.groups(in: [.maybeboard], by: .zone, catalog: catalog))
    #expect(only.map(\.title) == ["Spell"])
    #expect(DeckGroup.separatedByKind([]).isEmpty)
}

@Test func theGalleryAlwaysShowsEmptyZonesAsDropTargets() {
    var d = deck()
    d.add(bolt)
    let sections = d.gallerySections(by: .zone, catalog: catalog)
    let empty = sections.filter { $0.id.hasPrefix("empty/") }
    #expect(Set(empty.map(\.zone)) == [.atlas, .collection, .maybeboard])
    #expect(empty.allSatisfy { $0.group.items.isEmpty })
    #expect(sections.first { $0.zone == .spellbook }?.group.count == 1)
    // gli id sono tutti diversi: servono a ForEach
    #expect(Set(sections.map(\.id)).count == sections.count)
}

@Test func atlasSectionsGetAPrefixWhenGroupedByAnythingButZoneOrTag() {
    var d = deck()
    d.add(imp)
    d.add(tower)
    let byType = d.gallerySections(by: .type, catalog: catalog)
    #expect(byType.contains { $0.title.hasPrefix("Atlas · ") })
    let byZone = d.gallerySections(by: .zone, catalog: catalog)
    #expect(!byZone.contains { $0.title.hasPrefix("Atlas · ") })
}

// MARK: Altezze

@Test func sectionHeightGrowsWithRows() {
    #expect(ZoneHeights.sectionHeight(rows: 0) == ZoneHeights.sectionOverhead)
    #expect(ZoneHeights.sectionHeight(rows: 3) == ZoneHeights.sectionOverhead + 3 * ZoneHeights.rowHeight)
}

@Test func wantedHeightIgnoresTheZonesOwnTitle() {
    var d = deck()
    d.add(ring, to: .collection)
    d.add(bolt, to: .collection)
    let plain = d.groups(in: [.collection], by: .zone, catalog: catalog)
    // un solo gruppo con il nome della zona: niente intestazione di sezione
    #expect(ZoneHeights.wanted(for: .collection, groups: plain) == 54 + 2 * ZoneHeights.rowHeight)
    // fuori dal mazzo le carte restano per zona anche raggruppando per tipo
    let byType = d.groups(in: [.collection], by: .type, catalog: catalog)
    #expect(ZoneHeights.wanted(for: .collection, groups: byType) == ZoneHeights.wanted(for: .collection, groups: plain))
    // le sezioni con un altro titolo (Spell/Site nel Maybeboard) costano un'intestazione ciascuna
    let kinds = [DeckGroup(title: "Spell", items: plain[0].items), DeckGroup(title: "Site", items: plain[0].items)]
    #expect(ZoneHeights.wanted(for: .collection, groups: kinds) == 54 + 4 * ZoneHeights.rowHeight + 64)
    #expect(ZoneHeights.wanted(for: .collection, groups: []) == 54)
}

@Test func theStoredSplitIsOnlyUsedWhenItIsAValidFraction() {
    #expect(ZoneHeights.manualSplit("0.4") == 0.4)
    for bad in ["", "0", "1", "-0.2", "1.5", "abc"] { #expect(ZoneHeights.manualSplit(bad) == nil) }
}

@Test func collectionHeightIsAutomaticUnlessSplitIsChosen() {
    let auto = ZoneHeights.collectionHeight(available: 600, wanted: 200, split: nil)
    #expect(auto == 200)
    #expect(ZoneHeights.collectionHeight(available: 600, wanted: 200, split: 0.5) == 300)
    // mai sotto il minimo né oltre lo spazio meno il minimo
    #expect(ZoneHeights.collectionHeight(available: 600, wanted: 200, split: 0.01) == 48)
    #expect(ZoneHeights.collectionHeight(available: 600, wanted: 200, split: 0.99) == 552)
    // poco spazio: il minimo non supera la metà
    #expect(ZoneHeights.collectionHeight(available: 60, wanted: 200, split: 0.9) == 30)
}

@Test func draggingTheHandleStaysInsideTheColumn() {
    #expect(ZoneHeights.dragged(start: 200, translation: 50, available: 600) == 250)
    #expect(ZoneHeights.dragged(start: 200, translation: -500, available: 600) == 48)
    #expect(ZoneHeights.dragged(start: 200, translation: 900, available: 600) == 552)
}

// MARK: Tag

@Test func dropTargetsExistOnlyInTagViewOnSpellbookSections() {
    var d = deck()
    d.add(bolt)
    d.add(imp)
    d.setTag("Rimozioni", on: [bolt.slug], enabled: true)
    let groups = d.groups(in: [.spellbook], by: .tag, catalog: catalog)
    let tagged = groups.first { $0.title == "Rimozioni" }!
    let untagged = groups.first { $0.title == Deck.untagged }!
    #expect(d.tagDestination(of: tagged, grouping: .tag) == .tag("Rimozioni"))
    #expect(d.tagDestination(of: untagged, grouping: .tag) == .untagged)
    #expect(TagDestination.untagged.name == nil)
    #expect(TagDestination.tag("X").name == "X")
    // altri raggruppamenti: niente rilascio
    #expect(d.tagDestination(of: tagged, grouping: .zone) == nil)
    // fuori dallo Spellbook: niente rilascio
    let atlas = DeckGroup(title: "Rimozioni", items: [
        .init(entry: DeckEntry(card: tower.slug, zone: .atlas, count: 1), card: tower, id: "x")])
    #expect(d.tagDestination(of: atlas, grouping: .tag) == nil)
    // un titolo che non è un tag del mazzo
    let stranger = DeckGroup(title: "Sconosciuto", items: [])
    #expect(d.tagDestination(of: stranger, grouping: .tag) == nil)
}

@Test func tagSuggestionsListTheDecksOwnFirstThenTheOthersSorted() {
    var a = deck("A")
    a.addTag("Zeta")
    a.addTag("Alfa")
    var b = deck("B")
    b.addTag("Mela")
    b.addTag("Alfa")
    b.addTag("Banana")
    #expect(a.tagSuggestions(among: [a, b]) == ["Zeta", "Alfa", "Banana", "Mela"])
    #expect(deck("C").tagSuggestions(among: []).isEmpty)
}

@Test func entriesAreRemovedByIdAndTheirCardsFound() {
    var d = deck()
    d.add(bolt, count: 2)
    d.add(bolt, to: .maybeboard)
    d.add(imp)
    let inSpellbook = d.entries.first { $0.card == bolt.slug && $0.zone == .spellbook }!
    #expect(d.cards(ofEntries: [inSpellbook.id]) == [bolt.slug])
    d.removeEntries([inSpellbook.id])
    #expect(d.count(of: bolt.slug, in: .spellbook) == 0)
    #expect(d.count(of: bolt.slug, in: .maybeboard) == 1)
    #expect(d.count(of: imp.slug) == 1)
    d.removeEntries(["non/esiste"])
    #expect(d.entries.count == 3)
}

@Test func theSearchNeverGoesOverTheRarityLimit() {
    var d = deck()
    d.searchAdjust(ring, in: .spellbook, by: 1)
    d.searchAdjust(ring, in: .spellbook, by: 1)
    #expect(d.count(of: ring.slug) == 1)
    // il limite del Maybeboard è a parte
    d.searchAdjust(ring, in: .maybeboard, by: 1)
    #expect(d.count(of: ring.slug, in: .maybeboard) == 1)
    d.searchAdjust(ring, in: .spellbook, by: -1)
    #expect(d.count(of: ring.slug, in: .spellbook) == 0)
    d.searchAdjust(bolt, in: .spellbook, by: -1)  // niente da togliere: nessun effetto
    #expect(d.count(of: bolt.slug) == 0)
    d.searchAdjust(bolt, in: .spellbook, by: 1)
    d.searchAdjust(bolt, in: .spellbook, by: 1)
    #expect(d.count(of: bolt.slug) == 2)
}

@Test func moveMenuOffersOnlyZonesValidForEveryCard() {
    #expect(Zone.allowed(forAll: [bolt, imp]) == [.spellbook, .collection, .maybeboard])
    #expect(Zone.allowed(forAll: [bolt, tower]) == [.collection, .maybeboard])
    #expect(Zone.allowed(forAll: [tower]) == [.atlas, .collection, .maybeboard])
    // una carta sconosciuta al catalogo: nessuna zona
    #expect(Zone.allowed(forAll: [bolt, nil]).isEmpty)
}

// MARK: Barra laterale

@Test func sidebarGroupsToggleAndRevealWhenTheirDeckIsSelected() {
    let flame = deck("F", avatar: hero)
    let none = deck("N", avatar: nil)
    #expect(AvatarGroup.id(of: flame) == hero.slug)
    #expect(AvatarGroup.id(of: none) == "")

    var collapsed = CollapsedGroups()
    collapsed.toggle(hero.slug)
    collapsed.toggle("")
    #expect(collapsed.contains(hero.slug) && collapsed.contains(""))
    collapsed.reveal(flame)
    #expect(!collapsed.contains(hero.slug))
    #expect(collapsed.contains(""))
    collapsed.reveal(none)
    #expect(collapsed == CollapsedGroups())
    collapsed.toggle(hero.slug)
    collapsed.toggle(hero.slug)
    #expect(!collapsed.contains(hero.slug))
}

@Test func foldersStartClosedAndAvatarGroupsStartOpen() {
    var inFolder = deck("F", avatar: hero)
    inFolder.folder = "Torneo"
    let folderID = DeckFolder.id(avatar: hero.slug, name: "Torneo")
    var collapsed = CollapsedGroups()
    #expect(collapsed.contains(folderID))
    #expect(!collapsed.contains(hero.slug))
    collapsed.toggle(folderID)
    #expect(!collapsed.contains(folderID))
    collapsed.toggle(folderID)
    collapsed.toggle(hero.slug)
    collapsed.reveal(inFolder)
    #expect(!collapsed.contains(folderID) && !collapsed.contains(hero.slug))
    collapsed.reveal(inFolder)
    #expect(!collapsed.contains(folderID))
}

@Test func changingAnAvatarMovesTheDeckToAnotherGroup() {
    var d = deck("D", avatar: hero)
    let e = deck("E", avatar: hero)
    #expect(AvatarGroup.group([d, e], catalog: catalog).map(\.decks.count) == [2])
    d.add(other)
    let groups = AvatarGroup.group([d, e], catalog: catalog)
    #expect(groups.count == 2)
    #expect(groups.allSatisfy { $0.decks.count == 1 })
    // un mazzo svuotato dell'Avatar finisce in "Senza Avatar", ultimo
    d.entries.removeAll()
    let last = AvatarGroup.group([d, e], catalog: catalog).last
    #expect(last?.title == AvatarGroup.none)
}

// MARK: Anteprima, ricerca, nomi

@Test func selectionPinsThePreviewOnTheFirstCardUnlessAlreadyPinned() {
    #expect(Selection.pinned(current: nil, selected: ["a", "b"]) == "a")
    #expect(Selection.pinned(current: "b", selected: ["a", "b"]) == "b")
    #expect(Selection.pinned(current: "z", selected: ["a", "b"]) == "a")
    #expect(Selection.pinned(current: "a", selected: []) == nil)
}

@Test func enterPicksExactNameThenPrefixThenFirstResult() {
    let results = [bolt, imp, card("Fire")]
    #expect(CardCatalog.best(in: results, for: "") == nil)
    #expect(CardCatalog.best(in: results, for: "  ") == nil)
    #expect(CardCatalog.best(in: results, for: "fire")?.name == "Fire")
    #expect(CardCatalog.best(in: results, for: "FIRE I")?.name == "Fire Imp")
    #expect(CardCatalog.best(in: results, for: "bol")?.name == "Lightning Bolt")
    #expect(CardCatalog.best(in: results, for: "imp")?.name == "Lightning Bolt")  // nessun prefisso: il primo
    #expect(CardCatalog.best(in: [], for: "x") == nil)
}

@Test func importedDeckKeepsItsNameUnlessOneIsTyped() {
    #expect(Names.chosen("  Mio mazzo ", fallback: "Da Curiosa") == "Mio mazzo")
    #expect(Names.chosen("   ", fallback: "Da Curiosa") == "Da Curiosa")
}

@Test func accountsAreTrimmedAndNeverDuplicated() {
    #expect(Names.adding(" Bralani ", to: ["A"]) == ["A", "Bralani"])
    #expect(Names.adding("A", to: ["A"]) == ["A"])
    #expect(Names.adding("   ", to: ["A"]) == ["A"])
}

@Test func publishStatusSaysIfTheListChanged() {
    #expect(PublishStatus.text(saved: nil, current: "x") == "Mai caricato")
    #expect(PublishStatus.text(saved: "x", current: "x") == "Aggiornato")
    #expect(PublishStatus.text(saved: "x", current: "y") == "Modificato dopo il caricamento")
}

// MARK: Sincronizzazione

private let t0 = Date(timeIntervalSince1970: 1_000)
private let t1 = Date(timeIntervalSince1970: 2_000)
private let t2 = Date(timeIntervalSince1970: 3_000)

private func remote(_ id: UUID, at date: Date) -> Deck {
    var d = Deck(name: "R")
    d.id = id
    d.updatedAt = date
    return d
}

@Test func downloadsAreAppliedUnlessTheDeckChangedWhileSyncing() {
    let id = UUID()
    var plan = try! SyncPlan(local: [], deletions: [:], remote: [], user: "u")
    plan.downloads = [remote(id, at: t2)]
    // invariato dall'inizio: si applica
    #expect(plan.downloadsToApply(local: [id: t0], snapshot: [id: t0], deletions: [:]).count == 1)
    // modificato in locale mentre si scaricava: no
    #expect(plan.downloadsToApply(local: [id: t1], snapshot: [id: t0], deletions: [:]).isEmpty)
}

@Test func aNewDeckIsDownloadedButNotIfItWasDeletedHereAfterwards() {
    let id = UUID()
    var plan = try! SyncPlan(local: [], deletions: [:], remote: [], user: "u")
    plan.downloads = [remote(id, at: t1)]
    #expect(plan.downloadsToApply(local: [:], snapshot: [:], deletions: [:]).count == 1)
    // eliminato qui dopo l'ultima modifica remota: l'eliminazione vince
    #expect(plan.downloadsToApply(local: [:], snapshot: [:], deletions: [id: t2]).isEmpty)
    // modificato in remoto dopo l'eliminazione: torna
    #expect(plan.downloadsToApply(local: [:], snapshot: [:], deletions: [id: t0]).count == 1)
    // comparso in locale nel frattempo: no
    #expect(plan.downloadsToApply(local: [id: t0], snapshot: [:], deletions: [:]).isEmpty)
}

@Test func removalsOnlyTouchDecksUnchangedSinceTheSyncStarted() {
    let same = UUID(), changed = UUID(), gone = UUID()
    var plan = try! SyncPlan(local: [], deletions: [:], remote: [], user: "u")
    plan.removals = [same, changed, gone]
    let applied = plan.removalsToApply(
        local: [same: t0, changed: t1], snapshot: [same: t0, changed: t0, gone: t0])
    #expect(applied == [same])
}

@Test func foldersGroupDecksInsideTheirAvatar() {
    var a = Deck(name: "a"), b = Deck(name: "b"), c = Deck(name: "c")
    a.setFolder("  Torneo ")
    b.setFolder("Prove")
    c.setFolder("   ")
    #expect(a.folder == "Torneo" && c.folder == nil)

    let group = AvatarGroup.group([a, b, c], catalog: CardCatalog())[0]
    #expect(group.folders.map(\.name) == ["Prove", "Torneo"])
    #expect(AvatarGroup.folderNames(for: c, among: [a, b, c]) == ["Prove", "Torneo"])
    #expect(AvatarGroup.folderMates(of: a, among: [a, b, c]).map(\.name) == ["a"])
    #expect(AvatarGroup.folderMates(of: c, among: [a, b, c]).isEmpty)
    #expect(AvatarGroup.canDrop(c, on: group.id, folder: "Prove"))
    #expect(AvatarGroup.canDrop(a, on: group.id, folder: nil))
    #expect(!AvatarGroup.canDrop(a, on: group.id, folder: "Torneo"))
    #expect(!AvatarGroup.canDrop(c, on: "altro_avatar", folder: "Prove"))

    var collapsed = CollapsedGroups()
    // Le cartelle partono chiuse: si vedono solo loro e i mazzi senza cartella.
    let closed = group.rows(collapsed: collapsed).map(\.id)
    #expect(closed == [group.folders[0].id, group.folders[1].id, c.id.uuidString])
    collapsed.toggle(group.folders[0].id)
    let opened = group.rows(collapsed: collapsed).map(\.id)
    #expect(opened == [group.folders[0].id, b.id.uuidString, group.folders[1].id, c.id.uuidString])

    collapsed.reveal(b)
    #expect(!collapsed.contains(DeckFolder.id(avatar: group.id, name: b.folder ?? "")))
}

@Test func decksWithoutAFolderStillLoadAndUndoRestoresTheFolder() throws {
    let before = Deck(name: "x")
    let data = try JSONEncoder().encode(before)
    #expect(try JSONDecoder().decode(Deck.self, from: data).folder == nil)
    var after = before
    after.setFolder("Torneo")
    #expect(Deck.restoring(before, undoing: after, from: after).folder == nil)
}

@Test func moveTargetsSkipTheCurrentZoneAndTheAvatar() {
    let spell = card("Bolt")
    let targets = Zone.moveTargets(for: spell, from: .spellbook)
    #expect(targets == [.collection, .maybeboard])
    #expect(Zone.moveTargets(for: spell, from: .collection) == [.spellbook, .maybeboard])
    #expect(!Zone.moveTargets(for: spell, from: .maybeboard).contains(.avatar))
}

@Test func cardCountAddsEveryZone() {
    var deck = Deck(name: "x")
    deck.adjust("a", in: .spellbook, by: 3)
    deck.adjust("b", in: .maybeboard, by: 2)
    #expect(deck.cardCount == 5)
    #expect(Deck(name: "vuoto").cardCount == 0)
}

@Test func sectionsFlowAcrossTheFirstColumnAndSplitTheLast() {
    // Capacità 600 con righe da 30 e intestazione da 54: 4 righe = 174, 41 righe non ci stanno.
    let all = ColumnFlow.split(rows: [1, 4, 1], capacity: 600)
    #expect(all == [1, 4, 1])
    let split = ColumnFlow.split(rows: [1, 4, 41, 15], capacity: 600)
    #expect(split == [1, 4, 9])  // 84 + 174 = 258; restano 342, meno l'intestazione 54: 9 righe
}

@Test func aSectionWithTooLittleRoomMovesWholeToTheNextColumn() {
    #expect(ColumnFlow.split(rows: [1, 4, 41], capacity: 330) == [1, 4])
    #expect(ColumnFlow.split(rows: [100], capacity: 200) == [4])  // (200 - 54) / 30 righe; la prima resta sempre
    #expect(ColumnFlow.split(rows: [100], capacity: 10) == [1])
    #expect(ColumnFlow.split(rows: [], capacity: 600).isEmpty)
}

@Test func stackedAreasShareTheSpaceByContent() {
    #expect(ZoneHeights.stack(800, first: 300, second: 200, minimum: 140) == 300)
    #expect(ZoneHeights.stack(800, first: 1500, second: 500, minimum: 140) == 600)
    #expect(ZoneHeights.stack(800, first: 5000, second: 20, minimum: 140) == 660)  // il secondo non scende sotto il minimo
    #expect(ZoneHeights.stack(200, first: 500, second: 500, minimum: 140) == 100)
}

@Test func aSectionPartKeepsTheWholeCount() {
    let items = (0..<5).map { DeckGroup.Item(entry: DeckEntry(card: "c\($0)", zone: .spellbook, count: 2), card: nil, id: "i\($0)") }
    let group = DeckGroup(title: "Magic", items: items)
    let tail = group.part(3..<5, continued: true)
    #expect(tail.items.count == 2 && tail.count == 4 && tail.wholeCount == 10 && tail.continued)
    #expect(group.wholeCount == nil)
}

@Test func flowedSectionsSplitTheLongOneAndKeepTheOrder() {
    func group(_ title: String, _ rows: Int) -> DeckGroup {
        DeckGroup(title: title, items: (0..<rows).map {
            DeckGroup.Item(entry: DeckEntry(card: "\(title)\($0)", zone: .spellbook, count: 1), card: nil, id: "\(title)\($0)")
        })
    }
    let flow = [group("Avatar", 1), group("Magic", 41), group("Minion", 15)].flowed(capacity: 600)
    #expect(flow.first.map(\.title) == ["Avatar", "Magic"])
    #expect(flow.rest.map(\.title) == ["Magic", "Minion"])
    #expect(flow.first[1].items.count + flow.rest[0].items.count == 41)
    #expect(flow.rest[0].continued && !flow.first[1].continued)
    #expect(flow.first[1].wholeCount == 41 && flow.rest[0].wholeCount == 41)
    #expect(flow.first[0].wholeCount == nil)  // intera: niente da mostrare di diverso
}
