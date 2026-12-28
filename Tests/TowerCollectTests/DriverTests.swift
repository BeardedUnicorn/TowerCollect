// The parts of driving the game that need no game: telling the game's speed from the other
// figures written like it, waiting on work that finishes late, and what a lane's thread lets go.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// A look at a screen showing `words`, each given by its text and where its middle is (across,
/// and down from the top, as fractions of the window).
private func look(_ words: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1), image: context.makeImage()!,
                words: words.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.03, y: 1 - $0.2 - 0.01, width: 0.06, height: 0.02)) })
}

// The battle screen as the recogniser gave it on the run that failed: the coins multiplier
// stands on nearly the speed's line, a little to the left, written the same way.
private let coinsMultiplier = ("x190.91", 0.45, 0.548)
private let paused = ("×0.0", 0.698, 0.507)
private let tile = ("Wave 5", 0.582, 0.568)

@Suite struct StallWatchTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func aWaveThatStandsForThreeWavesWorthIsLookedBehind() {
        // At x5 a wave is seven seconds: three of them are twenty-one.
        #expect(StallWatch.limit(speed: 5, checks: 0) == 21)
        #expect(!StallWatch.due(since: start, now: start.addingTimeInterval(20.9), speed: 5, checks: 0))
        #expect(StallWatch.due(since: start, now: start.addingTimeInterval(21), speed: 5, checks: 0))
        // Never sooner than twenty seconds, however fast; and at the game's own pace, 105.
        #expect(StallWatch.limit(speed: 50, checks: 0) == 20)
        #expect(StallWatch.limit(speed: 1, checks: 0) == 105)
    }

    @Test func aLookThatFoundTheBattleStillOnIsMadeAgainTwiceAsLateUpToFiveMinutes() {
        #expect(StallWatch.limit(speed: 5, checks: 1) == 42)
        #expect(StallWatch.limit(speed: 5, checks: 2) == 84)
        #expect(StallWatch.limit(speed: 5, checks: 6) == 300)
    }
}

@Suite struct PausedGameTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    // 2026-12-03, 08:27: a visit to the upgrade panel clicked the game to x0.0 and could not
    // read the speed back. It took the game for running, set no speed again, and the game stood.
    @Test func theSpeedIsSetAgainAfterAPauseThatCouldNotBeConfirmed() {
        #expect(AfterPause.step(pause: .unread) == .setSpeedAgain)
        #expect(AfterPause.step(pause: .reached) == .setSpeedAgain)
        #expect(AfterPause.step(pause: .notOffered(1)) == .setSpeedAgain)
        // No pause was tried (a stop was asked for), or the battle was over already.
        #expect(AfterPause.step(pause: nil) == .leaveIt)
        #expect(AfterPause.step(pause: .battleOver) == .leaveIt)
    }

    @Test func onlyASpeedReadAsZeroIsAPause() {
        #expect(SpeedOutcome.reached.isAt(0))
        #expect(!SpeedOutcome.unread.isAt(0))
        #expect(!SpeedOutcome.battleOver.isAt(0))
        // The game would not go below x1: it is not paused.
        #expect(!SpeedOutcome.notOffered(1).isAt(0))
        #expect(SpeedOutcome.notOffered(4.5).isAt(4.5))
    }

    // 2026-12-03, 15:11: the battle ended while the speed was being set after a sweep, and the
    // log told the player to set it by hand. The next battle's set-up had it at x5.0.
    @Test func aBattleThatEndsWhileTheSpeedIsSetIsNotAWarning() {
        #expect(AfterPause.warning(for: .battleOver, after: "for a sweep of STATS") == nil)
        #expect(AfterPause.warning(for: .reached, after: "for a sweep of STATS") == nil)
        #expect(AfterPause.warning(for: .unread, after: "for a sweep of STATS")?.contains("Set it by hand") == true)
    }

    @Test func aLookBehindTheModalSetsAPausedGameGoing() {
        #expect(StallWatch.shouldSetSpeed(seen: 0, checks: 1))
        // Running, at the speed asked for or a slower one the game offers: left alone.
        #expect(!StallWatch.shouldSetSpeed(seen: 5, checks: 1))
        #expect(!StallWatch.shouldSetSpeed(seen: 4.5, checks: 3))
        // A speed that cannot be read: tried from the second look on.
        #expect(!StallWatch.shouldSetSpeed(seen: nil, checks: 1))
        #expect(StallWatch.shouldSetSpeed(seen: nil, checks: 2))
    }

    @Test func aSleepIsTheWallClockRunningOnWithoutTheUptime() {
        var watch = SleepWatch(wall: start, uptime: 500)
        // Awake: both clocks went on a second.
        #expect(watch.slept(wall: start.addingTimeInterval(1), uptime: 501) == nil)
        // The night of 2026-12-03: 19,438 seconds asleep, 14 awake around them.
        #expect(watch.slept(wall: start.addingTimeInterval(1 + 19_452), uptime: 515) == 19_438)
        // Told once.
        #expect(watch.slept(wall: start.addingTimeInterval(1 + 19_453), uptime: 516) == nil)
    }

    @Test func aVisitIsAsLongAsTheMacWasAwakeForIt() {
        #expect(AwakeClock(uptime: 500).seconds(uptime: 514) == 14)
    }
}

@Suite struct StatsQueueTests {
    @Test func aLaneThatKeepsUpReadsEveryScreenshot() {
        let queue = StatsQueue()
        for _ in 0..<5 {
            let number = queue.queued(trip: 7)
            #expect(queue.worthReading(number, trip: 7))
        }
    }

    @Test func aLaneThatIsBehindReadsTheNewestTwoOfAWave() {
        let queue = StatsQueue()
        let numbers = (0..<16).map { _ in queue.queued(trip: 7) }
        let next = queue.queued(trip: 8)
        #expect(numbers.filter { queue.worthReading($0, trip: 7) } == [15, 16])
        // The next wave's are its own.
        #expect(queue.worthReading(next, trip: 8))
    }
}

@Suite struct RecogniserOutageTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func aRunThatTheScriptStartedEndsAfterAMinuteOfFailure() {
        #expect(!RecogniserOutage.restartDue(failingSince: start, now: start.addingTimeInterval(59.9), underScript: true))
        #expect(RecogniserOutage.restartDue(failingSince: start, now: start.addingTimeInterval(60), underScript: true))
        #expect(RecogniserOutage.exitCode == 75)
    }

    /// The live run of 2026-12-07 20:14: a hang, an answer, a hang, twenty seconds apart.
    @Test func aRecogniserThatFailsOnAndOffEndsTheRunAtTheThirdFailingInTwoMinutes() {
        let begun = [0.0, 22, 42].map { start.addingTimeInterval($0) }
        #expect(!RecogniserOutage.restartDue(failingSince: nil, now: start.addingTimeInterval(30), underScript: true, failingsBegun: Array(begun.prefix(2))))
        #expect(RecogniserOutage.restartDue(failingSince: nil, now: start.addingTimeInterval(43), underScript: true, failingsBegun: begun))
        #expect(RecogniserOutage.restartDue(failingSince: begun[2], now: start.addingTimeInterval(43), underScript: true, failingsBegun: begun))
        // Three spread over an hour are three passing troubles, and a run started by hand carries on.
        let spread = [0.0, 1200, 2400].map { start.addingTimeInterval($0) }
        #expect(!RecogniserOutage.restartDue(failingSince: nil, now: start.addingTimeInterval(2401), underScript: true, failingsBegun: spread))
        #expect(!RecogniserOutage.restartDue(failingSince: nil, now: start.addingTimeInterval(43), underScript: false, failingsBegun: begun))
    }

    @Test func aRunStartedByHandOrARecogniserThatAnswersCarriesOn() {
        #expect(!RecogniserOutage.restartDue(failingSince: start, now: start.addingTimeInterval(3600), underScript: false))
        #expect(!RecogniserOutage.restartDue(failingSince: nil, now: start.addingTimeInterval(3600), underScript: true))
    }
}

@Suite struct PauseCheckTests {
    @Test func thePauseIsClickedAgainUntilZeroIsReadBack() {
        var check = PauseCheck()
        // x5.0: twenty steps of a quarter, and two to spare.
        #expect(check.after(5.0) == .burst(22))
        // The clicks were not taken: the same again. Then some were.
        #expect(check.after(5.0) == .burst(22))
        #expect(check.after(3.5) == .burst(16))
        #expect(check.after(0.0) == .paused)
        #expect(check.bursts == 3)
    }

    @Test func aSpeedThatCannotBeReadIsLookedAtAgainAndFiveBurstsAreTheMost() {
        var check = PauseCheck()
        #expect(check.after(nil) == .look)
        for _ in 0..<5 { #expect(check.after(5.0) == .burst(22)) }
        #expect(check.after(5.0) == .unconfirmed)
        // Already paused when first seen: nothing is clicked.
        var still = PauseCheck()
        #expect(still.after(0) == .paused && still.bursts == 0)
    }

    /// The speed is as it was read: one with its point dropped, or no number at all, is a burst
    /// of the most a burst may be, never hundreds of clicks or a trap.
    @Test func aMisreadSpeedIsNoMoreThanTheMostClicksABurstMakes() {
        var check = PauseCheck()
        #expect(check.after(50) == .burst(burstLimit))
        #expect(check.after(1e300) == .burst(burstLimit))
        #expect(check.after(.infinity) == .burst(burstLimit))
        #expect(check.after(9.5) == .burst(40))
        #expect(burstLimit == 40)
    }

    /// The game's window gone for ten minutes ends a run; less than that is waited out.
    @Test func aWindowGoneForTenMinutesEndsTheRun() {
        let since = Date(timeIntervalSince1970: 1_000_000)
        #expect(!WindowGone.ends(since: since, now: since.addingTimeInterval(599)))
        #expect(WindowGone.ends(since: since, now: since.addingTimeInterval(600)))
    }
}

@Suite struct SpeedReadingTests {
    @Test func theCoinsMultiplierIsNotTheSpeedWhicheverIsListedFirst() {
        for words in [[coinsMultiplier, paused, tile], [paused, coinsMultiplier, tile]] {
            let seen = look(words)
            #expect(seen.speed?.value == 0)
            #expect(seen.speed?.word.text == "×0.0")
        }
    }

    @Test func withNoSpeedControlShowingTheMultiplierIsStillNotTheSpeed() {
        #expect(look([coinsMultiplier, tile]).speed == nil)
    }

    @Test func theSpeedIsReadAtAnyValue() {
        #expect(look([coinsMultiplier, ("x5.0", 0.70, 0.505)]).speed?.value == 5)
        #expect(look([("x1.5O", 0.70, 0.505)]).speed?.value == 1.5)
        // As a paused game may be read, the same way on every look: a capital X, a small o, a comma.
        #expect(speedValue(of: "X0.o") == 0)
        #expect(speedValue(of: "x0,0") == 0)
        #expect(speedValue(of: "× 0.0") == 0)
        #expect(speedValue(of: "x") == nil)
        #expect(speedValue(of: "x1.5.0") == nil)
        #expect(speedValue(of: "Max") == nil)
    }

    // The All Coins Bonuses pop-up, as the recogniser gave it: rows of multipliers, the first of
    // them where the speed control would be.
    private let popUp = [("All Coins Bonuses", 0.5, 0.34), ("Disable ads", 0.36, 0.405), ("x1.50", 0.685, 0.405),
                         ("Starter pack", 0.365, 0.443), ("x2.00", 0.682, 0.443), ("Total bonus", 0.36, 0.782), ("x190.91", 0.67, 0.782)]

    @Test func thePopUpsRowsAreNotTheSpeedAndItHidesTheTile() {
        let seen = look(popUp + [tile])
        #expect(seen.speed == nil)
        #expect(seen.tile == nil)
        #expect(seen.coinBonuses != nil)
    }

    @Test func thePopUpsCloseIsUpAndRightOfItsTitle() throws {
        // On the screenshot it was measured from, the X is at 0.779 across and 0.239 down.
        let close = try #require(look(popUp).coinBonusesClose)
        #expect(abs(close.x - (100 + 600 * 0.779)) < 1)
        #expect(abs(close.y - (50 + 900 * 0.239)) < 1)
    }

    @Test func thereIsNoPopUpOnTheBattleScreen() {
        let seen = look([coinsMultiplier, paused, tile])
        #expect(seen.coinBonuses == nil)
        #expect(seen.coinBonusesClose == nil)
        #expect(seen.tile?.text == "Wave 5")
    }
}

@Suite struct WaitingTests {
    @Test func workDoneInTimeIsHandedBack() {
        let late = Counter()
        #expect(waitFor(2, { 7 }, late: { _ in late.add() }) == 7)
        #expect(late.count == 0)
    }

    @Test func workThatFinishesLateIsHandedToLate() {
        let late = Counter(), finished = DispatchSemaphore(value: 0)
        let value: Int? = waitFor(0.05, {
            try? await Task.sleep(for: .milliseconds(300))
            return 7
        }, late: { value in
            late.add(value)
            finished.signal()
        })
        #expect(value == nil)
        #expect(finished.wait(timeout: .now() + 5) == .success)
        #expect(late.count == 7)
    }

    @Test func lateWorkThatMadeNothingIsNotHandedOn() {
        let late = Counter()
        let value: Int? = waitFor(0.05, {
            try? await Task.sleep(for: .milliseconds(200))
            return nil
        }, late: { _ in late.add() })
        #expect(value == nil)
        Thread.sleep(forTimeInterval: 0.5)
        #expect(late.count == 0)
    }
}

@Suite struct LaneTests {
    @Test func whatAJobAutoreleasesIsLetGoWhenTheJobIsDone() {
        let lane = Lane("test lane"), held = WeakBox()
        lane.async {
            let object = NSObject()
            held.object = object
            // Handed to the thread's pool, as the system's own calls hand theirs.
            _ = Unmanaged.passRetained(object).autorelease()
        }
        lane.drain()
        #expect(held.object == nil)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    var count: Int { lock.withLock { total } }
    func add(_ amount: Int = 1) { lock.withLock { total += amount } }
}

private final class WeakBox: @unchecked Sendable {
    weak var object: NSObject?
}

@Suite struct StoppingTests {
    @Test func aMinuteOfNothingKnownIsTheBattlesEnd() {
        let driver = Driver(), start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!driver.nothingKnown(at: start))
        #expect(!driver.nothingKnown(at: start.addingTimeInterval(59)))
        #expect(driver.nothingKnown(at: start.addingTimeInterval(60)))
    }

    /// The minute once ran on through a pause, and carrying on ended the run at the first look.
    @Test func theMinuteStartsAgainAfterAPause() {
        let driver = Driver(), start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!driver.nothingKnown(at: start))
        driver.pauseEnded()
        #expect(!driver.nothingKnown(at: start.addingTimeInterval(300)))
        #expect(!driver.nothingKnown(at: start.addingTimeInterval(359)))
        #expect(driver.nothingKnown(at: start.addingTimeInterval(360)))
    }

    /// So did the ten minutes a battle left for the main menu is waited for.
    @Test func aBattleLeftForTheMenuIsGivenItsTimeAgainAfterAPause() {
        let driver = Driver()
        driver.battleLeftSince = Date().addingTimeInterval(-700)
        driver.pauseEnded()
        #expect(driver.battleLeftSince == nil)
    }

    /// A battle's last wave ends with the battle, not as the next one is set up.
    @Test func theLastWavesLengthIsTakenAsTheBattleIsSeenToBeOver() {
        let driver = Driver(), start = Date(timeIntervalSince1970: 1_800_000_000)
        (driver.tripBeganAt, driver.tripHeld) = (start, 2)
        driver.battleSeenOver(at: start.addingTimeInterval(10))
        driver.battleSeenOver(at: start.addingTimeInterval(70))
        #expect(driver.lastWaveSeconds == 8)
        driver.startNextTrip("Tier7-Wave1")
        #expect(driver.lastWaveSeconds == nil)
    }
}

@Suite struct SpeedSettingTests {
    @Test func theClicksToSendAreFortyAtMost() {
        #expect(speedClicks(from: 1, to: 5, step: 0.5) == 8)
        // x0.0 is one click from x1.0, not two: ten clicks from x0.0 went on to x5.5.
        #expect(speedClicks(from: 0, to: 5, step: 0.5) == 9)
        #expect(speedClicks(from: 5.5, to: 0, step: 0.5) == 10)
        #expect(speedClicks(from: 0, to: 1, step: 0.5) == 1)
        #expect(speedClicks(from: 5.5, to: 5, step: 0.5) == 1)
        #expect(speedClicks(from: 5, to: 1, step: 0.5) == 8)
        #expect(speedClicks(from: 0, to: 100, step: 0.5) == 40)
        // Figures no whole number can hold.
        #expect(speedClicks(from: 0, to: .infinity, step: 0.5) == 40)
        #expect(speedClicks(from: 0, to: 1e20, step: 1e-9) == 40)
        #expect(speedClicks(from: 0, to: 5, step: 0) == 40)
    }

    // 2026-12-27, 18:19 on: at x6.1 each way back from a pause was eleven clicks, a look, and a twelfth.
    @Test func theTopWithTheSpeedPerkIsOneClickOverTheLastHalf() {
        #expect(speedClicks(from: 0, to: 6.1, step: 0.5) == 12)
        #expect(speedClicks(from: 6.1, to: 0, step: 0.5) == 12)
        #expect(speedClicks(from: 6, to: 6.1, step: 0.5) == 1 && speedClicks(from: 6.1, to: 6, step: 0.5) == 1)
        #expect(speedClicks(from: 6.1, to: 5, step: 0.5) == 3)
        // (x6.25 is the most the perk gives, at the lab's last level: the game writes it x6.2 or x6.3.)
        #expect(speedClicks(from: 0, to: 6.3, step: 0.5) == 12)
        #expect(speedClicks(from: 6.1, to: 6.1, step: 0.5) == 0)
        #expect(onTheHalves(6) && onTheHalves(1.5) && !onTheHalves(6.1) && !onTheHalves(6.14))
    }

    // Kept as found, the x1 a run stood at for Demon Mode's watch was the speed of every battle after it.
    @Test func theSpeedARunCarriedOnWasSlowedFromForDemonModeIsItsOwn() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slowed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func folder(_ name: String, _ events: [String]) throws -> String {
            let at = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: at, withIntermediateDirectories: true)
            try Data((events.joined(separator: "\n") + "\n").utf8).write(to: at.appendingPathComponent("events.jsonl"))
            return at.path
        }
        let slowed = #"{"kind":"demonModeSpeed","from":6.1,"to":1,"wave":2400}"#, back = #"{"kind":"demonModeSpeed","from":1,"to":6.1,"wave":2410}"#
        _ = try folder("2026-12-27T10-00-00", [#"{"kind":"paused"}"#, slowed])
        let next = try folder("2026-12-27T10-30-00", [])
        #expect(slowedForDemonBefore(next) == 6.1)
        // Set back before it ended, the game stands at its own speed: nothing to put right.
        _ = try folder("2026-12-27T10-00-00", [slowed, back])
        #expect(slowedForDemonBefore(next) == nil)
        // And a folder that carries none on says nothing.
        #expect(slowedForDemonBefore(root.appendingPathComponent("2026-12-27T10-00-00").path) == nil)
    }

    /// What the watch says to each thing seen in turn: a speed, or nil for a look that showed none.
    private func said(_ seen: [Double?]) -> [Bool] {
        var watch = SpeedWatch(), last: Double? = nil
        return seen.map { speed in
            guard let speed = speed else { return watch.sawNothing() }
            defer { last = speed }
            return watch.saw(speed, last: last)
        }
    }

    /// Looks that show no speed are not clicks that left it where it was.
    @Test func looksThatShowNothingDoNotCountAsASpeedThatStays() {
        // A speed, three looks that showed none, then the same speed after a click that missed:
        // it has stayed once, not four times.
        #expect(said([1, nil, nil, nil, 1]) == [false, false, false, false, false])
        #expect(said([1, nil, nil, nil, 1, 1, 1, 1]).last == true)
    }

    @Test func aSpeedThatMovesStartsTheCountAgain() {
        #expect(said([1, 1, 1, 1, 1]) == [false, false, false, false, true])
        #expect(said([1, 1, 1, 1, 1.5, 1.5, 1.5, 1.5]).allSatisfy { !$0 })
    }

    @Test func nothingSeenSevenTimesRunningIsGivenUpOn() {
        #expect(said([nil, nil, nil, nil, nil, nil, nil]) == [false, false, false, false, false, false, true])
        // A speed seen in between starts that count again.
        #expect(said([nil, nil, nil, nil, nil, nil, 1, nil]).allSatisfy { !$0 })
    }
}

@Suite struct TripTests {
    /// A wave that began during a visit to WAVE INFO once kept the last wave's count of extra
    /// looks, and had fewer of its own.
    @Test func aNewWaveHasItsOwnExtraLooks() {
        let driver = Driver()
        driver.extraLooks = 2
        driver.startNextTrip("T1 W8")
        #expect(driver.extraLooks == 0)
        #expect(driver.currentTrip == 1)
        #expect(driver.lastPanelKey == "T1 W8")
    }

    /// A wave whose visit to WAVE INFO failed has no table. When the tab comes up afterwards its
    /// screenshot was once thrown away, the title being the same.
    @Test func aWaveWithNoTableYetTakesTheOneThatShows() {
        let driver = Driver()
        driver.startNextTrip("Tier1-Wave8")
        #expect(driver.wantsTable(showing: "Tier1-Wave8"))
        driver.tableTaken = true
        #expect(!driver.wantsTable(showing: "Tier1-Wave8"))
        // Another wave's table is not this wave's: that is a new trip's to take.
        #expect(!driver.wantsTable(showing: "Tier1-Wave9"))
        driver.startNextTrip("Tier1-Wave9")
        #expect(driver.wantsTable(showing: "Tier1-Wave9"))
    }
}

extension SharedStateTests {
@Suite struct WaveJumpTests {
    init() {
        options = Options()
        options.gameSpeed = 5
        options.interval = 0.5
    }

    /// A trip whose WAVE INFO was read, as nearly every one's is.
    func begin(_ driver: Driver, _ key: String, away: Double = 0, passed: Int = 0) {
        driver.startNextTrip(key, away: away, passed: passed)
        driver.tableTaken = true
    }

    @Test func aJumpSeenAsItHappensIsASkipAndOneFoundOnComingBackIsNotKnown() {
        // At x5 a wave is seven seconds: away for 4.2 at the most, no whole wave was missed.
        #expect(WaveJump.limit(speed: 5, interval: 0.5) == 4.2)
        #expect(WaveJump.seen(away: 0.6, speed: 5, interval: 0.5))
        #expect(!WaveJump.seen(away: 5.6, speed: 5, interval: 0.5))
        // Never less than two looks.
        #expect(WaveJump.limit(speed: 50, interval: 1) == 2.5)
    }

    // 2026-12-03: waves 331, 2610, 2642 and 2643 were played while the tool was at the upgrade
    // panel or looking for a gem, and were counted as skipped by the game: 689 to its 680.
    @Test func wavesThatWentByWhileTheDriverWasAwayAreCountedApart() {
        let driver = Driver()
        begin(driver, "Tier6-Wave330")
        // Under the driver's eye: the Wave Skip card.
        begin(driver, "Tier6-Wave333", away: 0.5)
        #expect(driver.tripSkippedBefore == 2 && driver.tripUnseenBefore == 0)
        // Found on coming back from a visit of eleven seconds.
        begin(driver, "Tier6-Wave335", away: 11.3)
        #expect(driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 1)
        #expect(driver.wavesNotShownThisBattle == 2 && driver.wavesUnseenThisBattle == 1)
        // The next wave in turn: nothing before it.
        begin(driver, "Tier6-Wave336", away: 30)
        #expect(driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 0)
        // A new battle starts both again; the run's totals stand.
        begin(driver, "Tier6-Wave1", away: 40)
        #expect(driver.wavesNotShownThisBattle == 0 && driver.wavesUnseenThisBattle == 0)
        #expect(driver.wavesNotShown == 2 && driver.wavesUnseen == 1)
    }

    @Test func wavesPassedOverAreNeitherSkippedNorUnseen() {
        let driver = Driver()
        begin(driver, "Tier7-Wave2000")
        begin(driver, "Tier7-Wave2002", away: 0.5, passed: 1)
        #expect(driver.tripPassedBefore == 1 && driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 0)
        // Shown all the same: a visit to the upgrade panel every twelve waves is still every twelve.
        #expect(driver.tripsBegun == 3)
        #expect(driver.currentTrip == 2)
        // With the Wave Skip card's jump beside it, seen or not.
        begin(driver, "Tier7-Wave2005", away: 0.5, passed: 1)
        #expect(driver.tripPassedBefore == 1 && driver.tripSkippedBefore == 1 && driver.tripUnseenBefore == 0)
        begin(driver, "Tier7-Wave2008", away: 30, passed: 1)
        #expect(driver.tripPassedBefore == 1 && driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 1)
        // The tile was misread, and the title is at the next wave: none was passed over.
        begin(driver, "Tier7-Wave2009", away: 0.5, passed: 1)
        #expect(driver.tripPassedBefore == 0 && driver.tripSkippedBefore == 0)
        // Nor in a new battle.
        begin(driver, "Tier7-Wave1", away: 0.5, passed: 1)
        #expect(driver.tripPassedBefore == 0)
        #expect(driver.wavesPassedOver == 3 && driver.wavesNotShown == 1 && driver.wavesUnseen == 1)
    }

    // 2026-12-22 00:57: the title said 2613 and STATS was filmed there, but WAVE INFO already said
    // 2614. Wave 2613 has no row, and the 16 waves skipped on the way to it were in no row either.
    @Test func aWaveWhoseTableWasNotReadHandsItsGapToTheNextRow() {
        let driver = Driver()
        begin(driver, "Tier6-Wave2563")
        driver.startNextTrip("Tier6-Wave2613", away: 0.5, passed: 33)
        #expect(driver.tripSkippedBefore == 16)
        // Its table went unread: the next row says the 16, and the wave itself as one not seen.
        begin(driver, "Tier6-Wave2614", away: 0.5)
        #expect(driver.tripSkippedBefore == 16 && driver.tripUnseenBefore == 1)
        // The run's own counts are of the title's jumps, and are not counted twice.
        #expect(driver.wavesNotShown == 16 && driver.wavesUnseen == 0)
        // Handed on once.
        begin(driver, "Tier6-Wave2615", away: 0.5)
        #expect(driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 0)
        // Nor into a new battle.
        driver.startNextTrip("Tier6-Wave2618", away: 0.5)
        begin(driver, "Tier6-Wave1", away: 0.5)
        #expect(driver.tripSkippedBefore == 0 && driver.tripUnseenBefore == 0)
    }
}
}

@Suite struct DisplayScaleTests {
    private let main = (id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    private let left = (id: 2, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080))

    @Test func aWindowIsOnTheDisplayThatHoldsMostOfIt() {
        #expect(holdingMost(of: CGRect(x: 100, y: 50, width: 600, height: 900), among: [main, left]) == 1)
        #expect(holdingMost(of: CGRect(x: -1500, y: 50, width: 600, height: 900), among: [main, left]) == 2)
        // Across the two: the one with the larger share.
        #expect(holdingMost(of: CGRect(x: -400, y: 50, width: 600, height: 900), among: [main, left]) == 2)
        #expect(holdingMost(of: CGRect(x: -100, y: 50, width: 600, height: 900), among: [main, left]) == 1)
        #expect(holdingMost(of: CGRect(x: 5000, y: 5000, width: 600, height: 900), among: [main, left]) == nil)
    }

    /// A window moved to a display of another scale keeps its size in points, so nothing else
    /// said its stream had to start again.
    @Test func aMoveToADisplayOfAnotherScaleIsAChange() {
        #expect(scaleChanged(from: 2, to: 1))
        #expect(!scaleChanged(from: 2, to: 2))
        // A scale that could not be found is no reason to start the stream again.
        #expect(!scaleChanged(from: nil, to: 1))
        #expect(!scaleChanged(from: 2, to: nil))
    }
}

@Suite struct StreamRetryTests {
    // The run of 2026-12-04: one failure at 16:39 and the stream was never tried again; the last
    // 79 STATS sweeps of the battle went page by page.
    @Test func theStreamIsTriedAgainAfterAMinute() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var retry = StreamRetry()
        #expect(retry.shouldTry(at: start))
        // Two failures are borne; the third gives it up.
        let r1 = retry.failed(at: start)
        #expect(!r1)
        let r2 = retry.failed(at: start)
        #expect(!r2)
        #expect(retry.shouldTry(at: start))
        let r3 = retry.failed(at: start)
        #expect(r3)
        #expect(!retry.shouldTry(at: start.addingTimeInterval(59)))
        #expect(retry.shouldTry(at: start.addingTimeInterval(60)))
        // A try that fails again waits another minute, and is not a new giving up.
        let r4 = retry.failed(at: start.addingTimeInterval(60))
        #expect(!r4)
        #expect(!retry.shouldTry(at: start.addingTimeInterval(119)))
        #expect(retry.shouldTry(at: start.addingTimeInterval(120)))
        // A picture: it is back, and three more failures are borne before it is given up again.
        let r5 = retry.succeeded()
        #expect(r5)
        #expect(retry.failures == 0 && retry.gaveUpAt == nil)
        let r6 = retry.succeeded()
        #expect(!r6)
        let r7 = retry.failed(at: start.addingTimeInterval(130))
        #expect(!r7)
        #expect(retry.shouldTry(at: start.addingTimeInterval(130)))
    }

    @Test func aFailureBetweenPicturesIsForgotten() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var retry = StreamRetry()
        let r8 = retry.failed(at: start)
        #expect(!r8)
        let r9 = retry.failed(at: start)
        #expect(!r9)
        let r10 = retry.succeeded()
        #expect(!r10)
        let r11 = retry.failed(at: start)
        #expect(!r11)
        let r12 = retry.failed(at: start)
        #expect(!r12)
        #expect(retry.shouldTry(at: start))
    }
}
