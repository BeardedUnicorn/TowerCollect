// A card swapped in the middle of a battle, once Demon Mode has fired or from a wave on: what says that one
// may be, the way to the Cards screen and back with a battle in hand, the swap, and the card put back after.
//
// Asked for by an upgrade preset ("afterDemonMode"), and off without it. The player's plan for the end
// of a tournament (2026-12-16): the Cash card multiplies what is earned, which is worth its slot only
// while there is something to buy; Land Mine Stun may hold the last waves off a little longer. That it
// does is the community's advice, and has not been measured here.
//
// Since 2026-12-26 a preset may ask for it by a wave instead ("lateSwap"), for a farm, whose cards have no
// Demon Mode. The Tier 7 farm of that day's 06:16 had $19 billion unspent at wave 3,871: Cash earned for nothing in
// the waves that pay the most coins. By a wave, and not by the list being bought: a list that ends by
// taking everything to its maximum never is (Health Regen wanted $69 billion more at wave 3,684 that evening).
//
// The game lets a card be changed in a battle unless it is one of the ten with a padlock (Second
// Wind, Demon Mode, Nuke, ...), and lets none be changed while a boss or a fleet enemy is alive
// (the wiki's Cards page, 2026-12-16). A card PRESET is another matter: it is taken in a battle only
// where its locked cards are the same ones (GameMenu.swift). And a card changed in a battle is changed
// in the preset, for every battle after: so it is put back when the battle has ended.
//
// The Cards screen of a battle was first kept on 2026-12-16 (--cards-probe, Tier 7, at wave 1 with no
// boss and at wave 10 with one). It is the main menu's, with "Tap To Return To Game" where the bar of
// tabs is, the locked cards' padlocks closed, and the list standing where it was last left. It says
// nothing of a boss: with one alive it looks the same, so that is asked of the battle screen before.
//
// First done on the game the same day by --card-swap (Tier 7, the Tournament preset): Cash out and Land
// Mine Stun in, in 18 seconds, and the two the other way round in 14.

import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Whether a boss is alive

// WAVE INFO says that a boss belongs to a wave, not that one is alive: late in a battle a boss lives
// on into the waves after its own. The battle screen says it. While a boss is alive a bar named Boss
// Stats stands under the perk bar (the heat's, in a tournament), and empties as the boss is hurt. It
// is found by its frame, which does not change as it empties: a line nearly white along its top and
// another along its bottom, from 0.36 to 0.66 across.
//
// Measured on 2026-12-16 on the 855 battle screens kept since 2026-12-05: where the bar is, each line
// is whole (1.00 of its width); where it is not, what passes by there covers 0.49 at the most, and
// the two never disagreed. (Not by its words: it may show the boss's health in their place, "162.12K /
// 352.44K", as it did on 2026-12-16 14:04.) 81 were at a boss wave; 49 were past one, with the boss still alive. That
// the bar goes the moment the boss dies is inferred: no two pictures kept are close enough to show it.

/// Where the bar's two lines are looked for, as fractions of the window from its top left.
private let bossBarLines = (across: 0.365...0.65, top: 0.083...0.091, bottom: 0.107...0.117)

/// How much of the widest bright line in a band is there, from 0 to 1.
private func brightLine(_ pixels: Pixels, across: ClosedRange<Double>, down: ClosedRange<Double>) -> Double {
    let (w, h) = (Double(pixels.width), Double(pixels.height))
    let x0 = Int(across.lowerBound * w), x1 = min(pixels.width, Int(across.upperBound * w))
    let y0 = Int(down.lowerBound * h), y1 = min(pixels.height - 1, Int(down.upperBound * h))
    guard x1 > x0, y1 >= y0 else { return 0 }
    var best = 0
    for y in y0...y1 {
        var bright = 0
        for x in x0..<x1 {
            let i = (y * pixels.width + x) * 4
            let r = Int(pixels.data[i]), g = Int(pixels.data[i + 1]), b = Int(pixels.data[i + 2])
            if g > 185, b > 175, g - r < 110 { bright += 1 }
        }
        best = max(best, bright)
    }
    return Double(best) / Double(x1 - x0)
}

/// Whether the Boss Stats bar shows in a picture of the battle screen: a boss is alive. Either line
/// is enough: a bar half hidden by something is taken for one. (Only with nothing over the battle: a
/// pop-up dims it, and the bar is then not seen.)
func bossBarShown(_ pixels: Pixels) -> Bool {
    brightLine(pixels, across: bossBarLines.across, down: bossBarLines.top) > 0.7
        || brightLine(pixels, across: bossBarLines.across, down: bossBarLines.bottom) > 0.7
}

// MARK: - The Cards screen of a battle

/// Opens the Cards screen from a look at the open menu column, by the column's icon, which has no
/// word. Tapped only with the column's own EXIT BATTLE in sight, and done when the screen's headings
/// are read. Nil when they are not.
func openBattleCards(from menu: Look) -> Look? {
    var tapped = 0
    var seen: Look? = menu
    for _ in 0..<8 where !stopRequested {
        if let seen = seen {
            if cardsHeading(in: seen.words) != nil { return seen }
            if exitBattleButton(in: seen.words) != nil, tapped < 2 {
                tapped += 1
                tap(pointIn(seen.window, fx: MenuPlace.cards.fx, fy: MenuPlace.cards.fy), wait: 0.9, purpose: .menu)
            } else {
                pause(0.4)
            }
        } else {
            pause(0.4)
        }
        seen = look()
    }
    return seen.flatMap { cardsHeading(in: $0.words) != nil ? $0 : nil }
}

/// The ways out of the Cards screen with a battle in hand, in the order they are tried.
enum BattleCardsWay: String, Sendable {
    /// "Tap To Return To Game", along the bottom, as on the main menu's pages.
    case strip = "Tap To Return To Game"
    /// A white X, as a box has.
    case mark = "its X"
    /// Where the menu column's X stands on the battle screen: the top bar here, where no card is.
    case corner = "the corner the menu's X is in"
}

/// Leaves the Cards screen for the battle. Gives the way that did it (nil: it was not showing) and
/// whether the screen is gone. Only ways about are tapped, and none of them by a place where a card
/// may be: a tap on a card takes it out of the preset.
func leaveBattleCards() -> (gone: Bool, by: BattleCardsWay?) {
    var last: BattleCardsWay? = nil
    var corners = 0
    for _ in 0..<8 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        guard cardsHeading(in: seen.words) != nil else { return (true, last) }
        if let strip = returnStrip(seen.words) {
            last = .strip
            tap(seen.point(strip), wait: 0.9, purpose: .close)
        } else if let mark = boxCloseMark(seen.image) {
            last = .mark
            tap(pointIn(seen.window, fx: mark.x, fy: mark.y), wait: 0.9, purpose: .close)
        } else if corners < 2 {
            corners += 1
            last = .corner
            tap(pointIn(seen.window, fx: MenuPlace.button.fx, fy: MenuPlace.button.fy), wait: 0.9, purpose: .close)
        } else {
            return (false, nil)
        }
    }
    return (look().map { cardsHeading(in: $0.words) == nil } ?? false, last)
}

// MARK: - What is asked for

/// The cards with a padlock: not put in or taken out while a battle runs (the wiki's Cards page).
let lockedCards = ["Enemy Balance", "Plasma Cannon", "Intro Sprint", "Energy Net", "Super Tower", "Second Wind", "Demon Mode", "Energy Shield", "Wave Accelerator", "Nuke"]

/// One card for another: an upgrade preset's "afterDemonMode" or its "lateSwap".
struct CardSwapOrder: Sendable, Equatable {
    var out: String
    var put: String
    /// How many waves after Demon Mode it is made. Demon Mode lasted seven to eight in the four battles
    /// kept (level 2), and while nothing can hurt the tower the card that earns is the better one.
    var waves = 5
    /// The wave it is made from, whatever Demon Mode does ("lateSwap"). Nil: after Demon Mode.
    var fromWave: Int? = nil

    /// When it is made, as the log says it.
    var when: String { fromWave.map { "from wave \($0)" } ?? "after Demon Mode" }

    /// Why it cannot be made in any battle, or nil. Without the catalog the names are taken as written.
    func refusal(_ catalog: CardCatalog?) -> String? {
        if presetNameKey(out) == presetNameKey(put) { return "\(out) is asked to go out and to come in" }
        for card in [out, put] {
            if let catalog = catalog, catalog.index(of: card) == nil { return "no card is called \"\(card)\"" }
            if lockedCards.contains(where: { presetNameKey($0) == presetNameKey(card) }) { return "\(card) is a locked card: the game does not change it while a battle runs" }
        }
        return nil
    }
}

/// The swap the battle's upgrade preset asks for.
var cardSwapOrder: CardSwapOrder? { driver.upgrades?.preset.flatMap { $0.afterDemonMode ?? $0.lateSwap } }

// MARK: - When

/// What a moment at home comes to.
enum CardSwapStep: Equatable, Sendable {
    case hold
    /// A visit to the upgrade panel first: what the cash buys, bought.
    case buy
    case swap
    /// Not in this battle, as things stand: why. Given once for each reason.
    case off(String)
}

/// What is known of the battle's swap.
struct CardSwapWatch: Sendable {
    /// The times the Cards screen is opened for it, at the most.
    static let triesAtMost = 3

    /// The wave the tool tapped Demon Mode at; the player's own tap is known by its count alone.
    var tapWave: Int? = nil
    /// The wave it is counted from: Demon Mode's, set once the STATS count says that it fired; or, for a swap
    /// asked for from a wave, the first one it was due at.
    private(set) var firedAt: Int? = nil
    /// The cards in use, by the game's export: nil while not known.
    private(set) var active: [String: Bool]? = nil
    private(set) var owned: [String: Bool] = [:]
    var bought = 0
    var tries = 0
    /// The wave of the last try, or of the last look that found a boss with the game paused.
    var triedAt: Int? = nil
    var done = false
    private(set) var offSaid: String? = nil

    /// What an export written in the last few minutes says of the cards.
    mutating func note(_ export: GameExport, catalog: CardCatalog?) {
        guard let catalog = catalog, !export.cardsActive.isEmpty else { return }
        func said(_ flags: [Bool]) -> [String: Bool] {
            Dictionary(catalog.cards.compactMap { $0.index < flags.count ? ($0.name, flags[$0.index]) : nil }) { a, _ in a }
        }
        (active, owned) = (said(export.cardsActive), said(export.cardsOwned))
    }

    /// Why the cards in use rule it out, by the export.
    func ruledOut(_ order: CardSwapOrder) -> String? {
        guard let active = active else { return nil }
        if order.fromWave == nil, active[demonModeName] == false { return "\(demonModeName) is not among the cards in use" }
        if owned[order.put] == false { return "\(order.put) is not owned" }
        if active[order.put] == true { return "\(order.put) is in use already" }
        if active[order.out] == false { return "\(order.out) is not among the cards in use" }
        return nil
    }

    private mutating func off(_ why: String) -> CardSwapStep {
        guard offSaid != why else { return .hold }
        offSaid = why
        return .off(why)
    }

    /// One moment at home. `fired` is the STATS count of Demon Mode above 0; `waiting` that its tap is
    /// still waited for or the game still slowed for it, when nothing here may take the screen;
    /// `boss` whether one is alive; `standing` a swap already made that has not been put back.
    mutating func step(_ order: CardSwapOrder?, fired: Bool, waiting: Bool, wave: Int?, boss: Bool, standing: CardsSwapped?) -> CardSwapStep {
        guard let order = order, !done else { return .hold }
        // The tool was started again in the middle of one: the slot may be empty. Finished first.
        let halfWay = standing.map { !$0.whole && (wave ?? 0) >= ($0.wave ?? 0) } ?? false
        if standing != nil, !halfWay { return off("the cards are swapped already") }
        if !halfWay, let why = ruledOut(order) { return off(why) }
        guard let wave = wave, !waiting else { return .hold }
        if !halfWay, let from = order.fromWave {
            guard wave >= from else { return .hold }
            if firedAt == nil { firedAt = wave }
            // (Once: no wait follows in which more is earned.)
            if bought == 0 { return .buy }
        } else if !halfWay {
            guard fired else { return .hold }
            let since = firedAt ?? tapWave ?? wave
            firedAt = since
            if bought == 0 { return .buy }
            guard wave >= since + order.waves else { return .hold }
            if bought == 1 { return .buy }
        }
        guard tries < Self.triesAtMost else { return off("it was tried \(tries) times") }
        guard !boss, triedAt != wave else { return .hold }
        return .swap
    }

    /// What to say at the battle's end of a swap asked for and not made, when nothing has been said.
    func leftUndone(_ order: CardSwapOrder?) -> String? {
        guard let order = order, !done, offSaid == nil else { return nil }
        return firedAt == nil ? order.fromWave.map { "the battle did not get to wave \($0)" } ?? "Demon Mode was not seen to fire" : tries > 0 ? "it did not take" : "no moment came with no boss alive"
    }
}

// MARK: - The swap kept, to be put back

/// A swap made in a battle, kept in a file from before its first tap until it is put back: the preset
/// keeps the cards as the battle left them, and the battle may be over in another start of the tool.
struct CardsSwapped: Codable, Equatable, Sendable {
    var preset: String
    var out: String
    var put: String
    /// Both cards are changed. Until then the slot may be empty.
    var whole = false
    var wave: Int? = nil
}

/// Where a test keeps it instead.
nonisolated(unsafe) var cardsSwappedInATest: String? = nil
/// Nil against a test's game that names none, and under --observe, which changes no card.
private var cardsSwappedPath: String? {
    if let path = cardsSwappedInATest { return path }
    return sendsToGame ? NSHomeDirectory() + "/Library/Application Support/towercollect/cards-swapped.json" : nil
}

func cardsSwapped() -> CardsSwapped? {
    cardsSwappedPath.flatMap { FileManager.default.contents(atPath: $0) }.flatMap { try? JSONDecoder().decode(CardsSwapped.self, from: $0) }
}

/// Keeps it, or with nil forgets it. Whether it is kept: no card is tapped for a swap that is not.
@discardableResult
func keepCardsSwapped(_ swapped: CardsSwapped?) -> Bool {
    guard let path = cardsSwappedPath else { return false }
    guard let swapped = swapped else { try? FileManager.default.removeItem(atPath: path); return true }
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    return (try? JSONEncoder().encode(swapped).write(to: URL(fileURLWithPath: path), options: .atomic)) != nil
}

/// What to say of a swap that could not be put back.
var swapStandsText: String {
    cardsSwapped().map { "the card preset \($0.preset) still has \($0.put) in place of \($0.out). It is put back before the next battle the capture starts." } ?? "nothing is left to put back."
}

// MARK: - Making it

/// How the cards stand after a try.
enum CardSwapEnd: String, Sendable {
    /// Both changed.
    case swapped
    /// The card asked for would not go in, and the one it was to replace is back.
    case putBack
    /// No card was changed: the game took no tap, or none was made.
    case unchanged
    /// Nothing was tapped, for the cards could not be read: how they stand is as it was before.
    case unread
    /// A slot is empty, or the screen was lost before that could be told.
    case empty
    /// A boss is alive: the Cards screen was not opened.
    case boss
}

struct CardSwapResult: Equatable, Sendable {
    var end: CardSwapEnd
    var why: String? = nil
    var preset: String? = nil
    /// The game was not brought back to the battle screen.
    var stuck = false
}

/// Whether a card is in use, by the list, with nothing tapped; nil when it could not be found or read.
private func cardInUse(_ name: String, preset: String, catalog: CardCatalog) -> Bool? {
    if case .seen(let inUse) = setCard(name, inUse: nil, preset: preset, catalog: catalog) { return inUse }
    return nil
}

/// Puts a card as it is wanted, by one tap at the most, and says whether it is so: a tick that came
/// later than it was waited for is seen by the second look.
private func put(_ name: String, inUse wanted: Bool, preset: String, catalog: CardCatalog) -> Bool {
    if setCard(name, inUse: wanted, preset: preset, catalog: catalog) == .set { return true }
    return cardInUse(name, preset: preset, catalog: catalog) == wanted
}

/// With the Cards screen showing: one card out and the other in. `expected` is the preset that should
/// be in use (nil: the one that is). Nothing is tapped until both cards have been seen as they should
/// be. `keep` writes the swap down as it goes (`CardsSwapped`), before the first tap. `begun` is whether a
/// swap of these cards was left half made: only then is a slot filled with neither of them in use.
func swapCards(_ order: CardSwapOrder, expected: String?, wave: Int?, catalog: CardCatalog, begun: Bool, keep: (CardsSwapped?) -> Bool) -> CardSwapResult {
    var screen: CardsScreen? = nil
    for _ in 0..<4 where screen?.preset == nil && !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        screen = readCardsScreen(seen.words, seen.image, catalog: catalog)
        if screen?.preset == nil { pause(0.4) }
    }
    guard let preset = screen?.preset else { return CardSwapResult(end: .unread, why: "the card preset in use could not be read") }
    if let expected = expected, presetNameKey(expected) != presetNameKey(preset) {
        return CardSwapResult(end: .unread, why: "the card preset in use is \(preset), not \(expected)", preset: preset)
    }
    guard let putIn = cardInUse(order.put, preset: preset, catalog: catalog), let outIn = cardInUse(order.out, preset: preset, catalog: catalog) else {
        return CardSwapResult(end: .unread, why: "\(order.put) and \(order.out) were not both found in the list", preset: preset)
    }
    var kept = CardsSwapped(preset: preset, out: order.out, put: order.put, wave: wave)
    if putIn {
        // Made already, by a try whose end was not seen; or the card was there all along.
        guard !outIn else { return CardSwapResult(end: .unchanged, why: "\(order.put) is in use already", preset: preset) }
        kept.whole = true
        _ = keep(kept)
        return CardSwapResult(end: .swapped, preset: preset)
    }
    // (The card to go was never there, and no slot is known to be empty: the preset would have been given a
    // card it did not have, and after the battle the other as well.)
    guard outIn || begun else { return CardSwapResult(end: .unchanged, why: "\(order.out) is not among the cards in use", preset: preset) }
    if outIn {
        guard keep(kept) else { return CardSwapResult(end: .unchanged, why: "the swap could not be written down, to be put back after the battle", preset: preset) }
        guard put(order.out, inUse: false, preset: preset, catalog: catalog) else {
            // Seen still in use, or not seen at all: only the first says that nothing has changed.
            if cardInUse(order.out, preset: preset, catalog: catalog) == true {
                _ = keep(nil)
                return CardSwapResult(end: .unchanged, why: "the game did not let \(order.out) go", preset: preset)
            }
            return CardSwapResult(end: .empty, why: "the Cards screen was lost at \(order.out)", preset: preset)
        }
    }
    if put(order.put, inUse: true, preset: preset, catalog: catalog) {
        kept.whole = true
        _ = keep(kept)
        return CardSwapResult(end: .swapped, preset: preset)
    }
    if put(order.out, inUse: true, preset: preset, catalog: catalog) {
        _ = keep(nil)
        return CardSwapResult(end: .putBack, why: "\(order.put) would not go in", preset: preset)
    }
    return CardSwapResult(end: .empty, why: "\(order.put) would not go in, nor \(order.out) back", preset: preset)
}

/// Whether the battle screen shows with nothing over it and no boss alive, by two looks running.
/// Nil when it is not the battle screen that shows.
private func noBossAlive() -> Bool? {
    var clear = 0
    for _ in 0..<6 where !stopRequested {
        guard let seen = look() else { pause(0.3); continue }
        if seen.modalOpen { closeModal(); clear = 0; continue }
        if closePopUp(seen) { clear = 0; continue }
        guard bareBattle(seen), let pixels = Pixels(seen.image) else { clear = 0; pause(0.3); continue }
        if bossBarShown(pixels) { return false }
        clear += 1
        if clear == 2 { return true }
    }
    return nil
}

/// With the game paused on the battle screen: the swap, from the menu to the battle screen again. A
/// slot left empty is tried once more from the battle screen, for the list may have been lost and not
/// the game. `begun`: as `swapCards` has it, by the swap kept in the file unless it is said.
func swapCardsPaused(_ order: CardSwapOrder, expected: String?, wave: Int?, catalog: CardCatalog, begun: Bool? = nil, keep: (CardsSwapped?) -> Bool) -> CardSwapResult {
    guard let clear = noBossAlive() else { return CardSwapResult(end: .unchanged, why: "the battle screen was not showing") }
    guard clear else { return CardSwapResult(end: .boss) }
    let begun = begun ?? cardsSwapped().map { !$0.whole && $0.out == order.out && $0.put == order.put } ?? false
    var result = CardSwapResult(end: .unchanged)
    for round in 0..<2 where !stopRequested {
        guard let menu = openGameMenu(), exitBattleButton(in: menu.words) != nil else {
            closeGameMenu()
            if round == 0 { result.why = "the game's menu did not open" }
            return result
        }
        if openBattleCards(from: menu) != nil {
            let tried = swapCards(order, expected: expected, wave: wave, catalog: catalog, begun: begun || round > 0, keep: keep)
            // (Not read the second time: the slot the first left is empty still, as far as is known.)
            if round == 0 || tried.end != .unread { result = tried }
            if result.end == .unread { result.end = .unchanged }
        } else if round == 0 {
            result.why = "the Cards screen did not open"
        }
        guard leaveBattleCards().gone else {
            result.stuck = true
            return result
        }
        closeGameMenu()
        guard result.end == .empty else { break }
    }
    return result
}

/// The swap's turn as a wave begins, before the wave is filmed. At x5.0 a wave's film leaves less than the
/// second at home that `homeDuties` waits for: on 2026-12-16 the swap due at wave 1,006 was first tried at
/// 1,011, with the tower dying, and the one due at 925 was made at 927. What the cash buys and the swap
/// after it are both done here where both are due.
func cardSwapAtTheTurn() {
    guard recogniser.failure == nil else { return }
    let began = Date()
    // (The driver's wave is still the last one's: the tile has the new one, where it is near enough to be read right.)
    let tile = home.tileWave.flatMap { tile in driver.waveNow.flatMap { tile > $0 && tile <= $0 + WavePass.reach ? tile : nil } }
    var took = false
    for _ in 0..<2 where cardSwapDuty(at: tile) { took = true }
    guard took else { return }
    home.extraThisWave = true
    // The game stood still for it: not time in which waves went by unseen.
    driver.titleSeenAt.addTimeInterval(Date().timeIntervalSince(began))
}

/// What is due of the swap, from home. True when something was done that took the screen.
func cardSwapDuty(at tile: Int? = nil) -> Bool {
    guard !observeOnly, !driver.cardSwap.done, let order = cardSwapOrder else { return false }
    let wave = tile ?? driver.waveNow
    let waiting = demonGuardOn || driver.demon.wantsSlow || driver.demon.slowedFrom != nil
    let fired = (driver.demon.counts.count(demonModeName) ?? 0) > 0, standing = cardsSwapped()
    // (Looked for only once it matters; a battle screen that gives no picture may have one.)
    let near = order.fromWave.map { (wave ?? 0) >= $0 } ?? fired
    let boss = (near || standing != nil) && (findWindow(owner: options.app).flatMap { picture(of: $0) }.flatMap { Pixels($0) }.map(bossBarShown) ?? true)
    switch driver.cardSwap.step(order, fired: fired, waiting: waiting, wave: wave, boss: boss, standing: standing) {
    case .hold:
        return false
    case .off(let why):
        saySwapOff(order, why)
        return false
    case .buy:
        driver.cardSwap.bought += 1
        guard let state = buyingUpgrades else { return false }
        buyDuringRun(state, why: order.fromWave == nil ? "demon mode" : "card swap", ifAffordable: true, returnTo: .home)
        return true
    case .swap:
        guard let catalog = cardCatalog ?? cardCatalogInATest else {
            driver.cardSwap.done = true
            saySwapOff(order, "the list of the game's cards is missing on the Mac")
            return false
        }
        makeCardSwap(order, catalog: catalog, wave: wave)
        return true
    }
}

private func saySwapOff(_ order: CardSwapOrder, _ why: String) {
    recordEvent("cardSwapOff", ["out": order.out, "in": order.put, "why": why, "wave": driver.waveNow ?? 0])
    print(timePrefix(stamp()) + paint("Cards: \(order.out) is not swapped for \(order.put) \(order.when): \(why).", .dim))
}

/// A battle has ended: a swap asked for, not made, and not spoken of is said to be so.
func sayCardSwapAtTheEnd() {
    guard let order = cardSwapOrder, let why = driver.cardSwap.leftUndone(order) else { return }
    driver.cardSwap.done = true
    saySwapOff(order, why)
}

/// The swap with the game paused for it, said and recorded.
func makeCardSwap(_ order: CardSwapOrder, catalog: CardCatalog, wave: Int?) {
    let clock = TimedScope("card swap"); defer { clock.end() }
    let paused = pauseForWork("card swap")
    var result = CardSwapResult(end: .unchanged, why: "the game could not be paused")
    if paused.paused, !stopRequested {
        result = swapCardsPaused(order, expected: driver.upgrades?.cardPreset, wave: wave, catalog: catalog, keep: { keepCardsSwapped($0) })
    }
    driver.cardSwap.triedAt = wave
    if result.end != .boss { driver.cardSwap.tries += 1 }
    if result.end == .swapped { driver.cardSwap.done = true }
    var file: String? = nil
    if result.stuck || result.end == .empty, let seen = look() {
        let name = "card-swap-\(captureStamp().name).png"
        if keepPicture(seen.image, to: "\(outDir)/\(name)") { file = name }
    }
    let resumed = resumeAfterWork(paused, what: "to swap a card")
    nothingKnownSince = nil
    // The game stood still for it: the wave has not been standing all that time.
    driver.waveSeenAt = Date()
    if paused.paused { driver.held(resumed.pausedSeconds) }
    // A boss there after all, seen once the game stood still: waited out, and nothing to tell.
    guard result.end != .boss else { return }
    var fields: [String: Any] = ["done": result.end == .swapped, "end": result.end.rawValue, "out": order.out, "in": order.put,
                                 "wave": wave ?? 0, "tries": driver.cardSwap.tries, "pausedSeconds": (resumed.pausedSeconds * 10).rounded() / 10]
    if let preset = result.preset { fields["preset"] = preset }
    if let from = order.fromWave { fields["fromWave"] = from } else if let fired = driver.cardSwap.firedAt { fields["demonModeWave"] = fired }
    if let why = result.why { fields["why"] = why }
    if let file = file { fields["file"] = file }
    recordEvent("cardSwap", fields)
    let at = " at wave \(wave.map(String.init) ?? "?")", why = result.why.map { ": \($0)" } ?? ""
    switch result.end {
    case .swapped: print(timePrefix(stamp()) + paint("🃏 \(order.out) out, \(order.put) in\(at). It is put back when the battle has ended.", .bold, .magenta))
    case .putBack, .unchanged, .unread, .boss: print(timePrefix(stamp()) + warning("Cards: \(order.out) was not swapped for \(order.put)\(at)\(why). The cards are as they were."))
    case .empty: print(timePrefix(stamp()) + warning("Cards: a slot may be EMPTY in the card preset \(result.preset ?? "in use")\(at)\(why)."))
    }
    if result.stuck { print(timePrefix(stamp()) + warning("Cards: the Cards screen could not be closed: close it by hand (\(file == nil ? "no picture was kept" : "a picture was kept")).")) }
}

// MARK: - Putting it back

/// At the main menu, with no battle in hand: the card a battle swapped is put back in its preset, and
/// the preset that was in use taken again. True when the game was taken to the Cards screen.
///
/// The player's own change stands: with the swapped card out again, or the other back in, nothing is
/// tapped. What could not be put back is kept, and tried again before the next battle.
@discardableResult
func undoCardSwap() -> Bool {
    guard !observeOnly, !stopRequested, let swapped = cardsSwapped() else { return false }
    guard let catalog = cardCatalog ?? cardCatalogInATest else {
        print(timePrefix(stamp()) + warning("Cards: the list of the game's cards is missing on the Mac, so " + swapStandsText))
        return false
    }
    // (With a battle left in hand the main menu's bar leads to the same screen, and the cards are its.)
    if let seen = look(), battleInHand(seen.words) { return false }
    let cards = goToHomeTab(.cards)
    defer { _ = goToHomeTab(.battle) }
    guard let seen = cards.look else {
        print(timePrefix(stamp()) + warning("Cards: the Cards screen was not reached (\(cards.why ?? "")), so " + swapStandsText))
        return true
    }
    let was = readCardsScreen(seen.words, seen.image, catalog: catalog)?.preset
    let switched = tapCardPreset(swapped.preset)
    var done = false, why: String? = nil
    if switched != .switched, switched != .already {
        why = cardSwitchSaid(switched, swapped.preset).message
    } else if let putIn = cardInUse(swapped.put, preset: swapped.preset, catalog: catalog), let outIn = cardInUse(swapped.out, preset: swapped.preset, catalog: catalog) {
        if outIn || (!putIn && swapped.whole) {
            (done, why) = (true, "they had been changed since")
        } else if putIn, !put(swapped.put, inUse: false, preset: swapped.preset, catalog: catalog) {
            why = "\(swapped.put) would not come out"
        } else if put(swapped.out, inUse: true, preset: swapped.preset, catalog: catalog) {
            done = true
        } else {
            // The slot is empty now, and the file has to say so for the next try.
            keepCardsSwapped(CardsSwapped(preset: swapped.preset, out: swapped.out, put: swapped.put, whole: false, wave: swapped.wave))
            why = "\(swapped.out) would not go in"
        }
    } else {
        why = "the cards could not be read"
    }
    if done { keepCardsSwapped(nil) }
    if let was = was, presetNameKey(was) != presetNameKey(swapped.preset) { _ = tapCardPreset(was) }
    var fields: [String: Any] = ["done": done, "preset": swapped.preset, "out": swapped.put, "in": swapped.out]
    if let why = why { fields["why"] = why }
    recordEvent("cardSwapUndone", fields)
    if done {
        print(timePrefix(stamp()) + paint("Cards: " + (why.map { "\(swapped.preset) is left as it is: \($0)" } ?? "\(swapped.out) is back in \(swapped.preset), and \(swapped.put) out"), .cyan))
    } else {
        print(timePrefix(stamp()) + warning("Cards: \(why ?? "it did not take"), so " + swapStandsText))
    }
    return true
}

/// A tournament has ended on its box, and the run with it: the box closed by its OK, and the swapped
/// card put back from the main menu.
func putBackAfterTournament() {
    guard closeTournamentBox() else {
        print(timePrefix(stamp()) + warning("Cards: the TOURNAMENT STATS box did not close, so " + swapStandsText))
        return
    }
    undoCardSwap()
}

/// The card catalog of a test, where the tool's own file has not been written.
nonisolated(unsafe) var cardCatalogInATest: CardCatalog? = nil

// MARK: - Once, by hand

/// The battle screen with nothing over it, paused, and what speed it was found at: the start of both
/// of the modes below. `goOn` sets the speed again.
private func pausedForAMode(_ flag: String, _ wanted: BossWanted) -> (goOn: () -> Void, found: Double?) {
    guard AXIsProcessTrusted() else { fail("\(flag) taps in the game, which needs Accessibility permission for the app this runs from.") }
    guard options.foregroundClicks || setWindowLocation != nil else { fail("\(flag) cannot click in the background on this Mac.") }
    clickMode = options.foregroundClicks ? .screen : .background
    guard let first = look() else { fail(noWindowText()) }
    if first.modalOpen { closeModal() }
    guard let home = look(), bareBattle(home) else { fail("\(flag) needs the battle screen with nothing over it; the game shows: \(look()?.screen.name ?? "nothing it can read"). Nothing was tapped but the modal's X.") }
    if wanted != .any {
        say("waiting for \(wanted == .boss ? "a boss to be alive" : "no boss to be alive"), five minutes at the most.")
        guard waitUntil("the boss bar", deadline: 300, in: home.window, { Pixels($0).map { bossBarShown($0) == (wanted == .boss) } ?? false }) != nil else {
            fail("\(flag): that did not come in five minutes. Nothing was tapped.")
        }
    }
    var found: Double? = nil
    let pausedAs = setSpeed(0, must: false, firstSeen: { found = $0 })
    let speed = found
    let goOn = {
        guard let speed = speed, speed > 0 else { return }
        let back = setSpeed(speed, must: false)
        say(back.isAt(speed) ? "the game goes on at x\(speed)." : warning("the game's speed could not be set back to x\(speed): set it by hand."))
    }
    guard pausedAs == .reached else { goOn(); fail("\(flag): the game could not be paused, so its menu was not opened.") }
    return (goOn, speed)
}

/// --card-swap "OUT,IN": the swap made once in the battle in hand, and the tool ends. It is not put back
/// after the battle: that is asked for with the two the other way round.
func cardSwapOnce(_ order: CardSwapOrder) -> Never {
    guard let catalog = cardCatalog else { fail("--card-swap: \(cardCatalogPath) is missing (./capture writes it).") }
    if let why = order.refusal(catalog) { fail("--card-swap: \(why).") }
    let (goOn, found) = pausedForAMode("--card-swap", .clear)
    let began = Date()
    let result = swapCardsPaused(order, expected: nil, wave: nil, catalog: catalog, begun: true, keep: { _ in true })
    let seconds = String(format: "%.0f s", Date().timeIntervalSince(began))
    say("\(order.out) for \(order.put)" + (result.preset.map { " in \($0)" } ?? "") + ": \(result.end.rawValue)" + (result.why.map { " (\($0))" } ?? "") + ", in \(seconds).")
    if result.stuck {
        say(warning("the Cards screen could not be closed: close it by hand. The game is paused" + (found.map { "; it was at x\($0)" } ?? "") + "."))
    } else {
        goOn()
    }
    exit(result.end == .swapped ? 0 : 1)
}

// MARK: - --cards-probe

/// What --cards-probe waits for before it pauses the game.
enum BossWanted: String, Sendable { case any, boss, clear }

/// Words as the kept screens of the tests have them (Tests/Fixtures/screens/*.words.txt).
func wordLines(_ words: [Word]) -> String {
    words.map { String(format: "%.3f,%.3f  w%.3f  %@", $0.box.midX, $0.box.midY, $0.box.width, $0.text) }.joined(separator: "\n") + "\n"
}

/// --cards-probe [boss|clear]: with a battle in hand, the Cards screen opened from the game's menu to
/// see what it shows there and how it closes. The game is paused for it and set going again. Every
/// screen on the way is kept as a picture with its words. No card is tapped: the only taps are the
/// speed's, the menu's and the ways out, and the list is dragged in the gutter between two columns.
func probeBattleCards(_ wanted: BossWanted) -> Never {
    outDir = options.outDir ?? "\(packageFolder?.path ?? ".")/out/cards-probe-\(stamp())"
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    var kept = 0
    func keep(_ name: String, _ seen: Look?) {
        guard let seen = seen else { say(warning("\(name): no picture of the game.")); return }
        kept += 1
        let file = "\(outDir)/\(kept)-\(name)"
        _ = writePNG(seen.image, to: file + ".png")
        try? wordLines(seen.words).write(toFile: file + ".words.txt", atomically: true, encoding: .utf8)
        say("\(name): \(seen.screen.name)" + (Pixels(seen.image).map { bossBarShown($0) ? "; the boss bar shows" : "; no boss bar" } ?? ""))
    }
    let (goOn, found) = pausedForAMode("--cards-probe", wanted)
    keep("battle-paused", look())
    guard let menu = openGameMenu(), exitBattleButton(in: menu.words) != nil else { closeGameMenu(); goOn(); fail("--cards-probe: the game's menu did not open.") }
    keep("menu", menu)
    if let cards = openBattleCards(from: menu) {
        keep("cards-top", cards)
        if let catalog = cardCatalog {
            if let read = readCardsScreen(cards.words, cards.image, catalog: catalog) {
                say("read as: preset \(read.preset ?? "not known"), slots \(read.slots.map { "\($0.taken)/\($0.of)" } ?? "not read"), "
                    + read.cards.map { "\($0.name) \($0.inUse.map { $0 ? "in" : "out" } ?? "?")" }.joined(separator: ", "))
            } else {
                say(warning("the screen was not read as the Cards screen."))
            }
        } else {
            say(warning("\(cardCatalogPath) is missing: the cards are kept but not named (pnpm names writes it)."))
        }
        for step in 1...3 where !stopRequested {
            scrollInventory(cards.window, down: true)
            keep("cards-down-\(step)", look())
        }
    } else {
        keep("not-cards", look())
        say(warning("the Cards screen did not open from the menu."))
    }
    let left = leaveBattleCards()
    say(left.gone ? "the Cards screen closed by \(left.by?.rawValue ?? "itself")." : warning("the Cards screen did not close by any way the tool knows: close it by hand."))
    keep("after", look())
    if left.gone {
        closeGameMenu()
        goOn()
        keep("battle-again", look())
    } else {
        say(warning("the game is left paused at x0.0" + (found.map { "; it was at x\($0)" } ?? "") + "."))
    }
    say("pictures and words are in \(outDir)")
    exit(left.gone ? 0 : 1)
}
