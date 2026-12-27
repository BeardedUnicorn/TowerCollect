// The one door between the tool and the game: every look comes in by it, and every tap, burst
// and drag goes out by it.
//
// The driver's code asks for a look (`look()`) and sends its pointer by `tap`, `burst` and `drag`
// (GameDriver.swift, GameWindow.swift), which end in two functions that post an event
// (`screenMouse`, `backgroundMouse`) and one that turns the wheel (Navigator.swift). Three things
// are done here, at that door, and nowhere else:
//
//   - every tap is written down (`taps.jsonl` in the run's folder): when, what it was for, where
//     in the window, how many clicks, and whether it was sent. What a run did to the game can be
//     read afterwards, and the taps that spend or end something are named (`TapPurpose`);
//   - under --observe nothing is sent: the whole loop runs, and each tap is written down as one
//     that was not made. The game does not answer a tap it did not get, so a run that watches
//     shows what the tool would do first on each screen it meets, not a battle played;
//   - a test gives the looks itself (`ScriptedGame`) and reads the taps back, so the loops that
//     work the game (entering a tournament, ending a battle, RETRY) can be held to what they tap
//     on a given run of screens, with no game and no waiting.

import CoreGraphics
import Foundation

/// What a tap is for. The ones that spend something, end something or start a battle are named,
/// and so are the steps on the way, by what they are steps of. `step` is what is left: a probe's
/// tap, or one nothing here names.
enum TapPurpose: String, Sendable {
    case step
    /// The Tier / Wave modal: its tile, its two tabs, its X.
    case modal
    /// A pop-up or a box closed (its X, its OK, a Cancel, a tap outside it).
    case close
    /// Something opened to be read, and nothing else: an upgrade's info, All Coins Bonuses, the
    /// perks, ROUND STATS, a tournament's heat.
    case info
    /// The game's own menus out of a battle's play: its menu button and EXIT BATTLE, the main
    /// menu's tier and pages, a card preset, the tournament's screen.
    case menu
    /// The upgrade panel's tabs and its multiplier.
    case panel
    /// A card on the Cards screen, put into the preset in use or taken out of it (CardLoadout.swift).
    case card
    /// A perk in the main menu's PERKS box: banned or let back, or its row moved in the ranking
    /// (PerkLoadout.swift).
    case perk
    /// The Workshop survey's taps, each allowed by its own verdict (WorkshopGuard.swift).
    case survey
    /// Buying a tournament ticket: gems are spent.
    case ticket
    /// The free ticket a tournament gives, claimed: nothing is spent.
    case claim
    /// Surrender, in the game's exit box, and the Yes of END ROUND's: the battle ends.
    case surrender
    /// RETRY on the box a battle ended on, and the main menu's BATTLE: a battle starts.
    case retry, start
    /// Buying levels of an in-run upgrade: the battle's cash is spent.
    case upgrade
    /// Claiming the ad gem, and the floating gem.
    case gem
    /// Demon Mode's button.
    case demon
    /// Nuke's button.
    case nuke
    /// Missile Barrage's button.
    case barrage
    /// The game's speed, stepped by its minus and plus.
    case speed
    /// A list dragged, or scrolled by the wheel.
    case list
}

/// One thing sent to the game (or, under --observe, not sent).
struct TapRecord: Equatable, Sendable {
    /// "tap", "burst" or "drag".
    var kind: String
    var purpose: TapPurpose
    /// Where, in fractions of the game's window from its top left (a drag's start); nil with no window known.
    var across: Double? = nil
    var down: Double? = nil
    /// How many clicks (a burst's), or 1.
    var count = 1
    /// How far up the window a drag goes, in fractions of it (down: less than 0). Not written to taps.jsonl.
    var by: Double? = nil
    var sent = true
}

/// Under --observe: the loop runs, and nothing is sent to the game.
nonisolated(unsafe) var observeOnly = false

/// A game that is a run of screens, for a test: nothing is sent or waited for, and what was
/// tapped is kept. The screens go by in one of two ways.
///   - Each `look()` takes the next (the last one stands when they run out): for a loop that
///     looks twice at one screen and must be shown two different readings of it.
///   - `answering`: a screen stands, for every look and every picture taken of it, until
///     something is sent, and then the next is shown, as a game answers a tap. For the loops that
///     take the window's picture themselves, any number of times, between their taps.
final class ScriptedGame: @unchecked Sendable {
    private var looks: [Look]
    private let answering: Bool
    private(set) var taps: [TapRecord] = []
    private(set) var looked = 0
    /// The power a test's game is played on: plugged in, whatever the Mac the test runs on has.
    var power = PowerState(charge: nil, onBattery: false)
    /// A game that plays: what it shows goes by what has been sent to it (`rule` is given each thing
    /// sent, and nil for a look), for a loop whose taps are not known beforehand.
    private var rule: ((TapRecord?) -> Look)? = nil
    init(rule: @escaping (TapRecord?) -> Look) { (self.looks, self.answering, self.rule) = ([], true, rule) }
    init(_ looks: [Look], answering: Bool = false) { (self.looks, self.answering) = (looks, answering) }
    /// The screen showing.
    var showing: Look? { rule?(nil) ?? looks.first }
    func look() -> Look? {
        looked += 1
        if let rule = rule { return rule(nil) }
        return answering || looks.count <= 1 ? looks.first : looks.removeFirst()
    }
    func took(_ tap: TapRecord) {
        taps.append(tap)
        if let rule = rule { _ = rule(tap); return }
        if answering, looks.count > 1 { looks.removeFirst() }
    }
}

/// The game a test has put in the real one's place, while it runs. The driver's alone.
nonisolated(unsafe) var scriptedGame: ScriptedGame? = nil

/// Runs `body` against a run of looks in place of the game, and gives back what was tapped.
func withScriptedGame<T>(_ looks: [Look], answering: Bool = false, _ body: () -> T) -> (result: T, taps: [TapRecord], looks: Int) {
    withScriptedGame(ScriptedGame(looks, answering: answering), body)
}

/// The same against a game of the test's own.
func withScriptedGame<T>(_ game: ScriptedGame, _ body: () -> T) -> (result: T, taps: [TapRecord], looks: Int) {
    let before = scriptedGame
    scriptedGame = game
    defer { scriptedGame = before }
    let result = body()
    return (result, game.taps, game.looked)
}

/// Whether a pointer event may be posted: not under --observe, and not to a scripted game.
var sendsToGame: Bool { !observeOnly && scriptedGame == nil }

/// Writes down something sent to the game: for a test's game, and in the run's `taps.jsonl`.
func recordTap(_ kind: String, at point: CGPoint?, to end: CGPoint? = nil, purpose: TapPurpose, count: Int = 1) {
    var record = TapRecord(kind: kind, purpose: purpose, count: count, sent: sendsToGame)
    if let point = point, let window = clickWindow, window.bounds.width > 0, window.bounds.height > 0 {
        record.across = (Double((point.x - window.bounds.minX) / window.bounds.width) * 1000).rounded() / 1000
        record.down = (Double((point.y - window.bounds.minY) / window.bounds.height) * 1000).rounded() / 1000
        if let end = end { record.by = Double((point.y - end.y) / window.bounds.height) }
    }
    if let game = scriptedGame {
        game.took(record)
        return
    }
    guard !outDir.isEmpty else { return }
    append(tapLine(record, at: captureStamp().name, title: titleNow()), to: "\(outDir)/taps.jsonl")
}

/// A tap as a line of taps.jsonl.
func tapLine(_ record: TapRecord, at: String, title: String?) -> String {
    var object: [String: Any] = ["at": at, "kind": record.kind, "purpose": record.purpose.rawValue, "sent": record.sent]
    if let across = record.across, let down = record.down { (object["across"], object["down"]) = (across, down) }
    if record.count != 1 { object["count"] = record.count }
    if let title = title { object["title"] = title }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
}

/// A wait the driver makes for the game to draw: none against a test's game, which has answered.
func settle(_ seconds: Double) {
    guard scriptedGame == nil else { return }
    Thread.sleep(forTimeInterval: seconds)
}
