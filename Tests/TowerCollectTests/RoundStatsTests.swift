// The ROUND STATS box of a battle that has ended: its rows, its event, and its place among the screens.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words, each given by its text, where it starts across, and how far DOWN the window it is.
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1, y: 1 - $0.2 - 0.009, width: Double($0.0.count) * 0.011, height: 0.018)) }
}

/// The top of ROUND STATS as the user's picture of 2026-12-03 has it, over the dimmed battle screen.
private let roundStats: [(String, Double, Double)] = [
    ("The Tower", 0.13, 0.019), ("$ 18.59M", 0.03, 0.066), ("46.11B", 0.07, 0.105), ("1475", 0.07, 0.145),
    ("ROUND STATS", 0.37, 0.166), ("Battle Report", 0.40, 0.234),
    ("Game Time", 0.235, 0.272), ("21h 43m 16s", 0.625, 0.272), ("Real Time", 0.235, 0.300), ("5h 15m 20s", 0.635, 0.300),
    ("Tier", 0.235, 0.328), ("6", 0.755, 0.328), ("Wave", 0.235, 0.356), ("3049", 0.71, 0.356),
    ("Killed By", 0.235, 0.383), ("Scatter", 0.68, 0.383), ("Coins Earned", 0.235, 0.411), ("8.31B", 0.705, 0.411),
    ("Cells Earned", 0.235, 0.466), ("7.76K", 0.705, 0.466),
    ("Records", 0.445, 0.534), ("Highest Coins / Minute", 0.235, 0.572), ("74.07M", 0.68, 0.572), ("Largest Wave Skip", 0.235, 0.600), ("5", 0.755, 0.600),
    ("Damage", 0.445, 0.805), ("Damage Dealt", 0.235, 0.844), ("757.68", 0.675, 0.844),
    ("Thorn", 0.14, 0.917), ("Damage", 0.14, 0.94), ("Lifesteal", 0.53, 0.928)]

@Suite struct RoundStatsTests {
    @Test func theRowsOfThePanelAreReadUnderTheirHeadings() {
        let rows = roundStatsRows(words(roundStats)).map { $0.row }
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Game Time", value: "21h 43m 16s")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Wave", value: "3049")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Killed By", value: "Scatter")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Coins Earned", value: "8.31B")))
        #expect(rows.contains(StatsRow(section: "Records", label: "Highest Coins / Minute", value: "74.07M")))
        #expect(rows.contains(StatsRow(section: "Damage", label: "Damage Dealt", value: "757.68")))
        // What is behind the panel, the window's own title and the panel's are not rows.
        #expect(rows.count == 10)
        #expect(!rows.contains { ["The Tower", "ROUND STATS", "Thorn", "Lifesteal"].contains($0.label) || $0.section == "ROUND STATS" })
    }

    @Test func thePanelIsAKnownPopUpWithItsCloseOnTheTitlesLine() {
        let window = GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1)
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let seen = Look(window: window, image: context.makeImage()!, words: words(roundStats))
        #expect(seen.popUp?.popUp.name == "Round Stats")
        let close = try! #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 0.774 * 600)) < 1 && abs(close.y - (50 + 0.166 * 900)) < 1)
        // The GAME STATS box, whose button says MORE STATS, is not the panel.
        #expect(classify(words([("GAME STATS", 0.4, 0.265), ("Wave 3049", 0.42, 0.315), ("MORE STATS", 0.3, 0.56), ("PERKS", 0.6, 0.56), ("RETRY", 0.3, 0.75), ("HOME", 0.63, 0.75)])) == .battleEnded)
    }

    @Test func theEventHasEverySectionAndTheBattlesWave() throws {
        var sweep = StatsSweep()
        sweep.add(roundStatsRows(words(roundStats)).map { $0.row })
        // The next screen: a row seen again, now with the figure the copy button covered.
        sweep.add([StatsRow(section: "Damage", label: "Damage Dealt", value: "757.68q"), StatsRow(section: "Damage", label: "Projectiles", value: "38.57B")])
        sweep.settle()
        let fields = roundStatsFields(sweep, files: ["round-stats-a.png", "round-stats-a-2.png"], closed: true)
        let line = eventLine("roundStats", fields, at: "2026-12-03T20-51-10-000", title: "Tier6-Wave3049")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(object["kind"] as? String == "roundStats" && object["wave"] as? Int == 3049 && object["tier"] as? Int == 6)
        #expect(object["rows"] as? Int == 11 && object["pages"] as? Int == 2 && object["closed"] as? Bool == true)
        #expect(object["file"] as? String == "round-stats-a.png" && (object["files"] as? [String])?.count == 2)
        let sections = try #require(object["sections"] as? [String: [String: String]])
        #expect(sections["Battle Report"]?["Real Time"] == "5h 15m 20s" && sections["Records"]?["Largest Wave Skip"] == "5")
        #expect(sections["Damage"]?["Damage Dealt"] == "757.68q" && sections["Damage"]?["Projectiles"] == "38.57B")
        #expect(gameEvent("roundStats", fields)?.text == "ROUND STATS read: 11 rows (coins earned 8.31B, cells earned 7.76K, real time 5h 15m 20s)")
        #expect(try parseOptions(["--round-stats-read", "a.png"]).roundStatsRead == "a.png")
    }

    @Test func aLetterReadAsADigitIsNoFigureTheListWrites() {
        // The battle of 2026-12-04: "542.78q" and "32.96Q" came back as these.
        #expect(suffixReadAsDigit("542.789") && suffixReadAsDigit("32.960") && suffixReadAsDigit("$1.235"))
        for written in ["542.78q", "32.96Q", "0.00", "3049", "21h 43m 16s", "34 [0.6%]", "$559.75k", "Boss", "1.5Fů"] {
            #expect(!suffixReadAsDigit(written), "\(written)")
        }
        // The glyphs' spelling stands for it when it ends in a letter and keeps the digits read before it.
        #expect(repairedSuffix("542.789", spelled: "542.78q") == "542.78q")
        #expect(repairedSuffix("32.960", spelled: nil) == nil)
        #expect(repairedSuffix("32.960", spelled: "32.964") == nil)
        #expect(repairedSuffix("32.960", spelled: "52.96Q") == nil)
    }

    @Test func aFigureLeftUnreadKeepsItsRowAndSaysWhatWasRead() throws {
        // Seen once and not spelled: the row stays, unread, rather than a figure a thousand times off.
        var read = RoundStatsRead()
        read.add(RoundStatsScreen(rows: [StatsRow(section: "Damage", label: "Damage Dealt", value: "34.02Q"), StatsRow(section: "Damage", label: "Death Ray", value: nil)],
                                  down: [0.50, 0.55], misread: [1: "32.960"]))
        read.add(RoundStatsScreen(rows: [StatsRow(section: "Damage", label: "Thorns", value: "518.80q")], down: [0.30]))
        let fields = roundStatsFields(read.sweep, files: [], closed: true, misread: read.misread)
        let sections = try #require(fields["sections"] as? [String: [String: String]])
        #expect(sections["Damage"]?["Death Ray"] == "" && sections["Damage"]?["Damage Dealt"] == "34.02Q" && sections["Damage"]?["Thorns"] == "518.80q")
        #expect(fields["misread"] as? [String: String] == ["Damage/Death Ray": "32.960"])
        #expect(gameEvent("roundStats", fields)?.text == "ROUND STATS read: 3 rows, 1 figure left unread")
        // Read on another screen, the row has its figure and nothing is misread; a misread on a
        // later screen does not undo a figure read before it.
        var again = RoundStatsRead()
        again.add(RoundStatsScreen(rows: [StatsRow(section: "Damage", label: "Death Ray", value: "32.96Q")], down: [0.50]))
        again.add(RoundStatsScreen(rows: [StatsRow(section: "Damage", label: "Death Ray", value: nil)], down: [0.30], misread: [0: "32.960"]))
        #expect(again.misread.isEmpty)
        #expect((again.sweep.object["Damage"] as? [String: String])?["Death Ray"] == "32.96Q")
    }

    @Test func aFigureInAWrittenFormIsNotReplacedByOneThatIsNot() {
        // The T14 battle of 2026-12-04: "606.80B" on one screen, "606.80฿" on the next.
        var sweep = StatsSweep()
        sweep.add([StatsRow(section: "Damage", label: "Inner Land Mines", value: "606.80B"), StatsRow(section: "Damage", label: "Flame Bot", value: "1.5Fů")])
        sweep.add([StatsRow(section: "Damage", label: "Inner Land Mines", value: "606.80฿"), StatsRow(section: "Damage", label: "Flame Bot", value: "1.55q")])
        // Text that is no figure at all still goes by the later reading.
        sweep.add([StatsRow(section: "Battle Report", label: "Killed By", value: "Bass")])
        sweep.add([StatsRow(section: "Battle Report", label: "Killed By", value: "Boss")])
        sweep.settle()
        let damage = sweep.object["Damage"] as? [String: String]
        #expect(damage?["Inner Land Mines"] == "606.80B")
        #expect(damage?["Flame Bot"] == "1.55q")
        #expect((sweep.object["Battle Report"] as? [String: String])?["Killed By"] == "Boss")
    }


    /// The user's picture of 2026-12-03, cut to the game's window, when TOWER_FIXTURES_ROOT has it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] != nil)) func thePanelIsReadFromAKeptPicture() {
        guard let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"],
              let image = loadImage("\(root)/_kept-from-worktrees/perk-capture-387494/round-stats-2026-12-03.png") else { return }
        let seen = recognise(image)
        #expect(classify(seen) == .battle(modal: .none, popUp: "Round Stats"))
        let rows = roundStatsScreen(seen, shot: Shot(image)).rows
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Game Time", value: "21h 43m 16s")))
        // A figure of one digit, which the recogniser gives nothing for, is told from its pixels.
        #expect(rows.contains(StatsRow(section: "Records", label: "Largest Inner Landmine Charge", value: "0")))
        #expect(rows.contains(StatsRow(section: "Battle Report", label: "Cells Per Hour", value: "1.47K")))
        #expect(rows.contains(StatsRow(section: "Records", label: "Most Cells From Wave Skip", value: "70")))
    }

    /// The 13 screens of the battle that ended at wave 180 on 2026-12-03, as the run kept them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] != nil)) func theWholeListIsReadFromARunsPictures() {
        guard let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] else { return }
        let folder = "\(root)/_kept-from-worktrees/perk-capture-387494/round-stats-run", stem = "round-stats-2026-12-03T23-36-14-655"
        var read = RoundStatsRead()
        for page in 1...13 {
            guard let image = loadImage("\(folder)/\(stem)\(page == 1 ? "" : "-\(page)").png") else { return }
            read.add(roundStatsScreen(recognise(image), shot: Shot(image)))
        }
        let sweep = read.sweep
        #expect(sweep.sections.map { $0.name } == ["Battle Report", "Records", "Damage", "Damage Taken", "Bonus Health Gained", "Health Regenerated", "Damage Blocked",
            "Utility", "Counts", "Enemies Hit By", "Killed With Effect Active", "Total Enemies", "Coins", "Cash", "Currencies", "Enemies Destroyed By"])
        func figure(_ section: String, _ label: String) -> String? { sweep.sections.first { $0.name == section }?.rows.first { $0.label == label }?.value }
        // The same label under four headings, each with its own figure.
        #expect(figure("Damage", "Land Mines") == "141.02T" && figure("Enemies Hit By", "Land Mines") == "6.53K" && figure("Enemies Destroyed By", "Land Mines") == "49")
        #expect(figure("Damage", "Death Wave") == "1.22T" && figure("Coins", "Death Wave") == "4.88M" && figure("Enemies Hit By", "Death Wave") == "1.39K")
        // Under the copy button on one screen, whole on the next.
        #expect(figure("Health Regenerated", "Recovery Packages") == "19.63B" && figure("Utility", "Free Attack Upgrade") == "112")
        #expect(figure("Health Regenerated", "Tower Health Regen") == "1" && figure("Battle Report", "Cells Earned") == "0")
        #expect(figure("Counts", "Hits Absorbed By Energy Shield") == "0")
        // A label with a letter that hangs down has a taller box: its lone zero is still its own.
        #expect(figure("Damage", "Attack Chip") == "0")
        #expect(sweep.rowCount == 145)
        #expect(!sweep.sections.contains { $0.rows.contains { $0.value == nil } })
    }

    /// The recogniser drops short numbers ("11", a lone "3"): they are spelled from their glyphs,
    /// when the matcher's drawings are at hand. Two screens of the battle that ended at wave 519.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] != nil)) func aShortNumberIsSpelledFromItsGlyphs() {
        guard let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"], matcherAvailable else { return }
        let folder = "\(root)/_kept-from-worktrees/perk-capture-387494"
        guard let top = loadImage("\(folder)/round-stats-t11-top.png"), let low = loadImage("\(folder)/round-stats-t11-currencies.png") else { return }
        let first = roundStatsScreen(recognise(top), shot: Shot(top)).rows
        #expect(first.contains(StatsRow(section: "Battle Report", label: "Tier", value: "11")))
        #expect(first.contains(StatsRow(section: "Battle Report", label: "Wave", value: "519")))
        let second = roundStatsScreen(recognise(low), shot: Shot(low)).rows
        #expect(second.first { $0.label == "Fetch Gems" }?.value == "3" && second.first { $0.label == "Common Modules" }?.value == "3")
        #expect(second.first { $0.label == "Medals" }?.value == "1" && second.first { $0.label == "Rare Modules" }?.value == "0")
    }

    /// Labels repeat between sections: a row at the top of a screen, its heading scrolled off, is
    /// under the heading it had on the screen before.
    @Test func aRowWithNoHeadingOnItsScreenKeepsTheOneItHad() {
        func screen(_ rows: [(String?, String, String?)]) -> RoundStatsScreen {
            RoundStatsScreen(rows: rows.map { StatsRow(section: $0.0, label: $0.1, value: $0.2) }, down: rows.indices.map { 0.25 + Double($0) * 0.03 })
        }
        var read = RoundStatsRead()
        read.add(screen([("Damage", "Orbs", "179.82q"), ("Damage", "Death Wave", "1.22T"), ("Damage", "Black Hole", "0"),
                         ("Enemies Hit By", "Orbs", "7.81K"), ("Enemies Hit By", "Death Wave", "1.39K")]))
        read.add(screen([(nil, "Orbs", "7.81K"), (nil, "Death Wave", "1.39K"), (nil, "Black Hole", "3"), ("Coins", "Death Wave", "4.88M")]))
        let sweep = read.sweep
        func figure(_ section: String, _ label: String) -> String? { sweep.sections.first { $0.name == section }?.rows.first { $0.label == label }?.value }
        #expect(figure("Damage", "Black Hole") == "0" && figure("Enemies Hit By", "Black Hole") == "3")
        #expect(figure("Damage", "Death Wave") == "1.22T" && figure("Enemies Hit By", "Death Wave") == "1.39K" && figure("Coins", "Death Wave") == "4.88M")
    }

    @Test func aLabelOfTwoSectionsIsPlacedByTheLongestRunOfRows() {
        func screen(_ rows: [(String?, String, String?)]) -> RoundStatsScreen {
            RoundStatsScreen(rows: rows.map { StatsRow(section: $0.0, label: $0.1, value: $0.2) }, down: rows.indices.map { 0.25 + Double($0) * 0.03 })
        }
        // Golden Tower is a row of Coins and of Cash: the screen before ends on Cash's.
        var read = RoundStatsRead()
        read.add(screen([("Coins", "Golden Tower", "1.00M"), ("Coins", "Golden Combo", "2.00M"), ("Coins", "Death Wave", "3.00M"),
                         ("Cash", "Interest earned", "4.00K"), ("Cash", "Golden Tower", "5.00K")]))
        read.add(screen([(nil, "Golden Tower", "1.00M"), (nil, "Golden Combo", "2.00M"), (nil, "Death Wave", "3.00M"), ("Cash", "Interest earned", "4.00K")]))
        let sweep = read.sweep
        func figure(_ section: String, _ label: String) -> String? { sweep.sections.first { $0.name == section }?.rows.first { $0.label == label }?.value }
        #expect(figure("Cash", "Golden Tower") == "5.00K" && figure("Coins", "Golden Tower") == "1.00M")
        #expect(figure("Cash", "Golden Combo") == nil && figure("Cash", "Death Wave") == nil)
    }

    /// A film's frames are the list's screens: one taken while the list moved has a row cut by each
    /// edge, which is left to the frames either side, and the list comes out as from its screens.
    @Test func aFilmsFramesAreReadAsTheListsScreens() {
        func screen(_ rows: [(String?, String, String?)], misread: [Int: String] = [:]) -> RoundStatsScreen {
            RoundStatsScreen(rows: rows.map { StatsRow(section: $0.0, label: $0.1, value: $0.2) }, down: rows.indices.map { 0.25 + Double($0) * 0.03 }, misread: misread)
        }
        let moving = screen([(nil, "Orbz", "17"), (nil, "Death Wave", "1.22T"), (nil, "Black Hole", "0"), (nil, "Chain Lig", nil)], misread: [2: "0O", 3: "x"])
        #expect(moving.withoutItsEdges.rows.map(\.label) == ["Death Wave", "Black Hole"])
        #expect(moving.withoutItsEdges.misread == [1: "0O"] && moving.withoutItsEdges.down.count == 2)
        #expect(screen([(nil, "Orbs", "1"), (nil, "Death Wave", "2")]).withoutItsEdges.rows.isEmpty)
        let read = roundStatsScreens([
            (screen([("Damage", "Orbs", "179.82q"), ("Damage", "Death Wave", "1.22T"), ("Damage", "Black Hole", "0"), ("Damage", "Chain Lightning", "5")]), false),
            (screen([(nil, "Orbz", "17"), (nil, "Death Wave", "1.22T"), (nil, "Black Hole", "0"), (nil, "Chain Lightning", "5"), (nil, "Smart Mis", nil)]), true),
            (screen([(nil, "Black Hole", "0"), (nil, "Chain Lightning", "5"), (nil, "Smart Missiles", "9"), ("Coins", "Death Wave", "4.88M")]), false),
        ])
        let damage = read.sweep.sections.first { $0.name == "Damage" }?.rows ?? []
        #expect(damage.map(\.label) == ["Orbs", "Death Wave", "Black Hole", "Chain Lightning", "Smart Missiles"])
        #expect(damage.map(\.value) == ["179.82q", "1.22T", "0", "5", "9"])
        #expect(read.sweep.sections.first { $0.name == "Coins" }?.rows.map(\.value) == ["4.88M"])
    }

    /// A frame of a film with a row misread is still laid on the one before by the rows that agree:
    /// its rows above its first heading are not all given the section the last frame ended in.
    @Test func aFrameWithAMisreadRowIsLaidByTheRowsThatAgree() {
        func screen(_ rows: [(String?, String, String?)]) -> RoundStatsScreen {
            RoundStatsScreen(rows: rows.map { StatsRow(section: $0.0, label: $0.1, value: $0.2) }, down: rows.indices.map { 0.25 + Double($0) * 0.03 })
        }
        var read = RoundStatsRead()
        read.filmed = true
        read.add(screen([("Currencies", "Gems", "5"), ("Currencies", "Medals", "0"), ("Currencies", "Cannon Shards", "0"), ("Currencies", "Armor Shards", "0"),
                         ("Currencies", "Core Shards", "0"), ("Enemies Destroyed By", "Projectiles", "0"), ("Enemies Destroyed By", "Thorns", "0")]))
        read.add(screen([(nil, "Medals", "0"), (nil, "Cannon Shards", "0"), (nil, "Armxx Shaxxs", "0"), (nil, "Core Shards", "0"),
                         ("Enemies Destroyed By", "Projectiles", "0"), ("Enemies Destroyed By", "Thorns", "0"), ("Enemies Destroyed By", "Orbs", "0")]))
        read.add(screen([(nil, "Projectiles", "0"), (nil, "Thorns", "0"), (nil, "Jrbs", "0"), (nil, "Land Mines", "0")]))
        read.add(screen([(nil, "Thorns", "0"), (nil, "Orbs", "0"), (nil, "Land Mines", "0")]))
        let sweep = read.sweep
        let destroyed = sweep.sections.first { $0.name == "Enemies Destroyed By" }?.rows.map(\.label) ?? []
        #expect(destroyed == ["Projectiles", "Thorns", "Orbs", "Land Mines"])
        #expect(sweep.sections.first { $0.name == "Currencies" }?.rows.map(\.label).contains("Core Shards") == true)
        // A frame that cannot be laid on the one before gives nothing from above its first
        // heading: those rows are not put under the section the last frame ended in.
        var loose = RoundStatsRead()
        loose.filmed = true
        loose.add(screen([("Currencies", "Gems", "5"), ("Currencies", "Medals", "0"), ("Enemies Destroyed By", "Thorns", "0"), ("Enemies Destroyed By", "Orbs", "0")]))
        loose.add(screen([("Currencies", "Gems", "5"), ("Currencies", "Medals", "0"), ("Enemies Destroyed By", "Thorns", "0"), ("Enemies Destroyed By", "Orbs", "0")]))
        loose.add(screen([(nil, "Xqz", "0"), (nil, "Wvb", "0"), ("Enemies Destroyed By", "Thorns", "0"), ("Enemies Destroyed By", "Orbs", "0")]))
        #expect(loose.sweep.sections.first { $0.name == "Enemies Destroyed By" }?.rows.map(\.label) == ["Thorns", "Orbs"])
        #expect(loose.sweep.sections.first { $0.name == "Currencies" }?.rows.map(\.label) == ["Gems", "Medals"])
        // A heading misread on two frames is a section the game has not: its rows are under their
        // own heading already, and the section is not kept.
        var misheaded = RoundStatsRead()
        misheaded.filmed = true
        for _ in 0..<2 { misheaded.add(screen([("Coins", "Golden Tower", "5"), ("Coins", "Black Hole", "0"), ("Coins", "Spotlight", "1")])) }
        for _ in 0..<2 { misheaded.add(screen([("otny", "Golden Tower", "5"), ("otny", "Black Hole", "0"), ("otny", "Spotlight", "1")])) }
        #expect(misheaded.sweep.sections.map(\.name) == ["Coins"])
    }

    /// The copy button covers the figure of a row low on the screen ("19.6" for "19.63B"): it is
    /// taken from the next screen, where the row is higher; on the last screen it is kept.
    @Test func aFigureUnderTheCopyButtonIsTakenFromTheNextScreen() {
        var read = RoundStatsRead()
        read.add(RoundStatsScreen(rows: [StatsRow(section: "Utility", label: "Wall", value: "0"), StatsRow(section: "Utility", label: "Recovery Packages", value: "19.6")], down: [0.5, 0.86]))
        read.add(RoundStatsScreen(rows: [StatsRow(section: nil, label: "Wall", value: "0"), StatsRow(section: nil, label: "Recovery Packages", value: "19.63B"),
                                         StatsRow(section: nil, label: "Free Attack Upgrade", value: "11")], down: [0.3, 0.5, 0.86]))
        let rows = read.sweep.sections.first { $0.name == "Utility" }?.rows ?? []
        #expect(rows.map { $0.value } == ["0", "19.63B", "11"])
    }

    /// A long label with no figure read beside it is a row, not a heading: "Second Wind" was
    /// once filed under a section called "Hits Absorbed By Energy Shield".
    @Test func aLongLabelAloneOnItsLineIsARow() {
        let rows = roundStatsRows(words([("Counts", 0.45, 0.30), ("Death Defy", 0.235, 0.34), ("1", 0.755, 0.34),
                                         ("Hits Absorbed By Energy Shield", 0.235, 0.37), ("Second Wind", 0.235, 0.40), ("0", 0.755, 0.40)])).map { $0.row }
        #expect(rows.map { $0.section } == ["Counts", "Counts", "Counts"])
        #expect(rows.map { $0.label } == ["Death Defy", "Hits Absorbed By Energy Shield", "Second Wind"])
    }
}

/// A kept picture read through the recogniser in use, which other tests replace: with the program's state.
extension SharedStateTests {
@Suite struct SavedRoundStatsTests {
    /// The Damage screen of the battle of 2026-12-04 (T13 W121), when TOWER_FIXTURES_ROOT is the out folder that has it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"] != nil)) func aLetterReadAsADigitIsSpelledOrLeftUnread() throws {
        guard let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"],
              let image = loadImage("\(root)/2026-12-04T06-15-12/round-stats-2026-12-04T06-37-14-336-2.png") else { return }
        let screen = roundStatsScreen(recognise(image), shot: Shot(image))
        #expect(screen.rows.contains(StatsRow(section: "Damage", label: "Projectiles", value: "542.78q")))
        let deathRay = try #require(screen.rows.firstIndex { $0.label == "Death Ray" })
        #expect(screen.rows[deathRay].value == nil || screen.rows[deathRay].value == "32.96Q")
        #expect(!screen.rows.contains { $0.value == "542.789" || $0.value == "32.960" })
    }
}
}
