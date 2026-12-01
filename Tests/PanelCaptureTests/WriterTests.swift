// The writer: one row per wave, each with its wave's STATS reading, in wave order whatever order
// the readers finish in.

import Foundation
import Testing
@testable import tower_panel_capture

extension SharedStateTests {
@Suite struct WriterTests {
    /// A fresh folder to write to, and the recording state as a run starts with it.
    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("panel-capture-tests-\(UUID().uuidString)").path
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

    func see(_ reading: Reading, trip: Int?) {
        recordOncePerWave(reading, capturedAt: "2026-01-01T00-00-00", path: "\(outDir)/w\(reading.panelWave!)-\(UUID().uuidString).png", trip: trip)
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
}
}
