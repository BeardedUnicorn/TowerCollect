// What the dashboard's program is told: the model as lines of JSON (DashboardSnapshot.swift).
//
// The same lines are checked in as remote/protocol/fixtures/play320.ndjson, which the dashboard's own
// tests (Go) read and draw. A change to what is sent shows here as a difference from that file:
// run the tests with TOWER_UPDATE_FIXTURES=1 to write it again, and the Go tests after.

import Foundation
import Testing
@testable import towercollect

/// The folder of the tests' kept files (Tests/Fixtures).
let testFixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures").path

/// A made-up run with a little of everything the dashboard shows, at fixed times: a first battle
/// of twelve waves that ended, with the game's account of it, and then a battle of 320 waves
/// with two passes through STATS, an upgrade visit, gems and an event, and a copy of the game's
/// export (a real one's cards and perks, from a Tier 7 battle at wave 3109).
@MainActor func fixtureModel() -> CaptureModel {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ wave: Int) -> Date { start.addingTimeInterval(Double(wave) * 8) }
    let model = CaptureModel()
    model.folder = "/runs/out/play320"
    model.modeNote = "every wave, with STATS"
    model.gameSpeed = 5
    model.startedAt = start
    // The catalogs as TheTowerSDK wrote them, kept with the tests: the frames do not change with
    // whether this machine has cards.json and perks.json.
    model.cardNames = FileManager.default.contents(atPath: "\(testFixtures)/cards/card-catalog.json").flatMap { try? parseCardCatalog($0) }
    model.perkNames = try? loadPerkCatalog("\(testFixtures)/cards/perk-catalog.json")
    play(model, waves: 1...12)
    model.take(EventFacts(kind: "battleEnded", fields: ["wave": 13, "killedBy": "Boss", "by": "GAME STATS"], at: at(13)))
    model.take(EventFacts(kind: "roundStats", fields: ["rows": 145, "sections": ["Battle Report": ["Coins Earned": "1.20M", "Coins Per Hour": "45.00M", "Cells Earned": "4",
                                                                                                 "Cells Per Hour": "150", "Game Time": "8m 0s", "Real Time": "1m 36s"]]], at: at(13)))
    model.battleBegins()
    model.take(EventFacts(kind: "exportSaved", fields: ["why": "start", "battle": 2, "file": "exports/b2-start.json",
                                                         "path": "\(testFixtures)/cards/export.json"], at: at(0)))
    play(model, waves: 1...160, elites: 1)
    let report = ["Coins Earned": "244.82M", "Coins Per Hour": "346.51M", "Cells Earned": "120", "Cells Per Hour": "170", "Game Time": "2h 05m 33s"]
    var first = SweepRecord(wave: 160, sections: ["Battle Report": report, "Cash": ["Cash Earned": "$69.82M"], "Combat": ["Damage Dealt": "1.20B"]])
    first.at = at(160)
    model.record(first)
    model.take(EventFacts(kind: "upgradePreset", fields: ["from": "", "to": "Farm", "why": "the card preset in use is Farm", "cardPreset": "Farm"], at: at(161)))
    model.take(EventFacts(kind: "upgradeBought", fields: ["stat": "Damage", "levels": 34, "planned": 36, "level": 1955, "cost": 30_107_057.0, "cashAfter": 2_490_000.0,
                                                           "title": "Tier1-Wave161"], at: at(161)))
    model.take(EventFacts(kind: "upgradeVisit", fields: ["preset": "Farm", "levels": 34, "cost": 30_107_057.0, "seconds": 29.3, "paused": true, "why": "export",
                                                          "waiting": "Damage, 132 more for $154.64M"], at: at(161)))
    model.take(EventFacts(kind: "adGems", fields: ["claimed": 1, "gemsBefore": 700, "gemsAfter": 705, "title": "Tier1-Wave200"], at: at(200)))
    if let event = gameEvent("adGems", ["claimed": 1, "gemsBefore": 700, "gemsAfter": 705, "title": "Tier1-Wave200"]) { model.record(event) }
    play(model, waves: 161...320, elites: 3)
    var second = SweepRecord(wave: 320, sections: ["Battle Report": ["Coins Earned": "544.82M", "Coins Per Hour": "446.51M", "Cells Earned": "240", "Cells Per Hour": "197",
                                                                     "Game Time": "4h 55m 33s"],
                                                   "Cash": ["Cash Earned": "$129.82M"], "Combat": ["Damage Dealt": "2.61B", "Damage Farned": "$2 61B"]])
    second.at = at(320)
    model.record(second)
    model.log("12:00:00  T1 W  319 │ B 70 F 10 T 12 R  8 │ elites 3 fleets 0 │ speed  1.00 rate 16 │ 12,720  +40 in W319 │ glyph/glyph")
    model.log("12:00:08  T1 W  320 │ B 70 F 10 T 12 R  8 │ elites 3 fleets 0 │ speed  1.00 rate 16 │ 12,760  +40 in W320 │ glyph/vote")
    model.log("          · the vote read 12,760 where the matcher read 12,766")
    model.log("          + matcher learned 6")
    model.now = at(320).addingTimeInterval(4)
    return model
}

@MainActor @Suite struct ProtocolTests {
    private var fixture: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("remote/protocol/fixtures/play320.ndjson")
    }

    @Test func whatIsSentIsWhatTheDashboardsTestsDraw() throws {
        let lines = fixtureModel().dashEverything()
        if ProcessInfo.processInfo.environment["TOWER_UPDATE_FIXTURES"] != nil { try lines.write(to: fixture) }
        let kept = try Data(contentsOf: fixture)
        #expect(lines == kept, "what the dashboard is sent has changed: run with TOWER_UPDATE_FIXTURES=1, then the Go tests in dashboard/")
    }

    @Test func theSameModelIsTheSameLines() {
        #expect(fixtureModel().dashEverything() == fixtureModel().dashEverything())
    }

    @Test func theHeaderAndFooterSayTheRunsState() {
        let status = fixtureModel().dashStatus()
        #expect(status.title == "Tier 1 · Wave 320")
        #expect(status.word == "capturing")
        #expect(status.hasStats && status.hasWaves)
        #expect(status.defaultView == DashView.perWave.rawValue)
        #expect(status.facts.contains("x5.0"))
        #expect(status.footer.head == " battle 2 · 320 waves (332 in the run) · ")
        #expect(status.scope == "" && status.runs == [DashRunTab(name: "play320", shown: true, live: true)])
        #expect(status.footer.gems == "◆ +5 gems (705)")
    }

    @Test func anEarlierBattleShownSaysSoAndHowToGoBack() {
        let model = fixtureModel()
        model.withBattle(1) {
            let status = model.dashStatus(scope: "#1")
            #expect(status.title == "Tier 1 · Wave 12")
            #expect(status.word == "battle 1 of 2 · the capture goes on: Tier 1 · Wave 320 · r returns to the current battle")
            #expect(status.scope == "#1" && status.state == "capturing" && status.quiet == 0)
            #expect(status.footer.head == " battle 1 of 2 · 12 waves · ")
            let panels = model.dashPanels()
            // The first battle bought nothing and gained no gems: those were the second's.
            #expect(panels.thisWave.lines.first?.facts.first?.t.contains("battle 1 of 2, as it ended") == true)
            #expect(panels.totals.total == "440")
            #expect(model.upgrades.isEmpty && model.gemLog.adGems == 0)
            #expect(sent(model, .perWave).contains("\"to\":11"))
        }
        // Outside the lens the run's own counts are what they were.
        #expect(model.upgrades.levels == 34 && model.gemLog.adGems == 5)
        #expect(model.dashStatus().word == "capturing")
    }

    @Test func theRunsViewsSetItsBattlesSideBySide() {
        let model = fixtureModel()
        let totals = sent(model, .runTotals)
        #expect(totals.contains("2 (1 ended)") && totals.contains("546.02M") && totals.contains("Battle by battle") && totals.contains("Waves reached"))
        let battles = model.dashView(DashShow(view: DashView.battles.rawValue, pick: 1))
        // The newest battle is the first row; the row picked is marked and kept in sight.
        let table = battles.blocks.last?.table
        #expect(table?.rows.map { $0.cells[1].t } == ["2 ◂", "1"])
        #expect(table?.rows.map { $0.cells[0].t } == ["", "▸"] && table?.focus == 1)
        #expect(model.dashView(DashShow(view: DashView.battles.rawValue, pick: 99)).show.pick == 1)
        #expect(model.dashView(DashShow(view: DashView.perWave.rawValue, pick: 99)).show.pick == 0)
        for inner in 0..<versusViewNames.count {
            let chart = model.dashView(DashShow(view: DashView.versus.rawValue, capture: inner)).blocks.last
            #expect(chart?.k == "chart" && chart?.x == "battle" && chart?.from == 1 && chart?.to == 2, "\(inner)")
        }
        #expect(model.dashView(DashShow(view: DashView.versus.rawValue, capture: 99)).show.capture == versusViewNames.count - 1)
        // With one battle there is nothing to set beside it.
        let one = CaptureModel()
        play(one, waves: 1...30)
        #expect(sent(one, .versus).contains("the run has had one battle"))
        // The run's views are a group of their own, on the key after the others'.
        #expect(DashGroup.run.key == "7" && DashGroup.run.views == [.runTotals, .battles, .versus, .runs])
        #expect(model.dashHello(motion: false).groups.last?.views.map { $0.steps } == [nil, "pick", nil, "pick"])
    }

    @Test func aPauseSaysWhetherItHasTakenAndThatUCarriesOn() {
        let model = fixtureModel()
        model.status = .paused
        #expect(model.dashStatus().word == "pausing after this look… · u carries on")
        model.pauseTaken = true
        #expect(model.dashStatus().word == "paused · u carries on")
    }

    @Test func aCaptureWithoutStatsOpensOnTheChances() {
        let model = CaptureModel()
        play(model, waves: 1...30, withStats: false)
        #expect(model.dashStatus().defaultView == DashView.chances.rawValue)
        // Its last waves are the chances, which is all it has.
        #expect(model.dashPanels().lastWaves.cols.map { $0.title } == ["Wave", "Basic", "Fast", "Tank", "Ranged", "Rate", "Speed"])
    }

    @Test func theLastWavesLeaveOutTheColumnsNoRowHasAFigureFor() {
        // A lean capture reads every fiftieth wave: what one wave added is known of none of the rows shown, and
        // the columns for it stood empty in every row (the Tier 7 farm of 2026-12-24).
        let lean = CaptureModel()
        for wave in stride(from: 50, through: 600, by: 50) { play(lean, waves: wave...wave) }
        let table = lean.dashPanels().lastWaves
        #expect(table.cols.map { $0.title } == ["Wave", "Skipped", "Coins", "Seconds", "Rate"])
        #expect(table.rows.count == 12 && table.rows.allSatisfy { $0.cells.count == table.cols.count })
        // Read wave by wave, each row has what it added, in all and by type.
        let every = CaptureModel()
        play(every, waves: 1...30)
        let whole = every.dashPanels().lastWaves
        #expect(whole.cols.map { $0.title } == ["Wave", "Skipped", "Added", "Basic", "Fast", "Tank", "Ranged", "Coins", "Seconds", "Rate"])
        #expect(whole.rows.allSatisfy { $0.cells.count == whole.cols.count } && whole.rows.contains { $0.cells[2].t == "+40" })
    }

    @Test func aHeadingBeginsWithACapitalWhateverSpacesStandBeforeIt() {
        #expect(headed("coins / hour") == "Coins / hour" && headed("  read by") == "  Read by" && headed("STATS row") == "STATS row")
        #expect(headed("12 runs") == "12 runs" && headed("") == "" && headed("  ") == "  ")
        // Every view's tables are headed so, and none has the terminal's short names.
        let model = fixtureModel()
        for view in DashView.allCases {
            let line = sent(model, view)
            #expect(!line.contains("Rngd") && !line.contains("coins/h") && !line.contains("\"secs\""), "\(view)")
        }
        func tables(_ blocks: [DashBlock]) -> [DashTable] { blocks.flatMap { [$0.table].compactMap { $0 } + tables($0.children ?? []) } }
        for view in DashView.allCases {
            for table in tables(model.dashView(DashShow(view: view.rawValue)).blocks) {
                for title in table.cols.map({ $0.title }) + [table.tailTitle ?? ""] { #expect(title == headed(title), "\(view): \(title)") }
            }
        }
    }

    @Test func thePanelsCarryTheTotalsAndTheBattleSoFar() {
        let panels = fixtureModel().dashPanels()
        #expect(panels.totals.total == "12,760")
        #expect(panels.totals.rows.map { $0.name } == mainTypes)
        #expect(panels.totals.report?.contains("coins 544.82M (446.51M/h)") == true)
        #expect(panels.thisWave.lines.map { $0.label } == ["next", "waves", "buys"])
        #expect(panels.lastWaves.rows.first?.cells.first?.t == "320")
        #expect(panels.events.contains { $0.text.contains("gems from the ad gems") })
    }

    @Test func everyViewHasSomethingToDraw() {
        let model = fixtureModel()
        for view in DashView.allCases {
            for inner in 0..<view.inner {
                let frame = model.dashView(DashShow(view: view.rawValue, capture: inner))
                #expect(!frame.blocks.isEmpty, "\(view) \(inner)")
                #expect(frame.show.view == view.rawValue)
            }
        }
        #expect(model.dashView(DashShow(view: DashView.perWave.rawValue)).blocks.first?.k == "chart")
        #expect(model.dashView(DashShow(view: DashView.mix.rawValue)).blocks.first?.bars?.count == 4)
    }

    @Test func whatIsAskedForIsPutRightWhereItIsOutOfRange() {
        let model = fixtureModel()
        let asked = DashShow(view: DashView.trends.rawValue, capture: 99, infoType: -1, trendSection: 99, detail: 9999)
        let show = model.dashView(asked).show
        #expect(show.capture == captureViewNames.count - 1)
        #expect(show.infoType == enemyNames.count - 1)
        #expect(show.trendSection == model.trendSections.count - 1)
        #expect(show.detail == 319)
        #expect(model.dashDetail(back: 9999)?.back == 319)
    }

    @Test func aMisreadFigureOfTheStatsListIsMarked() {
        let model = fixtureModel()
        // A row only one pass had is left out; one whose figure is in no form the list writes is marked.
        var sweep = SweepRecord(wave: 321, sections: ["Cash": ["Cash Earned": "$129 82M"], "Combat": ["Damage Dealt": "2.61B"], "Battle Report": ["Game Time": "5h"]])
        sweep.at = Date(timeIntervalSince1970: 1_800_003_000)
        model.record(sweep)
        let sections = model.dashView(DashShow(view: DashView.battleStats.rawValue)).blocks.first?.sections ?? []
        #expect(sections.flatMap { $0.rows }.contains { $0.label == "Cash Earned" && $0.odd == true })
        #expect(sections.flatMap { $0.rows }.contains { $0.label == "Damage Dealt" && $0.odd == nil })
    }

    @Test func theLogIsSentOnceALineAtATime() {
        let model = fixtureModel()
        let all = model.dashLog(after: -1)
        #expect(all.map { $0.kind } == ["wave", "wave", "vote", "learned"])
        #expect(model.dashLog(after: all[1].id).count == 2)
        #expect(model.dashLog(after: all.last!.id).isEmpty)
    }

    /// A view drawn by the wave is drawn of a range of the battle's waves when one is asked for:
    /// only that range's points, and the range it was held to said in the answer.
    @Test func aViewByTheWaveIsDrawnOfTheRangeAskedFor() throws {
        let model = fixtureModel()
        func xs(_ frame: DashViewFrame) -> [Double] { (frame.blocks.first { $0.k == "chart" }?.series?.first?.pts ?? []).map { $0[0] } }
        let whole = model.dashView(DashShow(view: DashView.perWave.rawValue))
        #expect(whole.show.from == nil && whole.show.to == nil)
        #expect((xs(whole).min() ?? 999) < 100 && (xs(whole).max() ?? 0) > 180)
        let sliced = model.dashView(DashShow(view: DashView.perWave.rawValue, from: 100, to: 180))
        #expect(sliced.show.from == 100 && sliced.show.to == 180)
        #expect(!xs(sliced).isEmpty && xs(sliced).allSatisfy { (100...180).contains($0) })
        let chart = try #require(sliced.blocks.first { $0.k == "chart" })
        #expect((chart.from ?? 0) >= 100 && chart.to == 180)
        // Every wave of the range has its point: a slice is not the whole battle's thinned points cut down.
        #expect(xs(sliced).count >= 79)
        // The other way round, past the battle's ends, and too narrow: held to the battle, and widened.
        #expect(model.dashView(DashShow(view: DashView.chances.rawValue, from: 180, to: 100)).show.from == 100)
        let past = model.dashView(DashShow(view: DashView.chances.rawValue, from: 250, to: 9000)).show
        #expect(past.from == 250 && past.to == 320)
        let narrow = model.dashView(DashShow(view: DashView.chances.rawValue, from: 200, to: 203)).show
        #expect(narrow.to! - narrow.from! + 1 == sliceLeastWaves && narrow.from! <= 200 && narrow.to! >= 203)
        let atTheEnd = model.dashView(DashShow(view: DashView.chances.rawValue, from: 318, to: 320)).show
        #expect(atTheEnd.to == 320 && atTheEnd.from == 320 - sliceLeastWaves + 1)
        // A range with none of the battle's waves in it (another battle's): the whole of this one.
        #expect(model.dashView(DashShow(view: DashView.chances.rawValue, from: 4000, to: 4500)).show.from == nil)
        // One end alone, and the whole battle asked for as a range: all of it is none.
        #expect(model.dashView(DashShow(view: DashView.chances.rawValue, from: 200)).show.to == 320)
        #expect(model.dashView(DashShow(view: DashView.chances.rawValue, from: 1, to: 320)).show.from == nil)
        // A view of the battle or the run as a whole is not sliced, and says so by answering with none.
        let battles = model.dashView(DashShow(view: DashView.battles.rawValue, from: 100, to: 180))
        #expect(battles.show.from == nil && battles.show.to == nil)
        #expect(battles == model.dashView(DashShow(view: DashView.battles.rawValue)))
        // Nothing of the range is left behind: the next view is the whole battle's again.
        #expect(model.window == nil && model.waves.count == 320)
        #expect(model.dashView(DashShow(view: DashView.perWave.rawValue)) == whole)
        // An asking with no range is a line with no range in it, as before the range was.
        #expect(!String(decoding: try JSONEncoder().encode(whole.show), as: UTF8.self).contains("from"))
        #expect(String(decoding: try JSONEncoder().encode(sliced.show), as: UTF8.self).contains("\"from\":100"))
        #expect(try JSONDecoder().decode(DashShow.self, from: Data(#"{"view":0,"capture":0,"infoType":0,"trendSection":0,"detail":-1,"pick":0,"seq":4}"#.utf8)).from == nil)
    }

    // 2026-12-28: the queue's first battle took the place of one asked for from Start that waited in the tool. The
    // tool now says when one waits, and the queue holds back for one it did not give.
    @Test func aBattleAskedForThatWaitsIsSaidInTheStatusAndNoneIsLeftOut() throws {
        let (tier, tournament) = (driver.nextTier, driver.nextTournament)
        defer { (driver.nextTier, driver.nextTournament) = (tier, tournament) }
        (driver.nextTier, driver.nextTournament) = (nil, nil)
        #expect(!startWaits())
        driver.nextTier = 7
        #expect(startWaits())
        (driver.nextTier, driver.nextTournament) = (nil, 0)
        #expect(startWaits())
        let model = fixtureModel()
        var facts = RemoteFacts()
        #expect(model.remoteStatus(facts: facts).startNext == nil)
        #expect(!String(decoding: dashboardLine(RemoteStatusLine(status: model.remoteStatus(facts: facts))), as: UTF8.self).contains("startNext"))
        facts.startNext = true
        #expect(model.remoteStatus(facts: facts).startNext == true)
    }

    /// What the Mac agent is told, a line of each kind, kept beside the frames: the agent's tests
    /// read the same lines and hold them to the shapes in remote/protocol/protocol.ts, so a field
    /// added here and not there fails there.
    @Test func whatTheAgentIsToldIsWhatItsTestsRead() throws {
        let kept = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("remote/protocol/fixtures/remote-messages.ndjson")
        func lines() -> Data {
            let model = fixtureModel()
            var facts = RemoteFacts()
            (facts.driving, facts.autoRestart, facts.gems, facts.demon, facts.buying) = (true, true, true, true, true)
            facts.gameSpeedTop = 5
            (facts.cardPreset, facts.cardPresets, facts.upgradePresets) = ("Farm", ["Farm", "Push"], ["Farm"])
            (facts.upgradePreset, facts.upgradePresetWhy, facts.perksSet) = ("Farm", "the card preset in use is Farm", RemotePerksSet(preset: "Farm", done: true, banSlots: 3, rankSlots: 7))
            facts.upgradePresetPerks = [RemotePerks(preset: "Farm", ban: ["x1.80 Coins, but Tower Max Health -70%"], rank: ["Perk Wave Requirement -20.00%", "x1.15 All Coin Bonuses"])]
            (facts.workshopPreset, facts.workshopPresetNext, facts.workshopPresets) = ("Farm", "Dissonant", ["Farm", "Dissonant"])
            facts.startNext = true
            (facts.dissonant, facts.endWave) = ("Attack", 5000)
            let at = Date(timeIntervalSince1970: 1_800_002_560)
            var said = Data()
            said += dashboardLine(RemoteHello(pid: 4242, mode: "capture", folder: "/runs/out/play320", version: "0.2.7", commit: "a5ced3c"))
            said += dashboardLine(RemoteStatusLine(status: model.remoteStatus(facts: facts)))
            said += dashboardLine(RemoteCatalog(cardPresets: facts.cardPresets, cardPreset: facts.cardPreset, workshopPresets: facts.workshopPresets,
                                                workshopPreset: facts.workshopPreset, upgradePresets: facts.upgradePresets, upgradePresetPerks: facts.upgradePresetPerks, tier: 1))
            for (kind, fields) in [("workshopPreset", ["to": "Dissonant", "by": "remote", "battle": 1] as [String: Any]), ("battleEnded", ["wave": 13, "killedBy": "Boss", "battle": 1] as [String: Any]), ("relaunched", ["count": 1, "reason": "recognition"]), ("slept", ["seconds": 3960.0]),
                                   ("startCheck", ["warnings": ["The game is on build 1326, and the last run recorded was on build 1320: the tool has not seen this build"]])] {
                if let event = remoteEvent(kind, fields, title: "Tier1-Wave320", at: at) { said += dashboardLine(RemoteEventLine(event: event)) }
            }
            said += dashboardLine(RemoteReply(id: "c1", state: "done", message: "the game is at x5.0"))
            said += dashboardLine(RemoteBeat(loopAge: 0.4))
            return said
        }
        let now = lines()
        #expect(now == lines())
        if ProcessInfo.processInfo.environment["TOWER_UPDATE_FIXTURES"] != nil { try now.write(to: kept) }
        let was = try Data(contentsOf: kept)
        #expect(now == was, "what the agent is told has changed: run with TOWER_UPDATE_FIXTURES=1, then the agent's tests (remote/agent)")
    }
}
