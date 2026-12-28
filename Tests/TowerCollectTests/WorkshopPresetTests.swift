// The Workshop preset switched from the apps (since 2026-12-17): its buttons read off the kept
// picture of the page (Tests/Fixtures/screens/workshop.png, Farm in use), what the guard lets a tap on
// one reach, the export's presets, and the switch itself on a scripted game. None of it needs the game.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let screens = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/screens")

/// A screen's words as `--look` printed them: "0.749,0.845  w0.119  Dissonant" (the middle, up from
/// the bottom as the recogniser gives it, and the width).
private func keptWords(_ name: String) throws -> [Word] {
    let text = try String(contentsOf: screens.appendingPathComponent("\(name).words.txt"), encoding: .utf8)
    return text.split(separator: "\n").compactMap { line in
        guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)),
              let x = Double(m[1]), let y = Double(m[2]), let w = Double(m[3]) else { return nil }
        return Word(text: m[4], box: CGRect(x: x - w / 2, y: y - 0.008, width: w, height: 0.016))
    }
}

private func keptImage(_ name: String) throws -> CGImage { try #require(loadImage(screens.appendingPathComponent("\(name).png").path)) }

private func blank() -> CGImage {
    let context = CGContext(data: nil, width: 642, height: 951, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return context.makeImage()!
}

@Suite struct WorkshopPresetPageTests {
    @Test func thePresetsButtonsAreReadOffThePageLeftToRight() throws {
        #expect(readWorkshopPage(try keptWords("workshop")).presets.map(\.name) == ["Farm", "Dissonant"])
        #expect(readWorkshopPage(try keptWords("workshop-ultimate")).presets.map(\.name) == ["Farm", "Dissonant"])
        // A name of two words is one button's, read as one word or two.
        let two = [Word(text: "WORKSHOP", box: CGRect(x: 0.02, y: 0.892, width: 0.22, height: 0.016)),
                   Word(text: "Preset", box: CGRect(x: 0.18, y: 0.838, width: 0.08, height: 0.016)),
                   Word(text: "3", box: CGRect(x: 0.27, y: 0.838, width: 0.02, height: 0.016)),
                   Word(text: "Farm", box: CGRect(x: 0.72, y: 0.838, width: 0.06, height: 0.016))]
        #expect(readWorkshopPage(two).presets.map(\.name) == ["Preset 3", "Farm"])
        // Not the Workshop: nothing is a preset's button.
        #expect(readWorkshopPage(try keptWords("main-menu")).presets.isEmpty)
    }

    @Test func theOneInUseIsToldByItsGreenEdge() throws {
        let page = readWorkshopPage(try keptWords("workshop")), image = try keptImage("workshop")
        #expect(page.presets.map { workshopPresetChosen($0, in: image) } == [true, false])
        #expect(workshopPresetInUse(page, in: image)?.name == "Farm")
        #expect(workshopPresetInUse(page, in: blank()) == nil)
    }

    @Test func aLookDecidesTheOneTapOrTheEnd() throws {
        let words = try keptWords("workshop"), image = try keptImage("workshop")
        guard case .tap(let button) = workshopPresetStep("Dissonant", words: words, image: image, taps: 0) else { Issue.record("no tap"); return }
        #expect(button.name == "Dissonant" && abs(button.across - 0.749) < 0.01 && abs(button.down - 0.155) < 0.01)
        // Its case is the player's: "farm" is Farm, in use already.
        #expect(workshopPresetStep("farm", words: words, image: image, taps: 0) == .done(.already))
        #expect(workshopPresetStep("Farm", words: words, image: image, taps: 1) == .done(.switched))
        #expect(workshopPresetStep("Preset 3", words: words, image: image, taps: 0) == .done(.unknown(["Farm", "Dissonant"])))
        // Two taps that did not take: no third.
        #expect(workshopPresetStep("Dissonant", words: words, image: image, taps: 2) == .done(.refused))
        // No edge seen at all: which is in use is not known, and nothing is tapped.
        #expect(workshopPresetStep("Dissonant", words: words, image: blank(), taps: 0) == .done(.unsure(["Farm", "Dissonant"])))
        // Not the Workshop: looked at again.
        #expect(workshopPresetStep("Dissonant", words: try keptWords("main-menu"), image: image, taps: 0) == .wait)
    }
}

@Suite struct WorkshopPresetGuardTests {
    private func verdict(_ purpose: WorkshopTapPurpose, _ across: Double, _ down: Double, on given: [Word], _ context: WorkshopTapContext = .workshop) -> Bool {
        let page = readWorkshopPage(given)
        return workshopTapVerdict(purpose, at: (across, down), context: context, page: page, zones: workshopForbiddenZones(given, page: page)).allowed
    }

    @Test func aPresetsButtonIsTappedOnlyOnItsName() throws {
        let page = try keptWords("workshop")
        #expect(verdict(.preset("Dissonant"), 0.749, 0.155, on: page))
        #expect(verdict(.preset("Farm"), 0.251, 0.154, on: page))
        // Another's button, Respec, the coins and the gems, a card's figure, and from a pop-up.
        #expect(!verdict(.preset("Dissonant"), 0.251, 0.154, on: page))
        #expect(!verdict(.preset("Dissonant"), 0.896, 0.101, on: page))
        #expect(!verdict(.preset("Dissonant"), 0.1, 0.061, on: page))
        #expect(!verdict(.preset("Dissonant"), 0.42, 0.06, on: page))
        #expect(!verdict(.preset("Dissonant"), 0.749, 0.30, on: page))
        #expect(!verdict(.preset("Dissonant"), 0.749, 0.155, on: page, .popUp))
        #expect(!verdict(.preset("Preset 3"), 0.749, 0.155, on: page))
        // Respec's whole line is out of reach, wherever a preset's name is read.
        for across in stride(from: 0.80, through: 0.99, by: 0.01) {
            for down in stride(from: 0.08, through: 0.125, by: 0.005) { #expect(!verdict(.preset("Dissonant"), across, down, on: page)) }
        }
    }

    @Test func noTapButAPresetsReachesTheRow() throws {
        let page = try keptWords("workshop")
        let others: [WorkshopTapPurpose] = [.cardName("Damage"), .drag, .closePopUp, .multiplierButton, .navHome, .navWorkshop, .tab(.defense), .weaponIcon("Chain Lightning")]
        for purpose in others {
            for across in stride(from: 0.05, through: 0.95, by: 0.05) { #expect(!verdict(purpose, across, 0.155, on: page), "\(purpose)") }
        }
        // And a preset's tap reaches nothing that buys.
        #expect(workshopTapLeaks(page, context: .workshop, page: readWorkshopPage(page)).isEmpty)
    }
}

@Suite struct WorkshopPresetExportTests {
    /// An export with three upgrades to a tab and five presets, two of them kept.
    private let root: [String: Any] = [
        "WorkshopPresetName": ["Farm", "Dissonant", "Preset 3", "Preset 4", "Preset 5"],
        "CurrentWorkshopPreset": 0,
        "UpgradeWorkshopLevel": [2400, 99, 79],
        "UpgradeWorkshopDefenseLevel": [3409, 0, 99],
        "UpgradeWorkshopUtilityLevel": [149, 149, 149],
        "PresetUpgradeWorkshopLevel": [2400, 99, 79, 3119, 99, 79, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "PresetUpgradeWorkshopDefenseLevel": [3409, 0, 99, 3450, 1054, 99, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        // (As on 2026-12-17: the Dissonant preset keeps no Utility level.)
        "PresetUpgradeWorkshopUtilityLevel": [149, 149, 149, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ]

    @Test func theExportNamesThePresetsAndKeepsEachOnesLevels() {
        let export = parseGameExport(root, path: "", writtenAt: Date())
        #expect(export.workshopPresetNames == ["Farm", "Dissonant", "Preset 3", "Preset 4", "Preset 5"] && export.workshopPreset == "Farm")
        // A slot never saved keeps zeros: it is not offered.
        #expect(export.workshopPresetsSaved == ["Farm", "Dissonant"])
        #expect(export.workshopLevels(ofPreset: "dissonant") == [.attack: [3119, 99, 79], .defense: [3450, 1054, 99], .utility: [0, 0, 0]])
        #expect(export.workshopLevels(ofPreset: "Milestones") == nil)
        // An export with no presets says none.
        #expect(parseGameExport([:], path: "", writtenAt: Date()).workshopPresetsSaved.isEmpty)
    }
}

extension SharedStateTests {
@Suite struct WorkshopPresetSwitchTests {
    // The agent sets a start's presets with a tool of its own, and then starts the capture, which read them from
    // an export of before the switch.
    @Test func whatTheAgentSetForThisStartIsKnownToTheCaptureItThenStarts() {
        let (cardsWas, workshopWas, factsWas) = (cardPresetKnown.withLock { $0 }, workshopSwitched.withLock { $0 }, remoteFacts.withLock { $0 })
        defer {
            cardPresetKnown.withLock { $0 = cardsWas }
            workshopSwitched.withLock { $0 = workshopWas }
            remoteFacts.withLock { $0 = factsWas }
        }
        cardPresetKnown.withLock { $0 = nil }
        workshopSwitched.withLock { $0 = nil }
        takePresetsSetBefore(#"{"cards":"Push","workshop":"Dissonant","at":1800000000000}"#)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(cardPresetKnown.withLock { $0 } == CardPresetKnown(name: "Push", at: at))
        #expect(workshopSwitched.withLock { $0 } == WorkshopSwitched(name: "Dissonant", at: at))
        // An export written before that names the card preset before it; one written after has its own word.
        var export = GameExport(path: "", writtenAt: at.addingTimeInterval(-60))
        export.cardPreset = "Farm"
        #expect(export.withCardsNow().cardPreset == "Push")
        export.writtenAt = at.addingTimeInterval(60)
        #expect(export.withCardsNow().cardPreset == "Farm")
        // Nothing said, or something that is not it, changes nothing.
        cardPresetKnown.withLock { $0 = nil }
        takePresetsSetBefore(nil)
        takePresetsSetBefore("Push")
        takePresetsSetBefore(#"{"cards":"Push"}"#)
        #expect(cardPresetKnown.withLock { $0 } == nil)
    }

    /// The game as far as a switch goes: the main menu (with a battle in hand or not), and the
    /// Workshop page with its preset buttons, the one in use edged green.
    final class FakeWorkshop {
        var names = ["Farm", "Dissonant"]
        var preset = "Farm"
        var atWorkshop = false
        var battleInHand = false
        /// Taps on a preset's button the game does not take.
        var ignores = 0
        var presetTaps = 0
        private let buttons = [0.25, 0.75]

        private func word(_ text: String, _ x: Double, _ down: Double, _ w: Double = 0.08) -> Word {
            Word(text: text, box: CGRect(x: x - w / 2, y: 1 - down - 0.008, width: w, height: 0.016))
        }

        func answer(_ tap: TapRecord?) -> Look {
            if let tap = tap { take(tap) }
            var words: [Word]
            var green: [Double] = []
            if atWorkshop {
                words = [word("7.96B", 0.1, 0.061), word("57", 0.42, 0.06), word("WORKSHOP", 0.134, 0.100, 0.222), word("Respec", 0.895, 0.101),
                         word("ATTACK UPGRADES", 0.301, 0.232, 0.337), word("x1", 0.822, 0.231, 0.031), word("Damage", 0.202, 0.314),
                         word("4.10M", 0.403, 0.300), word("49.60M (", 0.398, 0.340)]
                for (i, name) in names.enumerated() {
                    words.append(word(name, buttons[i], 0.155))
                    if name == preset { green.append(buttons[i]) }
                }
            } else {
                words = [word("7.96B", 0.1, 0.061), word("57", 0.42, 0.06), word("BATTLE", 0.088, 0.1), word("Highest Wave: 4351", 0.502, 0.627, 0.2),
                         word(battleInHand ? "RESUME BATTLE" : "BATTLE", 0.502, 0.817, 0.2), word("Tier 7", 0.5, 0.58), word("Dissonant Run", 0.5, 0.885, 0.15)]
            }
            let (w, h) = (642, 951)
            let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            // The edge of the one in use, as workshop.png has it: 0.127 to 0.131 down.
            context.setFillColor(red: 0.57, green: 0.89, blue: 0.39, alpha: 1)
            for x in green { context.fill(CGRect(x: (x - 0.24) * Double(w), y: (1 - 0.131) * Double(h), width: 0.48 * Double(w), height: 0.004 * Double(h))) }
            return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: w, height: h), pid: 1), image: context.makeImage()!, words: words)
        }

        private func take(_ tap: TapRecord) {
            guard let x = tap.across, let down = tap.down else { return }
            if abs(down - HomeTab.barDown) < 0.01 {
                if abs(x - HomeTab.workshop.across) < 0.02 { atWorkshop = true; return }
                if abs(x - HomeTab.battle.across) < 0.02 { atWorkshop = false; return }
            }
            if atWorkshop, WorkshopLayout.presetsDown.contains(down), let i = buttons.firstIndex(where: { abs($0 - x) < 0.2 }) {
                presetTaps += 1
                if ignores > 0 { ignores -= 1 } else { preset = names[i] }
                return
            }
            Issue.record("a tap on nothing known, at \(x), \(down)")
        }
    }

    /// The globals a switch writes, put back after.
    private func kept<T>(_ body: () throws -> T) rethrows -> T {
        let (asked, facts, switched, next) = (options, remoteFacts.withLock { $0 }, workshopSwitched.withLock { $0 }, driver.nextWorkshop)
        defer {
            options = asked
            remoteFacts.withLock { $0 = facts }
            workshopSwitched.withLock { $0 = switched }
            driver.nextWorkshop = next
        }
        options = Options()
        return try body()
    }

    @Test func theSwitchTapsTheButtonOnceAndGoesBackToTheMainMenu() {
        kept {
            let game = FakeWorkshop()
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { switchWorkshopPresetAtHome("Dissonant") }
            #expect(run.result.said.done && run.result.outcome == .switched && game.preset == "Dissonant" && !game.atWorkshop)
            #expect(game.presetTaps == 1 && run.taps.allSatisfy { $0.purpose == .menu })
            #expect(remoteFacts.withLock { $0.workshopPreset } == "Dissonant" && workshopSwitched.withLock { $0?.name } == "Dissonant")
            // On it already: the page is looked at, and no button tapped.
            let again = withScriptedGame(ScriptedGame(rule: game.answer)) { switchWorkshopPresetAtHome("Dissonant") }
            #expect(again.result.outcome == .already && game.presetTaps == 1)
        }
    }

    @Test func withABattleInHandTheWorkshopIsNotOpened() {
        kept {
            let game = FakeWorkshop()
            game.battleInHand = true
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { switchWorkshopPresetAtHome("Dissonant") }
            #expect(run.result.outcome == .battleInHand && run.taps.isEmpty && game.preset == "Farm")
            #expect(run.result.said.message?.contains("RESUME BATTLE") == true)
        }
    }

    @Test func aNameTheWorkshopDoesNotHaveTapsNoButton() {
        kept {
            let game = FakeWorkshop()
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { switchWorkshopPresetAtHome("Preset 3") }
            #expect(run.result.outcome == .unknown(["Farm", "Dissonant"]) && game.presetTaps == 0 && !game.atWorkshop)
            #expect(run.result.said.message == "The Workshop has no preset named Preset 3 (it has Farm, Dissonant)")
        }
    }

    @Test func aButtonTheGameDoesNotTakeIsTappedTwiceAtMost() {
        kept {
            let game = FakeWorkshop()
            game.ignores = 5
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { switchWorkshopPresetAtHome("Dissonant") }
            #expect(run.result.outcome == .refused && game.presetTaps == 2 && game.preset == "Farm")
            #expect(remoteFacts.withLock { $0.workshopPreset } != "Dissonant")
        }
    }

    @Test func oneAskedForInABattleWaitsForTheMainMenu() {
        kept {
            options.stats = true
            let was = remoteFacts.withLock { $0.tournament }
            defer { remoteFacts.withLock { $0.tournament = was } }
            remoteFacts.withLock { $0.tournament = false }
            _ = takeDriverCommands()
            queueDriverCommand(DriverCommand(name: "setWorkshopPreset", args: RemoteArgs(name: "Dissonant")))
            let game = FakeWorkshop()
            let asked = withScriptedGame(ScriptedGame(rule: game.answer)) { doDriverCommands(at: .battle) }
            #expect(asked.taps.isEmpty && driver.nextWorkshop == "Dissonant" && remoteFacts.withLock { $0.workshopPresetNext } == "Dissonant")
            // At the main menu before the next battle: taken, and forgotten.
            let taken = withScriptedGame(ScriptedGame(rule: game.answer)) { takeWorkshopNext() }
            #expect(taken.result == "The game is on the Workshop preset Dissonant" && game.preset == "Dissonant")
            #expect(driver.nextWorkshop == nil && remoteFacts.withLock { $0.workshopPresetNext } == nil)
            // A tournament's battle: refused, and nothing kept.
            remoteFacts.withLock { $0.tournament = true }
            queueDriverCommand(DriverCommand(name: "setWorkshopPreset", args: RemoteArgs(name: "Farm")))
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { doDriverCommands(at: .battle) }
            #expect(driver.nextWorkshop == nil)
        }
    }

    @Test func anExportWrittenBeforeASwitchHasThePresetSwitchedTosLevels() {
        kept {
            let root: [String: Any] = ["WorkshopPresetName": ["Farm", "Dissonant"], "CurrentWorkshopPreset": 0,
                                       "UpgradeWorkshopLevel": [2400, 99], "PresetUpgradeWorkshopLevel": [2400, 99, 3119, 99]]
            let switchedAt = Date()
            workshopSwitched.withLock { $0 = WorkshopSwitched(name: "Dissonant", at: switchedAt) }
            let before = parseGameExport(root, path: "", writtenAt: switchedAt.addingTimeInterval(-60))
            #expect(before.withWorkshopNow().fromPreset == "Dissonant" && before.withWorkshopNow().export.workshop[.attack] == [3119, 99])
            // One written after it is the game's own word.
            let after = parseGameExport(root, path: "", writtenAt: switchedAt.addingTimeInterval(60))
            #expect(after.withWorkshopNow().fromPreset == nil && after.withWorkshopNow().export.workshop[.attack] == [2400, 99])
            // And with no switch made, every export is its own.
            workshopSwitched.withLock { $0 = nil }
            #expect(before.withWorkshopNow().fromPreset == nil)
        }
    }
}
}
