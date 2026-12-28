// What the dashboard's model works out from the records it is given. (How it is drawn is tested
// in dashboard/, in Go.)

import Foundation
import Testing
@testable import towercollect

/// A made-up battle: wave by wave, a STATS count and then the wave, as a capture hands them over.
/// Each wave adds 40 enemies (28 Basic, 4 Fast, 5 Tank, 3 Ranged) at a spawn rate that steps up
/// every fifty waves, eight seconds apart.
@MainActor func play(_ model: CaptureModel, waves: ClosedRange<Int>, withStats: Bool = true, elites: Double = 0) {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for wave in waves {
        if withStats {
            var stats = StatsRecord(wave: wave)
            let before = Double(wave - 1)
            stats.counts = ["Total Enemies": 40 * before, "Basic": 28 * before, "Fast": 4 * before, "Tank": 5 * before, "Ranged": 3 * before,
                            "Boss": 0, "Protector": 0, "Vampires": 0, "Rays": 0, "Scatters": 0, "Saboteur": 0, "Commander": 0, "Overcharge": 0]
            model.record(stats)
        }
        var record = WaveRecord(tier: 1, wave: wave)
        record.chances = ["Basic": 70, "Fast": 10, "Tank": 12, "Ranged": 8, "Protector": 0, "Boss": 0,
                          "Vampire": elites, "Scatter": elites, "Ray": elites, "Saboteur": 0, "Commander": 0, "Overcharge": 0]
        record.spawnRate = 10 + (wave - 1) / 50
        record.speed = "1.00"
        record.health = "4.41"
        record.attack = "1.63"
        record.at = start.addingTimeInterval(Double(wave) * 8)
        model.record(record)
    }
}

@MainActor @Suite struct ModelTests {
    @Test func aGainBelongsToTheWaveBeforeTheReading() {
        let model = CaptureModel()
        play(model, waves: 1...60)
        #expect(model.gains.count == 59)
        #expect(model.gains.first?.wave == 1)
        #expect(model.gains.last?.wave == 59)
        #expect(model.gains.allSatisfy { $0.total == 40 })
        // Wave 50's enemies go with wave 50's spawn rate (10), not wave 51's (11).
        #expect(model.gains.first { $0.wave == 50 }?.spawnRate == 10)
        #expect(model.gains.first { $0.wave == 51 }?.spawnRate == 11)
        #expect(model.gains.last?.parts["Basic"] == 28)
    }

    @Test func aCountReadAsTheWaveEndedBelongsToThatWave() {
        // The tool dwelling on STATS: each wave's count is the last one read before it ended.
        let model = CaptureModel()
        for wave in 1...60 {
            var record = WaveRecord(tier: 1, wave: wave)
            record.spawnRate = 10 + (wave - 1) / 50
            var stats = StatsRecord(wave: wave, atEnd: true)
            stats.counts = ["Total Enemies": 40 * Double(wave), "Basic": 28 * Double(wave)]
            model.record(record, stats: stats)
        }
        // The first wave's count is all its own: the battle began with nothing.
        #expect(model.gains.map { $0.wave } == Array(1...60))
        #expect(model.gains.allSatisfy { $0.total == 40 })
        #expect(model.gains.first { $0.wave == 50 }?.spawnRate == 10)
        #expect(model.gains.first { $0.wave == 51 }?.spawnRate == 11)
    }

    /// Faster than x5.0 a wave may go by unfilmed, and the count of the one before covers it.
    @Test func wavesPassedOverAreNotMissedAndTheirEnemiesAreSpread() {
        let model = CaptureModel()
        // Waves 1 to 10 filmed, then every other one.
        for wave in Array(1...10) + Array(stride(from: 11, through: 19, by: 2)) {
            let passed = wave > 10 ? 1 : 0
            var record = WaveRecord(tier: 1, wave: wave)
            record.skippedBefore = 0
            record.passedOver = passed
            var stats = StatsRecord(wave: wave, atEnd: true)
            stats.passedOver = passed
            stats.counts = ["Total Enemies": 40 * Double(wave + passed), "Basic": 28 * Double(wave + passed)]
            model.record(record, stats: stats)
        }
        #expect(model.gains.map { $0.wave } == Array(1...20))
        #expect(model.gains.allSatisfy { $0.total == 40 })
        #expect(model.passedOverThisBattle == 5)
        #expect(model.unreadThisBattle == 0)
        // None of them shows as a wave with no reading.
        let health = model.health(cells: 100)
        #expect(health.waveInfoCounts == [15, 0, 0, 0, 4])
        #expect(health.statsCounts == [15, 0, 0, 0, 4])
        // A wave that was shown and lost is still said.
        var later = WaveRecord(tier: 1, wave: 22)
        later.skippedBefore = 0
        model.record(later)
        #expect(model.unreadThisBattle == 1)
    }

    /// A number the Wave Skip card jumped was not played, and brought no enemies: what a count gained since the last
    /// is the played waves' alone. (Spread over every number until 2026-12-27, one in five of them skipped.)
    @Test func theEnemiesGainedAreOfTheWavesPlayedAndNotOfTheNumbersSkipped() {
        let model = CaptureModel()
        var total = 0.0
        // Waves 1 to 3, then 5 (4 was skipped), then 8 (6 and 7 were).
        for (wave, skipped) in [(1, 0), (2, 0), (3, 0), (5, 1), (8, 2)] {
            total += 40
            var record = WaveRecord(tier: 1, wave: wave)
            record.skippedBefore = skipped
            var stats = StatsRecord(wave: wave, atEnd: true)
            stats.counts = ["Total Enemies": total, "Basic": total * 0.7]
            model.record(record, stats: stats)
        }
        #expect(model.gains.map(\.wave) == [1, 2, 3, 5, 8])
        #expect(model.gains.allSatisfy { $0.total == 40 })
        #expect(model.gains.last?.parts["Basic"] == 28)
    }

    /// 2026-12-16 13:21: a battle ended at wave 1 and the next was first read at wave 2. History went by the rows'
    /// own count and had two battles; the run opened from it went by a lower wave alone and had one.
    @Test func aRunReadBackBeginsABattleWhereItsRowsSayALaterOne() {
        let model = CaptureModel()
        model.replaying = true
        for (wave, battle) in [(1, 1), (2, 2), (3, 2)] {
            var record = WaveRecord(tier: 7, wave: wave)
            record.battle = battle
            model.record(record)
        }
        #expect(model.battles.count == 2)
        #expect(model.battles.map(\.firstWave) == [1, 2])
        // Rows that do not say (a run of before 2026-12-08) are told apart by a lower wave, as ever.
        let old = CaptureModel()
        old.replaying = true
        for wave in [1, 2, 3, 1, 2] { old.record(WaveRecord(tier: 7, wave: wave)) }
        #expect(old.battles.count == 2)
    }

    @Test func aWaveShownEarlyTakesItsCountLaterWithoutBecomingANewWave() {
        // The dashboard is given a wave when it is read, and again with its count when it ends,
        // by which time the next wave is already showing.
        let model = CaptureModel()
        var one = WaveRecord(tier: 1, wave: 1), two = WaveRecord(tier: 1, wave: 2)
        one.spawnRate = 10
        two.spawnRate = 10
        model.record(one)
        model.record(two)
        var stats = StatsRecord(wave: 1, atEnd: true)
        stats.counts = ["Total Enemies": 40]
        model.record(one, stats: stats)
        #expect(model.waves.map { $0.wave } == [1, 2])
        #expect(model.waveByGlyph == 2)
        #expect(!model.events.contains { $0.text.hasPrefix("a new battle") })
        #expect(model.gains.map { $0.wave } == [1])
        #expect(model.latest?.wave == 2)
    }

    @Test func aWaveGivenAgainLongAfterItWasShownIsStillNotANewWave() {
        // The writer has fallen behind: ten waves have been shown before the first is written.
        let model = CaptureModel()
        for number in 1...10 {
            var wave = WaveRecord(tier: 1, wave: number)
            wave.spawnRate = 10
            model.record(wave)
        }
        for number in 1...3 {
            var wave = WaveRecord(tier: 1, wave: number)
            wave.spawnRate = 10
            var stats = StatsRecord(wave: number, atEnd: true)
            stats.counts = ["Total Enemies": 40 * Double(number)]
            model.record(wave, stats: stats)
        }
        #expect(model.waves.map { $0.wave } == Array(1...10))
        #expect(model.waveByGlyph == 10)
        #expect(!model.events.contains { $0.text.hasPrefix("a new battle") })
        #expect(model.gains.map { $0.wave } == [1, 2, 3])
        #expect(model.latest?.wave == 10)
    }

    @Test func aNewBattleAtAWaveTheLastOneHadIsANewWave() {
        let model = CaptureModel()
        for number in [3, 4, 5, 1, 2, 3] { model.record(WaveRecord(tier: 1, wave: number)) }
        // The battle in hand is the one that is drawn: the new one's three waves.
        #expect(model.waves.map { $0.wave } == [1, 2, 3])
        #expect(model.battle == 2 && model.wavesBefore == 3)
        // A different tier at the same wave is another battle too.
        model.record(WaveRecord(tier: 2, wave: 3))
        #expect(model.waves.count == 1 && model.battle == 3 && model.wavesBefore == 6)
    }

    @Test func aCountTheGameAbbreviatesIsStillACount() {
        // "1.31M" passes the reader's check, so it must not be an incomplete read here.
        func reading(_ wave: Int, total: String, basic: String) -> StatsReading {
            var stats = StatsReading()
            stats.tier = 1
            stats.wave = wave
            for name in statNames { stats.texts[name] = "0" }
            stats.texts["Total Enemies"] = total
            stats.texts["Basic"] = basic
            stats.texts["Summoned Enemies"] = "1.12K"
            return stats
        }
        let first = reading(900, total: "1.31M", basic: "1.31M"), second = reading(901, total: "1.32M", basic: "1.32M")
        #expect(first.complete)
        let record = statsRecord(first)
        #expect(record.counts["Total Enemies"] == 1_310_000)
        #expect(record.counts["Basic"] == 1_310_000)
        #expect(record.counts["Boss"] == 0)
        // What the game abbreviated is still there as it was written, for the panels that show it.
        #expect(record.texts["Summoned Enemies"] == "1.12K")
        let model = CaptureModel()
        model.record(WaveRecord(tier: 1, wave: 900))
        model.record(record)
        model.record(WaveRecord(tier: 1, wave: 901))
        model.record(statsRecord(second))
        #expect(model.incompleteStats == 0)
        #expect(!model.events.contains { $0.text.contains("STATS incomplete") })
        #expect(model.gains.map { $0.wave } == [901])
        #expect(model.gains.first.map { abs($0.total - 10_000) < 1 } == true)
    }

    @Test func theRatioIsEnemiesOverSpawnRate() throws {
        let model = CaptureModel()
        play(model, waves: 1...51)
        #expect(model.ratios.first?.value == 4)
        // Fifty waves of 40 at rate 10.
        #expect(try #require(model.overallRatio) == 4)
    }

    @Test func theMixSetsWhatWasSeenBesideThePanel() {
        let model = CaptureModel()
        play(model, waves: 1...60)
        let mix = Dictionary(uniqueKeysWithValues: model.mix().map { ($0.name, $0) })
        #expect(mix["Basic"]?.seen == 70)
        #expect(mix["Basic"]?.panel == 70)
        #expect(mix["Tank"]?.seen == 12.5)
        #expect(mix["Tank"]?.panel == 12)
        #expect(mix["Protector"] == nil)
    }

    @Test func theRunIsSummedByTheHundredWaves() {
        let model = CaptureModel()
        play(model, waves: 1...251)
        let rows = model.hundreds()
        #expect(rows.map { $0.from } == [1, 101, 201])
        #expect(rows.map { $0.waves } == [100, 100, 50])
        #expect(rows[0].added == 4000)
        // Waves 1 to 50 at rate 10 and 51 to 100 at rate 11.
        #expect(rows[0].rate == 10.5)
        #expect(abs((rows[0].ratio ?? 0) - 4000.0 / 1050.0) < 1e-9)
        #expect(rows[1].mix["Fast"]?.seen == 10)
        #expect(rows[1].mix["Fast"]?.panel == 10)
    }

    @Test func aStepInTheElitesIsSaidOnce() {
        let model = CaptureModel()
        play(model, waves: 1...3, withStats: false)
        play(model, waves: 4...4, withStats: false, elites: 0.3)
        #expect(model.events.last?.text == "elites 0→0.3")
        #expect(model.changedNow == ["Vampire", "Scatter", "Ray"])
    }

    @Test func theTotalsSayWhenTheyAreBehind() {
        let model = CaptureModel()
        play(model, waves: 1...10)
        #expect(model.totalsAsOf == nil)
        play(model, waves: 11...20, withStats: false)
        #expect(model.totalsAsOf == 10)
    }

    @Test func incompleteReadingsInARowAreCounted() {
        let model = CaptureModel()
        play(model, waves: 1...2, withStats: false)
        var poor = WaveRecord(tier: 1, wave: 3)
        poor.complete = false
        model.record(poor)
        poor.wave = 4
        model.record(poor)
        #expect(model.incompleteRun == 2)
        #expect(model.incompleteWaves == 2)
        play(model, waves: 5...5, withStats: false)
        #expect(model.incompleteRun == 0)
        #expect(model.incompleteWaves == 2)
    }

    @Test func aSecondReadingOfAWaveReplacesTheFirst() {
        let model = CaptureModel()
        var poor = WaveRecord(tier: 1, wave: 1)
        poor.complete = false
        model.record(poor)
        play(model, waves: 1...1, withStats: false)
        #expect(model.waves.count == 1)
        #expect(model.incompleteWaves == 0)
        #expect(model.waveByGlyph == 1)
    }

    @Test func aLowerWaveIsANewBattle() {
        let model = CaptureModel()
        play(model, waves: 40...41, withStats: false)
        play(model, waves: 1...1, withStats: false)
        #expect(model.events.contains { $0.text == "A new battle: Tier 1, wave 1" })
    }

    @Test func aNewBattlesGraphsStartAfreshAndTheRunsCountsCarryOn() {
        let model = CaptureModel()
        /// A battle as a driven capture hands it over: each wave, then the count read as it ended.
        func battle(_ waves: ClosedRange<Int>) {
            for number in waves {
                var stats = StatsRecord(wave: number, atEnd: true)
                stats.counts = ["Total Enemies": 40 * Double(number)]
                model.record(WaveRecord(tier: 13, wave: number), stats: stats)
            }
        }
        battle(1...30)
        #expect(model.waves.count == 30 && model.gains.count == 30 && model.battle == 1)
        // The battle is lost and the capture starts the next, at wave 1 again: only its own
        // waves are drawn. (Without being told, wave 1 is the last battle's wave 1 given again.)
        model.battleBegins()
        battle(1...5)
        #expect(model.battle == 2)
        #expect(model.waves.map { $0.wave } == [1, 2, 3, 4, 5])
        #expect(model.stats.map { $0.wave } == [1, 2, 3, 4, 5])
        #expect(model.gains.map { $0.wave } == [1, 2, 3, 4, 5])
        // The run's own counts are of both battles.
        #expect(model.wavesBefore == 30)
        #expect(model.waveByGlyph + model.waveByVote == 35)
    }

    @Test func aRunReadBackTakesALowerWaveForANewBattleWithoutBeingTold() {
        let model = CaptureModel()
        model.replaying = true
        for number in Array(1...8) + Array(1...3) { model.record(WaveRecord(tier: 13, wave: number)) }
        #expect(model.battle == 2)
        #expect(model.waves.map { $0.wave } == [1, 2, 3])
        #expect(model.wavesBefore == 8)
    }

    @Test func anEarlierBattlesSeriesAreKeptAndCanBeLookedAtAgain() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        model.battleBegins()
        play(model, waves: 1...5)
        #expect(model.waves.count == 5 && model.gains.count == 4)
        // Through the lens every figure is the first battle's; outside it, the one in hand's.
        let earlier = model.withBattle(1) { (model.waves.count, model.gains.count, model.battle, model.wavesBefore, model.latest?.wave, model.showsBattleInHand) }
        #expect(earlier.0 == 30 && earlier.1 == 29 && earlier.2 == 1 && earlier.3 == 0 && earlier.4 == 30 && earlier.5 == false)
        #expect(model.waves.count == 5 && model.battle == 2 && model.wavesBefore == 30 && model.showsBattleInHand)
        // A battle the run has not had, and none named, are the battle in hand.
        #expect(model.withBattle(7) { model.waves.count } == 5)
        #expect(model.withBattle(nil) { model.waves.count } == 5)
        #expect(model.withBattle(2) { model.showsBattleInHand })
    }

    @Test func aPassMadeBeforeANewBattlesFirstWaveIsThatBattles() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        model.record(SweepRecord(wave: 30, sections: ["Battle Report": ["Coins Earned": "9.00M"]]))
        // The capture starts the next battle and sweeps the list before its first wave is read.
        model.battleBegins()
        model.record(SweepRecord(wave: 1, sections: ["Battle Report": ["Coins Earned": "0"]]))
        #expect(model.sweeps.count == 1)
        play(model, waves: 1...3)
        #expect(model.sweeps.map { $0.value("Battle Report", "Coins Earned") } == ["0"])
        #expect(model.withBattle(1) { model.latestSweep?.value("Battle Report", "Coins Earned") } == "9.00M")
        // A pass filmed before the new battle began, and read only after it was told, is the old battle's still:
        // its last film is read on a lane of its own, and the tower may fall a second after it.
        let late = CaptureModel()
        play(late, waves: 1...30)
        let began = Date()
        late.battleBegins(at: began)
        var last = SweepRecord(wave: 30, sections: ["Battle Report": ["Coins Earned": "9.00M"]])
        last.at = began.addingTimeInterval(-3)
        late.record(last)
        var first = SweepRecord(wave: 1, sections: ["Battle Report": ["Coins Earned": "0"]])
        first.at = began.addingTimeInterval(20)
        late.record(first)
        play(late, waves: 1...3)
        #expect(late.sweeps.map { $0.value("Battle Report", "Coins Earned") } == ["0"])
        #expect(late.withBattle(1) { late.latestSweep?.value("Battle Report", "Coins Earned") } == "9.00M")
        // A run read back is not told: the pass is at a lower wave than the battle had reached.
        let read = CaptureModel()
        read.replaying = true
        play(read, waves: 1...30)
        read.record(SweepRecord(wave: 1, sections: ["Battle Report": ["Coins Earned": "0"]]))
        play(read, waves: 1...3)
        #expect(read.battle == 2 && read.sweeps.count == 1)
        #expect(read.withBattle(1) { read.sweeps.count } == 0)
    }

    @Test func anEndedBattleKeepsThePassesItsViewsRead() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        for wave in 1...40 {
            var sweep = SweepRecord(wave: wave, sections: ["Coins": ["Coins Earned": "\(wave).00M"].merging(wave == 40 ? ["Coins Farned": "1"] : [:]) { a, _ in a }])
            sweep.at = Date(timeIntervalSince1970: 1_800_000_000 + Double(wave) * 60)
            model.record(sweep)
        }
        model.battleBegins()
        play(model, waves: 1...2)
        model.withBattle(1) {
            // Forty passes were made; the first, the one before the last and the last are kept,
            // the last without the name only it had.
            #expect(model.sweepCount == 40 && model.sweeps.count == 3)
            #expect(model.latestSweep?.value("Coins", "Coins Farned") == nil)
            let earned = model.trend(section: "Coins").first { $0.label == "Coins Earned" }
            #expect(earned?.first == "1.00M" && earned?.before == "39.00M" && earned?.now == "40.00M")
        }
        #expect(model.sweepCount == 0)
    }

    @Test func aBattlesFiguresComeFromRoundStatsThenThePassesThenTheRows() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        var reading = StatsRecord(wave: 31)
        reading.counts = ["Total Enemies": 1200]
        reading.more = ["Coins/Coins Earned": "1.00M"]
        model.record(reading)
        #expect(model.battles[0].coins == "1.00M" && model.battles[0].figuresFrom == .rows)
        model.record(SweepRecord(wave: 30, sections: ["Battle Report": ["Coins Earned": "2.00M", "Cells Earned": "40", "Real Time": "10m 0s", "Game Time": "40m 0s", "Coins Per Hour": "3.00M"]]))
        #expect(model.battles[0].coins == "2.00M" && model.battles[0].cells == "40" && model.battles[0].figuresFrom == .sweep)
        // A row read after the pass does not take its place, and nor does a pass after ROUND STATS.
        model.record(reading)
        #expect(model.battles[0].coins == "2.00M")
        model.take(EventFacts(kind: "roundStats", fields: ["rows": 145, "sections": ["Battle Report": ["Coins Earned": "2.50M", "Cells Earned": "50", "Real Time": "12m 30s"]]]))
        model.record(SweepRecord(wave: 30, sections: ["Battle Report": ["Coins Earned": "2.00M"]]))
        let battle = model.battles[0]
        #expect(battle.coins == "2.50M" && battle.cells == "50" && battle.figuresFrom == .roundStats)
        // What ROUND STATS did not say stays as the pass had it.
        #expect(battle.coinsPerHourGame == "3.00M" && battle.gameTime == "40m 0s")
        #expect(battle.ranSeconds == 750 && battle.coinsPerHour == 12_000_000 && battle.ranWaves == 30)
    }

    @Test func aTimeOfTheBattleReportIsReadInSeconds() {
        #expect(gameDuration("4h 24m 53s") == 15893)
        #expect(gameDuration("20m 46s") == 1246)
        #expect(gameDuration("1d 2h 3m 4s") == 93784)
        #expect(gameDuration("") == nil && gameDuration("soon") == nil && gameDuration("12") == nil)
    }

    @Test func theRunsTotalsSayHowManyBattlesTheyAreOf() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        model.take(EventFacts(kind: "roundStats", fields: ["sections": ["Battle Report": ["Coins Earned": "2.00M", "Cells Earned": "10", "Real Time": "10m 0s"]]]))
        model.take(EventFacts(kind: "battleEnded", fields: ["wave": 31, "killedBy": "Boss"]))
        model.battleBegins()
        play(model, waves: 1...60)
        model.take(EventFacts(kind: "roundStats", fields: ["sections": ["Battle Report": ["Coins Earned": "6.00M", "Cells Earned": "30", "Real Time": "20m 0s"]]]))
        model.battleBegins()
        play(model, waves: 1...12)
        let totals = model.totals
        #expect(totals.battles == 3 && totals.tiers == [1])
        #expect(totals.wavesRead == 102 && totals.wavesReached == 31 + 60 + 12)
        #expect(totals.coins == 8_000_000 && totals.coinsBattles == 2 && totals.cells == 40)
        // Per hour over the battles that have the figure: 8.00M in thirty minutes.
        #expect(totals.coinsPerHour == 16_000_000 && totals.cellsPerHour == 80)
        #expect(totals.bestWave?.battle == 2 && totals.bestCoins?.battle == 2 && totals.bestCoinsPerHour?.battle == 2)
        #expect(totals.covered("8.00M", totals.coinsBattles) == "8.00M (2 of 3 battles)")
        #expect(totals.covered("102", 3) == "102")
    }

    @Test func aCaptureThatSeesNoNewWaveGoesQuietThenStalls() {
        let model = CaptureModel()
        play(model, waves: 1...20, withStats: false)
        let last = model.lastWaveAt!
        model.now = last.addingTimeInterval(10)
        #expect(model.quiet.level == 0)
        // Waves have been eight seconds apart. The tool is at work for a minute and a half at times.
        model.now = last.addingTimeInterval(90)
        #expect(model.quiet.level == 0)
        model.now = last.addingTimeInterval(130)
        #expect(model.quiet.level == 1)
        model.now = last.addingTimeInterval(290)
        #expect(model.quiet.level == 1)
        model.now = last.addingTimeInterval(310)
        #expect(model.quiet.level == 2)
        model.replaying = true
        #expect(model.quiet.level == 0)
    }

    /// A lean battle lets waves by between its films: each is a wave seen, and nothing stalls.
    @Test func wavesLetByInALeanBattleKeepItFromStalling() {
        let model = CaptureModel()
        play(model, waves: 1...20, withStats: false)
        let last = model.lastWaveAt!
        // Fifty waves let by, seven seconds apart at x6, before the next film.
        for step in 1...50 { model.waveLetBy(20 + step, at: last.addingTimeInterval(Double(step) * 7)) }
        model.now = last.addingTimeInterval(50 * 7 + 10)
        #expect(model.quiet.level == 0)
        // A lower wave is not one let by (a new battle's first reading says so).
        model.waveLetBy(3, at: last.addingTimeInterval(50 * 7 + 200))
        model.now = last.addingTimeInterval(50 * 7 + 200)
        #expect(model.quiet.level == 1)
    }

    @Test func slowWavesAreGivenLonger() {
        let model = CaptureModel()
        // A minute to a wave.
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for number in 1...12 {
            var wave = WaveRecord(tier: 1, wave: number)
            wave.at = start.addingTimeInterval(Double(number) * 60)
            model.record(wave)
        }
        let last = model.lastWaveAt!
        model.now = last.addingTimeInterval(170)
        #expect(model.quiet.level == 0)
        model.now = last.addingTimeInterval(190)
        #expect(model.quiet.level == 1)
        model.now = last.addingTimeInterval(590)
        #expect(model.quiet.level == 1)
        model.now = last.addingTimeInterval(610)
        #expect(model.quiet.level == 2)
    }
}

/// Everything a view sends to the dashboard, as the text of its JSON: for checking what a view
/// says without drawing it.
@MainActor func sent(_ model: CaptureModel, _ view: DashView) -> String {
    String(decoding: dashboardLine(model.dashView(DashShow(view: view.rawValue))), as: UTF8.self)
}

@MainActor @Suite struct EventTests {
    @Test func theEventsThatAreNewsAreSaid() {
        #expect(gameEvent("battleEnded", ["wave": 4321, "killedBy": "Boss", "by": "GAME STATS"])?.text == "The battle ended at wave 4321, killed by Boss")
        #expect(gameEvent("battleEnded", ["by": "main menu"])?.text == "The battle ended (main menu)")
        #expect(gameEvent("battleEnded", ["wave": 771, "killedBy": "Tank", "by": "TOURNAMENT STATS", "league": "Gold", "rank": 6])?.text
                == "The tournament battle ended at wave 771, killed by Tank (Gold League, rank 6)")
        let gems = gameEvent("adGems", ["claimed": 1, "gemsBefore": 697, "gemsAfter": 703, "title": "Tier7-Wave691"])
        #expect(gems?.text == "◆ +6 gems from the ad gems (703 now)")
        #expect(gems?.wave == 691)
        #expect(gems?.gems == 6)
        #expect(gameEvent("statsSweep", ["rows": 148, "seconds": 56.4])?.text == "STATS swept: 148 rows in 56 s")
        // The screen changing and a look that found no gem are most of the file and none of the news.
        #expect(gameEvent("screen", ["to": "battle, STATS"]) == nil)
        #expect(gameEvent("gemLook", ["claimed": 0]) == nil)
        #expect(gameEvent("floatingGem", ["found": false]) == nil)
    }

    @Test func gemsAreCountedForTheRun() {
        let model = CaptureModel()
        play(model, waves: 1...5, withStats: false)
        model.record(gameEvent("adGems", ["claimed": 1, "gemsBefore": 697, "gemsAfter": 703])!)
        model.record(gameEvent("floatingGem", ["found": true, "gemsBefore": 703, "gemsAfter": 705])!)
        #expect(model.gemsGained == 8)
        #expect(model.gemsNow == 705)
        #expect(model.events.last?.kind == .game)
        // The count is the run's: a new battle keeps it.
        model.battleBegins()
        model.record(WaveRecord(tier: 1, wave: 1))
        #expect(model.battle == 2)
        #expect(model.gemsGained == 8)
    }

    @Test func theUpgradesBoughtAreCountedByStatAndThePausesByKind() {
        let model = CaptureModel()
        play(model, waves: 1...5)
        model.take(EventFacts(kind: "upgradePreset", fields: ["from": "", "to": "Farm", "why": "the card preset in use is Farm", "cardPreset": "Farm"]))
        model.take(EventFacts(kind: "upgradeBought", fields: ["stat": "Damage", "levels": 34, "planned": 36, "level": 1955, "cost": 30_107_057.0, "cashAfter": 2_490_000.0,
                                                               "title": "Tier7-Wave1389"]))
        model.take(EventFacts(kind: "upgradeBought", fields: ["stat": "Health", "levels": 0, "planned": 5, "level": 1891, "cost": 0.0, "note": "the card shows Max"]))
        model.take(EventFacts(kind: "upgradeBought", fields: ["stat": "Damage", "levels": 61, "level": 2016, "cost": 46_966_863.0, "cashAfter": 745_400.0, "title": "Tier7-Wave1352"]))
        model.take(EventFacts(kind: "upgradeVisit", fields: ["preset": "Farm", "levels": 95, "cost": 77_073_920.0, "seconds": 29.3, "paused": true, "why": "export",
                                                              "waiting": "Damage, 132 more for $154.64M"]))
        model.take(EventFacts(kind: "statsSweep", fields: ["seconds": 46.0, "paused": true, "wavesSkipped": "179", "wavesNotShown": 177]))
        model.take(EventFacts(kind: "statsSweep", fields: ["seconds": 50.0, "paused": false]))
        #expect(model.upgrades.preset == "Farm")
        #expect(model.upgrades.rows.map { $0.stat } == ["Damage", "Health"])
        #expect(model.upgrades.rows[0].levels == 95)
        #expect(model.upgrades.rows[0].level == 2016)
        #expect(model.upgrades.rows[1].note == "the card shows Max")
        #expect(model.upgrades.levels == 95)
        #expect(model.upgrades.cash == 745_400)
        #expect(model.upgrades.waiting == "Damage, 132 more for $154.64M")
        #expect(model.pauses.visits == 1 && model.pauses.sweeps == 1)
        // A look at the cash by everyWaves that bought nothing: what it waits for and the cash, no visit.
        model.take(EventFacts(kind: "upgradeCheck", fields: ["why": "waves", "preset": "Farm", "cash": 1_200_000.0, "waiting": "Damage, 132 more for $154.64M",
                                                              "seconds": 1.4, "title": "Tier7-Wave1360"]))
        #expect(model.upgrades.cash == 1_200_000 && model.upgrades.cashWave == 1360)
        #expect(model.upgrades.visits == 1 && model.pauses.visits == 1)
        #expect(model.pauses.seconds == 75.3)
        #expect(model.gameSkipped == "179")
        #expect(model.battles.last?.upgradeLevels == 95)
        let text = sent(model, .upgrades)
        #expect(text.contains("Preset Farm") && text.contains("the card preset in use is Farm"))
        #expect(text.contains("Damage") && text.contains("+95") && text.contains("2016"))
        #expect(text.contains("waiting for: Damage, 132 more"))
        // The top panel says the same in a line.
        let panels = String(decoding: dashboardLine(model.dashPanels()), as: UTF8.self)
        #expect(panels.contains("Farm") && panels.contains("+95 levels"))
    }

    @Test func aRunsBattlesAreListed() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        model.take(EventFacts(kind: "battleEnded", fields: ["wave": 30, "killedBy": "Boss", "by": "GAME STATS"]))
        model.battleBegins()
        play(model, waves: 1...12)
        #expect(model.battles.map { $0.id } == [1, 2])
        #expect(model.battles[0].lastWave == 30 && model.battles[0].rows == 30)
        #expect(model.battles[0].endedBy == "Boss")
        #expect(model.battles[1].lastWave == 12 && model.battles[1].endedAt == nil)
        let text = sent(model, .battles)
        #expect(text.contains("at wave 30, Boss"))
        #expect(text.contains("under way"))
    }

    @Test func aRowTheSweepsDoNotKnowIsLeftOutOfTheCoins() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        for index in model.stats.indices {
            model.stats[index].more = ["Coins/Spotlight": "\(index).00M", "Coins/Snotlight": "\(index).00M", "?/Orbs": "\(index) [1.0%]", "Elsewhere/Thing": "1"]
        }
        // Before any sweep nothing is known, so everything stands.
        #expect(model.moreKeys == ["?/Orbs", "Coins/Snotlight", "Coins/Spotlight", "Elsewhere/Thing"])
        model.record(SweepRecord(wave: 40, sections: ["Coins": ["Spotlight": "40.00M", "Orbs": "0"]]))
        // "Snotlight" is no row of Coins; a section no sweep has seen has nothing to be held to.
        #expect(model.moreKeys == ["?/Orbs", "Coins/Spotlight", "Elsewhere/Thing"])
    }

    @Test func theCoinsRowsNameTheirSectionOnceInAColumnOfItsOwn() {
        #expect(sectionAndRow("Coins/Coins / Kill").section == "Coins" && sectionAndRow("Coins/Coins / Kill").row == "Coins / Kill")
        #expect(sectionAndRow("?/Orbs").section == "" && sectionAndRow("?/Orbs").row == "Orbs" && sectionAndRow("Orbs").row == "Orbs")
        let model = CaptureModel()
        play(model, waves: 1...40)
        for index in model.stats.indices {
            model.stats[index].more = ["Coins/Coins / Kill": "\(index).00K", "Coins/Coins Earned": "\(index).00M", "Killed With Effect Active/Orbs": "\(index) [1.0%]",
                                       "?/Spotlight": "\(index)"]
        }
        let blocks = model.dashView(DashShow(view: DashView.coins.rawValue)).blocks
        let table = blocks.first?.table ?? blocks.first?.children?.first?.table
        #expect(table?.cols.prefix(3).map { $0.title } == ["Section", "Row, as STATS writes it", "Now"])
        // Until 2026-12-25 each row was its whole path ("Killed With Effect Active/Orbs"). A row whose heading was
        // off the screenshot has no section to name.
        #expect(table?.rows.map { [$0.cells[0].t, $0.cells[1].t] } == [["", "Spotlight"], ["Coins", "Coins / Kill"], ["", "Coins Earned"], ["Killed With Effect Active", "Orbs"]])
    }

    @Test func aSectionIsSetOutAcrossItsPasses() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        var first = SweepRecord(wave: 10, sections: ["Coins": ["Coins Earned": "1.00M", "Black Hole": "0"]])
        first.at = Date(timeIntervalSince1970: 1_800_000_000)
        var second = SweepRecord(wave: 30, sections: ["Coins": ["Coins Earned": "4.00M", "Black Hole": "0"]])
        second.at = Date(timeIntervalSince1970: 1_800_000_000 + 1800)
        model.record(first)
        model.record(second)
        let rows = model.trend(section: "Coins")
        let earned = rows.first { $0.label == "Coins Earned" }
        #expect(earned?.first == "1.00M" && earned?.before == "1.00M" && earned?.now == "4.00M")
        #expect(earned?.gained == 3_000_000)
        #expect(earned?.perHour == 6_000_000)
        let text = sent(model, .trends)
        #expect(text.contains("Coins Earned") && text.contains("+3.00M") && text.contains("6.00M"))
    }

    @Test func aRunReadBackHasItsSweepsAndEventsInTheirPlaces() throws {
        let folder = NSTemporaryDirectory() + "towercollect-replay-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func row(_ wave: Int, second: Int) -> String {
            #"{"capturedAt":"2026-12-02T12-00-\#(String(format: "%02d", second))","tier":7,"panelWave":\#(wave),"complete":true,"reader":"match","enemies":{"Basic":{"chance":"70%"}},"#
                + #""stats":{"Total Enemies":"\#(wave * 40)","Summoned Enemies":"12"},"statsAt":"end","statsMore":{"Coins/Coins Earned":"\#(wave).00M"},"stale":\#(wave == 2),"headerWave":3}"#
        }
        try [row(1, second: 10), row(2, second: 20), row(3, second: 30)].joined(separator: "\n").write(toFile: folder + "/readings.jsonl", atomically: true, encoding: .utf8)
        try [#"{"at":"2026-12-02T12-00-15-500","kind":"adGems","claimed":1,"gemsBefore":10,"gemsAfter":16,"title":"Tier7-Wave1"}"#,
             #"{"at":"2026-12-02T12-00-16-000","kind":"screen","to":"battle"}"#,
             #"{"at":"2026-12-02T12-00-40-000","kind":"battleEnded","wave":3,"killedBy":"Ranged","by":"GAME STATS"}"#]
            .joined(separator: "\n").write(toFile: folder + "/events.jsonl", atomically: true, encoding: .utf8)
        try #"{"at":"2026-12-02T12-00-25-000","kind":"statsSweep","title":"Tier7-Wave2","sections":{"Battle Report":{"Coins Earned":"2.00M"}}}"#
            .write(toFile: folder + "/stats-sections.jsonl", atomically: true, encoding: .utf8)
        let steps = replaySteps(folder)
        // Every event is counted (`facts`), and the ones that are news are said as well (`event`).
        #expect(steps.map { $0.before.count } == [0, 3, 1])
        #expect(steps.last?.after.count == 2)
        #expect(steps[0].stats?.more == ["Coins/Coins Earned": "1.00M"])
        #expect(steps[1].wave.stale == 3)
        let model = CaptureModel()
        model.replaying = true
        steps.forEach(model.replay)
        #expect(model.gemsGained == 6)
        #expect(model.sweeps.first?.wave == 2)
        #expect(model.sweeps.first?.value("Battle Report", "Coins Earned") == "2.00M")
        #expect(model.events.last?.text == "The battle ended at wave 3, killed by Ranged")
        #expect(model.battles.count == 1)
        #expect(model.battles.first?.endedAt == 3)
        #expect(model.battles.first?.endedBy == "Ranged")
        #expect(model.battles.first?.coins == "3.00M")
        #expect(model.battles.first?.gems == 6)
        #expect(model.gemLog.adClaims == 1)
        #expect(model.sweeps.first?.at != nil)
        #expect(model.moreKeys == ["Coins/Coins Earned"])
    }
}
