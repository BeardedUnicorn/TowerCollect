// --repair on small runs made up after the ones it was written for (Repair.swift).

import Foundation
import Testing
@testable import towercollect

@Suite struct RunRepairTests {
    let root: String
    var run: String { "\(root)/2026-12-19T13-18-35" }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-repair-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: "\(root)/2026-12-19T13-18-35", withIntermediateDirectories: true)
    }

    func write(_ name: String, _ objects: [[String: Any]]) {
        let text = objects.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]), as: UTF8.self) }.joined(separator: "\n") + "\n"
        FileManager.default.createFile(atPath: "\(run)/\(name)", contents: Data(text.utf8))
        // As a run finished long ago: one written to just now is left alone.
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -86400)], ofItemAtPath: "\(run)/\(name)")
    }
    func write(_ name: String, _ lines: [String]) { FileManager.default.createFile(atPath: "\(run)/\(name)", contents: Data((lines.joined(separator: "\n") + "\n").utf8)) }
    func objects(_ lines: [String]) -> [[String: Any]] { lines.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } }

    /// Wave 3 of tier 1 as a row, every check passing.
    func row(_ wave: Int, second: Int, battle: Int = 1, more: [String: Any] = [:]) -> [String: Any] {
        var reading = waveThree()
        reading.panelWave = wave
        let line = jsonLine(reading, capturedAt: String(format: "2026-12-19T13-20-%02d", second), file: "w\(wave)-\(battle).png", more: ["battle": battle].merging(more) { $1 })
        return objects([line])[0]
    }
    func table(_ rows: [[String: Any]]) -> [String] {
        [csvHeader] + rows.map { row in
            var reading = Reading(row: row)
            reading.reader = "vote"
            let line = csvLine(reading, capturedAt: row["capturedAt"] as! String, file: row["file"] as! String, battle: row["battle"] as? Int)
            var cells = csvFields(line)
            cells[6] = row["complete"] as? Bool == true ? "yes" : "no"
            return cells.map(csvField).joined(separator: ",")
        }
    }
    func sweep(_ wave: Int, second: Int, _ damage: String, battle: Int = 1) -> [String: Any] {
        ["at": String(format: "2026-12-19T13-20-%02d-000", second), "battle": battle, "kind": "statsSweep", "title": "Tier1-Wave\(wave)", "sections": ["Damage": ["Damage Dealt": damage]]]
    }
    func repaired(next: NextStart? = nil) -> RunRepair {
        var repair = RunRepair(run)
        repair.run(next: next)
        return repair
    }

    @Test func aTotalsLetterIsSettledByTheBattlesOwnSeries() {
        write("stats-sections.jsonl", [sweep(1, second: 1, "14.075"), sweep(2, second: 2, "17.30S"), sweep(3, second: 3, "21.14s"), sweep(1, second: 9, "44", battle: 2)])
        write("events.jsonl", [["at": "2026-12-19T13-20-05-000", "battle": 1, "kind": "roundStats", "misread": ["Damage/Damage Dealt": "22.015"], "sections": ["Damage": ["Damage Dealt": ""]]]])
        let repair = repaired()
        let read = objects(repair.lines("stats-sections.jsonl")).map { (($0["sections"] as? [String: [String: String]])?["Damage"]?["Damage Dealt"]) }
        #expect(read == ["14.07s", "17.30s", "21.14s", "44"])
        let end = objects(repair.lines("events.jsonl"))[0]
        #expect((end["sections"] as? [String: [String: String]])?["Damage"]?["Damage Dealt"] == "22.01s" && end["misread"] == nil)
        #expect(repair.changes.map(\.rule) == ["running-total", "running-total", "running-total"])
        #expect(repair.changes.first?.was == "14.075" && repair.changes.first?.now == "14.07s")
    }

    @Test func aFigureNothingSettlesIsMarkedUnreadAndNotGuessed() {
        write("stats-sections.jsonl", [sweep(1, second: 1, "2.470")])
        let line = objects(repaired().lines("stats-sections.jsonl"))[0]
        #expect((line["sections"] as? [String: [String: String]])?["Damage"]?["Damage Dealt"] == "")
        #expect(line["sectionsMisread"] as? [String: String] == ["Damage/Damage Dealt": "2.470"])
    }

    @Test func aFigureSetAsideAndThenSettledByTheOnesEitherSideIsNoLongerUnread() {
        write("stats-sections.jsonl", [sweep(1, second: 1, "0"), sweep(2, second: 2, "664"), sweep(3, second: 3, "0"), sweep(4, second: 4, "0")])
        let line = objects(repaired().lines("stats-sections.jsonl"))[1]
        #expect((line["sections"] as? [String: [String: String]])?["Damage"]?["Damage Dealt"] == "0" && line["sectionsMisread"] == nil)
    }

    @Test func aWaveWhoseValuesPassEveryCheckIsComplete() {
        var rows = [row(3, second: 1), row(4, second: 2, more: ["complete": false]), row(5, second: 3, more: ["complete": false])]
        rows[2]["spawnRate"] = nil
        write("readings.jsonl", rows)
        write("readings.csv", table(rows))
        let repair = repaired()
        #expect(objects(repair.lines("readings.jsonl")).map { $0["complete"] as? Bool } == [true, true, false])
        #expect(repair.lines("readings.csv").map { csvFields($0)[6] } == ["complete", "yes", "yes", "no"])
    }

    /// Wave 3 with the Boss's health at 27.6% of its twenty times: the perk's, with the labs.
    @Test func theBossPerkIsTakenFromTheListAsReadAndHoldsForTheWholeBattle() {
        var first = row(3, second: 1, more: ["complete": false]), enemies = first["enemies"] as! [String: [String: String]]
        let basic = panelAmount(enemies["Basic"]!["health"]!)!
        enemies["Boss"]!["health"] = String(format: "%.2f", basic * 20 * 0.276)
        first["enemies"] = enemies
        write("readings.jsonl", [first])
        #expect(repaired().changes.isEmpty)
        // The perk's name in the catalogue has another figure, and the list was read after the wave.
        let perk = ["perk": "Boss Health -50.0%, But Boss Speed +50%", "raw": "Boss health - 72.4%, but boss speed +50%"]
        write("events.jsonl", [["at": "2026-12-19T13-29-00-000", "battle": 1, "kind": "perks", "active": [perk]]])
        #expect(repaired().changes.map(\.rule) == ["checks-pass"])
    }

    /// The run of 2026-12-31 11:50: its first battle's list named the Boss health perk, and in two
    /// later ones the list was never opened. Theirs is the same account's.
    @Test func aBattleWhoseListWasNeverReadIsHeldToTheRunsOtherLists() {
        func under(_ wave: Int, _ second: Int, _ suffix: String, battle: Int = 2) -> [String: Any] {
            var object = row(wave, second: second, battle: battle, more: ["complete": false]), enemies = object["enemies"] as! [String: [String: String]]
            for name in ["Basic", "Fast", "Ranged", "Ray"] { enemies[name]!["health"] = "1.00" + suffix }
            for name in ["Saboteur", "Commander", "Overcharge"] { enemies[name]!["health"] = "20.00" + suffix }
            for name in ["Vampire", "Scatter"] { enemies[name]!["health"] = "2.00" + suffix }
            (enemies["Tank"]!["health"], enemies["Protector"]!["health"], enemies["Boss"]!["health"]) = ("5.00" + suffix, "600.00q", "5.30Q")
            object["enemies"] = enemies
            return object
        }
        write("readings.jsonl", [under(3, 1, "Q"), under(4, 2, "q")])
        #expect(repaired().changes.isEmpty)
        func list(_ cut: String, battle: Int) -> [String: Any] {
            ["at": "2026-12-19T13-19-00-000", "battle": battle, "kind": "perks", "active": [["perk": "Boss Health -70%, but Boss Speed +50%", "raw": "Boss health - \(cut)%, but boss speed +50%"]]]
        }
        write("events.jsonl", [list("73.5", battle: 1)])
        let after = objects(repaired().lines("readings.jsonl"))
        #expect(after.map { $0["complete"] as? Bool } == [true, true])
        #expect((after[1]["enemies"] as? [String: [String: String]])?["Basic"]?["health"] == "1.00Q")
        // A battle whose own list says another figure is held to its own.
        write("events.jsonl", [list("73.5", battle: 1), list("60.0", battle: 2)])
        #expect(repaired().changes.isEmpty)
    }

    @Test func enemyHealthAThousandTimesUnderTheWaveBeforeHasItsLetterPutRight() {
        func with(_ wave: Int, _ second: Int, _ basic: String, _ five: String, _ twenty: String, _ part: String, _ twice: String, complete: Bool) -> [String: Any] {
            var object = row(wave, second: second, more: ["complete": complete]), enemies = object["enemies"] as! [String: [String: String]]
            for name in ["Basic", "Fast", "Ranged", "Ray"] { enemies[name]!["health"] = basic }
            for name in ["Saboteur", "Commander", "Overcharge", "Boss"] { enemies[name]!["health"] = twenty }
            (enemies["Tank"]!["health"], enemies["Protector"]!["health"]) = (five, part)
            for name in ["Vampire", "Scatter"] { enemies[name]!["health"] = twice }
            object["enemies"] = enemies
            return object
        }
        let good = with(3, 1, "1.00Q", "5.00Q", "20.00Q", "600.00q", "2.00Q", complete: true)
        write("readings.jsonl", [good, with(4, 2, "1.10q", "5.50q", "22.00Q", "660.00q", "2.20q", complete: false)])
        let after = objects(repaired().lines("readings.jsonl"))[1], enemies = after["enemies"] as? [String: [String: String]]
        #expect(["Basic", "Tank", "Boss", "Protector", "Vampire"].map { enemies?[$0]?["health"] } == ["1.10Q", "5.50Q", "22.00Q", "660.00q", "2.20Q"])
        #expect(after["complete"] as? Bool == true)
        // By itself such a wave says nothing: it may be a battle where health is that small.
        write("readings.jsonl", [with(4, 2, "1.10q", "5.50q", "22.00Q", "660.00q", "2.20q", complete: false)])
        #expect(repaired().changes.isEmpty)
    }

    @Test func aFigureMisreadAtEveryOtherWaveDoesNotPutTheGoodOnesWrong() {
        let read = ["110.95M", "111.13M", "111.13", "111.13M", "111.13", "111.13M", "111.31M"]
        write("readings.jsonl", read.enumerated().map { row(3 + $0.offset, second: 1 + $0.offset, more: ["towerStrip": ["damage": $0.element]]) })
        let after = objects(repaired().lines("readings.jsonl")).map { ($0["towerStrip"] as? [String: Any])?["damage"] as? String }
        #expect(after == ["110.95M", "111.13M", "111.13M", "111.13M", "111.13M", "111.13M", "111.31M"])
    }

    @Test func aBattleBegunAfterAnEndIsCountedAsOne() {
        let rows = [row(1, second: 1), row(2, second: 30, more: ["driverBattle": 2])]
        write("readings.jsonl", rows)
        write("readings.csv", table(rows))
        write("events.jsonl", [["at": "2026-12-19T13-20-10-000", "battle": 1, "kind": "battleEnded", "by": "GAME STATS", "wave": 1], ["at": "2026-12-19T13-20-20-000", "battle": 2, "kind": "battleStarted"]])
        let repair = repaired(), after = objects(repair.lines("readings.jsonl"))
        #expect(after.map { $0["battle"] as? Int } == [1, 2] && after[1]["driverBattle"] == nil)
        #expect(repair.lines("readings.csv").compactMap { csvFields($0).last } == ["battle", "1", "2"])
        // With no end recorded the driver may have counted a title misread: nothing is moved.
        write("events.jsonl", [["at": "2026-12-19T13-20-20-000", "battle": 2, "kind": "battleStarted"]])
        #expect(repaired().changes.isEmpty)
    }

    @Test func aTournamentsTierAGapAndABarAreMadeRight() {
        let cup: [String: Any] = ["tournament": true]
        var rows = [row(3, second: 1, more: cup), row(9, second: 2, more: cup.merging(["wavesSkippedBefore": 2]) { $1 })]
        rows[1]["tier"] = 7
        write("readings.jsonl", rows)
        write("events.jsonl", [["at": "2026-12-19T13-20-00-000", "battle": 1, "kind": "tournament", "tier": "1+"]])
        let last = objects(repaired().lines("readings.jsonl"))[1]
        #expect(last["tier"] as? Int == 1 && last["tierRead"] as? Int == 7)
        #expect(last["wavesSkippedBefore"] as? Int == 2 && last["wavesUnseenBefore"] as? Int == 3)
        write("events.jsonl", [["at": "2026-12-19T13-20-00-000", "battle": 1, "kind": "slept"]])
        var barred = [row(414, second: 1), row(415, second: 2)]
        (barred[0]["headerWave"], barred[0]["stale"], barred[1]["headerWave"]) = (777, true, 416)
        write("readings.jsonl", barred)
        let bars = objects(repaired().lines("readings.jsonl"))
        #expect(bars[0]["headerWave"] == nil && bars[0]["stale"] as? Bool == false && bars[1]["headerWave"] as? Int == 416)
    }

    @Test func theNextBattlesHealthIsTakenOffTheLastWave() {
        let health: [String: Any] = ["capturedAt": "2026-12-19T13-20-20-000", "current": "1.82B", "max": "1.82B", "maxValue": 1.82e9]
        write("readings.jsonl", [row(3, second: 1, more: ["health": health])])
        write("events.jsonl", [["at": "2026-12-19T13-20-10-000", "battle": 1, "kind": "battleEnded", "wave": 3]])
        let head = "capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect"
        write("health.csv", [head, "2026-12-19T13-20-05-000,1,3,9.00B,137.86B,9000000000,137860000000,glyph,", "2026-12-19T13-20-06-000,1,3,0,137.86B,0,137860000000,glyph,",
                             "2026-12-19T13-20-20-000,1,3,1.82B,1.82B,1820000000,1820000000,glyph,"])
        let repair = repaired(), after = objects(repair.lines("readings.jsonl"))[0]["health"] as? [String: Any]
        #expect(after?["max"] as? String == "137.86B" && after?["current"] as? String == "0")
        #expect(repair.lines("health.csv").map { csvFields($0)[2] } == ["wave", "3", "3", ""])
    }

    /// Battle 1 of 2026-12-05 23:51: its last wave had only the next battle's 1.19B, after 13.92B.
    @Test func aBattleWhoseEndWasNotSeenLosesTheNextOnesHealthAllTheSame() {
        func health(_ at: Int, _ max: String) -> [String: Any] { ["capturedAt": "2026-12-19T13-20-\(at)-000", "current": max, "max": max, "maxValue": panelAmount(max)!] }
        write("readings.jsonl", [row(4, second: 10, more: ["health": health(11, "13.92B")]), row(5, second: 12, more: ["health": health(20, "1.19B")]),
                                 row(1, second: 30, battle: 2), row(2, second: 32, battle: 2, more: ["health": health(33, "1.20B")])])
        let head = "capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect"
        write("health.csv", [head, "2026-12-19T13-20-11-000,1,4,13.92B,13.92B,13920000000,13920000000,glyph,", "2026-12-19T13-20-20-000,1,5,1.19B,1.19B,1190000000,1190000000,glyph,",
                             "2026-12-19T13-20-33-000,1,2,1.20B,1.20B,1200000000,1200000000,glyph,"])
        let repair = repaired()
        #expect(objects(repair.lines("readings.jsonl")).map { ($0["health"] as? [String: Any])?["max"] as? String } == ["13.92B", nil, nil, "1.20B"])
        #expect(repair.lines("health.csv").map { csvFields($0)[2] } == ["wave", "4", "", "2"])
    }

    @Test func aTotalThatFallsAtTheLastReadingIsUnread() {
        write("stats-sections.jsonl", [sweep(1, second: 1, "4.21B"), sweep(2, second: 2, "4.22B"), sweep(3, second: 3, "4228")])
        let line = objects(repaired().lines("stats-sections.jsonl"))[2]
        #expect(line["sectionsMisread"] as? [String: String] == ["Damage/Damage Dealt": "4228"])
    }

    @Test func aCountStatsCsvHasIsGivenToItsRow() {
        let counted: [String: Any] = ["stats": ["Total Enemies": "50"]]
        write("readings.jsonl", [row(3, second: 1, more: counted), row(4, second: 2), row(5, second: 3, more: ["stats": ["Total Enemies": "70"]])])
        let head = "capturedAt,file,tier,wave,complete," + statNames.map { $0.replacingOccurrences(of: " ", with: "") }.joined(separator: ",") + ",battle"
        write("stats.csv", [head, "2026-12-19T13-20-03,2026-12-19T13-20-03-100-stats.png,1,4,yes,60" + String(repeating: ",0", count: statNames.count - 1) + ",1"])
        let after = objects(repaired().lines("readings.jsonl"))[1]
        #expect((after["stats"] as? [String: String])?["Total Enemies"] == "60" && after["statsJoined"] as? Bool == true && after["statsCapturedAt"] as? String == "2026-12-19T13-20-03-100")
        // Not one that falls outside the counts either side.
        write("stats.csv", [head, "2026-12-19T13-20-03,x-stats.png,1,4,yes,90" + String(repeating: ",0", count: statNames.count - 1) + ",1"])
        #expect(repaired().changes.isEmpty)
    }

    @Test func aBattleLeftForAnotherScreenHasNotEndedWhenTheNextFolderGoesOnWithIt() {
        write("readings.jsonl", [row(2014, second: 1)])
        write("events.jsonl", [["at": "2026-12-19T13-20-50-000", "battle": 1, "kind": "battleEnded", "by": "nothing known for a minute", "title": "Tier1-Wave2022"]])
        func kind(_ next: NextStart?) -> String? { objects(repaired(next: next).lines("events.jsonl"))[0]["kind"] as? String }
        #expect(kind(NextStart(tier: 1, wave: 2022, started: false, at: "2026-12-19T13-40-00")) == "battleLeft")
        #expect(kind(NextStart(tier: 1, wave: 1, started: true, at: "2026-12-19T13-40-00")) == "battleEnded")
        #expect(kind(NextStart(tier: 2, wave: 2022, started: false, at: "2026-12-19T13-40-00")) == "battleEnded")
        #expect(kind(nil) == "battleEnded")
        // Hours later it is another battle, whatever its wave.
        #expect(kind(NextStart(tier: 1, wave: 2022, started: false, at: "2026-12-19T17-40-00")) == "battleEnded")
    }

    @Test func theOriginalsAreKeptAndASecondRepairFindsNothing() throws {
        write("stats-sections.jsonl", [sweep(1, second: 1, "14.075"), sweep(2, second: 2, "17.30S"), sweep(3, second: 3, "21.14s")])
        write("readings.jsonl", [row(3, second: 1)])
        write("stats-sections.mended.jsonl", [sweep(1, second: 1, "14.07S")])
        write("corrections.jsonl", [["was": "an older mend's"]])
        let before = try #require(textOfFile("\(run)/stats-sections.jsonl"))
        try writeRepair(repaired(), day: "2026-12-22")
        let backup = repairBackupFolder(for: run, day: "2026-12-22")
        #expect(backup == "\(URL(fileURLWithPath: root).standardizedFileURL.path)/repair-backup/2026-12-22/2026-12-19T13-18-35")
        #expect(textOfFile("\(backup)/stats-sections.jsonl") == before)
        #expect(textOfFile("\(backup)/stats-sections.mended.jsonl") != nil && textOfFile("\(run)/stats-sections.mended.jsonl") == nil)
        // A file with nothing to change is not copied, nor written.
        #expect(textOfFile("\(backup)/readings.jsonl") == nil)
        let said = objects((textOfFile("\(run)/corrections.jsonl") ?? "").split(separator: "\n").map(String.init))
        #expect(said.count == 2 && said.allSatisfy { $0["class"] as? String == "repair" })
        // Its lines, its number of them, and its date.
        #expect(textOfFile("\(run)/stats-sections.jsonl")?.split(separator: "\n").count == 3)
        let date = try #require(FileManager.default.attributesOfItem(atPath: "\(run)/stats-sections.jsonl")[.modificationDate] as? Date)
        #expect(date.timeIntervalSinceNow < -80000)
        #expect(repaired().changes.isEmpty && repaired().changedFiles.isEmpty)
        // And copies nothing: the log of the first is no original.
        try writeRepair(repaired(), day: "2026-12-23")
        #expect(!FileManager.default.fileExists(atPath: repairBackupFolder(for: run, day: "2026-12-23")))
    }

    @Test func whatStandsOutOfARisingSeriesIsFoundWhereverItIs() {
        func outside(_ values: [Double]) -> [Int] { outsideRising(values.map { $0...$0 }) }
        #expect(outside([1, 2, 900, 3, 4]) == [2] && outside([5, 6, 1, 7, 8]) == [2] && outside([1, 1, 2, 2]) == [])
        #expect(outside([1, 2, 900, 901, 3, 4, 5]) == [2, 3])
    }
}
