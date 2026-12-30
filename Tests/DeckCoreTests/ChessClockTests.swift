import Foundation
import Testing
@testable import DeckCore

private let t0 = Date(timeIntervalSince1970: 1_000_000)

private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

private func newClock(minutes: Int = 20, increment: Int = 10) -> ChessClock {
    ChessClock(settings: .init(minutes: minutes, increment: increment))
}

@Test func clockWaitsForWhoeverStarts() {
    let c = newClock()
    #expect(!c.hasStarted)
    #expect(c.expiryDate == nil)
    for player in 0...1 {
        #expect(c.status(player, at: at(5000)) == .ready)
        #expect(c.remaining(player, at: at(5000)) == 1200)
    }
}

@Test func onlyTheActivePlayersTimeRuns() {
    var c = newClock()
    c.tap(1, at: t0)
    #expect(c.status(1, at: at(30)) == .running)
    #expect(c.status(0, at: at(30)) == .waiting)
    #expect(c.remaining(1, at: at(30)) == 1170)
    #expect(c.remaining(0, at: at(30)) == 1200)
    #expect(c.expiryDate == at(1200))
}

@Test func passingTheTurnAddsTheIncrementToWhoPasses() {
    var c = newClock()
    c.tap(1, at: t0)
    c.tap(1, at: at(30))
    #expect(c.active == 0)
    #expect(c.remaining(1, at: at(100)) == 1180)
    #expect(c.remaining(0, at: at(100)) == 1130)
}

@Test func tappingTheWaitingPlayerDoesNothing() {
    var c = newClock()
    c.tap(1, at: t0)
    let before = c
    c.tap(0, at: at(30))
    #expect(c == before)
}

@Test func pauseStopsTheTimeAndResumesWhereItWas() {
    var c = newClock()
    c.togglePause(at: t0)
    #expect(!c.hasStarted)
    c.tap(1, at: t0)
    c.togglePause(at: at(30))
    #expect(c.status(1, at: at(500)) == .paused)
    #expect(!c.isRunning(at: at(500)))
    #expect(c.remaining(1, at: at(500)) == 1170)
    c.togglePause(at: at(500))
    #expect(c.remaining(1, at: at(510)) == 1160)
}

@Test func tappingWhilePausedChoosesWhoResumesWithoutIncrement() {
    var c = newClock()
    c.tap(1, at: t0)
    c.togglePause(at: at(30))
    c.tap(0, at: at(60))
    #expect(c.status(0, at: at(60)) == .running)
    #expect(c.remaining(1, at: at(70)) == 1170)
    #expect(c.remaining(0, at: at(70)) == 1190)
}

@Test func expiredTimeStopsTheClockForGood() {
    var c = newClock(minutes: 5)
    c.tap(0, at: t0)
    #expect(!c.isExpired(at: at(299)))
    // Anche se nessuno guardava (app in background), a tempo finito non si passa più il turno.
    #expect(c.status(0, at: at(4000)) == .expired)
    #expect(c.remaining(0, at: at(4000)) == 0)
    c.tap(0, at: at(4000))
    #expect(c.active == 0)
    c.settle(at: at(4000))
    #expect(c.expiryDate == nil)
    c.togglePause(at: at(4001))
    c.tap(1, at: at(4001))
    #expect(c.status(0, at: at(4002)) == .expired)
    #expect(c.status(1, at: at(4002)) == .waiting)
    #expect(c.remaining(1, at: at(5000)) == 300)
}

@Test func settleBeforeExpiryChangesNothing() {
    var c = newClock()
    c.tap(0, at: t0)
    let before = c
    c.settle(at: at(100))
    #expect(c == before)
}

@Test func deviceClockGoingBackNeverAddsTime() {
    var c = newClock()
    c.tap(0, at: t0)
    #expect(c.remaining(0, at: at(-500)) == 1200)
}

@Test func lowTimeIsOnlyForTheActivePlayer() {
    var c = newClock(minutes: 5, increment: 0)
    c.tap(0, at: t0)
    #expect(!c.isLow(0, at: at(240)))
    #expect(c.isLow(0, at: at(241)))
    c.tap(0, at: at(250))
    #expect(!c.isLow(0, at: at(250)))
}

@Test func clockTextRoundsUpSoZeroMeansOver() {
    #expect(ChessClock.text(1200) == "20:00")
    #expect(ChessClock.text(5400) == "90:00")
    #expect(ChessClock.text(59.2) == "1:00")
    #expect(ChessClock.text(6.1) == "0:07")
    #expect(ChessClock.text(0.01) == "0:01")
    #expect(ChessClock.text(0) == "0:00")
    #expect(ChessClock.text(-3) == "0:00")
}

// MARK: Nella partita

@Test func clockIsOffByDefaultAndOldGamesStillLoad() throws {
    #expect(LifeCounter().clock == nil)
    var game = LifeCounter()
    game.players[1].adjustLife(by: -3, at: t0)
    // Senza orologio il salvataggio è quello delle versioni di prima.
    let json = try #require(try JSONSerialization.jsonObject(with: game.encoded()) as? [String: Any])
    #expect(Set(json.keys) == ["players"])
    #expect(LifeCounter.restored(from: game.encoded()) == game)
}

@Test func runningClockSurvivesSavingAndReopening() {
    var game = LifeCounter()
    game.applyClock(.init(), at: t0)
    game.clock?.tap(1, at: t0)
    let reopened = LifeCounter.restored(from: game.encoded())
    #expect(reopened == game)
    #expect(reopened.clock?.remaining(1, at: at(600)) == 600)
}

@Test func brokenSavedClockIsDroppedButTheGameStays() throws {
    var game = LifeCounter()
    game.players[0].adjustLife(by: -4, at: t0)
    game.applyClock(.init(), at: t0)
    let text = try #require(String(data: game.encoded(), encoding: .utf8))
    let broken = text.replacingOccurrences(of: "[1200,1200]", with: "[1200]")
    #expect(broken != text)
    let restored = LifeCounter.restored(from: Data(broken.utf8))
    #expect(restored.clock == nil)
    #expect(restored.players[0].life == 16)
}

@Test func settingsApplyAtOnceOnlyBeforeTheClockStarts() {
    var game = LifeCounter()
    game.applyClock(.init(minutes: 20), at: t0)
    game.applyClock(.init(minutes: 45), at: t0)
    #expect(game.clock?.remaining(0, at: t0) == 2700)
    game.clock?.tap(0, at: t0)
    game.applyClock(.init(minutes: 5), at: at(10))
    #expect(game.clock?.remaining(0, at: at(10)) == 2690)
}

@Test func turningTheClockOffPausesIt() {
    var game = LifeCounter()
    game.applyClock(nil, at: t0)
    #expect(game.clock == nil)
    game.applyClock(.init(), at: t0)
    game.clock?.tap(0, at: t0)
    game.applyClock(nil, at: at(60))
    game.applyClock(.init(), at: at(900))
    #expect(game.clock?.status(0, at: at(900)) == .paused)
    #expect(game.clock?.remaining(0, at: at(900)) == 1140)
}

@Test func newGameRefillsTheClockOnlyWhenItIsOn() {
    var game = LifeCounter()
    game.applyClock(.init(), at: t0)
    game.clock?.tap(0, at: t0)
    game.newGame(clock: .init(minutes: 30, increment: 5))
    #expect(game.clock == newClock(minutes: 30, increment: 5))
    game.newGame()
    #expect(game.clock == nil)
}

@Test func undoAndHistoryIgnoreTheClock() {
    var game = LifeCounter()
    game.applyClock(.init(), at: t0)
    game.clock?.tap(0, at: t0)
    #expect(!game.canUndo)
    #expect(game.historyNewestFirst.isEmpty)
    game.players[0].adjustLife(by: -2, at: at(5))
    let clock = game.clock
    game.undoLast()
    #expect(game.players[0].life == 20)
    #expect(game.clock == clock)
}
