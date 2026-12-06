// Where a look stands in the STATS list, from the list's own order (StatsListMap.swift).

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// A row as the recogniser gives it: a label at the left, its figure at the right. `y` is from the top.
private func row(_ label: String, y: Double) -> [Word] {
    [Word(text: label, box: CGRect(x: 0.19, y: 1 - y - 0.008, width: 0.25, height: 0.016)),
     Word(text: "1", box: CGRect(x: 0.78, y: 1 - y - 0.008, width: 0.05, height: 0.016))]
}

private func heading(_ text: String, y: Double) -> Word { Word(text: text, box: CGRect(x: 0.4, y: 1 - y - 0.01, width: 0.2, height: 0.02)) }

/// A look at the list with its first heading's top at `origin` and rows `pitch` apart, showing
/// what lies between `from` and `to` on the screen. `names` puts a misreading in a row's place.
private func page(origin: Double, pitch: Double = 0.0277, from: Double = 0.27, to: Double = 0.95, names: [String: String] = [:]) -> [Word] {
    var words: [Word] = []
    for (item, at) in StatsListMap.places {
        let y = origin + at * pitch
        guard y >= from, y <= to else { continue }
        if let name = item.row { words += row(names[name] ?? name, y: y) } else { words.append(heading(item.section, y: y)) }
    }
    return words
}

@Suite struct StatsListMapTests {
    /// The catalog's distance from Utility's first row to the Total Enemies row is the 39 rows and
    /// four headings the Utility visits measured on the kept screenshots.
    @Test func theCatalogSaysHowFarUtilityIsFromTotalEnemies() throws {
        let rows = try #require(StatsListMap.rows(from: .init(section: "Utility", row: "Recovery Packages"), to: StatsListMap.totalEnemies))
        #expect(abs(rows - 46.2) < 1e-9)
        #expect(StatsListMap.first == .init(section: "Battle Report", row: nil))
        #expect(StatsListMap.last == .init(section: "Enemies Destroyed By", row: "Other"))
    }

    /// Rows above the first heading on the look are the end of the section before it, and a name
    /// several sections have ("Orbs") goes by its own section.
    @Test func rowsAboveTheFirstHeadingBelongToTheSectionBeforeIt() throws {
        let te = try #require(StatsListMap.places[StatsListMap.totalEnemies])
        // Total Enemies' row at 0.5: Killed With Effect Active's last rows above it, no heading of theirs.
        let origin = 0.5 - te * 0.0277
        let place = try #require(StatsListMap.place(page(origin: origin, from: 0.30)))
        #expect(place.items.contains(.init(section: "Killed With Effect Active", row: "Orbs")))
        #expect(!place.items.contains(.init(section: "Killed With Effect Active", row: nil)))
        #expect(abs(place.origin - origin) < 1e-6 && abs(place.pitch - 0.0277) < 1e-6)
        #expect(abs(try #require(place.distance(toPut: StatsListMap.totalEnemies, at: 0.35)) + 0.15) < 1e-6)
    }

    /// A label misread is folded onto its name or passed over, and a name read twice says nothing.
    @Test func misreadLabelsDoNotMoveThePlace() throws {
        let te = try #require(StatsListMap.places[StatsListMap.totalEnemies])
        let origin = 0.4 - te * 0.0277
        let words = page(origin: origin, names: ["Orbs": "Urbs", "Boss": "Xqzt Blorp", "Tank": "Rays"])
        let place = try #require(StatsListMap.place(words, pitch: 0.0277))
        #expect(abs(place.origin - origin) < 1e-6)
        #expect(place.items.contains(.init(section: "Killed With Effect Active", row: "Orbs")))
        #expect(!place.items.contains(.init(section: "Total Enemies", row: "Rays")) && !place.items.contains(.init(section: "Total Enemies", row: "Boss")))
        // Two rows are not enough to go by.
        #expect(StatsListMap.place(row("Basic", y: 0.4) + row("Fast", y: 0.4277)) == nil)
    }

    /// The list's ends: its first heading on the look, its last row on the look, and how sure the
    /// map is that an end is out of view.
    @Test func theEndsOfTheListAreKnown() throws {
        let top = try #require(StatsListMap.place(page(origin: 0.27)))
        #expect(top.topInView && !top.startAbove(0.27) && top.endBelow(listFoot))
        let length = try #require(StatsListMap.places[StatsListMap.last]) + 0.5
        let bottom = try #require(StatsListMap.place(page(origin: listFoot - length * 0.0277)))
        #expect(bottom.bottomInView && !bottom.endBelow(listFoot) && bottom.startAbove(0.27))
    }

    /// A drag that moved the list under seven tenths of the others met the end; one the map says
    /// is far from an end fell short for another reason. Two looks with the same labels end it all
    /// the same.
    @Test func aShortDragMeetsTheEnd() {
        #expect(!StatsListMap.atEnd(moved: 0.30, asked: 0.32, usual: nil, same: false, endOutOfView: false))
        #expect(StatsListMap.atEnd(moved: 0.20, asked: 0.32, usual: nil, same: false, endOutOfView: false))
        #expect(!StatsListMap.atEnd(moved: 0.22, asked: 0.32, usual: 0.30, same: false, endOutOfView: false))
        #expect(StatsListMap.atEnd(moved: 0.05, asked: 0.32, usual: 0.30, same: false, endOutOfView: false))
        #expect(!StatsListMap.atEnd(moved: 0.05, asked: 0.32, usual: 0.30, same: false, endOutOfView: true))
        #expect(!StatsListMap.atEnd(moved: nil, asked: 0.32, usual: 0.30, same: false, endOutOfView: false))
        #expect(StatsListMap.atEnd(moved: nil, asked: 0.32, usual: 0.30, same: true, endOutOfView: true))
    }
}

/// A recorded pass: which frames are kept, how the list is dragged, and whether the frames cover it.
@Suite struct RecordedSweepTests {
    /// A figure spelled by glyph is not replaced by what the recogniser made of the same row on a
    /// later screenshot, where the list's edge cut it; one read by the recogniser is, as before.
    @Test func aFigureSpelledByGlyphStands() {
        func read(_ value: String, _ by: FigureReader, label: String = "Free Attack Upgrade") -> ReadRow {
            ReadRow(row: StatsRow(section: "Utility", label: label, value: value), by: by)
        }
        var sweep = StatsSweep()
        sweep.add([read("15", .glyph), read("3", .vote, label: "Free Defense Upgrade")])
        sweep.add([read("LS", .vote), read("8", .vote, label: "Free Defense Upgrade")])
        sweep.add([read("16", .glyph)])
        let rows = Dictionary(uniqueKeysWithValues: sweep.sections.flatMap { $0.rows }.map { ($0.label, $0.value) })
        #expect(rows["Free Attack Upgrade"] == "16" && rows["Free Defense Upgrade"] == "8")
        #expect(sweep.readers["Utility/Free Attack Upgrade"] == .glyph)
    }

    /// A sweep every ten waves by the title's numbers: waves skipped count as gone by, an upgrade
    /// visit takes one due within a fifth of them, and 0 is never.
    @Test func aSweepFallsDueEverySoManyWaves() {
        #expect(!sweepDue(every: 10, wave: 49, since: 40))
        #expect(sweepDue(every: 10, wave: 50, since: 40))
        #expect(sweepDue(every: 10, wave: 57, since: 40))
        #expect(sweepDue(every: 10, wave: 48, since: 40, ahead: 2) && !sweepDue(every: 10, wave: 47, since: 40, ahead: 2))
        #expect(!sweepDue(every: 1, wave: 40, since: 40, ahead: 1) && sweepDue(every: 1, wave: 41, since: 40, ahead: 1))
        #expect(!sweepDue(every: 0, wave: 500, since: 40) && !sweepDue(every: 10, wave: nil, since: 40) && !sweepDue(every: 10, wave: 60, since: nil))
    }

    /// A row with no heading above it on its screenshot is of the section scrolled past: Coins'
    /// Golden Tower, its heading gone above the frame, is not Cash's, whose heading is on it. (Cash's
    /// figure was Coins' in 16 of 161 filmed sweeps on 2026-12-04.) A frame with no heading is of
    /// the section the last one ended in.
    @Test func aRowWithNoHeadingIsOfTheSectionScrolledPast() {
        var sweep = StatsSweep()
        sweep.add([StatsRow(section: "Coins", label: "Golden Tower", value: "15.80M"), StatsRow(section: "Coins", label: "Death Wave", value: "1.20M"),
                   StatsRow(section: "Cash", label: "Golden Tower", value: "$635.65K")])
        sweep.add([StatsRow(section: nil, label: "Golden Tower", value: "15.80M"), StatsRow(section: nil, label: "Death Wave", value: "1.20M"),
                   StatsRow(section: "Cash", label: "Golden Tower", value: "$635.65K"), StatsRow(section: "Cash", label: "Interest", value: "$1.00K")])
        sweep.add([StatsRow(section: nil, label: "Interest", value: "$1.00K"), StatsRow(section: nil, label: "Golden Tower", value: "$635.65K")])
        let object = sweep.object as? [String: [String: String]]
        #expect(object?["Coins"]?["Golden Tower"] == "15.80M" && object?["Cash"]?["Golden Tower"] == "$635.65K")
        #expect(object?["Cash"]?["Interest"] == "$1.00K" && object?["Coins"]?["Interest"] == nil)
    }

    /// A tournament's Intro Sprint goes ten wave numbers a wave: a sweep waits for half as many
    /// waves seen as numbers counted. A Wave Skip card's pace (eight waves to ten numbers) is not held up.
    @Test func aSprintDoesNotSweepEveryWave() {
        #expect(!sweepDue(every: 10, wave: 210, since: 200, trips: 1))
        #expect(!sweepDue(every: 10, wave: 240, since: 200, trips: 4))
        #expect(sweepDue(every: 10, wave: 250, since: 200, trips: 5))
        #expect(sweepDue(every: 10, wave: 50, since: 40, trips: 8))
        #expect(!sweepDue(every: 10, wave: 49, since: 40, trips: 9))
        #expect(sweepDue(every: 10, wave: 48, since: 40, trips: 4, ahead: 2) && !sweepDue(every: 10, wave: 48, since: 40, trips: 3, ahead: 2))
    }

    /// A sweep is counted from the wave its own title showed, when the wave turned under the pause:
    /// one made as 370 turned to 380 is not made again at 380. A title that cannot be the wave is not taken.
    @Test func aSweepIsCountedFromItsOwnWave() {
        #expect(sweptAt(title: 370, swept: 380, every: 10) == 380)
        #expect(sweptAt(title: 370, swept: 370, every: 10) == 370)
        #expect(sweptAt(title: 370, swept: 360, every: 10) == 370)
        #expect(sweptAt(title: 370, swept: 3800, every: 10) == 370)
        #expect(sweptAt(title: nil, swept: 380, every: 10) == 380 && sweptAt(title: 370, swept: nil, every: 10) == 370)
        #expect(sweepDue(every: 10, wave: 380, since: sweptAt(title: 370, swept: 380, every: 10)) == false)
    }

    @Test func aFrameIsKeptEverySoOften() {
        var keeper = FrameKeeper(every: 0.15)
        let start = Date()
        // At thirty frames a second, one in five: the first always.
        let kept = (0..<30).filter { keeper.keep(at: start.addingTimeInterval(Double($0) / 30)) }
        #expect(kept == [0, 5, 10, 15, 20, 25])
    }

    @Test func theListIsDraggedInPressesItCanFollow() {
        let presses = StatsListMap.sweepPresses(distance: 4.6, speed: 1.5)
        #expect(presses.count == 4)
        #expect(abs(presses.map { $0.distance }.reduce(0, +) - 4.6) < 1e-9)
        #expect(presses.allSatisfy { $0.distance <= 1.2 && $0.steps == 46 && abs($0.step - 1.0 / 60) < 1e-12 })
        #expect(StatsListMap.sweepPresses(distance: 0.5, speed: 1.5).count == 1)
        #expect(StatsListMap.sweepPresses(distance: 0, speed: 1.5).isEmpty)
    }

    @Test func theRecordingIsAskedForByTheEnvironment() {
        #expect(SweepRecording(nil) == SweepRecording(""))
        let usual = SweepRecording(nil)
        #expect(usual.on && usual.speed == 2.5 && usual.spacing == 0.55)
        // Frames 0.55 of the 0.66 view apart at 2.5 heights a second: one every 0.145 s.
        #expect(abs(usual.kind.every - 0.55 * 0.66 / 2.5) < 1e-9)
        #expect(!SweepRecording("pages").on)
        let given = SweepRecording("2,0.4")
        #expect(given.on && given.speed == 2 && given.spacing == 0.4)
        #expect(SweepRecording("fast") == usual && SweepRecording("40,0.4") == usual && SweepRecording("2,0.05") == usual)
    }

    /// Frames of the list from its top to its end, so many heights apart.
    private func frames(apart: Double, to end: Double? = nil) throws -> [[Word]] {
        let length = try #require(StatsListMap.places[StatsListMap.last]) + 0.5
        let bottom = listFoot - length * 0.0277
        var origins = Array(stride(from: 0.27, to: end ?? bottom, by: -apart))
        if end == nil { origins.append(bottom) }
        return origins.map { page(origin: $0) }
    }

    /// A heading the catalog does not have, on one frame only, is a misreading; one on several
    /// frames is a section the game has added, and stands.
    @Test func aHeadingReadOnceIsAMisreading() throws {
        var pages = try frames(apart: 0.22)
        let cash = try #require(pages.firstIndex { $0.contains { $0.text == "Cash" } })
        pages[cash] = pages[cash].map { $0.text == "Cash" ? Word(text: "Lasil", box: $0.box) : $0 }
        // A section the game has added, wherever "Counts" stands: on every frame that shows it.
        pages = pages.map { words in words.map { $0.text == "Counts" ? Word(text: "Bonus Coins Earned", box: $0.box) : $0 } }
        #expect(pages.filter { $0.contains { $0.text == "Bonus Coins Earned" } }.count >= 2)
        #expect(StatsListMap.headingsSeenOnce(pages) == ["Lasil"])
        #expect(StatsListMap.headingsSeenOnce(try frames(apart: 0.22)).isEmpty)
    }

    @Test func framesThatOverlapDownToTheEndCoverTheList() throws {
        #expect(StatsListMap.recordingGap(try frames(apart: 0.22), pitch: 0.0277) == nil)
        // The list standing still at its end, as the last frames see it.
        let still = try frames(apart: 0.22)
        #expect(StatsListMap.recordingGap(still + [still[still.count - 1]], pitch: 0.0277) == nil)
    }

    @Test func aGapOrAShortRecordingDoesNot() throws {
        let gap = try #require(StatsListMap.recordingGap(try frames(apart: 0.8), pitch: 0.0277))
        #expect(gap.hasPrefix("nothing in common"))
        let short = try #require(StatsListMap.recordingGap(try frames(apart: 0.22, to: -2.0), pitch: 0.0277))
        #expect(short == "the last frame is not at the list's end")
        #expect(StatsListMap.recordingGap([], pitch: 0.0277) != nil)
    }
}

// The recogniser is the program's own: the test runs with the others that use it, one at a time.
extension SharedStateTests {
@Suite struct StatsListMapScreenshotTests {
    /// The only real STATS screenshot there is: Utility, Counts and the start of Enemies Hit By.
    @Test func aRealScreenshotIsPlacedInTheList() throws {
        recogniser.replace()
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/stats-utility.png").path
        let image = try #require(loadImage(path))
        let place = try #require(StatsListMap.place(recognise(Shot(image))))
        // Recovery Packages is 628 pixels down a screenshot of 1902, and rows are 52.8 apart.
        #expect(abs(try #require(place.y(of: .init(section: "Utility", row: "Recovery Packages"))) - 628.0 / 1902) < 0.004)
        #expect(abs(place.pitch - 52.8 / 1902) < 0.001)
        // The headings fall where the map has them: Counts at 967, Enemies Hit By at 1537.
        #expect(abs(try #require(place.y(of: .init(section: "Counts", row: nil))) - 967.0 / 1902) < 0.004)
        #expect(abs(try #require(place.y(of: .init(section: "Enemies Hit By", row: nil))) - 1537.0 / 1902) < 0.004)
        #expect(place.items.count >= 20 && !place.topInView && !place.bottomInView)
        // Total Enemies is 1.28 heights under where Recovery Packages is: up, as a visit's way back drags.
        let back = try #require(place.distance(toPut: StatsListMap.totalEnemies, at: 628.0 / 1902))
        #expect(abs(back + 46.2 * place.pitch) < 0.005 && back < -1.2)
    }
}
}
