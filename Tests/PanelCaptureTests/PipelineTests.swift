// A saved --stats run sent through the reading lanes again, as a driver would send it: each
// wave's Wave Info screenshot and its STATS screenshot, then word that the wave is over. What comes out of
// the writer has to be the waves the run recorded, in order, each with the STATS count read for it.
//
// Runs only when TOWER_FIXTURES names the run's folder (one written with --stats --save-all), and
// wants an optimised build, where the matcher takes hundredths of a second, not seconds:
//
//   TOWER_FIXTURES=$PWD/out/2026-11-30T04-18-41 swift test -c release -Xswiftc -enable-testing
//
// The screenshots are copied to a temporary folder first: nothing is written to the run's.

import Foundation
import Testing
@testable import tower_panel_capture

private let fixtures = ProcessInfo.processInfo.environment["TOWER_FIXTURES"]

@Suite(.serialized) struct PipelineTests {
    @Test(.enabled(if: fixtures != nil, "set TOWER_FIXTURES to a --stats run's folder"))
    func aSavedRunComesOutOfTheLanesAsItWasRecorded() throws {
        let source = try #require(fixtures)
        let names = try FileManager.default.contentsOfDirectory(atPath: source).filter { $0.hasSuffix(".png") && !$0.hasPrefix("look") }.sorted()
        try #require(names.contains { $0.hasSuffix("-stats.png") }, "\(source) has no STATS screenshots")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("panel-capture-lanes-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        options = Options()
        options.stats = true
        options.everyWave = true
        outDir = folder
        readerKind = "auto"
        watchedWave = nil
        watchedWaveWritten = false
        heldIncomplete = nil
        waitingRows = []
        finishedTrips = []
        statsByWave = [:]
        tripStats = [:]
        visitsUnderWay = []
        visitSeconds = [:]
        lastStats = nil

        var trip = 0
        for name in names {
            let copy = "\(folder)/\(name)"
            try FileManager.default.copyItem(atPath: "\(source)/\(name)", toPath: copy)
            let capturedAt = String(name.prefix(19))
            if name.hasSuffix("-stats.png") {
                pipeline.read(StatsJob(path: copy, capturedAt: capturedAt, name: name, trip: trip, crop: nil))
            } else {
                if trip > 0 { pipeline.finishTrip(trip) }
                trip += 1
                pipeline.read(WaveJob(path: copy, capturedAt: capturedAt, trip: trip))
            }
        }
        pipeline.drain()

        func rows(_ path: String) throws -> [[String: Any]] {
            try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline)
                .compactMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        }
        // The folder may hold only the first part of a run: the rows whose screenshots are there.
        let recorded = try rows("\(source)/readings.jsonl").filter { names.contains($0["file"] as? String ?? "") }
        let now = try rows("\(folder)/readings.jsonl")
        #expect(now.map { $0["panelWave"] as? Int } == recorded.map { $0["panelWave"] as? Int })
        for (before, after) in zip(recorded, now) {
            let wave = before["panelWave"] as? Int ?? -1
            #expect(after["complete"] as? Bool == before["complete"] as? Bool, "wave \(wave)")
            #expect(after["enemies"] as? [String: [String: String]] == before["enemies"] as? [String: [String: String]], "wave \(wave)")
            #expect(after["spawnRate"] as? Int == before["spawnRate"] as? Int, "wave \(wave)")
            // Every count the run had for a wave is there again. (A wave may now have one where
            // the run had none: a reading taken for the wave before joins the wave its title shows.)
            if let counts = before["stats"] as? [String: String] {
                #expect(after["stats"] as? [String: String] == counts, "wave \(wave)")
            }
        }
    }
}
