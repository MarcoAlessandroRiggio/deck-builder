import Testing

@testable import DeckCore

private func hand() -> SampleHand {
    SampleHand(atlas: ["a1", "a2", "a3", "a4", "a5"], spellbook: ["s1", "s2", "s3", "s4", "s5"])
}

@Test func mulliganPutsCardsOnTheBottomAndDrawsAsMany() {
    var hand = hand()
    #expect(hand.cards.map(\.card) == ["a1", "a2", "a3", "s1", "s2", "s3"])
    #expect(hand.latest.isEmpty)
    hand.mulligan([hand.cards[1].id, hand.cards[3].id])
    // Le carte nuove prendono il posto di quelle cambiate, dallo stesso mazzo.
    #expect(hand.cards.map(\.card) == ["a1", "a4", "a3", "s4", "s2", "s3"])
    #expect(hand.latest == [hand.cards[1].id, hand.cards[3].id])
    #expect(hand.remaining(.atlas) == 2 && hand.remaining(.spellbook) == 2)
    hand.draw(.atlas)
    hand.draw(.atlas)
    #expect(hand.cards(from: .atlas).map(\.card) == ["a1", "a4", "a3", "a5", "a2"])
}

@Test func mulliganHappensOnceAndBeforeDrawing() {
    var changed = hand()
    changed.mulligan([changed.cards[0].id])
    #expect(!changed.canMulligan)
    let after = changed.cards
    changed.mulligan([changed.cards[0].id])
    #expect(changed.cards == after)

    var drawn = hand()
    drawn.draw(.spellbook)
    #expect(!drawn.canMulligan)
    #expect(drawn.latest == [drawn.cards[6].id])
}

@Test func mulliganRefusesNoneOrMoreThanThree() {
    var hand = hand()
    let before = hand.cards
    hand.mulligan([])
    hand.mulligan(Set(before.prefix(4).map(\.id)))
    #expect(hand.cards == before)
    #expect(hand.canMulligan)
    let three = before.prefix(3).reduce(into: Set<Int>()) { $0 = SampleHand.toggling($1.id, in: $0) }
    #expect(SampleHand.toggling(before[3].id, in: three) == three)
    #expect(SampleHand.toggling(before[0].id, in: three).count == 2)
}

@Test func mulliganWithAnEmptyPileGivesTheSameCardsBack() {
    var hand = SampleHand(atlas: ["a1"], spellbook: [])
    hand.mulligan([hand.cards[0].id])
    #expect(hand.cards.map(\.card) == ["a1"])
    let empty = SampleHand(atlas: [], spellbook: [])
    #expect(!empty.canMulligan)
}

@Test func cardsMoveBetweenHandCemeteryAndBanished() {
    var hand = hand()
    let (site, spell) = (hand.cards[0], hand.cards[3])
    hand.move(spell.id, to: .cemetery)
    hand.move(site.id, to: .cemetery)
    #expect(hand.cards.map(\.card) == ["a2", "a3", "s2", "s3"])
    #expect(hand.cards(in: .cemetery) == [spell, site])
    // Chi ha cominciato a giocare non cambia più la mano.
    #expect(!hand.canMulligan)
    hand.move(site.id, to: .banished)
    #expect(hand.place(of: site.id) == .banished)
    hand.move(spell.id, to: .hand)
    #expect(hand.cards.last == spell)
    #expect(hand.cards(in: .cemetery).isEmpty)
    #expect(hand.remaining(.atlas) == 2 && hand.remaining(.spellbook) == 2)
}

@Test func movingACardWhereItIsChangesNothing() {
    var hand = hand()
    let before = hand.cards
    hand.move(before[0].id, to: .hand)
    hand.move(99, to: .cemetery)
    #expect(hand.cards == before && hand.canMulligan)
    #expect(hand.place(of: 99) == nil)
    #expect(hand.hasDrawn(from: .atlas))
    #expect(!SampleHand(atlas: [], spellbook: ["s"]).hasDrawn(from: .atlas))
}

@Test func handCardsFitTheWindowUntilTheMinimum() {
    let roomy = HandLayout.side(sites: 3, spells: 3, width: 820, height: 460)
    let crowded = HandLayout.side(sites: 6, spells: 8, width: 820, height: 460)
    #expect(roomy > crowded)
    #expect(HandLayout.side(sites: 0, spells: 0, width: 2000, height: 2000) == 300)
    #expect(HandLayout.side(sites: 20, spells: 20, width: 300, height: 200) == 128)
}
