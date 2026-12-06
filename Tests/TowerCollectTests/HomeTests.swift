import Foundation
import Testing
@testable import towercollect

/// The speed governor: the game slowed a step when each wave's cycle no longer fits, never paused.
@Suite struct SpeedGovernorTests {
    private func waves(_ overran: [Bool], extra: Set<Int> = []) -> [WaveWork] {
        overran.enumerated().map { WaveWork(overran: $0.element, extra: extra.contains($0.offset)) }
    }

    @Test func twoOfTheLastThreeOverrunSlowItAStep() {
        #expect(SpeedGovernor.decide(recent: waves([false, true, true]), current: 5, step: 1, sinceChange: 3) == 4)
        #expect(SpeedGovernor.decide(recent: waves([true, false, true]), current: 5, step: 1, sinceChange: 9) == 4)
        // One in three is not enough, nor two waves long ago.
        #expect(SpeedGovernor.decide(recent: waves([false, false, true]), current: 5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, false, false, false]), current: 5, step: 1, sinceChange: 9) == nil)
    }

    @Test func wavesWithOtherWorkSayNothing() {
        // A visit or a perk read made the wave run over, not the cycle.
        #expect(SpeedGovernor.decide(recent: waves([true, true, false], extra: [0, 1]), current: 5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true], extra: [1]), current: 5, step: 1, sinceChange: 9) == 4)
    }

    @Test func itWaitsBetweenStepsAndStopsAtTheFloor() {
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 5, step: 1, sinceChange: 2) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 1.5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 2, step: 1, sinceChange: 9) == 1)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 5, step: 0, sinceChange: 9) == nil)
    }
}

/// When home takes the battle screen to have gone: the box a battle ends on, or a pop-up, over it.
@Suite struct NotBattleClockTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// Frames a tenth of a second apart from `from` to `to` seconds, the bar not read: whether any said gone.
    private func noBar(_ clock: inout NotBattleClock, from: Int, to: Int, tile: Bool? = nil) -> Bool {
        var gone = false
        for tenth in from...to { gone = clock.frame(alive: false, barRead: false, barKnown: true, tileRead: tile, at: at(Double(tenth) / 10)) || gone }
        return gone
    }

    /// Kept across home's stretches of a second each: the box over the bar and the tile, two
    /// seconds, and it is gone (on 2026-12-06 each stretch began the clock again, and never got there).
    @Test func twoSecondsWithoutTheBarAcrossStretches() {
        var clock = NotBattleClock()
        let first = noBar(&clock, from: 0, to: 10), second = noBar(&clock, from: 11, to: 21)
        #expect(!first && second)
        // Not before two seconds.
        var early = NotBattleClock()
        let soon = noBar(&early, from: 0, to: 19)
        #expect(!soon)
        // A tile read on the box does not count for the battle when the bar is known.
        var box = NotBattleClock()
        let onTheBox = noBar(&box, from: 0, to: 21, tile: true)
        #expect(onTheBox)
    }

    @Test func aSecondOfTheBarAtNoHealth() {
        var clock = NotBattleClock()
        let a = clock.frame(alive: false, barRead: true, barKnown: true, tileRead: nil, at: at(0))
        let b = clock.frame(alive: false, barRead: true, barKnown: true, tileRead: nil, at: at(0.9))
        let c = clock.frame(alive: false, barRead: true, barKnown: true, tileRead: nil, at: at(1.0))
        #expect(!a && !b && c)
    }

    @Test func theBarAliveOrAGapStartsItAgain() {
        var clock = NotBattleClock()
        _ = noBar(&clock, from: 0, to: 10)
        _ = clock.frame(alive: true, barRead: true, barKnown: true, tileRead: nil, at: at(1.1))
        let afterAlive = noBar(&clock, from: 12, to: 30)
        #expect(!afterAlive)
        // Five seconds away (a wave's cycle): the frames before it do not count.
        var away = NotBattleClock()
        _ = noBar(&away, from: 0, to: 15)
        let back = away.frame(alive: false, barRead: false, barKnown: true, tileRead: nil, at: at(6.5))
        #expect(!back)
    }

    @Test func withoutTheBarsDrawingsTheTileSays() {
        var clock = NotBattleClock()
        var said: [Bool] = []
        for (second, tile) in [(0.0, true), (1.0, false), (2.0, nil), (3.0, false)] as [(Double, Bool?)] {
            said.append(clock.frame(alive: false, barRead: false, barKnown: false, tileRead: tile, at: at(second)))
        }
        #expect(said == [false, false, false, true])
    }
}
