// The writer: one row per wave, each with its wave's STATS reading, in wave order whatever order
// the readers finish in.

import Foundation
import Testing
@testable import tower_panel_capture

@Suite(.serialized) struct WriterTests {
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
        #expect(row["statsVisitSeconds"] as? Double == 2.5)
        #expect(row["learned"] as? Int != nil)
    }

    @Test func theEndOfTheRunWritesWhatIsHeldAndWaiting() {
        see(wave(3), trip: 1)
        see(wave(4, complete: false), trip: 2)
        flushHeld()
        writeReadyRows(force: true)
        #expect(written() == ["W3", "W4 incomplete"])
    }
}
