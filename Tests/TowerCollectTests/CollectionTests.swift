// How much a battle is filmed (Collection.swift): full, lean, or auto by the battles already
// recorded of its kind. None of it needs the game.

import Foundation
import Testing
@testable import towercollect

@Suite struct CollectionTests {
    private let t7 = CoverageKey(tier: 7, tournament: false, build: 1320)

    /// Auto films every wave until the kind has enough battles recorded in full; a tournament always.
    @Test func autoGoesByWhatIsRecorded() {
        #expect(collectMode(asked: "auto", key: t7, coverage: [t7: 2], enough: 3, every: 50).0 == .full)
        let lean = collectMode(asked: "auto", key: t7, coverage: [t7: 9], enough: 3, every: 50)
        #expect(lean.0 == .lean && lean.1.contains("Tier 7, build 1320 has 9 battles recorded in full") && lean.1.contains("every 50 waves"))
        // Another build is another kind: it starts full again.
        #expect(collectMode(asked: "auto", key: CoverageKey(tier: 7, tournament: false, build: 1330), coverage: [t7: 9], enough: 3, every: 50).0 == .full)
        #expect(collectMode(asked: "auto", key: CoverageKey(tier: 5, tournament: true, build: 1320), coverage: [CoverageKey(tier: 5, tournament: true, build: 1320): 40], enough: 3, every: 50).0 == .full)
        // Not known yet: every wave.
        #expect(collectMode(asked: "auto", key: nil, coverage: [t7: 9], enough: 3, every: 50).0 == .full)
        // No export read: the newest build recorded for the tier stands for the game's.
        let unknown = collectMode(asked: "auto", key: CoverageKey(tier: 7, tournament: false, build: nil), coverage: [t7: 9, CoverageKey(tier: 7, tournament: false, build: 1301): 1], enough: 3, every: 50)
        #expect(unknown.0 == .lean && unknown.1.contains("the newest recorded"))
        #expect(collectMode(asked: "auto", key: CoverageKey(tier: 9, tournament: false, build: nil), coverage: [t7: 9], enough: 3, every: 50).0 == .full)
        #expect(collectMode(asked: "auto", key: t7, coverage: nil, enough: 3, every: 50).0 == .full)
        // Asked for, it is what was asked for.
        #expect(collectMode(asked: "full", key: t7, coverage: [t7: 99], enough: 3, every: 50).0 == .full)
        #expect(collectMode(asked: "lean", key: CoverageKey(tier: 5, tournament: true, build: nil), coverage: nil, enough: 3, every: 50).0 == .lean)
    }

    /// The battles counted are those with 300 rows or more, in folders that did not collect lean.
    @Test func theCoverageCountsBattlesRecordedInFull() {
        let now = Date()
        func battle(_ tier: Int, rows: Int, tournament: Bool = false) -> BattleSummary {
            var told = BattleSummary(id: 1, tier: tier, firstWave: 1, lastWave: rows, began: now, lastAt: now)
            told.rows = rows
            told.tournament = tournament
            return told
        }
        var full = FolderDigest(name: "a", started: now, lastAt: now, battles: [battle(7, rows: 3000), battle(7, rows: 20), battle(5, rows: 800, tournament: true)])
        full.gameVersion = 1320
        var lean = FolderDigest(name: "b", started: now, lastAt: now, battles: [battle(7, rows: 400)])
        (lean.gameVersion, lean.collect) = (1320, "lean")
        var old = FolderDigest(name: "c", started: now, lastAt: now, battles: [battle(7, rows: 2000)])
        old.gameVersion = 1301
        let counted = coverage(of: [full, lean, old])
        #expect(counted[t7] == 1 && counted[CoverageKey(tier: 7, tournament: false, build: 1301)] == 1)
        #expect(counted[CoverageKey(tier: 5, tournament: true, build: 1320)] == 1)
    }

    /// The command line's switches, and "Every wave" said in a driven run.
    @Test func theCommandLineSaysHowMuchIsFilmed() throws {
        #expect(try parseOptions([]).collect == "auto")
        #expect(try parseOptions(["--collect", "lean", "--sample-every", "25"]).sampleEvery == 25)
        #expect(try parseOptions(["--every-wave"]).collect == "full")
        #expect(try parseOptions(["--coverage", "5"]).coverageBattles == 5)
        func refused(_ arguments: String...) -> String? {
            do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
        }
        #expect(refused("--collect", "some") == "--collect takes auto, full or lean")
        #expect(refused("--sample-every", "1") != nil)
        #expect(refused("--every-wave", "--collect", "lean") == "--every-wave does not go with --collect lean")
        #expect(refused("--no-stats", "--collect", "lean") != nil)
    }
}

extension SharedStateTests {
    /// A lean battle at home: which turns are filmed, and how the row of a film stands for the waves let by.
    @Suite struct LeanWaveTests {
        private func fresh(at wave: Int, trips: Int = 5) {
            options = Options()
            options.stats = true
            driver.lastPanelKey = "Tier7-Wave\(wave)"
            driver.tripsBegun = trips
            driver.spineWave = nil
            driver.passedSinceTrip = 0
            home = HomeState()
            collection = CollectionState()
            collection.mode = .lean
            collection.nextFilm = wave + 50
        }

        @Test func aLeanBattleFilmsItsSamplesAndWhatItsDecisionsNeed() {
            let (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore) = (options, driver.lastPanelKey, driver.tripsBegun, home, collection)
            defer { (options, driver.lastPanelKey, driver.tripsBegun, home, collection) = (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore) }
            fresh(at: 1000)
            #expect(!leanFilmDue(tile: 1001))
            #expect(leanFilmDue(tile: 1050))
            // A tile lower than the film's (a new battle), or far ahead (a misread, or a long time away).
            #expect(leanFilmDue(tile: 3))
            #expect(leanFilmDue(tile: 1011))
            // The battle's first waves, and a battle with no film counted from yet.
            fresh(at: 1000, trips: 1)
            #expect(leanFilmDue(tile: 1001))
            fresh(at: 1000)
            collection.nextFilm = nil
            #expect(leanFilmDue(tile: 1001))
            // Demon Mode waiting for Second Wind: only the film reads its count.
            fresh(at: 1000)
            options.demonOnSecondWind = true
            #expect(leanFilmDue(tile: 1001) == !driver.demon.isOff)
            // Tapped, with the count yet to say so: filmed on until it has, for Nuke's watch goes by the count of
            // Second Wind. (Until 2026-12-27 only where a card swap waited: the next film was fifty waves on.)
            let demonBefore = driver.demon
            defer { driver.demon = demonBefore }
            options.demonOnSecondWind = false
            driver.demon.tapped(after: nil, wave: 1000)
            #expect(driver.demon.tapUnconfirmed != nil && leanFilmDue(tile: 1001))
            driver.demon.tapUnconfirmed = nil
            #expect(!leanFilmDue(tile: 1001))
        }

        @Test func theWavesLetByMoveWhatIsDecidedByAndTheFilmsRowStandsForThem() {
            let (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, wavePassed) = (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.wavesPassedOver)
            defer { (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.wavesPassedOver) = (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, wavePassed) }
            fresh(at: 1000)
            for tile in 1001...1049 { letLeanWaveBy(tile) }
            #expect(driver.wave == 1000 && driver.waveNow == 1049 && driver.shownNow == 5 + 49)
            #expect(home.barDue && home.stripDue && home.passed == 1049)
            // What happens meanwhile is said at the wave the game is on.
            #expect(titleNow() == "Tier7-Wave1049")
            // The film at wave 1050: its trip begins, and the trip that ended stands for the 49 let by.
            driver.startNextTrip("Tier7-Wave1050", away: 0.2, passed: max(1, driver.passedSinceTrip))
            #expect(driver.tripPassedBefore == 49 && driver.wave == 1050 && driver.waveNow == 1050 && driver.passedSinceTrip == 0 && driver.spineWave == nil)
            #expect(driver.tripsBegun == 5 + 1 + 49)
        }

        // 2026-12-28: a Tier 15 battle started from the main menu behind a Tier 7 farm. For the 45 s to its set-up
        // it was filmed by Tier 7's count, and its perks and its start were said at "Tier 7, wave 4700".
        @Test func aBattleTheCaptureHasJustStartedIsNotSaidOrFilmedByTheTitleOfTheOneBefore() {
            let (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, asked, stale) = (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.tierAsked, driver.titleIsLastBattles)
            defer { (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.tierAsked) = (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, asked); driver.titleIsLastBattles = stale }
            fresh(at: 4700)
            #expect(titleNow() == "Tier7-Wave4700" && battleKey()?.tier == 7 && driver.waveRead == 4700)
            // Counted as the next battle (`restartBattle`), and the main menu set to Tier 15 (`pauseAtOnce`).
            driver.titleIsLastBattles = true
            driver.tierAsked = 15
            #expect(titleNow() == nil && driver.waveRead == nil)
            #expect(battleKey()?.tier == 15)
            // The trips still go by the title kept: the new battle's first wave is lower than it.
            #expect(driver.wave == 4700)
            // Its own title, read at the set-up, which lets the tier asked go.
            driver.tierAsked = nil
            driver.startNextTrip("Tier15-Wave1")
            #expect(!driver.titleIsLastBattles && titleNow() == "Tier15-Wave1" && battleKey()?.tier == 15 && driver.waveRead == 1)
        }

        // 2026-12-16: waves 890 to 920 of an Intro Sprint let by, and the next row said "since W884".
        @Test func wavesLetByInTensAreCountedToTheLastOfThem() {
            let (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, wavePassed) = (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.wavesPassedOver)
            defer { (options, driver.lastPanelKey, driver.tripsBegun, home, collection, driver.wavesPassedOver) = (optionsBefore, keyBefore, tripsBefore, homeBefore, collectionBefore, wavePassed) }
            fresh(at: 880)
            for tile in [890, 900, 910, 920] { letLeanWaveBy(tile) }
            driver.startNextTrip("Tier5-Wave921", away: 0.2, passed: max(1, driver.passedSinceTrip))
            #expect(driver.tripPassedBefore == 4 && driver.tripPassedThrough == 920)
            var record = StatsRecord(wave: 880)
            (record.passedOver, record.passedLast) = (4, 920)
            #expect(record.lastWave == 920)
            record.passedLast = nil
            #expect(record.lastWave == 884)
        }
    }
}
