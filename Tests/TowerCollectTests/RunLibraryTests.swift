// The runs under out/: a folder read quickly into its battles, and folders joined into runs.

import Foundation
import Testing
@testable import towercollect

/// A folder of made-up runs' folders, taken away when the test ends.
final class MadeUpRuns {
    let root = NSTemporaryDirectory() + "towercollect-runs-\(UUID().uuidString)"

    init() { try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(atPath: root) }

    /// A time of day on 2026-12-02 as the files write one.
    static func stamp(_ seconds: Int) -> String { String(format: "2026-12-02T%02d-%02d-%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }

    /// Writes a folder named for when it started (seconds into the day), with a row to each of
    /// `waves` ten seconds apart from its start, and the lines of events and passes given.
    @discardableResult
    func folder(at start: Int, tier: Int = 7, waves: [Int], events: [String] = [], sweeps: [String] = [], run: [String: Any] = [:], coins: Bool = true) -> String {
        let name = Self.stamp(start), path = "\(root)/\(name)"
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        var said: [String: Any] = ["schema": 3, "app": "The Tower"]
        for (key, value) in run { said[key] = value }
        try? JSONSerialization.data(withJSONObject: said).write(to: URL(fileURLWithPath: "\(path)/run.json"))
        let rows = waves.enumerated().map { index, wave in
            #"{"capturedAt":"\#(Self.stamp(start + 10 * (index + 1)))","tier":\#(tier),"panelWave":\#(wave),"complete":true,"reader":"match","battle":1,"#
                + #""enemies":{"Basic":{"chance":"70%"}},"stats":{"Total Enemies":"\#(wave * 40)"},"statsAt":"end""#
                + (coins ? #","statsMore":{"Coins/Coins Earned":"\#(wave).00M"}}"# : "}")
        }
        if !rows.isEmpty { try? rows.joined(separator: "\n").write(toFile: "\(path)/readings.jsonl", atomically: true, encoding: .utf8) }
        if !events.isEmpty { try? events.joined(separator: "\n").write(toFile: "\(path)/events.jsonl", atomically: true, encoding: .utf8) }
        if !sweeps.isEmpty { try? sweeps.joined(separator: "\n").write(toFile: "\(path)/stats-sections.jsonl", atomically: true, encoding: .utf8) }
        return name
    }

    func event(_ at: Int, _ kind: String, _ more: String = "") -> String { #"{"at":"\#(Self.stamp(at))-000","kind":"\#(kind)"\#(more.isEmpty ? "" : "," + more)}"# }

    func digests() -> [FolderDigest] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted().compactMap { digestFolder("\(root)/\($0)") }
    }
}

@MainActor @Suite struct RunLibraryTests {
    @Test func aFolderIsReadIntoItsBattles() {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...5) + Array(1...3), events: [
            runs.event(36020, "adGems", #""claimed":1,"gemsBefore":10,"gemsAfter":16"#),
            runs.event(36055, "battleEnded", #""wave":6,"killedBy":"Boss","by":"GAME STATS""#),
            runs.event(36056, "roundStats", #""rows":145,"sections":{"Battle Report":{"Coins Earned":"5.50M","Cells Earned":"7","Real Time":"2m 0s"}}"#),
            runs.event(36070, "upgradeBought", #""stat":"Damage","levels":3,"cost":1200"#),
        ])
        let digest = digestFolder("\(runs.root)/\(name)")
        #expect(digest?.name == name && digest?.battles.count == 2)
        let first = digest?.battles.first, second = digest?.battles.last
        #expect(first?.firstWave == 1 && first?.lastWave == 5 && first?.rows == 5 && first?.tier == 7)
        #expect(first?.endedAt == 6 && first?.endedBy == "Boss" && first?.gems == 6)
        // The game's account of the battle is the last word on its coins; the second has its rows'.
        #expect(first?.coins == "5.50M" && first?.cells == "7" && first?.figuresFrom == .roundStats && first?.ranSeconds == 120)
        #expect(second?.coins == "3.00M" && second?.figuresFrom == .rows && second?.upgradeLevels == 3 && second?.enemies == "120")
        // A folder that is no run's is passed over.
        try? FileManager.default.createDirectory(atPath: "\(runs.root)/sdk-fixtures", withIntermediateDirectories: true)
        #expect(digestFolder("\(runs.root)/sdk-fixtures") == nil)
    }

    /// Wave 1, the end, and the next battle first read at wave 2: 2026-12-16 13:21 was shown as one battle.
    @Test func aBattleThatEndedAtOnceIsNotPutTogetherWithTheNext() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [1, 2, 3], events: [runs.event(36015, "battleEnded", #""battle":1,"wave":1,"by":"GAME STATS""#)])
        let path = "\(runs.root)/\(name)/readings.jsonl"
        #expect(digestFolder("\(runs.root)/\(name)")?.battles.count == 1)
        var rows = try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n")
        for index in 1...2 { rows[index] = rows[index].replacingOccurrences(of: #""battle":1"#, with: #""battle":2"#) }
        try rows.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        let battles = try #require(digestFolder("\(runs.root)/\(name)")).battles
        #expect(battles.map(\.firstWave) == [1, 2] && battles.map(\.rows) == [1, 2] && battles[0].endedAt == 1 && battles[1].endedAt == nil)
    }

    @Test func theQuickReadingAgreesWithTheRunReadInFull() {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...6) + Array(1...4) + Array(1...2), events: [
            runs.event(36015, "floatingGem", #""found":true,"gemsBefore":5,"gemsAfter":7"#),
            runs.event(36062, "battleEnded", #""wave":7,"killedBy":"Ranged","by":"GAME STATS""#),
            runs.event(36063, "roundStats", #""rows":145,"sections":{"Battle Report":{"Coins Earned":"6.60M","Cells Earned":"2","Real Time":"1m 30s"}}"#),
            runs.event(36085, "upgradeBought", #""stat":"Health","levels":2,"cost":800"#),
        ], sweeps: [
            #"{"at":"\#(MadeUpRuns.stamp(36035))-000","kind":"statsSweep","title":"Tier7-Wave3","sections":{"Battle Report":{"Coins Earned":"3.10M","Game Time":"4m 0s"}}}"#,
            #"{"at":"\#(MadeUpRuns.stamp(36095))-000","kind":"statsSweep","title":"Tier7-Wave3","sections":{"Battle Report":{"Coins Earned":"3.20M","Cells Earned":"1"}}}"#,
        ])
        let model = CaptureModel()
        model.replaying = true
        for step in replaySteps("\(runs.root)/\(name)") { model.replay(step) }
        #expect(model.battles.count == 3)
        #expect(digestFolder("\(runs.root)/\(name)")?.battles == model.battles)
    }

    @Test func aFolderStartedAgainAfterACrashJoinsTheRunBeforeIt() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        // `./capture` starts the tool again four seconds after the last row: the battle carries on.
        let second = runs.folder(at: 36204, waves: Array(21...30), events: [runs.event(36205, "relaunched", #""count":1,"reason":"crash""#)])
        // And again, this time into a new battle: the same run, another battle of it.
        let third = runs.folder(at: 36310, waves: Array(1...4), events: [runs.event(36311, "relaunched", #""count":2,"reason":"crash""#),
                                                                          runs.event(36312, "battleStarted", #""by":"RETRY""#)])
        let stitched = stitchRuns(runs.digests())
        #expect(stitched.count == 1)
        #expect(stitched[0].id == first && stitched[0].folders == [first, second, third] && stitched[0].restarts == 2)
        #expect(stitched[0].battles.map { $0.id } == [1, 2])
        #expect(stitched[0].battles[0].firstWave == 1 && stitched[0].battles[0].lastWave == 30 && stitched[0].battles[0].rows == 30)
        #expect(stitched[0].battles[0].coins == "30.00M" && stitched[0].battles[1].lastWave == 4)
        // A start after a crash that comes too late, or of another count, is a run of its own.
        let late = runs.folder(at: 50000, waves: Array(31...35), events: [runs.event(50001, "relaunched", #""count":3,"reason":"crash""#)])
        #expect(stitchRuns(runs.digests()).map { $0.id } == [first, late])
    }

    @Test func aBattleCarriedOnByHandJoinsWithinTheGap() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(455...463))
        // Started again by hand ten seconds later, two waves on: no mark, the same battle.
        let second = runs.folder(at: 36100, waves: Array(465...470))
        #expect(stitchRuns(runs.digests()).map { $0.folders } == [[first, second]])
        #expect(stitchRuns(runs.digests())[0].battles.map { "\($0.firstWave)–\($0.lastWave)" } == ["455–470"])
        // The wave the tool stopped on, read again by the next start, is one row.
        let third = runs.folder(at: 36200, waves: Array(470...472))
        #expect(stitchRuns(runs.digests())[0].battles[0].rows == 9 + 6 + 2 && stitchRuns(runs.digests())[0].folders.last == third)
        // More than half an hour later it is another sitting.
        let later = runs.folder(at: 36200 + 40 + Int(runJoinGapSeconds) + 60, waves: Array(900...905))
        #expect(stitchRuns(runs.digests()).map { $0.id } == [first, later])
    }

    /// The game's own clock tells a battle taken up again hours later from another one: one that had
    /// run longer than the gap began before the gap did.
    @Test func aBattleTakenUpHoursLaterIsTheSameByTheGamesClock() throws {
        /// A folder of a battle's first waves, and two hours later one of later waves, its battle
        /// having run as long as `clock` says (or not saying).
        func made(_ clock: String?) -> (MadeUpRuns, first: String, second: String) {
            let runs = MadeUpRuns()
            let first = runs.folder(at: 36000, waves: Array(1...20))
            let sweep = clock.map { [#"{"at":"\#(MadeUpRuns.stamp(43455))-000","kind":"statsSweep","title":"Tier7-Wave505","sections":{"Battle Report":{"Coins Earned":"505.00M","Real Time":"\#($0)"}}}"#] } ?? []
            return (runs, first, runs.folder(at: 43400, waves: Array(500...505), sweeps: sweep))
        }
        let (runs, first, second) = made("2h 5m 0s")
        let joined = stitchRuns(runs.digests())
        #expect(joined.map { $0.folders } == [[first, second]] && joined[0].restarts == 1)
        // One battle, whose coins are the game's account of all of it, and not that and its beginning's.
        #expect(joined[0].battles.map { "\($0.firstWave)–\($0.lastWave)" } == ["1–505"] && joined[0].battles[0].coins == "505.00M")
        // The two hours between are not taken for time recorded.
        let gap = try #require(joined[0].battles[0].gaps.first)
        #expect(joined[0].battles[0].gaps.count == 1 && gap.from == stampDate(MadeUpRuns.stamp(36200)) && gap.to == stampDate(MadeUpRuns.stamp(43410)))
        // The run opened has it as the list has.
        let library = RunLibrary(root: runs.root, cacheFolder: nil)
        library.readNow()
        #expect(library.openNow(first)?.battles == joined[0].battles)
        library.close()
        // A battle that had run for less than the gap, or within a minute or two of it, is another; so
        // is one whose clock was not read.
        for clock in ["1h 50m 0s", "2h 1m 0s", nil] {
            let (runs, first, second) = made(clock)
            #expect(stitchRuns(runs.digests()).map { $0.folders } == [[first], [second]], "\(clock ?? "no clock")")
        }
    }

    /// A battle's kind is what the game's export said in it: the event's own word, or (for a copy
    /// kept before the event said) the copy's.
    @Test func aBattleIsADissonantRunWhenItsExportSaysSo() {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...5) + Array(1...3) + Array(1...2), events: [
            runs.event(36020, "exportSaved", #""why":"rewrite","battle":1,"file":"exports/a.json","dissonant":"Utility""#),
            // As the next battle starts, before its first wave: not this battle's.
            runs.event(36055, "exportSaved", #""why":"start","battle":2,"file":"exports/b.json","dissonant":false"#),
            runs.event(36075, "exportSaved", #""why":"rewrite","battle":2,"file":"exports/c.json","dissonant":false"#),
            runs.event(36095, "exportSaved", #""why":"rewrite","battle":3,"file":"exports/old.json""#),
        ])
        try? FileManager.default.createDirectory(atPath: "\(runs.root)/\(name)/exports", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: "\(runs.root)/\(name)/exports/old.json", contents: Data(#"{"RoundActiveBool":true,"DissonanceActive":true,"DissonanceSelected":1}"#.utf8))
        let battles = digestFolder("\(runs.root)/\(name)")?.battles ?? []
        #expect(battles.map { $0.dissonant } == ["Utility", nil, "Attack"])
        #expect(battles.map { $0.kindSaid } == [true, true, true])
        #expect(battles.map { RemoteBattle($0).dissonant } == ["Utility", nil, "Attack"])
    }

    /// The Dissonant run of 2026-12-19 13:19 (Attack): its start copy was of the export written at the
    /// main menu 211 s before, said "dissonant": false, and was the battle's first word.
    @Test func aStartCopyWrittenBeforeTheBattleDoesNotSayItsKind() {
        let runs = MadeUpRuns()
        // Rows at 10:00:10 to 10:00:50, waves 1 to 5.
        let seen = runs.folder(at: 36000, waves: Array(1...5), events: [
            runs.event(36012, "exportSaved", #""why":"start","battle":1,"file":"exports/a.json","ageSeconds":211,"dissonant":false"#),
            runs.event(36030, "exportSaved", #""why":"rewrite","battle":1,"file":"exports/b.json","ageSeconds":2,"dissonant":"Attack""#),
            runs.event(36040, "exportSaved", #""why":"rewrite","battle":1,"file":"exports/c.json","ageSeconds":3,"dissonant":"Attack""#),
        ])
        #expect(digestFolder("\(runs.root)/\(seen)")?.battles.map { $0.dissonant } == ["Attack"])
        // Met part way, a start copy from before its first row is the battle's own.
        let met = runs.folder(at: 40000, waves: [3675, 3676], events: [
            runs.event(40012, "exportSaved", #""why":"start","battle":1,"file":"exports/a.json","ageSeconds":211,"dissonant":"Utility""#),
        ])
        #expect(digestFolder("\(runs.root)/\(met)")?.battles.map { $0.dissonant } == ["Utility"])
        // And one written since the battle's first row stands, whatever it is called.
        let written = runs.folder(at: 50000, waves: Array(1...5), events: [
            runs.event(50030, "exportSaved", #""why":"start","battle":1,"file":"exports/a.json","ageSeconds":5,"dissonant":"Defense""#),
            runs.event(50040, "exportSaved", #""why":"rewrite","battle":1,"file":"exports/b.json","ageSeconds":2,"dissonant":false"#),
        ])
        #expect(digestFolder("\(runs.root)/\(written)")?.battles.map { $0.dissonant } == ["Defense"])
    }

    /// A digest kept before 2026-12-25 has such a battle as a usual one: its export copies' lines are
    /// read again, and no other file of the folder.
    @Test func aDigestKeptWithKindsReadOtherwiseHasItsExportCopiesReadAgain() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...5), events: [
            runs.event(36012, "exportSaved", #""why":"start","battle":1,"file":"exports/a.json","ageSeconds":211,"dissonant":false"#),
            runs.event(36030, "exportSaved", #""why":"rewrite","battle":1,"file":"exports/b.json","ageSeconds":2,"dissonant":"Attack""#),
        ]), cache = runs.root + "-cache"
        defer { try? FileManager.default.removeItem(atPath: cache) }
        _ = folderDigests(under: runs.root, except: nil, cacheFolder: cache)
        // The cache as it was left before: the battle's kind said, and not Dissonant.
        let kept = "\(cache)/\(try #require(try FileManager.default.contentsOfDirectory(atPath: cache).first))"
        func asBefore(_ value: Any) -> Any {
            if let object = value as? [String: Any] { return object.filter { !["dissonant", "kindReadAs"].contains($0.key) }.mapValues(asBefore) }
            return (value as? [Any])?.map(asBefore) ?? value
        }
        let old = asBefore(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: kept))))
        try JSONSerialization.data(withJSONObject: old).write(to: URL(fileURLWithPath: kept))
        // The rows blanked with their size and date as they were: a folder read again would have no battle.
        let rows = "\(runs.root)/\(name)/readings.jsonl"
        let attributes = try FileManager.default.attributesOfItem(atPath: rows)
        try String(repeating: " ", count: (attributes[.size] as? NSNumber)?.intValue ?? 0).write(toFile: rows, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: attributes[.modificationDate] as Any], ofItemAtPath: rows)
        for _ in 1...2 {
            let battle = try #require(folderDigests(under: runs.root, except: nil, cacheFolder: cache).first?.battles.first)
            #expect(battle.lastWave == 5 && battle.dissonant == "Attack" && battle.kindSaid == true)
        }
    }

    /// A long time with no row (the Mac asleep, the game left paused) is told apart from the rest.
    @Test func aBattleKeepsItsCardPresetAndItsCourseByTheWave() throws {
        let runs = MadeUpRuns()
        // A pass through STATS at each of these waves, a second apart from 10:00:20, the Battle
        // Report saying a million coins a wave and two seconds a wave.
        let passed = [1, 2, 49, 50, 51, 99, 100, 149, 150, 160]
        func pass(_ wave: Int, _ index: Int) -> String {
            #"{"at":"\#(MadeUpRuns.stamp(36020 + index))-000","kind":"statsSweep","title":"Tier7-Wave\#(wave)","sections":{"Battle Report":{"Coins Earned":"\#(wave).00M","Real Time":"\#(wave * 2)s"}}}"#
        }
        let name = runs.folder(at: 36000, waves: Array(1...3), events: [
            runs.event(36011, "upgradePreset", #""cardPreset":"Farm","to":"Farm""#),
            runs.event(36015, "exportSaved", #""cardPreset":"Push","dissonant":"","file":"exports/b1.json""#),
        ], sweeps: passed.enumerated().map { pass($1, $0) })
        let battle = try #require(digestFolder("\(runs.root)/\(name)")?.battles.first)
        // The newest word on the cards stands.
        #expect(battle.cardPreset == "Push")
        // The first pass of every fifty waves, and the last pass: not every pass.
        #expect(battle.course.map(\.wave) == [1, 50, 100, 150, 160])
        #expect(battle.course.last == BattleSummary.CoursePoint(wave: 160, coins: 160e6, seconds: 320))
        // As the app is told it: the wave, the coins and the seconds; and nothing for a battle with no pass.
        let told = RemoteBattle(battle)
        #expect(told.cardPreset == "Push" && told.course?.first == [1, 1e6, 2] && told.course?.count == 5)
        #expect(RemoteBattle(BattleSummary(id: 1, tier: 7, firstWave: 1, lastWave: 2, began: Date(), lastAt: Date())).course == nil)
        // A pass that says no time, or comes out of order, is left out; a later part's points follow on.
        var charted = battle
        charted.chart(wave: 170, report: ["Coins Earned": "170.00M"])
        charted.chart(wave: 120, report: ["Coins Earned": "120.00M", "Real Time": "4m 0s"])
        #expect(charted.course == battle.course)
        var later = BattleSummary(id: 1, tier: 7, firstWave: 160, lastWave: 210, began: battle.lastAt, lastAt: battle.lastAt)
        later.chart(wave: 200, report: ["Coins Earned": "200.00M", "Real Time": "6m 40s"])
        later.chart(wave: 210, report: ["Coins Earned": "210.00M", "Real Time": "7m 0s"])
        charted.absorb(later)
        #expect(charted.course.map(\.wave) == [1, 50, 100, 150, 200, 210] && charted.cardPreset == "Push")
        // A pass that says the cells has them on its point, and the app is told them as a fourth figure.
        var cells = BattleSummary(id: 1, tier: 7, firstWave: 1, lastWave: 60, began: battle.began, lastAt: battle.lastAt)
        cells.chart(wave: 10, report: ["Coins Earned": "10.00M", "Real Time": "20s"])
        cells.chart(wave: 60, report: ["Coins Earned": "60.00M", "Real Time": "2m 0s", "Cells Earned": "1.25K"])
        #expect(cells.course.map(\.cells) == [nil, 1250])
        #expect(RemoteBattle(cells).course == [[10, 10e6, 20], [60, 60e6, 120, 1250]])
    }

    /// health.csv for a folder: each line's second of the day, wave, current and maximum, and why it is suspect.
    private func writeHealth(_ runs: MadeUpRuns, _ name: String, _ lines: [(at: Int, wave: Int?, current: Int, max: Int, suspect: String)]) throws {
        let text = [healthCsvHeader] + lines.map { "\(MadeUpRuns.stamp($0.at))-500,7,\($0.wave.map(String.init) ?? ""),x,y,\($0.current),\($0.max),glyph,\(csvField($0.suspect))" }
        try text.joined(separator: "\n").write(toFile: "\(runs.root)/\(name)/health.csv", atomically: true, encoding: .utf8)
    }

    @Test func aBattleKeepsItsHealthByTheWaveAndTheLeastItWas() throws {
        let runs = MadeUpRuns()
        // Two battles: rows at 10:00:10 to :30 and at :40 and :50.
        let name = runs.folder(at: 36000, waves: [48, 60, 110, 1, 2])
        try writeHealth(runs, name, [
            (36005, nil, 900, 100, ""), (36010, 48, 1600, 100, ""), (36011, 49, 40, 100, ""), (36012, 49, 1500, 110, ""),
            // (Suspect: a suffix misread. It says nothing of the battle.)
            (36013, 49, 1, 110, "current is 0.01 of what it was, and back"),
            (36020, 60, 1700, 120, ""), (36030, 110, 1800, 130, ""), (36032, 112, 0, 130, ""),
            // Before the next battle's first row, at its wave 1.
            (36036, 1, 50, 50, ""), (36050, 2, 45, 50, ""), (36051, 900, 7, 50, ""),
        ])
        let battles = try #require(digestFolder("\(runs.root)/\(name)")?.battles)
        typealias Point = BattleSummary.HealthPoint
        #expect(battles.count == 2)
        #expect(battles[0].health == [Point(wave: 49, total: 110, current: 1500, lowest: 40), Point(wave: 60, total: 120, current: 1700, lowest: 1700), Point(wave: 112, total: 130, current: 0, lowest: 0)])
        #expect(battles[1].health == [Point(wave: 2, total: 50, current: 45, lowest: 45)])
        #expect(RemoteBattle(battles[1]).health == [[2, 50, 45, 45]])
        // A later part's points follow on, and the stretch both were in is one point.
        var joined = battles[0]
        var later = BattleSummary(id: 1, tier: 7, firstWave: 112, lastWave: 160, began: joined.lastAt, lastAt: joined.lastAt)
        later.health = [Point(wave: 140, total: 140, current: 90, lowest: 30), Point(wave: 160, total: 150, current: 80, lowest: 80)]
        joined.absorb(later)
        #expect(joined.health?.map(\.wave) == [49, 60, 140, 160] && joined.health?[2].lowest == 0 && joined.health?[2].total == 140)
        // A folder with no health.csv says none, and the app is told none.
        let bare = runs.folder(at: 50000, waves: [1, 2, 3])
        let without = try #require(digestFolder("\(runs.root)/\(bare)")?.battles.first)
        #expect(without.health == nil && RemoteBattle(without).health == nil)
    }

    /// Once a battle has ended the bar shows the next one's health, and the tile the old wave for some ten seconds more.
    @Test func whatTheBarShowsOnceABattleHasEndedIsNotItsHealth() throws {
        let runs = MadeUpRuns()
        // Rows at 10:00:10 to :30 and at :40 and :50; the first battle ends at :32, and the second at :55.
        let name = runs.folder(at: 36000, waves: [48, 60, 110, 1, 2], events: [
            runs.event(36032, "battleEnded", #""wave":112,"by":"GAME STATS""#), runs.event(36055, "battleEnded", #""wave":3,"by":"GAME STATS""#),
        ])
        try writeHealth(runs, name, [
            (36010, 48, 1600, 100, ""), (36030, 110, 1800, 130, ""), (36031, 112, 0, 137, ""),
            // The next battle's, under the last wave of this one; and then under its own.
            (36034, 112, 18, 18, ""), (36036, 1, 18, 18, ""), (36050, 2, 45, 50, ""),
            // Nobody's: no battle after the second is in this folder.
            (36058, 3, 19, 19, ""), (36059, 1, 19, 19, ""),
        ])
        let battles = try #require(digestFolder("\(runs.root)/\(name)")?.battles)
        typealias Point = BattleSummary.HealthPoint
        #expect(battles[0].health == [Point(wave: 48, total: 100, current: 1600, lowest: 1600), Point(wave: 112, total: 137, current: 0, lowest: 0)])
        #expect(battles[1].health == [Point(wave: 2, total: 50, current: 45, lowest: 18)])
    }

    @Test(arguments: [["health", "healthRead", "healthReadAs"], ["healthReadAs"]]) func aDigestKeptWithHealthReadOtherwiseHasOnlyThatFileRead(missing: [String]) throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...20)), cache = runs.root + "-cache"
        defer { try? FileManager.default.removeItem(atPath: cache) }
        try writeHealth(runs, name, [(36100, 10, 1600, 100, "")])
        _ = folderDigests(under: runs.root, except: nil, cacheFolder: cache)
        // The cache as a tool of before 2026-12-18 left it: no battle in it has its health. And as one of before
        // 2026-12-21 did: it has, and as it was then read, past the battle's end.
        let kept = "\(cache)/\(try #require(try FileManager.default.contentsOfDirectory(atPath: cache).first))"
        func withoutHealth(_ value: Any) -> Any {
            if let object = value as? [String: Any] { return object.filter { !missing.contains($0.key) }.mapValues(withoutHealth) }
            return (value as? [Any])?.map(withoutHealth) ?? value
        }
        let old = withoutHealth(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: kept))))
        try JSONSerialization.data(withJSONObject: old).write(to: URL(fileURLWithPath: kept))
        // The rows blanked with their size and date as they were: a folder read again would have no battle.
        let rows = "\(runs.root)/\(name)/readings.jsonl"
        let attributes = try FileManager.default.attributesOfItem(atPath: rows)
        try String(repeating: " ", count: (attributes[.size] as? NSNumber)?.intValue ?? 0).write(toFile: rows, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: attributes[.modificationDate] as Any], ofItemAtPath: rows)
        for _ in 1...2 {
            let battle = try #require(folderDigests(under: runs.root, except: nil, cacheFolder: cache).first?.battles.first)
            #expect(battle.lastWave == 20 && battle.health == [BattleSummary.HealthPoint(wave: 10, total: 100, current: 1600, lowest: 1600)])
            // Kept now: the second time not even that file is read.
            try FileManager.default.removeItem(atPath: "\(runs.root)/\(name)/health.csv")
            try "".write(toFile: "\(runs.root)/\(name)/health.csv", atomically: true, encoding: .utf8)
        }
    }

    @Test func aCardPresetSwitchedBetweenBattlesIsTheNextBattles() throws {
        let runs = MadeUpRuns()
        // Two battles, their rows at 10:00:10 to :30 and :40 to :60. The phone switched the cards
        // between them: the end copy says the first battle's, the start copy and the upgrades the
        // second's, and all three come after the first battle's last row.
        let name = runs.folder(at: 36000, waves: [1, 2, 3, 1, 2, 3], events: [
            runs.event(36015, "exportSaved", #""why":"rewrite","cardPreset":"Farm","file":"exports/b1-rewrite.json""#),
            runs.event(36032, "battleEnded", #""wave":4,"by":"GAME STATS""#),
            runs.event(36033, "exportSaved", #""why":"end","cardPreset":"Farm","file":"exports/b1-end.json""#),
            runs.event(36035, "exportSaved", #""why":"start","cardPreset":"Push","file":"exports/b2-start.json""#),
            runs.event(36036, "upgradePreset", #""cardPreset":"Push","to":"Push""#),
        ])
        let battles = try #require(digestFolder("\(runs.root)/\(name)")?.battles)
        #expect(battles.count == 2)
        #expect(battles.first?.cardPreset == "Farm" && battles.last?.cardPreset == "Push")
    }

    /// A tournament after a farm is said at its set-up, before it has a wave of its own.
    @Test func theFarmBeforeATournamentIsNotOne() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [1, 2, 3, 1, 2, 3], events: [
            runs.event(36032, "battleEnded", #""wave":4,"by":"GAME STATS""#),
            runs.event(36036, "tournament", #""tier":"5+","by":"tile""#),
            runs.event(36062, "battleEnded", #""wave":4,"by":"TOURNAMENT STATS","league":"Gold","rank":6"#),
        ])
        let battles = try #require(digestFolder("\(runs.root)/\(name)")?.battles)
        #expect(battles.map(\.tournament) == [false, true])
    }

    /// A tournament the tool was started again in has its end, league and rank in the second folder.
    @Test func aTournamentCarriedOverARestartKeepsItsLeagueAndRank() throws {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: [1, 2, 3], events: [runs.event(36005, "tournament", #""tier":"5+","by":"tile""#)])
        runs.folder(at: 36060, waves: [4, 5, 6], events: [runs.event(36095, "battleEnded", #""wave":7,"by":"TOURNAMENT STATS","league":"Gold","rank":6"#)], run: ["continues": first])
        let run = try #require(stitchRuns(runs.digests()).first)
        #expect(run.folders.count == 2 && run.battles.count == 1)
        let battle = run.battles[0]
        #expect(battle.tournament && battle.league == "Gold" && battle.rank == 6 && battle.endedAt == 7)
    }


    @Test func aLongTimeWithNothingRecordedIsAGap() {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [1])
        func row(_ wave: Int, _ at: Int) -> String {
            #"{"capturedAt":"\#(MadeUpRuns.stamp(at))","tier":7,"panelWave":\#(wave),"complete":true,"reader":"match","battle":1}"#
        }
        try? [row(1, 36010), row(2, 36300), row(3, 39900), row(4, 39910), row(1, 45000)].joined(separator: "\n")
            .write(toFile: "\(runs.root)/\(name)/readings.jsonl", atomically: true, encoding: .utf8)
        let digest = digestFolder("\(runs.root)/\(name)")
        // Five minutes is a long wave; an hour is not. What goes by between two battles is neither's.
        #expect(digest?.battles.map { $0.gaps.count } == [1, 0])
        #expect(digest?.battles.first?.gaps.first?.to.timeIntervalSince(digest!.battles[0].gaps[0].from) == 3600)
        let model = CaptureModel()
        model.replaying = true
        for step in replaySteps("\(runs.root)/\(name)") { model.replay(step) }
        #expect(model.battles == digest?.battles)
    }

    /// A tournament is one battle on one tier: a wave of it read as another tier's is its own still.
    @Test func aTournamentsWaveReadAsAnotherTiersBeginsNoBattle() {
        let runs = MadeUpRuns()
        func battles(_ rows: [(tier: Int, wave: Int)], tournament: Bool) -> [String] {
            let name = runs.folder(at: 36000, waves: [1])
            let lines = rows.enumerated().map { index, row in
                #"{"capturedAt":"\#(MadeUpRuns.stamp(36010 + 10 * index))","tier":\#(row.tier),"panelWave":\#(row.wave),"complete":true,"reader":"match","battle":1"# + (tournament ? #","tournament":true}"# : "}")
            }
            try? lines.joined(separator: "\n").write(toFile: "\(runs.root)/\(name)/readings.jsonl", atomically: true, encoding: .utf8)
            let digest = digestFolder("\(runs.root)/\(name)")
            let model = CaptureModel()
            model.replaying = true
            for step in replaySteps("\(runs.root)/\(name)") { model.replay(step) }
            #expect(model.battles == digest?.battles)
            return (digest?.battles ?? []).map { "T\($0.tier) \($0.firstWave)–\($0.lastWave)" }
        }
        #expect(battles([(5, 700), (5, 701), (7, 702)], tournament: true) == ["T5 700–702"])
        // The next battle starts at its first wave again; and out of a tournament another tier is another battle.
        #expect(battles([(5, 700), (5, 701), (7, 1), (7, 2)], tournament: true) == ["T5 700–701", "T7 1–2"])
        #expect(battles([(5, 700), (5, 701), (7, 702)], tournament: false) == ["T5 700–701", "T7 702–702"])
    }

    /// The counter's misreadings and the gems of other things are no battle's: a claim adds what it pays.
    @Test func aClaimAddsNoMoreGemsThanItPays() {
        #expect(gemsPaid("adGems", claimed: 1, before: 697, after: 703) == 6)
        #expect(gemsPaid("floatingGem", claimed: nil, before: 703, after: 705) == 2)
        #expect(gemsPaid("adGems", claimed: 1, before: 10, after: 13) == 3)
        #expect(gemsPaid("adGems", claimed: 3, before: 10, after: 28) == 18)
        // 5 gems and then the cells' line, 939.84M; 3,287 read as 800; a counter that was read as 0.
        #expect(gemsPaid("floatingGem", claimed: nil, before: 5, after: 939) == 2)
        #expect(gemsPaid("adGems", claimed: 1, before: 800, after: 3293) == 6)
        #expect(gemsPaid("adGems", claimed: 1, before: 4483, after: 0) == 0)
        #expect(gemsPaid("adGems", claimed: 1, before: nil, after: 700) == nil)
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...5), events: [
            runs.event(36020, "floatingGem", #""found":true,"gemsBefore":5,"gemsAfter":939"#),
            runs.event(36030, "adGems", #""claimed":1,"gemsBefore":7,"gemsAfter":13"#),
        ])
        #expect(digestFolder("\(runs.root)/\(name)")?.battles.first?.gems == 8)
        #expect(gameEvent("floatingGem", ["found": true, "gemsBefore": 5, "gemsAfter": 939])?.gems == 2)
    }

    /// A figure misread in its letters is put right where it can only be one.
    @Test func aReportsFigureIsPutRightWhereItCanOnlyBeOne() {
        for (name, read, meant) in [("Coins Earned", "530.26k", "530.26K"), ("Coins Per Hour", "2.19฿", "2.19B"), ("Real Time", "6h14m 32s", "6h 14m 32s"),
                                    ("Game Time", "44m12s", "44m 12s"), ("Real Time", "335", "33s"), ("Real Time", "95", "9s"), ("Real Time", "6h 59m 445", "6h 59m 44s")] {
            #expect(reportFigure(name, read) == meant)
        }
        // What is written right, or could be more than one thing, is left as it is.
        for (name, text) in [("Coins Earned", "335"), ("Coins Earned", "0"), ("Coins Earned", "19.44B"), ("Real Time", "5h 52m 8s"), ("Game Time", "1d 0h 39m 13s"),
                             ("Real Time", "5"), ("Real Time", "995"), ("Coins Earned", "13.910"), ("Cells Earned", "k")] {
            #expect(reportFigure(name, text) == text)
        }
        var battle = BattleSummary(id: 1, tier: 14, firstWave: 1, lastWave: 6, began: Date(), lastAt: Date())
        battle.take(report: ["Coins Earned": "530.26k", "Real Time": "335"], from: .roundStats)
        #expect(battle.coinsAmount == 530_260 && battle.ranSeconds == 33)
    }

    @Test func aLowerWaveAnotherTierOrABattleThatEndedIsANewRun() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(100...110))
        let lower = runs.folder(at: 36200, waves: Array(50...55))
        let other = runs.folder(at: 36400, tier: 14, waves: Array(60...65))
        let ended = runs.folder(at: 36600, tier: 14, waves: Array(66...70), events: [runs.event(36660, "battleEnded", #""wave":71,"by":"GAME STATS""#)])
        let after = runs.folder(at: 36800, tier: 14, waves: Array(80...85))
        // A battle that began at wave 1, or was seen to begin, is not the one before carried on.
        let fresh = runs.folder(at: 37000, tier: 14, waves: Array(1...5))
        #expect(stitchRuns(runs.digests()).map { $0.folders } == [[first], [lower], [other, ended], [after], [fresh]])
    }

    @Test func aFolderWithNoRowsKeepsTheChainAndIsNoRunAlone() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        // The tool crashed again before it read a wave: its folder has only the mark.
        let empty = runs.folder(at: 36204, waves: [], events: [runs.event(36205, "relaunched", #""count":1,"reason":"crash""#)])
        let third = runs.folder(at: 36230, waves: Array(22...30), events: [runs.event(36231, "relaunched", #""count":2,"reason":"crash""#)])
        // And a folder with nothing in it but what a probe wrote.
        runs.folder(at: 60000, waves: [])
        let stitched = stitchRuns(runs.digests())
        #expect(stitched.map { $0.folders } == [[first, empty, third]])
        #expect(stitched[0].battles.map { $0.lastWave } == [30])
    }

    @Test func aFolderThatSaysWhatItCarriesOnJoinsIt() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        let second = runs.folder(at: 39000, waves: Array(25...30), run: ["continues": first, "relaunch": ["count": 1, "reason": "crash"]])
        // Said in a file of its own, where the tool only knew at its first wave.
        let third = runs.folder(at: 42000, waves: Array(31...33))
        try? second.write(toFile: "\(runs.root)/\(third)/continues", atomically: true, encoding: .utf8)
        #expect(stitchRuns(runs.digests()).map { $0.folders } == [[first, second, third]])
    }

    @Test func theRunBeingCapturedIsListedFromTheStartAndJoinsWhenItIsKnownTo() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        let live = MadeUpRuns.stamp(36100)
        let library = RunLibrary(root: runs.root, live: live, cacheFolder: nil)
        #expect(library.runs.map { $0.id } == [live] && library.liveRun?.live == true)
        library.readNow()
        #expect(library.runs.map { $0.id } == [first, live])
        // The views are told its battles as the model has them.
        var battle = BattleSummary(id: 1, tier: 7, firstWave: 21, lastWave: 40, began: Date(), lastAt: Date())
        battle.rows = 20
        let known = library.known(shown: nil, liveBattles: [battle])
        #expect(known.shown == live && known.runs.last?.battles == [battle] && !known.reading)
        library.liveJoins = true
        #expect(library.runs.map { $0.folders } == [[first, live]] && library.run(of: live)?.id == first && library.liveRun?.id == first)
    }

    /// Has a library read its folders on its other thread, and waits for it.
    private func read(_ library: RunLibrary) async throws {
        library.refresh()
        let until = Date().addingTimeInterval(10)
        while library.reading, Date() < until { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func theDigestsAreKeptUntilAFolderChanges() async throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...20))
        let cache = runs.root + "-cache"
        defer { try? FileManager.default.removeItem(atPath: cache) }
        let first = RunLibrary(root: runs.root, cacheFolder: cache)
        var told = 0
        first.changed = { told += 1 }
        try await read(first)
        #expect(first.runs.map { $0.id } == [name] && first.runs.first?.battles.first?.lastWave == 20 && told >= 1)
        let kept = try #require(try FileManager.default.contentsOfDirectory(atPath: cache).first)
        // The rows are taken away without the files' sizes or dates changing hands: the digest
        // kept is what a second library has, with nothing read.
        let rows = "\(runs.root)/\(name)/readings.jsonl"
        let attributes = try FileManager.default.attributesOfItem(atPath: rows)
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        try String(repeating: " ", count: size).write(toFile: rows, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: attributes[.modificationDate] as Any], ofItemAtPath: rows)
        let second = RunLibrary(root: runs.root, cacheFolder: cache)
        try await read(second)
        #expect(second.runs.first?.battles.first?.lastWave == 20)
        // A folder whose files have changed is read again.
        runs.folder(at: 36000, waves: Array(1...25))
        let third = RunLibrary(root: runs.root, cacheFolder: cache)
        try await read(third)
        #expect(third.runs.first?.battles.first?.lastWave == 25)
        #expect(FileManager.default.fileExists(atPath: "\(cache)/\(kept)"))
    }

    @Test func theRunsAreNamedInTheStripAndListedNewestFirst() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        let second = runs.folder(at: 50000, tier: 14, waves: Array(1...8), events: [runs.event(50090, "battleEnded", #""wave":9,"killedBy":"Boss","by":"GAME STATS""#)])
        let library = RunLibrary(root: runs.root, cacheFolder: nil)
        library.readNow()
        let model = CaptureModel()
        model.folder = "\(runs.root)/\(second)"
        model.replaying = true
        play(model, waves: 1...8)
        model.runsKnown = library.known(shown: second, liveBattles: nil)
        #expect(model.dashStatus().runs == [DashRunTab(name: "12-02 10:00", shown: false, live: false), DashRunTab(name: "12-02 13:53", shown: true, live: false)])
        let frame = model.dashView(DashShow(view: DashView.runs.rawValue, pick: 7))
        #expect(frame.show.pick == 1)
        let table = frame.blocks.last?.table
        #expect(table?.rows.map { $0.cells[1].t } == ["12-02 13:53", "12-02 10:00"] && table?.focus == 1)
        #expect(table?.rows.first?.tail?.first?.t.contains("shown · ended at wave 9, Boss") == true)
        #expect(table?.rows.last?.cells[8].t == "20.00M")
        _ = first
        // With no library the strip names the run alone, and the view says there is nothing to list.
        model.runsKnown = nil
        #expect(model.dashStatus().runs.map { $0.name } == ["12-02 13:53"])
        #expect(sent(model, .runs).contains("no other runs are known here"))
    }

    @Test func aRunOfSeveralFoldersOpensAsOneWithItsBattleCarriedAcross() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20), events: [runs.event(36050, "adGems", #""claimed":1,"gemsBefore":10,"gemsAfter":13"#)])
        // Started again after a crash in the same battle; then again into a new one, which it saw begin.
        let second = runs.folder(at: 36204, waves: Array(20...30), events: [runs.event(36205, "relaunched", #""count":1,"reason":"crash""#),
                                                                            runs.event(36320, "battleEnded", #""wave":31,"killedBy":"Boss","by":"GAME STATS""#)])
        let third = runs.folder(at: 36400, waves: Array(1...4), events: [runs.event(36401, "relaunched", #""count":2,"reason":"crash""#),
                                                                          runs.event(36402, "battleStarted", #""by":"RETRY""#)])
        try? "10:00:10  T7 W    1 │ a line of the first folder's log".write(toFile: "\(runs.root)/\(first)/capture.log", atomically: true, encoding: .utf8)
        try? "10:03:34  T7 W   20 │ a line of the second's".write(toFile: "\(runs.root)/\(second)/capture.log", atomically: true, encoding: .utf8)
        let library = RunLibrary(root: runs.root, cacheFolder: nil)
        library.readNow()
        #expect(library.runs.map { $0.folders } == [[first, second, third]])
        let model = library.openNow(first)
        // One battle across the first two folders (wave 20, read by both, is one row), then another.
        #expect(model?.battles.map { "\($0.firstWave)–\($0.lastWave)" } == ["1–30", "1–4"])
        #expect(model?.battles.first?.rows == 30 && model?.battles.first?.endedBy == "Boss" && model?.battles.first?.gems == 3)
        #expect(model?.withBattle(1) { model?.waves.count } == 30 && model?.waves.count == 4)
        #expect(model?.relaunches == 2 && model?.replaying == true && model?.logLines.count == 2)
        #expect(model?.events.contains { $0.text.contains("the run goes on from here") } == true)
        // What the folders were read into quickly is what the run opened has.
        #expect(library.runs.first?.battles == model?.battles)
        #expect(library.opened(first) === model && library.opened(second) == nil)
        library.close()
        #expect(library.opened(first) == nil && library.openNow("no such run") == nil)
    }

    @Test func aRunIsOpenedOnAnotherThreadAndFillsAsItIsRead() async throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: Array(1...900))
        let library = RunLibrary(root: runs.root, cacheFolder: nil)
        library.readNow()
        let model = try #require(library.open(name))
        // At once there is a model, with a line to say it is being read; then its waves come.
        #expect(model.waves.isEmpty && model.notes.first?.contains("reading the run's folder") == true && library.filling)
        #expect(library.open(name) === model)
        let until = Date().addingTimeInterval(10)
        while library.filling, Date() < until { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.waves.count == 900 && !library.filling)
        // A run let go while it is being read is not filled.
        let other = runs.folder(at: 50000, waves: Array(1...900))
        library.readNow()
        let dropped = try #require(library.open(other))
        library.close()
        try await Task.sleep(for: .milliseconds(300))
        #expect(dropped.waves.isEmpty)
    }

    @Test func theKeysChooseTheRunAndTheBattleShown() {
        func run(_ id: String) -> RunSummary { RunSummary(id: id, folders: [id], started: Date(), lastAt: Date(), battles: [], restarts: 0) }
        let runs = [run("a"), run("b"), run("c")]
        var scope = ShownScope()
        #expect(scope.text == "")
        // The battles of the run shown: back from the one in hand, and forward to it again.
        scope.apply("battleBefore", show: nil, battles: 4, runs: runs, home: "c")
        #expect(scope == ShownScope(run: nil, battle: 3) && scope.text == "#3")
        scope.apply("battleBefore", show: nil, battles: 4, runs: runs, home: "c")
        scope.apply("battleBefore", show: nil, battles: 4, runs: runs, home: "c")
        scope.apply("battleBefore", show: nil, battles: 4, runs: runs, home: "c")
        #expect(scope.battle == 1)
        scope.apply("battleAfter", show: nil, battles: 4, runs: runs, home: "c")
        #expect(scope.battle == 2)
        scope.apply("battleAfter", show: nil, battles: 4, runs: runs, home: "c")
        scope.apply("battleAfter", show: nil, battles: 4, runs: runs, home: "c")
        #expect(scope.battle == nil)
        // The row picked in Battles: the newest is the first row.
        scope.apply("open", show: DashShow(view: DashView.battles.rawValue, pick: 3), battles: 4, runs: runs, home: "c")
        #expect(scope.battle == 1)
        scope.apply("open", show: DashShow(view: DashView.battles.rawValue, pick: 0), battles: 4, runs: runs, home: "c")
        #expect(scope.battle == nil)
        scope.apply("open", show: DashShow(view: DashView.perWave.rawValue, pick: 2), battles: 4, runs: runs, home: "c")
        #expect(scope == ShownScope())
        // Another run: its battle in hand. The run the dashboard opened on is no run to open.
        scope.battle = 2
        scope.apply("runBefore", show: nil, battles: 4, runs: runs, home: "c")
        #expect(scope == ShownScope(run: "b", battle: nil) && scope.text == "b")
        scope.apply("runBefore", show: nil, battles: 1, runs: runs, home: "c")
        scope.apply("runBefore", show: nil, battles: 1, runs: runs, home: "c")
        #expect(scope.run == "a")
        scope.apply("runAfter", show: nil, battles: 1, runs: runs, home: "c")
        scope.apply("runAfter", show: nil, battles: 1, runs: runs, home: "c")
        scope.apply("runAfter", show: nil, battles: 1, runs: runs, home: "c")
        #expect(scope.run == nil)
        // The row picked in All runs, the newest first.
        scope.apply("open", show: DashShow(view: DashView.runs.rawValue, pick: 2), battles: 1, runs: runs, home: "c")
        #expect(scope.run == "a")
        scope.apply("battleBefore", show: nil, battles: 3, runs: runs, home: "c")
        #expect(scope.text == "a#2")
        scope.apply("open", show: DashShow(view: DashView.runs.rawValue, pick: 0), battles: 3, runs: runs, home: "c")
        #expect(scope == ShownScope())
        // r is the capture's battle in hand, from anywhere.
        scope = ShownScope(run: "a", battle: 2)
        scope.apply("home", show: nil, battles: 3, runs: runs, home: "c")
        #expect(scope == ShownScope())
        // A battle the run does not have is its battle in hand.
        scope = ShownScope(run: nil, battle: 5)
        scope.settle(battles: 3)
        #expect(scope.battle == nil)
    }

    @Test func anotherRunShownSaysSoWhileTheCaptureGoesOn() {
        let live = fixtureModel()
        let other = CaptureModel()
        other.folder = "/runs/out/2026-12-02T10-00-00"
        other.replaying = true
        play(other, waves: 1...40)
        let status = other.dashStatus(live: live, scope: "2026-12-02T10-00-00")
        #expect(status.title == "Tier 1 · Wave 40")
        #expect(status.word == "another run · the capture goes on: Tier 1 · Wave 320 · r returns")
        // The dashboard is told the capture's state: its keys are still the capture's.
        #expect(status.state == "capturing" && status.scope == "2026-12-02T10-00-00")
        live.status = .paused
        #expect(other.dashStatus(live: live).state == "paused" && other.dashStatus(live: live).word == "another run · r returns")
    }

    /// A battle the run's first folder saw begin is not begun again by the tool's being started again.
    @Test func aBattleSeenToBeginBeforeTheToolWasStartedAgainIsNotAnother() {
        /// The battles of a capture that carries on a run whose first folder saw its battle begin,
        /// at its own first wave; `begun` is whether it started a battle itself before that.
        func battles(wave: Int, begun: Bool) -> [String] {
            let runs = MadeUpRuns()
            let first = runs.folder(at: 36000, waves: Array(1...20), events: [runs.event(36002, "battleStarted", #""by":"BATTLE""#)])
            let model = CaptureModel()
            model.startedAt = Date()
            // As `openRunLibrary` has it: the earlier folders first, and the seam at the first wave.
            model.preload(replaySteps(folders: ["\(runs.root)/\(first)"]))
            model.beforeFirstWave = { wave in model.joinSeam(tier: wave.tier, wave: wave.wave, startSeen: model.sawBattleStart) }
            if begun { model.take(EventFacts(kind: "battleStarted", fields: ["by": "RETRY"], at: stampDate(MadeUpRuns.stamp(36250)))) }
            for (index, number) in [wave, wave + 1].enumerated() {
                var record = WaveRecord(tier: 7, wave: number)
                record.at = stampDate(MadeUpRuns.stamp(36300 + 10 * index)) ?? Date()
                model.record(record)
            }
            return model.battles.map { "\($0.firstWave)–\($0.lastWave)" }
        }
        #expect(battles(wave: 22, begun: false) == ["1–23"])
        // One it started itself is another, at a wave as high as the last one reached too.
        #expect(battles(wave: 22, begun: true) == ["1–20", "22–23"])
        #expect(battles(wave: 1, begun: true) == ["1–20", "1–2"])
    }

    @Test func aCaptureStartedAgainHasTheRunsEarlierFoldersPlayedInBeforeItsFirstWave() {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20), events: [runs.event(36050, "adGems", #""claimed":1,"gemsBefore":10,"gemsAfter":13"#)])
        let model = CaptureModel()
        model.startedAt = Date()
        var asked: [Int] = []
        model.beforeFirstWave = { wave in
            asked.append(wave.wave)
            model.preload(replaySteps(folders: ["\(runs.root)/\(first)"]))
            model.joinSeam(tier: wave.tier, wave: wave.wave, startSeen: model.sawBattleStart)
        }
        // A pass and a count that come before the capture's first wave wait for it.
        model.record(SweepRecord(wave: 21, sections: ["Battle Report": ["Coins Earned": "21.50M"]]))
        var reading = StatsRecord(wave: 21)
        reading.counts = ["Total Enemies": 840]
        model.record(reading)
        #expect(model.sweeps.isEmpty && model.stats.isEmpty && model.status == .starting)
        var wave = WaveRecord(tier: 7, wave: 21)
        wave.at = (stampDate(MadeUpRuns.stamp(36300)) ?? Date())
        model.record(wave)
        // The battle the tool met part way is the last folder's, carried on: one battle, whole.
        #expect(asked == [21] && model.beforeFirstWave == nil)
        #expect(model.battles.map { "\($0.firstWave)–\($0.lastWave)" } == ["1–21"] && model.waves.count == 21)
        #expect(model.battles[0].gems == 3 && model.battles[0].coins == "21.50M" && model.battles[0].figuresFrom == .sweep)
        #expect(model.stats.last?.wave == 21 && model.sweeps.count == 1, "\(model.stats.map { $0.wave }) \(model.sweeps.count) \(model.sweepCount)")
        // The capture is a capture still, said to have begun at its own first wave, and the
        // run's clock is from the first folder's start.
        #expect(!model.replaying && model.status == .capturing)
        #expect(model.startedAt == stampDate(MadeUpRuns.stamp(36010)))
        model.record(WaveRecord(tier: 7, wave: 22))
        #expect(asked == [21] && model.waves.count == 22)
        // A battle the tool saw begin is the run's next.
        let other = CaptureModel()
        other.take(EventFacts(kind: "battleStarted", fields: ["by": "RETRY"]))
        other.beforeFirstWave = { wave in
            other.preload(replaySteps(folders: ["\(runs.root)/\(first)"]))
            other.joinSeam(tier: wave.tier, wave: wave.wave, startSeen: other.sawBattleStart)
        }
        other.record(WaveRecord(tier: 7, wave: 30))
        #expect(other.battles.map { "\($0.firstWave)–\($0.lastWave)" } == ["1–20", "30–30"])
    }

    @Test func aStartAfterACrashNamesTheFolderItCarriesOn() throws {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: Array(1...20))
        let live = "\(runs.root)/\(MadeUpRuns.stamp(36210))"
        // The folder before was written to a moment ago: it is the run this start was in.
        #expect(folderCarriedOn(by: live) == first)
        // One last written to long before is another sitting's.
        #expect(folderCarriedOn(by: live, now: Date().addingTimeInterval(runRelaunchGapSeconds + 60)) == nil)
        #expect(folderCarriedOn(by: "\(runs.root)/\(MadeUpRuns.stamp(100))") == nil)
        // What the folder then says of itself is how the library joins it.
        let library = RunLibrary(root: runs.root, live: MadeUpRuns.stamp(36210), liveContinues: first, liveRelaunch: 1, cacheFolder: nil)
        library.readNow()
        #expect(library.liveRun?.folders == [first, MadeUpRuns.stamp(36210)])
    }

    @Test func aRunsNameIsItsStartWithoutTheYear() {
        #expect(runName("/x/out/2026-12-05T12-13-20") == "12-05 12:13")
        #expect(runName("out/play320") == "play320" && runName("") == "this run")
    }

    /// The wave the battle in hand was to end at is found by a start after a crash, and not one of a battle since over.
    @Test func theWaveARunWasToEndAtIsReadBackForTheBattleItWasSetFor() {
        func left(_ folders: [[(Int, String, String)]]) -> EndWaveBefore? {
            let runs = MadeUpRuns()
            var before: String? = nil
            for (index, events) in folders.enumerated() {
                before = runs.folder(at: 36000 + index * 100, waves: [5], events: events.map { runs.event($0.0, $0.1, $0.2) }, run: before.map { ["continues": $0] } ?? [:])
            }
            return doneBefore("\(runs.root)/\(MadeUpRuns.stamp(36200))")?.endWave
        }
        let started = [(36001, "battleStarted", #""by":"Dissonant Run""#), (36002, "endWaveSet", #""by":"start","endWave":5000"#), (36003, "gems", #""title":"Tier6-Wave812""#)]
        #expect(left([started]) == EndWaveBefore(wave: 5000, tier: 6, reached: 812))
        #expect(left([started, [(36101, "gems", #""title":"Tier6-Wave900""#)]]) == EndWaveBefore(wave: 5000, tier: 6, reached: 900))
        #expect(left([started + [(36004, "endWaveSet", #""by":"remote","endWave":4000"#)]]) == EndWaveBefore(wave: 4000, tier: 6, reached: 812))
        #expect(left([started + [(36004, "endWaveSet", #""by":"remote","endWave":null"#)]]) == nil)
        #expect(left([started + [(36004, "battleEnded", #""by":"GAME STATS""#)]]) == nil)
        #expect(left([started, [(36101, "battleStarted", #""by":"BATTLE""#)]]) == nil)
        #expect(left([started + [(36004, "endWaveNotDone", #""endWave":5000"#)]]) == nil)
    }

    /// A start by ./capture after a crash reads what the run it carries on had done: from the
    /// folder before it, and the folders that one carried on.
    @Test func whatTheRunBeforeHadDoneIsReadBackThroughItsFolders() {
        let runs = MadeUpRuns()
        // The first start entered a tournament; the second (a start after an outage) found the
        // battle in hand and started nothing; the third reads both.
        let first = runs.folder(at: 36000, waves: [1, 2], events: [
            runs.event(36001, "tournamentEntry", #""entered":true,"ticket":"bought","price":50"#),
            runs.event(36002, "battleStarted", #""by":"Tournament""#),
        ])
        let second = runs.folder(at: 36100, waves: [9], events: [runs.event(36101, "relaunched", #""count":1,"reason":"recognition""#)],
                                 run: ["continues": first, "relaunch": ["count": 1, "reason": "recognition"]])
        let live = "\(runs.root)/\(MadeUpRuns.stamp(36200))"
        #expect(doneBefore(live) == DoneBefore(battleStarted: true, tournamentEntered: true))
        // A ticket refused is not a tournament entered, and a battle found in hand is not one started.
        let others = MadeUpRuns()
        others.folder(at: 36000, waves: [5], events: [
            others.event(36001, "tournamentEntry", #""entered":false,"price":90,"allowed":50"#),
            others.event(36002, "startQueued", #""kind":"battle","tier":8,"when":"next""#),
        ])
        #expect(doneBefore("\(others.root)/\(MadeUpRuns.stamp(36200))") == DoneBefore())
        // BATTLE was tapped and no battle seen: a ticket may be gone, and another is not risked.
        let pressed = MadeUpRuns()
        pressed.folder(at: 36000, waves: [5], events: [pressed.event(36001, "tournamentEntry", #""entered":false,"pressed":true,"allowed":50"#)])
        #expect(doneBefore("\(pressed.root)/\(MadeUpRuns.stamp(36200))") == DoneBefore(battleStarted: false, tournamentEntered: true))
        // A Dissonant run started is said apart from any other battle.
        let dissonant = MadeUpRuns()
        dissonant.folder(at: 36000, waves: [5], events: [dissonant.event(36001, "battleStarted", #""by":"Dissonant Run","disabled":"Defense disabled""#)])
        #expect(doneBefore("\(dissonant.root)/\(MadeUpRuns.stamp(36200))") == DoneBefore(battleStarted: true, dissonantStarted: true))
        // A battle the tool only saw begin was the player's: the one asked for with --tier is still to come.
        let seen = MadeUpRuns()
        seen.folder(at: 36000, waves: [5], events: [seen.event(36001, "battleStarted", #""by":"seen","wave":1"#)])
        #expect(doneBefore("\(seen.root)/\(MadeUpRuns.stamp(36200))") == DoneBefore())
        // --hours is of the run: it began with the first of the folders this start carries on.
        #expect(runBegan(live) == stampDate(MadeUpRuns.stamp(36000)))
        #expect(runBegan("\(MadeUpRuns().root)/\(MadeUpRuns.stamp(36200))") == stampDate(MadeUpRuns.stamp(36200)))
        _ = second
        // No folder carried on (none there, or the one there last written to too long ago): not known.
        #expect(doneBefore("\(MadeUpRuns().root)/\(MadeUpRuns.stamp(36200))") == nil)
        #expect(doneBefore(live, now: Date().addingTimeInterval(runRelaunchGapSeconds + 60)) == nil)
        _ = second
    }

    /// A folder a start made and wrote nothing into is taken away; one with anything in it stays.
    @Test func aRunFolderWithNothingWrittenIsTakenAway() throws {
        let root = NSTemporaryDirectory() + "towercollect-empty-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        func made(_ name: String, _ files: [String: String]) throws -> String {
            let path = "\(root)/\(name)"
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            for (file, text) in files { try text.write(toFile: "\(path)/\(file)", atomically: true, encoding: .utf8) }
            return path
        }
        let exists = { (path: String) in FileManager.default.fileExists(atPath: path) }
        let bare = try made("bare", [:]), header = try made("header", ["readings.csv": csvHeader + "\n"])
        let row = try made("row", ["readings.csv": csvHeader + "\n2026-12-14T00-00-00,7,1\n"])
        let event = try made("event", ["readings.csv": csvHeader + "\n", "events.jsonl": "{}\n"])
        for path in [bare, header, row, event] { removeRunFolderIfEmpty(path) }
        #expect(!exists(bare) && !exists(header))
        #expect(exists(row) && exists(event))
        // Nothing named, or a folder that is not there: nothing is done.
        removeRunFolderIfEmpty("")
        removeRunFolderIfEmpty("\(root)/none")
    }
}
