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
    @Test func aSecondWindSpentBeforeWatchingIsActedOnOnceDemonModeIsReadAtNought() {
        var watch = DemonWatch()
        // The first reading missed the Demon Mode row: Second Wind is already 1.
        _ = watch.saw(sighting(1, nil, wave: 400))
        #expect(watch.due == nil)
        // Demon Mode read at last, at 0: it is still there to use.
        _ = watch.saw(sighting(1, 0, wave: 401))
        #expect(watch.due?.secondWind == 1 && watch.armed)
    }

    @Test func aSecondWindTakenBackAsAMisreadLeavesDemonModeNotDue() {
        var watch = DemonWatch()
        _ = watch.saw(sighting(0, 0, wave: 299))
        _ = watch.saw(sighting(1, 0, wave: 300))
        #expect(watch.due != nil)
        // Three readings say 0: the 1 was the misread.
        for wave in 301...303 { _ = watch.saw(sighting(0, 0, wave: wave)) }
        #expect(watch.due == nil && !watch.armed)
        // The real one, later, makes it due as ever.
        _ = watch.saw(sighting(1, 0, wave: 900))
        #expect(watch.due?.wave == 900)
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

    // Second Wind leaves the tower at half its health behind a shield: Demon Mode waits for the
    // first reading under half once the shield is gone.
    @Test func aSecondWindSeenArmsTheWatch() {
        var watch = DemonWatch()
        #expect(watch.saw(sighting(0, 0, wave: 20)).isEmpty)
        #expect(!watch.armed)
        let rises = watch.saw(sighting(1, 0, wave: 21))
        #expect(rises.map(\.name) == ["Second Wind"])
        #expect(watch.due?.why == "second wind seen" && watch.due?.secondWind == 1)
        #expect(watch.armed)
        watch.tapped(after: .disabled)
        #expect(watch.due == nil && !watch.armed)
    }

    @Test func itIsTappedOnlyWithTheTowerUnderHalfItsHealth() {
        var watch = armed()
        #expect(watch.look(button: .enabled, health: bar("6.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("5.00B", "10.00B"), knownMax: "10.00B", healthReadable: true, at: at) == .hold)
        // Overheal is above max, not under half.
        #expect(watch.look(button: .enabled, health: bar("434.98B", "29.95B"), knownMax: "29.95B", healthReadable: true, at: at) == .hold)
        // Exactly half, cut to two decimals, is not under half (Second Wind leaves half of 3.0549B).
        #expect(watch.look(button: .enabled, health: bar("1.52B", "3.05B"), knownMax: "3.05B", healthReadable: true, at: at) == .hold)
        #expect(watch.look(button: .enabled, health: bar("1.52B", "3.05B"), knownMax: "3.05B", healthReadable: true, at: at) == .hold)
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

    /// Second Wind seen at `wave`, with these boss waves read off WAVE INFO.
    private func armedAt(_ wave: Int, bosses: [Int]) -> DemonWatch {
        var watch = DemonWatch()
        for boss in bosses { watch.sawBoss(wave: boss) }
        _ = watch.saw(sighting(0, 0, wave: wave - 1))
        _ = watch.saw(sighting(1, 0, wave: wave))
        return watch
    }

    // T14 (2026-12-11): bosses at 9, 18 ... 54; the W54 boss took the whole 42B buffer and Second
    // Wind fired, seen at W55. The W63 boss is met by tapping as W62 begins, health full.
    @Test func withBossesEveryNineWavesItIsTappedTheWaveBeforeTheNextBoss() {
        var watch = armedAt(55, bosses: [9, 18, 27, 36, 45, 54])
        #expect(watch.nextBossWave(after: 55) == 63)
        let full = bar("42.38B", "6.95B")
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 56) == .hold)
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 61) == .hold)
        #expect(watch.look(button: .enabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 62) == .tap("boss due at wave 63"))
        // Whichever comes first: a dip under half before then still taps.
        var early = armedAt(55, bosses: [36, 45, 54])
        #expect(early.look(button: .enabled, health: bar("2.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 57) == .tap("health 28% (2.00B / 7.00B)"))
        // A disabled button is still waited for.
        var disabled = armedAt(55, bosses: [36, 45, 54])
        #expect(disabled.look(button: .disabled, health: full, knownMax: "6.95B", healthReadable: true, at: at, wave: 62) == .waiting)
    }

    // Second Wind seen on the boss wave itself, or the wave after, meets the boss after that; a
    // boss wave the panel was not read for is stepped over.
    @Test func theNextBossIsTheOneAfterTheSecondWind() {
        #expect(armedAt(63, bosses: [36, 45, 54, 63]).nextBossWave(after: 63) == 72)
        #expect(armedAt(64, bosses: [36, 45, 54]).nextBossWave(after: 64) == 72)
        var missed = armedAt(64, bosses: [36, 45, 54])
        #expect(missed.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 64) == .hold)
        #expect(missed.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 71) == .tap("boss due at wave 72"))
    }

    // The Rush run of 2026-12-11: Wave Skip jumped the W63 boss, so the boss waves seen were 54,
    // 72 and 81 when Second Wind fired at W81 (seen at W82). Two steps of 9 count as one gap.
    @Test func aBossWaveSkippedByWaveSkipStillLeavesTheSpacing() {
        var watch = armedAt(82, bosses: [9, 18, 27, 36, 45, 54, 72, 81])
        #expect(watch.nextBossWave(after: 82) == 90)
        #expect(watch.look(button: .enabled, health: bar("40.00B", "7.00B"), knownMax: "7.00B", healthReadable: true, at: at, wave: 89) == .tap("boss due at wave 90"))
        // A gap that is no step of 9 still sets nothing.
        #expect(armedAt(82, bosses: [54, 72, 80]).nextBossWave(after: 82) == nil)
    }

    @Test func otherSpacingsTournamentsAndTooFewBossesKeepTheHealthRule() {
        let full = bar("40.00B", "7.00B")
        // Bosses every 10 waves (below Tier 14).
        var ten = armedAt(55, bosses: [30, 40, 50])
        #expect(ten.nextBossWave(after: 55) == nil)
        #expect(ten.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at, wave: 59) == .hold)
        // A tournament.
        var tournament = armedAt(55, bosses: [36, 45, 54])
        #expect(tournament.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at, wave: 62, tournament: true) == .hold)
        // Two boss waves are not enough, nor three with one misread among them.
        #expect(armedAt(55, bosses: [45, 54]).nextBossWave(after: 55) == nil)
        #expect(armedAt(55, bosses: [36, 45, 50]).nextBossWave(after: 55) == nil)
        // No wave known.
        var noWave = armedAt(55, bosses: [36, 45, 54])
        #expect(noWave.look(button: .enabled, health: full, knownMax: "7.00B", healthReadable: true, at: at) == .hold)
    }

    @Test func aNewBattleForgetsTheBossWaves() {
        var watch = armedAt(55, bosses: [36, 45, 54])
        watch.newBattle()
        #expect(watch.bossWaves.isEmpty)
        #expect(watch.nextBossWave(after: 0) == nil)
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

extension SharedStateTests {
/// The watch from home, as Home.swift drives it, with the events it writes. It uses the driver's
/// state and the run's folder, so it runs with the other suites that do.
@Suite struct DemonWatchFromHomeTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)

    /// A Second Wind at wave 64, then the watch's start and three seconds of a battle screen with
    /// no Demon Mode button on it, with `cards` as the export said. The kinds of event written.
    private func secondWindWatched(cards: (secondWind: Bool, demonMode: Bool)?) throws -> (kinds: [String], watched: Bool, armedAt: Date?) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let (outBefore, optionsBefore, demonBefore) = (outDir, options, driver.demon)
        defer { (outDir, options, driver.demon) = (outBefore, optionsBefore, demonBefore) }
        outDir = folder
        options.demonOnSecondWind = true
        driver.demon = DemonWatch()
        driver.demon.cards = cards

        _ = driver.demon.saw(sighting(0, 0, wave: 63))
        _ = driver.demon.saw(sighting(1, 0, wave: 64))
        let watched = demonWatchOn
        // Called whatever Home's gate says: neither may start the watch for a card preset without both cards.
        armDemonWatch(first: nil)
        let context = try #require(CGContext(data: nil, width: 642, height: 951, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 642, height: 951))
        let blank = try #require(context.makeImage())
        let pixels = try #require(Pixels(blank))
        let window = GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1)
        for seconds in [0.0, 1.5, 3.0] {
            _ = demonModeFrame(blank, pixels: pixels, health: nil, in: window, at: at.addingTimeInterval(seconds))
        }
        let text = (try? String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8)) ?? ""
        let kinds = text.split(separator: "\n").compactMap { line in
            (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])?["kind"] as? String
        }
        return (kinds, watched, driver.demon.armedAt)
    }

    // The Push preset of 2026-12-08 (Tier 14): Second Wind, no Demon Mode. Its Second Wind at
    // wave 64 armed the watch, which looked for the button for three seconds and gave up.
    @Test func aSecondWindWithNoDemonModeInTheCardPresetStartsNoWatch() throws {
        let push = try secondWindWatched(cards: (secondWind: true, demonMode: false))
        #expect(!push.watched)
        #expect(push.armedAt == nil)
        #expect(!push.kinds.contains("demonModeArmed"))
        #expect(!push.kinds.contains("demonModeTap"))
        // No Second Wind in the preset (a count read wrong): the same.
        let none = try secondWindWatched(cards: (secondWind: false, demonMode: true))
        #expect(!none.watched && none.armedAt == nil && none.kinds.isEmpty)
    }

    @Test func withBothCardsOrNoneKnownTheWatchStartsAsBefore() throws {
        for cards in [(secondWind: true, demonMode: true), nil] as [(secondWind: Bool, demonMode: Bool)?] {
            let run = try secondWindWatched(cards: cards)
            #expect(run.watched)
            // No button for three seconds: given up, and said.
            #expect(run.kinds == ["demonModeArmed", "demonModeTap"])
        }
    }
}
}
