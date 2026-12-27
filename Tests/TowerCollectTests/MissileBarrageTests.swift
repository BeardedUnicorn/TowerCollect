import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

private func buttonPicture(_ name: String) throws -> CGImage {
    try #require(loadImage(fixtures.appendingPathComponent("buttons/\(name).png").path))
}

/// Missile Barrage's button and when it is tapped. The pictures are of the Tier 15 battles of
/// 2026-12-24 (NukeWatchTests has the same ones), in which nothing pressed it.
@Suite struct MissileBarrageTests {
    private func pixels(_ name: String) throws -> Pixels { try #require(Pixels(try buttonPicture(name))) }
    private func bar(_ current: String, _ max: String) -> HealthRead {
        HealthRead(current: current, max: max, reader: "glyph", corroborated: true)
    }
    /// One frame: the bar, what a hit takes, and whether a boss is alive.
    private func frame(_ watch: inout BarrageWatch, _ current: String, _ max: String, hit: Double?, boss: Bool, wave: Int = 16, defenseRead: Bool = true, ready: Bool = true) -> BarrageStep {
        watch.look(health: bar(current, max), knownMax: max, hit: hit.map { (wave, $0) }, defenseRead: defenseRead, bossAlive: { boss }, ready: { ready })
    }

    @Test func thePaleGreenFrameIsFoundSecondOfTheRowBesideNukes() throws {
        let found = try #require(findBarrageButton(try pixels("nuke-ready")))
        #expect(abs(found.x - 0.277) < 0.01 && abs(found.y - 0.494) < 0.01)
        // Nuke's yellow one stands before it and Demon Mode's pink one after: neither is taken for it.
        let nuke = try #require(findNukeButton(try pixels("nuke-ready")))
        let demon = try #require(findDemonButton(try pixels("nuke-ready")))
        #expect(nuke.x < found.x - 0.1 && demon.x > found.x + 0.1)
    }

    @Test func withoutNukeOrOnceNukeIsSpentItIsTheFirstOfTheRow() throws {
        for name in ["no-nuke", "nuke-spent"] {
            let found = try #require(findBarrageButton(try pixels(name)))
            #expect(abs(found.x - 0.161) < 0.01 && abs(found.y - 0.494) < 0.01)
        }
    }

    @Test func itIsFoundWhileDemonModeRunsAndNotOnAScreenWithoutTheRow() throws {
        for name in ["nuke-ready-demon-running", "nuke-ready-demon-over"] { #expect(findBarrageButton(try pixels(name)) != nil) }
        // The pictures kept of the Energy Shield's bar have the row blacked out.
        #expect(findBarrageButton(try pixels("shield-ready")) == nil)
    }

    @Test func theBarrageIsPressedOnlyForABossWhoseHitWouldEndTheTower() {
        var watch = BarrageWatch()
        // The boss of wave 8 takes less than the tower holds: outlasted, and nothing pressed.
        #expect(frame(&watch, "39.15B", "6.95B", hit: 18.7e9, boss: true, wave: 8) == .hold)
        #expect(watch.bossOutlasted)
        // A hit that would end it with no boss alive, and a boss alive with more held than its hit: nothing.
        #expect(frame(&watch, "24.30B", "6.95B", hit: 29.5e9, boss: false) == .hold)
        #expect(frame(&watch, "42.00B", "6.95B", hit: 29.5e9, boss: true) == .hold)
        #expect(frame(&watch, "24.30B", "6.95B", hit: 29.5e9, boss: true)
            == .tap("a boss is alive, and one hit of it would end the tower (24.30B / 6.95B, a hit at wave 16 is 2.95e+10)"))
    }

    // The battles of 2026-12-15: a most of 2 at wave 10 and a boss's hit of 3.56K. Every boss would
    // have ended the tower from the first, and none came near it for 1,500 waves.
    @Test func aBossBeforeAnyWasOutlastedDoesNotSpendTheBarrage() {
        var watch = BarrageWatch()
        for wave in [10, 20, 30] { #expect(frame(&watch, "3", "2", hit: 3560, boss: true, wave: wave) == .hold) }
        #expect(!watch.bossOutlasted)
    }

    @Test func aHitWorkedOutWithoutTheDefenseIsNotGoneBy() {
        var watch = BarrageWatch()
        #expect(frame(&watch, "5.00B", "5.00B", hit: 1.0e9, boss: true, wave: 9, defenseRead: false) == .hold)
        #expect(watch.bossOutlasted)
        // The whole attack, three times what the bar would lose.
        #expect(frame(&watch, "26.58B", "6.00B", hit: 37.48e9, boss: true, wave: 36, defenseRead: false) == .hold)
        if case .tap = frame(&watch, "26.58B", "6.00B", hit: 37.48e9, boss: true, wave: 36) {} else { Issue.record("not pressed once the Defense % was read") }
    }

    @Test func withNoFrameInSightNothingIsPressedAndTwoTapsAreTheMost() {
        var watch = BarrageWatch()
        _ = frame(&watch, "39.15B", "6.95B", hit: 18.7e9, boss: true)
        #expect(frame(&watch, "24.30B", "6.95B", hit: 29.5e9, boss: true, ready: false) == .hold)
        // A tap after which the frame still shows may be made once more; then it is let be.
        watch.tapped(stillReady: true)
        #expect(!watch.over)
        if case .tap = frame(&watch, "24.30B", "6.95B", hit: 29.5e9, boss: true) {} else { Issue.record("not pressed a second time") }
        watch.tapped(stillReady: true)
        #expect(watch.over && frame(&watch, "24.30B", "6.95B", hit: 29.5e9, boss: true) == .hold)
        // One after which the frame is gone is the battle's.
        var once = BarrageWatch()
        once.tapped(stillReady: false)
        #expect(once.over)
    }

    @Test func aMaxTheBattlesReadingsDoNotAgreeOnIsBelievedTheSecondTime() {
        var watch = BarrageWatch()
        _ = frame(&watch, "39.15B", "6.95B", hit: 18.7e9, boss: true)
        let misread = watch.look(health: bar("24.30B", "8.95B"), knownMax: "6.95B", hit: (16, 29.5e9), defenseRead: true, bossAlive: { true }, ready: { true })
        #expect(misread == .hold)
        let again = watch.look(health: bar("24.30B", "8.95B"), knownMax: "6.95B", hit: (16, 29.5e9), defenseRead: true, bossAlive: { true }, ready: { true })
        if case .tap = again {} else { Issue.record("not believed the second time") }
    }

    @Test func theOptionIsOffUnlessAskedForAndGoesOnlyWithARunThatDrivesTheGame() throws {
        #expect(try !parseOptions([]).barrageOnBoss)
        #expect(try parseOptions(["--barrage-on-boss"]).barrageOnBoss)
        #expect(throws: OptionError.self) { _ = try parseOptions(["--no-stats", "--barrage-on-boss"]) }
    }

    @Test func whatTheDashboardSaysOfATapLeavesTheFiguresOut() {
        let said = gameEvent("barrageTap", ["reason": "a boss is alive, and one hit of it would end the tower (24.30B / 6.95B, a hit at wave 16 is 2.95e+10)",
                                            "buttonAfter": "none", "wave": 16])
        #expect(said?.text == "🚀 Missile Barrage tapped: a boss is alive, and one hit of it would end the tower")
    }
}

extension SharedStateTests {
/// The tap itself, against a game that is a run of pictures. It uses the driver's state and the
/// run's folder, so it runs with the other suites that do.
@Suite struct MissileBarrageTapTests {
    private func played() throws -> (taps: [TapRecord], events: [String], over: Bool) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let (outBefore, barrageBefore) = (outDir, driver.barrage)
        defer { (outDir, driver.barrage) = (outBefore, barrageBefore) }
        outDir = folder
        driver.barrage = BarrageWatch()
        let ready = try buttonPicture("nuke-ready")
        let context = try #require(CGContext(data: nil, width: ready.width, height: ready.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: ready.width, height: ready.height))
        let gone = try #require(context.makeImage())
        let window = GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1)
        // The button stands until it is tapped, and is gone after.
        let game = [Look(window: window, image: ready, words: []), Look(window: window, image: gone, words: [])]
        let health = HealthRead(current: "24.30B", max: "6.95B", reader: "glyph", corroborated: true)
        let taps = withScriptedGame(game, answering: true) {
            for (holds, hit) in [("39.15B", 18.7e9), ("24.30B", 29.5e9), ("24.30B", 29.5e9)] {
                guard let image = picture(of: window) else { continue }
                let bar = HealthRead(current: holds, max: health.max, reader: "glyph", corroborated: true)
                barrageFrame(image, pixels: { Pixels(image) }, health: bar, knownMax: health.max, hit: (16, hit), defenseRead: true, bossAlive: { true }, in: window)
            }
        }.taps
        let events = ((try? String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        return (taps, events, driver.barrage.over)
    }

    @Test func theBarrageIsTappedOnceOnItsFrameAndWrittenDown() throws {
        let played = try played()
        #expect(played.taps.count == 1 && played.over)
        let tap = try #require(played.taps.first)
        #expect(tap.purpose == .barrage && tap.kind == "tap")
        #expect(abs((tap.across ?? 0) - 0.277) < 0.01 && abs((tap.down ?? 0) - 0.494) < 0.01)
        let line = try #require(played.events.first { $0.contains("\"barrageTap\"") })
        #expect(line.contains("\"buttonAfter\":\"none\"") && line.contains("\"taps\":1") && line.contains("a boss is alive"))
    }
}
}
