// The perks a battle is played with (PerkLoadout.swift): what a preset may say of them, what the game's
// export says it has, and what is to be changed.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
private let catalog = try! parsePerkCatalog(Data(contentsOf: fixtures.appendingPathComponent("cards/perk-catalog.json")))
private let coins = "x1.80 Coins, but Tower Max Health -70%", regen = "Tower Health Regen x8.00, but Tower Max Health -60%"
private let slow = "Enemies Speed -40%, but Enemies Damage x2.5", halfHealth = "Enemies Have -50% Health, but Tower Health Regen and Lifesteal -90%"
private let waves = "Perk Wave Requirement -20.00%", percent = "Defense Percent +4.00%", health = "x1.20 Max Health"

/// The account's own on 2026-12-24 (perk 29 left out: the kept catalog is older than The Dome's).
private let farm = PerkChoices(banned: [47, 45], order: [41, 10, 24, 3, 0, 9, 42, 8, 12, 1, 4, 6, 7, 11, 13, 20, 21, 22, 23, 25, 26, 27, 28, 43, 44, 46, 5, 14, 40, 49, 48, 2, 47, 45], banSlots: 2, rankSlots: 7)

private func preset(_ perks: String) throws -> PerkSet? {
    try parsePresets(Data(#"{ "Farm": { "perks": \#(perks), "buy": [] } }"#.utf8), table: UpgradeTable(upgrades: [], source: ""), perks: catalog)["Farm"]?.perks
}
private func refusal(_ perks: String) -> String? {
    do { _ = try preset(perks); return nil } catch { return "\(error)" }
}

@Suite struct PerkSetTests {
    @Test func aPresetSaysItsPerksByTheCatalogsNamesOrTheGamesFigures() throws {
        let set = try #require(try preset(#"{ "ban": ["\#(coins)", "tower health regen x8.08, but tower max health -60%"], "rank": ["\#(waves)", "x1.31 max health"], "why": "depth" }"#))
        #expect(set == PerkSet(ban: [coins, regen], rank: [waves, health]))
        #expect(try parsePresets(Data(#"{ "Farm": { "buy": [] } }"#.utf8), table: UpgradeTable(upgrades: [], source: ""), perks: catalog)["Farm"]?.perks == nil)
    }

    @Test func aPerkUnknownTwiceOrBothBannedAndRankedIsRefused() {
        #expect(refusal(#"{ "ban": ["Free Lunch"] }"#)?.contains("no perk is called \"Free Lunch\"") == true)
        #expect(refusal(#"{ "rank": ["\#(health)", "\#(health)"] }"#)?.contains("there twice") == true)
        #expect(refusal(#"{ "ban": ["\#(coins)"], "rank": ["\#(coins)"] }"#)?.contains("both banned and ranked") == true)
        #expect(refusal(#"{ "bans": ["\#(coins)"] }"#)?.contains("each a list of names") == true)
        #expect(refusal("{}")?.contains("names no perk") == true)
    }

    @Test func theExportSaysThePerksOfThePresetInUse() throws {
        var labs = Array(repeating: 0, count: 160)
        (labs[87], labs[153]) = (2, 7)
        let root: [String: Any] = ["CurrentPerkPreset": 1, "AutoPickPerk": true, "PerkPresets": [
            ["AutoPickOrder": [1, 2], "BannedPerkIndices": [3, -1]], ["AutoPickOrder": [41, 10, 0], "BannedPerkIndices": [47, 45, -1, -1]]]]
        #expect(perkChoicesOf(root, labs: labs) == PerkChoices(banned: [47, 45], order: [41, 10, 0], banSlots: 2, rankSlots: 7))
        #expect(perkChoicesOf([:], labs: labs) == nil)
    }

    @Test func onlyAsManyAreBannedAndRankedAsTheLabsAllow() {
        let wanted = PerkSet(ban: [halfHealth, coins, regen, slow], rank: [waves, percent, health, "Lifesteal x2.50, but Knockback Force -70%", "x1.15 Damage", "Orbs +1", "Increase Max Game Speed by +1.00", "Spotlight Damage Bonus x1.5"])
        let two = perkChanges(wanted: wanted, now: farm, catalog: catalog)
        #expect(two.out == [47, 45] && two.put == [42, 41])
        #expect(two.moves.map(\.perk) == [10, 9, 0, 49, 1, 7, 12] && two.moves.map(\.to) == [0, 1, 2, 3, 4, 5, 6])
        var more = farm
        (more.banSlots, more.rankSlots) = (3, 8)
        let three = perkChanges(wanted: wanted, now: more, catalog: catalog)
        #expect(three.out == [45] && three.put == [42, 41])
        #expect(three.moves.last == PerkMove(perk: 28, to: 7))
    }

    @Test func aRankingMovedAsSaidComesOutAsWantedAndIsThenLeftAlone() {
        let wanted = PerkSet(ban: [regen, slow], rank: [waves, coins, "Increase Max Game Speed by +1.00", "Golden Tower Bonus x1.5", "x1.15 All Coin Bonuses", percent, health])
        var now = farm
        let changes = perkChanges(wanted: wanted, now: now, catalog: catalog)
        #expect(changes.out.isEmpty && changes.put.isEmpty)
        for move in changes.moves {
            now.order.removeAll { $0 == move.perk }
            now.order.insert(move.perk, at: move.to)
        }
        #expect(Array(now.order.prefix(7)) == [10, 41, 12, 24, 3, 9, 0] && now.order.count == farm.order.count)
        #expect(perkChanges(wanted: wanted, now: now, catalog: catalog).none)
    }

    @Test func aListLeftOutLeavesTheGamesAsItIs() {
        #expect(perkChanges(wanted: PerkSet(rank: [coins, waves]), now: farm, catalog: catalog).none)
        #expect(perkChanges(wanted: PerkSet(ban: [slow, regen]), now: farm, catalog: catalog).none)
    }
}

private func keptWords(_ name: String) throws -> [Word] {
    let text = try String(contentsOf: fixtures.appendingPathComponent("screens/\(name).words.txt"), encoding: .utf8)
    return text.split(separator: "\n").compactMap { line in
        guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)),
              let x = Double(m[1]), let y = Double(m[2]), let w = Double(m[3]) else { return nil }
        return Word(text: m[4], box: CGRect(x: x - w / 2, y: y - 0.008, width: w, height: 0.016))
    }
}

@Suite struct PerksBoxTests {
    @Test func theBannedPerksStandOverTheOthers() throws {
        let box = try #require(readPerksBox(try keptWords("perks-ban"), catalog: catalog))
        #expect(box.tab == .ban)
        #expect(box.rows.filter(\.banned).map(\.perk) == [47, 45])
        #expect(box.rows.filter { !$0.banned }.map(\.perk) == [0, 1, 2, 3])
    }

    @Test func theRankingIsReadFromTheTopWithTheNumbersThatWentUnread() throws {
        let box = try #require(readPerksBox(try keptWords("perks-auto-pick"), catalog: catalog))
        #expect(box.tab == .ranking)
        // (The kept catalog has no Dome, which stood eighth: its row is not named.)
        #expect(Array(box.rows.prefix(7)).map(\.perk) == [41, 10, 24, 3, 0, 9, 42])
        #expect(Array(box.rows.prefix(7)).map(\.rank) == [1, 2, 3, 4, 5, 6, 7])
        #expect(box.rows.dropFirst(7).map(\.perk) == [8, 12, 1, 4] && box.rows.dropFirst(7).map(\.rank) == [9, 10, 11, 12])
    }

    @Test func theBanSlotsAreCountedWithTheEmptyOnes() throws {
        let three = try #require(readPerksBox(try keptWords("perks-ban-three"), catalog: catalog)), empty = try #require(readPerksBox(try keptWords("perks-ban-empty"), catalog: catalog))
        #expect(three.slots == 3 && three.rows.filter(\.banned).map(\.perk) == [47, 45, 44])
        #expect(empty.slots == 3 && empty.rows.filter(\.banned).map(\.perk) == [47, 45])
        #expect(try readPerksBox(keptWords("perks-ban"), catalog: catalog)?.slots == 2)
        // One that went unread is not an empty one.
        #expect(readPerksBox(try keptWords("perks-ban-empty").filter { !$0.text.hasPrefix("Empty") }, catalog: catalog)?.slots == nil)
    }

    @Test func theBannedPerksHaveATickInTheListAndTheOthersNone() throws {
        let box = try #require(readPerksBox(try keptWords("perks-ban-end"), catalog: catalog))
        let pixels = try #require(loadImage(fixtures.appendingPathComponent("screens/perks-ban-end.png").path).flatMap { Pixels($0) })
        #expect(box.slots == nil && !box.atHead && box.rows.allSatisfy { !$0.banned })
        let whole = box.rows.filter { PerksBox.sight.contains($0.down) }
        #expect(whole.map(\.perk) == [43, 44, 45, 46, 47, 48, 49])
        for row in whole {
            let share = tickShare(pixels, across: PerksBox.tick.across, down: row.down + PerksBox.tick.below)
            #expect([44, 45, 47].contains(row.perk) ? share > 0.12 : share < 0.02, "\(row.perk): \(share)")
        }
    }

    @Test func thePerksRankedAreThoseOverTheLine() throws {
        let top = try #require(readPerksBox(try keptWords("perks-order"), catalog: catalog)), lower = try #require(readPerksBox(try keptWords("perks-order-lower"), catalog: catalog))
        #expect(top.slots == 7 && Array(top.rows.prefix(7)).map(\.perk) == [41, 10, 24, 3, 12, 0, 9])
        #expect(top.rows.first { $0.perk == 42 }?.rank == 8)
        #expect(lower.slots == nil && lower.rows.first { $0.perk == 49 }?.rank == 30 && lower.rows.first { $0.perk == 28 }?.rank == 24)
    }

    @Test func anotherScreenIsNotTheBox() throws {
        for name in ["main-menu", "settings", "cards"] { #expect(readPerksBox(try keptWords(name), catalog: catalog) == nil, "\(name)") }
    }
}

// MARK: - The box worked

/// A main menu and its PERKS box that play by the game's rules, as they were learned on 2026-12-24.
private final class FakePerks {
    var banned: [Int], order: [Int], slots: Int, ranks: Int
    var isOpen = false
    /// The tab last shown is the one it opens on, and each list stands where it was left.
    var tab = PerksBox.Tab.ranking { didSet { (moved, left) = (left, moved) } }
    var battleInHand = false
    /// How far each list has been scrolled.
    private var moved = 0.0, left = 0.0
    /// The Ban Perks list left at its end, as it was on 2026-12-24.
    func leaveTheBansAtTheirEnd() {
        let was = tab
        if tab != .ban { tab = .ban }
        moved = most
        if was != .ban { tab = was }
    }
    /// Perks whose taps, or drags, do nothing.
    var stuck: Set<Int> = []
    /// The box closes by itself at the next tap on a perk.
    var closesAtATap = false
    /// How many rows short of the top a row held at the edge comes down.
    var short = 1
    init(banned: [Int], order: [Int], slots: Int = 3, ranks: Int = 7) { (self.banned, self.order, self.slots, self.ranks) = (banned, order, slots, ranks) }

    private var all: [Int] { order.sorted() }
    private func name(_ perk: Int) -> String { catalog.perk(index: perk)!.name }
    private func slotDown(_ i: Int) -> Double { 0.337 + Double(i) * PerksBox.slot - moved }
    private var availableDown: Double { 0.265 + 0.0475 + Double(slots) * PerksBox.slot - moved }
    private func listDown(_ i: Int) -> Double { availableDown + 0.069 + Double(i) * PerksBox.listed }
    private func rankDown(_ i: Int) -> Double { 0.28 + Double(i) * PerksBox.row + (i >= ranks ? 0.043 : 0) - moved }
    private var most: Double { max(0, (tab == .ban ? listDown(all.count - 1) : rankDown(order.count - 1)) + moved - 0.89) }

    private func words(_ text: String, _ x: Double, _ down: Double) -> [Word] {
        // A long name is written over two lines.
        let parts = text.components(separatedBy: ", but ")
        let lines = parts.count == 2 ? [parts[0] + ", but", parts[1]] : [text]
        return lines.enumerated().map { i, line in
            Word(text: line, box: CGRect(x: x - 0.2, y: 1 - (down + (lines.count == 2 ? Double(i) * 0.024 - 0.012 : 0)) - 0.008, width: 0.4, height: 0.016))
        }
    }
    private func word(_ text: String, _ x: Double, _ down: Double) -> Word { Word(text: text, box: CGRect(x: x - 0.05, y: 1 - down - 0.008, width: 0.1, height: 0.016)) }

    func answer(_ tap: TapRecord?) -> Look {
        if let tap = tap { take(tap) }
        var shown: [Word] = [], green: [(x: Double, down: Double)] = []
        func inSight(_ down: Double) -> Bool { down > 0.262 && down < 0.915 }
        if isOpen {
            shown = [word("PERKS", 0.5, 0.113), word("First Perks", 0.331, 0.172), word("Ban Perks", 0.499, 0.172), word("Auto Pick", 0.667, 0.172)]
            if tab == .ban {
                shown.append(word("Select perks to never show up on perk choices", 0.5, 0.225))
                if inSight(0.265 - moved) { shown.append(word("Selected Perks", 0.499, 0.265 - moved)) }
                if inSight(availableDown) { shown.append(word("Available Perks", 0.5, availableDown)) }
                for i in 0..<slots where inSight(slotDown(i)) { shown += i < banned.count ? words(name(banned[i]), 0.555, slotDown(i)) : [word("Empty Slot", 0.5, slotDown(i))] }
                for (i, perk) in all.enumerated() where inSight(listDown(i)) {
                    shown += words(name(perk), 0.5, listDown(i))
                    if banned.contains(perk) { green.append((PerksBox.tick.across, listDown(i) + PerksBox.tick.below)) }
                }
            } else {
                shown.append(word("Select the order tor auto picking perks", 0.499, 0.225))
                let line = 0.28 + Double(ranks) * PerksBox.row - 0.004 - moved
                if inSight(line) { shown.append(word("/ Rankings Unlocked", 0.498, line)) }
                for (i, perk) in order.enumerated() where inSight(rankDown(i)) {
                    shown += words(name(perk), 0.5, rankDown(i))
                    // (1, 3 and 6 went unread on the game.)
                    if ![0, 2, 5].contains(i) { shown.append(word("\(i + 1)", 0.803, rankDown(i))) }
                }
            }
        } else {
            shown = [word("7.96B", 0.1, 0.061), word("57", 0.42, 0.06), word("BATTLE", 0.088, 0.1), word("Highest Wave: 4351", 0.502, 0.627),
                     word(battleInHand ? "RESUME BATTLE" : "BATTLE", 0.502, 0.817), word("Tier 7", 0.5, 0.58), word("Dissonant Run", 0.5, 0.885)]
        }
        let (w, h) = (642, 951)
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0.45, green: 0.9, blue: 0.4, alpha: 1)
        for g in green { context.fill(CGRect(x: (g.x - 0.02) * Double(w), y: (1 - g.down - 0.012) * Double(h), width: 0.04 * Double(w), height: 0.024 * Double(h))) }
        if isOpen, let mark = Self.mark { context.draw(mark, in: CGRect(x: 480, y: h - 134, width: 60, height: 60)) }
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: w, height: h), pid: 1), image: context.makeImage()!, words: shown)
    }
    /// The box's X, cut from the kept picture.
    private static let mark = loadImage(fixtures.appendingPathComponent("screens/perks-ban.png").path)?.cropping(to: CGRect(x: 480, y: 74, width: 60, height: 60))

    private func take(_ tap: TapRecord) {
        guard let x = tap.across, let down = tap.down else { return }
        guard isOpen else {
            if abs(x - PerksBox.button.across) < 0.02, abs(down - PerksBox.button.down) < 0.02 { (isOpen, moved) = (true, min(moved, most)) } else { Issue.record("a tap on the main menu at \(x), \(down)") }
            return
        }
        if tap.kind == "drag" {
            let by = tap.by ?? 0
            guard tab == .ranking, abs(x - PerksBox.handle) < 0.04 else {
                // Between two rows of the ban list there is nothing to drag by.
                let rows = (0..<slots).map(slotDown) + all.indices.map(listDown)
                if tab == .ban, !rows.contains(where: { abs($0 - down) < 0.0412 }) { return }
                moved = min(most, max(0, moved + by))
                return
            }
            guard let from = order.indices.first(where: { abs(rankDown($0) - down) < 0.02 }) else { Issue.record("a drag of no row at \(down)"); return }
            guard !stuck.contains(order[from]) else { return }
            // Held at the edge it goes to the head of the list, or nearly; else it takes the places whose middles it passed.
            let end = down - by, atEdge = end <= PerksBox.topEdge + 0.001
            let to = atEdge && moved > 0 ? short : order.indices.first { rankDown($0) >= end } ?? order.count - 1
            if atEdge { moved = 0 }
            let perk = order.remove(at: from)
            order.insert(perk, at: min(to, from))
            return
        }
        if abs(down - 0.113) < 0.02, abs(x - 0.795) < 0.03 { isOpen = false; return }
        if abs(down - 0.172) < 0.02 {
            guard x > 0.42 else { Issue.record("First Perks tapped"); return }
            let asked = x < 0.58 ? PerksBox.Tab.ban : .ranking
            if tab != asked { tab = asked }
            return
        }
        guard tab == .ban else { Issue.record("a tap on the ranking at \(x), \(down)"); return }
        if closesAtATap { isOpen = false; return }
        if let i = banned.indices.first(where: { abs(slotDown($0) - down) < 0.045 }) { if !stuck.contains(banned[i]) { banned.remove(at: i) }; return }
        guard let i = all.indices.first(where: { abs(listDown($0) - down) < 0.04 }) else { Issue.record("a tap on no perk at \(down)"); return }
        let perk = all[i]
        if stuck.contains(perk) { return }
        if let at = banned.firstIndex(of: perk) { banned.remove(at: at) } else if banned.count < slots { banned.append(perk) }
    }
}

private let utility = PerkSet(ban: [halfHealth, coins, regen, slow],
                              rank: [waves, percent, health, "Lifesteal x2.50, but Knockback Force -70%", "x1.15 Damage", "Orbs +1", "Increase Max Game Speed by +1.00", "Spotlight Damage Bonus x1.5"])

private func working(_ fake: FakePerks, _ set: PerkSet) -> (result: PerkLoadout, taps: [TapRecord]) {
    let ran = withScriptedGame(ScriptedGame(rule: fake.answer)) { setPerks(set, catalog: catalog) }
    return (ran.result, ran.taps)
}

extension SharedStateTests {
@Suite struct PerkLoadoutWorkTests {
    @Test func theBansAndTheRankingAreMadeTheOnesAskedForAndTheBoxIsClosed() {
        let fake = FakePerks(banned: [47, 45, 44], order: farm.order)
        let (result, taps) = working(fake, utility)
        #expect(result.done, "\(result.why ?? "")")
        // Two out and two in; and each of the seven ranked is fetched once at most, and put in its place once.
        #expect(taps.count { $0.kind == "tap" && $0.purpose == .perk } == 4)
        #expect(taps.count { $0.kind == "drag" && $0.purpose == .perk } <= 14)
        #expect(Set(fake.banned) == [42, 41, 47] && Array(fake.order.prefix(7)) == [10, 9, 0, 49, 1, 7, 12] && fake.order.count == farm.order.count)
        #expect(result.out.count == 2 && Set(result.put) == [halfHealth, coins] && !fake.isOpen)
        // Back to the farm's.
        let back = working(fake, PerkSet(ban: [regen, slow, "x12.00 Cash Per Wave, but Enemy Kills Don't Give Cash"], rank: [waves, coins, "Increase Max Game Speed by +1.00", "Golden Tower Bonus x1.5", "x1.15 All Coin Bonuses", percent, health]))
        #expect(back.result.done && Set(fake.banned) == [47, 45, 46] && Array(fake.order.prefix(7)) == [10, 41, 12, 24, 3, 9, 0])
    }

    // The first try in the game (2026-12-24, 05:03): the list stood at its end, where the height every drag
    // began at falls between two rows. Sixteen drags moved nothing, and the bans were given up.
    @Test func aBanListLeftAtItsEndIsScrolledByARowAndNotByTheGapBetweenTwo() {
        let fake = FakePerks(banned: [47, 45, 44], order: farm.order)
        fake.leaveTheBansAtTheirEnd()
        let (result, taps) = working(fake, PerkSet(ban: utility.ban, rank: []))
        #expect(result.done, "\(result.why ?? "")")
        #expect(Set(fake.banned) == [42, 41, 47] && taps.count { $0.kind == "tap" && $0.purpose == .perk } == 4)
    }

    @Test func withThePerksAsAskedNothingInTheBoxIsTapped() {
        let fake = FakePerks(banned: [42, 41, 47], order: [10, 9, 0, 49, 1, 7, 12] + farm.order.filter { ![10, 9, 0, 49, 1, 7, 12].contains($0) })
        let (result, taps) = working(fake, utility)
        #expect(result.done && !result.changed && !taps.contains { $0.purpose == .perk } && !fake.isOpen)
    }

    @Test func anEmptySlotIsFilledAndAFewerSlotsTakeTheFirstOnes() {
        let one = FakePerks(banned: [42], order: farm.order)
        #expect(working(one, PerkSet(ban: utility.ban)).result.done && Set(one.banned) == [42, 41, 47])
        #expect(one.order == farm.order)
        let two = FakePerks(banned: [47, 45], order: farm.order, slots: 2)
        #expect(working(two, PerkSet(ban: utility.ban)).result.done && Set(two.banned) == [42, 41])
    }

    @Test func withABattleInHandNothingIsTapped() {
        let fake = FakePerks(banned: [47], order: farm.order)
        fake.battleInHand = true
        let (result, taps) = working(fake, utility)
        #expect(!result.done && taps.isEmpty && fake.banned == [47])
    }

    @Test func aBoxThatIsGoneIsNotTappedInto() {
        let fake = FakePerks(banned: [47, 45, 44], order: farm.order)
        fake.closesAtATap = true
        let (result, taps) = working(fake, utility)
        #expect(!result.done && result.why != nil && taps.count { $0.purpose == .perk } == 1)
    }

    @Test func aPerkThatWillNotChangeIsTriedTwiceAndTheRestIsSaid() {
        let fake = FakePerks(banned: [47, 45, 44], order: farm.order)
        fake.stuck = [45]
        let (result, taps) = working(fake, PerkSet(ban: utility.ban))
        #expect(!result.done && result.why?.contains("would not come out") == true)
        #expect(taps.count { $0.purpose == .perk } == 2 && fake.banned == [47, 45, 44])
    }

    @Test func aPerkTheGameHasNotGotLeavesItsPlaceToTheNext() {
        let fake = FakePerks(banned: [], order: farm.order.filter { $0 != 49 && $0 != 41 })
        let (result, _) = working(fake, utility)
        #expect(result.done && Set(fake.banned) == [42, 47, 45] && Array(fake.order.prefix(7)) == [10, 9, 0, 1, 7, 12, 28])
        #expect(result.missing == [coins, "Lifesteal x2.50, but Knockback Force -70%"])
    }

    // 2026-12-27: Farm named four bans and eleven ranks, the labs had room for three and seven, and the apps said
    // "4 banned, 11 ranked. Set as the preset has them". The fourth ban was offered and taken at wave 2,421.
    @Test func howManyOfAPresetsPerksTheLabsHaveRoomForIsSaidWithTheSetting() {
        let fake = FakePerks(banned: [47, 45, 44], order: farm.order)
        let (result, _) = working(fake, utility)
        #expect(result.done && result.banSlots == 3 && result.rankSlots == 7)
        #expect(perksWaiting(utility, result) == "3 of \(utility.ban.count) bans fit the Ban Perks lab, 7 of \(utility.rank.count) ranks the Auto Pick Ranking lab: the rest wait for a level")
        // A list the preset leaves out is not looked at, and nothing is said of one that all fits.
        let ranked = working(fake, PerkSet(rank: [waves, coins]))
        #expect(ranked.result.done && ranked.result.banSlots == nil && ranked.result.rankSlots == 7)
        #expect(perksWaiting(PerkSet(rank: [waves, coins]), ranked.result) == nil)
    }

    // Until 2026-12-27 one try that did not finish left every later battle of the process to RETRY.
    @Test func aSettingThatFailedRestsOneBattleAndIsGivenUpAfterThreeRunning() {
        var refusal = PerksRefusal(preset: "Farm").failed("Farm")
        #expect(refusal.failures == 1 && refusal.holdsBack("Farm") && !refusal.holdsBack("Farm"))
        // Another preset's battle is not held back by it, and its own failure is counted from one.
        #expect(!refusal.holdsBack("Push") && refusal.failed("Push") == PerksRefusal(preset: "Push", failures: 1, restNext: true))
        refusal = refusal.failed("Farm").failed("Farm")
        #expect(refusal.failures == 3 && refusal.holdsBack("Farm") && refusal.holdsBack("Farm"))
    }

    @Test func aBattleByRetryAfterAFailedSettingIsTriedAgainTheBattleAfter() throws {
        let presets = ["Farm": UpgradePreset(name: "Farm", perks: PerkSet(ban: [regen, slow], rank: [coins, waves]))]
        var export = GameExport(path: "", writtenAt: Date())
        export.perkChoices = farm
        export.perkChoices?.order = [10, 41] + farm.order.dropFirst(2)
        export.cardPreset = "Farm"
        let was = perksRefused.withLock { $0 }
        defer { perksRefused.withLock { $0 = was } }
        perksRefused.withLock { $0 = PerksRefusal(preset: "Farm").failed("Farm") }
        #expect(!perksDiffer(export, presets: presets, asked: "auto", catalog: catalog))
        #expect(perksDiffer(export, presets: presets, asked: "auto", catalog: catalog))
        // Perks that are the preset's spend nothing of the rest: there was nothing to go to the main menu for.
        perksRefused.withLock { $0 = PerksRefusal(preset: "Farm").failed("Farm") }
        export.perkChoices?.order = farm.order
        #expect(!perksDiffer(export, presets: presets, asked: "auto", catalog: catalog))
        #expect(perksRefused.withLock { $0?.restNext } == true)
    }

    @Test func aBattleByRetryIsLeftToTheMainMenuOnlyWhereItsPerksDiffer() throws {
        let presets = ["Farm": UpgradePreset(name: "Farm", perks: PerkSet(ban: [regen, slow], rank: [coins, waves])), "Push": UpgradePreset(name: "Push")]
        var export = GameExport(path: "", writtenAt: Date())
        export.perkChoices = farm
        for (card, order, differs) in [("Farm", farm.order, false), ("Farm", [10, 41] + farm.order.dropFirst(2), true), ("Push", [10, 41] + farm.order.dropFirst(2), false)] {
            export.cardPreset = card
            export.perkChoices?.order = order
            #expect(perksDiffer(export, presets: presets, asked: "auto", catalog: catalog) == differs, "\(card)")
        }
        #expect(!perksDiffer(nil, presets: presets, asked: "auto", catalog: catalog))
        // The preset asked for from the apps is the one they are held against, also in a run that buys nothing
        // (--no-upgrades leaves `options.upgrades` nil: until 2026-12-27 its perks went by the card preset's own).
        let (optionsWas, askedWas) = (options, driver.presetAsked)
        defer { (options, driver.presetAsked) = (optionsWas, askedWas) }
        (options.upgrades, driver.presetAsked) = (nil, nil)
        #expect(perksAskedBy() == "auto")
        driver.presetAsked = "Push"
        #expect(perksAskedBy() == "Push")
        (options.upgrades, driver.presetAsked) = ("Farm", nil)
        #expect(perksAskedBy() == "Farm")
    }
}
}
