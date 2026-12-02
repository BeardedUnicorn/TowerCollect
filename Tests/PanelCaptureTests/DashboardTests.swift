// What the dashboard works out from the records it is given, and whether it fits its terminal.

import Foundation
import SwiftTUICLI
import SwiftTUIRuntime
import SwiftTUIViews
import Testing
@testable import tower_panel_capture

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

@MainActor @Suite struct LayoutTests {
    func draw(_ model: CaptureModel, _ width: Int, _ height: Int) -> [String] {
        let text = RenderOnce.render(DashboardView(fixedSize: CellSize(width: width, height: height)).environment(model), width: width, isStdoutTTY: false)
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return lines
    }

    /// Every view, at the sizes the layout is built for. (80 columns by 24 rows is known not to fit.)
    @Test(arguments: [(120, 34), (150, 44), (190, 60), (80, 30), (80, 48)])
    func everyViewFitsItsTerminal(width: Int, height: Int) {
        let model = CaptureModel()
        model.folder = "out/a-run"
        play(model, waves: 1...320)
        for line in ["04:19:28  T1 W    3 │ B 93 F  5", "          · W2 STATS read by vote: Basic, Fast"] { model.log(line) }
        // The seven views, then the Capture view's five graphs.
        for (view, inner) in (0..<7).map({ ($0, 0) }) + (0..<5).map({ (7, $0) }) {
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
        #expect(health.waveInfoCounts == [7, 1, 1, 1])
        #expect(health.from == 1)
        #expect(health.to == 10)
        // Squeezed to five cells, each takes the worst of its two waves.
        #expect(model.health(cells: 5).waveInfo == [0, 0, 2, 3, 0])
        model.graph = 7
        model.captureView = 0
        #expect(draw(model, 120, 34).contains { $0.contains("1 incomplete") && $0.contains("1 no reading") })
    }

    @Test func theCapturesTimingsAreDrawnWhenARunHasThem() {
        let model = CaptureModel()
        play(model, waves: 1...40)
        model.graph = 7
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
}
