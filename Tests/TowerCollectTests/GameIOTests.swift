// The one door between the tool and the game (GameIO.swift): a loop that works the game, run
// against a run of screens a test gives, and held to what it taps. No game, and no waiting.

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// The upgrade panel of a paused battle that sells Damage, for a test: the kept picture of the Attack tab
/// with its cash, its multiplier and Damage's price painted over by what the test's game has now. The tool
/// reads the picture as it reads the game's, so what is tried is the whole of a buy.
private final class PanelGame: @unchecked Sendable {
    let info: UpgradeInfo
    var gained: Int
    var cash: Double
    var label = "x1"
    var choosing = false
    /// Levels bought by each tap on the card, and taps the game would not take at that multiplier.
    var bought: [Int] = []
    var refusedTaps = 0
    /// A panel that stays at x1 whatever is picked; the price it writes at another multiplier than x1, as a share
    /// of the right one; and what is done after a burst on the card.
    var stuckAtX1 = false
    var priceShare = 1.0
    var afterBurst: ((PanelGame) -> Void)? = nil
    /// How far right of its place the row of choices is drawn, picture by picture, as it slides in. A tap lands on
    /// the row as it rests: by then it has arrived. And what was picked.
    var slide: [Double] = []
    var picked: [String] = []
    private var sliding: [Double] = []
    private let base: CGImage
    private var drawn: Look? = nil

    init(_ info: UpgradeInfo, gained: Int, cash: Double) throws {
        (self.info, self.gained, self.cash) = (info, gained, cash)
        base = try #require(loadImage("\(testFixtures)/upgrade-panel-attack.png"))
    }

    var step: Int { Int(label.dropFirst()) ?? 1 }
    private var price: Double? { info.cost(gained: gained, levels: step) }

    func rule(_ tap: TapRecord?) -> Look {
        if let tap = tap, let across = tap.across, let down = tap.down {
            drawn = nil
            if choosing, abs(down - 0.638) < 0.02 {
                let places = multiplierChoiceAcross.merging([label: 0.826]) { first, _ in first }
                let picked = places.min { abs($0.value - across) < abs($1.value - across) }!.key
                self.picked.append(picked)
                if !stuckAtX1 { label = picked }
                choosing = false
            } else if abs(down - 0.638) < 0.02, across > 0.75 {
                choosing = true
                sliding = slide
            } else if abs(across - 0.397) < 0.05, abs(down - 0.745) < 0.03 {
                for _ in 0..<tap.count {
                    if let price = price, price <= cash { (cash, gained) = (cash - price, gained + step); bought.append(step) } else { refusedTaps += 1 }
                }
                afterBurst?(self)
            }
        }
        if let drawn = drawn, sliding.isEmpty { return drawn }
        let look = draw(slid: sliding.first ?? 0)
        if sliding.isEmpty { drawn = look } else { sliding.removeFirst() }
        return look
    }

    private func draw(slid: Double) -> Look {
        let width = base.width, height = base.height
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Places in the picture's pixels, from its top left.
        func paint(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
            context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
            context.fill(CGRect(x: x, y: CGFloat(height) - y - h, width: w, height: h))
        }
        func write(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, centred: Bool = true) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white]))
            let wide = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            context.textPosition = CGPoint(x: centred ? x - wide / 2 : x, y: CGFloat(height) - y - size * 0.36)
            CTLineDraw(line, context)
        }
        func money(_ value: Double) -> String {
            guard value >= 1000 else { return "$ \(Int(value))" }
            let unit = Int(log10(value) / 3), cut = shownCash(value) / pow(1000, Double(unit))
            return "$ " + String(format: "%.2f", cut) + ["", "K", "M", "B", "T"][unit]
        }
        func button(_ text: String, x: CGFloat) {
            paint(x - 58, 1188, 116, 50, 0.04, 0.08, 0.18)
            write(text, x: x, y: 1213, size: 32)
        }
        paint(20, 90, 215, 70, 0.08, 0.09, 0.12)
        write(money(cash), x: 33, y: 125, size: 44, centred: false)
        paint(405, 1397, 208, 40, 0.10, 0.11, 0.33)
        write(gained >= info.maxLevel ? "Max" : price.map { money(step == 1 ? $0 : $0 * priceShare) } ?? "", x: 509, y: 1416, size: 34)
        if choosing {
            paint(0, 1166, 1284, 92, 0.29, 0.60, 0.77)
            // (What has not come out from behind the one in use is not seen.)
            for (text, across) in multiplierChoiceAcross where slid == 0 || across + slid < 0.74 { button(text, x: CGFloat(across + slid) * 1284) }
        }
        button(label, x: 1061)
        let image = context.makeImage()!
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
    }

    /// `levels` of Damage bought by the driver's own loop.
    func buy(_ levels: Int, state: UpgradeState, taps: Int = 300, held: Double = 0) -> (result: BuyResult, taps: [TapRecord], left: Int) {
        var left = taps
        let buy = PlannedBuy(key: info.key, name: info.name, levels: levels, cost: info.cost(gained: gained, levels: levels) ?? .infinity,
                             fromLevel: gained, fromGained: gained, aim: gained + levels)
        let run = withScriptedGame(ScriptedGame(rule: { self.rule($0) })) { buyLevels(info, buy: buy, state: state, taps: &left, infoAllowed: false, held: held) }
        return (run.result, run.taps.filter { $0.purpose == .upgrade }, left)
    }
}

/// Words by their text and where their middle is (across, and UP from the bottom, as the
/// recogniser gives them).
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) }
}

private func look(_ given: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: context.makeImage()!, words: words(given))
}

// The screens a tournament is entered through, as they were read (TournamentModeTests).
private let menu = [("292", 0.433, 0.940), ("BATTLE", 0.097, 0.900), ("OPEN", 0.087, 0.769), ("Highest Wave: 4351", 0.502, 0.373), ("BATTLE", 0.502, 0.183)]
private let menuInBattle = [("292", 0.433, 0.940), ("BATTLE", 0.097, 0.900), ("OPEN", 0.087, 0.769), ("Highest Wave: 4351", 0.502, 0.373), ("RESUME BATTLE", 0.502, 0.183)]
private let tournament = [("292", 0.433, 0.940), ("TOURNAMENT", 0.156, 0.900), ("Gold League", 0.499, 0.769), ("BATTLE", 0.520, 0.189),
                          ("Time left to join: 13m 20s", 0.499, 0.124), ("Tap To Return To Game", 0.500, 0.048)]
private func ticket(_ price: String) -> [(String, Double, Double)] {
    [("Buy Ticket", 0.501, 0.635), ("Get another ticket to try again and", 0.499, 0.482), (price, 0.633, 0.360), ("Cancel", 0.362, 0.359)]
}
// The battle screen: the tile with its tier over it, the speed in its strip, the health bar.
private let battle = [("242", 0.11, 0.858), ("x5.0", 0.70, 0.495), ("Tier 5+", 0.58, 0.45), ("Wave 1", 0.582, 0.432), ("29.09B / 29.09B", 0.30, 0.417)]

/// A kept picture of the game's whole window as a screen of a test's game: its words read by the
/// recogniser, as a look reads them.
private func screen(_ name: String) throws -> Look {
    let image = try #require(loadImage("\(testFixtures)/\(name)"))
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
}

/// TheTowerSDK's price table for Damage, as in-run-upgrades.ts reads it (`pnpm install`).
private let damageTable: UpgradeTable = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../node_modules/@beardedunicorn/thetowersdk/dist/data/workshop/table.json")
    let root = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: [String: [String: Any]]] ?? [:]
    let prices = (0..<6000).compactMap { (root["Damage"]?[String($0)]?["cash"] as? NSNumber)?.doubleValue }
    return UpgradeTable(upgrades: [UpgradeInfo(key: UpgradeKey(tab: .attack, index: 0), name: "Damage", stat: "Damage", maxLevel: 6000, prices: prices)])
}()

extension SharedStateTests {
@Suite struct GameIOTests {
    private func purposes(_ taps: [TapRecord]) -> [TapPurpose] { taps.map(\.purpose) }

    @Test func aTournamentIsEnteredWithATicketInHandByTheTrophyAndItsBattle() {
        let run = withScriptedGame([look(menu), look(tournament), look(battle)]) { enterTournament(ticketGems: 0) }
        #expect(run.result.done && run.result.message?.hasPrefix("Entered with a ticket already held") == true)
        // The trophy, then the tournament's BATTLE: two taps in the game's menus, and nothing that spends.
        #expect(purposes(run.taps) == [.menu, .menu])
        #expect(run.taps.allSatisfy { $0.kind == "tap" && !$0.sent })
    }

    @Test func theFreeTicketIsClaimedOnTheWayInAndItsSkipIsNotTapped() {
        // The first visit to a tournament (2026-12-15): the ticket given, then the tournament's screen.
        let given = [("SKIP", 0.766, 0.938), ("1 TICKET", 0.504, 0.387), ("CLAIM", 0.497, 0.134)]
        let run = withScriptedGame([look(menu), look(given), look(tournament), look(battle)]) { enterTournament(ticketGems: 0) }
        #expect(run.result.done && run.result.message?.hasPrefix("Entered with a ticket already held") == true)
        #expect(purposes(run.taps) == [.menu, .claim, .menu] && run.taps[1].across == 0.497)
        // A CLAIM that does nothing is not tapped for ever.
        let stuck = withScriptedGame([look(menu), look(given)]) { enterTournament(ticketGems: 0) }
        #expect(!stuck.result.done && purposes(stuck.taps) == [.menu, .claim, .claim, .claim])
    }

    @Test func theHeatShownBeforeTheBattleIsNotTakenForTheBattle() {
        // With a ticket in hand (2026-12-15): BATTLE opens the heat, and the BATTLE under it uses the ticket.
        let heat = [("TOURNAMENT HEAT", 0.533, 0.869), ("Heat", 0.333, 0.731), ("Overheat", 0.673, 0.731), ("Armored Enemies", 0.29, 0.61), ("Level 1", 0.784, 0.61)]
        let before = heat + [("BATTLE", 0.520, 0.067)]
        let run = withScriptedGame([look(menu), look(tournament), look(before), look(battle)]) { enterTournament(ticketGems: 0) }
        #expect(run.result.done && purposes(run.taps) == [.menu, .menu, .start])
        // The heat that stays, its BATTLE read or not, is never said to be a battle entered.
        let stuck = withScriptedGame([look(menu), look(tournament), look(before)]) { enterTournament(ticketGems: 0) }
        #expect(!stuck.result.done && purposes(stuck.taps) == [.menu, .menu, .start, .start, .start])
        let unread = withScriptedGame([look(menu), look(tournament), look(heat)]) { enterTournament(ticketGems: 0) }
        #expect(!unread.result.done && purposes(unread.taps) == [.menu, .menu])
        // Nor does it make the battle in hand a tournament's, before there is one.
        let watch = driver.tournament
        defer { driver.tournament = watch }
        driver.tournament = TournamentWatch()
        noteBattleKind(look(before))
        #expect(!driver.tournament.isTournament)
    }

    @Test func aStartFromATournamentsOwnScreensGoesByTheMainMenu() {
        let given = look([("SKIP", 0.766, 0.938), ("1 TICKET", 0.504, 0.387), ("CLAIM", 0.497, 0.134)])
        let heat = look([("TOURNAMENT HEAT", 0.533, 0.869), ("Heat", 0.333, 0.731), ("Overheat", 0.673, 0.731), ("BATTLE", 0.520, 0.067)])
        #expect(tournamentWayToMenu(given)?.purpose == .claim && tournamentWayToMenu(heat)?.purpose == .close)
        #expect(tournamentWayToMenu(look(tournament))?.purpose == .menu)
        // The main menu is there already, and a battle is not left.
        #expect(tournamentWayToMenu(look(menu)) == nil && tournamentWayToMenu(look(battle)) == nil)
    }

    @Test func aScreenNotKnownAfterTheTournamentsBattleIsNotTapped() {
        // A box nobody has seen yet, with a button that looks like one to press: left alone, and said.
        let strange = [("Something New", 0.5, 0.6), ("BATTLE", 0.62, 0.36), ("Cancel", 0.36, 0.36)]
        let run = withScriptedGame([look(menu), look(tournament), look(strange)]) { enterTournament(ticketGems: 50) }
        #expect(!run.result.done && run.result.message?.contains("the game showed") == true)
        // The trophy and the tournament's own BATTLE, and nothing after them.
        #expect(purposes(run.taps) == [.menu, .menu])
    }

    @Test func aTicketIsBoughtOnlyWhenItsPriceReadsTheSameTwice() {
        // The box says 20, and 20 again: bought, and the battle is seen to start.
        let bought = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(ticket("20")), look(battle)]) { enterTournament(ticketGems: 50) }
        #expect(bought.result.done && bought.result.message?.contains("bought for 20 gems") == true)
        #expect(purposes(bought.taps) == [.menu, .menu, .ticket])
        // The price tapped is the box's own, where the second look found it.
        #expect(bought.taps.last?.across == 0.633)
        // 20, and then 200 (a digit dropped on the first look): cancelled, nothing spent.
        let misread = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(ticket("200")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!misread.result.done && misread.result.message?.contains("read as 20 gems and then as 200") == true)
        #expect(!purposes(misread.taps).contains(.ticket))
        // The Cancel is what is tapped in its place.
        #expect(misread.taps.contains { $0.across == 0.362 && $0.purpose == .close })
    }

    @Test func noTicketIsBoughtBeyondWhatIsAllowedOrFromABoxTheToolDidNotOpen() {
        let dear = withScriptedGame([look(menu), look(tournament), look(ticket("90")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!dear.result.done && dear.result.message?.contains("more than the 50 allowed") == true && !purposes(dear.taps).contains(.ticket))
        let none = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(tournament), look(menu)]) { enterTournament(ticketGems: 0) }
        #expect(!none.result.done && none.result.message?.contains("no gems were allowed") == true && !purposes(none.taps).contains(.ticket))
        // A box that was open before the tool pressed anything is cancelled, whatever it costs.
        let found = withScriptedGame([look(ticket("20")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!found.result.done && found.result.message?.contains("did not open") == true && !purposes(found.taps).contains(.ticket))
        // Never with a battle in hand: nothing at all is tapped.
        let inHand = withScriptedGame([look(menuInBattle)]) { enterTournament(ticketGems: 50) }
        #expect(!inHand.result.done && inHand.taps.isEmpty)
    }

    @Test func theFreeExtraTicketIsTakenByItsPlayButtonWhateverGemsAreAllowed() throws {
        // As the run of 2026-12-16 14:35 stood before it and stopped: Buy Ticket with a play button, no price.
        let play = try screen("tournament-ticket-play.png")
        // The battle follows the press, or the tournament's screen with the ticket in hand: both are entered.
        let once = withScriptedGame([look(menu), look(tournament), play, look(battle)]) { enterTournament(ticketGems: 0) }
        #expect(once.result.done && once.result.message?.hasPrefix("Entered with the free extra ticket") == true)
        #expect(purposes(once.taps) == [.menu, .menu, .claim])
        #expect(once.taps.last?.across == 0.643 && once.taps.last?.down == 0.639)
        let again = withScriptedGame([look(menu), look(tournament), play, look(tournament), look(battle)]) { enterTournament(ticketGems: 20) }
        #expect(again.result.done && purposes(again.taps) == [.menu, .menu, .claim, .menu])
        // A press that does nothing is not made for ever, and a box the tool did not open is cancelled.
        let stuck = withScriptedGame([look(menu), look(tournament), play]) { enterTournament(ticketGems: 20) }
        #expect(!stuck.result.done && purposes(stuck.taps) == [.menu, .menu, .claim, .claim, .claim])
        let found = withScriptedGame([play, look(tournament), look(menu)]) { enterTournament(ticketGems: 20) }
        #expect(!found.result.done && purposes(found.taps) == [.close, .menu])
        // A start with the box left open goes by its Cancel to the main menu.
        #expect(tournamentWayToMenu(play)?.purpose == .close)
    }

    @Test func aPriceThatWasNotReadIsNotTakenForTheFreeTicket() throws {
        // The box that costs 20 gems, its figure missed by the recogniser: the words are the free ticket's.
        let priced = try screen("tournament-buy-ticket.png")
        let unread = Look(window: priced.window, image: priced.image, words: priced.words.filter { ticketBox(in: priced.words)?.buy.text != $0.text })
        #expect(ticketBox(in: unread.words) == nil && freeTicketBox(unread) == nil)
        let run = withScriptedGame([look(menu), look(tournament), unread]) { enterTournament(ticketGems: 20) }
        #expect(!run.result.done && purposes(run.taps) == [.menu, .menu])
        // Nor is a figure read beside the play button's drawing pressed as free.
        let play = try screen("tournament-ticket-play.png")
        #expect(freeTicketBox(play) != nil && ticketBox(in: play.words) == nil)
        #expect(freeTicketBox(Look(window: play.window, image: play.image, words: words(ticket("20")))) == nil)
    }

    @Test func aTapIsWrittenDownWithWhatItWasForAndWhereItWent() {
        let record = TapRecord(kind: "burst", purpose: .upgrade, across: 0.25, down: 0.75, count: 6, sent: false)
        let line = tapLine(record, at: "2026-12-14T10-00-00-000", title: "Tier7-Wave12")
        #expect(line == #"{"across":0.25,"at":"2026-12-14T10-00-00-000","count":6,"down":0.75,"kind":"burst","purpose":"upgrade","sent":false,"title":"Tier7-Wave12"}"#)
        #expect(tapLine(TapRecord(kind: "tap", purpose: .step), at: "t", title: nil) == #"{"at":"t","kind":"tap","purpose":"step","sent":true}"#)
        // Nothing is sent to a test's game, nor under --observe; with neither, it is.
        #expect(sendsToGame)
        #expect(withScriptedGame([]) { sendsToGame }.result == false)
        observeOnly = true
        #expect(!sendsToGame)
        observeOnly = false
        #expect(throws: OptionError.self) { _ = try parseOptions(["--no-stats", "--observe"]) }
        #expect((try? parseOptions(["--observe"]))?.observe == true)
    }

    @Test func observingIsTakenWithTheOptionsBeforeAnythingIsTapped() throws {
        let was = options
        defer { options = was; observeOnly = false }
        takeOptions(try parseOptions(["--observe", "--auto-start"]))
        #expect(options.autoStart && !sendsToGame)
        takeOptions(Options())
        #expect(sendsToGame)
    }

    @Test func aTournamentsBattleThatDoesNothingIsRecordedWithWhatWasSpentOnIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let was = outDir
        outDir = folder
        defer { outDir = was; try? FileManager.default.removeItem(atPath: folder) }
        // A ticket bought, and then the tournament's screen again, whose BATTLE starts nothing.
        let run = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(ticket("20")), look(tournament)]) { enterTournament(ticketGems: 50) }
        #expect(!run.result.done && run.result.message?.contains("bought for 20 gems") == true)
        let events = try String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8).split(separator: "\n").filter { $0.contains("tournamentEntry") }
        #expect(events.count == 1)
        #expect(events.first?.contains(#""pressed":true"#) == true && events.first?.contains(#""price":20"#) == true)
        // With none bought it says what it was, and that BATTLE was pressed.
        let idle = withScriptedGame([look(menu), look(tournament)]) { enterTournament(ticketGems: 0) }
        #expect(idle.result.message == "The tournament's BATTLE did nothing" && purposes(idle.taps) == [.menu, .menu, .menu, .menu, .menu])
    }


    // MARK: The way back

    @Test func theWayBackTapsTheTileOfTheBattleScreenAndNothingOnAScreenItDoesNotKnow() {
        driver.menuLooks = 0
        // The battle screen with nothing over it: the tile is tapped, to open the modal.
        let home = withScriptedGame([look(battle)]) { findTheWayBack() }
        #expect(home.result == nil && home.taps.count == 1 && home.taps[0].purpose == .modal)
        #expect(home.taps[0].across == 0.582)
        // A screen with a "Wave N" on it and nothing else of the battle's: not known, not tapped.
        let other = withScriptedGame([look([("Wave 605", 0.5, 0.6), ("Wave 580", 0.5, 0.5), ("BATTLE HISTORY", 0.5, 0.9)])]) { findTheWayBack() }
        #expect(other.result == nil && other.taps.isEmpty)
        // The main menu is the battle's end once it is seen twice, and nothing on it is tapped.
        let ended = withScriptedGame([look(menu)]) { [findTheWayBack(), findTheWayBack()] }
        #expect(ended.result == [nil, "the game is back at its main menu"] && ended.taps.isEmpty)
        driver.menuLooks = 0
    }

    // MARK: A tournament's end box

    private var tournamentBox: Look { look([("TOURNAMENT STATS", 0.5, 0.776), ("Gold League", 0.5, 0.716), ("Wave 936", 0.5, 0.67), ("currently at rank: 4", 0.5, 0.567), ("More Stats", 0.5, 0.492), ("OK", 0.5, 0.222)]) }

    // 2026-12-16 15:22: OK was tapped, and what came was neither the box nor the main menu.
    @Test func aTournamentsBoxIsLeftForTheMainMenuByWayOfTheTournamentsOwnScreen() {
        let by = withScriptedGame([tournamentBox, look(tournament), look(menu)], answering: true) { closeTournamentBox() }
        #expect(by.result && purposes(by.taps) == [.close, .menu])
        #expect(by.taps.last?.down == 0.952)
        let straight = withScriptedGame([tournamentBox, look(menu)], answering: true) { closeTournamentBox() }
        #expect(straight.result && purposes(straight.taps) == [.close])
    }

    @Test func theMainMenuATournamentsBoxIsLeftForIsKnownToBeShowing() {
        let before = driver.screenSeen
        defer { driver.screenSeen = before }
        driver.screenSeen = .battleEnded
        _ = withScriptedGame([tournamentBox, look(menu)], answering: true) { closeTournamentBox() }
        // (What `restartBattle` goes by: at the menu there is no RETRY to tap, or to say was tapped.)
        #expect(driver.screenSeen == .mainMenu)
    }


    @Test func aScreenNotKnownAfterATournamentsBoxIsNotTapped() {
        let unknown = withScriptedGame([tournamentBox, look([("SOMETHING NEW", 0.5, 0.5), ("CONTINUE", 0.5, 0.2)])], answering: true) { closeTournamentBox() }
        #expect(!unknown.result && purposes(unknown.taps) == [.close])
    }

    // MARK: A battle's end

    private func column(_ name: String) -> Look { look(battle + [(name, 0.912, 0.564)]) }
    private var ended: Look { look([("GAME STATS", 0.5, 0.8), ("Tier 7", 0.5, 0.7), ("Wave 1", 0.5, 0.65), ("RETRY", 0.35, 0.2), ("HOME", 0.65, 0.2)]) }
    private var exitBox: Look { look([("EXIT BATTLE", 0.5, 0.571), ("What would you like to do?", 0.502, 0.522), ("Surrender", 0.361, 0.424), ("Go Home", 0.64, 0.424)]) }
    /// The box of 2026-12-16 06:58, over the column its button stands in.
    private var roundBox: Look {
        look([("END ROUND", 0.912, 0.564), ("END ROUND", 0.5, 0.585), ("Are you sure you want to end the", 0.5, 0.538), ("round?", 0.5, 0.512), ("No", 0.36, 0.412), ("Yes", 0.639, 0.412)])
    }

    /// Runs `body` with the driver and the options as a run's are at a battle, and puts both back.
    private func inABattle<T>(_ body: () throws -> T) rethrows -> T {
        let (was, asked, facts) = (driver, options, remoteFacts.withLock { $0 })
        let before = (driver.endedByTool, driver.stopAfterBattle, driver.nextTier, driver.nextTournament, driver.farmAfterTournament, driver.battleLeftSince, driver.screenSeen, driver.tournament, driver.menuLooks)
        defer {
            options = asked
            remoteFacts.withLock { $0 = facts }
            (was.endedByTool, was.stopAfterBattle, was.nextTier, was.nextTournament, was.farmAfterTournament, was.battleLeftSince, was.screenSeen, was.tournament, was.menuLooks) = before
            nothingKnownSince = nil
        }
        options = Options()
        options.stats = true
        (driver.endedByTool, driver.stopAfterBattle, driver.nextTier, driver.nextTournament, driver.farmAfterTournament, driver.battleLeftSince, driver.menuLooks) = (false, false, nil, nil, nil, nil, 0)
        driver.tournament = TournamentWatch()
        nothingKnownSince = nil
        _ = takeDriverCommands()
        return try body()
    }

    @Test func aBattleIsEndedUnderEitherNameOfTheMenusButton() {
        inABattle {
            let usual = withScriptedGame([look(battle), column("EXIT BATTLE"), exitBox, ended], answering: true) { surrenderBattle(paused: true) }
            #expect(usual.result.done && purposes(usual.taps) == [.menu, .menu, .surrender] && usual.taps[2].across == 0.361)
            // A battle's first waves: END ROUND, and its Yes, once.
            let early = withScriptedGame([look(battle), column("END ROUND"), roundBox, ended], answering: true) { surrenderBattle(paused: true) }
            #expect(early.result.done && purposes(early.taps) == [.menu, .menu, .surrender] && early.taps[2].across == 0.639)
            // It may come out at the main menu: over too, but not with the battle left in hand there.
            let home = withScriptedGame([look(battle), column("END ROUND"), roundBox, look(menu)], answering: true) { surrenderBattle(paused: true) }
            #expect(home.result.done && driver.endedByTool)
            driver.endedByTool = false
            let left = withScriptedGame([look(battle), column("END ROUND"), roundBox, look(menuInBattle)], answering: true) { surrenderBattle(paused: true) }
            #expect(!left.result.done && !driver.endedByTool)
        }
    }

    @Test func aBoxLeftOpenIsAnsweredAndABattleAlreadyOverIsNotTapped() {
        inABattle {
            let open = withScriptedGame([roundBox, ended], answering: true) { surrenderBattle(paused: true) }
            #expect(open.result.done && purposes(open.taps) == [.surrender])
            let over = withScriptedGame([ended], answering: true) { surrenderBattle(paused: true) }
            #expect(over.result.done && over.taps.isEmpty && driver.endedByTool)
        }
    }

    @Test func aBattleThatWillNotEndIsGivenBackWithItsBoxClosedByNo() {
        inABattle {
            // Yes does nothing three times; then No closes the box, and the column is closed after it.
            let stuck = withScriptedGame([column("END ROUND"), roundBox, roundBox, roundBox, roundBox, column("END ROUND"), look(battle)], answering: true) { surrenderBattle(paused: true) }
            #expect(!stuck.result.done && purposes(stuck.taps) == [.menu, .surrender, .surrender, .surrender, .close, .menu])
            #expect(stuck.taps[4].across == 0.36 && stuck.result.message?.contains("still be open") == false && !driver.endedByTool)
        }
    }

    @Test func aBoxNotKnownAfterEndRoundIsNotAnswered() {
        inABattle {
            let strange = look([("END ROUND", 0.5, 0.571), ("Claim a reward first?", 0.5, 0.522), ("Yes", 0.361, 0.424), ("No", 0.64, 0.424)])
            let run = withScriptedGame([column("END ROUND"), strange], answering: true) { surrenderBattle(paused: true) }
            #expect(!run.result.done && run.result.message?.contains("no box the capture knows was read") == true && run.result.message?.contains("still be open") == true)
            #expect(!purposes(run.taps).contains(.surrender) && !run.taps.contains { $0.across == 0.361 || $0.across == 0.64 })
        }
    }

    // MARK: What follows

    // 2026-12-27: asked for x6.5 from the Mac app, the game stood at x6.1. The speed perk adds x1.00 and a part
    // more by a lab, which the control gives as one last click over x6.0; the tool had stopped at x6.0.
    @Test func withTheSpeedPerkTheGameIsRaisedPastTheLastHalfToItsTop() {
        let seenBefore = driver.speedSeen
        defer { driver.speedSeen = seenBefore }
        func raised(over ladder: [String], from reached: Double) -> (top: Double, taps: Int) {
            var at = 0
            let game = ScriptedGame { tap in
                if let tap = tap, tap.purpose == .speed, at < ladder.count - 1 { at += 1 }
                return look(battle.map { $0.0 == "x5.0" ? (ladder[at], $0.1, $0.2) : $0 })
            }
            let ran = withScriptedGame(game) { speedToItsTop(above: reached) }
            return (ran.result, ran.taps.count { $0.purpose == .speed })
        }
        // One click that raised it, and one that found no more.
        #expect(raised(over: ["x6.0", "x6.1"], from: 6) == (6.1, 2))
        #expect(driver.speedSeen == 6.1)
        // No part over x1.00 (the lab not researched): x6.0 is the top, found by the one click.
        #expect(raised(over: ["x6.0"], from: 6) == (6, 1))
        // A look that does not show the speed just reached taps nothing.
        #expect(raised(over: ["x5.0", "x5.5"], from: 6) == (6, 0))
    }

    @Test func endBattleStopsTheRunWhateverAutoRestartSaysButForABattleAskedFor() {
        func end() -> Bool {
            queueDriverCommand(DriverCommand(name: "endBattle", battle: driver.battles))
            // (The game stands at x0.0 already: its pause takes no click.)
            let paused = battle.map { $0.0 == "x5.0" ? ("x0.0", $0.1, $0.2) : $0 }
            return withScriptedGame([look(paused), column("END ROUND"), roundBox, ended], answering: true) { doDriverCommands(at: .battle); return driver.endedByTool }.result
        }
        for restart in [true, false] {
            inABattle {
                options.autoRestart = restart
                #expect(goesOn(after: .battleEnded, autoRestart: restart) == restart)
                #expect(end() && driver.stopAfterBattle && !goesOn(after: .battleEnded, autoRestart: restart) && !goesOn(after: .mainMenu, autoRestart: restart))
                // The setting is the player's, and is left.
                #expect(options.autoRestart == restart)
                // HOME is the one tap that follows.
                driver.screenSeen = .battleEnded
                let home = withScriptedGame([ended, look(menu)], answering: true) { leaveForHome() }
                #expect(home.result == "The game is at its main menu" && home.taps.count == 1 && home.taps[0].across == 0.65)
            }
        }
        inABattle {
            driver.nextTier = 9
            #expect(end() && !driver.stopAfterBattle && goesOn(after: .battleEnded, autoRestart: false) && goesOn(after: .mainMenu, autoRestart: false))
        }
        // A player gone to the main menu by hand is not given a battle by auto-restart.
        inABattle { #expect(!goesOn(after: .mainMenu, autoRestart: true)) }
    }

    @Test func oneLookThatMissesHomeDoesNotLeaveTheGameOnItsEndBox() {
        inABattle {
            driver.screenSeen = .battleEnded
            // HOME not read, and then a look that is taken for the battle: each is looked at again.
            let noHome = look([("GAME STATS", 0.5, 0.8), ("Wave 2", 0.5, 0.65), ("RETRY", 0.35, 0.2)])
            for missed in [noHome, look(battle)] {
                let run = withScriptedGame([missed, ended, look(menu)]) { leaveForHome() }
                #expect(run.result == "The game is at its main menu" && run.taps.count == 1 && run.taps[0].across == 0.65)
            }
            // A tournament's box that stays is the player's still, and the answer says so.
            let box = look([("TOURNAMENT STATS", 0.5, 0.8), ("Wave 771", 0.5, 0.65), ("OK", 0.5, 0.2)])
            let left = withScriptedGame([box]) { goToHomeTab(.battle) }
            #expect(left.result.look == nil && left.result.why?.contains("player's to close") == true && left.taps.isEmpty)
        }
    }

    @Test func aBattleEndedFromAPauseDoesNotWaitForResume() {
        inABattle {
            options.app = "no such game"
            requestPause()
            defer { requestResume() }
            queueDriverCommand(DriverCommand(name: "endBattle", battle: driver.battles))
            _ = withScriptedGame([look(battle), column("EXIT BATTLE"), exitBox, ended], answering: true) { waitWhilePaused() }
            #expect(!pauseRequested && driver.endedByTool && driver.stopAfterBattle)
        }
    }

    /// Runs `body` with a battle of `kind` on Tier 7 just ended, with auto-restart on, and puts all back.
    private func afterABattle(_ kind: BattleKind, asked: String?, _ body: () -> Void) {
        let (key, was) = (lastPanelKey, driver.battleKind)
        defer { (lastPanelKey, driver.battleKind) = (key, was) }
        inABattle {
            (lastPanelKey, driver.battleKind) = ("Tier7-Wave1626", kind)
            (options.autoRestart, options.dissonant) = (true, asked)
            remoteFacts.withLock { $0.dissonant = nil }
            body()
        }
    }

    // The night of 2026-12-15: four runs without Defense, one after another, and only the second went further.
    @Test func aDissonantRunIsMadeOnceAndAUsualBattleOnItsTierComesAfterIt() {
        afterABattle(.dissonant(.defense), asked: "defense") {
            remoteFacts.withLock { $0.dissonant = "Defense" }
            #expect(farmAfterDissonant() && options.dissonant == nil && driver.nextTier == 7)
            #expect(remoteFacts.withLock { $0.dissonant } == nil)
        }
        // After a crash only the game's export says what the battle was.
        afterABattle(.unknown, asked: nil) {
            #expect(!farmAfterDissonant() && driver.nextTier == nil)
            remoteFacts.withLock { $0.dissonant = "Defense" }
            #expect(farmAfterDissonant() && driver.nextTier == 7)
        }
    }

    @Test func aDissonantRunAskedForBehindAnotherBattleIsStillStarted() {
        // Behind a farm's battle, and behind a Dissonant run of another tab.
        for kind in [BattleKind.usual, .dissonant(.attack)] {
            afterABattle(kind, asked: "utility") {
                driver.nextTier = 8
                #expect(!farmAfterDissonant() && options.dissonant == "utility" && driver.nextTier == 8)
            }
        }
        // A usual battle with nothing asked for after it is none of this.
        afterABattle(.usual, asked: nil) { #expect(!farmAfterDissonant() && driver.nextTier == nil) }
    }

    @Test func aTournamentAfterADissonantRunGoesBackToAUsualFarm() {
        afterABattle(.dissonant(.utility), asked: "utility") {
            #expect(farmInHand() == Driver.Farm(tier: 7, dissonant: nil))
            driver.nextTournament = 0
            // The tournament comes first, and its own farm says the tier after it.
            #expect(farmAfterDissonant() && options.dissonant == nil && driver.nextTier == nil && driver.nextTournament == 0)
            // One cut short for the tournament was not played out: it is made again.
            options.dissonant = "utility"
            #expect(farmInHand(finished: false) == Driver.Farm(tier: 7, dissonant: "utility"))
        }
        // A farm's battle in hand with a Dissonant run asked for after it keeps what was asked.
        afterABattle(.usual, asked: "utility") { #expect(farmInHand() == Driver.Farm(tier: 7, dissonant: "utility")) }
    }

    // MARK: A Dissonant run ended at a wave (EndWave.swift)

    /// Runs `body` in a Dissonant run on Tier 6 to be ended at `set`, its title and its tile at these waves, and puts all back.
    private func inARunToEnd(at set: Int?, title: Int, tile: Int, kind: BattleKind = .dissonant(.attack), _ body: () -> Void) {
        let (key, was, tileWas, taps) = (lastPanelKey, driver.battleKind, home.tileWave, driver.battles)
        defer { letEndWaveGo(); (lastPanelKey, driver.battleKind, home.tileWave, driver.battles) = (key, was, tileWas, taps) }
        // (A scripted game's picture is two pixels across: the system's recogniser fails on it, and with no text
        // read no battle is ended at a wave.)
        recogniser.replace { _, _, _, _ in [] }
        defer { recogniser.replace() }
        inABattle {
            letEndWaveGo()
            (lastPanelKey, driver.battleKind, home.tileWave) = ("Tier6-Wave\(title)", kind, tile)
            options.ask(dissonant: "attack", endWave: set)
            takeEndWaveAsked()
            body()
        }
    }
    private var standing: Look { look(battle.map { $0.0 == "x5.0" ? ("x0.0", $0.1, $0.2) : $0 }) }
    /// The game as it answers a battle ended, and what was tapped.
    private func reachesItsWave() -> (ended: Bool, taps: [TapPurpose]) {
        let run = withScriptedGame([standing, column("EXIT BATTLE"), exitBox, ended], answering: true) { endAtWaveIfReached() }
        return (run.result, purposes(run.taps))
    }

    @Test func aDissonantRunIsEndedAtTheWaveItWasAskedToEndAt() {
        // At the wave, and past it: Wave Skip and the Intro Sprint pass waves over.
        for wave in [5000, 5003] {
            inARunToEnd(at: 5000, title: wave, tile: wave) {
                #expect(remoteFacts.withLock { $0.endWave } == 5000)
                let run = reachesItsWave()
                #expect(run.ended && run.taps == [.menu, .menu, .surrender] && driver.endedByTool && driver.endedForWave == 5000)
                // As if the tower had fallen: unlike End battle, it does not stop the capture.
                #expect(!driver.stopAfterBattle && !goesOn(after: .battleEnded, autoRestart: false) && goesOn(after: .battleEnded, autoRestart: true))
                driver.nextTier = 9
                #expect(goesOn(after: .battleEnded, autoRestart: false))
            }
        }
    }

    @Test func aBattleIsNotEndedOnOneReadingOfItsWave() {
        for (title, tile) in [(4999, 5000), (5000, 4999), (4999, 8999), (4998, 4998)] {
            inARunToEnd(at: 5000, title: title, tile: tile) {
                let run = reachesItsWave()
                #expect(!run.ended && run.taps.isEmpty)
            }
        }
        // The title kept is the last battle's, until the new one's is read.
        inARunToEnd(at: 5000, title: 5624, tile: 5624) {
            driver.titleIsLastBattles = true
            #expect(!reachesItsWave().ended)
        }
    }

    @Test func noOtherBattleIsEndedAtAWave() {
        inARunToEnd(at: 100, title: 5000, tile: 5000, kind: .usual) { #expect(reachesItsWave().taps.isEmpty && !endWaveDue(tile: 5000)) }
        inARunToEnd(at: 100, title: 5000, tile: 5000) {
            driver.tournament.tier = "6+"
            #expect(driver.tournament.isTournament && reachesItsWave().taps.isEmpty && !endWaveDue(tile: 5000))
        }
        inARunToEnd(at: nil, title: 5000, tile: 5000) { #expect(reachesItsWave().taps.isEmpty) }
        // Nor the farm that comes after the run, nor the battle after that.
        inARunToEnd(at: 5000, title: 5000, tile: 5000) {
            options.autoRestart = true
            #expect(reachesItsWave().ended && farmAfterDissonant() && options.dissonant == nil && options.endWave == nil)
            battleCounted()
            #expect(driver.endWave == nil && driver.endedForWave == nil && remoteFacts.withLock { $0.endWave } == nil)
        }
    }

    @Test func aRunThatWillNotEndIsTriedOnThreeWavesAndGoesOn() {
        inARunToEnd(at: 5000, title: 5000, tile: 5000) {
            let strange = look([("SOMETHING NEW", 0.5, 0.6)])
            func again() -> Int { withScriptedGame([strange], answering: true) { endAtWaveIfReached() }.looks }
            #expect(again() > 0 && driver.endWaveTries == 1)
            // Not twice on one wave.
            #expect(again() == 0 && driver.endWaveTries == 1)
            home.tileWave = 5001
            #expect(again() > 0 && driver.endWave == 5000)
            home.tileWave = 5002
            #expect(again() > 0 && driver.endWave == nil && remoteFacts.withLock { $0.endWave } == nil && !driver.endedByTool)
        }
    }

    @Test func theEndWaveOfTheRunInHandIsChangedFromTheAppsAndOnlyThere() {
        func ask(_ wave: Int?, sentIn number: Int? = nil) {
            var asked = RemoteArgs()
            asked.endWave = wave
            queueDriverCommand(DriverCommand(name: "setEndWave", args: asked, battle: number ?? driver.battles))
            #expect(withScriptedGame([look(battle)]) { doDriverCommands(at: .battle) }.taps.isEmpty)
        }
        inARunToEnd(at: 5000, title: 3000, tile: 3000) {
            ask(4000)
            #expect(driver.endWave == 4000 && remoteFacts.withLock { $0.endWave } == 4000)
            // One reached already, one out of range, and one sent in the battle before leave it as it is.
            ask(3000); ask(1); ask(100_000); ask(4500, sentIn: driver.battles - 1)
            #expect(driver.endWave == 4000)
            // A run cut short for a tournament is made again to the wave it has now.
            #expect(farmInHand(finished: false) == Driver.Farm(tier: 6, dissonant: "attack", endWave: 4000))
            ask(nil)
            #expect(driver.endWave == nil && remoteFacts.withLock { $0.endWave } == nil)
        }
        inARunToEnd(at: nil, title: 3000, tile: 3000, kind: .usual) { ask(4000); #expect(driver.endWave == nil) }
    }

    @Test func theEndWaveWaitsWithTheRunItWasAskedForWith() {
        inABattle {
            defer { letEndWaveGo(); driver.nextKind = nil }
            var asked = RemoteArgs()
            (asked.kind, asked.when, asked.tier, asked.dissonant, asked.endWave) = ("dissonant", "next", 6, "attack", 5000)
            queueDriverCommand(DriverCommand(name: "start", args: asked, battle: driver.battles))
            _ = withScriptedGame([look(battle)]) { doDriverCommands(at: .battle) }
            #expect(driver.nextKind == .dissonant("attack", endWave: 5000) && options.endWave == nil && driver.endWave == nil)
            takeKindNext()
            #expect(options.dissonant == "attack" && options.endWave == 5000)
            // Said of a usual battle it is nothing.
            (asked.kind, asked.dissonant) = ("battle", nil)
            queueDriverCommand(DriverCommand(name: "start", args: asked, battle: driver.battles))
            _ = withScriptedGame([look(battle)]) { doDriverCommands(at: .battle) }
            #expect(driver.nextKind == .usual)
            takeKindNext()
            #expect(options.dissonant == nil && options.endWave == nil)
        }
    }

    // A title misread lower counts as a new battle, and a start after a crash finds a battle it did not start.
    @Test func anEndWavePutAsideIsTakenUpOnlyInTheBattleItWasSetFor() {
        func settled(_ before: EndWaveBefore, title: String) -> Int? {
            var wave: Int? = nil
            inARunToEnd(at: nil, title: 1, tile: 1) {
                (driver.endWaveBefore, lastPanelKey) = (before, title)
                settleEndWave()
                if title != before.key { #expect(driver.endWaveBefore == nil) }
                wave = driver.endWave
            }
            return wave
        }
        let before = EndWaveBefore(wave: 5000, tier: 6, reached: 3000, key: "Tier6-Wave300")
        #expect(settled(before, title: "Tier6-Wave3001") == 5000)
        #expect(settled(before, title: "Tier6-Wave300") == nil)
        #expect(settled(before, title: "Tier6-Wave301") == nil)
        #expect(settled(before, title: "Tier7-Wave3001") == nil)
        #expect(settled(EndWaveBefore(wave: 5000), title: "Tier6-Wave4") == 5000)
    }

    @Test func aStartWhoseBattleDoesNotEndLeavesAllAsItWas() {
        inABattle {
            (options.autoRestart, options.dissonant) = (false, "defense")
            (driver.nextTier, driver.nextTournament) = (5, 20)
            let speed = options.gameSpeed
            var asked = RemoteArgs()
            (asked.kind, asked.when, asked.tier, asked.on, asked.speed) = ("battle", "now", 7, true, speed + 1)
            let strange = look([("SOMETHING NEW", 0.5, 0.6)])
            queueDriverCommand(DriverCommand(name: "start", args: asked, battle: driver.battles))
            _ = withScriptedGame([column("END ROUND"), strange], answering: true) { doDriverCommands(at: .playerPause) }
            #expect(options.dissonant == "defense" && !options.autoRestart && options.gameSpeed == speed && driver.nextTier == 5 && driver.nextTournament == 20)
            // And one that ends it is what comes, in place of all asked before.
            queueDriverCommand(DriverCommand(name: "start", args: asked, battle: driver.battles))
            _ = withScriptedGame([column("END ROUND"), roundBox, ended], answering: true) { doDriverCommands(at: .playerPause) }
            #expect(options.dissonant == nil && options.autoRestart && driver.nextTier == 7 && driver.nextTournament == nil && goesOn(after: .battleEnded, autoRestart: false))
        }
    }

    // 2026-12-16 15:08: a tournament entered on a battery that ran out lost its text recognition.
    @Test func noBattleIsEndedForATournamentTheBatteryHoldsBack() {
        inABattle {
            func ask(_ when: String, _ power: PowerState) -> [TapRecord] {
                var asked = RemoteArgs()
                (asked.kind, asked.when, asked.ticketGems) = ("tournament", when, 0)
                queueDriverCommand(DriverCommand(name: "start", args: asked, battle: driver.battles))
                let game = ScriptedGame([column("END ROUND"), roundBox, ended], answering: true)
                game.power = power
                return withScriptedGame(game) { doDriverCommands(at: .playerPause) }.taps
            }
            let low = PowerState(charge: 12, onBattery: true)
            #expect(ask("now", low).isEmpty && !driver.endedByTool && driver.nextTournament == nil)
            // After the battle in hand, it is asked for, and waits at the battle's end while the battery is low.
            #expect(ask("next", low).isEmpty && driver.nextTournament == 0)
            #expect(tournamentHeld(low) && !tournamentHeld(PowerState(charge: 12, onBattery: false)))
            // Plugged in, the battle is ended for it.
            #expect(!ask("now", PowerState(charge: 12, onBattery: false)).isEmpty && driver.endedByTool && driver.nextTournament == 0)
        }
    }

    @Test func aSpeedThatCouldNotBeReadLeavesTheGameSlowedForDemonModeToBeSetBack() {
        inABattle {
            let (demon, chosen, phone, step) = (driver.demon, chosenGameSpeed, speedChosenByPhone, speedStep)
            defer { (driver.demon, chosenGameSpeed, speedChosenByPhone, speedStep) = (demon, chosen, phone, step) }
            options.gameSpeed = 1
            (driver.demon.slowedFrom, driver.demon.slowTries) = (5, 1)
            var asked = RemoteArgs()
            asked.speed = 4
            queueDriverCommand(DriverCommand(name: "setSpeed", args: asked, battle: driver.battles))
            // The speed control is nowhere in what is read.
            _ = withScriptedGame([look([("Tier 7", 0.58, 0.45), ("Wave 900", 0.582, 0.432)])], answering: true) { doDriverCommands(at: .battle) }
            #expect(options.gameSpeed == 1 && driver.demon.slowedFrom == 5 && driver.demon.slowTries == 1)
        }
    }

    @Test func aCommandDoesNotEndABattleItWasNotSentIn() {
        inABattle {
            var now = RemoteArgs(), next = RemoteArgs()
            (now.when, now.tier, next.when, next.tier) = ("now", 7, "next", 7)
            #expect(DriverCommand(name: "start", args: now).endsBattle && DriverCommand(name: "startRun").endsBattle && !DriverCommand(name: "start", args: next).endsBattle)
            for command in [DriverCommand(name: "endBattle", battle: driver.battles - 1), DriverCommand(name: "start", args: now, battle: driver.battles - 1)] {
                queueDriverCommand(command)
                let run = withScriptedGame([look(battle), column("EXIT BATTLE"), exitBox, ended], answering: true) { doDriverCommands(at: .battle) }
                #expect(run.taps.isEmpty && driver.nextTier == nil && !driver.endedByTool)
            }
        }
    }

    @Test func theBoxToLeaveABattleIsNotTheBattlesEnd() {
        inABattle {
            // Left for the player at first; after a minute closed by its No, and the battle goes on.
            let first = withScriptedGame([roundBox]) { findTheWayBack() }
            #expect(first.result == nil && first.taps.isEmpty)
            nothingKnownSince = Date().addingTimeInterval(-61)
            options.gameSpeed = 5
            let later = withScriptedGame([roundBox, look(battle)], answering: true) { findTheWayBack() }
            #expect(later.result == nil && purposes(later.taps) == [.close] && later.taps[0].across == 0.36)
        }
    }

    @Test func aBattleLeftForTheMainMenuIsWaitedForAndNotSaidToHaveEnded() {
        inABattle {
            let left = withScriptedGame([look(menuInBattle)]) { [findTheWayBack(), findTheWayBack(), findTheWayBack()] }
            #expect(left.result == [nil, nil, nil] && left.taps.isEmpty && driver.battleLeftSince != nil)
            driver.battleLeftSince = Date().addingTimeInterval(-601)
            let given = withScriptedGame([look(menuInBattle)]) { findTheWayBack() }
            #expect(given.result?.contains("has not been resumed") == true && given.taps.isEmpty)
        }
    }

    // MARK: RETRY

    @Test func retryIsTappedOnABattlesBoxAndNeverOnATournaments() {
        let box = [("GAME STATS", 0.5, 0.8), ("Tier 7", 0.5, 0.7), ("Wave 4351", 0.5, 0.65), ("Killed By Boss", 0.5, 0.6), ("RETRY", 0.35, 0.2), ("HOME", 0.65, 0.2)]
        // The box, and then the battle it starts: one tap, and it is RETRY's.
        let again = withScriptedGame([look(box), look(battle)], answering: true) { clickRetry() }
        #expect(again.result && again.taps.map(\.purpose) == [.retry] && again.taps[0].across == 0.35)
        // A tournament's box has no RETRY (another battle takes a ticket): looked at, and left.
        let tournamentBox = [("TOURNAMENT STATS", 0.5, 0.8), ("Gold League", 0.5, 0.7), ("Wave 771", 0.5, 0.65), ("currently at rank: 6", 0.5, 0.55), ("More Stats", 0.5, 0.48), ("OK", 0.5, 0.2)]
        let left = withScriptedGame([look(tournamentBox)], answering: true) { clickRetry() }
        #expect(!left.result && left.taps.isEmpty && left.looks == 6)
    }

    // MARK: A battle's start

    @Test func aBattleInHandIsPausedAndNoneIsStarted() throws {
        recogniser.replace()
        let was = options
        defer { options = was; recogniser.replace() }
        var asked = Options()
        (asked.autoStart, asked.autoRestart, asked.stats) = (true, true, true)
        options = asked
        // The battle screen, standing whatever is sent to it: the speed is clicked down (five
        // bursts at the most; none where the kept picture's game stood paused already), and
        // nothing else is tapped: no BATTLE, no RETRY, though both were asked for.
        let found = try withScriptedGame([screen("upgrade-panel-attack.png")], answering: true) { pauseAtOnce(app: "The Tower", folder: "", foreground: false) }
        #expect(found.taps.count <= 5, "\(found.taps.count) taps")
        #expect(found.taps.allSatisfy { $0.kind == "burst" && $0.purpose == .speed && $0.count <= burstLimit && !$0.sent })
    }

    @Test func fromTheMainMenuABattleIsStartedOnlyWhenItWasAskedFor() throws {
        recogniser.replace()
        let was = options
        defer { options = was; recogniser.replace() }
        var asked = Options()
        (asked.autoStart, asked.stats) = (true, true)
        options = asked
        // The main menu, then the battle its BATTLE starts: one tap that starts a battle, then the pause.
        let started = try withScriptedGame([screen("main-menu-no-battle.png"), screen("upgrade-panel-attack.png")], answering: true) {
            pauseAtOnce(app: "The Tower", folder: "", foreground: false)
        }
        #expect(started.taps.first?.purpose == .start && started.taps.first?.kind == "tap")
        #expect(started.taps.filter { $0.purpose == .start }.count == 1)
        #expect(started.taps.dropFirst().allSatisfy { $0.purpose == .speed })
    }

    @Test func aBattleAskedForIsNotStartedByTheRetryOfTheOneThatIsOver() throws {
        let (was, next, gems, end) = (options, driver.nextTier, driver.nextTournament, driver.endForStart)
        defer { (options, driver.nextTier, driver.nextTournament, driver.endForStart) = (was, next, gems, end); recogniser.replace() }
        let box = ended, panel = try screen("upgrade-panel-attack.png")
        // The box is of words alone; the battle after it is a kept picture, read as it is.
        recogniser.replace { image, region, level, onCPU in
            image.width > 1 ? try recogniserWords(image, region: region, level: level, onCPU: onCPU) : box.words
        }
        func first(_ asked: (inout Options) -> Void) -> TapRecord? {
            var given = Options()
            (given.autoStart, given.autoRestart, given.stats) = (true, true, true)
            asked(&given)
            options = given
            return withScriptedGame([box, panel], answering: true) { pauseAtOnce(app: "The Tower", folder: "", foreground: false) }.taps.first
        }
        // Another tier: by HOME, and the main menu. With none asked for, auto-restart's own RETRY.
        let home = first { $0.tier = 11 }
        #expect(home?.purpose == .menu && home?.across == 0.65)
        #expect(first { _ in }?.purpose == .retry)
    }

    // A tool started again while it read a battle's end finds the end box under ROUND STATS, or under its perk list.
    // Nothing closed ROUND STATS here, and a battle was waited for under it for ten minutes.
    @Test func aPopUpOverTheBoxABattleEndedOnIsClosedAndTheBoxIsThenLeftByRetry() throws {
        let was = options
        defer { options = was; recogniser.replace() }
        var given = Options()
        (given.autoRestart, given.stats) = (true, true)
        options = given
        let over = look([("ROUND STATS", 0.5, 0.166), ("Battle Report", 0.3, 0.25)]), box = ended, panel = try screen("upgrade-panel-attack.png")
        // (What the game shows, for the recogniser's stand-in and the game's alike.)
        final class Stage: @unchecked Sendable { var at = 0 }
        let stage = Stage()
        recogniser.replace { image, region, level, onCPU in
            image.width > 1 ? try recogniserWords(image, region: region, level: level, onCPU: onCPU) : stage.at == 0 ? over.words : box.words
        }
        let game = ScriptedGame { tap in
            if tap?.purpose == .close, stage.at == 0 { stage.at = 1 }
            if tap?.purpose == .retry, stage.at == 1 { stage.at = 2 }
            return stage.at == 0 ? over : stage.at == 1 ? box : panel
        }
        let taps = withScriptedGame(game) { pauseAtOnce(app: "The Tower", folder: "", foreground: false) }.taps
        #expect(taps.first?.purpose == .close)
        #expect(taps.dropFirst().first?.purpose == .retry)
        #expect(stage.at == 2)
    }

    // The speed control is under the modal a stopped capture leaves open, or under a pop-up: no less a battle in hand.
    @Test func aBattleFoundUnderItsModalOrAPopUpHasTheOneAskedForQueuedBehindIt() {
        let (was, next, gems, end) = (options, driver.nextTier, driver.nextTournament, driver.endForStart)
        defer { (options, driver.nextTier, driver.nextTournament, driver.endForStart) = (was, next, gems, end); recogniser.replace() }
        let modal = look([("Tier 7 - Wave 1204", 0.5, 0.2), ("STATS", 0.3, 0.26), ("WAVE INFO", 0.7, 0.26)])
        recogniser.replace { _, _, _, _ in modal.words }
        func found(_ asked: (inout Options) -> Void) -> [TapRecord] {
            var given = Options()
            (given.autoStart, given.stats) = (true, true)
            asked(&given)
            options = given
            (driver.nextTier, driver.nextTournament, driver.endForStart) = (nil, nil, false)
            return withScriptedGame([modal], answering: true) { pauseAtOnce(app: "The Tower", folder: "", foreground: false) }.taps
        }
        #expect(found { $0.tier = 11 }.isEmpty && driver.nextTier == 11 && options.tier == nil && !driver.endForStart)
        #expect(found { ($0.tier, $0.startWhen) = (11, "now") }.isEmpty && driver.nextTier == 11 && driver.endForStart)
        #expect(found { ($0.tournament, $0.ticketGems) = (true, 40) }.isEmpty && driver.nextTournament == 40 && !options.tournament)
        // With none asked for, nothing is queued.
        #expect(found { _ in }.isEmpty && driver.nextTier == nil && driver.nextTournament == nil)
    }

    // The menu's arrows, and a tier taken for picked only on the second look that shows it.
    @Test func aTierIsPickedByTheArrowsAndOnlyOnceTwoLooksShowIt() {
        let was = options
        defer { options = was }
        options = Options()
        final class Menu: @unchecked Sendable { var tier = 7; var looks = 0 }
        let game = Menu()
        let shown = { look(menu + [("Tier \(game.tier)", 0.502, 0.421)]) }
        let run = withScriptedGame(ScriptedGame(rule: { tap in
            if let tap = tap, tap.purpose == .menu { game.tier += (tap.across ?? 0) > 0.502 ? 1 : -1 } else if tap == nil { game.looks += 1 }
            return shown()
        })) { pickTier(9) }
        #expect(game.tier == 9)
        let right = 0.502 + Double(tierArrow)
        #expect(run.taps.count == 2)
        #expect(run.taps.allSatisfy { $0.purpose == .menu && abs(($0.across ?? 0) - right) < 0.001 })
        // Already on it, nothing is tapped, and it is looked at twice all the same.
        game.looks = 0
        let there = withScriptedGame(ScriptedGame(rule: { tap in if tap == nil { game.looks += 1 }; return shown() })) { pickTier(9) }
        #expect(there.taps.isEmpty && game.looks >= 2)
    }

    @Test func aBattleStartedFromTheMenuSaysTheTierTheMenuShowed() {
        let words = look(menu + [("Tier 11", 0.502, 0.421)]).words
        #expect(battleStartedFields(by: "BATTLE", menu: words)["tier"] as? Int == 11)
        #expect(battleStartedFields(by: "Dissonant Run", menu: words)["tier"] as? Int == 11)
        // The box a battle ended on has the old battle's tier on it, and none is said for its RETRY.
        #expect(battleStartedFields(by: "RETRY", menu: words)["tier"] == nil)
        // The driver's title is of the battle before: it is not taken for the new battle's tier.
        #expect(remoteEvent("battleStarted", ["by": "RETRY"], title: "Tier7-Wave743")?.tier == nil)
        #expect(remoteEvent("battleStarted", ["by": "BATTLE", "tier": 11], title: "Tier7-Wave743")?.tier == 11)
        #expect(remoteEvent("battleEnded", [:], title: "Tier7-Wave743")?.tier == 7)
    }

    // Started with the game on another tab: the Battle tab first, and then its BATTLE.
    @Test func aBattleAskedForIsStartedFromAnotherTabByWayOfTheBattleTab() throws {
        let was = options
        defer { options = was; recogniser.replace() }
        var asked = Options()
        (asked.autoStart, asked.stats) = (true, true)
        options = asked
        let text = try String(contentsOfFile: "\(testFixtures)/screens/labs.words.txt", encoding: .utf8)
        let labs: [(String, Double, Double)] = text.split(separator: "\n").compactMap { line in
            guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)), let x = Double(m[1]), let y = Double(m[2]) else { return nil }
            return (m[4], x, y)
        }
        guard case .home(.tab) = look(labs).screen else { Issue.record("the kept Labs screen is no tab: \(look(labs).screen.name)"); return }
        final class Game: @unchecked Sendable { var at = 0 }
        let game = Game()
        let panel = try screen("upgrade-panel-attack.png")
        let shows = [look(labs), look(menu), panel]
        recogniser.replace { image, region, level, onCPU in
            image.width > 1 ? try recogniserWords(image, region: region, level: level, onCPU: onCPU) : shows[min(game.at, 1)].words
        }
        let run = withScriptedGame(ScriptedGame(rule: { tap in
            // The bar's tap leaves the tab for the main menu, and BATTLE the menu for the battle.
            if let tap = tap, (game.at == 0 && tap.purpose == .menu) || (game.at == 1 && tap.purpose == .start) { game.at += 1 }
            return shows[game.at]
        })) { pauseAtOnce(app: "The Tower", folder: "", foreground: false) }
        #expect(game.at == 2)
        #expect(run.taps.first?.purpose == .menu && run.taps.first?.down == HomeTab.barDown)
        #expect(run.taps.filter { $0.purpose == .start }.count == 1)
    }

    // A screen with no known way to the Battle tab: the battle asked for is not started, and why is kept to be said.
    @Test func aBattleThatCannotBeStartedForTheWayHomeKeepsWhy() {
        let (was, next, kind, failure, seen) = (options, driver.nextTier, driver.battleKind, driver.restartFailure, driver.screenSeen)
        defer { (options, driver.nextTier, driver.battleKind, driver.restartFailure, driver.screenSeen) = (was, next, kind, failure, seen) }
        options = Options()
        options.stats = true
        (driver.nextTier, driver.battleKind, driver.screenSeen) = (9, .usual, .battleEnded)
        let strange = look([("Something Nobody Has Seen", 0.5, 0.5), ("Another Line Of It", 0.5, 0.4)])
        let run = withScriptedGame([strange], answering: true) { restartBattle() }
        #expect(run.result == false && run.taps.isEmpty)
        #expect(driver.restartFailure?.contains("no known way from it to the Battle tab") == true, "\(driver.restartFailure ?? "nil")")
        #expect(withScriptedGame([look(menu)], answering: true) { goHome() }.result == nil)
        #expect(remoteEvent("battleNotStarted", ["why": driver.restartFailure ?? ""], title: nil)?.title.hasPrefix("The next battle was not started: ") == true)
    }

    @Test func whatOnlyTheMainMenuStartsIsKnownFromTheOptions() {
        func asked(_ set: (inout Options) -> Void) -> Bool { var given = Options(); given.autoStart = true; set(&given); return battleAskedForByTheMenu(given) }
        #expect(asked { $0.tier = 11 } && asked { $0.dissonant = "attack" } && asked { $0.tournament = true })
        #expect(!asked { _ in } && !asked { ($0.tier, $0.autoStart) = (11, false) })
        // A start after a crash does not start it a second time, but where auto-restart starts another anyway.
        #expect(!asked { ($0.tier, $0.askedBattleDone) = (11, true) } && asked { ($0.tier, $0.askedBattleDone, $0.autoRestart) = (11, true, true) })
    }

    @Test func aTournamentEnteredFromADissonantFarmIsNotTakenForABattleFoundInHand() throws {
        recogniser.replace()
        let (was, next, end) = (options, driver.nextTier, driver.endForStart)
        defer { (options, driver.nextTier, driver.endForStart) = (was, next, end); recogniser.replace() }
        for (kind, queued) in [(BattleKind.usual, false), (.unknown, true)] {
            options = Options()
            (options.stats, options.autoStart, options.dissonant, options.startWhen) = (true, true, "attack", "now")
            (driver.nextTier, driver.endForStart) = (5, false)
            _ = try withScriptedGame([screen("upgrade-panel-attack.png")], answering: true) { pauseAtOnce(app: "The Tower", folder: "", foreground: false, kind: kind) }
            #expect(driver.endForStart == queued && driver.nextTier == (queued ? nil : 5))
        }
    }


    // MARK: Buying an upgrade

    @Test func anUpgradeIsBoughtByNoMoreTapsThanItWasGivenAndNotAtAllUnderTheCashHeld() throws {
        recogniser.replace()
        let was = options
        defer { options = was; recogniser.replace() }
        let panel = try screen("upgrade-panel-attack.png")
        let info = try #require(damageTable.upgrades.first)
        func bought(taps given: Int, held: Double) -> (result: BuyResult, taps: [TapRecord], left: Int) {
            let state = UpgradeState(table: damageTable, presets: [:], asked: "auto", exportPath: nil)
            var left = given
            let buy = PlannedBuy(key: info.key, name: info.name, levels: 3, cost: 0, fromLevel: 0, fromGained: 0, aim: 6000)
            let run = withScriptedGame([panel], answering: true) { buyLevels(info, buy: buy, state: state, taps: &left, infoAllowed: false, held: held) }
            return (run.result, run.taps, left)
        }
        // The panel as it was kept, standing whatever is sent: the card does not move, so the
        // buy ends by itself. Whatever it made of the card, nothing was sent but clicks on that
        // card, no more of them than the visit had left, and what is left is counted down by them.
        let some = bought(taps: 3, held: 0)
        let spent = some.taps.filter { $0.purpose == .upgrade }
        #expect(spent.reduce(0) { $0 + $1.count } <= 3 && spent.reduce(0) { $0 + $1.count } == 3 - some.left)
        #expect(some.taps.allSatisfy { [.upgrade, .panel, .list, .close].contains($0.purpose) })
        #expect(some.result.levels == 0)
        // With more cash held back than there is, no level fits: nothing is clicked on the card.
        let none = bought(taps: 3, held: 1e30)
        #expect(none.taps.filter { $0.purpose == .upgrade }.isEmpty && none.left == 3 && none.result.levels == 0)
    }

    // MARK: Buying by tens and hundreds

    private func buying(_ body: (UpgradeInfo, UpgradeState) throws -> Void) throws {
        recogniser.replace()
        let was = options
        defer { options = was; recogniser.replace() }
        try body(try #require(damageTable.upgrades.first), UpgradeState(table: damageTable, presets: [:], asked: "auto", exportPath: nil))
    }

    @Test func manyLevelsAreBoughtByTheHundredAndTheTenAndCountedAsTheGameHasThem() throws {
        try buying { info, state in
            let game = try PanelGame(info, gained: 100, cash: 900e6)
            let run = game.buy(345, state: state)
            #expect(game.bought == [100, 100, 100, 10, 10, 10, 10, 1, 1, 1, 1, 1] && game.refusedTaps == 0)
            #expect(run.result.levels == 345 && game.gained == 445 && state.levels.gained(info.key) == 445)
            #expect(run.result.steps == ["x100", "x10"] && run.result.levelsBySteps == 340 && run.result.stepRefused == nil)
            #expect(run.result.taps == 12 && run.left == 288 && run.result.cost == info.cost(gained: 100, levels: 345))
            // What the record says is read at x1, where the panel is left.
            #expect(game.label == "x1" && run.result.priceAfter == shownCash(info.prices[445]) && !state.stepsOff)
        }
    }

    /// 2026-12-26, 16:52 to 18:12: x100 was tapped where it was read on its way in, and the panel went to x10.
    @Test func aRowOfChoicesStillSlidingInIsWaitedForAndTheRightOneIsPicked() throws {
        try buying { info, state in
            let game = try PanelGame(info, gained: 100, cash: 900e6)
            game.slide = stride(from: 0.151, to: 0.03, by: -0.012).map { $0 }
            let run = game.buy(345, state: state)
            #expect(game.picked == ["x100", "x10", "x1"])
            #expect(run.result.levels == 345 && run.result.steps == ["x100", "x10"] && run.result.stepRefused == nil && game.label == "x1")
        }
    }

    @Test func aHundredThatWouldTakeTheHeldCashIsNotTapped() throws {
        try buying { info, state in
            // The cash over what is held pays for 236 levels of the 400.
            let held = 1e6, game = try PanelGame(info, gained: 100, cash: held + info.cost(gained: 100, levels: 236)! + 5_000)
            let run = game.buy(400, state: state, held: held)
            #expect(game.cash >= held && game.refusedTaps == 0)
            #expect(run.result.levels == game.gained - 100 && (230...236).contains(run.result.levels) && run.result.steps == ["x100", "x10"])
        }
    }

    @Test func aStatIsBoughtToItsLastLevelWithNoTapPastIt() throws {
        try buying { info, state in
            let game = try PanelGame(info, gained: 5745, cash: 990e9)
            state.levels.saw(info.key, gained: 5745)
            let run = game.buy(255, state: state)
            // Each multiplier stops while the card can still show its price: 155 left, then 15.
            #expect(game.bought == [100] + Array(repeating: 10, count: 14) + Array(repeating: 1, count: 15) && game.refusedTaps == 0)
            #expect(run.result.levels == 255 && game.gained == info.maxLevel && run.result.stepRefused == nil && run.left == 270)
        }
    }

    @Test func aVisitsTapsAreCountedWhateverTheMultiplier() throws {
        try buying { info, state in
            let game = try PanelGame(info, gained: 100, cash: 900e6)
            let run = game.buy(345, state: state, taps: 5)
            #expect(game.bought == [100, 100, 100, 10, 10] && run.left == 0 && run.result.levels == 320 && game.label == "x1")
        }
    }

    @Test func aPanelThatDoesNotShowTheMultiplierOrItsPriceIsBoughtFromAtX1() throws {
        try buying { info, state in
            for wrong in [{ (game: PanelGame) in game.stuckAtX1 = true }, { $0.priceShare = 0.9 }] {
                let fresh = UpgradeState(table: damageTable, presets: [:], asked: "auto", exportPath: nil)
                let game = try PanelGame(info, gained: 100, cash: 900e6)
                wrong(game)
                let run = game.buy(32, state: fresh)
                #expect(game.bought.allSatisfy { $0 == 1 } && run.result.levels == 32 && game.gained == 132)
                #expect(run.result.steps.isEmpty && run.result.stepRefused != nil && !fresh.stepsOff && game.label == "x1")
                if game.stuckAtX1 { #expect(run.result.stepRefused == "its card was not seen at x10: the panel stood at x1") }
            }
            // Three buys in a row that could not be made so: the battle's others are not tried.
            for _ in 0..<3 { state.stepsWent(refused: true, taps: false) }
            #expect(state.stepsOff)
            state.newBattle()
            #expect(!state.stepsOff)
            state.stepsWent(refused: false, taps: true)
            #expect(state.stepsOff)
        }
    }

    @Test func aPanelThatGoesBackToX1InABuyIsNotCountedAsTenATap() throws {
        try buying { info, state in
            let game = try PanelGame(info, gained: 100, cash: 900e6)
            var fell = false
            game.afterBurst = { if !fell { (fell, $0.label) = (true, "x1") } }
            let run = game.buy(45, state: state)
            #expect(game.bought.first == 10 && game.bought.dropFirst().allSatisfy { $0 == 1 })
            #expect(run.result.levels == game.gained - 100 && run.result.levels == 45 && state.levels.gained(info.key) == 145)
        }
    }
}
}
