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

@Suite struct RecogniserOutageTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func aRunThatTheScriptStartedEndsAfterAMinuteOfFailure() {
        #expect(!RecogniserOutage.restartDue(failingSince: start, now: start.addingTimeInterval(59.9), underScript: true))
        #expect(RecogniserOutage.restartDue(failingSince: start, now: start.addingTimeInterval(60), underScript: true))
        #expect(RecogniserOutage.exitCode == 75)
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
