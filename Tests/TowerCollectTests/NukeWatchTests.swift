import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

/// Nuke's button and when it is tapped. The pictures are of the Tier 15 battle of 2026-12-24
/// (out/2026-12-24T18-42-05), all but the band the buttons stand in blacked out.
@Suite struct NukeWatchTests {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)
    private func pixels(_ name: String) throws -> Pixels {
        let image = try #require(loadImage(fixtures.appendingPathComponent("buttons/\(name).png").path))
        return try #require(Pixels(image))
    }
    private func bar(_ current: String, _ max: String) -> HealthRead {
        HealthRead(current: current, max: max, reader: "glyph", corroborated: true)
    }

    @Test func theYellowFrameIsFoundFirstOfTheRow() throws {
        let found = try #require(findNukeButton(try pixels("nuke-ready")))
        #expect(abs(found.x - 0.160) < 0.01 && abs(found.y - 0.494) < 0.01)
        // Demon Mode's stands two places on, with Missile Barrage's between them.
        let demon = try #require(findDemonButton(try pixels("nuke-ready")))
        #expect(demon.state == .enabled && abs(demon.x - 0.395) < 0.01)
    }

    @Test func itIsFoundWhileDemonModeRunsAndOnceItIsOver() throws {
        for name in ["nuke-ready-demon-running", "nuke-ready-demon-running-out", "nuke-ready-demon-running-last", "nuke-ready-demon-over"] {
            #expect(findNukeButton(try pixels(name)) != nil)
            // A ring round the horns, then nothing: no frame, and nothing for Demon Mode's tap.
            #expect(findDemonButton(try pixels(name)) == nil)
        }
    }

    // The first battle, 18:45:50 (four seconds after the tap), 18:46:52 (a sixth of the ring left) and
    // 18:47:00 (the ring a sliver); the second, 19:32:13, twenty seconds after it was over, with the
    // red enemies of wave 45 where the button had been.
    @Test func demonModeIsRunningWhileItsHornsShow() throws {
        let button = (x: 0.395, y: 0.494)
        for name in ["nuke-ready-demon-running", "nuke-ready-demon-running-out", "nuke-ready-demon-running-last"] {
            #expect(demonHornsShown(try pixels(name), at: button))
        }
        #expect(!demonHornsShown(try pixels("nuke-ready-demon-over"), at: button))
    }

    @Test func withTheButtonInSightNukeWaitsForItToGoAndThenASecondMore() {
        var watch = NukeWatch()
        func see(_ seconds: Double, running: Bool) -> NukeStep {
            watch.look(ready: true, secondWind: true, demonSpent: true, demonOff: false, demonRunning: running, health: bar("3.00B", "16.05B"),
                       knownMax: "16.05B", speed: 5, at: at.addingTimeInterval(seconds))
        }
        // However long it has run: the clock is not asked.
        #expect(see(0, running: true) == .hold && see(500, running: true) == .hold)
        #expect(see(501, running: false) == .hold)
        // Hidden for a frame by something passing over it, and back.
        #expect(see(501.5, running: true) == .hold && see(502, running: false) == .hold)
        #expect(see(503.6, running: false) == .tap("health 18% (3.00B / 16.05B)"))
    }

    // out/2026-12-24T19-42-47, seven seconds after the tap of wave 43: the button gone, and Missile
    // Barrage's green frame in its place. Nothing is there to tap a second time.
    @Test func onceNukeIsSpentItsButtonIsGone() throws {
        #expect(findNukeButton(try pixels("nuke-spent")) == nil)
        #expect(findDemonButton(try pixels("nuke-spent")) == nil)
    }

    // out/2026-12-24T15-20-50: Rush as it was, with no Nuke. Missile Barrage's green frame is the first.
    @Test func aCardPresetWithoutNukeHasNoButtonOfIts() throws {
        #expect(findNukeButton(try pixels("no-nuke")) == nil)
        let demon = try #require(findDemonButton(try pixels("no-nuke")))
        #expect(abs(demon.x - 0.277) < 0.01)
    }

    /// A watch a look at a time, the game at x5: every argument but those named is one that lets the tap by.
    private func look(_ watch: inout NukeWatch, after seconds: Double, ready: Bool = true, secondWind: Bool = true, demonSpent: Bool = true,
                      demonOff: Bool = false, health: HealthRead? = nil, hit: Double? = nil) -> NukeStep {
        watch.look(ready: ready, secondWind: secondWind, demonSpent: demonSpent, demonOff: demonOff, health: health ?? bar("3.00B", "16.05B"),
                   knownMax: "16.05B", hit: hit.map { (wave: 45, takes: $0) }, speed: 5, at: at.addingTimeInterval(seconds))
    }

    // The Vault's Smart Nuke Automation presses Nuke at the killing blow (LifeSaves.swift). Not seen
    // on an account: the player's has no Vault upgrade (2026-12-26).
    @Test func withSmartNukeAutomationOwnedTheButtonIsLeftToTheGameInEveryBattle() {
        var watch = NukeWatch()
        watch.leftToGame = true
        #expect(watch.over)
        #expect(look(&watch, after: 0) == .hold && look(&watch, after: 121) == .hold)
        watch.newBattle()
        #expect(watch.leftToGame && watch.over)
        watch.leftToGame = false
        #expect(!watch.over)
    }

    @Test func nukeWaitsForDemonModeToBeOver() {
        var watch = NukeWatch()
        // Demon Mode spent by a tap that was not the tool's, the tower still low under its shield: 600 of
        // the game's seconds first, 120 at x5.
        #expect(look(&watch, after: 0) == .hold)
        #expect(look(&watch, after: 100) == .hold)
        #expect(look(&watch, after: 121) == .tap("health 18% (3.00B / 16.05B)"))
    }

    // What a card does goes by its level: Demon Mode lasts 180 seconds at level 1 and 300 at level 7.
    @Test func theWaitByTheClockGoesByTheCardsLevel() {
        #expect(nukeAfterDemonSeconds(level: 5) == 520 && nukeAfterDemonSeconds(level: 1) == 360)
        #expect(nukeAfterDemonSeconds(level: nil) == 600 && nukeAfterDemonSeconds(level: 9) == 600)
        var watch = NukeWatch()
        func see(_ seconds: Double) -> NukeStep {
            watch.look(ready: true, secondWind: true, demonSpent: true, demonOff: false, demonLevel: 1, health: bar("3.00B", "16.05B"),
                       knownMax: "16.05B", speed: 5, at: at.addingTimeInterval(seconds))
        }
        #expect(see(0) == .hold && see(70) == .hold)
        #expect(see(73) == .tap("health 18% (3.00B / 16.05B)"))
    }

    @Test func itIsNotTappedBeforeSecondWindNorWhileDemonModeIsUnspent() {
        var watch = NukeWatch()
        #expect(look(&watch, after: 0, secondWind: false) == .hold)
        #expect(look(&watch, after: 700, secondWind: false) == .hold)
        #expect(look(&watch, after: 700, demonSpent: false) == .hold)
        // A card preset with no Demon Mode: Nuke answers Second Wind itself.
        #expect(look(&watch, after: 701, demonSpent: false, demonOff: true) == .tap("health 18% (3.00B / 16.05B)"))
    }

    // Tier 15, wave 45 (out/2026-12-24T19-24-30): 123.54B held of a most of 17.59B, an attack of
    // 399.42B less the Defense %, and the tower gone at the next look.
    @Test func aTowerOverHalfIsLeftUntilOneHitWouldEndIt() {
        var watch = NukeWatch()
        _ = look(&watch, after: 0)
        #expect(look(&watch, after: 200, health: bar("12.00B", "16.05B")) == .hold)
        // Exactly half, as Second Wind leaves it, is not under.
        #expect(look(&watch, after: 201, health: bar("8.02B", "16.05B")) == .hold)
        #expect(look(&watch, after: 202, health: bar("123.54B", "16.05B"), hit: 116e9) == .hold)
        #expect(look(&watch, after: 202.5, health: bar("123.54B", "16.05B"), hit: 129e9) == .tap("one hit would end it (123.54B / 16.05B, a hit at wave 45 is 1.29e+11)"))
        // A tower at 0 is dead, and a bar not read says nothing.
        #expect(look(&watch, after: 203, health: bar("0", "16.05B")) == .hold)
        // No yellow frame: nothing to tap.
        #expect(look(&watch, after: 204, ready: false) == .hold)
    }

    // Tier 15, wave 43 (out/2026-12-24T19-42-47): tapped with 105.49B held, a hit of 117B and a charge ready.
    @Test func aHitTheEnergyShieldWouldTakeDoesNotSpendNuke() {
        var watch = NukeWatch()
        func see(_ seconds: Double, _ current: String, _ shield: ShieldState?) -> NukeStep {
            watch.look(ready: true, secondWind: true, demonSpent: true, demonOff: false, health: bar(current, "17.63B"), knownMax: "17.63B",
                       hit: (wave: 43, takes: 117e9), speed: 5, shield: shield, at: at.addingTimeInterval(seconds))
        }
        _ = see(0, "105.49B", .ready)
        #expect(see(200, "105.49B", .ready) == .hold && watch.heldForShield)
        // Under half, the shield does not hold it.
        #expect(see(201, "3.00B", .ready) == .tap("health 17% (3.00B / 17.63B)"))
        #expect(see(202, "105.49B", .recharging) == .tap("one hit would end it (105.49B / 17.63B, a hit at wave 43 is 1.17e+11)"))
        #expect(!watch.heldForShield)
    }

    @Test func aMostTheBattleDoesNotAgreeOnIsBelievedTheSecondTime() {
        var watch = NukeWatch()
        _ = look(&watch, after: 0)
        #expect(look(&watch, after: 200, health: bar("3.00B", "18.05B")) == .hold)
        #expect(look(&watch, after: 201, health: bar("3.00B", "18.05B")) == .tap("health 16% (3.00B / 18.05B)"))
    }

    @Test func itIsTappedTwiceAtTheMostAndNotAgainOnceTaken() {
        var watch = NukeWatch()
        _ = look(&watch, after: 0)
        #expect(look(&watch, after: 200) != .hold)
        watch.tapped(stillReady: true)
        #expect(!watch.over && look(&watch, after: 201) != .hold)
        watch.tapped(stillReady: true)
        #expect(watch.over && look(&watch, after: 202) == .hold)
        var taken = NukeWatch()
        _ = look(&taken, after: 0)
        taken.tapped(stillReady: false)
        #expect(taken.used && look(&taken, after: 200) == .hold)
        // A new battle begins again.
        taken.newBattle()
        #expect(!taken.over)
    }
}
