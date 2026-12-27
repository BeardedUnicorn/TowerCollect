// Second Wind and Demon Mode: their counts followed, the rises recorded, Demon Mode's button
// found and told enabled from disabled, and when it is tapped. None of it needs the game; the
// last suite reads kept pictures when TOWER_FIXTURES_ROOT names them.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func sighting(_ secondWind: Int?, _ demonMode: Int?, wave: Int) -> CountsSighting {
    CountsSighting(secondWind: secondWind, demonMode: demonMode, tier: 14, wave: wave)
}

/// A screen of a scripted game, by its words: each its text and its middle (across, and up from the bottom).
private func demonTestLook(_ given: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: context.makeImage()!,
                words: given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) })
}

@Suite struct CountsWatchTests {
    @Test func aRiseIsSeenWithTheWaveOfTheReadingBefore() {
        var watch = CountsWatch()
        #expect(watch.saw("Second Wind", count: 0, wave: 11) == nil)
        #expect(watch.saw("Second Wind", count: 0, wave: 12) == nil)
        #expect(watch.saw("Second Wind", count: 1, wave: 13) == CountRise(name: "Second Wind", count: 1, wave: 13, since: 12))
        #expect(watch.saw("Second Wind", count: 1, wave: 14) == nil)
        // Recharged (its lab): a second time, further on.
        #expect(watch.saw("Second Wind", count: 2, wave: 900) == CountRise(name: "Second Wind", count: 2, wave: 900, since: 14))
    }

    @Test func aCountAlreadyThereAtTheFirstReadingFiredBeforeTheToolWasWatching() {
        var watch = CountsWatch()
        #expect(watch.saw("Second Wind", count: 1, wave: 752) == CountRise(name: "Second Wind", count: 1, wave: 752, since: nil, beforeWatching: true))
        #expect(watch.saw("Demon Mode", count: 0, wave: 752) == nil)
    }

    @Test func aMisreadLowerCountMakesNoRiseWhenItComesBack() {
        var watch = CountsWatch()
        _ = watch.saw("Second Wind", count: 1, wave: 30)
        #expect(watch.saw("Second Wind", count: 0, wave: 31) == nil)
        #expect(watch.saw("Second Wind", count: 1, wave: 32) == nil)
        // Lower three readings running: the higher was the misread, and is put right without a rise.
        _ = watch.saw("Second Wind", count: 0, wave: 33)
        _ = watch.saw("Second Wind", count: 0, wave: 34)
        _ = watch.saw("Second Wind", count: 0, wave: 35)
        #expect(watch.count("Second Wind") == 0)
    }

    @Test func ordinalsAreWrittenAsSaid() {
        #expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 101].map(ordinal) == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "101st"])
    }
}

@Suite struct DemonWatchTests {
    @Test func aSecondWindSpentBeforeWatchingIsActedOnOnceDemonModeIsReadAtNought() {
        var watch = DemonWatch()
        // The first reading missed the Demon Mode row: Second Wind is already 1.
        _ = watch.saw(sighting(1, nil, wave: 400))
        #expect(watch.due == nil)
        // Demon Mode read at last, at 0: it is still there to use.
        _ = watch.saw(sighting(1, 0, wave: 401))
        #expect(watch.due?.secondWind == 1 && watch.armed)
    }

    @Test func aSecondWindTakenBackAsAMisreadLeavesDemonModeNotDue() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 299))
        _ = watch.saw(sighting(1, 0, wave: 300))
        #expect(watch.due != nil)
        // Three readings say 0: the 1 was the misread.
        for wave in 301...303 { _ = watch.saw(sighting(0, 0, wave: wave)) }
        #expect(watch.due == nil && !watch.armed)
        // The real one, later, makes it due as ever.
        _ = watch.saw(sighting(1, 0, wave: 900))
        #expect(watch.due?.wave == 900)
    }


    private let at = Date(timeIntervalSince1970: 1_000_000)
    private func bar(_ current: String, _ max: String) -> HealthRead { HealthRead(current: current, max: max, reader: "glyph", corroborated: false) }
    /// A watch with Second Wind just seen.
    private func armed() -> DemonWatch {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        return watch
    }

    // Second Wind leaves the tower at half its health behind a shield: Demon Mode waits for the
    // first reading under half once the shield is gone.
    @Test func aSecondWindSeenArmsTheWatch() {
        var watch = DemonWatch()
        #expect(watch.saw(sighting(0, 0, wave: 20)).isEmpty)
        #expect(!watch.armed)
        let rises = watch.saw(sighting(1, 0, wave: 21))
        #expect(rises.map(\.name) == ["Second Wind"])
        #expect(watch.due?.why == "second wind seen" && watch.due?.secondWind == 1)
        #expect(watch.armed)
        watch.tapped(after: .disabled)
        #expect(watch.due == nil && !watch.armed)
    }

    @Test func itIsTappedOnlyWithTheTowerUnderHalfItsHealth() {
        var watch = armed()
        #expect(watch.look(button: .enabled, health: bar("6.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("5.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        // Overheal is above max, not under half.
        #expect(watch.look(button: .enabled, health: bar("434.98B", "29.95B"), knownMax: "29.95B", healthReadable: true, at: at) == .hold)
        // Exactly half, cut to two decimals, is not under half (Second Wind leaves half of 3.0549B).
        #expect(watch.look(button: .enabled, health: bar("1.52B", "3.05B"), knownMax: "3.05B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("1.52B", "3.05B"), knownMax: "3.05B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("4.90B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 49% (4.90B / 10.00B)"))
    }

    @Test func aDipWithAnotherMaxThanTheAgreedOneIsTakenOnASecondReading() {
        var watch = armed()
        // One reading: a misread max, or a max just raised. Held.
        #expect(watch.look(button: .enabled, health: bar("4.00B", "12.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        // The same max again, still under half: believed.
        #expect(watch.look(button: .enabled, health: bar("4.10B", "12.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 34% (4.10B / 12.00B)"))
        // With no agreed max yet, the same.
        var fresh = armed()
        #expect(fresh.look(button: .enabled, health: bar("1.00B", "3.00B"), knownMax: nil, healthReadable: true, at: at) == .hold)
        #expect(fresh.look(button: .enabled, health: bar("1.00B", "3.00B"), knownMax: nil, healthReadable: true, at: at) == .tap("health 33% (1.00B / 3.00B)"))
    }

    @Test func aDisabledButtonIsWaitedForWhateverTheHealth() {
        var watch = armed()
        #expect(watch.look(button: .disabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .waiting)
        // Said once.
        #expect(watch.look(button: .disabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 10% (1.00B / 10.00B)"))
    }

    @Test func noButtonForThreeSecondsGivesThatSecondWindUp() {
        var watch = armed()
        #expect(watch.look(button: nil, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(2.9)) == .hold)
        #expect(watch.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(3)) == .gaveUp)
        #expect(watch.due == nil && !watch.armed)
        // A button seen in between starts the three seconds again.
        var back = armed()
        _ = back.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at)
        _ = back.look(button: .enabled, health: bar("9.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(2))
        #expect(back.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(4)) == .hold)
    }

    /// Second Wind seen at `wave`, with these boss waves read off WAVE INFO.
    private func armedAt(_ wave: Int, bosses: [Int]) -> DemonWatch {
        var watch = DemonWatch()
        for boss in bosses { watch.sawBoss(wave: boss) }
        _ = watch.saw(sighting(0, 0, wave: wave - 1))
        _ = watch.saw(sighting(1, 0, wave: wave))
        return watch
    }

    // T14 (2026-12-11): bosses at 9, 18 ... 54; the W54 boss took the whole 42B buffer and Second
    // Wind fired, seen at W55. The W63 boss is met by tapping as W62 begins, health full.
    @Test func withBossesEveryNineWavesItIsTappedTheWaveBeforeTheNextBoss() {
        var watch = armedAt(55, bosses: [9, 18, 27, 36, 45, 54])
        #expect(watch.nextBossWave(after: 55) == 63)
        let full = bar("42.38B", "6.95B")
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 56) == .hold)
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 61) == .hold)
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 62) == .tap("boss due at wave 63"))
        // Whichever comes first: a dip under half before then still taps.
        var early = armedAt(55, bosses: [36, 45, 54])
        #expect(early.look(button: .enabled, health: bar("2.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 57) == .tap("health 28% (2.00B / 7.00B)"))
        // A disabled button is still waited for.
        var disabled = armedAt(55, bosses: [36, 45, 54])
        #expect(disabled.look(button: .disabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 62) == .waiting)
    }

    // Second Wind seen on the boss wave itself, or the wave after, meets the boss after that; a
    // boss wave the panel was not read for is stepped over.
    @Test func theNextBossIsTheOneAfterTheSecondWind() {
        #expect(armedAt(63, bosses: [36, 45, 54, 63]).nextBossWave(after: 63) == 72)
        #expect(armedAt(64, bosses: [36, 45, 54]).nextBossWave(after: 64) == 72)
        var missed = armedAt(64, bosses: [36, 45, 54])
        #expect(missed.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 64) == .hold)
        #expect(missed.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 71) == .tap("boss due at wave 72"))
    }

    // The Rush run of 2026-12-11: Wave Skip jumped the W63 boss, so the boss waves seen were 54,
    // 72 and 81 when Second Wind fired at W81 (seen at W82). Two steps of 9 count as one gap.
    @Test func aBossWaveSkippedByWaveSkipStillLeavesTheSpacing() {
        var watch = armedAt(82, bosses: [9, 18, 27, 36, 45, 54, 72, 81])
        #expect(watch.nextBossWave(after: 82) == 90)
        #expect(watch.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 89) == .tap("boss due at wave 90"))
        // A gap that is no step of 9 still sets nothing.
        #expect(armedAt(82, bosses: [54, 72, 80]).nextBossWave(after: 82) == nil)
    }

    @Test func otherSpacingsTournamentsAndTooFewBossesKeepTheHealthRule() {
        let full = bar("40.00B", "7.00B")
        // Bosses every 10 waves (below Tier 14).
        var ten = armedAt(55, bosses: [30, 40, 50])
        #expect(ten.nextBossWave(after: 55) == nil)
        #expect(ten.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at, wave: 59) == .hold)
        // A tournament.
        var tournament = armedAt(55, bosses: [36, 45, 54])
        #expect(tournament.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at, wave: 62, tournament: true) == .hold)
        // Two boss waves are not enough, nor three with one misread among them.
        #expect(armedAt(55, bosses: [45, 54]).nextBossWave(after: 55) == nil)
        #expect(armedAt(55, bosses: [36, 45, 50]).nextBossWave(after: 55) == nil)
        // No wave known.
        var noWave = armedAt(55, bosses: [36, 45, 54])
        #expect(noWave.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at) == .hold)
    }

    // MARK: The spacing of the tier

    /// Tier 15 (bosses at 8, 16, 24 in the five battles of 2026-12-23 and 24), Second Wind seen at wave 29.
    private func onTier15() -> DemonWatch {
        var watch = armedAt(29, bosses: [8, 16, 24])
        watch.bossesEvery = 8
        return watch
    }

    @Test func onTier15TheBossEightWavesOnIsMetAhead() {
        var watch = onTier15()
        #expect(watch.nextBossWave(after: 29) == 32)
        let full = bar("40.00B", "16.00B")
        #expect(watch.look(button: .enabled, health: full, knownMax: "16.00B", healthReadable: true, at: at, wave: 30) == .hold)
        #expect(watch.look(button: .enabled, health: full, knownMax: "16.00B", healthReadable: true, at: at, wave: 31) == .tap("boss due at wave 32"))
        // Tiers 16, 17, 18 and up.
        for (every, bosses, next) in [(7, [14, 21, 28], 35), (6, [12, 18, 24], 30), (5, [15, 20, 25], 30)] {
            var other = armedAt(29, bosses: bosses)
            other.bossesEvery = every
            #expect(other.nextBossWave(after: 29) == next)
        }
        // A tournament keeps the health rule alone.
        var tournament = onTier15()
        #expect(tournament.look(button: .enabled, health: full, knownMax: "16.00B", healthReadable: true, at: at, wave: 31, tournament: true) == .hold)
    }

    // On Tier 15 the Basics end the tower too (2026-12-23, wave 29: 15.74B held, a hit of 49.8B): the
    // boss ahead does not make one hit wait, as it does on Tier 14.
    @Test func onTier15OneHitStillDecidesWithABossAhead() {
        var watch = onTier15()
        watch.sawAttack(AttackSighting(wave: 29, attack: 47.4e9))
        #expect(watch.look(button: .enabled, health: bar("15.74B", "15.74B"), knownMax: "15.74B", healthReadable: true, at: at, wave: 29)
            == .tap("one hit would end it (15.74B / 15.74B, a hit at wave 29 is 4.98e+10)"))
    }

    @Test func onTier15ALiveBossThatWouldEndTheTowerIsNotLeftToSecondWind() {
        for (every, tapped) in [(8, true), (9, false), (10, false)] {
            var watch = DemonWatch()
            watch.bossesEvery = every
            watch.defense = 0.691
            for boss in [8, 16, 24] { watch.sawBoss(wave: boss) }
            watch.sawAttack(AttackSighting(wave: 8, attack: 10e9))
            _ = bossFrame(&watch, "39.15B", "16.00B", boss: true, wave: 8)
            watch.sawAttack(AttackSighting(wave: 24, attack: 90.90e9))
            #expect((bossFrame(&watch, "24.30B", "16.00B", boss: true, wave: 24) != .hold) == tapped)
        }
    }

    // Bosses every ten waves: none is met ahead, whatever was seen (10, 20 and 30 are steps of five too),
    // and one before Second Wind is left to it though the waves read so far would pass for nines.
    @Test func whereTheTableSaysTenNoBossIsMetAhead() {
        var watch = armedAt(35, bosses: [10, 20, 30])
        watch.bossesEvery = 10
        #expect(watch.nextBossWave(after: 35) == nil)
        var one = DemonWatch()
        one.bossesEvery = 10
        one.sawBoss(wave: 90)
        #expect(one.bossesOffTheSpacing)
    }

    @Test func theSpacingComesFromTheTableByTheTier() throws {
        let table = try parseBattleConditions(Data(#"{"conditions":["More Bosses"],"bossSpacing":[0,10,10,9]}"#.utf8))
        #expect(table.bossesEvery(tier: 2) == 10 && table.bossesEvery(tier: 3) == 9)
        #expect(table.bossesEvery(tier: 0) == nil && table.bossesEvery(tier: 4) == nil)
        // A file written before 2026-12-26 has none, and is read as before.
        let old = try parseBattleConditions(Data(#"{"conditions":["More Bosses"]}"#.utf8))
        #expect(old.names == ["More Bosses"] && old.bossesEvery(tier: 15) == nil)
        #expect(DemonWatch().bossesEvery == 9)
    }

    // MARK: The Energy Shield

    // 2026-12-24, Tier 15: tapped at wave 33 with 32.15B held, a hit of 66.4B and a charge ready.
    @Test func aHitTheEnergyShieldWouldTakeDoesNotSpendDemonMode() {
        var watch = onTier15()
        watch.sawAttack(AttackSighting(wave: 29, attack: 63.2e9))
        func look(_ current: String, _ shield: ShieldState?, wave: Int = 29, tournament: Bool = false) -> DemonStep {
            watch.look(button: .enabled, health: bar(current, "16.26B"), knownMax: "16.26B", healthReadable: true, at: at, wave: wave, tournament: tournament, shield: shield)
        }
        #expect(look("32.15B", .ready) == .hold && watch.heldForShield)
        // Spent, or not to be seen: tapped at that frame.
        for shield in [.recharging, nil] as [ShieldState?] {
            if case .tap = look("32.15B", shield) {} else { Issue.record("not tapped") }
            #expect(!watch.heldForShield)
        }
        // Under half its health, and at the wave before a boss, it is tapped all the same.
        #expect(look("3.00B", .ready) == .tap("health 18% (3.00B / 16.26B)"))
        #expect(look("32.15B", .ready, wave: 31) == .tap("boss due at wave 32"))
    }

    @Test func aBossWhoseHitTheEnergyShieldWouldTakeIsWaitedForButNotInATournament() {
        for tournament in [false, true] {
            var watch = DemonWatch()
            watch.defense = 0.691
            watch.sawAttack(AttackSighting(wave: 45, attack: 60.40e9))
            _ = bossFrame(&watch, "39.15B", "6.95B", boss: true, wave: 45)
            watch.sawAttack(AttackSighting(wave: 54, attack: 90.90e9))
            let threat = watch.noteBoss(alive: { true }, bar("24.30B", "6.95B"), knownMax: "6.95B")
            #expect(threat)
            let ready = watch.look(button: .enabled, health: bar("24.30B", "6.95B"), knownMax: "6.95B", healthReadable: true, at: at, wave: 54, tournament: tournament, shield: .ready)
            #expect((ready == .hold) == !tournament && watch.heldForShield == !tournament)
            let spent = watch.look(button: .enabled, health: bar("24.30B", "6.95B"), knownMax: "6.95B", healthReadable: true, at: at, wave: 54, tournament: tournament, shield: .recharging)
            #expect(spent != .hold)
        }
    }

    @Test func aNewBattleForgetsTheBossWaves() {
        var watch = armedAt(55, bosses: [36, 45, 54])
        watch.newBattle()
        #expect(watch.bossWaves.isEmpty)
        #expect(watch.nextBossWave(after: 0) == nil)
    }

    // MARK: A tournament's guard

    /// The bar as home gives it to the watch: noted, then looked at, with the max agreed on.
    private func frame(_ watch: inout DemonWatch, _ current: String, _ max: String, button: DemonButtonState?, wave: Int, after seconds: Double = 0, tournament: Bool = true) -> DemonStep {
        let now = at.addingTimeInterval(seconds)
        _ = watch.noteHealth(bar(current, max), knownMax: max, tournament: tournament, wave: wave, at: now)
        return watch.look(button: button, health: bar(current, max), knownMax: max, healthReadable: true, at: now, wave: wave, tournament: tournament)
    }

    /// A tournament's watch whose tower has had overheal and lost it.
    private func guarded() -> DemonWatch {
        var watch = DemonWatch()
        _ = watch.noteHealth(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: true, wave: 400, at: at)
        _ = watch.noteHealth(bar("40.36B", "40.36B"), knownMax: "40.36B", tournament: true, wave: 850, at: at)
        return watch
    }

    @Test func theGuardBeginsOnceOverhealHasComeAndGoneAndStaysWhenItComesBack() {
        var watch = DemonWatch()
        // Every battle's first waves are without overheal.
        #expect(!watch.noteHealth(bar("6.67B", "6.67B"), knownMax: "6.67B", tournament: true, wave: 1, at: at).guardBegan)
        #expect(!watch.noteHealth(bar("30.00B", "6.67B"), knownMax: "6.67B", tournament: true, wave: 10, at: at).guardBegan)
        #expect(!watch.guarding)
        #expect(watch.noteHealth(bar("9.31B", "9.31B"), knownMax: "9.31B", tournament: true, wave: 660, at: at).guardBegan)
        #expect(watch.guarding)
        // 2026-12-08: twice its most again at wave 701, and dead at 702. It began once.
        #expect(!watch.noteHealth(bar("20.88B", "9.97B"), knownMax: "9.97B", tournament: true, wave: 701, at: at).guardBegan)
        #expect(watch.guarding)
        watch.newBattle()
        #expect(!watch.guarding)
    }

    @Test func noGuardBeginsOutsideATournamentNorWithoutTheCardNorOnAMaxReadOnce() {
        var farm = DemonWatch()
        _ = farm.noteHealth(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: false, wave: 400, at: at)
        #expect(!farm.noteHealth(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: false, wave: 401, at: at).guardBegan)
        var without = DemonWatch()
        without.cards = (true, false)
        _ = without.noteHealth(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: true, wave: 400, at: at)
        _ = without.noteHealth(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: true, wave: 401, at: at)
        #expect(!without.guarding)
        var misread = DemonWatch()
        _ = misread.noteHealth(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: true, wave: 400, at: at)
        #expect(!misread.noteHealth(bar("90.00B", "300.00B"), knownMax: "30.00B", tournament: true, wave: 401, at: at).guardBegan)
    }

    // 2026-12-15: no overheal from wave 850, the sprint's last wave 980, and a Basic's hit 16.44B of
    // 43.70B. Second Wind's count was read by no film made in time.
    @Test func atTheSprintsEndAFallUnderHalfIsAnsweredWithNoSecondWindCounted() {
        var watch = guarded()
        // Through the sprint the button is disabled, however low the health, and nothing is said of it.
        #expect(frame(&watch, "10.78B", "40.57B", button: .disabled, wave: 970) == .hold)
        #expect(frame(&watch, "43.69B", "43.69B", button: .disabled, wave: 980) == .hold)
        #expect(frame(&watch, "43.70B", "43.70B", button: .enabled, wave: 981) == .hold)
        #expect(frame(&watch, "27.26B", "43.70B", button: .enabled, wave: 981) == .hold)
        #expect(frame(&watch, "10.82B", "43.70B", button: .enabled, wave: 981) == .tap("health 24% (10.82B / 43.70B)"))
        watch.tapped(after: nil)
        #expect(!watch.guarding && !watch.armed)
    }

    // The part was 80% in a tournament for one run, 2026-12-16 15:09.
    @Test func inATournamentAsElsewhereItIsTappedUnderHalf() {
        for tournament in [true, false] {
            var watch = armed()
            #expect(watch.look(button: .enabled, health: bar("7.90B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at, tournament: tournament) == .hold)
            #expect(watch.look(button: .enabled, health: bar("4.90B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at, tournament: tournament) == .tap("health 49% (4.90B / 10.00B)"))
        }
    }

    // 2026-12-16 15:19:38, as health.csv has it, with the button taken as enabled from Second Wind on. At
    // 80% the tap came with Second Wind, and the game was never slowed.
    @Test func secondWindsHalfIsNotTappedAtAndTheGameWaitsAtX1ForTheNextFallUnderIt() {
        var watch = guarded()
        for health in ["35.08B", "31.06B", "23.21B", "19.21B", "15.12B"] { #expect(frame(&watch, health, "42.38B", button: .disabled, wave: 920) == .hold) }
        #expect(!watch.wantsSlow)
        #expect(frame(&watch, "21.19B", "42.38B", button: .enabled, wave: 920, after: 0.02) == .hold)
        #expect(watch.armed && watch.wantsSlow)
        #expect(frame(&watch, "42.38B", "42.38B", button: .enabled, wave: 920, after: 0.4) == .hold)
        #expect(frame(&watch, "30.00B", "42.38B", button: .enabled, wave: 920, after: 5) == .hold)
        #expect(frame(&watch, "20.10B", "42.38B", button: .enabled, wave: 920, after: 5.1) == .tap("health 47% (20.10B / 42.38B)"))
    }

    @Test func aGuardWithNoButtonIsHeldHalfAMinuteAndThenGivenUp() {
        var watch = guarded()
        for second in 0..<30 { #expect(frame(&watch, "43.70B", "43.70B", button: nil, wave: 981, after: Double(second)) == .hold) }
        #expect(frame(&watch, "43.70B", "43.70B", button: nil, wave: 981, after: 30) == .gaveUp)
        #expect(!watch.guarding)
        // Given up for the battle: the next reading of the bar has no overheal either, and does not begin it again.
        #expect(frame(&watch, "43.70B", "43.70B", button: nil, wave: 982, after: 31) == .hold)
        #expect(!watch.guarding)
        // Second Wind seen later is answered all the same; and the next battle has its own guard.
        _ = watch.saw(CountsSighting(secondWind: 0, demonMode: 0, tier: 5, wave: 983))
        _ = watch.saw(CountsSighting(secondWind: 1, demonMode: 0, tier: 5, wave: 985))
        #expect(watch.armed)
        watch.newBattle()
        _ = frame(&watch, "90.00B", "30.00B", button: .enabled, wave: 400)
        _ = frame(&watch, "30.00B", "30.00B", button: .enabled, wave: 850)
        #expect(watch.guarding)
        // Seen meanwhile, the half minute starts again.
        var seen = guarded()
        for second in 0..<29 { _ = frame(&seen, "43.70B", "43.70B", button: nil, wave: 981, after: Double(second)) }
        _ = frame(&seen, "43.70B", "43.70B", button: .enabled, wave: 981, after: 29)
        for second in 30..<40 { #expect(frame(&seen, "43.70B", "43.70B", button: nil, wave: 981, after: Double(second)) == .hold) }
    }

    // MARK: Second Wind on the bar

    // 2026-12-11 22:46:43, 2026-12-13 21:30:20 and 2026-12-16 15:19:38, as health.csv has them.
    @Test func aRiseFromUnderHalfToExactlyHalfIsSecondWind() {
        for (low, half, max) in [("39.83M", "8.11B", "16.22B"), ("128.46M", "20.84B", "41.68B"), ("15.12B", "21.19B", "42.38B"), ("1", "5", "10")] {
            var watch = DemonWatch()
            #expect(!watch.noteHealth(bar(low, max), knownMax: max, tournament: false, wave: 790, at: at).secondWind)
            #expect(watch.noteHealth(bar(half, max), knownMax: max, tournament: false, wave: 790, at: at.addingTimeInterval(0.1)).secondWind)
            #expect(watch.armed && watch.wantsSlow)
        }
    }

    // 2026-12-11: healed from 2.83B and from 610.97M straight to its most. And a slow way back through half.
    @Test func aTowerHealedToAnotherLevelIsNotSecondWind() {
        for (after, seconds) in [("19.31B", 0.1), ("9.80B", 0.1), ("9.50B", 0.1), ("9.65B", 4.0)] {
            var watch = DemonWatch()
            _ = watch.noteHealth(bar("610.97M", "19.31B"), knownMax: "19.31B", tournament: false, wave: 870, at: at)
            #expect(!watch.noteHealth(bar(after, "19.31B"), knownMax: "19.31B", tournament: false, wave: 870, at: at.addingTimeInterval(seconds)).secondWind)
            #expect(!watch.armed)
        }
    }

    /// A watch that saw Second Wind on the bar at wave 790.
    private func onBar() -> DemonWatch {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 780))
        _ = watch.noteHealth(bar("39.83M", "16.22B"), knownMax: "16.22B", tournament: false, wave: 790, at: at)
        _ = watch.noteHealth(bar("8.11B", "16.22B"), knownMax: "16.22B", tournament: false, wave: 790, at: at.addingTimeInterval(0.1))
        return watch
    }

    @Test func theFilmsCountOfASecondWindSeenOnTheBarIsTheSameOne() {
        var watch = onBar()
        // A film made before it, read after it: not taken back.
        _ = watch.saw(sighting(0, 0, wave: 790))
        #expect(watch.armed)
        watch.tapped(after: nil)
        // The count is recorded as ever, and makes nothing due again.
        #expect(watch.saw(sighting(1, 1, wave: 791)).map(\.name) == ["Demon Mode", "Second Wind"])
        #expect(watch.due == nil && !watch.armed)
    }

    @Test func aSecondWindOnTheBarThatThreeLaterFilmsDoNotCountIsTakenBack() {
        var watch = onBar()
        for wave in 791...792 { _ = watch.saw(sighting(0, 0, wave: wave)) }
        #expect(watch.armed)
        _ = watch.saw(sighting(0, 0, wave: 793))
        #expect(!watch.armed && !watch.wantsSlow)
    }

    @Test func aSecondWindWithDemonModeSpentDoesNotSlowTheGame() {
        var watch = guarded()
        _ = watch.saw(sighting(0, 0, wave: 840))
        _ = frame(&watch, "20.00B", "43.70B", button: .enabled, wave: 981)
        watch.tapped(after: nil)
        _ = watch.saw(sighting(1, 1, wave: 982))
        #expect(!watch.wantsSlow)
    }

    // MARK: A tower one hit ends

    // The Tier 7 battles of 2026-12-15: a most of 10, and a Basic's hit of 2.55B.
    @Test func aTowerOneHitWouldEndIsTappedForAsSoonAsSecondWindIsSeen() {
        var watch = armed()
        watch.sawAttack(AttackSighting(wave: 1595, attack: 2.55e9))
        #expect(watch.look(button: .enabled, health: bar("127", "10"), knownMax: "10", healthReadable: true, at: at, wave: 1596) == .tap("one hit would end it (127 / 10, a hit at wave 1595 is 2.68e+09)"))
        // Not before Second Wind.
        var before = DemonWatch()
        before.sawAttack(AttackSighting(wave: 1595, attack: 2.55e9))
        #expect(before.look(button: .enabled, health: bar("127", "10"), knownMax: "10", healthReadable: true, at: at, wave: 1596) == .hold)
        // 2026-12-09, Tier 7: 46.01B against 9.14B. The half is waited for, overheal or not.
        for health in [bar("46.01B", "46.01B"), bar("60.00B", "5.00B")] {
            var strong = armed()
            strong.sawAttack(AttackSighting(wave: 1889, attack: 9.14e9))
            #expect(strong.look(button: .enabled, health: health, knownMax: health.max, healthReadable: true, at: at, wave: 1889) == .hold)
        }
    }

    // WAVE INFO's attack is before the tower's defenses: on Tier 14 it is always more than the tower
    // holds, and those towers stood for many waves. The boss rule is theirs.
    @Test func whereBossesComeEveryNineWavesOneHitDoesNotDecide() {
        var watch = armedAt(55, bosses: [36, 45, 54])
        watch.sawAttack(AttackSighting(wave: 55, attack: 95.72e9))
        #expect(watch.look(button: .enabled, health: bar("12.75B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 56) == .hold)
        #expect(watch.look(button: .enabled, health: bar("12.75B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 62) == .tap("boss due at wave 63"))
    }

    // MARK: A boss one hit of which ends the tower

    /// A frame at home of a battle with no Second Wind: what the watch makes of a boss, then of the button.
    private func bossFrame(_ watch: inout DemonWatch, _ current: String, _ max: String, boss: Bool, wave: Int = 54) -> DemonStep {
        _ = watch.noteBoss(alive: { boss }, bar(current, max), knownMax: max)
        return watch.look(button: .enabled, health: bar(current, max), knownMax: max, healthReadable: true, at: at, wave: wave)
    }

    // 2026-12-11, Tier 14: the attack at wave 45 is 60.40B, and one hit took 39.15B to 19.74B, with a
    // Defense % of 69.10. The boss of wave 54 (90.9B) took what the tower held, and Second Wind.
    @Test func aHitIsTheAttackLessTheDefense() throws {
        var watch = DemonWatch()
        #expect(watch.hit == nil)
        watch.sawAttack(AttackSighting(wave: 45, attack: 60.40e9))
        watch.defense = 0.691
        let hit = try #require(watch.hit)
        #expect(hit >= 39.15e9 - 19.74e9 && hit < 1.05 * (39.15e9 - 19.74e9))
        // Not known, all of it.
        watch.defense = nil
        #expect(try #require(watch.hit) > 60e9)
    }

    @Test func aLiveBossThatWouldEndTheTowerIsTappedForBeforeSecondWind() {
        var watch = DemonWatch()
        watch.defense = 0.691
        watch.sawAttack(AttackSighting(wave: 45, attack: 60.40e9))
        #expect(bossFrame(&watch, "39.15B", "6.95B", boss: true, wave: 45) == .hold)
        #expect(watch.bossOutlasted)
        watch.sawAttack(AttackSighting(wave: 54, attack: 90.90e9))
        // No boss alive, or more held than its hit: nothing.
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: false) == .hold)
        #expect(bossFrame(&watch, "42.00B", "6.95B", boss: true) == .hold)
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: true) == .tap("a boss is alive, and one hit of it would end the tower (24.30B / 6.95B, a hit at wave 54 is 2.95e+10)"))
        // A disabled button, or none, is waited for; the preset without the card is let be.
        #expect(watch.look(button: .disabled, health: bar("24.30B", "6.95B"), knownMax: "6.95B", healthReadable: true, at: at, wave: 54) == .hold)
        watch.cards = (true, false)
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: true) == .hold)
    }

    // Tier 12, 2026-12-24 (out/2026-12-24T13-33-14): bosses every 10 waves; tapped at wave 590 with
    // 84.55B held against a hit of 251B, 120 waves before Second Wind, which then had nothing after it.
    @Test func whereBossesComeEveryTenWavesABossBeforeSecondWindIsLeftToSecondWind() {
        var watch = DemonWatch()
        watch.defense = 0.691
        for boss in [570, 580, 590] { watch.sawBoss(wave: boss) }
        watch.sawAttack(AttackSighting(wave: 580, attack: 100e9))
        let first = bossFrame(&watch, "84.55B", "67.06B", boss: true, wave: 580)
        #expect(first == .hold && watch.bossOutlasted)
        watch.sawAttack(AttackSighting(wave: 590, attack: 773e9))
        let threat = watch.noteBoss(alive: { true }, bar("84.55B", "67.06B"), knownMax: "67.06B")
        #expect(threat)
        let held = watch.look(button: .enabled, health: bar("84.55B", "67.06B"), knownMax: "67.06B", healthReadable: true, at: at, wave: 590)
        #expect(held == .hold)
        // A tournament keeps the tap, and so does a battle once Second Wind has fired.
        let inTournament = watch.look(button: .enabled, health: bar("84.55B", "67.06B"), knownMax: "67.06B", healthReadable: true, at: at, wave: 590, tournament: true)
        #expect(inTournament == .tap("a boss is alive, and one hit of it would end the tower (84.55B / 67.06B, a hit at wave 590 is 2.51e+11)"))
        _ = watch.saw(sighting(0, 0, wave: 709))
        _ = watch.saw(sighting(1, 0, wave: 710))
        let after = watch.noteBoss(alive: { true }, bar("33.53B", "67.06B"), knownMax: "67.06B")
        #expect(after)
        if case .tap = watch.look(button: .enabled, health: bar("33.53B", "67.06B"), knownMax: "67.06B", healthReadable: true, at: at, wave: 710) {} else { Issue.record("not tapped after Second Wind") }
        // Bosses every nine waves (Tier 14): tapped before Second Wind, as since 2026-12-16.
        var high = DemonWatch()
        high.defense = 0.691
        for boss in [36, 45, 54] { high.sawBoss(wave: boss) }
        high.sawAttack(AttackSighting(wave: 45, attack: 60.40e9))
        _ = bossFrame(&high, "39.15B", "6.95B", boss: true, wave: 45)
        high.sawAttack(AttackSighting(wave: 54, attack: 90.90e9))
        if case .tap = bossFrame(&high, "24.30B", "6.95B", boss: true) {} else { Issue.record("not tapped on Tier 14") }
    }

    // The battles of 2026-12-15: a most of 2 at wave 10, a boss's hit 3.56K, no Defense %. They went on
    // for some 1,500 waves, and Demon Mode spent at wave 10 would have been spent for nothing.
    @Test func aBattleWhoseFirstBossWouldEndTheTowerDoesNotSpendItBeforeSecondWind() {
        for defense in [nil, 0.691] as [Double?] {
            var watch = DemonWatch()
            watch.defense = defense
            watch.sawAttack(AttackSighting(wave: 10, attack: 3560))
            for wave in [10, 20, 30] { #expect(bossFrame(&watch, "3", "2", boss: true, wave: wave) == .hold) }
            // With Second Wind fired it is another matter.
            _ = watch.saw(sighting(0, 0, wave: 1471))
            _ = watch.saw(sighting(1, 0, wave: 1472))
            let threat = watch.noteBoss(alive: { true }, bar("3", "2"), knownMax: "2")
            #expect(threat)
        }
        // An earlier boss outlasted, but the Defense % not read: the hit may be three times too high.
        var unread = DemonWatch()
        unread.sawAttack(AttackSighting(wave: 9, attack: 1.0e9))
        _ = bossFrame(&unread, "5.00B", "5.00B", boss: true, wave: 9)
        unread.sawAttack(AttackSighting(wave: 36, attack: 37.48e9))
        #expect(unread.bossOutlasted)
        #expect(bossFrame(&unread, "26.58B", "6.00B", boss: true, wave: 36) == .hold)
    }

    // The Vault's Smart Demon Mode Automation turns Demon Mode on at the killing blow (LifeSaves.swift).
    // Not seen on an account: the player's has no Vault upgrade (2026-12-26).
    @Test func withSmartDemonModeAutomationOwnedNothingIsTappedWatchedOrHeldFor() {
        var watch = DemonWatch()
        watch.leftToGame = true
        watch.defense = 0.691
        watch.sawAttack(AttackSighting(wave: 45, attack: 60.40e9))
        _ = bossFrame(&watch, "39.15B", "6.95B", boss: true, wave: 45)
        watch.sawAttack(AttackSighting(wave: 54, attack: 90.90e9))
        // A boss that would end the tower, and then Second Wind with the tower under half: neither taps.
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: true) == .hold)
        _ = watch.saw(sighting(0, 0, wave: 54))
        _ = watch.saw(sighting(1, 0, wave: 55))
        #expect(!watch.armed && !watch.wantsSlow && !watch.waitingForSecondWind)
        #expect(watch.look(button: .enabled, health: bar("1.00B", "6.95B"), knownMax: "6.95B", healthReadable: true, at: at, wave: 55) == .hold)
        // Second Wind is still counted: Nuke's watch goes by it.
        #expect(watch.secondWindFired)
        // It is the account's, not the battle's.
        watch.newBattle()
        #expect(watch.leftToGame)
        // Without it the same frames tap.
        var usual = DemonWatch()
        _ = usual.saw(sighting(0, 0, wave: 54))
        _ = usual.saw(sighting(1, 0, wave: 55))
        if case .tap = usual.look(button: .enabled, health: bar("1.00B", "6.95B"), knownMax: "6.95B", healthReadable: true, at: at, wave: 55) {} else { Issue.record("not tapped without the automation") }
    }

    @Test func theOtherLifeSavesCountsRiseAsEventsAndMakeNothingDue() {
        var watch = DemonWatch()
        let first = watch.saw(CountsSighting(secondWind: 0, demonMode: 0, tier: 15, wave: 30, deathDefy: 0, shieldHits: 1, nuke: 0))
        // A count the battle's first reading already shows fired before the tool was watching.
        #expect(first.map(\.name) == ["Hits Absorbed By Energy Shield"] && first.first?.beforeWatching == true)
        let next = watch.saw(CountsSighting(secondWind: 0, demonMode: 0, tier: 15, wave: 31, deathDefy: 1, shieldHits: 2, nuke: 1))
        #expect(next.map(\.name) == ["Death Defy", "Hits Absorbed By Energy Shield", "Nuke"])
        #expect(next.allSatisfy { $0.wave == 31 && $0.since == 30 && !$0.beforeWatching })
        #expect(watch.due == nil && !watch.armed)
        #expect(countEvents["Death Defy"] == "deathDefy" && countEvents["Hits Absorbed By Energy Shield"] == "energyShieldHit" && countEvents["Nuke"] == "nuke")
        // A reading with none of the five rows is no sighting; one with any of them is.
        #expect(CountsSighting(counts: ["Waves Skipped": "12"], tier: 15, wave: 31) == nil)
        #expect(CountsSighting(counts: ["Nuke": "1", "Second Wind": "2"], tier: 15, wave: 31)
            == CountsSighting(secondWind: 2, demonMode: nil, tier: 15, wave: 31, deathDefy: nil, shieldHits: nil, nuke: 1))
    }

    @Test func aBossAfterDemonModeIsSpentIsLeftAlone() {
        var watch = DemonWatch()
        watch.defense = 0.691
        watch.sawAttack(AttackSighting(wave: 45, attack: 1e9))
        _ = bossFrame(&watch, "39.15B", "6.95B", boss: true, wave: 45)
        watch.sawAttack(AttackSighting(wave: 54, attack: 90.90e9))
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: true) != .hold)
        watch.tapped(after: nil, wave: 54)
        #expect(bossFrame(&watch, "24.30B", "6.95B", boss: true) == .hold)
    }

    // 2026-12-16: tapped at wave 920, and the film of wave 921 counted the Second Wind of 920.
    @Test func aSecondWindCountedOnlyAfterTheTapDoesNotMakeItDueAgain() {
        var watch = guarded()
        _ = watch.saw(sighting(0, 0, wave: 880))
        watch.due = ("the tower's overheal was gone", 920, 0)
        watch.tapped(after: nil, wave: 920)
        #expect(watch.saw(sighting(1, 1, wave: 921)).map(\.name) == ["Demon Mode", "Second Wind"])
        #expect(watch.due == nil && !watch.armed)
        // One that fires later (its lab recharges it) does.
        _ = watch.saw(sighting(2, 1, wave: 1400))
        #expect(watch.armed && !watch.wantsSlow)
    }

    @Test func eachChangeOfTheButtonIsRecordedOnceAndFortyABattleAtTheMost() {
        var watch = DemonWatch()
        let said = [nil, nil, .disabled, .disabled, .enabled].map { (state: DemonButtonState?) in watch.buttonTurned(state) }
        #expect(said == [true, false, true, false, true])
        let more = (0..<100).filter { watch.buttonTurned($0 % 2 == 0 ? .disabled : .enabled) }.count
        #expect(more == 37)
    }

    @Test func nothingIsTappedForATowerAtNought() {
        var dead = armed()
        dead.sawAttack(AttackSighting(wave: 1620, attack: 2.65e9))
        for seconds in [0.0, 0.5, 1.0] {
            #expect(dead.look(button: .enabled, health: bar("0", "10"), knownMax: "10", healthReadable: true, at: at.addingTimeInterval(seconds), wave: 1620) == .hold)
        }
        var boss = armedAt(55, bosses: [36, 45, 54])
        #expect(boss.look(button: .enabled, health: bar("0", "7.26B"), knownMax: "7.26B", healthReadable: true, at: at, wave: 63) == .hold)
    }

    // Held for a health it cannot see, the battle could be lost with Demon Mode unused.
    @Test func aBarThatCannotBeReadDoesNotHoldItBack() {
        var none = armed()
        #expect(none.look(button: .enabled, health: nil, knownMax: nil, healthReadable: false, at: at) == .tap("the health bar cannot be read, and its button is enabled"))
        var unread = armed()
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(2)) == .hold)
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(3)) == .tap("the health bar not read for 3 s"))
    }

    @Test func aSecondSecondWindArmsItAgain() {
        var watch = armed()
        watch.tapped(after: nil)
        _ = watch.saw(sighting(1, 1, wave: 12))
        #expect(watch.due == nil)
        watch.armedAt = at
        _ = watch.saw(sighting(2, 1, wave: 1400))
        #expect(watch.due?.secondWind == 2 && watch.armed && watch.armedAt == nil)
    }

    @Test func aSecondWindBeforeTheToolWasWatchingIsDueOnlyWithDemonModeUnused() {
        var unused = DemonWatch()
        _ = unused.saw(sighting(1, 0, wave: 752))
        #expect(unused.due?.why == "second wind before the capture was watching")
        var used = DemonWatch()
        _ = used.saw(sighting(1, 1, wave: 752))
        #expect(used.due == nil)
    }

    @Test func atMostTwoTaps() {
        var watch = armed()
        watch.tapped(after: .enabled)
        #expect(watch.due != nil && watch.armed)
        watch.tapped(after: .enabled)
        #expect(watch.due == nil && !watch.armed)
    }

    @Test func aCardPresetWithoutEitherCardTurnsItOff() {
        let catalog = CardCatalog(cards: [(28, "Second Wind"), (29, "Demon Mode")])
        var active = [Bool](repeating: false, count: 40)
        // The Tournament preset of 2026-12-04 had both; Push had Second Wind only; Farm neither.
        active[28] = true
        active[29] = true
        #expect(cardInUse("Second Wind", active: active, catalog: catalog) == true && cardInUse("Demon Mode", active: active, catalog: catalog) == true)
        active[29] = false
        var watch = DemonWatch()
        watch.cards = (cardInUse("Second Wind", active: active, catalog: catalog)!, cardInUse("Demon Mode", active: active, catalog: catalog)!)
        #expect(watch.isOff)
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        #expect(!watch.armed)
        // Not known (no catalog, no export): on, and the screen decides.
        #expect(cardInUse("Demon Mode", active: active, catalog: nil) == nil)
        #expect(!DemonWatch().isOff)
    }

    /// The start copy of 2026-12-24 18:43:00: the export of 18:39:14, written at the main menu with
    /// the card preset Farm in use, and the battle started on Rush at 18:42:15.
    @Test func aStartCopyFromBeforeTheBattleDoesNotSayItsCards() {
        func export(active: Bool?, wave: Int?) -> GameExport {
            var fields: [String: Any] = ["PresetName": ["Farm"], "CurrentPreset": 0]
            if let active = active { fields["RoundActiveBool"] = active }
            if let wave = wave { fields["CurrentWave"] = wave }
            return parseGameExport(fields, path: "", writtenAt: Date())
        }
        // Written at the main menu, or in the battle before (a later wave than this one's).
        #expect(!startCopySaysCards(export(active: false, wave: 0), .ifOfThisBattle, wave: 1))
        #expect(!startCopySaysCards(export(active: true, wave: 30), .ifOfThisBattle, wave: 1))
        // Of the battle the capture met part way: it says the cards at once, as before.
        #expect(startCopySaysCards(export(active: true, wave: 3600), .ifOfThisBattle, wave: 3675))
        // No wave read yet: nothing says whose it is.
        #expect(!startCopySaysCards(export(active: true, wave: 3600), .ifOfThisBattle, wave: nil))
        // By RETRY the cards are the last battle's, whatever the export; from the main menu, not known.
        #expect(startCopySaysCards(export(active: false, wave: 0), .asBefore, wave: 4595))
        #expect(!startCopySaysCards(export(active: true, wave: 4580), .notKnown, wave: 4595))
    }

    @Test func theExportSaysWhichCardsAreInUse() throws {
        var active = [Any](repeating: false, count: 40)
        active[28] = true
        let export = parseGameExport(["CardActive": active, "PresetName": ["Push"], "CurrentPreset": 0], path: "", writtenAt: Date())
        #expect(export.cardsActive.count == 40 && export.cardsActive[28] && !export.cardsActive[29])
        let catalog = try parseCardCatalog(Data(#"{"source":"sdk","cards":[{"index":28,"name":"Second Wind"},{"index":29,"name":"Demon Mode"}]}"#.utf8))
        #expect(catalog.index(of: "demon mode") == 29)
    }
}

/// Against the kept pictures of the runs of 2026-12-04, when TOWER_FIXTURES_ROOT names their folder.
@Suite struct SavedDemonButtonTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]
    private func button(_ file: String) -> DemonButton?? {
        guard let root = Self.root, let image = loadImage("\(root)/\(file)"), let pixels = Pixels(image) else { return .none }
        return .some(findDemonButton(pixels))
    }

    @Test(.enabled(if: root != nil)) func theButtonIsToldEnabledDisabledOrAbsent() {
        // Enabled at waves 751 and 753 of the tournament.
        for file in ["2026-12-04T21-42-17/peek-2026-12-04T22-13-26-504.png", "2026-12-04T22-27-04/peek-2026-12-04T22-27-28-450.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found?.state == .enabled)
            #expect(abs((found?.x ?? 0) - 0.277) < 0.01 && abs((found?.y ?? 0) - 0.494) < 0.01)
        }
        // Disabled through its Intro Sprint, waves 10 to 740.
        for file in ["2026-12-04T21-42-17/peek-2026-12-04T21-42-37-988.png", "2026-12-04T21-42-17/peek-2026-12-04T21-46-09-658.png",
                     "2026-12-04T21-42-17/peek-2026-12-04T22-02-27-015.png", "2026-12-04T21-42-17/peek-2026-12-04T22-12-37-043.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found?.state == .disabled)
        }
        // A card preset with no Demon Mode (Push, Tier 14): no button.
        for file in ["2026-12-04T08-11-27/peek-2026-12-04T08-15-03-870.png", "2026-12-04T08-11-27/peek-2026-12-04T08-18-13-142.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found == nil)
        }
    }
}

extension SharedStateTests {
/// The watch from home, as Home.swift drives it, with the events it writes. It uses the driver's
/// state and the run's folder, so it runs with the other suites that do.
@Suite struct DemonWatchFromHomeTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)

    /// A Second Wind at wave 64, then the watch's start and three seconds of a battle screen with
    /// no Demon Mode button on it, with `cards` as the export said. The kinds of event written.
    private func secondWindWatched(cards: (secondWind: Bool, demonMode: Bool)?) throws -> (kinds: [String], watched: Bool, armedAt: Date?) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let (outBefore, optionsBefore, demonBefore) = (outDir, options, driver.demon)
        defer { (outDir, options, driver.demon) = (outBefore, optionsBefore, demonBefore) }
        outDir = folder
        options.demonOnSecondWind = true
        driver.demon = DemonWatch()
        driver.demon.cards = cards

        _ = driver.demon.saw(sighting(0, 0, wave: 63))
        _ = driver.demon.saw(sighting(1, 0, wave: 64))
        let watched = demonWatchOn
        // Called whatever Home's gate says: neither may start the watch for a card preset without both cards.
        armDemonWatch(first: nil)
        let context = try #require(CGContext(data: nil, width: 642, height: 951, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 642, height: 951))
        let blank = try #require(context.makeImage())
        let pixels = try #require(Pixels(blank))
        let window = GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1)
        for seconds in [0.0, 1.5, 3.0] {
            _ = demonModeFrame(blank, pixels: pixels, health: nil, in: window, at: at.addingTimeInterval(seconds))
        }
        let text = (try? String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8)) ?? ""
        let kinds = text.split(separator: "\n").compactMap { line in
            (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])?["kind"] as? String
        }
        return (kinds, watched, driver.demon.armedAt)
    }

    // The Push preset of 2026-12-08 (Tier 14): Second Wind, no Demon Mode. Its Second Wind at
    // wave 64 armed the watch, which looked for the button for three seconds and gave up.
    @Test func aSecondWindWithNoDemonModeInTheCardPresetStartsNoWatch() throws {
        let push = try secondWindWatched(cards: (secondWind: true, demonMode: false))
        #expect(!push.watched)
        #expect(push.armedAt == nil)
        #expect(!push.kinds.contains("demonModeArmed"))
        #expect(!push.kinds.contains("demonModeTap"))
        // No Second Wind in the preset (a count read wrong): the same.
        let none = try secondWindWatched(cards: (secondWind: false, demonMode: true))
        #expect(!none.watched && none.armedAt == nil && none.kinds.isEmpty)
    }

    @Test func withBothCardsOrNoneKnownTheWatchStartsAsBefore() throws {
        for cards in [(secondWind: true, demonMode: true), nil] as [(secondWind: Bool, demonMode: Bool)?] {
            let run = try secondWindWatched(cards: cards)
            #expect(run.watched)
            // No button for three seconds: given up, and said.
            #expect(run.kinds == ["demonModeArmed", "demonModeButton", "demonModeTap"])
        }
    }

    // MARK: The guard and the speed, in the run

    /// Runs `body` as a run's driver in a battle, its events in a folder of their own, and puts all
    /// back. Gives the events written. A scripted game stands in front of the real one throughout:
    /// a wave's cycle come to by mistake would otherwise work the game on this Mac.
    private func inARun(tournament: Bool, _ body: () throws -> Void) throws -> [[String: Any]] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let before = (outDir, options, home, collection, chosenGameSpeed, speedOffered, healthTrack)
        let kept = (driver.demon, driver.tournament, driver.lastPanelKey, driver.tripsBegun, driver.spineWave, driver.passedSinceTrip, driver.speedStep, driver.speedSeen, driver.speedOwed, driver.perks)
        defer {
            (outDir, options, home, collection, chosenGameSpeed, speedOffered, healthTrack) = before
            (driver.demon, driver.tournament, driver.lastPanelKey, driver.tripsBegun, driver.spineWave, driver.passedSinceTrip, driver.speedStep, driver.speedSeen, driver.speedOwed, driver.perks) = kept
        }
        outDir = folder
        options = Options()
        options.stats = true
        options.demonOnSecondWind = true
        options.gameSpeed = 5
        (home, collection, chosenGameSpeed, speedOffered, healthTrack) = (HomeState(), CollectionState(), nil, nil, HealthTrack())
        (driver.demon, driver.tournament, driver.perks) = (DemonWatch(), TournamentWatch(), PerkWatch())
        if tournament { driver.tournament.tier = "5+" }
        (driver.lastPanelKey, driver.tripsBegun, driver.spineWave, driver.passedSinceTrip) = ("Tier5-Wave850", 50, nil, 0)
        // With no step known the speed is set by whole looks, which the scripted game answers.
        (driver.speedStep, driver.speedSeen, driver.speedOwed) = (nil, nil, false)
        let played = withScriptedGame([demonTestLook([])]) { Result { try body() } }
        try played.result.get()
        #expect(played.taps.isEmpty)
        let text = (try? String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    private func bar(_ current: String, _ max: String) -> HealthRead { HealthRead(current: current, max: max, reader: "glyph", corroborated: true) }

    /// A battle whose speed control answers its two buttons, up to `top`.
    private func battle(at speed: Double, top: Double) -> ScriptedGame {
        var now = speed
        return ScriptedGame(rule: { tap in
            if let tap = tap, tap.purpose == .speed {
                let more = (tap.across ?? 0) > 0.7
                for _ in 0..<tap.count { now = more ? min(top, now < 1 ? 1 : now + 0.5) : (now <= 1 ? 0 : now - 0.5) }
            }
            return demonTestLook([("$1.89M", 0.1, 0.93), ("Tier 5", 0.55, 0.45), ("Wave 981", 0.6, 0.43), ("x\(now)", 0.7, 0.494)])
        })
    }

    /// 2026-12-24, Tier 12 (out/2026-12-24T20-29-30): the readings before the tower fell behind the modal.
    @Test func aTowerThatHasJustLostItsOverhealIsInDangerUntilSecondWindIsSeen() {
        var watch = DemonWatch()
        let d1 = watch.noteDanger(bar("370.28B", "150.64B"), knownMax: "150.64B", tournament: false, at: at)
        #expect(!d1)
        #expect(!watch.holdsForSecondWind(at: at))
        let d2 = watch.noteDanger(bar("150.75B", "150.75B"), knownMax: "150.75B", tournament: false, at: at.addingTimeInterval(6))
        #expect(d2)
        // It begins once, and lasts ten seconds past the last such reading.
        let d3 = watch.noteDanger(bar("150.75B", "150.75B"), knownMax: "150.75B", tournament: false, at: at.addingTimeInterval(7))
        #expect(!d3)
        #expect(watch.holdsForSecondWind(at: at.addingTimeInterval(16)) && !watch.holdsForSecondWind(at: at.addingTimeInterval(18)))
        // Second Wind, from a tower never seen under half: exactly half makes Demon Mode due, and the hold is over.
        _ = watch.noteDanger(bar("150.75B", "150.75B"), knownMax: "150.75B", tournament: false, at: at.addingTimeInterval(8))
        let seen = watch.noteHealth(bar("75.38B", "150.75B"), knownMax: "150.75B", tournament: false, wave: 703, at: at.addingTimeInterval(9))
        #expect(seen.secondWind && watch.armed && watch.due?.why == "second wind seen on the health bar")
        #expect(!watch.holdsForSecondWind(at: at.addingTimeInterval(9)))
    }

    @Test func noDangerIsSeenInATournamentNorWithoutOverhealLatelyNorOnceSecondWindHasFired() {
        var tournament = DemonWatch()
        _ = tournament.noteDanger(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: true, at: at)
        let d4 = tournament.noteDanger(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: true, at: at)
        #expect(!d4)
        // Every battle begins without overheal, and a tower may stay so: not held for, but under half.
        var plain = DemonWatch()
        let d5 = plain.noteDanger(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at)
        #expect(!d5)
        _ = plain.noteDanger(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at)
        let d6 = plain.noteDanger(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at.addingTimeInterval(61))
        #expect(!d6)
        let d7 = plain.noteDanger(bar("14.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at.addingTimeInterval(62))
        #expect(d7)
        // A max read once is not believed.
        var misread = DemonWatch()
        _ = misread.noteDanger(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at)
        let d8 = misread.noteDanger(bar("90.00B", "300.00B"), knownMax: "30.00B", tournament: false, at: at)
        #expect(!d8)
        // Second Wind counted: Demon Mode is due, and the watch of it has the battle.
        var fired = DemonWatch()
        _ = fired.noteDanger(bar("90.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at)
        _ = fired.saw(CountsSighting(secondWind: 0, demonMode: 0, wave: 700))
        _ = fired.saw(CountsSighting(secondWind: 1, demonMode: 0, wave: 701))
        let d9 = fired.noteDanger(bar("30.00B", "30.00B"), knownMax: "30.00B", tournament: false, at: at)
        #expect(!d9)
    }

    @Test func aWaveIsLetByUnfilmedWhileTheTowerIsInDangerAndOneInNineIsFilmedAllTheSame() throws {
        let events = try inARun(tournament: false) {
            _ = healthTrack.take(bar("90.00B", "30.00B"), wave: 850, at: "")
            noteDemonHealth(bar("90.00B", "30.00B"), at: Date())
            home.tileWave = 851
            var filmed = 0
            #expect(!demonDangerLetsBy(tile: 851))
            noteDemonHealth(bar("30.00B", "30.00B"), at: Date())
            noteDemonHealth(bar("30.00B", "30.00B"), at: Date())
            waveTurned { _, _ in filmed += 1 }
            #expect(filmed == 0 && home.passed == 851 && driver.waveNow == 851)
            // A lower tile (a new battle), or one far off (a misread), is asked of the modal's title, and the
            // count of waves let by begins again.
            #expect(!demonDangerLetsBy(tile: 1) && !demonDangerLetsBy(tile: 8600))
            for tile in 852..<(852 + demonDangerWaves) {
                #expect(demonDangerLetsBy(tile: tile))
                letLeanWaveBy(tile)
            }
            #expect(!demonDangerLetsBy(tile: 852 + demonDangerWaves))
            // Ten seconds with no such reading: filmed as before.
            #expect(!demonDangerLetsBy(tile: 853 + demonDangerWaves, at: Date().addingTimeInterval(11)))
        }
        let dangers = events.filter { $0["kind"] as? String == "demonModeDanger" }
        #expect(dangers.count == 1 && dangers.first?["health"] as? String == "30.00B / 30.00B")
    }

    @Test func aGuardedWaveIsLetByUnfilmedAndFilmingResumesAfterTheTap() throws {
        let events = try inARun(tournament: true) {
            // As home does it: the bar recorded, which agrees on its max, and then the watch told.
            _ = healthTrack.take(bar("90.00B", "30.00B"), wave: 850, at: "")
            noteDemonHealth(bar("90.00B", "30.00B"), at: at)
            home.tileWave = 860
            #expect(!demonGuardLetsBy(tile: 860))
            noteDemonHealth(bar("30.00B", "30.00B"), at: at)
            noteDemonHealth(bar("30.00B", "30.00B"), at: at)
            #expect(demonGuardOn && demonWatchOn)
            var filmed = 0
            waveTurned { _, _ in filmed += 1 }
            #expect(filmed == 0 && home.passed == 860 && driver.waveNow == 860)
            // A lower tile (a new battle), or one far off (a misread), is asked of the modal's title.
            #expect(demonGuardLetsBy(tile: 870) && !demonGuardLetsBy(tile: 1) && !demonGuardLetsBy(tile: 8600))
            driver.demon.tapped(after: nil)
            #expect(!demonGuardOn && !demonGuardLetsBy(tile: 870))
        }
        let guards = events.filter { $0["kind"] as? String == "demonModeGuard" }
        #expect(guards.count == 1 && guards.first?["health"] as? String == "30.00B / 30.00B")
    }

    @Test func secondWindSlowsTheGameToOneUntilDemonModeIsTapped() throws {
        let events = try inARun(tournament: false) {
            _ = driver.demon.saw(sighting(0, 0, wave: 970))
            let game = battle(at: 5, top: 5)
            _ = withScriptedGame(game) {
                settleDemonSpeed()
                #expect(options.gameSpeed == 5)
                _ = driver.demon.saw(sighting(1, 0, wave: 980))
                settleDemonSpeed()
                // What each pause puts the game back to, and what the next battle starts at.
                #expect(options.gameSpeed == 1 && speedToSet() == 1 && driver.speedSeen == 1 && chosenGameSpeed == 5)
                #expect(speedRaiseDue() == nil)
                // Once.
                let sent = game.taps.count
                settleDemonSpeed()
                #expect(game.taps.count == sent)
                driver.demon.tapped(after: nil)
                settleDemonSpeed()
                #expect(options.gameSpeed == 5 && driver.speedSeen == 5 && driver.demon.slowedFrom == nil)
            }
            #expect(game.taps.allSatisfy { $0.purpose == .speed })
        }
        let speeds = events.filter { $0["kind"] as? String == "demonModeSpeed" }.compactMap { $0["to"] as? Double }
        #expect(speeds == [1, 5])
    }

    @Test func aSpeedNotOnOfferIsAskedForOnceABattle() throws {
        _ = try inARun(tournament: true) {
            options.gameSpeed = 6
            #expect(speedToSet() == 6)
            noteSpeedOffered(.notOffered(5), asked: 6)
            #expect(speedToSet() == 5)
            // A speed under it is the run's own.
            options.gameSpeed = 1
            #expect(speedToSet() == 1)
            options.gameSpeed = 6
            // The next battle is asked again; so is a farm whose perks are not read, for the speed
            // perk may have come.
            speedOffered?.battle -= 1
            #expect(speedToSet() == 6)
            noteSpeedOffered(.notOffered(5), asked: 6)
            driver.tournament = TournamentWatch()
            options.perkList = false
            #expect(speedToSet() == 6)
            options.perkList = true
            #expect(speedToSet() == 5)
            // Reached, or not read: nothing is learnt.
            speedOffered = nil
            noteSpeedOffered(.reached, asked: 6)
            noteSpeedOffered(.unread, asked: 6)
            #expect(speedOffered == nil)
        }
    }
}
}
