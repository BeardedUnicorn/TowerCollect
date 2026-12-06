// What the dashboard's program is told: the model as lines of JSON (DashboardSnapshot.swift).
//
// The same lines are checked in as dashboard/testdata/play320.ndjson, which the dashboard's own
// tests (Go) read and draw. A change to what is sent shows here as a difference from that file:
// run the tests with TOWER_UPDATE_FIXTURES=1 to write it again, and the Go tests after.

import Foundation
import Testing
@testable import towercollect

/// A made-up battle of 320 waves with a little of everything the dashboard shows: two passes
/// through STATS, an upgrade visit, gems, an event, at fixed times.
@MainActor func fixtureModel() -> CaptureModel {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ wave: Int) -> Date { start.addingTimeInterval(Double(wave) * 8) }
    let model = CaptureModel()
    model.folder = "/runs/out/play320"
    model.modeNote = "every wave, with STATS"
    model.gameSpeed = 5
    model.startedAt = start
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
            .appendingPathComponent("dashboard/testdata/play320.ndjson")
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
        #expect(status.footer.head == " 320 waves · ")
        #expect(status.footer.gems == "◆ +5 gems (705)")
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
        #expect(model.dashPanels().lastWaves.cols.map { $0.title } == ["wave", "Basic", "Fast", "Tank", "Rngd", "rate", "speed"])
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
}
