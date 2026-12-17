// A saved run (one that drove the game) sent through the reading lanes again, as a driver would send it: each
// wave's Wave Info screenshot and its STATS screenshot, then word that the wave is over. What comes out of
// the writer has to be the waves the run recorded, in order, each with the STATS count read for it.
//
// Runs only when TOWER_FIXTURES names the run's folder (one written with --save-all), and
// wants an optimised build, where the matcher takes hundredths of a second, not seconds:
//
//   TOWER_FIXTURES=$PWD/out/2026-11-30T04-18-41 swift test -c release -Xswiftc -enable-testing
//
// The screenshots are copied to a temporary folder first: nothing is written to the run's.

import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import towercollect

private let fixtures = ProcessInfo.processInfo.environment["TOWER_FIXTURES"]

extension SharedStateTests {
@Suite struct PipelineTests {
    /// A fresh folder to write to, and the state a driven run starts with.
    private func freshRun() throws -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-lanes-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        options = Options()
        options.stats = true
        options.everyWave = true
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
        battlesWritten = 1
        lastRowWave = nil
        rowsWritten = 0
        tripStats = [:]
        visitsUnderWay = []
        visitSeconds = [:]
        lastSignature = nil
        previousUnkept = nil
        count = 0
        lastStats = nil
        statsGap = UntypedGap()
        return folder
    }

    /// Needs no saved run: a wave whose WAVE INFO could not be screenshotted. Its STATS reading
    /// must not wait for a Wave Info reading that will never come, and what was read goes to
    /// stats.csv when the wave is over.
    @Test func aWaveWithNoWaveInfoIsReadAndWrittenWithoutWaitingForIt() throws {
        let folder = try freshRun()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        // A screen with words on it and none of the section's rows.
        recogniser.replace { _, _, _, _ in [Word(text: "Basic", box: CGRect(x: 0.1, y: 0.5, width: 0.1, height: 0.02))] }
        defer { recogniser.replace() }
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let blank = try #require(context.makeImage())
        // The first reading loads the templates, and settles what a player's learned file beside
        // the package has waiting: ten seconds in a build that is not optimised, twenty and more
        // with such a file. That is not the wait this test is about, so it is done before the clock
        // starts. (With it inside, the test failed wherever a learned file was.)
        if matcherAvailable { _ = glyphTemplates() }
        let began = Date()
        pipeline.noWaveInfo(for: 1)
        pipeline.read(StatsJob(path: "\(folder)/one-stats.png", capturedAt: "2026-01-01T00-00-00", name: "one-stats.png", trip: 1, crop: nil, image: blank))
        pipeline.finishTrip(1)
        pipeline.drain()
        // (The lane waits up to twenty seconds for a wave's Wave Info reading.)
        #expect(Date().timeIntervalSince(began) < 10)
        let lines = try String(contentsOfFile: statsCsvPath, encoding: .utf8).split(whereSeparator: \.isNewline)
        #expect(lines.count == 2)
        #expect(lines.last?.contains("one-stats.png") == true)
        #expect(lines.last?.split(separator: ",", omittingEmptySubsequences: false).dropFirst(4).first == "no")
        // It did not read completely, so its screenshot is kept: it is then the only record.
        #expect(FileManager.default.fileExists(atPath: "\(folder)/one-stats.png"))
    }

    /// With the recogniser hung, what the writer still has to write is waited for all the same.
    @Test func theLastRowsAreWrittenWithTheRecogniserHung() throws {
        let folder = try freshRun()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let lanes = ReadPipeline(), written = Atomic<Bool>(false)
        lanes.writer.async { Thread.sleep(forTimeInterval: 1.3) }
        lanes.writer.async { written.store(true, ordering: .relaxed) }
        lanes.drain(hung: { true })
        let all = written.load(ordering: .relaxed)
        #expect(all)
    }


    @Test(.enabled(if: fixtures != nil, "set TOWER_FIXTURES to a driven run's folder"))
    func aSavedRunComesOutOfTheLanesAsItWasRecorded() throws {
        let source = try #require(fixtures)
        let names = try FileManager.default.contentsOfDirectory(atPath: source).filter { $0.hasSuffix(".png") && !$0.hasPrefix("look") }.sorted()
        try #require(names.contains { $0.hasSuffix("-stats.png") }, "\(source) has no STATS screenshots")
        let folder = try freshRun()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        readerKind = "auto"

        func rows(_ path: String) throws -> [[String: Any]] {
            try String(contentsOfFile: path, encoding: .utf8).split(whereSeparator: \.isNewline)
                .compactMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        }
        // The wave the run recorded for each screenshot. The driver begins a wave's trip when the
        // title changes, whichever tab it is on; here the recorded wave stands in for the title.
        var waveShown: [String: Int] = [:]
        // The waves at which the battle's untyped enemies moved (a Scatter was destroyed): the
        // total stands further above the type rows than at the wave before.
        var untypedMoved: Set<Int> = []
        // The waves whose STATS screenshot is in the folder. (A run made without --save-all
        // keeps a wave's only when it did not read completely.)
        var countKept: Set<Int> = []
        var lastUntyped: Double? = nil
        for row in try rows("\(source)/readings.jsonl") {
            if let file = row["file"] as? String, let wave = row["panelWave"] as? Int { waveShown[file] = wave }
        }
        for line in ((try? String(contentsOfFile: "\(source)/stats.csv", encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count > 3, let wave = Int(fields[3]) else { continue }
            waveShown[String(fields[1])] = wave
            if names.contains(String(fields[1])) { countKept.insert(wave) }
            let counts = fields.dropFirst(5).prefix(13).compactMap { Double($0) }
            guard counts.count == 13 else { continue }
            let untyped = counts[0] - counts.dropFirst().reduce(0, +)
            if let last = lastUntyped, untyped != last { untypedMoved.insert(wave) }
            lastUntyped = untyped
        }

        // A STATS screenshot the run could not read at the time has no wave recorded: its title
        // is read here, as the driver read it then (by its pixels, which did not fail).
        func titleWave(_ path: String) -> Int? {
            guard let image = loadImage(path), let pixels = Pixels(image) else { return nil }
            for row in groupIntoRows(recognise(Shot(image), as: preparations[0])) {
                let text = row.map { $0.text }.joined(separator: " ")
                guard let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: text) else { continue }
                return statsTitleByGlyph(pixels, row: row)?.wave ?? Int(m[2])
            }
            return nil
        }

        var trip = 0
        var tripWave: Int? = nil
        for (index, name) in names.enumerated() {
            // No faster than the lanes read. A driver sends a screenshot a second; sent all at
            // once, a long run's rows wait past the minute and a half a row waits for its count
            // (the STATS lane being that far behind), and are written without one.
            while pipeline.behind > 8 { Thread.sleep(forTimeInterval: 0.005) }
            let copy = "\(folder)/\(name)"
            try FileManager.default.copyItem(atPath: "\(source)/\(name)", toPath: copy)
            let capturedAt = String(name.prefix(19))
            let wave = waveShown[name] ?? (name.hasSuffix("-stats.png") ? titleWave(copy) : nil)
            if name.hasSuffix("-stats.png") {
                if let wave = wave, let on = tripWave, wave != on {
                    // The wave turned with no WAVE INFO screenshot kept before this one: the
                    // driver starts the wave's trip here, with this as its first count.
                    pipeline.finishTrip(trip)
                    trip += 1
                    // If none follows either, its visit to WAVE INFO failed.
                    let next = index + 1 < names.count ? names[index + 1] : nil
                    if next == nil || next!.hasSuffix("-stats.png") || waveShown[next!] != wave { pipeline.noWaveInfo(for: trip) }
                }
                if let wave = wave { tripWave = wave }
                pipeline.read(StatsJob(path: copy, capturedAt: capturedAt, name: name, trip: trip, crop: nil))
            } else {
                // A wave's WAVE INFO screenshot begins its trip, unless a count already has.
                if wave == nil || wave != tripWave {
                    if trip > 0 { pipeline.finishTrip(trip) }
                    trip += 1
                }
                tripWave = wave
                pipeline.read(WaveJob(path: copy, capturedAt: capturedAt, trip: trip))
            }
        }
        pipeline.drain()

        // The folder may hold only the first part of a run: the rows whose screenshots are there.
        let recorded = try rows("\(source)/readings.jsonl").filter { names.contains($0["file"] as? String ?? "") }
        // A screenshot the run kept and never wrote a row for (it was stopped first) has a row
        // now; only the rows the run wrote are held to it.
        let written = Set(recorded.compactMap { $0["file"] as? String })
        let now = try rows("\(folder)/readings.jsonl").filter { written.contains($0["file"] as? String ?? "") }
        #expect(now.map { $0["panelWave"] as? Int } == recorded.map { $0["panelWave"] as? Int })
        for (before, after) in zip(recorded, now) {
            let wave = before["panelWave"] as? Int ?? -1
            #expect(after["complete"] as? Bool == before["complete"] as? Bool, "wave \(wave)")
            #expect(after["enemies"] as? [String: [String: String]] == before["enemies"] as? [String: [String: String]], "wave \(wave)")
            #expect(after["spawnRate"] as? Int == before["spawnRate"] as? Int, "wave \(wave)")
            // Every count the run had for a wave is there again. (A wave may now have one where
            // the run had none: a reading taken for the wave before joins the wave its title shows.)
            // (Only where the wave's STATS screenshot was kept. And not at a wave where the untyped enemies moved: that count stands only once a
            // second look shows the same, and of a wave's looks the run kept one.)
            if let counts = before["stats"] as? [String: String], countKept.contains(wave), !untypedMoved.contains(wave) {
                #expect(after["stats"] as? [String: String] == counts, "wave \(wave)")
            }
        }
    }
}
}
