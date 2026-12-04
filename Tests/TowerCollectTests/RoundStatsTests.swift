// The ROUND STATS box of a battle that has ended: its rows, its event, and its place among the screens.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words, each given by its text, where it starts across, and how far DOWN the window it is.
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1, y: 1 - $0.2 - 0.009, width: Double($0.0.count) * 0.011, height: 0.018)) }
}

/// The top of ROUND STATS as the user's picture of 2026-12-03 has it, over the dimmed battle screen.
private let roundStats: [(String, Double, Double)] = [
    ("The Tower", 0.13, 0.019), ("$ 18.59M", 0.03, 0.066), ("46.11B", 0.07, 0.105), ("1475", 0.07, 0.145),
    ("ROUND STATS", 0.37, 0.166), ("Battle Report", 0.40, 0.234),
    ("Game Time", 0.235, 0.272), ("21h 43m 16s", 0.625, 0.272), ("Real Time", 0.235, 0.300), ("5h 15m 20s", 0.635, 0.300),
    ("Tier", 0.235, 0.328), ("6", 0.755, 0.328), ("Wave", 0.235, 0.356), ("3049", 0.71, 0.356),
    ("Killed By", 0.235, 0.383), ("Scatter", 0.68, 0.383), ("Coins Earned", 0.235, 0.411), ("8.31B", 0.705, 0.411),
    ("Cells Earned", 0.235, 0.466), ("7.76K", 0.705, 0.466),
    ("Records", 0.445, 0.534), ("Highest Coins / Minute", 0.235, 0.572), ("74.07M", 0.68, 0.572), ("Largest Wave Skip", 0.235, 0.600), ("5", 0.755, 0.600),
    ("Damage", 0.445, 0.805), ("Damage Dealt", 0.235, 0.844), ("757.68", 0.675, 0.844),
    ("Thorn", 0.14, 0.917), ("Damage", 0.14, 0.94), ("Lifesteal", 0.53, 0.928)]

@Suite struct RoundStatsTests {
    @Test func theRowsOfThePanelAreReadUnderTheirHeadings() {
        let rows = roundStatsRows(words(roundStats)).map { $0.row }
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Game Time", value: "21h 43m 16s")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Wave", value: "3049")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Killed By", value: "Scatter")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Coins Earned", value: "8.31B")))
        #expect(rows.contains(StatsRow(section: "Records", label: "Highest Coins / Minute", value: "74.07M")))
        #expect(rows.contains(StatsRow(section: "Damage", label: "Damage Dealt", value: "757.68")))
        // What is behind the panel, the window's own title and the panel's are not rows.
        #expect(rows.count == 10)
        #expect(!rows.contains { ["The Tower", "ROUND STATS", "Thorn", "Lifesteal"].contains($0.label) || $0.section == "ROUND STATS" })
    }

    @Test func thePanelIsAKnownPopUpWithItsCloseOnTheTitlesLine() {
        let window = GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1)
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let seen = Look(window: window, image: context.makeImage()!, words: words(roundStats))
        #expect(seen.popUp?.popUp.name == "Round Stats")
        let close = try! #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 0.774 * 600)) < 1 && abs(close.y - (50 + 0.166 * 900)) < 1)
        // The GAME STATS box, whose button says MORE STATS, is not the panel.
        #expect(classify(words([("GAME STATS", 0.4, 0.265), ("Wave 3049", 0.42, 0.315), ("MORE STATS", 0.3, 0.56), ("PERKS", 0.6, 0.56), ("RETRY", 0.3, 0.75), ("HOME", 0.63, 0.75)])) == .battleEnded)
    }

    @Test func theEventHasEverySectionAndTheBattlesWave() throws {
        var sweep = StatsSweep()
        sweep.add(roundStatsRows(words(roundStats)).map { $0.row })
        // The next screen: a row seen again, now with the figure the copy button covered.
        sweep.add([StatsRow(section: "Damage", label: "Damage Dealt", value: "757.68q"), StatsRow(section: "Damage", label: "Projectiles", value: "38.57B")])
        sweep.settle()
        let fields = roundStatsFields(sweep, files: ["round-stats-a.png", "round-stats-a-2.png"], closed: true)
        let line = eventLine("roundStats", fields, at: "2026-12-03T20-51-10-000", title: "Tier6-Wave3049")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(object["kind"] as? String == "roundStats" && object["wave"] as? Int == 3049 && object["tier"] as? Int == 6)
        #expect(object["rows"] as? Int == 11 && object["pages"] as? Int == 2 && object["closed"] as? Bool == true)
        #expect(object["file"] as? String == "round-stats-a.png" && (object["files"] as? [String])?.count == 2)
        let sections = try #require(object["sections"] as? [String: [String: String]])
        #expect(sections["Battle Report"]?["Real Time"] == "5h 15m 20s" && sections["Records"]?["Largest Wave Skip"] == "5")
        #expect(sections["Damage"]?["Damage Dealt"] == "757.68q" && sections["Damage"]?["Projectiles"] == "38.57B")
        #expect(gameEvent("roundStats", fields)?.text == "ROUND STATS read: 11 rows (coins earned 8.31B, cells earned 7.76K, real time 5h 15m 20s)")
        #expect(try parseOptions(["--round-stats-read", "a.png"]).roundStatsRead == "a.png")
    }

    /// The user's picture of 2026-12-03, cut to the game's window, when TOWER_FIXTURES_ROOT has it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] != nil)) func thePanelIsReadFromAKeptPicture() {
        guard let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"],
              let image = loadImage("\(root)/_kept-from-worktrees/perk-capture-387494/round-stats-2026-12-03.png") else { return }
        let seen = recognise(image)
        #expect(classify(seen) == .battle(modal: .none, popUp: "Round Stats"))
        let rows = readFigures(roundStatsRows(seen), shot: Shot(image), pixels: nil)
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Game Time", value: "21h 43m 16s")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Cells Per Hour", value: "1.47K")))
        #expect(rows.contains(StatsRow(section: "Records", label: "Most Cells From Wave Skip", value: "70")))
    }
}
