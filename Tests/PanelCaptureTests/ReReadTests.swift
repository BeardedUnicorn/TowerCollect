// Reads a folder of saved screenshots again and holds the matcher to what was recorded for them.
//
// The screenshots are a player's own game and are not in the repository, so the test runs only
// when TOWER_FIXTURES names a run's folder (one written with --save-all or --keep-all):
//
//   TOWER_FIXTURES=$PWD/out/2026-11-30T04-18-41 swift test
//
// Nothing is written to the folder.

import Foundation
import Testing
@testable import tower_panel_capture

private let fixtures = ProcessInfo.processInfo.environment["TOWER_FIXTURES"]

extension SharedStateTests {
@Suite struct ReReadTests {
    /// Whatever the matcher reads completely must be what the run recorded for that screenshot.
    @Test(.enabled(if: fixtures != nil, "set TOWER_FIXTURES to a run's folder"))
    func theMatcherAgreesWithTheRecordedReadings() throws {
        let folder = try #require(fixtures)
        let text = try String(contentsOfFile: "\(folder)/readings.jsonl", encoding: .utf8)
        var read = 0, complete = 0
        for line in text.split(whereSeparator: \.isNewline) {
            guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], row["complete"] as? Bool == true,
                  let file = row["file"] as? String, let image = loadImage("\(folder)/\(file)"),
                  let enemies = row["enemies"] as? [String: [String: String]] else { continue }
            read += 1
            let reading = matchPanel(image)
            rememberReading(reading)
            guard reading.complete else { continue }
            complete += 1
            #expect(reading.tier == row["tier"] as? Int, "\(file)")
            #expect(reading.panelWave == row["panelWave"] as? Int, "\(file)")
            #expect(reading.spawnRate == row["spawnRate"] as? Int, "\(file)")
            #expect(reading.attackSkips == row["attackSkips"] as? Int, "\(file)")
            #expect(reading.healthSkips == row["healthSkips"] as? Int, "\(file)")
            for name in enemyNames {
                let recorded = columnNames.map { enemies[name]?[$0] ?? "" }
                #expect(reading.enemies[name] == recorded, "\(file) \(name)")
            }
        }
        #expect(read > 0, "no complete reading in \(folder) has its screenshot")
        // The templates were cut from this window size: nearly everything should match.
        #expect(complete * 10 >= read * 9, "the matcher read only \(complete) of \(read) completely")
    }
}
}
