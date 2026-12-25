// Tournaments: told by the tile, their heat bar followed, and their heat modal read. None of it
// needs the game; the last suite reads kept pictures when TOWER_FIXTURES_ROOT names them.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words given by their text and where their middle is (across, and UP from the bottom, as the
/// recogniser gives them), each as wide as its letters.
private func wordsUp(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { text, across, up in
        let width = 0.018 * Double(text.count)
        return Word(text: text, box: CGRect(x: across - width / 2, y: up - 0.01, width: width, height: 0.02))
    }
}

private func look(_ words: [Word]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1), image: context.makeImage()!, words: words)
}

private let catalog = BattleConditionCatalog(names: ["Knockback Resistance", "Tank's Ultimate", "More Bosses", "Skip Decay", "Skip Reduction - Multiply",
                                                      "Skip Reduction - Subtract", "Orb Resistance", "Death Ray Resistance"])

// The Heat tab as the run of 2026-12-04 21:42 kept it (perks-2026-12-04T22-13-37-088.png), as the recogniser read it.
private let heatTabWords: [(String, Double, Double)] = [
    ("The Tower", 0.183, 0.981), ("TOURNAMENT HEAT", 0.533, 0.869), ("- Increasing Heat -", 0.500, 0.806), ("Overheat", 0.673, 0.731),
    ("Heat", 0.333, 0.731), ("752 / 800", 0.500, 0.670), ("Level 50", 0.780, 0.610), ("Knockback Resistance", 0.326, 0.609),
    ("Knockback force applied to enemies is reduced to", 0.500, 0.580), ("50.0%", 0.214, 0.556), ("Level 80", 0.778, 0.503),
    ("Tank's Ultimate", 0.280, 0.503), ("Tanks behave like bosses but stop moving once", 0.474, 0.474),
    ("inside tower range (240s Duration / 300s Cooldown)", 0.508, 0.451),
]
// The Overheat tab as the run of 2026-12-04 22:27 kept it (perks-2026-12-04T22-27-40-985.png).
private let overheatTabWords: [(String, Double, Double)] = [
    ("The Tower", 0.184, 0.981), ("×", 0.827, 0.874), ("OVERHEAT", 0.534, 0.869), ("- Activate on Wave -", 0.500, 0.807), ("Overheat", 0.673, 0.731),
    ("Heat", 0.333, 0.731), ("Wave 1", 0.785, 0.661), ("Skip Decay", 0.247, 0.658), ("Enemy health and attack level skip chances are", 0.485, 0.629),
    ("reduced by 1.00% every 80 waves", 0.397, 0.605), ("Wave 1", 0.785, 0.554), ("Skip Reduction - Multiply", 0.346, 0.552),
    ("Enemy health and attack level skip chances are", 0.484, 0.523), ("multiplied by x0.90", 0.300, 0.499), ("Wave 1", 0.784, 0.447),
    ("More Bosses", 0.262, 0.445), ("Bosses spawn every 8 waves instead of 10", 0.453, 0.404),
]

@Suite struct TournamentTests {
    @Test func theTileOfATournamentSaysItsLeagueAsATierWithAPlus() {
        #expect(tournamentTier("Tier 5+") == "5+")
        #expect(tournamentTier("Tier 5 +") == "5+")
        // The trophy before it, read as a letter (the run of 2026-12-04 22:27).
        #expect(tournamentTier("g Tier 5+") == "5+")
        #expect(tournamentTier("Tier14+") == "14+")
        #expect(tournamentTier("Tier 14") == nil)
        #expect(tournamentTier("Tier 5 - Wave 753") == nil)
        #expect(tournamentTier(in: wordsUp([("$7.89M", 0.11, 0.93), ("Tier 5+", 0.572, 0.453), ("Wave 751", 0.598, 0.432)])) == "5+")
        #expect(tournamentTier(in: wordsUp([("Tier 14", 0.572, 0.453), ("Wave 34", 0.598, 0.432)])) == nil)
    }

    @Test func theHeatModalIsAKnownPopUpOnEitherTabWithItsXOnTheTitlesLine() throws {
        for given in [heatTabWords, overheatTabWords] {
            let seen = look(wordsUp(given))
            #expect(seen.screen == .battle(modal: .none, popUp: tournamentHeatPopUp))
            let close = try #require(seen.popUpClose)
            #expect(abs(close.x - (100 + 600 * 0.827)) < 0.001)
            #expect(abs(close.y - (50 + 900 * (1 - 0.869))) < 0.001)
            // Its "Wave 1" rows are not the tile: the Overheat tab was once taken for the bare battle screen.
            #expect(seen.tile == nil)
        }
        #expect(heatTab(in: wordsUp(heatTabWords)) == .heat)
        #expect(heatTab(in: wordsUp(overheatTabWords)) == .overheat)
    }

    @Test func theOverheatTabLabelAloneIsNotTheTitle() {
        // The tab under the title says "Overheat" too, lower down.
        let words = wordsUp([("Overheat", 0.673, 0.731), ("Tier 5+", 0.58, 0.45), ("Wave 64", 0.582, 0.432), ("29.09B / 29.09B", 0.30, 0.417)])
        #expect(heatTab(in: words) == nil)
        #expect(classify(words) == .battle(modal: .none, popUp: nil))
    }

    @Test func theHeatTabIsReadRowByRow() throws {
        let read = try #require(HeatTabRead(wordsUp(heatTabWords), catalog: catalog))
        #expect(read.tab == .heat)
        #expect(read.bar == PerkBar(wave: 752, next: 800))
        #expect(read.rows.map(\.name) == ["Knockback Resistance", "Tank's Ultimate"])
        #expect(read.rows.map(\.value) == [50, 80])
        #expect(read.rows[0].text == "Knockback force applied to enemies is reduced to 50.0%")
        #expect(read.rows[1].text == "Tanks behave like bosses but stop moving once inside tower range (240s Duration / 300s Cooldown)")
        #expect(read.rows.allSatisfy { $0.matched })
        #expect(!HeatTabRead.mayGoOn(wordsUp(heatTabWords)))
    }

    @Test func theOverheatTabIsReadWithTheWaveEachConditionStartsAt() throws {
        let read = try #require(HeatTabRead(wordsUp(overheatTabWords), catalog: catalog))
        #expect(read.tab == .overheat)
        #expect(read.bar == nil)
        #expect(read.rows.map(\.name) == ["Skip Decay", "Skip Reduction - Multiply", "More Bosses"])
        #expect(read.rows.map(\.value) == [1, 1, 1])
        #expect(read.rows[2].text == "Bosses spawn every 8 waves instead of 10")
        let object = read.rows[0].object(.overheat)
        #expect(object["wave"] as? Int == 1 && object["level"] == nil && object["raw"] == nil)
    }

    @Test func aMisreadNameIsFoldedOntoTheCatalogsAndOneWithNoFigureStillStartsARow() throws {
        var given = heatTabWords
        given[7] = ("Knockback Resistanse", 0.326, 0.609)
        // "Level 80" not read: the name alone, being a condition's, starts its row.
        given.removeAll { $0.0 == "Level 80" }
        let read = try #require(HeatTabRead(wordsUp(given), catalog: catalog))
        #expect(read.rows.map(\.name) == ["Knockback Resistance", "Tank's Ultimate"])
        #expect(read.rows[0].raw == "Knockback Resistanse" && read.rows[0].object(.heat)["raw"] as? String == "Knockback Resistanse")
        #expect(read.rows[1].value == nil)
        // Without a catalog the rows are told by their figures, and kept as read.
        let bare = try #require(HeatTabRead(wordsUp(heatTabWords), catalog: BattleConditionCatalog(names: [])))
        #expect(bare.rows.map(\.name) == ["Knockback Resistance", "Tank's Ultimate"])
        #expect(bare.rows.allSatisfy { !$0.matched })
    }

    @Test func aConditionNearTwoNamesIsNeither() {
        #expect(catalog.match("Skip Reduction - Multiply") == "Skip Reduction - Multiply")
        #expect(catalog.match("Tanks Ultimate") == "Tank's Ultimate")
        #expect(catalog.match("Bosses spawn every 8 waves instead of 10") == nil)
        #expect(catalog.match("50.0%") == nil)
    }

    @Test func whatAStepOfTheHeatChangedIsSaid() {
        let before = [HeatRow(name: "Knockback Resistance", raw: "Knockback Resistance", matched: true, value: 50, text: ""),
                      HeatRow(name: "Tank's Ultimate", raw: "Tank's Ultimate", matched: true, value: 80, text: "")]
        var now = before
        now[0].value = 55
        now.append(HeatRow(name: "Orb Resistance", raw: "Orb Resistance", matched: true, value: 10, text: ""))
        let changed = heatChanges(now, since: before)
        #expect(changed.map(\.row.name) == ["Knockback Resistance", "Orb Resistance"])
        #expect(changed.map(\.was) == [50, nil])
        #expect(heatText(now, changed: changed, first: false) == "Knockback Resistance 50 → 55; Orb Resistance 10")
        #expect(heatText(before, changed: heatChanges(before, since: []), first: true) == "Knockback Resistance 50; Tank's Ultimate 80")
        #expect(heatText(before, changed: heatChanges(before, since: before), first: false) == "no change")
        let fields = heatFields(heat: HeatTabRead(wordsUp(heatTabWords), tab: .heat, catalog: catalog), overheat: nil, changed: changed, wave: 800,
                                files: ["heat-x.png"], closedBy: "the modal's X")
        #expect(fields["tabs"] as? [String] == ["heat"])
        #expect((fields["changed"] as? [[String: Any]])?.first?["was"] as? Int == 50)
        #expect((fields["bar"] as? [String: Int])?["next"] == 800)
        #expect(fields["closedBy"] as? String == "the modal's X" && fields["closed"] == nil)
    }

    @Test func theHeatBarStepsOnlyOnceANumberIsReadTwice() {
        var watch = HeatBarWatch()
        #expect(watch.saw(20) == nil)
        #expect(watch.wantsAnotherRead)
        // The battle's first settled number: no step before it.
        let first = watch.saw(20)
        #expect(first?.before == nil && first?.next == 20)
        #expect(watch.saw(20) == nil && !watch.wantsAnotherRead)
        #expect(watch.saw(50) == nil)
        let step = watch.saw(50)
        #expect(step?.before == 20 && step?.next == 50)
        // One misread is nothing, and a lower number read twice puts a misread right with no step.
        #expect(watch.saw(80) == nil && watch.saw(50) == nil)
        #expect(watch.saw(30) == nil && watch.saw(30) == nil)
        #expect(watch.next == 30)
    }

    /// In a tournament the bar above the modal is the heat's: read as the header it ran nine behind
    /// the title in the Intro Sprint, and every row of 2026-12-05 was called stale.
    @Test func aTournamentsBarIsNoHeaderToTheWave() {
        var reading = Reading(tier: 5, panelWave: 250, headerWave: 241)
        #expect(reading.stale)
        reading.takeBarAsHeat()
        #expect(!reading.stale && reading.headerWave == nil && reading.heatBarWave == 241)
        var unread = Reading(tier: 5, panelWave: 250)
        unread.takeBarAsHeat()
        #expect(unread.heatBarWave == nil && !unread.stale)
    }

    @Test func aTournamentsBoxSaysItsLeague() {
        let said = gameStats(wordsUp([("GAME STATS", 0.5, 0.76), ("Wave 755", 0.5, 0.71), ("Tier 5+", 0.5, 0.615), ("RETRY", 0.3, 0.3), ("HOME", 0.7, 0.3)]))
        #expect(said["tier"] as? Int == 5)
        #expect(said["tournament"] as? String == "5+")
        #expect(gameStats(wordsUp([("GAME STATS", 0.5, 0.76), ("Tier 13", 0.5, 0.615), ("HOME", 0.7, 0.3)]))["tournament"] == nil)
    }

    /// A ticket is bought only from a box the tool opened, at a price read the same on two looks,
    /// within the gems allowed (and the most that may be allowed) and the gems held.
    @Test func aTicketIsBoughtOnlyAtAPriceReadTwiceTheSame() {
        #expect(ticketVerdict(price: 50, again: 50, allowed: 50, held: 292, opened: true) == .buy)
        #expect(ticketVerdict(price: 50, again: 50, allowed: 100, held: nil, opened: true) == .buy)
        func refused(_ verdict: TicketVerdict, _ piece: String) -> Bool { if case .refuse(let why) = verdict { return why.contains(piece) } else { return false } }
        // A digit dropped on one look and not on the other: "50" and then "500".
        #expect(refused(ticketVerdict(price: 50, again: 500, allowed: 100, held: 900, opened: true), "read as 50 gems and then as 500"))
        #expect(refused(ticketVerdict(price: 50, again: nil, allowed: 100, held: 900, opened: true), "could not be read again"))
        // The checks there were before.
        #expect(refused(ticketVerdict(price: 50, again: 50, allowed: 100, held: 900, opened: false), "did not open"))
        #expect(refused(ticketVerdict(price: 0, again: 0, allowed: 100, held: 900, opened: true), "could not be read"))
        #expect(refused(ticketVerdict(price: 90, again: 90, allowed: 50, held: 900, opened: true), "more than the 50 allowed"))
        #expect(refused(ticketVerdict(price: 90, again: 90, allowed: 0, held: 900, opened: true), "no gems were allowed"))
        #expect(refused(ticketVerdict(price: 90, again: 90, allowed: 100, held: 40, opened: true), "40 are held"))
        // No more than the most that may be allowed, whatever limit was asked for.
        #expect(refused(ticketVerdict(price: 250, again: 250, allowed: 5000, held: 9000, opened: true), "more than the 200 allowed"))
        #expect(maxTicketGems == 200)
        #expect(throws: OptionError.self) { _ = try parseOptions(["--auto-start", "--tournament", "--ticket-gems", "201"]) }
        #expect((try? parseOptions(["--auto-start", "--tournament", "--ticket-gems", "200"]))?.ticketGems == 200)
    }
}

/// Against the kept pictures of the runs of 2026-12-04, when TOWER_FIXTURES_ROOT names their folder.
/// They go through the recogniser in use, which other tests replace: so with the program's state.
extension SharedStateTests {
@Suite struct SavedTournamentTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]
    private func saved(_ file: String) -> [Word]? {
        guard let root = Self.root, let image = loadImage("\(root)/\(file)") else { return nil }
        return recognise(image)
    }
    private let catalog = (try? parseBattleConditions(FileManager.default.contents(atPath: battleConditionsPath) ?? Data())) ?? BattleConditionCatalog(names: [])

    @Test(.enabled(if: root != nil)) func theKeptHeatTabIsRead() {
        guard let words = saved("2026-12-04T21-42-17/perks-2026-12-04T22-13-37-088.png") else { return }
        #expect(classify(words) == .battle(modal: .none, popUp: tournamentHeatPopUp))
        let read = HeatTabRead(words, catalog: catalog)
        #expect(read?.tab == .heat && read?.bar == PerkBar(wave: 752, next: 800))
        #expect(read?.rows.map(\.name) == ["Knockback Resistance", "Tank's Ultimate"] && read?.rows.map(\.value) == [50, 80])
    }

    @Test(.enabled(if: root != nil)) func theKeptOverheatTabIsRead() {
        guard let words = saved("2026-12-04T22-27-04/perks-2026-12-04T22-27-40-985.png") else { return }
        #expect(classify(words) == .battle(modal: .none, popUp: tournamentHeatPopUp))
        let read = HeatTabRead(words, catalog: catalog)
        #expect(read?.tab == .overheat)
        #expect(read?.rows.map(\.name) == ["Skip Decay", "Skip Reduction - Multiply", "More Bosses"] && read?.rows.map(\.value) == [1, 1, 1])
    }

    /// A rank the game has not fetched yet is said to be missing, not left out silently (the
    /// second entry of the tournament of 2026-12-11, out/2026-12-11T20-22-00/battle-ended.png).
    @Test func aRankNotShownYetIsSaidSo() {
        func word(_ text: String, _ y: CGFloat) -> Word { Word(text: text, box: CGRect(x: 0.3, y: y, width: 0.4, height: 0.03)) }
        let pending = gameStats([word("TOURNAMENT STATS", 0.78), word("Gold League", 0.72), word("currently at rank: ...", 0.57)])
        #expect(pending["rank"] == nil && pending["rankShown"] as? Bool == false)
        let shown = gameStats([word("TOURNAMENT STATS", 0.78), word("Gold League", 0.72), word("currently at rank: 5", 0.57)])
        #expect(shown["rank"] as? Int == 5 && shown["rankShown"] == nil)
    }

    /// The box the tournament battle of 2026-12-05 02:07 ended on, kept with the tests.
    @Test func theKeptTournamentEndBoxIsRead() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/tournament-stats.png").path
        let image = try #require(loadImage(path))
        let seen = Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
        #expect(seen.screen == .battleEnded && endBox(seen.words) == .tournament)
        #expect(seen.tile == nil && retryButton(in: seen.words) == nil)
        let said = gameStats(seen.words)
        #expect(said["wave"] as? Int == 771 && said["killedBy"] as? String == "Tank")
        #expect(said["league"] as? String == "Gold" && said["rank"] as? Int == 6)
        #expect(said["coinsEarned"] as? String == "2.98M" && said["adCoinsEarned"] as? String == "1.49M")
        #expect(seen.word(#"^MORE\s*STATS$"#) != nil)
    }

    /// The pictures kept on 2026-12-12, read as the driver reads them.
    @Test func theKeptTournamentScreensAreRead() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
        func seen(_ name: String) throws -> [Word] { recognise(try #require(loadImage(folder.appendingPathComponent(name).path))) }
        let held = try seen("main-menu-tournament-open.png")
        #expect(classify(held) == .mainMenu && tournamentOpenWord(in: held) != nil && battleInHand(held) && menuGems(in: held) == 292)
        let free = try seen("main-menu-no-battle.png")
        #expect(classify(free) == .mainMenu && tournamentOpenWord(in: free) != nil && !battleInHand(free))
        // With gems to claim, a CLAIM tile stands over the trophy and "OPEN" is lower (2026-12-15).
        let claim = try seen("main-menu-tournament-open-claim.png")
        let open = try #require(tournamentOpenWord(in: claim), "OPEN is at \(claim.filter { $0.text.contains("OPEN") }.map { ($0.text, $0.box.midX, $0.box.midY) })")
        #expect(classify(claim) == .mainMenu && !battleInHand(claim) && menuGems(in: claim) == 48 && menuTier(in: claim)?.tier == 7)
        // Where the tap lands: on the trophy, between the tile's CLAIM and OPEN (0.752 up in the picture).
        #expect(abs(open.box.midY + tournamentTrophyAbove - 0.752) < 0.02)
        // The first visit to a tournament shows its free ticket, to be claimed (2026-12-15).
        let given = try seen("tournament-ticket-claim.png")
        #expect(ticketClaimButton(in: given)?.text == "CLAIM" && !isTournamentScreen(given))
        // The main menu's own CLAIM, of gems, is not the ticket's.
        #expect(ticketClaimButton(in: claim) == nil)
        let screen = try seen("tournament-menu-no-ticket.png")
        #expect(isTournamentScreen(screen) && tournamentBattleButton(in: screen) != nil && tournamentScreenLeague(in: screen) == "Gold")
        #expect(menuGems(in: screen) == 292 && tournamentTimeLeft(in: screen) != nil)
        #expect(ticketClaimButton(in: screen) == nil)
        #expect(ticketBox(in: try seen("tournament-buy-ticket.png"))?.price == 20)
        // The heat shown before the battle, with the BATTLE that uses the ticket under it: no battle yet.
        let heat = try seen("tournament-heat-before-battle.png")
        let start = try #require(tournamentStartButton(in: heat))
        #expect(abs(start.box.midY - 0.067) < 0.01 && heatTab(in: heat) == .heat)
        #expect(tournamentStartButton(in: screen) == nil && tournamentBattleButton(in: heat) == nil)
    }

    /// A Wave Info panel of the Intro Sprint (W250, its bar "241 / 250"), read as the lane reads it.
    @Test(.enabled(if: root != nil)) func theKeptSprintPanelIsNotStale() {
        guard let root = Self.root, let image = loadImage("\(root)/2026-12-05T02-45-46/2026-12-05T02-45-49-643.png") else { return }
        var reading = readPanel(image)
        #expect(reading.panelWave == 250 && reading.headerWave == 241 && reading.stale)
        reading.takeBarAsHeat()
        #expect(!reading.stale && reading.heatBarWave == 241)
    }

    @Test(.enabled(if: root != nil)) func theTileOfAKeptTournamentSaysItIsOne() {
        for file in ["2026-12-04T21-42-17/peek-2026-12-04T21-42-37-988.png", "2026-12-04T22-27-04/peek-2026-12-04T22-27-28-450.png"] {
            guard let words = saved(file) else { continue }
            #expect(tournamentTier(in: words) == "5+")
        }
        if let words = saved("2026-12-04T08-11-27/peek-2026-12-04T08-15-03-870.png") { #expect(tournamentTier(in: words) == nil) }
    }
}
}
