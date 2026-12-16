// A card swapped in the middle of a battle: what says that one may be, and the way to the Cards
// screen and back with a battle in hand.
//
// The game lets a card be changed in a battle unless it is one of the ten with a padlock (Second
// Wind, Demon Mode, Nuke, ...), and lets none be changed while a boss or a fleet enemy is alive
// (the wiki's Cards page, 2026-12-16). A card PRESET is another matter: it is taken in a battle only
// where its locked cards are the same ones (GameMenu.swift).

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
// the two never disagreed. 81 were at a boss wave; 49 were past one, with the boss still alive. That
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
    guard AXIsProcessTrusted() else { fail("--cards-probe taps in the game, which needs Accessibility permission for the app this runs from.") }
    guard options.foregroundClicks || setWindowLocation != nil else { fail("--cards-probe cannot click in the background on this Mac.") }
    clickMode = options.foregroundClicks ? .screen : .background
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
    guard let first = look() else { fail(noWindowText()) }
    if first.modalOpen { closeModal() }
    guard let home = look(), bareBattle(home) else { fail("--cards-probe needs the battle screen with nothing over it; the game shows: \(look()?.screen.name ?? "nothing it can read"). Nothing was tapped but the modal's X.") }
    if wanted != .any {
        say("waiting for \(wanted == .boss ? "a boss to be alive" : "no boss to be alive"), five minutes at the most.")
        guard waitUntil("the boss bar", deadline: 300, in: home.window, { Pixels($0).map { bossBarShown($0) == (wanted == .boss) } ?? false }) != nil else {
            fail("--cards-probe: that did not come in five minutes. Nothing was tapped.")
        }
    }
    var found: Double? = nil
    let pausedAs = setSpeed(0, must: false, firstSeen: { found = $0 })
    /// The speed the game was found at, set again whatever came of the rest.
    func goOn() {
        guard let found = found, found > 0 else { return }
        let back = setSpeed(found, must: false)
        say(back.isAt(found) ? "the game goes on at x\(found)." : warning("the game's speed could not be set back to x\(found): set it by hand."))
    }
    guard pausedAs == .reached else { goOn(); fail("--cards-probe: the game could not be paused, so its menu was not opened.") }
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
