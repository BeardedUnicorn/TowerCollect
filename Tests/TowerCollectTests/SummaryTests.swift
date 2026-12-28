// summary.json: a run's battles in the figures the coach decides by (Summary.swift).

import Foundation
import Testing
@testable import towercollect

@Suite struct SummaryTests {
    /// A row of readings.jsonl at `wave` of battle `battle`, with what the coach's curve reads.
    static func row(_ wave: Int, battle: Int = 1, tier: Int = 7, at: Int, extra: String = "") -> String {
        #"{"capturedAt":"\#(MadeUpRuns.stamp(at))","tier":\#(tier),"panelWave":\#(wave),"battle":\#(battle),"complete":true,"gameSpeed":6,"statsAt":"end","#
            + #""stats":{"Total Enemies":"\#(wave * 40)"},"attackSkips":\#(wave / 10),"healthSkips":\#(wave / 9),"#
            + #""cash":{"cashValue":\#(wave * 1000),"coinsValue":\#(wave * 5000)},"health":{"maxValue":\#(wave * 7)},"#
            + #""utility":{"Free Attack Upgrade":"\#(wave)","Free Defense Upgrade":"\#(wave)","Free Utility Upgrade":"\#(wave)","Recovery Packages":"3"}"#
            + (extra.isEmpty ? "" : "," + extra) + "}"
    }

    func write(_ folder: String, _ name: String, _ lines: [String]) {
        try? lines.joined(separator: "\n").write(toFile: "\(folder)/\(name)", atomically: true, encoding: .utf8)
    }

    @Test func amountsAreReadAsTheGameWritesThem() {
        #expect(summaryAmount("1.23B") == 1.23e9)
        #expect(summaryAmount("$4.5M") == 4.5e6)
        #expect(summaryAmount("x5,47") == 5.47)
        #expect(summaryAmount("28779 [17.8%]") == 28779)
        #expect(summaryAmount("1,234,567") == 1_234_567)
        #expect(summaryAmount("2.19฿") == 2.19e9)
        #expect(summaryAmount("12") == 12)
        #expect(summaryAmount(42) == 42)
        #expect(summaryAmount("4h 2m") == nil)
        #expect(summaryAmount(nil) == nil)
    }

    /// A title misread lower makes the driver count a battle the rows do not, and every row after says both
    /// counts. Joined number to number, each later battle had the events of the one before it.
    @Test func anEventIsOfTheBattleItsRowsSayWhereTheTwoCountsOfBattlesPart() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [])
        let folder = "\(runs.root)/\(name)"
        write(folder, "readings.jsonl", [
            SummaryTests.row(10, at: 36010), SummaryTests.row(11, at: 36020),
            // The driver has counted a second battle here; the rows have not.
            SummaryTests.row(12, at: 36030, extra: #""driverBattle":2"#),
            // The next battle: the rows' second, the driver's third.
            SummaryTests.row(1, battle: 2, at: 36100, extra: #""driverBattle":3"#), SummaryTests.row(2, battle: 2, at: 36110, extra: #""driverBattle":3"#),
        ])
        write(folder, "events.jsonl", [
            #"{"at":"\#(MadeUpRuns.stamp(36040))","battle":2,"kind":"battleEnded","wave":12}"#,
            #"{"at":"\#(MadeUpRuns.stamp(36090))","battle":3,"kind":"battleStarted","by":"RETRY"}"#,
            #"{"at":"\#(MadeUpRuns.stamp(36120))","battle":3,"kind":"battleEnded","wave":2}"#,
        ])
        let parts = summaryParts(folder)
        #expect(parts.map(\.battle) == [1, 2])
        #expect(parts[0].events.map { $0["wave"] as? Int } == [12])
        #expect(parts[1].events.map { $0["kind"] as? String } == ["battleStarted", "battleEnded"])
        #expect(parts[1].warnings.contains { $0.hasPrefix("events put in the rows' battles") })
    }

    @Test func enemiesPerWaveSpreadsAGainOverTheWavesPassedOver() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [])
        let folder = "\(runs.root)/\(name)"
        // Forty enemies a wave. The row for wave 4 has the next two passed over: its count is wave 6's.
        func row(_ wave: Int, total: Int, passed: Int = 0) -> String {
            #"{"capturedAt":"\#(MadeUpRuns.stamp(36000 + 8 * wave))","tier":7,"panelWave":\#(wave),"battle":1,"complete":true,"statsAt":"end","stats":{"Total Enemies":"\#(total)"}"#
                + (passed > 0 ? #","wavesPassedOver":\#(passed)}"# : "}")
        }
        write(folder, "readings.jsonl", [row(1, total: 40), row(2, total: 80), row(3, total: 120), row(4, total: 240, passed: 2), row(7, total: 280), row(8, total: 320)])
        let battle = try #require((folderSummary(folder)?["battles"] as? [[String: Any]])?.first)
        let perWave = try #require(battle["enemiesPerWave"] as? [String: Any])
        #expect(perWave["median"] as? Double == 40 && perWave["waves"] as? Int == 5)
    }

    @Test func aBattleIsSummedUpAsTheCoachReadsIt() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [], run: ["gameVersion": 1320, "commit": "abc1234", "startedAt": "2026-12-02T10:00:00-07:00"])
        let folder = "\(runs.root)/\(name)"
        write(folder, "readings.jsonl", (1...250).map { Self.row($0, at: 36000 + 8 * $0) } + [#"{"kind":"lateStats","battle":1,"tier":7,"wave":250}"#])
        write(folder, "events.jsonl", [
            runs.event(36001, "battleStarted", #""battle":1,"by":"BATTLE""#),
            runs.event(36002, "upgradePreset", #""battle":1,"to":"Farm","cardPreset":"Farm""#),
            runs.event(36003, "coinBonuses", #""battle":1,"multiplier":"x218.69","total":"x218.69","rows":[{"label":"Disable ads","value":"x1.50"}],"title":"Tier7-Wave1""#),
            runs.event(36004, "towerStats", #""battle":1,"stats":{"Damage":{"value":"27.07M","number":27070000,"unit":"","tab":"attack"}},"title":"Tier7-Wave1""#),
            runs.event(36100, "gameExport", #""battle":1,"gameplayTime":100.0,"realTime":25.0,"cashEarned":1000,"wavesSkipped":2,"wave":10,"gameVersion":1320,"cardPreset":"Farm""#),
            runs.event(36400, "gameExport", #""battle":1,"gameplayTime":500.0,"realTime":125.0,"cashEarned":61000,"wavesSkipped":40,"wave":200,"gameVersion":1320,"cardPreset":"Farm""#),
            runs.event(36500, "upgradeBought", #""battle":1,"stat":"Health","levels":68,"spent":36540000,"level":4003"#),
            runs.event(36510, "upgradeBought", #""battle":1,"stat":"Health","levels":2,"spent":1000000,"level":4005"#),
            runs.event(36520, "upgradeVisit", #""battle":1"#),
            runs.event(36530, "adGems", #""battle":1,"claimed":1,"gemsBefore":10,"gemsAfter":16"#),
            runs.event(36540, "floatingGem", #""battle":1,"gemsBefore":16,"gemsAfter":18"#),
            runs.event(36550, "upgradeInfo", #""battle":1,"wave":120,"details":[{"label":"Bonus from Death Wave","value":"x3.20"}]"#),
            runs.event(36560, "perks", #""battle":1,"active":[{"perk":"x1.20 Max Health","raw":"x1.33 max health"},{"raw":"something unread"}]"#),
            runs.event(36570, "secondWind", #""battle":1,"wave":240,"count":1"#),
            runs.event(36580, "demonMode", #""battle":1,"wave":241,"byTool":true"#),
            runs.event(38010, "battleEnded", #""battle":1,"wave":251,"killedBy":"Boss","by":"GAME STATS","tier":7"#),
            runs.event(38020, "roundStats", #""battle":1,"sections":{"Battle Report":{"Game Time":"2h 0m 0s","Real Time":"30m 0s","Coins Earned":"1.39B","Coins Per Hour":"884.89M","Cells Earned":"513","Cells Per Hour":"324"},"Killed With Effect Active":{"Death Wave":"9000"},"Bonus Health Gained":{"From Death Wave":"51.15B"}}"#),
        ])
        write(folder, "stats-sections.jsonl", [
            #"{"at":"\#(MadeUpRuns.stamp(36550))-000","battle":1,"sweepWave":121,"title":"Tier7-Wave121","sections":{"Killed With Effect Active":{"Death Wave":"1.20K"}}}"#,
        ])

        let summary = try #require(folderSummary(folder))
        #expect(summary["schema"] as? Int == summarySchema)
        #expect(summary["gameVersion"] as? Int == 1320 && summary["commit"] as? String == "abc1234")
        let battles = try #require(summary["battles"] as? [[String: Any]])
        #expect(battles.count == 1)
        let battle = battles[0]
        #expect(battle["tier"] as? Int == 7 && battle["tournament"] as? Bool == false)
        #expect(battle["firstWave"] as? Int == 1 && battle["lastWaveRead"] as? Int == 250 && battle["wavesRead"] as? Int == 250)
        #expect(battle["metPartWay"] as? Bool == false && battle["collect"] as? String == "full")
        let end = try #require(battle["end"] as? [String: Any])
        #expect(end["wave"] as? Int == 251 && end["killedBy"] as? String == "Boss" && end["playerEnded"] as? Bool == false)
        let report = try #require(battle["report"] as? [String: Any])
        #expect(report["source"] as? String == "roundStats" && report["coinsEarned"] as? Double == 1.39e9 && report["realSeconds"] as? Double == 1800)
        // The export clocks: 400 game seconds in 100 real ones.
        #expect((battle["realGameSpeed"] as? [String: Any])?["value"] as? Double == 4)
        #expect((battle["waveSkip"] as? [String: Any])?["share"] as? Double == 0.2)
        let cash = try #require(battle["cash"] as? [String: Any])
        #expect(cash["earned"] as? Double == 61000 && cash["latestPerMinute"] as? Double == 36000)
        #expect(battle["gameBuild"] as? Int == 1320 && battle["cardPreset"] as? String == "Farm" && battle["upgradePreset"] as? String == "Farm")
        #expect((battle["coinBonus"] as? [String: Any])?["total"] as? String == "x218.69")
        let deathWave = try #require(battle["deathWaveHealth"] as? [[String: Any]])
        #expect(deathWave.first?["multiplier"] as? Double == 3.2 && deathWave.first?["taggedKills"] as? Double == 1200)
        #expect(battle["deathWaveTaggedKills"] as? Double == 9000 && battle["bonusHealthFromDeathWave"] as? String == "51.15B")
        #expect((battle["enemiesPerWave"] as? [String: Any])?["median"] as? Double == 40)
        #expect(((battle["towerStats"] as? [String: Any])?["Damage"] as? [String: Any])?["wave"] as? Int == 1)
        #expect((battle["perks"] as? [String])?.first == "x1.20 Max Health")
        #expect((battle["gems"] as? [String: Int]) == ["ad": 6, "floating": 2, "total": 8])
        let upgrades = try #require(battle["upgrades"] as? [String: Any])
        #expect(upgrades["levels"] as? Double == 70 && upgrades["cash"] as? Double == 37_540_000 && upgrades["visits"] as? Int == 1)
        #expect(((upgrades["byStat"] as? [String: [String: Double]])?["Health"])?["level"] == 4005)
        #expect((battle["secondWind"] as? [Int]) == [240])
        // A point every hundred waves, and the last row.
        let curve = try #require(battle["curve"] as? [[String: Any]])
        #expect(curve.compactMap { $0["wave"] as? Int } == [1, 100, 200, 250])
        #expect(curve[1]["coins"] as? Int == 500_000 && curve[1]["freeUpgrades"] as? Double == 300 && curve[1]["enemies"] as? Double == 4000)
        #expect((battle["warnings"] as? [String])?.isEmpty == true)
    }

    @Test func aBattleMetPartWayAndOneNotEndedSayWhatIsMissing() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 40000, waves: [], run: ["continues": "2026-12-02T09-00-00"])
        let folder = "\(runs.root)/\(name)"
        write(folder, "readings.jsonl", (900...905).map { Self.row($0, at: 40000 + 8 * ($0 - 899)) } + (1...3).map { Self.row($0, battle: 2, at: 41000 + 8 * $0) })
        write(folder, "events.jsonl", [
            runs.event(40100, "battleEnded", #""battle":1,"wave":906,"killedBy":"","by":"GAME STATS""#),
            runs.event(40990, "battleStarted", #""battle":2,"by":"RETRY""#),
        ])
        let battles = try #require(folderSummary(folder)?["battles"] as? [[String: Any]])
        #expect(battles.count == 2)
        #expect(battles[0]["metPartWay"] as? Bool == true && battles[0]["continues"] as? String == "2026-12-02T09-00-00")
        #expect((battles[0]["end"] as? [String: Any])?["playerEnded"] as? Bool == true)
        let warned = (battles[0]["warnings"] as? [String] ?? []).joined(separator: " | ")
        #expect(warned.contains("recording began at wave 900") && warned.contains("the player ended this battle"))
        #expect(battles[1]["metPartWay"] as? Bool == false && battles[1]["end"] is NSNull)
        #expect((battles[1]["warnings"] as? [String] ?? []).contains { $0.contains("no battleEnded event") })
    }

    /// The tool started again on the box of the battle before: the one its RETRY begins is seen from its start.
    @Test func aBattleBegunHereCarriesNoOtherOn() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 36000, waves: [], run: ["continues": "2026-12-02T09-00-00"])
        let folder = "\(runs.root)/\(name)"
        write(folder, "readings.jsonl", (1...5).map { Self.row($0, at: 36000 + 8 * $0) })
        write(folder, "events.jsonl", [runs.event(36001, "battleStarted", #""battle":1,"by":"RETRY""#)])
        let battle = try #require((folderSummary(folder)?["battles"] as? [[String: Any]])?.first)
        #expect(battle["metPartWay"] as? Bool == false && battle["continues"] == nil)
    }

    /// A run mended while it stood paused, and carried on: what came after is not left out.
    @Test func aMendedFileMadeBeforeTheRunsEndIsNotReadInItsPlace() throws {
        let runs = MadeUpRuns()
        let folder = "\(runs.root)/\(runs.folder(at: 36000, waves: []))"
        write(folder, "readings.jsonl", (1...5).map { Self.row($0, at: 36000 + 8 * $0) })
        func wavesRead() throws -> Int? { try #require((folderSummary(folder)?["battles"] as? [[String: Any]])?.first)["wavesRead"] as? Int }
        write(folder, "readings.mended.jsonl", (1...3).map { Self.row($0, at: 36000 + 8 * $0) })
        #expect(try wavesRead() == 5)
        // One of the whole run is what is read.
        write(folder, "readings.mended.jsonl", (1...5).map { Self.row($0, tier: 8, at: 36000 + 8 * $0) })
        #expect(try wavesRead() == 5)
        #expect(((folderSummary(folder)?["battles"] as? [[String: Any]])?.first?["tier"] as? Int) == 8)
    }


    @Test func aTournamentCarriesItsLeagueRankAndHeat() throws {
        let runs = MadeUpRuns()
        let name = runs.folder(at: 50000, waves: [])
        let folder = "\(runs.root)/\(name)"
        write(folder, "readings.jsonl", (1...3).map { Self.row($0, tier: 5, at: 50000 + 8 * $0, extra: #""tournament":true"#) })
        write(folder, "events.jsonl", [
            runs.event(50001, "tournament", #""battle":1,"by":"tile","tier":"5+""#),
            runs.event(50010, "tournamentHeat", #""battle":1,"wave":2,"heat":[{"name":"Boss's Ultimate","level":30,"text":"…"}],"overheat":[{"name":"More Bosses","wave":1,"text":"…"}]"#),
            runs.event(50030, "battleEnded", #""battle":1,"wave":4,"killedBy":"Boss","by":"TOURNAMENT STATS","league":"Gold","rankShown":false"#),
            runs.event(50060, "tournamentRank", #""battle":1,"rank":7,"wave":4"#),
        ])
        let battle = try #require((folderSummary(folder)?["battles"] as? [[String: Any]])?.first)
        #expect(battle["tournament"] as? Bool == true && battle["league"] as? String == "Gold")
        let end = try #require(battle["end"] as? [String: Any])
        #expect(end["rank"] as? Int == 7 && end["rankShown"] == nil)
        let heat = try #require(battle["heat"] as? [String: Any])
        #expect((heat["conditions"] as? [[String: Any]])?.first?["level"] as? Int == 30)
        #expect((heat["overheat"] as? [[String: Any]])?.first?["name"] as? String == "More Bosses")
    }

    @Test func theFileIsWrittenWholeForEachRunOfAFolder() throws {
        let runs = MadeUpRuns()
        let first = runs.folder(at: 36000, waves: [1, 2, 3])
        let second = runs.folder(at: 46000, waves: [1, 2])
        try? FileManager.default.createDirectory(atPath: "\(runs.root)/sdk-fixtures", withIntermediateDirectories: true)
        let said = summaryJSONCommand(runs.root)
        #expect(said.count == 2 && said[0].hasPrefix("\(first): 1 battle: T7 to W3 (no end)"))
        for name in [first, second] {
            let data = try #require(FileManager.default.contents(atPath: "\(runs.root)/\(name)/summary.json"))
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["run"] as? String == name)
            #expect(!FileManager.default.fileExists(atPath: "\(runs.root)/\(name)/.summary.json.partial"))
        }
        #expect(!FileManager.default.fileExists(atPath: "\(runs.root)/sdk-fixtures/summary.json"))
    }

    @Test func theClockWritesEveryTenMinutesOrWhenAsked() throws {
        let runs = MadeUpRuns()
        let folder = "\(runs.root)/\(runs.folder(at: 36000, waves: [1]))"
        let clock = SummaryClock(every: 300)
        let start = Date()
        clock.tick(folder, at: start)
        #expect(clock.finish(folder))
        try FileManager.default.removeItem(atPath: "\(folder)/summary.json")
        clock.tick(folder, at: start.addingTimeInterval(60))
        Thread.sleep(forTimeInterval: 0.2)
        #expect(!FileManager.default.fileExists(atPath: "\(folder)/summary.json"))
        clock.tick(folder, now: true, at: start.addingTimeInterval(61))
        Thread.sleep(forTimeInterval: 0.5)
        #expect(FileManager.default.fileExists(atPath: "\(folder)/summary.json"))
    }
}
