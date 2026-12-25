// The cards of a Dissonant run (CardLoadout.swift): the Cards screen read from the kept picture of
// it, what is to be changed worked out, and the whole of it worked against a made-up Cards screen
// that does what the game's does: a tap on a card puts it in the preset in use or takes it out.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
private let catalog = try! parseCardCatalog(Data(contentsOf: fixtures.appendingPathComponent("cards/card-catalog.json")))
private let order = catalog.cards.sorted { $0.index < $1.index }.map(\.name)

private func keptWords(_ name: String) throws -> [Word] {
    let text = try String(contentsOf: fixtures.appendingPathComponent("screens/\(name).words.txt"), encoding: .utf8)
    return text.split(separator: "\n").compactMap { line in
        guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)),
              let x = Double(m[1]), let y = Double(m[2]), let w = Double(m[3]) else { return nil }
        return Word(text: m[4], box: CGRect(x: x - w / 2, y: y - 0.008, width: w, height: 0.016))
    }
}

/// A Cards screen that plays by the game's rules, as far as they are known.
final class FakeCards {
    var presets: [String: Set<String>]
    var names = ["Push", "Farm", "DISSONANT"]
    var preset: String
    var slots: Int
    /// How far the list has been moved from its top, in fractions of the window, and how much further
    /// than the drag it goes (it coasts).
    var moved = 0.0
    var coasts = 1.0
    /// A drag the game does not take, once.
    var ignoresADrag = false
    /// The cards the player has: the list shows no other.
    var owned = order
    /// Cards that stand in the list and take no tap.
    var locked: Set<String> = []
    /// Another preset is in use from the next tap on a card on: what must never be tapped into.
    var turnsTo: String? = nil
    var atCards = false
    init(_ presets: [String: Set<String>], preset: String, slots: Int) { (self.presets, self.preset, self.slots) = (presets, preset, slots) }

    /// The last row comes to rest as it does in cards-end.
    private var most: Double { max(0, 0.577 + Double((owned.count + 4) / 5 - 1) * CardPlace.row - 0.729) }
    private func word(_ text: String, _ x: Double, _ down: Double) -> Word { Word(text: text, box: CGRect(x: x - 0.04, y: 1 - down - 0.006, width: 0.08, height: 0.012)) }
    private let buttons = [0.185, 0.341, 0.813]
    private func place(_ i: Int) -> (x: Double, down: Double) { (CardPlace.columns[i % 5], 0.577 + Double(i / 5) * CardPlace.row - moved) }

    func answer(_ tap: TapRecord?) -> Look {
        if let tap = tap { take(tap) }
        var words = [word("7.96B", 0.1, 0.061), word("57", 0.42, 0.06), word(atCards ? "CARDS" : "BATTLE", 0.088, 0.1)]
        var green: [(x: Double, down: Double, w: Double, h: Double)] = []
        if atCards {
            words += [word("BUY NEW", 0.184, 0.159), word("ACTIVE", 0.499, 0.294), word("\(presets[preset]!.count)/\(slots)", 0.5, 0.317), word("INVENTORY", 0.5, 0.531)]
            for (i, name) in names.enumerated() {
                words.append(word(name, buttons[i], 0.249))
                if name == preset { green.append((buttons[i], 0.227, 0.14, 0.004)) }
            }
            for (i, name) in owned.enumerated() {
                let at = place(i)
                // Cut by the list's top edge, a name reads as anything; under the bar, not at all.
                if at.down > 0.54, at.down < 0.91 { words.append(word(at.down < 0.56 ? "DeIIViI PUuE" : name, at.x, at.down)) }
                let tick = at.down + CardPlace.tick.below
                if presets[preset]!.contains(name), tick > 0.56, tick < 0.90 { green.append((at.x + CardPlace.tick.across, at.down + CardPlace.tick.below, 0.03, 0.025)) }
            }
        } else {
            words += [word("Highest Wave: 4351", 0.502, 0.627), word("BATTLE", 0.502, 0.817), word("Tier 7", 0.5, 0.58), word("Dissonant Run", 0.5, 0.885)]
        }
        let (w, h) = (642, 951)
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0.25, green: 0.75, blue: 0.37, alpha: 1)
        for g in green { context.fill(CGRect(x: (g.x - g.w / 2) * Double(w), y: (1 - g.down - g.h / 2) * Double(h), width: g.w * Double(w), height: g.h * Double(h))) }
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: w, height: h), pid: 1), image: context.makeImage()!, words: words)
    }

    private func take(_ tap: TapRecord) {
        guard let x = tap.across, let down = tap.down else { return }
        if tap.kind == "drag" {
            if ignoresADrag { ignoresADrag = false; return }
            let by = tap.by ?? 0
            moved = min(most, max(0, moved + by * coasts))
            return
        }
        if abs(down - HomeTab.barDown) < 0.01 { atCards = abs(x - HomeTab.cards.across) < 0.02; moved = 0; return }
        if let i = buttons.firstIndex(where: { abs($0 - x) < 0.05 }), abs(down - 0.249) < 0.02 { preset = names[i]; return }
        for (i, name) in owned.enumerated() {
            let at = place(i)
            guard abs(at.x - x) < 0.08, (at.down - 0.01...at.down + 0.14).contains(down) else { continue }
            if !locked.contains(name) {
                if presets[preset]!.contains(name) { presets[preset]!.remove(name) } else if presets[preset]!.count < slots { presets[preset]!.insert(name) }
            }
            if let other = turnsTo { preset = other; turnsTo = nil }
            return
        }
        Issue.record("a tap on nothing known, at \(x), \(down)")
    }
}

@Suite struct CardsScreenTests {
    @Test func theKeptScreensCardsAreReadWithTheirTicks() throws {
        let image = try #require(loadImage(fixtures.appendingPathComponent("screens/cards.png").path))
        let screen = try #require(readCardsScreen(try keptWords("cards"), image, catalog: catalog))
        #expect(screen.preset == "Farm")
        #expect(screen.slots?.taken == 17 && screen.slots?.of == 17)
        #expect(screen.cards.filter { $0.inUse == true }.map(\.name) == ["Extra Defense", "Free Upgrades", "Extra Orb", "Plasma Cannon", "Critical Coin", "Wave Skip", "Recovery Package Chance"])
        #expect(screen.cards.filter { $0.inUse == false }.map(\.name) == ["Fortress", "Intro Sprint", "Land Mine Stun"])
    }

    /// The list looked through on 2026-12-15: its top, its fifth and sixth rows, and its end.
    @Test(arguments: [
        ("cards-top", ["Damage", "Attack Speed", "Health", "Health Regen", "Range", "Cash", "Coins", "Slow Aura", "Critical Chance", "Enemy Balance"],
         ["Damage", "Attack Speed", "Health", "Cash", "Coins", "Critical Chance", "Enemy Balance"]),
        ("cards-middle", ["Demon Mode", "Energy Shield", "Wave Accelerator", "Berserker", "Ultimate Crit", "Nuke"], ["Wave Accelerator", "Berserker"]),
        ("cards-end", ["Nuke"], []),
    ]) func theListIsReadWhereverItStands(name: String, shown: [String], ticked: [String]) throws {
        let image = try #require(loadImage(fixtures.appendingPathComponent("screens/\(name).png").path))
        let screen = try #require(readCardsScreen(try keptWords(name), image, catalog: catalog))
        #expect(screen.preset == "Farm" && screen.slots?.taken == 17)
        #expect(screen.cards.map(\.name) == shown)
        #expect(screen.cards.filter { $0.inUse == true }.map(\.name) == ticked)
        // Only a name low on the screen has its tick out of sight.
        #expect(screen.cards.allSatisfy { $0.inUse != nil || $0.down > 0.75 })
    }

    @Test func aScreenWithNoInventoryIsNotTheCardsScreen() throws {
        let image = try #require(loadImage(fixtures.appendingPathComponent("screens/main-menu.png").path))
        #expect(readCardsScreen(try keptWords("main-menu"), image, catalog: catalog) == nil)
    }

    @Test func aNameALetterOffIsStillItsCardAndAShortOneIsNotAnothers() {
        #expect(cardNamed("Recovery Package Chance", in: catalog)?.name == "Recovery Package Chance")
        #expect(cardNamed("Plasrna Cannon", in: catalog)?.name == "Plasma Cannon")
        #expect(cardNamed("Cash", in: catalog)?.name == "Cash")
        #expect(cardNamed("Max", in: catalog) == nil)
        #expect(cardNamed("29/32", in: catalog) == nil)
        for name in order { #expect(cardNamed(name, in: catalog)?.name == name) }
    }

    @Test func theFirstCardsThePlayerHasFillTheSlots() {
        let has = ["Health": true, "Damage": true, "Cash": false, "Coins": false]
        let changes = cardChanges(wanted: ["Health", "Nuke", "Cash", "Coins"], inUse: has, slots: 2)
        #expect(changes.out == ["Damage"] && changes.put == ["Cash"] && changes.missing == ["Nuke"])
    }
}

extension SharedStateTests {
@Suite struct CardLoadoutTests {
    private let wanted = ["Health", "Slow Aura", "Extra Orb", "Second Wind"]
    private func game(_ dissonant: Set<String>, in preset: String = "DISSONANT", slots: Int = 4) -> FakeCards {
        let game = FakeCards(["Push": ["Damage"], "Farm": ["Coins", "Cash"], "DISSONANT": dissonant], preset: preset, slots: slots)
        game.atCards = true
        return game
    }

    @Test func onlyTheCardsThatDifferAreTappedAndEachOnce() {
        let cards = game(["Damage", "Health", "Range", "Second Wind"])
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted), catalog: catalog) }
        #expect(run.result.done && run.result.missing.isEmpty)
        #expect(Set(run.result.out) == ["Damage", "Range"] && Set(run.result.put) == ["Slow Aura", "Extra Orb"])
        #expect(cards.presets["DISSONANT"] == Set(wanted))
        #expect(run.taps.filter { $0.purpose == .card }.count == 4)
        // Under the INVENTORY heading and over the bottom bar, every one; and nothing else but drags.
        #expect(run.taps.filter { $0.purpose == .card }.allSatisfy { ($0.down ?? 0) > 0.55 && ($0.down ?? 1) < CardPlace.barTop })
        #expect(run.taps.allSatisfy { $0.purpose == .card || $0.purpose == .list })
        #expect(cards.presets["Farm"] == ["Coins", "Cash"] && cards.presets["Push"] == ["Damage"])
    }

    @Test(arguments: [0.6, 1.0, 1.6, 2.4]) func everyRowIsReadHoweverFarTheListCoasts(coasts: Double) throws {
        let has: Set<String> = ["Damage", "Cash", "Extra Defense", "Land Mine Stun", "Second Wind", "Ultimate Crit", "Nuke"]
        let cards = game(has, slots: 7)
        cards.owned = order.filter { $0 != "Area of Effect" }
        cards.coasts = coasts
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { surveyCards(preset: "DISSONANT", catalog: catalog) }
        let read = try #require(run.result)
        #expect(Set(read.inUse.keys) == Set(cards.owned) && Set(read.inUse.filter(\.value).keys) == has && read.slots == 7)
        // And each can be brought back to and tapped, the ends of the list among them.
        let wanted = ["Damage", "Attack Speed", "Wave Skip", "Second Wind", "Demon Mode", "Berserker", "Nuke"]
        let set = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted), catalog: catalog) }
        #expect(set.result.done && cards.presets["DISSONANT"] == Set(wanted), "\(set.result)")
        #expect(set.taps.filter { $0.purpose == .card }.count == 8)
    }

    @Test func aDragTheGameDidNotTakeIsNotTheListsEnd() {
        let cards = game(Set(wanted))
        cards.ignoresADrag = true
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { surveyCards(preset: "DISSONANT", catalog: catalog) }
        #expect(run.result?.inUse.count == order.count)
    }

    @Test func aListWithATickMissingIsNotTakenAsRead() {
        // A card in use that the list does not show: the slots taken are one more than the ticks.
        let cards = game(Set(wanted))
        cards.owned = order.filter { $0 != "Extra Orb" }
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: ["Health", "Cash"]), catalog: catalog) }
        #expect(!run.result.done && !run.taps.contains { $0.purpose == .card })
    }

    @Test func cardsThatAreRightAreNotTapped() {
        let cards = game(Set(wanted))
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted), catalog: catalog) }
        #expect(run.result.done && !run.taps.contains { $0.purpose == .card })
    }

    @Test func noCardIsTappedWithAnotherPresetInUse() {
        let cards = game([], in: "Farm")
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted), catalog: catalog) }
        #expect(!run.result.done && run.result.why == "the cards could not be read with DISSONANT in use")
        #expect(!run.taps.contains { $0.purpose == .card })
        // In use at first, and another's after a tap: that is the last.
        let turning = game(["Damage", "Range"])
        turning.turnsTo = "Farm"
        let stopped = withScriptedGame(ScriptedGame(rule: turning.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted), catalog: catalog) }
        #expect(!stopped.result.done && stopped.taps.filter { $0.purpose == .card }.count == 1)
        #expect(turning.presets["Farm"] == ["Coins", "Cash"])
    }

    @Test func aCardThatWillNotGoInIsTappedOnceAndTheNextInLineTakesItsSlot() {
        let cards = game(["Damage"])
        cards.locked = ["Extra Orb"]
        let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { equipCards(CardSet(preset: "DISSONANT", equip: wanted + ["Death Ray"]), catalog: catalog) }
        #expect(run.result.done && run.result.missing == ["Extra Orb"])
        #expect(cards.presets["DISSONANT"] == ["Health", "Slow Aura", "Second Wind", "Death Ray"])
        // Damage out, three in, the refused one once, and the one in its place.
        #expect(run.taps.filter { $0.purpose == .card }.count == 6)
    }

    // MARK: At the main menu

    /// A presets file and a place for the preset to go back to, for the length of a test.
    private func withFiles<T>(_ body: () throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cardsBeforeInATest = folder.appendingPathComponent("cards-before.json").path
        defer { cardsBeforeInATest = nil; try? FileManager.default.removeItem(at: folder) }
        return try body()
    }

    @Test func aUsualBattleGoesBackToTheCardsBeforeTheDissonantRuns() throws {
        try withFiles {
            keepCardsBefore(CardsBefore(from: "Farm", to: "DISSONANT"))
            let cards = game(Set(wanted))
            cards.atCards = false
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: nil) }
            #expect(run.result && cards.preset == "Farm" && !cards.atCards)
            #expect(cardsBefore() == nil)
            #expect(run.taps.allSatisfy { $0.purpose == .menu })
            // And once: the next battle finds nothing to go back to, and taps nothing.
            let next = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: nil) }
            #expect(!next.result && next.taps.isEmpty)
        }
    }

    @Test func cardsThePlayerHasChangedSinceAreLeftAsTheyAre() throws {
        try withFiles {
            keepCardsBefore(CardsBefore(from: "Farm", to: "DISSONANT"))
            let cards = game([], in: "Push")
            cards.atCards = false
            _ = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: nil) }
            #expect(cards.preset == "Push" && cardsBefore() == nil)
        }
    }

    @Test func aPresetChosenByThePlayerIsNotGoneBackFrom() throws {
        try withFiles {
            keepCardsBefore(CardsBefore(from: "Farm", to: "DISSONANT"))
            let cards = game([])
            cards.atCards = false
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { switchCardPresetAtHome("Push") }
            #expect(run.result.done && cards.preset == "Push" && cardsBefore() == nil)
        }
    }

    @Test func aTournamentIsPlayedWithTheCardsAskedForWithItAndTheFarmGoesBackToItsOwn() throws {
        let (next, facts, asked) = (driver.nextCards, remoteFacts.withLock { $0 }, options)
        defer { driver.nextCards = next; remoteFacts.withLock { $0 = facts }; options = asked }
        options = Options()
        try withFiles {
            driver.nextCards = "Push"
            remoteFacts.withLock { ($0.cardPreset, $0.cardPresetNext) = ("Farm", "Push") }
            let cards = game([], in: "Farm")
            cards.atCards = false
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { takePresetsForTournament() }
            #expect(cards.preset == "Push" && !cards.atCards && driver.nextCards == nil && remoteFacts.withLock { $0.cardPresetNext } == nil)
            #expect(run.taps.allSatisfy { $0.purpose == .menu })
            #expect(cardsBefore() == CardsBefore(from: "Farm", to: "Push", after: "a tournament"))
            // The farm after it is a usual battle from the main menu.
            _ = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: nil) }
            #expect(cards.preset == "Farm" && cardsBefore() == nil)
            // None asked for: nothing is tapped, and there is nothing to go back to.
            let none = withScriptedGame(ScriptedGame(rule: cards.answer)) { takePresetsForTournament() }
            #expect(none.taps.isEmpty && cardsBefore() == nil)
        }
    }

    @Test func cardsAskedForThatTheGameDoesNotHaveAreForgottenAndSaid() throws {
        let (next, facts, asked) = (driver.nextCards, remoteFacts.withLock { $0 }, options)
        defer { driver.nextCards = next; remoteFacts.withLock { $0 = facts }; options = asked }
        options = Options()
        try withFiles {
            driver.nextCards = "Gone"
            remoteFacts.withLock { $0.cardPreset = "Farm" }
            let cards = game([], in: "Farm")
            cards.atCards = false
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { takeCardsNext() }
            #expect(run.result?.done == false && cards.preset == "Farm" && driver.nextCards == nil)
            // There is nothing to go back to from a tournament whose cards were not set.
            driver.nextCards = "Gone"
            _ = withScriptedGame(ScriptedGame(rule: cards.answer)) { takePresetsForTournament() }
            #expect(cardsBefore() == nil && cards.preset == "Farm")
        }
    }

    @Test func aPresetsCardsArePutInWhenAskedAndThePresetInUseIsTakenAgain() throws {
        try withFiles {
            let cards = game([], in: "Farm", slots: 2)
            cards.atCards = false
            let push = UpgradePreset(name: "Push", cards: CardSet(preset: "Push", equip: ["Health", "Slow Aura"]))
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { setCards(of: push, catalog: catalog) }
            #expect(run.result?.done == true && cards.presets["Push"] == ["Health", "Slow Aura"])
            // The farm's own cards are as they were, and the farm's preset is in use again.
            #expect(cards.preset == "Farm" && cards.presets["Farm"] == ["Coins", "Cash"] && !cards.atCards)
            // Nothing waits to be gone back from: this was no Dissonant run's set-up.
            #expect(cardsBefore() == nil)
            // A preset that names no cards taps nothing.
            let none = withScriptedGame(ScriptedGame(rule: cards.answer)) { setCards(of: UpgradePreset(name: "Farm"), catalog: catalog) }
            #expect(none.result == nil && none.taps.isEmpty)
        }
    }

    @Test func aDissonantRunsCardsAreSetAndThePresetBeforeKept() throws {
        // (The tables ./capture writes, where they are: prepareCards reads them itself.)
        guard cardCatalog != nil, (try? loadUpgradeTable()) != nil else { return }
        let was = options
        defer { options = was }
        try withFiles {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json")
            try Data(#"{ "No attack": { "dissonant": "attack", "cards": { "preset": "DISSONANT", "equip": ["Health", "Slow Aura"] }, "buy": [] } }"#.utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            options.upgradePresets = file.path
            let cards = game(["Damage"], in: "Farm", slots: 2)
            cards.atCards = false
            let run = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: "attack") }
            #expect(run.result && cards.preset == "DISSONANT" && !cards.atCards)
            #expect(cards.presets["DISSONANT"] == ["Health", "Slow Aura"])
            #expect(cardsBefore() == CardsBefore(from: "Farm", to: "DISSONANT"))
            // Again, from the Dissonant preset itself: Farm is still what is gone back to.
            _ = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: "attack") }
            #expect(cardsBefore()?.from == "Farm")
            // A kind with no cards of its own: nothing is touched.
            let other = withScriptedGame(ScriptedGame(rule: cards.answer)) { prepareCards(dissonant: "defense") }
            #expect(!other.result && other.taps.isEmpty)
        }
    }
}
}
