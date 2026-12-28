// The writer: one row per wave, each with its wave's STATS reading, in wave order whatever order
// the readers finish in.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

extension SharedStateTests {
@Suite struct WriterTests {
    /// A fresh folder to write to, and the recording state as a run starts with it.
    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        options = Options()
        options.keepAll = true
        outDir = folder
        watchedWave = nil
        watchedWaveWritten = false
        heldIncomplete = nil
        waitingRows = []
        finishedTrips = []
        statsByWave = [:]
        statsMeta = [:]
        tripSeconds = [:]
        tripEndedAt = [:]
        tripPassedOver = [:]
        rowsWithoutStats = [:]
        lateStatsSaid = false
        unconfirmedCount = nil
        stoppedTrips = []
        battlesWritten = 1
        lastRowWave = nil
        battlesApartSaid = nil
        lastRowContext = nil
        statsBattle = 1
        lastStatsWave = nil
        rowsWritten = 0
        tripStats = [:]
        visitsUnderWay = []
        visitSeconds = [:]
        lastSignature = nil
        previousUnkept = nil
        count = 0
    }

    func wave(_ number: Int, complete: Bool = true) -> Reading {
        var reading = waveThree()
        reading.panelWave = number
        if !complete { reading.healthSkips = nil }
        return reading
    }

    func stats(_ wave: Int, total: Int) -> StatsReading {
        var reading = StatsReading()
        reading.tier = 1
        reading.wave = wave
        for name in statNames { reading.texts[name] = "0" }
        reading.texts["Total Enemies"] = String(total)
        reading.texts["Basic"] = String(total)
        return reading
    }

    /// `battle`: the battle the driver counted when it took the screenshot.
    func see(_ reading: Reading, trip: Int?, battle: Int? = nil) {
        recordOncePerWave(reading, capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w\(reading.panelWave!)-\(UUID().uuidString).png", trip: trip,
                          context: RowContext(battle: battle))
    }

    /// The rows written so far: each wave, whether it was complete, and its STATS total.
    func written() -> [String] {
        guard let text = try? String(contentsOfFile: jsonPath, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map { line in
            let row = (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]) ?? [:]
            let total = (row["stats"] as? [String: String])?["Total Enemies"]
            return "W\(row["panelWave"] as? Int ?? -1)" + (row["complete"] as? Bool == true ? "" : " incomplete") + (total.map { " total \($0)" } ?? "")
        }
    }

    /// 2026-12-16 13:21: the first battle ended at wave 1, and the next was first read at wave 2.
    /// No wave fell, and both rows said battle 1.
    @Test func aBattleBegunAfterAnEndIsANewOneThoughItsFirstRowIsNoLower() {
        see(wave(1), trip: nil, battle: 1)
        var context = RowContext(battle: 2)
        context.begunAfterEnd = true
        recordOncePerWave(wave(2), capturedAt: "2026-01-01T00-01-00", path: "\(outDir)/w2.png", trip: nil, context: context)
        recordOncePerWave(wave(3), capturedAt: "2026-01-01T00-02-00", path: "\(outDir)/w3.png", trip: nil, context: context)
        #expect(rows().map { $0["battle"] as? Int } == [1, 2, 2])
        #expect(rows().allSatisfy { $0["driverBattle"] == nil })
    }

    /// A battle that ended at wave 1 is followed by one whose first row is wave 1 too: by the tier and the wave
    /// alone that row was a second look at a wave already written, and was dropped with its picture.
    @Test func theFirstRowOfABattleIsWrittenThoughTheLastRowWasOfItsTierAndWave() {
        see(wave(1), trip: nil, battle: 1)
        var context = RowContext(battle: 2)
        context.begunAfterEnd = true
        recordOncePerWave(wave(1), capturedAt: "2026-01-01T00-01-00", path: "\(outDir)/again.png", trip: nil, context: context)
        recordOncePerWave(wave(2), capturedAt: "2026-01-01T00-02-00", path: "\(outDir)/w2.png", trip: nil, context: context)
        #expect(rows().map { $0["panelWave"] as? Int } == [1, 1, 2])
        #expect(rows().map { $0["battle"] as? Int } == [1, 2, 2])
        // A second look at the same wave of the same battle is still one row.
        recordOncePerWave(wave(2), capturedAt: "2026-01-01T00-02-30", path: "\(outDir)/w2b.png", trip: nil, context: context)
        #expect(rows().count == 3)
    }

    /// stats.csv counts a battle by a lower wave alone: one the rows count with no wave lower left its lines
    /// one behind to the run's end.
    @Test func statsLinesSayTheRowsBattleAfterABattleBegunWithNoLowerWave() throws {
        see(wave(1), trip: 1, battle: 1)
        statsRead(stats(1, total: 10), trip: 1, capturedAt: "t", name: "n", path: nil)
        tripFinished(1)
        var context = RowContext(battle: 2)
        context.begunAfterEnd = true
        recordOncePerWave(wave(2), capturedAt: "2026-01-01T00-01-00", path: "\(outDir)/w2.png", trip: 2, context: context)
        statsRead(stats(2, total: 5), trip: 2, capturedAt: "t", name: "n", path: nil)
        tripFinished(2)
        recordOncePerWave(wave(3), capturedAt: "2026-01-01T00-02-00", path: "\(outDir)/w3.png", trip: 3, context: context)
        statsRead(stats(3, total: 9), trip: 3, capturedAt: "t", name: "n", path: nil)
        tripFinished(3)
        let header = statsCsvHeader.split(separator: ",").map(String.init)
        let battle = try #require(header.firstIndex(of: "battle"))
        let column = try String(contentsOfFile: statsCsvPath, encoding: .utf8).split(whereSeparator: \.isNewline)
            .map { String($0.split(separator: ",", omittingEmptySubsequences: false)[battle]) }
        #expect(column.last == "2")
    }

    /// A title misread lower is no end: the driver counts a battle, and the rows do not follow it.
    @Test func aBattleTheDriverCountedWithNoEndDoesNotMoveTheRows() {
        see(wave(5), trip: nil, battle: 1)
        see(wave(6), trip: nil, battle: 2)
        #expect(rows().map { $0["battle"] as? Int } == [1, 1])
        #expect(rows().last?["driverBattle"] as? Int == 2)
    }

    /// 2026-12-08 23:55 and 2026-12-18 20:07: as a tournament ends, the title of its last wave says
    /// the farm's tier.
    @Test func aTournamentsLastRowKeepsTheTiersOfTheRowsBefore() {
        func at(_ tier: Int, _ number: Int, league: Int?) {
            var reading = wave(number)
            reading.tier = tier
            var context = RowContext(tournament: league != nil, battle: 1)
            context.tournamentTier = league
            recordOncePerWave(reading, capturedAt: "2026-01-01T00-00-0\(number)", path: "\(outDir)/t\(number).png", trip: nil, context: context)
        }
        at(5, 1, league: 5)
        at(7, 2, league: 5)
        #expect(rows().map { $0["tier"] as? Int } == [5, 5])
        #expect(rows().last?["tierRead"] as? Int == 7)
        // A farm's own change of tier is left.
        at(7, 3, league: nil)
        #expect(rows().last?["tier"] as? Int == 7)
    }

    @Test func aRowWaitsForItsWavesStats() {
        see(wave(3), trip: 1)
        #expect(written() == [])
        statsArrived(stats(3, total: 42), trip: 1, final: true)
        #expect(written() == ["W3 total 42"])
    }

    @Test func rowsAreWrittenInWaveOrderWhateverOrderTheStatsFinishIn() {
        see(wave(3), trip: 1)
        see(wave(4), trip: 2)
        statsArrived(stats(4, total: 71), trip: 2, final: true)
        #expect(written() == [])
        statsArrived(stats(3, total: 42), trip: 1, final: true)
        #expect(written() == ["W3 total 42", "W4 total 71"])
    }

    @Test func aVisitThatSendsNothingLetsItsRowGo() {
        see(wave(3), trip: 1)
        tripFinished(1)
        #expect(written() == ["W3"])
    }

    @Test func aReadingWithNoVisitIsWrittenAtOnce() {
        see(wave(3), trip: nil)
        #expect(written() == ["W3"])
    }

    @Test func anIncompleteStatsReadingThatIsNotTheLastKeepsTheRowWaiting() {
        see(wave(3), trip: 1)
        var poor = stats(3, total: 42)
        poor.texts["Rays"] = nil
        statsArrived(poor, trip: 1, final: false)
        #expect(written() == [])
        statsArrived(stats(3, total: 44), trip: 1, final: true)
        #expect(written() == ["W3 total 44"])
    }

    @Test func aWaveThatNeverReadsCompletelyIsWrittenWhenTheNextBegins() {
        see(wave(3, complete: false), trip: 1)
        tripFinished(1)
        #expect(written() == [])
        see(wave(4), trip: 2)
        tripFinished(2)
        #expect(written() == ["W3 incomplete", "W4"])
    }

    @Test func aLaterCompleteLookReplacesTheIncompleteOne() {
        see(wave(3, complete: false), trip: 1)
        see(wave(3), trip: 1)
        see(wave(3), trip: 1)
        tripFinished(1)
        #expect(written() == ["W3"])
    }

    @Test func aStatsReadingJoinsOnlyItsOwnWave() {
        // The visit made for wave 3 found the title already on wave 4.
        see(wave(3), trip: 1)
        statsArrived(stats(4, total: 71), trip: 1, final: true)
        #expect(written() == ["W3"])
        see(wave(4), trip: 2)
        tripFinished(2)
        #expect(written() == ["W3", "W4 total 71"])
    }

    /// The rows written so far, as objects.
    func rows() -> [[String: Any]] {
        guard let text = try? String(contentsOfFile: jsonPath, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) ?? [:] }
    }

    /// The battle's last count did not read completely (its gap above the type rows was new), and
    /// ROUND STATS says the same Total Enemies of the same wave: it is written for its row, marked so.
    @Test func aLastCountRoundStatsSaysIsRightIsWritten() {
        see(wave(1644), trip: 1)
        var last = stats(1644, total: 176_618)
        last.texts["Rays"] = nil
        statsArrived(last, trip: 1, final: true)
        #expect(written() == ["W1644"])
        confirmLastCount(total: 176_617, wave: 1644)
        #expect(rows().count == 1)
        statsArrived(last, trip: 2, final: true)
        confirmLastCount(total: 176_618, wave: 1643)
        #expect(rows().count == 1)
        statsArrived(last, trip: 3, final: true)
        confirmLastCount(total: 176_618, wave: 1644)
        let late = rows().last ?? [:]
        #expect(late["kind"] as? String == "lateStats" && late["confirmedBy"] as? String == "roundStats" && late["wave"] as? Int == 1644)
        #expect((late["stats"] as? [String: String])?["Total Enemies"] == "176618")
        // Once only, and a complete count after it puts it by.
        confirmLastCount(total: 176_618, wave: 1644)
        #expect(rows().count == 2)
    }

    /// A count that came late is written with its row names folded, as a row's are.
    @Test func aLateCountsNamesAreFolded() {
        var late = stats(7, total: 70)
        late.more = ["Damage/Urbs": "148.74q"]
        let line = lateStatsLine(late, battle: 1, tier: 6, wave: 7, statsAt: "", waveSeconds: nil)
        let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]) ?? [:]
        #expect(object["statsMore"] as? [String: String] == ["Damage/Orbs": "148.74q"])
        #expect((object["statsMoreRaw"] as? [String: String])?["Damage/Urbs"] == "Damage/Orbs")
    }

    /// The run stops part way through a wave: its row says its count is not the wave's end.
    @Test func aCountTakenAsTheRunStopsIsMarkedSo() {
        see(wave(3), trip: 1)
        statsArrived(stats(3, total: 42), trip: 1, final: true)
        see(wave(4), trip: 2)
        statsArrived(stats(4, total: 50), trip: 2, final: false)
        finishEveryTrip()
        flushHeld()
        writeReadyRows(force: true)
        #expect(rows().map { $0["statsAt"] as? String } == ["end", "stop"])
    }

    @Test func aCountTheBattleBeforeLeftBehindIsNotThisBattles() {
        // The first battle ended on wave 7 with its count read and its row never written.
        see(wave(6), trip: 6)
        tripFinished(6)
        statsArrived(stats(7, total: 500), trip: 7, final: true)
        // The next battle, on the same tier, comes to wave 7 with no count of its own.
        see(wave(1), trip: 8)
        tripFinished(8)
        see(wave(7), trip: 14)
        tripFinished(14)
        #expect(written() == ["W6", "W1", "W7"])
        #expect(rows().map { $0["battle"] as? Int } == [1, 2, 2])
    }

    // The run of 2026-12-05 23:51: a battle started outside the tool went on as battle 1 in every
    // event, while its rows said 2. A row says the driver's battle beside its own where they differ.
    @Test func aRowSaysTheDriversBattleWhereItIsNotItsOwn() {
        for (trip, number) in [(1, 10), (2, 11), (3, 1), (4, 2)] {
            see(wave(number), trip: trip, battle: 1)
            tripFinished(trip)
        }
        #expect(rows().map { $0["battle"] as? Int } == [1, 1, 2, 2])
        #expect(rows().map { $0["driverBattle"] as? Int } == [nil, nil, 1, 1])
    }

    @Test func aRowWhoseBattleTheDriverAlsoCountedSaysNoOther() {
        for (trip, number, battle) in [(1, 10, 1), (2, 11, 1), (3, 1, 2)] {
            see(wave(number), trip: trip, battle: battle)
            tripFinished(trip)
        }
        #expect(rows().map { $0["battle"] as? Int } == [1, 1, 2])
        #expect(rows().allSatisfy { $0["driverBattle"] == nil })
    }

    @Test func aRowSaysWhenItsCountWasTakenAndHowLongTheWaveWas() {
        see(wave(3), trip: 1)
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "2026-01-01T00-00-07", name: "2026-01-01T00-00-07-250-stats.png", path: nil)
        tripFinished(1, seconds: 7.512)
        let row = rows().first ?? [:]
        #expect(row["statsCapturedAt"] as? String == "2026-01-01T00-00-07-250")
        #expect(row["waveSeconds"] as? Double == 7.51)
        #expect(row["battle"] as? Int == 1)
        #expect(row["wavesSkippedBefore"] == nil)
    }

    // The run of 2026-12-03 had two battles, and its CSVs did not say which a line was of.
    @Test func theCsvsSayWhichBattleALineIsOf() throws {
        #expect(csvHeader.hasSuffix(",battle") && statsCsvHeader.contains(",battle,"))
        for (trip, number) in [(1, 7), (2, 8), (3, 2)] {
            see(wave(number), trip: trip)
            statsRead(stats(number, total: 40 + trip), trip: trip, capturedAt: "t", name: "n", path: nil)
            tripFinished(trip)
        }
        func lastColumn(_ path: String) throws -> [String] {
            try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline).map { String($0.split(separator: ",", omittingEmptySubsequences: false).last ?? "") }
        }
        #expect(try lastColumn(csvPath).suffix(3) == ["1", "1", "2"])
        // stats.csv has the film's wave and why a count is incomplete after it (2026-12-14).
        let header = statsCsvHeader.split(separator: ",").map(String.init)
        let battle = try #require(header.firstIndex(of: "battle"))
        let column = try String(contentsOfFile: statsCsvPath, encoding: .utf8).split(whereSeparator: \.isNewline)
            .map { String($0.split(separator: ",", omittingEmptySubsequences: false)[battle]) }
        #expect(column == ["battle", "1", "1", "2"])
    }

    /// Every line of readings.jsonl, rows and late counts alike.
    func lines() -> [[String: Any]] {
        guard let text = try? String(contentsOfFile: jsonPath, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }

    // 2026-12-03: the STATS lane fell minutes behind, 123 rows were written when their wait ran
    // out, and the counts that came later were dropped (and the waves' lengths with them).
    @Test func aCountThatComesAfterItsRowIsWrittenAsALineOfItsOwn() {
        var row = Row(reading: wave(3), capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w3.png", trip: 1)
        row.queuedAt = Date().addingTimeInterval(-longestWaitForStats - 1)
        // The wave's length comes straight from the driver, ahead of the wave's screenshots, and
        // the wait for its count is counted from then.
        tripLasted(1, seconds: 7.512)
        tripEndedAt[1] = Date().addingTimeInterval(-longestWaitForStats - 1)
        queue(row)
        #expect(lines().count == 1)
        #expect(lines()[0]["stats"] == nil)
        #expect(lines()[0]["waveSeconds"] as? Double == 7.51)
        // The lane gets to the wave's count at last.
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "2026-01-01T00-00-07", name: "2026-01-01T00-00-07-250-stats.png", path: nil)
        tripFinished(1)
        let late = lines().last ?? [:]
        #expect(lines().count == 2)
        #expect(late["kind"] as? String == "lateStats")
        #expect(late["battle"] as? Int == 1 && late["tier"] as? Int == 1 && late["wave"] as? Int == 3)
        #expect((late["stats"] as? [String: String])?["Total Enemies"] == "42")
        #expect(late["statsCapturedAt"] as? String == "2026-01-01T00-00-07-250")
        // Not a row to whoever reads rows by their wave.
        #expect(late["panelWave"] == nil)
        // And it does not wait to be given to a later wave of the same number.
        #expect(statsByWave.isEmpty)
        // A replay puts it back with its row.
        let run = loadRun(outDir)
        #expect(run.count == 1)
        #expect(run[0].stats?.wave == 3)
    }

    @Test func aRowSaysHowManyWavesTheTitleJumpedOver() {
        see(wave(3), trip: 1)
        tripFinished(1)
        recordOncePerWave(wave(6), capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w6.png", trip: 2, readerSeconds: 0.0314, skippedBefore: 2)
        tripFinished(2)
        #expect(rows().map { $0["wavesSkippedBefore"] as? Int } == [nil, 2])
        #expect(rows().last?["readerSeconds"] as? Double == 0.031)
        // Wave numbers that went by while the tool was away are said apart.
        recordOncePerWave(wave(9), capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w9.png", trip: 3, unseenBefore: 2)
        tripFinished(3)
        #expect(rows().last?["wavesUnseenBefore"] as? Int == 2)
        #expect(rows().last?["wavesSkippedBefore"] == nil)
        #expect(loadRun(outDir).last?.wave.unseenBefore == 2)
        #expect(waveAccount(rows: 80, shown: 80, notShown: 20, unseen: 3, held: 0, ran: 600, stats: true).first?.contains("3 more went by while the capture was away") == true)
    }

    @Test func aRowSaysHowManyWavesAfterItWerePassedOver() {
        see(wave(3), trip: 1)
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "t", name: "n", path: nil)
        tripLasted(1, seconds: 10.9, passedOver: 1)
        tripFinished(1)
        see(wave(5), trip: 2)
        tripLasted(2, seconds: 5.5)
        tripFinished(2)
        #expect(rows().map { $0["wavesPassedOver"] as? Int } == [1, nil])
        #expect(rows().first?["waveSeconds"] as? Double == 10.9)
        #expect(rows().allSatisfy { $0["wavesSkippedBefore"] == nil && $0["wavesUnseenBefore"] == nil })
        let run = loadRun(outDir)
        #expect(run.map { $0.wave.passedOver } == [1, nil])
        #expect(run.first?.stats?.lastWave == 4)
        // Nothing is kept of a trip whose row is out.
        #expect(tripPassedOver.isEmpty)
        let account = waveAccount(rows: 60, shown: 80, notShown: 0, passedOver: 20, held: 0, ran: 600, stats: true)
        #expect(account == ["60 waves written. 20 passed over, to keep the game at its speed or for a perk to be read."])
    }

    /// A lean battle's row waits for its trip, which ends only at the next film many waves on, and
    /// then for its count: it is not written without one when it has waited 90 seconds.
    @Test func aLeanRowWaitsForItsTripAndItsCount() {
        var row = Row(reading: wave(3), capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w3.png", trip: 1)
        row.context.lean = true
        row.queuedAt = Date().addingTimeInterval(-6 * 60)
        queue(row)
        #expect(lines().isEmpty)
        // The next film: the trip is said to have ended, and its count comes a moment later.
        tripLasted(1, seconds: 360, passedOver: 49)
        writeReadyRows()
        #expect(lines().isEmpty)
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "t", name: "n", path: nil)
        tripFinished(1)
        #expect(lines().count == 1)
        #expect((lines()[0]["stats"] as? [String: String])?["Total Enemies"] == "42" && lines()[0]["wavesPassedOver"] as? Int == 49)
    }

    /// And a count that comes after its row says so in its own line.
    @Test func aLateCountSaysTheWavesPassedOverToo() {
        var row = Row(reading: wave(3), capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w3.png", trip: 1)
        row.queuedAt = Date().addingTimeInterval(-longestWaitForStats - 1)
        queue(row)
        #expect(lines().first?["wavesPassedOver"] == nil)
        tripLasted(1, seconds: 10.9, passedOver: 1)
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "t", name: "n", path: nil)
        tripFinished(1)
        #expect(lines().last?["kind"] as? String == "lateStats")
        #expect(lines().last?["wavesPassedOver"] as? Int == 1)
        let run = loadRun(outDir)
        #expect(run.first?.wave.passedOver == 1 && run.first?.stats?.lastWave == 4)
    }

    @Test func theRunsWavesAreAccountedForAtItsEnd() {
        #expect(waveAccount(rows: 0, shown: 0, notShown: 0, held: 0, ran: 10, stats: true).isEmpty)
        #expect(waveAccount(rows: 5, shown: 5, notShown: 0, held: 0, ran: 10, stats: false).isEmpty)
        #expect(waveAccount(rows: 80, shown: 80, notShown: 20, held: 0, ran: 600, stats: true)
                == ["80 waves written. 20 wave numbers the game never showed (the Wave Skip card)."])
        let lost = waveAccount(rows: 78, shown: 80, notShown: 0, held: 90, ran: 600, stats: true)
        #expect(lost.count == 2)
        #expect(lost[0].contains("2 waves the game showed have no row."))
        #expect(lost[1] == "The game stood paused for the capture 1m 30s of 10m 0s (15%): sweeps of STATS and visits to the upgrade panel.")
    }

    @Test func aRowWaitsForItsVisitToBeTimedAndCarriesTheTime() throws {
        visitBegan(1)
        see(wave(3), trip: 1)
        statsArrived(stats(3, total: 42), trip: 1, final: true)
        #expect(written() == [])
        visitEnded(1, seconds: 2.5)
        #expect(written() == ["W3 total 42"])
        let line = try String(contentsOfFile: jsonPath, encoding: .utf8)
        let row = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(row["tabVisitSeconds"] as? Double == 2.5)
        #expect(row["statsAt"] as? String == "end")
        #expect(row["learned"] as? Int != nil)
    }

    @Test func theLastCompleteReadingOfAWaveIsTheOneWritten() throws {
        see(wave(3), trip: 1)
        statsArrived(stats(3, total: 42), trip: 1, final: false)
        statsArrived(stats(3, total: 50), trip: 1, final: false)
        statsArrived(stats(3, total: 61), trip: 1, final: false)
        #expect(written() == [])
        tripFinished(1)
        #expect(written() == ["W3 total 61"])
        // stats.csv has the one line, for the reading that was kept.
        let lines = try String(contentsOfFile: statsCsvPath, encoding: .utf8).split(whereSeparator: \.isNewline)
        #expect(lines.count == 2)
        #expect(lines[1].contains(",61,"))
    }

    @Test func anIncompleteLastReadingDoesNotReplaceACompleteOne() {
        see(wave(3), trip: 1)
        statsArrived(stats(3, total: 50), trip: 1, final: false)
        var poor = stats(3, total: 61)
        poor.texts["Rays"] = nil
        statsArrived(poor, trip: 1, final: true)
        #expect(written() == ["W3 total 50"])
    }

    @Test func aScreenshotThatIsNotKeptIsDeleted() throws {
        options.keepAll = true
        func shot(_ name: String) -> String {
            let path = "\(outDir)/\(name)"
            FileManager.default.createFile(atPath: path, contents: Data())
            return path
        }
        let first = shot("a-stats.png"), second = shot("b-stats.png"), third = shot("c-stats.png")
        var poor = stats(3, total: 70)
        poor.texts["Rays"] = nil
        statsRead(stats(3, total: 42), trip: 1, capturedAt: "", name: "a-stats.png", path: first)
        statsRead(stats(3, total: 50), trip: 1, capturedAt: "", name: "b-stats.png", path: second)
        statsRead(poor, trip: 1, capturedAt: "", name: "c-stats.png", path: third)
        tripFinished(1)
        #expect(!FileManager.default.fileExists(atPath: first))
        #expect(FileManager.default.fileExists(atPath: second))
        #expect(!FileManager.default.fileExists(atPath: third))
    }

    @Test func theEndOfTheRunWritesWhatIsHeldAndWaiting() {
        see(wave(3), trip: 1)
        see(wave(4, complete: false), trip: 2)
        statsArrived(stats(4, total: 71), trip: 2, final: false)
        finishEveryTrip()
        flushHeld()
        writeReadyRows(force: true)
        #expect(written() == ["W3", "W4 incomplete total 71"])
    }

    @Test func aLineIsAddedAfterWhatTheFileHas() throws {
        let path = "\(outDir)/lines.txt"
        append("one", to: path)
        append("two", to: path)
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "one\ntwo\n")
    }

    /// A file that cannot be opened was once taken for one that is not there, and made anew with
    /// the one line: everything it held was gone.
    @Test func aFileThatCannotBeOpenedIsNotWrittenOver() throws {
        let path = "\(outDir)/kept.txt"
        try "one\ntwo\n".write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
        append("three", to: path)
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "one\ntwo\n")
    }

    @Test func aLineForAFolderThatIsNotThereIsNotACrash() {
        append("one", to: "\(outDir)/no-such-folder/lines.txt")
        #expect(!FileManager.default.fileExists(atPath: "\(outDir)/no-such-folder/lines.txt"))
    }

    /// One byte that is not UTF-8 once dropped the whole file: a run's readings, or its log.
    @Test func aFileWithABadByteIsStillRead() throws {
        let path = "\(outDir)/readings.jsonl"
        var data = Data("{\"wave\":1}\n".utf8)
        data.append(contentsOf: [0xFF, 0x0A])
        data.append(Data("{\"wave\":2}\n".utf8))
        try data.write(to: URL(fileURLWithPath: path))
        let lines = textOfFile(path)?.split(separator: "\n").map(String.init)
        #expect(lines == ["{\"wave\":1}", "\u{FFFD}", "{\"wave\":2}"])
        #expect(textOfFile("\(outDir)/none.jsonl") == nil)
    }

    /// A picture is written whole under another name and put in place, even over itself (a crop
    /// rewrites its own screenshot); nothing is left beside it.
    @Test func aPictureRewrittenInPlaceIsWholeAndLeavesNothingBeside() throws {
        let folder = "\(outDir)/pictures"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let path = "\(folder)/shot.png"
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        #expect(writePNG(try #require(context.makeImage()), to: path))
        cropFile(path, to: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        let image = try #require(loadImage(path))
        #expect(image.width == 20 && image.height == 20)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["shot.png"])
        #expect(!writePNG(image, to: "\(folder)/no-such-folder/shot.png"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["shot.png"])
    }
}
}
