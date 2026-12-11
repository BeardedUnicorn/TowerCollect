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

/// The game speed perk: the battle goes faster once it has it.
@Suite struct SpeedPerkTests {
    @Test func theSpeedGoesUpOnceTheBattleHasThePerk() {
        #expect(SpeedPerk.target(taken: true, tries: 0, asked: 5, current: 5) == 6)
        #expect(SpeedPerk.target(taken: false, tries: 0, asked: 5, current: 5) == nil)
    }

    @Test func itIsTriedAFewTimesABattleAndNoMore() {
        #expect(SpeedPerk.target(taken: true, tries: 2, asked: 5, current: 5) == 6)
        #expect(SpeedPerk.target(taken: true, tries: SpeedPerk.triesAtMost, asked: 5, current: 5) == nil)
    }

    @Test func aRunAskedToGoSlowerIsLeftSo() {
        // By --speed or the phone.
        for speed in [1, 3, 4.5] { #expect(SpeedPerk.target(taken: true, tries: 0, asked: speed, current: speed) == nil) }
        // Slowed further by the governor since.
        #expect(SpeedPerk.target(taken: true, tries: 0, asked: 4.5, current: 4) == nil)
    }

    // 2026-12-11: a capture started into a T7 battle with the perk (start monitoring, then eight
    // relaunches, all --keep-speed) found x5.0, or x4.5 after a governor's step, and kept it to the
    // battle's end: wave 2,515 to 4,351 at x5.0 or less where x6.0 was there to be had.
    @Test func aRunKeptAtTheSpeedItWasFoundAtIsRaisedFromAnySpeed() {
        for found in [5, 4.5, 3, 1] {
            let asked = SpeedPerk.asked(chosen: nil, current: found, keptAsFound: true)
            #expect(SpeedPerk.target(taken: true, tries: 0, asked: asked, current: found) == 6)
        }
        // Slowed by the governor since it was found (which keeps the speed found as the chosen one).
        let asked = SpeedPerk.asked(chosen: 4.5, current: 4, keptAsFound: true)
        #expect(SpeedPerk.target(taken: true, tries: 0, asked: asked, current: 4) == 6)
        // Not before the battle has the perk, and not past the tries.
        #expect(SpeedPerk.target(taken: false, tries: 0, asked: asked, current: 4) == nil)
        #expect(SpeedPerk.target(taken: true, tries: SpeedPerk.triesAtMost, asked: asked, current: 4) == nil)
    }

    @Test func aRunKeptAtItsSpeedIsHeldBySpeedTheUserAsks() {
        // Asked from the phone since (`keptAsFound` false): the phone's speed is the one the perk goes by.
        #expect(SpeedPerk.asked(chosen: 4, current: 4, keptAsFound: false) == 4)
        #expect(SpeedPerk.target(taken: true, tries: 0, asked: 4, current: 4) == nil)
        #expect(SpeedPerk.asked(chosen: 5, current: 4.5, keptAsFound: false) == 5)
        // --speed, with no change since: what the run goes at.
        #expect(SpeedPerk.asked(chosen: nil, current: 3, keptAsFound: false) == 3)
    }

    @Test func aRunFoundAtX6IsLeftThere() {
        // Found with the perk taken (`FoundSpeed`): already as fast as it goes.
        let kept = FoundSpeed.kept(6)!
        let asked = SpeedPerk.asked(chosen: kept.laterBattles, current: kept.run, keptAsFound: true)
        #expect(SpeedPerk.target(taken: true, tries: 0, asked: asked, current: kept.run) == nil)
    }

    // 2026-12-10: the perk was read at wave 2,750, the governor took x5.0 to x4.5 at 2,837 before
    // there was a second to raise it in, and from x4.5 it never was.
    @Test func aRunTheGovernorSlowedIsRaisedAllTheSame() {
        for speed in [4.5, 4, 2] { #expect(SpeedPerk.target(taken: true, tries: 0, asked: 5, current: speed) == 6) }
    }

    @Test func aRunThatGoesFasterIsLeftSo() {
        // Raised already, or set so from the phone (whose later battles begin at x5.0).
        for speed in [5.5, 6] { #expect(SpeedPerk.target(taken: true, tries: 0, asked: 5, current: speed) == nil) }
    }

    @Test func thePerkIsKnownByTheListAndForgottenWithTheBattle() {
        let perk = Perk(index: SpeedPerk.index, pool: "standard", name: "Increase Max Game Speed by +1.00", maxLevel: 1)
        var watch = PerkWatch()
        #expect(!watch.has(SpeedPerk.index))
        watch.listed = [PerkListed(match: PerkCatalog(perks: [perk]).match("Increase max game speed by +1.09"))]
        watch.speedTries = SpeedPerk.triesAtMost
        #expect(watch.has(SpeedPerk.index))
        watch.newBattle()
        #expect(!watch.has(SpeedPerk.index) && watch.speedTries == 0)
    }
}

/// --keep-speed: the speed a battle is found at.
@Suite struct FoundSpeedTests {
    // 2026-12-11: a capture started into a battle at x6.0 (it had the perk) set it to x5.0.
    @Test func aBattleFoundFasterThanX5HasThePerkAndKeepsItsSpeed() {
        let kept = FoundSpeed.kept(6)
        #expect(kept?.run == 6)
        // The next battle has no perk yet: it starts at the fastest without it.
        #expect(kept?.laterBattles == SpeedPerk.topWithout)
    }

    @Test func aBattleFoundAtX5OrSlowerGoesOnSo() {
        for speed in [5, 4.5, 2, 1] {
            let kept = FoundSpeed.kept(speed)
            #expect(kept?.run == speed && kept?.laterBattles == nil)
        }
    }

    @Test func aGameFoundPausedSaysNothingOfItsSpeed() {
        #expect(FoundSpeed.kept(0) == nil)
    }
}

/// Waves let by unfilmed: those there is no time for faster than x5.0, and one for a perk's list.
@Suite struct WavePassTests {
    private func due(_ speed: Double = 6, overran: Bool = false, films: Int = 0, waits: Bool = false, passed: Int? = nil, tile: Int?, wave: Int? = 2000) -> Bool {
        WavePass.due(speed: speed, overran: overran, filmsSinceDuties: films, listWaits: waits, passed: passed, tile: tile, wave: wave)
    }

    /// The waves filmed of `count` from 2001, as the run loop has it, where each cycle does or does
    /// not run into the next wave, and leaves no second over but in a wave passed over.
    private func filmed(_ count: Int, overruns: Bool) -> [Int] {
        var wave = 2000, passed: Int? = nil, overran = false, films = 0
        var filmed: [Int] = []
        for tile in 2001...2000 + count {
            if due(overran: overran, films: films, passed: passed, tile: tile, wave: wave) {
                (passed, films) = (tile, 0)
            } else {
                filmed.append(tile)
                (wave, passed, overran, films) = (tile, nil, overruns, films + 1)
            }
        }
        return filmed
    }

    @Test func fasterThanFiveAWaveTheCycleRanIntoIsPassedOver() {
        #expect(due(overran: true, tile: 2001))
        #expect(!due(overran: false, tile: 2001))
        // Were it every cycle, it is every other wave, and no more.
        #expect(filmed(6, overruns: true) == [2001, 2003, 2005])
    }

    @Test func fasterThanFiveOneInFiveIsWhereNoTimeIsLeftOver() {
        #expect(!due(films: WavePass.filmsAtMost - 1, tile: 2001))
        #expect(due(films: WavePass.filmsAtMost, tile: 2001))
        #expect(filmed(10, overruns: false) == [2001, 2002, 2003, 2004, 2006, 2007, 2008, 2009])
    }

    @Test func atFiveOrLessNoneIsButForAPerksListThatWaits() {
        for speed in [1, 4.5, 5] {
            #expect(!due(speed, overran: true, films: 9, tile: 2001))
            #expect(due(speed, waits: true, tile: 2001))
            // One wave and no more: the next is filmed whatever waits.
            #expect(!due(speed, waits: true, passed: 2001, tile: 2002))
        }
        #expect(due(5.5, overran: true, tile: 2001))
    }

    @Test func aWaveTheSkipCardJumpedToIsPassedOverToo() {
        #expect(due(overran: true, tile: 2003))
        #expect(due(overran: true, tile: 2000 + WavePass.reach))
    }

    /// A tile misread, or another battle: the modal's title is asked, as it is for every wave filmed.
    @Test func aTileThatCannotBeTheNextWaveIsNotTakenAtItsWord() {
        for tile in [1, 200, 1999, 2000, 2006, 2801, 20001] { #expect(!due(overran: true, films: 9, waits: true, tile: tile)) }
        #expect(!due(overran: true, tile: nil))
        #expect(!due(overran: true, tile: 2001, wave: nil))
    }

    @Test func theSpeedIsTheOneTheGameGoesAt() {
        #expect(WavePass.speed(asked: 6, seen: 6) == 6)
        // --speed 6 in a battle without the perk: the game goes at x5.0, and its waves are all filmed.
        #expect(WavePass.speed(asked: 6, seen: 5) == 5)
        // Not yet read, or last read in a pause.
        #expect(WavePass.speed(asked: 6, seen: nil) == 6 && WavePass.speed(asked: 6, seen: 0) == 6)
        // Set by hand past what the run asks for: the next pause of the tool's puts it back.
        #expect(WavePass.speed(asked: 5, seen: 6) == 5)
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
