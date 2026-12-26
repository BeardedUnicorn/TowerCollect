// A Wave Info panel with no skip counters in its footer. The Dissonant run without Utility of
// 2026-12-17 (out/2026-12-17T14-55-22, game build 1326) showed neither "Enemy Attack Level Skip"
// nor "Enemy Health Level Skip": the matcher refused the whole panel for it, the vote held every
// reading incomplete, all 210 waves were left incomplete, and the second looks they asked for cost
// 50 waves their STATS counts. The kept picture is wave 282, with the cash, coins and gems painted over.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func fixture(_ name: String) -> String {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
}

extension SharedStateTests {
@Suite struct SkipCountersNotShownTests {
    @Test func aPanelWithNoSkipCountersReadsCompleteByTheMatcher() throws {
        defer { readerMemory.forget() }
        readerMemory.forget()
        let image = try #require(loadImage(fixture("wave-info-no-skip-counters.png")))
        let glyphs = try #require(Pixels(image).flatMap(panelGlyphs))
        #expect(!glyphs.skipsShown)
        #expect(glyphs.footer.count == 1)
        let reading = matchPanel(image)
        #expect(reading.tier == 7 && reading.panelWave == 282)
        #expect(reading.activeEnemies == 22 && reading.spawnRate == 28)
        #expect(reading.skipsNotShown)
        #expect(reading.attackSkips == nil && reading.healthSkips == nil)
        #expect(reading.enemies["Basic"] == ["67%", "225.80M", "5.88M", "1.22", "1.05"])
        #expect(reading.unsettled.isEmpty)
        #expect(reading.complete)
    }

    @Test func aPanelThatShowsTheSkipCountersStillHasThemRead() throws {
        defer { readerMemory.forget() }
        readerMemory.forget()
        let image = try #require(loadImage(fixture("wave-info-tournament-101.png")))
        let glyphs = try #require(Pixels(image).flatMap(panelGlyphs))
        #expect(glyphs.skipsShown)
        #expect(glyphs.footer.count == 3)
        let reading = matchPanel(image)
        #expect(!reading.skipsNotShown)
        #expect(reading.attackSkips != nil && reading.healthSkips != nil)
    }

    /// The driver tells WAVE INFO from STATS by whether `panelGlyphs` finds the table. Taking a
    /// footer without counters must not let a STATS picture through as WAVE INFO.
    @Test func noStatsPictureIsTakenForAWaveInfoPanel() throws {
        for name in ["tournament-stats.png", "stats-stop-total-enemies.png", "stats-utility.png", "stats-stop-short.png"] {
            let image = try #require(loadImage(fixture(name)), "\(name)")
            #expect(Pixels(image).flatMap(panelGlyphs) == nil, "\(name)")
        }
    }

    @Test func aPanelThatShowsNoCountersIsCompleteWithoutThem() {
        var reading = waveThree()
        reading.attackSkips = nil
        reading.healthSkips = nil
        #expect(!reading.complete)
        reading.skipsNotShown = true
        #expect(reading.complete)
    }

    @Test func aCounterReadOnAPanelSaidToShowNoneLeavesItIncomplete() {
        var reading = waveThree()
        reading.skipsNotShown = true
        reading.healthSkips = nil
        #expect(!reading.complete)
    }

    @Test func theWaveIsStillHeldToTheLastOneWithoutCounters() {
        defer { readerMemory.forget() }
        readerMemory.forget()
        var first = waveThree()
        (first.panelWave, first.attackSkips, first.healthSkips, first.skipsNotShown) = (6, nil, nil, true)
        #expect(first.complete)
        rememberReading(first)
        #expect(lastSeen?.wave == 6 && lastSeen?.attackSkips == nil && lastSeen?.healthSkips == nil)
        // A 1 after a 6 in the same battle is a misread 7 (`lookalikeDigits`), as with counters.
        var next = first
        next.panelWave = 1
        next.settleBySequence()
        #expect(next.panelWave == 7)
        var later = first
        later.panelWave = 8
        later.settleBySequence()
        #expect(later.panelWave == 8 && later.attackSkips == nil && later.healthSkips == nil)
        #expect(later.complete)
    }

    @Test func theRowSaysTheCountersWereNotShown() throws {
        var reading = waveThree()
        (reading.attackSkips, reading.healthSkips, reading.skipsNotShown) = (nil, nil, true)
        let line = jsonLine(reading, capturedAt: "2026-12-17T15-28-33", file: "x.png")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(object["skipCountersShown"] as? Bool == false)
        #expect(object["attackSkips"] == nil && object["healthSkips"] == nil)
        let usual = try #require(try JSONSerialization.jsonObject(with: Data(jsonLine(waveThree(), capturedAt: "2026-12-17T15-28-33", file: "x.png").utf8)) as? [String: Any])
        #expect(usual["skipCountersShown"] == nil)
    }

    @Test func theDashboardSaysNotShownRatherThanAQuestionMark() {
        var reading = waveThree()
        (reading.attackSkips, reading.healthSkips, reading.skipsNotShown) = (nil, nil, true)
        let record = waveRecord(reading)
        #expect(!record.skipsShown)
        #expect(record.skipText(record.attackSkips) == "not shown")
        let unread = WaveRecord(tier: 7, wave: 3)
        #expect(unread.skipText(nil) == "?")
        #expect(waveRecord(waveThree()).skipText(0) == "0")
    }
}
}

@Suite struct SecondLooksTests {
    @Test func anIncompleteReadingIsLookedAtAgain() {
        var looks = SecondLooks()
        do { let asked = looks.read(trip: 1, battle: 1, complete: false); #expect(asked) }
        do { let asked = looks.read(trip: 1, battle: 1, complete: true); #expect(!asked) }
    }

    @Test func threeWavesRunningWithNoCompleteReadingStopTheLooks() {
        var looks = SecondLooks()
        for trip in 1...3 {
            do { let asked = looks.read(trip: trip, battle: 1, complete: false); #expect(asked, "trip \(trip)") }
            do { let asked = looks.read(trip: trip, battle: 1, complete: false); #expect(asked, "trip \(trip), its second look") }
        }
        do { let asked = looks.read(trip: 4, battle: 1, complete: false); #expect(!asked) }
        #expect(looks.saysGivenUp)
        do { let asked = looks.read(trip: 4, battle: 1, complete: false); #expect(!asked) }
        #expect(!looks.saysGivenUp)
        do { let asked = looks.read(trip: 5, battle: 1, complete: false); #expect(!asked) }
        #expect(!looks.saysGivenUp)
    }

    @Test func aCompleteReadingStartsTheLooksAgain() {
        var looks = SecondLooks()
        for trip in 1...4 { _ = looks.read(trip: trip, battle: 1, complete: false) }
        do { let asked = looks.read(trip: 5, battle: 1, complete: true); #expect(!asked) }
        do { let asked = looks.read(trip: 6, battle: 1, complete: false); #expect(asked) }
    }

    @Test func aWaveCompleteOnItsSecondLookIsNoWaveWithout() {
        var looks = SecondLooks()
        for trip in 1...10 {
            do { let asked = looks.read(trip: trip, battle: 1, complete: false); #expect(asked, "trip \(trip)") }
            _ = looks.read(trip: trip, battle: 1, complete: true)
        }
    }

    @Test func aNewBattleStartsTheLooksAgain() {
        var looks = SecondLooks()
        for trip in 1...4 { _ = looks.read(trip: trip, battle: 1, complete: false) }
        do { let asked = looks.read(trip: 5, battle: 1, complete: false); #expect(!asked) }
        do { let asked = looks.read(trip: 6, battle: 2, complete: false); #expect(asked) }
    }
}

@Suite struct BossMisfitsTests {
    /// Waves 4753 and 4755 of 2026-12-25 05:07: the second asks, and the 35 after it do not.
    @Test func twoWavesRunningWithTheBossAloneAmissAskForTheListOnce() {
        var misfits = BossMisfits()
        do { let asked = misfits.read(trip: 1, battle: 2, wave: 4753, misfits: true, complete: false, kept: 0.272); #expect(!asked) }
        // The same wave looked at again is one wave.
        do { let asked = misfits.read(trip: 1, battle: 2, wave: 4753, misfits: true, complete: false, kept: 0.272); #expect(!asked) }
        do { let asked = misfits.read(trip: 2, battle: 2, wave: 4755, misfits: true, complete: false, kept: 0.272); #expect(asked) }
        for trip in 3...37 {
            let asked = misfits.read(trip: trip, battle: 2, wave: 4755 + trip, misfits: true, complete: false, kept: 0.272)
            #expect(!asked, "trip \(trip)")
        }
    }

    @Test func aCompleteReadingBetweenThemIsNoRun() {
        var misfits = BossMisfits()
        _ = misfits.read(trip: 1, battle: 1, wave: 100, misfits: true, complete: false, kept: 0.272)
        _ = misfits.read(trip: 2, battle: 1, wave: 101, misfits: false, complete: true, kept: 0.272)
        do { let asked = misfits.read(trip: 3, battle: 1, wave: 102, misfits: true, complete: false, kept: 0.272); #expect(!asked) }
        // Incomplete for something else: neither a misfit nor the end of a run of them.
        do { let asked = misfits.read(trip: 4, battle: 1, wave: 103, misfits: false, complete: false, kept: 0.272); #expect(!asked) }
        do { let asked = misfits.read(trip: 5, battle: 1, wave: 104, misfits: true, complete: false, kept: 0.272); #expect(asked) }
    }

    /// A list that came back with the same figure is not asked for again at once; one with another
    /// figure, a hundred waves on, or another battle, is.
    @Test func theListIsAskedForAgainOnlyOnceSomethingHasChanged() {
        // Two waves more with the Boss amiss: whether either asked. (A run that has not been answered goes on.)
        func asks(wave: Int, kept: Double?, battle: Int = 1, after first: inout BossMisfits) -> Bool {
            let one = first.read(trip: wave, battle: battle, wave: wave, misfits: true, complete: false, kept: kept)
            let other = first.read(trip: wave + 1, battle: battle, wave: wave + 1, misfits: true, complete: false, kept: kept)
            return one || other
        }
        var misfits = BossMisfits()
        do { let asked = asks(wave: 500, kept: 0.272, after: &misfits); #expect(asked) }
        do { let asked = asks(wave: 510, kept: 0.272, after: &misfits); #expect(!asked) }
        do { let asked = asks(wave: 520, kept: 0.269, after: &misfits); #expect(asked) }
        do { let asked = asks(wave: 560, kept: 0.269, after: &misfits); #expect(!asked) }
        do { let asked = asks(wave: 640, kept: 0.269, after: &misfits); #expect(asked) }
        do { let asked = asks(wave: 10, kept: 0.269, battle: 2, after: &misfits); #expect(asked) }
    }
}
