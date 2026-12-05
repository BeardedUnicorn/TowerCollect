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

    @Test func aSecondWindSeenMakesDemonModeDueAndAnEnabledButtonIsTapped() {
        var watch = DemonWatch()
        #expect(watch.saw(sighting(0, 0, wave: 20)).isEmpty)
        #expect(!watch.wantsLook(wave: 20, glimpses: true))
        let rises = watch.saw(sighting(1, 0, wave: 21))
        #expect(rises.map(\.name) == ["Second Wind"])
        #expect(watch.due?.why == "second wind seen" && watch.due?.secondWind == 1)
        // Nothing seen of the button yet: the driver looks for itself at once.
        #expect(watch.wantsLook(wave: 21, glimpses: true))
        #expect(watch.sawButton(.enabled, wave: 21) == nil)
        #expect(watch.wantsLook(wave: 21, glimpses: true))
        watch.tapped(after: .disabled)
        #expect(watch.due == nil && !watch.wantsLook(wave: 21, glimpses: true))
    }

    @Test func aDisabledButtonIsWaitedForAndTappedOnceEnabled() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        #expect(watch.sawButton(.disabled, wave: 11) == .waiting)
        // Said once.
        #expect(watch.sawButton(.disabled, wave: 12) == nil)
        // With a health look each wave, the driver waits for one to show it enabled.
        #expect(!watch.wantsLook(wave: 12, glimpses: true))
        // Without, it looks for itself once a wave.
        #expect(watch.wantsLook(wave: 13, glimpses: false))
        watch.lastLookWave = 13
        #expect(!watch.wantsLook(wave: 13, glimpses: false))
        #expect(watch.sawButton(.enabled, wave: 540) == nil)
        #expect(watch.wantsLook(wave: 540, glimpses: true) && watch.due != nil)
    }

    @Test func aSecondSecondWindMakesItDueAgain() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        watch.tapped(after: nil)
        _ = watch.saw(sighting(1, 1, wave: 12))
        #expect(watch.due == nil)
        _ = watch.saw(sighting(2, 1, wave: 1400))
        #expect(watch.due?.secondWind == 2 && watch.wantsLook(wave: 1400, glimpses: true))
    }

    @Test func aSecondWindBeforeTheToolWasWatchingIsDueOnlyWithDemonModeUnused() {
        var unused = DemonWatch()
        _ = unused.saw(sighting(1, 0, wave: 752))
        #expect(unused.due?.why == "second wind before the tool was watching")
        var used = DemonWatch()
        _ = used.saw(sighting(1, 1, wave: 752))
        #expect(used.due == nil)
    }

    @Test func noButtonOnThreeLooksGivesThatSecondWindUp() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        #expect(watch.sawButton(nil, wave: 11) == nil)
        #expect(watch.sawButton(nil, wave: 12) == nil)
        #expect(watch.sawButton(nil, wave: 13) == .gaveUp)
        #expect(watch.due == nil)
    }

    @Test func atMostTwoTaps() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 10))
        _ = watch.saw(sighting(1, 0, wave: 11))
        watch.tapped(after: .enabled)
        #expect(watch.due != nil && watch.wantsLook(wave: 11, glimpses: true))
        watch.tapped(after: .enabled)
        #expect(watch.due == nil)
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
        #expect(!watch.wantsLook(wave: 11, glimpses: true))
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
