// What the dashboard works out from the records it is given, and whether it fits its terminal.

import Foundation
import SwiftTUICLI
import SwiftTUIRuntime
import SwiftTUIViews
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
        #expect(model.events.contains { $0.text == "a new battle: Tier 1, wave 1" })
    }

    @Test func aNewBattlesGraphsStartAfreshAndTheRunsCountsCarryOn() {
        let model = CaptureModel()
        /// A battle as a --stats capture hands it over: each wave, then the count read as it ended.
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

    @Test func aCaptureThatSeesNoNewWaveGoesQuietThenStalls() {
        let model = CaptureModel()
        play(model, waves: 1...20, withStats: false)
        let last = model.lastWaveAt!
        model.now = last.addingTimeInterval(10)
        #expect(model.quiet.level == 0)
        // Waves have been eight seconds apart.
        model.now = last.addingTimeInterval(30)
        #expect(model.quiet.level == 1)
        model.now = last.addingTimeInterval(90)
        #expect(model.quiet.level == 2)
        model.replaying = true
        #expect(model.quiet.level == 0)
    }

    @Test func theLogPanelStaysWhereItWasScrolledTo() {
        let model = CaptureModel()
        model.logFilter = .readers
        model.log("          · W2 STATS read by vote: Basic")
        model.log("          · W3 STATS read by vote: Fast")
        model.logScroll = 1
        model.log("Getting ready…")
        #expect(model.logScroll == 1)
        model.log("          + the matcher learned 1 new STATS drawing: 2")
        #expect(model.logScroll == 2)
        #expect(model.shownLog.count == 3)
    }
}

/// The dashboard drawn once at a size, as lines of text.
@MainActor func draw(_ model: CaptureModel, _ width: Int, _ height: Int) -> [String] {
    let text = RenderOnce.render(DashboardView(fixedSize: CellSize(width: width, height: height)).environment(model), width: width, isStdoutTTY: false)
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
    return lines
}

@MainActor @Suite struct LayoutTests {
    /// Every view, at the sizes the layout is built for. (80 columns by 24 rows is known not to fit.)
    @Test(arguments: [(120, 34), (150, 44), (190, 60), (80, 30), (80, 48)])
    func everyViewFitsItsTerminal(width: Int, height: Int) {
        let model = CaptureModel()
        model.folder = "out/a-run"
        play(model, waves: 1...320)
        for line in ["04:19:28  T1 W    3 │ B 93 F  5", "          · W2 STATS read by vote: Basic, Fast"] { model.log(line) }
        // The rows read beside the counts, a pass through the whole list, and an event, so the
        // Coins and Battle stats views have something to draw.
        for index in model.stats.indices { model.stats[index].more = ["Coins/Coins Earned": String(format: "%.2fM", Double(index) / 4), "?/Orbs": "\(index) [12.3%]"] }
        let sections = Dictionary(uniqueKeysWithValues: (1...16).map { section in
            ("Section \(section)", Dictionary(uniqueKeysWithValues: (1...9).map { ("A row with a long name \($0)", "\($0).00M") }))
        })
        model.record(SweepRecord(wave: 300, sections: sections))
        model.record(GameEvent(text: "◆ +6 gems from the ad gems (703 now)", wave: 300, gems: 6, gemsNow: 703))
        // Every view, and each of the graphs a view has of its own.
        for (view, inner) in DashView.allCases.flatMap({ view in (0..<view.inner).map { (view.rawValue, $0) } }) {
            model.graph = view
            model.captureView = inner
            let lines = draw(model, width, height)
            #expect(lines.count <= height, "view \(view + 1) at \(width)x\(height) takes \(lines.count) rows")
            #expect(lines.allSatisfy { $0.count <= width }, "view \(view + 1) at \(width)x\(height) is wider than the terminal")
            #expect(lines.contains { $0.contains("THIS WAVE") })
            #expect(lines.contains { $0.contains("TOTAL ENEMIES") })
            #expect(lines.last?.contains("q stop") == true, "view \(view + 1) at \(width)x\(height) has lost its footer")
        }
    }

    @Test func theHealthStripMarksVotesIncompleteReadingsAndMissingWaves() {
        let model = CaptureModel()
        play(model, waves: 1...4, withStats: false)
        var odd = WaveRecord(tier: 1, wave: 5)
        odd.reader = "vote"
        model.record(odd)
        odd.wave = 6
        odd.reader = "glyph"
        odd.complete = false
        model.record(odd)
        // Wave 7 is never read.
        play(model, waves: 8...10, withStats: false)
        let health = model.health(cells: 100)
        #expect(health.waveInfo == [0, 0, 0, 0, 1, 2, 3, 0, 0, 0])
        #expect(health.waveInfoCounts == [7, 1, 1, 1, 0])
        #expect(health.from == 1)
        #expect(health.to == 10)
        // Squeezed to five cells, each takes the worst of its two waves.
        #expect(model.health(cells: 5).waveInfo == [0, 0, 2, 3, 0])
        model.graph = DashView.capture.rawValue
        model.captureView = 0
        #expect(draw(model, 120, 34).contains { $0.contains("1 incomplete") && $0.contains("1 no reading") })
    }

    @Test func aWaveTheGameSkippedIsNotAWaveTheReadersMissed() {
        let model = CaptureModel()
        play(model, waves: 1...3, withStats: false)
        // The title went from wave 3 to wave 6: the game never showed 4 and 5. Wave 7 it showed, and has no row.
        var after = WaveRecord(tier: 1, wave: 6)
        after.skippedBefore = 2
        model.record(after)
        var last = WaveRecord(tier: 1, wave: 8)
        last.skippedBefore = 0
        model.record(last)
        let health = model.health(cells: 100)
        #expect(health.waveInfo == [0, 0, 0, 4, 4, 0, 3, 0])
        #expect(health.waveInfoCounts == [5, 0, 0, 1, 2])
        #expect(model.skippedThisBattle == 2)
        #expect(model.unreadThisBattle == 1)
        // Squeezed, a cell shows what became of the waves that were shown.
        #expect(model.health(cells: 4).waveInfo == [0, 0, 0, 3])
        model.graph = DashView.capture.rawValue
        model.captureView = 0
        #expect(draw(model, 120, 34).contains { $0.contains("2 skipped by the game") })
        model.captureView = 5
        let lines = draw(model, 150, 44)
        #expect(lines.contains { $0.contains("2 the game never showed") })
        #expect(lines.contains { $0.contains("1 wave the game showed has no row") })
    }

    @Test func everyViewIsInAGroupAndEveryGroupHasAKey() {
        #expect(DashGroup.allCases.map { $0.key } == ["1", "2", "3", "4", "5"])
        #expect(DashGroup.allCases.flatMap { $0.views } == DashView.allCases)
        #expect(DashGroup.capture.views == [.capture])
        let model = CaptureModel()
        play(model, waves: 1...40)
        model.graph = DashView.upgrades.rawValue
        let wide = draw(model, 190, 60)
        #expect(wide.contains { $0.contains("3 Economy") && $0.contains("Coins") && $0.contains("Upgrades") && $0.contains("Gems") && $0.contains("5 Capture") })
        // A narrow terminal has the short names.
        #expect(draw(model, 80, 30).contains { $0.contains("3 Econ") && $0.contains("Buys") && $0.contains("5 Capt") })
    }

    @Test func theLastWavesShowWhatEachAddedNotTheChancesThatStand() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        let withCounts = draw(model, 150, 44)
        #expect(withCounts.contains { $0.contains("wave") && $0.contains("skip") && $0.contains("added") && $0.contains("Basic") && $0.contains("read by") })
        #expect(withCounts.contains { $0.contains("+40") && $0.contains("+28") })
        // Without the STATS tab there is nothing added to show: the chances are the table.
        let bare = CaptureModel()
        play(bare, waves: 1...40, withStats: false)
        #expect(draw(bare, 150, 44).contains { $0.contains("wave") && $0.contains("speed") && !$0.contains("added") && $0.contains("read by") })
    }

    @Test func theCapturesTimingsAreDrawnWhenARunHasThem() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        model.graph = DashView.capture.rawValue
        model.captureView = 2
        #expect(draw(model, 150, 44).contains { $0.contains("no times for its visits to WAVE INFO") })
        for index in model.waves.indices {
            model.waves[index].visitSeconds = 2.5
            model.waves[index].readSeconds = 3
            model.waves[index].learned = index / 10
        }
        #expect(draw(model, 150, 44).contains { $0.contains("away at WAVE INFO 2.5s") })
        model.captureView = 3
        #expect(draw(model, 150, 44).contains { $0.contains("screenshot to row 3.0s") })
        model.captureView = 4
        // (Drawn without a terminal, the arrow in the legend becomes a plain character.)
        #expect(draw(model, 150, 44).contains { $0.contains("drawings learned 0") && $0.contains("3 (own scale)") })
    }

    @Test func theSetUpScreenShowsItsChecklist() {
        let model = CaptureModel()
        model.note("✓ glyph templates loaded (9602 drawings)")
        model.note("! the game window is found, but the Wave Info panel is not showing.")
        let lines = draw(model, 120, 34)
        #expect(lines.contains { $0.contains("GETTING READY") })
        #expect(lines.contains { $0.contains("glyph templates loaded") })
        #expect(lines.contains { $0.contains("waiting for the first wave") })
    }

    @Test func theHelpAndTheWaveTableTakeTheGraphsPlace() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        model.showHelp = true
        #expect(draw(model, 150, 44).contains { $0.contains("pause the capture") })
        model.showHelp = false
        model.showDetail = true
        #expect(draw(model, 150, 44).contains { $0.contains("Tier 1, wave 40") })
    }

    @Test func staleTotalsAreMarked() {
        let model = CaptureModel()
        play(model, waves: 1...30)
        play(model, waves: 31...40, withStats: false)
        #expect(draw(model, 150, 44).contains { $0.contains("as of wave 30") })
    }

    @Test func aWholeNumberOfSummonedEnemiesIsShown() {
        // Only an abbreviated count ("1.12K") was shown once: a whole one was left out.
        let model = CaptureModel()
        play(model, waves: 1...10)
        var stats = StatsRecord(wave: 10)
        stats.take("Total Enemies", "400")
        stats.take("Summoned Enemies", "4329")
        model.record(stats)
        #expect(draw(model, 150, 44).contains { $0.contains("summoned 4,329") })
    }

    @Test func anAbbreviatedCountIsShownAsWritten() {
        let model = CaptureModel()
        play(model, waves: 1...10)
        var stats = StatsRecord(wave: 10)
        stats.take("Total Enemies", "1.31M")
        stats.take("Basic", "1.02M")
        model.record(stats)
        let lines = draw(model, 150, 44)
        #expect(lines.contains { $0.contains("1.31M") })
        #expect(!lines.contains { $0.contains("1,310,000") })
    }

    @Test func theCoinsViewShowsTheRowsReadBesideTheCounts() {
        let model = CaptureModel()
        play(model, waves: 1...60)
        for index in model.stats.indices {
            model.stats[index].more = ["Coins/Coins Earned": String(format: "%.2fM", Double(index + 1)), "?/Orbs": "\(index * 3) [12.3%]"]
        }
        // A heading misread for one wave makes a row of its own, which is not shown.
        model.stats[20].more["Total Enemies/Kanged"] = "17"
        #expect(model.moreKeys == ["?/Orbs", "Coins/Coins Earned"])
        #expect(model.moreGains("Coins/Coins Earned").allSatisfy { abs($0.value - 1_000_000) < 1 })
        #expect(model.moreNow("?/Orbs")?.gained == 150)
        model.graph = DashView.coins.rawValue
        let lines = draw(model, 150, 44)
        #expect(lines.contains { $0.contains("Coins/Coins Earned") && $0.contains("60.00M") && $0.contains("+50.00M") })
        #expect(lines.contains { $0.contains("Orbs") && $0.contains("177 [12.3%]") })
        #expect(lines.contains { $0.contains("Coins earned per wave, in M") })
        #expect(!lines.contains { $0.contains("Kanged") })
    }

    @Test func theBattleStatsViewShowsTheLastSweepWithoutItsOneOffNames() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        model.graph = DashView.battleStats.rawValue
        #expect(draw(model, 150, 44).contains { $0.contains("no pass through the whole STATS list") })
        let report = ["Coins Earned": "544.82M", "Coins Per Hour": "446.51M", "Cells Earned": "240", "Cells Per Hour": "197", "Game Time": "4h 55m 33s"]
        for wave in [100, 200, 300] {
            model.record(SweepRecord(wave: wave, sections: ["Battle Report": report, "Cash": ["Cash Earned": "$129.82M"]]))
        }
        model.record(SweepRecord(wave: 400, sections: ["Battle Report": report, "Cash": ["Cash Earned": "$129.82M", "Cash Farned": "$129 82M"]]))
        let lines = draw(model, 150, 44)
        #expect(lines.contains { $0.contains("at wave 400") && $0.contains("pass 4") })
        #expect(lines.contains { $0.contains("Cash Earned") && $0.contains("$129.82M") })
        #expect(!lines.contains { $0.contains("Cash Farned") })
        // The battle so far is also said beside the enemy totals.
        #expect(lines.contains { $0.contains("coins 544.82M (446.51M/h)") && $0.contains("cells 240 (197/h)") })
        // A new battle has made no pass yet.
        model.battleBegins()
        model.record(WaveRecord(tier: 1, wave: 1))
        #expect(model.sweeps.isEmpty)
    }

    @Test func aStalePanelIsMarked() {
        let model = CaptureModel()
        play(model, waves: 1...10, withStats: false)
        var wave = WaveRecord(tier: 1, wave: 11)
        wave.stale = 12
        model.record(wave)
        #expect(draw(model, 150, 44).contains { $0.contains("   11 ") && $0.contains("stale") })
    }
}

@MainActor @Suite struct EventTests {
    @Test func theEventsThatAreNewsAreSaid() {
        #expect(gameEvent("battleEnded", ["wave": 4321, "killedBy": "Boss", "by": "GAME STATS"])?.text == "the battle ended at wave 4321, killed by Boss")
        #expect(gameEvent("battleEnded", ["by": "main menu"])?.text == "the battle ended (main menu)")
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
        #expect(model.pauses.seconds == 75.3)
        #expect(model.gameSkipped == "179")
        #expect(model.battles.last?.upgradeLevels == 95)
        model.graph = DashView.upgrades.rawValue
        let lines = draw(model, 150, 44)
        #expect(lines.contains { $0.contains("preset Farm") && $0.contains("the card preset in use is Farm") })
        #expect(lines.contains { $0.contains("Damage") && $0.contains("+95") && $0.contains("2016") })
        #expect(lines.contains { $0.contains("waiting for: Damage, 132 more") })
        // The top panel says the same in a line.
        #expect(lines.contains { $0.contains("buys") && $0.contains("Farm") && $0.contains("+95 levels") })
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
        model.graph = DashView.battles.rawValue
        let lines = draw(model, 150, 44)
        // (Drawn without a terminal, the dash between a battle's waves becomes a plain character.)
        #expect(lines.contains { $0.contains("30") && $0.contains("at wave 30, Boss") })
        #expect(lines.contains { $0.contains("12") && $0.contains("under way") })
        #expect(lines.first?.contains("battle 2") == true)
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
        model.graph = DashView.trends.rawValue
        #expect(draw(model, 150, 44).contains { $0.contains("Coins Earned") && $0.contains("+3.00M") && $0.contains("6.00M") })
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
        #expect(model.events.last?.text == "the battle ended at wave 3, killed by Ranged")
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
