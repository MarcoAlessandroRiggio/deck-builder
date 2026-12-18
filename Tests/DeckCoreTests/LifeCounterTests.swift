import Foundation
import Testing
@testable import DeckCore

private let t0 = Date(timeIntervalSince1970: 1_000_000)

private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

private func player(mana total: Int = 0) -> PlayerCounter {
    var p = PlayerCounter()
    p.adjustManaTotal(by: total)
    return p
}

// MARK: Vita

@Test func lifeStartsAtTwentyWithEmptyHistory() {
    let p = PlayerCounter()
    #expect(p.life == 20)
    #expect(p.history.isEmpty)
    #expect(!p.isAtDeathsDoor)
    #expect(!p.canUndo)
}

@Test func lifeStopsAtZeroAndReachesDeathsDoor() {
    var p = PlayerCounter()
    p.adjustLife(by: -25, at: t0)
    #expect(p.life == 0)
    #expect(p.isAtDeathsDoor)
    p.settle(force: true)
    #expect(p.history.map(\.after) == [0])
    #expect(p.history.first?.delta == -20)
}

@Test func atDeathsDoorLifeNeitherGoesUpNorDown() {
    var p = PlayerCounter()
    p.adjustLife(by: -20, at: t0)
    p.adjustLife(by: 3, at: at(10))
    p.adjustLife(by: -1, at: at(20))
    p.settle(force: true)
    #expect(p.life == 0)
    #expect(p.history.count == 1)
}

@Test func lifeNeverGoesAboveTwenty() {
    var p = PlayerCounter()
    #expect(!p.canGainLife)
    p.adjustLife(by: 3, at: t0)
    #expect(p.life == 20)
    #expect(p.history.isEmpty)
    p.adjustLife(by: -5, at: at(10))
    p.adjustLife(by: 8, at: at(20))
    #expect(p.life == 20)
    p.settle(force: true)
    #expect(p.history.last?.deltaText == "+5")
    #expect(!p.canGainLife)
}

@Test func mergedGainsStopAtTwenty() {
    var p = PlayerCounter()
    p.adjustLife(by: -2, at: t0)
    p.adjustLife(by: 1, at: at(10))
    p.adjustLife(by: 1, at: at(10.5))
    p.adjustLife(by: 1, at: at(11))
    #expect(p.life == 20)
    p.settle(force: true)
    #expect(p.history.map(\.deltaText) == ["\u{2212}2", "+2"])
}

@Test func lifeAboveTwentyFromAnOldSaveOnlyGoesDown() throws {
    let old = #"{"life":23,"manaAvailable":0,"manaTotal":0,"history":[]}"#
    var p = try JSONDecoder().decode(PlayerCounter.self, from: Data(old.utf8))
    p.adjustLife(by: 1, at: t0)
    #expect(p.life == 23)
    #expect(p.history.isEmpty)
    p.adjustLife(by: -1, at: at(10))
    #expect(p.life == 22)
}

@Test func zeroDeltaChangesNothing() {
    var p = PlayerCounter()
    p.adjustLife(by: 0, at: t0)
    #expect(p.history.isEmpty)
}

// MARK: Storico a tempo

private let quiet = PlayerCounter.settleDelay

@Test func aChangeIsLoggedOnlyAfterTheLifeStaysStill() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.settle(at: at(quiet - 0.1))
    #expect(p.history.isEmpty)
    #expect(p.pending?.before == 20)
    p.settle(at: at(quiet))
    #expect(p.history.map(\.deltaText) == ["\u{2212}1"])
    #expect(p.pending == nil)
}

@Test func tapsCloserThanTheDelayAreOneEntryWhateverTheirSign() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.adjustLife(by: -1, at: at(1))
    p.adjustLife(by: -1, at: at(2.5))
    p.adjustLife(by: 1, at: at(3.5))
    p.settle(at: at(3.5 + quiet))
    #expect(p.life == 18)
    #expect(p.history.count == 1)
    #expect(p.history[0].before == 20 && p.history[0].after == 18)
    #expect(p.history[0].deltaText == "\u{2212}2")
}

@Test func theEntryTakesTheTimeOfTheLastTap() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.adjustLife(by: -1, at: at(1))
    p.settle(at: at(10))
    #expect(p.history[0].date == at(1))
}

@Test func tapsThatCancelOutLeaveNoEntry() {
    var p = PlayerCounter()
    p.adjustLife(by: -2, at: t0)
    p.adjustLife(by: 2, at: at(0.5))
    p.settle(at: at(10))
    #expect(p.life == 20)
    #expect(p.history.isEmpty)
    #expect(!p.canUndo)
}

@Test func aPauseLongerThanTheDelayStartsANewEntry() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.adjustLife(by: -1, at: at(quiet))  // la prima variazione si chiude da sola
    #expect(p.history.map(\.deltaText) == ["\u{2212}1"])
    p.settle(at: at(10))
    #expect(p.history.map(\.deltaText) == ["\u{2212}1", "\u{2212}1"])
}

@Test func forcingSettleClosesTheChangeNow() {
    var p = PlayerCounter()
    p.adjustLife(by: -3, at: t0)
    p.settle(at: at(0.1), force: true)
    #expect(p.history.map(\.deltaText) == ["\u{2212}3"])
}

@Test func aPendingChangeSurvivesSavingAndLoading() throws {
    var p = PlayerCounter()
    p.adjustLife(by: -2, at: t0)
    let back = try JSONDecoder().decode(PlayerCounter.self, from: JSONEncoder().encode(p))
    #expect(back == p)
    var restored = back
    restored.settle(at: at(60))
    #expect(restored.history.map(\.deltaText) == ["\u{2212}2"])
}

@Test func aTurnStartClosesThePendingChangeFirst() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.startTurn(at: at(0.5))
    p.adjustLife(by: -1, at: at(1))
    p.settle(at: at(10))
    #expect(p.history.map(\.kind) == [.life, .turnStart, .life])
}

@Test func historyIsShownNewestFirstWithItsTurn() {
    var p = PlayerCounter()
    p.adjustLife(by: -3, at: t0)
    p.startTurn(at: at(10))
    p.adjustLife(by: 2, at: at(20))
    p.startTurn(at: at(30))
    let lines = p.historyNewestFirst
    #expect(lines.map(\.event.kind) == [.turnStart, .life, .turnStart, .life])
    #expect(lines.map(\.turn) == [2, 1, 1, 0])
}

// MARK: Annulla

@Test func undoRestoresTheLifeBeforeTheLastEntry() {
    var p = PlayerCounter()
    p.adjustLife(by: -5, at: t0)
    p.adjustLife(by: 3, at: at(10))
    p.undoLast()
    #expect(p.life == 15)
    #expect(p.history.count == 1)
}

@Test func undoOfAMergedEntryGoesBackToBeforeTheMerge() {
    var p = PlayerCounter()
    p.adjustLife(by: -1, at: t0)
    p.adjustLife(by: -1, at: at(1))
    p.undoLast()
    #expect(p.life == 20)
    #expect(!p.canUndo)
}

@Test func undoLeavesDeathsDoor() {
    var p = PlayerCounter()
    p.adjustLife(by: -2, at: t0)
    p.adjustLife(by: -30, at: at(10))
    p.undoLast()
    #expect(p.life == 18)
    #expect(!p.isAtDeathsDoor)
}

@Test func undoOfATurnStartRestoresTheMana() {
    var p = player(mana: 4)
    p.adjustMana(by: -3)
    p.startTurn(at: t0)
    #expect(p.manaAvailable == 4)
    p.undoLast()
    #expect(p.manaAvailable == 1)
    #expect(p.turn == 0)
}

@Test func undoWithEmptyHistoryChangesNothing() {
    var p = PlayerCounter()
    p.undoLast()
    #expect(p == PlayerCounter())
}

// MARK: Mana

@Test func startTurnRefillsTheManaAndCountsTurns() {
    var p = player(mana: 3)
    p.adjustMana(by: -2)
    p.startTurn(at: t0)
    p.adjustMana(by: -1)
    p.startTurn(at: at(60))
    #expect(p.manaAvailable == 3)
    #expect(p.turn == 2)
    #expect(p.history.last?.before == 2)
    #expect(p.history.last?.after == 3)
}

@Test func currentManaCanExceedTheTotalButNeverGoesBelowZero() {
    var p = player(mana: 2)
    p.adjustMana(by: -5)
    #expect(p.manaAvailable == 0)
    p.adjustMana(by: 9)
    #expect(p.manaAvailable == 9)
    #expect(p.manaTotal == 2)
    p.adjustMana(by: 500)
    #expect(p.manaAvailable == PlayerCounter.maxMana)
}

@Test func resetBringsTheCurrentManaBackToTheTotal() {
    var p = player(mana: 3)
    p.adjustMana(by: 4)
    p.resetMana()
    #expect(p.manaAvailable == 3)
    p.adjustMana(by: -2)
    p.resetMana()
    #expect(p.manaAvailable == 3)
}

@Test func changingTheTotalKeepsTheExtraMana() {
    var p = player(mana: 3)
    p.adjustMana(by: 2)
    p.adjustManaTotal(by: 1)
    #expect(p.manaAvailable == 6)
    p.adjustManaTotal(by: -2)
    #expect(p.manaTotal == 2)
    #expect(p.manaAvailable == 4)
}

@Test func raisingTheTotalAlsoRaisesTheAvailableMana() {
    var p = player(mana: 3)
    p.adjustMana(by: -3)
    p.adjustManaTotal(by: 1)
    #expect(p.manaTotal == 4)
    #expect(p.manaAvailable == 1)
}

@Test func loweringTheTotalLowersTheCurrentManaToo() {
    var p = player(mana: 3)
    p.adjustManaTotal(by: -1)
    #expect(p.manaTotal == 2)
    #expect(p.manaAvailable == 2)
    p.adjustMana(by: -2)
    p.adjustManaTotal(by: -1)
    #expect(p.manaAvailable == 0)
    p.adjustManaTotal(by: -9)
    #expect(p.manaTotal == 0)
}

@Test func manaTotalHasAnUpperLimit() {
    let p = player(mana: 500)
    #expect(p.manaTotal == PlayerCounter.maxMana)
}

@Test func manaChangesAreNotInTheHistory() {
    var p = player(mana: 3)
    p.adjustMana(by: -1)
    #expect(p.history.isEmpty)
}

// MARK: Partita

@Test func playersAreIndependent() {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -5, at: t0)
    #expect(game.players[0].life == 15)
    #expect(game.players[1].life == 20)
    #expect(game.players[1].history.isEmpty)
}

@Test func sharedHistoryMixesBothPlayersNewestFirst() {
    var game = LifeCounter()
    game.players[1].adjustLife(by: -2, at: t0)
    game.players[0].startTurn(at: at(5))
    game.players[0].adjustLife(by: -4, at: at(10))
    game.players[1].adjustLife(by: 1, at: at(15))
    game.settle(force: true)
    let lines = game.historyNewestFirst
    #expect(lines.map(\.player) == [1, 0, 0, 1])
    #expect(lines.map(\.line.event.deltaText) == ["+1", "\u{2212}4", "+0", "\u{2212}2"])
    #expect(lines.map(\.line.turn) == [0, 1, 1, 0])
}

@Test func sharedHistoryUsesTheTimeOfTheLastMergedTap() {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -1, at: t0)
    game.players[1].adjustLife(by: -1, at: at(0.5))
    game.players[0].adjustLife(by: -1, at: at(1))
    game.settle(force: true)
    let lines = game.historyNewestFirst
    #expect(lines.map(\.player) == [0, 1])
    #expect(lines.first?.line.event.date == at(1))
    #expect(lines.first?.line.event.delta == -2)
}

@Test func sharedHistoryKeepsEachPlayersOrderOnEqualTimes() {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -1, at: t0)
    game.players[0].startTurn(at: t0)
    game.players[1].adjustLife(by: -1, at: t0)
    game.settle(force: true)
    let lines = game.historyNewestFirst
    #expect(lines.map(\.player) == [0, 0, 1])
    #expect(lines.map(\.line.event.kind) == [.turnStart, .life, .life])
}

@Test func aRoundRefillsTheManaOfBothPlayersWithOneTap() {
    var game = LifeCounter()
    game.players[0].adjustManaTotal(by: 3)
    game.players[0].adjustMana(by: -3)
    game.players[1].adjustManaTotal(by: 12)
    game.players[1].adjustMana(by: -7)
    game.startRound(at: t0)
    #expect(game.players.map(\.manaAvailable) == [3, 12])
    #expect(game.round == 1)
}

@Test func aRoundIsOneLineOfTheSharedHistory() {
    var game = LifeCounter()
    game.players[1].adjustLife(by: -1, at: t0)
    game.startRound(at: at(5))
    game.players[0].adjustLife(by: -2, at: at(10))
    game.settle(force: true)
    let lines = game.historyNewestFirst
    #expect(lines.map(\.player) == [0, nil, 1])
    #expect(lines.map(\.line.turn) == [1, 1, 0])
}

@Test func gameUndoTakesBackTheLatestChangeOfEitherPlayer() {
    var game = LifeCounter()
    #expect(!game.canUndo)
    game.players[1].adjustLife(by: -2, at: t0)
    game.players[0].adjustLife(by: -4, at: at(10))
    game.undoLast()
    #expect(game.players.map(\.life) == [20, 18])
    game.undoLast()
    #expect(game == LifeCounter())
    game.undoLast()
    #expect(game == LifeCounter())
}

@Test func gameUndoOfARoundRestoresBothPlayers() {
    var game = LifeCounter()
    for index in 0..<2 {
        game.players[index].adjustManaTotal(by: 5)
        game.players[index].adjustMana(by: -2 - index)
    }
    game.startRound(at: t0)
    game.undoLast()
    #expect(game.players.map(\.manaAvailable) == [3, 2])
    #expect(game.round == 0)
    #expect(!game.canUndo)
}

@Test func gameUndoTakesBackLifeBeforeARoundOfTheSameTime() {
    var game = LifeCounter()
    game.startRound(at: t0)
    game.players[0].adjustLife(by: -1, at: t0)
    game.undoLast()
    #expect(game.players[0].life == 20)
    #expect(game.round == 1)
}

@Test func newGameResetsBothPlayers() {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -20, at: t0)
    game.players[1].adjustManaTotal(by: 4)
    game.players[1].startTurn(at: t0)
    game.newGame()
    #expect(game == LifeCounter())
}

@Test func savedGameIsRestored() {
    var game = LifeCounter()
    game.players[1].adjustLife(by: -4, at: t0)
    game.players[1].adjustManaTotal(by: 2)
    game.players[1].startTurn(at: at(5))
    let restored = LifeCounter.restored(from: game.encoded())
    #expect(restored == game)
}

@Test func missingOrBrokenSaveStartsANewGame() {
    #expect(LifeCounter.restored(from: nil) == LifeCounter())
    #expect(LifeCounter.restored(from: Data("{".utf8)) == LifeCounter())
    #expect(LifeCounter.restored(from: Data(#"{"players":[]}"#.utf8)) == LifeCounter())
}

@Test func undoCancelsTheChangeInProgressBeforeAnyLoggedEntry() {
    var p = PlayerCounter()
    p.adjustLife(by: -5, at: t0)
    p.settle(at: at(10))
    p.adjustLife(by: -1, at: at(20))
    p.adjustLife(by: -1, at: at(20.5))
    #expect(p.canUndo)
    p.undoLast()
    #expect(p.life == 15)  // le due variazioni in corso spariscono insieme
    #expect(p.history.count == 1)
    p.undoLast()
    #expect(p.life == 20)
}

@Test func gameUndoCountsAChangeInProgressAndPicksTheLatest() {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -4, at: t0)
    game.settle(at: at(10))
    game.players[1].adjustLife(by: -2, at: at(20))  // ancora in corso, ma più recente
    #expect(game.canUndo)
    #expect(game.pendingDate == at(20))
    game.undoLast()
    #expect(game.players.map(\.life) == [16, 20])
    game.undoLast()
    #expect(game.players.map(\.life) == [20, 20])
    #expect(game.pendingDate == nil && !game.canUndo)
}

@Test func thePendingDeltaCountsTheTapsInARow() {
    var p = PlayerCounter()
    #expect(p.pendingDelta == nil)
    for tap in 0..<7 { p.adjustLife(by: -1, at: at(Double(tap) * 0.3)) }
    #expect(p.pendingDelta == -7)
    p.adjustLife(by: 1, at: at(2.2))
    #expect(p.pendingDelta == -6)
    p.settle(at: at(10))
    #expect(p.pendingDelta == nil)
}
