// Second Wind and Demon Mode: their counts followed, the rises recorded, Demon Mode's button
// found and told enabled from disabled, and when it is tapped. None of it needs the game; the
// last suite reads kept pictures when TOWER_FIXTURES_ROOT names them.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func sighting(_ secondWind: Int?, _ demonMode: Int?, wave: Int) -> CountsSighting {
    CountsSighting(secondWind: secondWind, demonMode: demonMode, tier: 14, wave: wave)
}

@Suite struct CountsWatchTests {
    @Test func aRiseIsSeenWithTheWaveOfTheReadingBefore() {
        var watch = CountsWatch()
        #expect(watch.saw("Second Wind", count: 0, wave: 11) == nil)
        #expect(watch.saw("Second Wind", count: 0, wave: 12) == nil)
        #expect(watch.saw("Second Wind", count: 1, wave: 13) == CountRise(name: "Second Wind", count: 1, wave: 13, since: 12))
        #expect(watch.saw("Second Wind", count: 1, wave: 14) == nil)
        // Recharged (its lab): a second time, further on.
        #expect(watch.saw("Second Wind", count: 2, wave: 900) == CountRise(name: "Second Wind", count: 2, wave: 900, since: 14))
    }

    @Test func aCountAlreadyThereAtTheFirstReadingFiredBeforeTheToolWasWatching() {
        var watch = CountsWatch()
        #expect(watch.saw("Second Wind", count: 1, wave: 752) == CountRise(name: "Second Wind", count: 1, wave: 752, since: nil, beforeWatching: true))
        #expect(watch.saw("Demon Mode", count: 0, wave: 752) == nil)
    }

    @Test func aMisreadLowerCountMakesNoRiseWhenItComesBack() {
        var watch = CountsWatch()
        _ = watch.saw("Second Wind", count: 1, wave: 30)
        #expect(watch.saw("Second Wind", count: 0, wave: 31) == nil)
        #expect(watch.saw("Second Wind", count: 1, wave: 32) == nil)
        // Lower three readings running: the higher was the misread, and is put right without a rise.
        _ = watch.saw("Second Wind", count: 0, wave: 33)
        _ = watch.saw("Second Wind", count: 0, wave: 34)
        _ = watch.saw("Second Wind", count: 0, wave: 35)
        #expect(watch.count("Second Wind") == 0)
    }

    @Test func ordinalsAreWrittenAsSaid() {
        #expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 101].map(ordinal) == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "101st"])
    }
}

@Suite struct DemonWatchTests {
    @Test func countsAreReadEverySecondWaveOnlyWhileASecondWindIsAwaited() {
        var watch = DemonWatch()
        // Nothing read yet, on: waiting. Every second trip, and only with --demon-on-second-wind.
        #expect(watch.waitingForSecondWind)
        #expect(countsVisitDue(since: 10, demonOnSecondWind: true, demon: watch, trip: 12))
        #expect(!countsVisitDue(since: 11, demonOnSecondWind: true, demon: watch, trip: 12))
        #expect(!countsVisitDue(since: 10, demonOnSecondWind: false, demon: watch, trip: 12))
        _ = watch.saw(sighting(0, 0, wave: 20))
        #expect(watch.waitingForSecondWind)
        // Second Wind fires: Demon Mode is due, and the button looks take over.
        _ = watch.saw(sighting(1, 0, wave: 22))
        #expect(!watch.waitingForSecondWind)
        // Tapped, and its count up: done waiting, the visits go back to the waves' length.
        watch.tapped(after: nil)
        #expect(!watch.waitingForSecondWind)
        _ = watch.saw(sighting(1, 1, wave: 24))
        #expect(!watch.waitingForSecondWind && !countsVisitDue(since: 10, demonOnSecondWind: true, demon: watch, trip: 30))
        // Demon Mode used before the tool was watching: nothing to wait for.
        var late = DemonWatch()
        _ = late.saw(sighting(0, 1, wave: 500))
        #expect(!late.waitingForSecondWind)
        // A card preset without Demon Mode: off, and no visit for it.
        var off = DemonWatch()
        off.cards = (secondWind: true, demonMode: false)
        #expect(!off.waitingForSecondWind && !countsVisitDue(since: 0, demonOnSecondWind: true, demon: off, trip: 10))
    }

    private let at = Date(timeIntervalSince1970: 1_000_000)
    private func bar(_ current: String, _ max: String) -> HealthRead { HealthRead(current: current, max: max, reader: "glyph", corroborated: false) }
    /// A watch with Second Wind just seen.
    private func armed() -> DemonWatch {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        return watch
    }

    @Test func aSecondWindSeenArmsTheWatch() {
        var watch = DemonWatch()
        #expect(watch.saw(sighting(0, 0, wave: 20)).isEmpty)
        #expect(!watch.armed)
        let rises = watch.saw(sighting(1, 0, wave: 21))
        #expect(rises.map(\.name) == ["Second Wind"])
        #expect(watch.due?.why == "second wind seen" && watch.due?.secondWind == 1)
        #expect(watch.armed && watch.watchDue(at: at))
        watch.tapped(after: .disabled)
        #expect(watch.due == nil && !watch.armed)
    }

    // Second Wind leaves the tower at half its health behind a shield: Demon Mode waits for the
    // first reading under half once the shield is gone.
    @Test func itIsTappedOnlyWithTheTowerUnderHalfItsHealth() {
        var watch = armed()
        #expect(watch.look(button: .enabled, health: bar("6.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("5.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        // Overheal is above max, not under half.
        #expect(watch.look(button: .enabled, health: bar("434.98B", "29.95B"), knownMax: "29.95B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("4.90B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 49% (4.90B / 10.00B)"))
    }

    @Test func aDipWithAnotherMaxThanTheAgreedOneIsTakenOnASecondReading() {
        var watch = armed()
        // One reading: a misread max, or a max just raised. Held.
        #expect(watch.look(button: .enabled, health: bar("4.00B", "12.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        // The same max again, still under half: believed.
        #expect(watch.look(button: .enabled, health: bar("4.10B", "12.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 34% (4.10B / 12.00B)"))
        // With no agreed max yet, the same.
        var fresh = armed()
        #expect(fresh.look(button: .enabled, health: bar("1.00B", "3.00B"), knownMax: nil, healthReadable: true, at: at) == .hold)
        #expect(fresh.look(button: .enabled, health: bar("1.00B", "3.00B"), knownMax: nil, healthReadable: true, at: at) == .tap("health 33% (1.00B / 3.00B)"))
    }

    @Test func aDisabledButtonIsWaitedForWhateverTheHealth() {
        var watch = armed()
        #expect(watch.look(button: .disabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .waiting)
        // Said once.
        #expect(watch.look(button: .disabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .tap("health 10% (1.00B / 10.00B)"))
    }

    @Test func noButtonForThreeSecondsGivesThatSecondWindUp() {
        var watch = armed()
        #expect(watch.look(button: nil, health: bar("1.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(2.9)) == .hold)
        #expect(watch.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(3)) == .gaveUp)
        #expect(watch.due == nil && !watch.armed)
        // A button seen in between starts the three seconds again.
        var back = armed()
        _ = back.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at)
        _ = back.look(button: .enabled, health: bar("9.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(2))
        #expect(back.look(button: nil, health: nil, knownMax: nil, healthReadable: true, at: at.addingTimeInterval(4)) == .hold)
    }

    // Held for a health it cannot see, the battle could be lost with Demon Mode unused.
    @Test func aBarThatCannotBeReadDoesNotHoldItBack() {
        var none = armed()
        #expect(none.look(button: .enabled, health: nil, knownMax: nil, healthReadable: false, at: at) == .tap("its button is enabled (the health bar cannot be read)"))
        var unread = armed()
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(2)) == .hold)
        #expect(unread.look(button: .enabled, health: nil, knownMax: "10.00B", healthReadable: true, at: at.addingTimeInterval(3)) == .tap("the health bar not read for 3 s"))
    }

    @Test func aSecondSecondWindArmsItAgain() {
        var watch = armed()
        watch.tapped(after: nil)
        _ = watch.saw(sighting(1, 1, wave: 12))
        #expect(watch.due == nil)
        watch.armedAt = at
        _ = watch.saw(sighting(2, 1, wave: 1400))
        #expect(watch.due?.secondWind == 2 && watch.armed && watch.armedAt == nil)
    }

    @Test func aSecondWindBeforeTheToolWasWatchingIsDueOnlyWithDemonModeUnused() {
        var unused = DemonWatch()
        _ = unused.saw(sighting(1, 0, wave: 752))
        #expect(unused.due?.why == "second wind before the tool was watching")
        var used = DemonWatch()
        _ = used.saw(sighting(1, 1, wave: 752))
        #expect(used.due == nil)
    }

    @Test func atMostTwoTaps() {
        var watch = armed()
        watch.tapped(after: .enabled)
        #expect(watch.due != nil && watch.armed)
        watch.tapped(after: .enabled)
        #expect(watch.due == nil && !watch.armed)
    }

    @Test func theRunLoopHasTheScreenForAWhileAfterTheWatchLostTheBattle() {
        var watch = armed()
        watch.resumeAfter = at.addingTimeInterval(3)
        #expect(watch.armed && !watch.watchDue(at: at) && watch.watchDue(at: at.addingTimeInterval(3)))
    }

    @Test func aCardPresetWithoutEitherCardTurnsItOff() {
        let catalog = CardCatalog(cards: [(28, "Second Wind"), (29, "Demon Mode")])
        var active = [Bool](repeating: false, count: 40)
        // The Tournament preset of 2026-12-04 had both; Push had Second Wind only; Farm neither.
        active[28] = true
        active[29] = true
        #expect(cardInUse("Second Wind", active: active, catalog: catalog) == true && cardInUse("Demon Mode", active: active, catalog: catalog) == true)
        active[29] = false
        var watch = DemonWatch()
        watch.cards = (cardInUse("Second Wind", active: active, catalog: catalog)!, cardInUse("Demon Mode", active: active, catalog: catalog)!)
        #expect(watch.isOff)
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        #expect(!watch.armed)
        // Not known (no catalog, no export): on, and the screen decides.
        #expect(cardInUse("Demon Mode", active: active, catalog: nil) == nil)
        #expect(!DemonWatch().isOff)
    }

    @Test func theExportSaysWhichCardsAreInUse() throws {
        var active = [Any](repeating: false, count: 40)
        active[28] = true
        let export = parseGameExport(["CardActive": active, "PresetName": ["Push"], "CurrentPreset": 0], path: "", writtenAt: Date())
        #expect(export.cardsActive.count == 40 && export.cardsActive[28] && !export.cardsActive[29])
        let catalog = try parseCardCatalog(Data(#"{"source":"sdk","cards":[{"index":28,"name":"Second Wind"},{"index":29,"name":"Demon Mode"}]}"#.utf8))
        #expect(catalog.index(of: "demon mode") == 29)
    }
}

/// Against the kept pictures of the runs of 2026-12-04, when TOWER_FIXTURES_ROOT names their folder.
@Suite struct SavedDemonButtonTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]
    private func button(_ file: String) -> DemonButton?? {
        guard let root = Self.root, let image = loadImage("\(root)/\(file)"), let pixels = Pixels(image) else { return .none }
        return .some(findDemonButton(pixels))
    }

    @Test(.enabled(if: root != nil)) func theButtonIsToldEnabledDisabledOrAbsent() {
        // Enabled at waves 751 and 753 of the tournament.
        for file in ["2026-12-04T21-42-17/peek-2026-12-04T22-13-26-504.png", "2026-12-04T22-27-04/peek-2026-12-04T22-27-28-450.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found?.state == .enabled)
            #expect(abs((found?.x ?? 0) - 0.277) < 0.01 && abs((found?.y ?? 0) - 0.494) < 0.01)
        }
        // Disabled through its Intro Sprint, waves 10 to 740.
        for file in ["2026-12-04T21-42-17/peek-2026-12-04T21-42-37-988.png", "2026-12-04T21-42-17/peek-2026-12-04T21-46-09-658.png",
                     "2026-12-04T21-42-17/peek-2026-12-04T22-02-27-015.png", "2026-12-04T21-42-17/peek-2026-12-04T22-12-37-043.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found?.state == .disabled)
        }
        // A card preset with no Demon Mode (Push, Tier 14): no button.
        for file in ["2026-12-04T08-11-27/peek-2026-12-04T08-15-03-870.png", "2026-12-04T08-11-27/peek-2026-12-04T08-18-13-142.png"] {
            guard case let .some(found) = button(file) else { continue }
            #expect(found == nil)
        }
    }
}
