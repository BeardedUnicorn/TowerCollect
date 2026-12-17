// The two causes of the incomplete STATS reads of the runs of 2026-12-13 and 2026-12-14 (166 of 873
// counts): a count's title held to the wave of the trip that ended, not the wave the film was made
// at, and a film's stop standing past its place with the section's first rows out of view.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func fixture(_ name: String) -> String {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
}

/// The headings a picture of the list shows, with `stop`'s at `y`: their middles in the list's view.
private func headings(with stop: String, at y: Double, pitch: Double = 0.0277, from: Double = 0.275, to: Double = 0.94) -> [Double] {
    let own = StatsListMap.places[.init(section: stop, row: nil)]!
    return StatsListMap.places.filter { $0.key.row == nil }.map { y + ($0.value - own) * pitch }.filter { $0 >= from && $0 <= to }.sorted()
}

@Suite struct CentredStopTests {
    private let total = StatsListMap.Item(section: "Total Enemies", row: nil)
    private let pitch = 52.8 / 1902

    /// Total Enemies' heading and fourteen rows are 15.8 rows of the 25 the view shows: held in
    /// the middle, they have about four rows to spare each way, where at 0.31 they had none above.
    @Test func totalEnemiesIsHeldInTheMiddleOfTheView() throws {
        let place = try #require(StatsListMap.stopPlace(total, pitch: pitch))
        #expect(abs(place.at - 0.416) < 0.005)
        #expect(place.room.past > 3.5 && abs(place.room.past - place.room.short) < 1e-9)
        // Its span, top of the heading to foot of Summoned Enemies, is inside the view either way
        // by as much as the room says.
        let top = place.at - StatsListMap.headingRows / 2 * pitch
        let foot = place.at + (StatsListMap.headingRows / 2 + 14) * pitch
        #expect(top - place.room.past * pitch >= StatsListMap.view.lowerBound - 1e-9)
        #expect(foot + place.room.short * pitch <= StatsListMap.view.upperBound + 1e-9)
    }

    /// Every stop of a wave's film has its whole span in view, with the same room either side.
    @Test func everyStopOfAWavesFilmFitsItsSpan() throws {
        for item in waveFilmStops {
            let place = filmStopPlace(item, pitch: pitch)
            #expect(place.room.past >= 0.4, "\(item.section)")
            #expect(place.at > StatsListMap.view.lowerBound && place.at < 0.6, "\(item.section)")
        }
    }

    /// The stop of 2026-12-14 02:52 stood 1.8 rows past 0.31, its first row cut: held in the middle
    /// that is well within its room. One a section past is put right.
    @Test func aStopALittlePastIsLeftAndOneASectionPastIsPutRight() throws {
        let place = try #require(StatsListMap.stopPlace(total, pitch: pitch))
        #expect(StatsListMap.stopCorrection(miss: -1.8 * pitch, pitch: pitch, room: place.room) == nil)
        #expect(StatsListMap.stopCorrection(miss: 3.5 * pitch, pitch: pitch, room: place.room) == nil)
        #expect(StatsListMap.stopCorrection(miss: -0.44, pitch: pitch, room: place.room) == -0.44)
        #expect(StatsListMap.stopCorrection(miss: -0.6, pitch: pitch, room: place.room) == -0.45)
        #expect(StatsListMap.stopCorrection(miss: 0.2, pitch: pitch, room: place.room) == 0.2)
    }

    /// A stop past its place is told by its headings now as one short of it was: up to a whole
    /// section past, where the old search stopped at a tenth of the height.
    @Test func aStopFarPastIsToldByItsHeadings() throws {
        let wanted = try #require(StatsListMap.stopPlace(total, pitch: 0.0277)).at
        for off in [-0.05, -0.194, 0.0, 0.2] {
            let seen = headings(with: "Total Enemies", at: wanted + off)
            let miss = StatsListMap.stopMiss(headings: seen, stop: total, wanted: wanted, pitch: 0.0277)
            #expect(miss.map { abs($0 - off) < 1e-9 } ?? false, "off by \(off): \(String(describing: miss)) from \(seen)")
        }
        // A single heading in view fits two places a section apart: nothing is said, and the
        // stop's words place it (`aStopPastByASectionIsToldAndSaidSo`).
        let alone = headings(with: "Total Enemies", at: wanted - 0.3)
        #expect(alone.count == 1)
        #expect(StatsListMap.stopMiss(headings: alone, stop: total, wanted: wanted, pitch: 0.0277) == nil)
    }
}

@Suite struct IncompleteWhyTests {
    /// A reading that does not add up says why, in words the timings count it by.
    @Test func anIncompleteReadingSaysWhy() {
        var reading = StatsReading()
        reading.tier = 7
        for name in statNames { reading.texts[name] = "0" }
        reading.texts["Total Enemies"] = "100"
        reading.texts["Basic"] = "44"
        reading.texts["Scatters"] = "2"
        #expect(reading.whyKind == "title")
        reading.wave = 677
        #expect(reading.why == "gap unconfirmed: 54, 0 taken")
        #expect(reading.whyKind == "gap unconfirmed")
        reading.untypedAllowed = 54
        #expect(reading.complete && reading.why == nil)
        reading.texts["Basic"] = nil
        reading.outOfView = ["Total Enemies", "Basic"]
        #expect(reading.why == "out of view: Basic")
        reading.outOfView = []
        #expect(reading.why == "not read: Basic")
    }

    /// The wave on a count's title is what orders it after the last one, whatever wave it is put
    /// down as: a lean battle's count of the film at W727 goes down as W677's.
    @Test func aCountPutDownAsAnEarlierWaveIsOrderedByItsOwnTitle() {
        var last = StatsReading()
        (last.tier, last.wave, last.shownWave) = (7, 627, 677)
        var next = StatsReading()
        (next.tier, next.wave) = (7, 727)
        #expect(UntypedGap.sameBattle(next, as: last))
        next.shownWave = 727
        next.wave = 677
        #expect(UntypedGap.sameBattle(next, as: last))
        // A lower title is a new battle.
        next.shownWave = 20
        #expect(!UntypedGap.sameBattle(next, as: last))
    }
}

// The recogniser is the program's own: these run with the others that use it, one at a time.
extension SharedStateTests {
@Suite struct IncompleteReadsTests {
    private let pitch = 52.8 / 1902

    private func fresh() {
        lastStats = nil
        statsGap = UntypedGap()
        statsLayout = nil
        recogniser.replace()
    }

    /// The lean battle of 2026-12-14 01:04, its film at W727 put down as W677's: the last count
    /// was W627's (filmed at W677), with no Scatter yet; this one has two, and 56 untyped enemies.
    private func afterW627() {
        fresh()
        var last = StatsReading()
        (last.tier, last.wave, last.shownWave) = (7, 627, 677)
        let counts = ["61881", "41375", "7636", "7612", "5139", "51", "63", "3", "2", "0", "0", "0", "0", "5.68K"]
        for (name, count) in zip(statNames, counts) { last.texts[name] = count }
        #expect(last.complete)
        lastStats = last
    }

    /// Held to the trip's wave (677), the title on the picture (727) was taken as misread, and the
    /// gap could never be taken: every count of the lean battle after its first Scatter.
    @Test func aLeanCountHeldToItsTripsWaveIsIncomplete() throws {
        let image = try #require(loadImage(fixture("stats-lean-gap-w727.png")))
        afterW627()
        defer { fresh() }
        var reading = readStats(image, expecting: (7, 677))
        reading = readStats(image, expecting: (7, 677))
        #expect(!reading.complete)
        #expect(reading.whyKind == "title")
    }

    /// A count whose title was not read is put down as the wave that ended, and is held to the last one then.
    @Test func aCountWithNoTitleIsHeldToTheLastBeforeItIsTaken() {
        afterW627()
        defer { fresh() }
        func count(summoned: String) -> StatsReading {
            var read = StatsReading()
            read.texts = lastStats!.texts
            read.texts["Summoned Enemies"] = summoned
            putDown(&read, as: (7, 677), filmWave: 727)
            return read
        }
        #expect(statNames.last == "Summoned Enemies")
        let good = count(summoned: "5.79K"), fallen = count(summoned: "5.18K")
        #expect(good.complete && good.wave == 677 && good.shownWave == nil)
        // (It was complete, and the last count from then on.)
        #expect(!fallen.complete && fallen.why == "a count below the last reading's")
    }


    /// Held to the film's own wave it reads complete on the second look, as the run's second frame
    /// of the stop would give it.
    @Test func aLeanCountHeldToItsFilmsWaveIsComplete() throws {
        let image = try #require(loadImage(fixture("stats-lean-gap-w727.png")))
        afterW627()
        defer { fresh() }
        let first = readStats(image, expecting: (7, 727))
        #expect(first.whyKind == "gap unconfirmed")
        let second = readStats(image, expecting: (7, 727))
        #expect(second.complete, "\(second.why ?? "")")
        #expect(second.wave == 727 && second.texts["Total Enemies"] == "67581" && second.untypedAllowed == 56)
    }

    /// The stop of 2026-12-14 02:52, the Total Enemies row cut at the list's top: said so, and the
    /// stop is placed (past, by its headings or its words) for a correction.
    @Test func aStopPastByARowIsToldAndSaidSo() throws {
        let image = try #require(loadImage(fixture("stats-stop-past-row.png")))
        fresh()
        defer { fresh() }
        let reading = readStats(image)
        #expect(!reading.complete)
        #expect(reading.why?.hasPrefix("out of view: Total Enemies") ?? false, "\(reading.why ?? "")")
        let total = StatsListMap.Item(section: "Total Enemies", row: nil)
        let wanted = filmStopPlace(total, pitch: pitch)
        // Coins' heading at 1258 pixels of 1902: Total Enemies' 15.8 rows above it.
        let expected = 1258.0 / 1902 - 15.8 * pitch - wanted.at
        let miss = try #require(stopMissSeen(image, item: total, wanted: wanted.at, pitch: pitch))
        #expect(abs(miss - expected) < 0.01, "\(miss) against \(expected)")
        #expect(StatsListMap.stopCorrection(miss: miss, pitch: pitch, room: wanted.room) != nil)
    }

    /// The stop of 2026-12-13 19:39, a whole section past (Coins at the top): every row out of
    /// view, and the stop placed for a correction.
    @Test func aStopPastByASectionIsToldAndSaidSo() throws {
        let image = try #require(loadImage(fixture("stats-stop-past-section.png")))
        fresh()
        defer { fresh() }
        let reading = readStats(image)
        #expect(!reading.complete)
        #expect(reading.whyKind == "out of view", "\(reading.why ?? "")")
        let total = StatsListMap.Item(section: "Total Enemies", row: nil)
        let wanted = filmStopPlace(total, pitch: pitch)
        // Coins' heading at 548 pixels of 1902.
        let expected = 548.0 / 1902 - 15.8 * pitch - wanted.at
        let miss = try #require(stopMissSeen(image, item: total, wanted: wanted.at, pitch: pitch))
        #expect(abs(miss - expected) < 0.01, "\(miss) against \(expected)")
        #expect(StatsListMap.stopCorrection(miss: miss, pitch: pitch, room: wanted.room) == -0.45)
    }
}
}
