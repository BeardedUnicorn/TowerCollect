// The STATS tab's survival sections, read on a leg of the Utility visit (Survival.swift).

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// A row as the recogniser gives it: a label at the left, its figure at the right. `y` is from the top.
private func row(_ label: String, figure: String, y: Double) -> [Word] {
    [Word(text: label, box: CGRect(x: 0.19, y: 1 - y - 0.008, width: 0.25, height: 0.016)),
     Word(text: figure, box: CGRect(x: 0.78, y: 1 - y - 0.008, width: 0.1, height: 0.016))]
}

private func heading(_ text: String, y: Double) -> Word { Word(text: text, box: CGRect(x: 0.4, y: 1 - y - 0.01, width: 0.2, height: 0.02)) }

/// A look at the list with its first heading's top at `origin`, rows `pitch` apart, between
/// `from` and `to` on the screen. `left` names rows whose label the recogniser missed.
private func page(origin: Double, pitch: Double = 0.0277, from: Double = 0.27, to: Double = 0.95, left: Set<String> = []) -> [Word] {
    var words: [Word] = []
    for (item, at) in StatsListMap.places {
        let y = origin + at * pitch
        guard y >= from, y <= to else { continue }
        if let name = item.row {
            if !left.contains("\(item.section)/\(name)") { words += row(name, figure: "1.00B", y: y) }
        } else {
            words.append(heading(item.section, y: y))
        }
    }
    return words
}

/// The origin that puts Damage Taken's heading `rows` rows under a list top at 0.27.
private func origin(headingAt rows: Double, pitch: Double = 0.0277) -> Double {
    0.27 + rows * pitch - (StatsListMap.places[.init(section: "Damage Taken", row: nil)] ?? 0) * pitch
}

@Suite struct SurvivalSectionsTests {
    @Test func theFourSectionsHaveFifteenRows() {
        #expect(survivalKeys.count == 15)
        #expect(survivalKeys.first == "Damage Taken/Tower")
        #expect(survivalKeys.contains("Bonus Health Gained/From Death Wave"))
        #expect(survivalKeys.contains("Health Regenerated/Recovery Packages"))
        // The Dome came with game build 1320 (v30).
        #expect(survivalKeys.last == "Damage Blocked/The Dome")
    }

    @Test func theFormsTheseRowsWriteAreTaken() {
        #expect(survivalFigure("48.60B") == "48.60B")
        #expect(survivalFigure("0") == "0")
        #expect(survivalFigure("0.00") == "0.00")
        #expect(survivalFigure("$1.00K") == nil)
        #expect(survivalFigure("10 [11.8%]") == nil)
        #expect(survivalFigure(nil) == nil)
    }

    @Test func everyRowIsPlacedOnALookWhereTheLegLands() {
        let words = page(origin: origin(headingAt: 2.0))
        let placed = survivalRowsPlaced(words)
        #expect(placed.rows.map(\.key) == survivalKeys)
        #expect(placed.found == 15)
        let heading = try? #require(placed.headingY)
        #expect(abs((heading ?? 0) - (0.27 + 2.0 * 0.0277)) < 0.002)
        // Utility's own Recovery Packages, a row further down, is not Health Regenerated's.
        #expect(placed.rows.first { $0.key == "Health Regenerated/Recovery Packages" }.map { abs(Double(1 - $0.label.box.midY) - (origin(headingAt: 2.0) + (StatsListMap.places[.init(section: "Health Regenerated", row: "Recovery Packages")] ?? 0) * 0.0277)) < 0.002 } == true)
    }

    @Test func aRowWhoseLabelWasMissedIsPlacedByTheOthers() {
        let words = page(origin: origin(headingAt: 2.0), left: ["Damage Blocked/Chrono Field"])
        let placed = survivalRowsPlaced(words)
        #expect(placed.found == 14)
        #expect(placed.rows.map(\.key) == survivalKeys)
    }

    @Test func aLookCutShortHasOnlyTheRowsInView() {
        // The leg fell four rows short: Damage Taken and part of Bonus Health Gained are above the top.
        let placed = survivalRowsPlaced(page(origin: origin(headingAt: -4.0)))
        #expect(!placed.rows.contains { $0.key == "Damage Taken/Tower" })
        #expect(placed.rows.contains { $0.key == "Damage Blocked/Negative Mass Projector" })
    }
}

@Suite struct SurvivalWatchTests {
    @Test func aTotalNeverFallsWithinABattle() {
        var watch = SurvivalWatch()
        var first = SurvivalReading(tier: 7, wave: 10, texts: ["Damage Taken/Tower": "48.60B"])
        watch.check(&first)
        var lower = SurvivalReading(tier: 7, wave: 11, texts: ["Damage Taken/Tower": "4.86B"])
        watch.check(&lower)
        #expect(lower.texts["Damage Taken/Tower"] == nil)
        #expect(lower.suspect == ["Damage Taken/Tower: 4.86B after 48.60B"])
        var higher = SurvivalReading(tier: 7, wave: 12, texts: ["Damage Taken/Tower": "49.10B"])
        watch.check(&higher)
        #expect(higher.texts["Damage Taken/Tower"] == "49.10B" && higher.suspect.isEmpty)
        // A wave lower than the last is a new battle: the totals start again.
        var next = SurvivalReading(tier: 7, wave: 1, texts: ["Damage Taken/Tower": "0"])
        watch.check(&next)
        #expect(next.texts["Damage Taken/Tower"] == "0")
    }

    @Test func aRiseByALetterMisreadIsHeldUntilAnotherReadingSaysTheSame() {
        var watch = SurvivalWatch()
        var first = SurvivalReading(tier: 7, wave: 10, texts: ["Damage Taken/Tower": "48.60B"])
        watch.check(&first)
        var misread = SurvivalReading(tier: 7, wave: 11, texts: ["Damage Taken/Tower": "48.60T"])
        watch.check(&misread)
        #expect(misread.texts["Damage Taken/Tower"] == nil)
        #expect(misread.suspect == ["Damage Taken/Tower: 48.60T after 48.60B"])
        // The right reading after it is taken, not left out as a fall.
        var right = SurvivalReading(tier: 7, wave: 12, texts: ["Damage Taken/Tower": "49.10B"])
        watch.check(&right)
        #expect(right.texts["Damage Taken/Tower"] == "49.10B" && right.suspect.isEmpty)
        // Two readings in a row that say the same steep rise are believed.
        var steep = SurvivalReading(tier: 7, wave: 13, texts: ["Damage Taken/Tower": "49.10T"])
        watch.check(&steep)
        var again = SurvivalReading(tier: 7, wave: 14, texts: ["Damage Taken/Tower": "49.20T"])
        watch.check(&again)
        #expect(again.texts["Damage Taken/Tower"] == "49.20T" && watch.last["Damage Taken/Tower"] == "49.20T")
    }
}

/// The kept ROUND STATS page that shows all four sections: the same lettering as the STATS tab,
/// though not the same place on the screen, read through the recogniser in use.
extension SharedStateTests {
@Suite struct SavedSurvivalTests {
    @Test func theFourSectionsOfAKeptPageArePlacedAndRead() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/round-stats-survival.png").path
        let image = try #require(loadImage(path))
        let placed = survivalRowsPlaced(recognise(image))
        #expect(placed.found >= 12)
        // Tower and Wall stand above the first heading on the page: Damage Taken's, by the catalog.
        #expect(placed.rows.contains { $0.key == "Damage Taken/Tower" })
        // The figures as the reader settles them: a lone "0" the recogniser drops is still read.
        let read = readSurvival(image)
        #expect(read.texts["Damage Taken/Tower"] == "48.60B")
        #expect(read.texts["Damage Taken/Wall"] == "0")
        #expect(read.texts["Bonus Health Gained/From Death Wave"] == "0.00")
        #expect(read.texts["Health Regenerated/Lifesteal"] == "42.93B")
        #expect(read.texts["Damage Blocked/Defense %"] == "130.60B")
        #expect(read.texts["Damage Blocked/Flame Bot"] == "3.59B")
        #expect(read.texts.count == 14)
    }
}
}
