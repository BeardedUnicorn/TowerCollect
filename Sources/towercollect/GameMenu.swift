// The game's own menu, its EXIT BATTLE box, the HOME of a battle's end, and the Cards screen.
//
// Learned on the game on 2026-12-09 (Tier 7, a window 1284 x 1902):
//
//   - The player's rule (2026-12-09): the game is paused before its menu is opened.
//   - The battle screen's menu button (three bars, top right) has no word. It opens a column of
//     icons with EXIT BATTLE under them, and the same place is then the column's X. The column
//     stays open behind a screen opened from it.
//   - EXIT BATTLE opens a box of that name: "What would you like to do?", Surrender, Go Home.
//     Surrender ends the battle at once, with no second question, on the GAME STATS box.
//   - GAME STATS has RETRY and HOME. HOME goes to the main menu, whose bar along the bottom has
//     no words either: battle, workshop, cards, modules, labs, shop.
//   - The Cards screen (the bar's third tab at home) has a row of the player's presets between
//     BUY NEW CARD and ACTIVE. The one in use has a green edge, and a tap on another switches.
//     The game changes the preset only with no battle in hand: opened from a battle's menu the
//     others are dimmed and a tap does nothing. So the tool never tries there.

import CoreGraphics
import Foundation

/// Places with no word to aim at, as fractions of the window from its top left.
enum MenuPlace {
    /// The battle screen's menu button, and the open column's X.
    static let button = (fx: 0.95, fy: 0.067)
    /// The main menu's bar: its first tab (battle) and its third (cards).
    static let homeBattle = (fx: 0.077, fy: 0.957)
    static let homeCards = (fx: 0.415, fy: 0.957)
}

private func menuWord(_ pattern: String, in words: [Word], where test: (Word) -> Bool = { _ in true }) -> Word? {
    words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && test($0) }
}

/// The open column's EXIT BATTLE button: at the right edge. (The box it opens has the same
/// words for its title, in the middle.)
func exitBattleButton(in words: [Word]) -> Word? {
    menuWord(#"(?i)^EXIT\s*BATTLE$"#, in: words) { $0.box.midX > 0.75 }
}

/// The EXIT BATTLE box's Surrender button: only under the box's own title.
func surrenderButton(in words: [Word]) -> Word? {
    guard let title = menuWord(#"(?i)^EXIT\s*BATTLE$"#, in: words, where: { (0.3...0.7).contains($0.box.midX) }) else { return nil }
    return menuWord(#"(?i)^Surrender$"#, in: words) { $0.box.midY < title.box.midY }
}

/// Where the EXIT BATTLE box's X is, from its title: to the right and a little above.
func exitBoxClose(in words: [Word]) -> (right: CGFloat, up: CGFloat, title: Word)? {
    menuWord(#"(?i)^EXIT\s*BATTLE$"#, in: words, where: { (0.3...0.7).contains($0.box.midX) }).map { (0.273, 0.014, $0) }
}

/// The HOME button of the box a battle ended on.
func homeButton(in words: [Word]) -> Word? {
    isGameStats(words) ? menuWord(#"^HOME$"#, in: words) : nil
}

/// The Cards screen's ACTIVE heading, when the screen is the Cards screen.
func cardsHeading(in words: [Word]) -> Word? {
    guard menuWord(#"^INVENTORY$"#, in: words) != nil || menuWord(#"^BUY\s*NEW"#, in: words) != nil else { return nil }
    return menuWord(#"^ACTIVE$"#, in: words)
}

/// The preset buttons on the Cards screen, left to right: the row of words just above ACTIVE.
func cardPresetButtons(in words: [Word]) -> [Word] {
    guard let heading = cardsHeading(in: words) else { return [] }
    return words.filter { (0.025...0.07).contains($0.box.midY - heading.box.midY) && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        .sorted { $0.box.midX < $1.box.midX }
}

/// Whether a preset's button has the green edge of the one in use: looked for straight up from
/// the middle of its word, where the button's top edge is.
func cardPresetChosen(_ word: Word, in image: CGImage) -> Bool {
    guard let pixels = Pixels(image) else { return false }
    let x = min(pixels.width - 1, max(0, Int(word.box.midX * CGFloat(pixels.width))))
    let middle = (1 - word.box.midY) * CGFloat(pixels.height)
    let from = max(0, Int(middle - 0.036 * CGFloat(pixels.height))), to = max(from, Int(middle - 0.010 * CGFloat(pixels.height)))
    var green = 0
    for y in from...min(to, pixels.height - 1) {
        let i = (y * pixels.width + x) * 4
        let r = Int(pixels.data[i]), g = Int(pixels.data[i + 1]), b = Int(pixels.data[i + 2])
        if g > 140, g - b > 60, g - r > 20 { green += 1 }
    }
    return green >= 2
}

/// The preset on the Cards screen with a name, as presets are told apart (`presetNameKey`).
func cardPresetButton(_ name: String, in words: [Word]) -> Word? {
    cardPresetButtons(in: words).first { presetNameKey($0.text) == presetNameKey(name) }
}

// MARK: - Working them

/// Opens the game's menu column from the battle screen, closing the modal or a pop-up in the
/// way. The look that shows it open, or nil.
func openGameMenu() -> Look? {
    var tapped = 0
    var last: Look? = nil
    for _ in 0..<10 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        last = seen
        if exitBattleButton(in: seen.words) != nil { return seen }
        if seen.modalOpen { closeModal(); continue }
        if closePopUp(seen) { continue }
        guard case .battle = seen.screen, tapped < 3 else { break }
        tapped += 1
        tap(pointIn(seen.window, fx: MenuPlace.button.fx, fy: MenuPlace.button.fy), wait: 0.9)
    }
    // Kept, to see what was in the way.
    if let last = last {
        _ = writePNG(last.image, to: "\(outDir)/menu-not-open-\(captureStamp().name).png")
        print(timePrefix(stamp()) + warning("the game's menu did not open after \(tapped) tap\(tapped == 1 ? "" : "s"): the screen is \(last.screen.name)."))
    }
    return nil
}

/// Closes the menu column if it is open.
func closeGameMenu() {
    for _ in 0..<3 where !stopRequested {
        guard let seen = look(), exitBattleButton(in: seen.words) != nil else { return }
        tap(pointIn(seen.window, fx: MenuPlace.button.fx, fy: MenuPlace.button.fy), wait: 0.6)
    }
}

/// Ends the battle in hand: the menu, EXIT BATTLE, Surrender. Done when GAME STATS shows.
///
/// The game is paused first (x0.0), unless it stands paused already: nothing goes by behind the
/// menu while it is worked. If the battle does not end, the speed is put back.
func surrenderBattle(paused: Bool) -> DriverOutcome {
    if !paused {
        if seenModalOpen() { closeModal() }
        switch setSpeed(0, must: false) {
        case .reached, .notOffered: break
        case .battleOver: return .failed("the battle has ended")
        case .unread: return .failed("the game could not be paused before its menu was opened")
        }
    }
    let outcome = surrenderPaused()
    if !outcome.done, !paused { setSpeed(options.gameSpeed, must: false) }
    return outcome
}

private func seenModalOpen() -> Bool { look()?.modalOpen ?? false }

private func surrenderPaused() -> DriverOutcome {
    guard let menu = openGameMenu(), let exit = exitBattleButton(in: menu.words) else { return .failed("the game's menu did not open") }
    tap(menu.point(exit), wait: 0.8)
    var asked = false
    for _ in 0..<8 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        if seen.screen == .battleEnded {
            recordEvent("surrendered", ["by": "remote"])
            return .did("the battle is ended")
        }
        if let surrender = surrenderButton(in: seen.words) {
            asked = true
            tap(seen.point(surrender), wait: 1.2)
        } else {
            pause(0.5)
        }
    }
    // Left as it was found: the box closed, the column closed.
    if let seen = look(), let close = exitBoxClose(in: seen.words) { tap(seen.point(close.title, right: close.right, up: close.up), wait: 0.6) }
    closeGameMenu()
    return .failed(asked ? "Surrender was tapped and the battle did not end" : "the EXIT BATTLE box did not open")
}

/// From the box a battle ended on to the main menu, by HOME. True at the main menu.
func goHome() -> Bool {
    for _ in 0..<10 where !stopRequested {
        guard let seen = look() else { pause(0.5); continue }
        if seen.screen == .mainMenu { return true }
        if closePopUp(seen) { continue }
        if let home = homeButton(in: seen.words) { tap(seen.point(home), wait: 1.5) } else { pause(0.5) }
    }
    return false
}

/// How a try at a card preset on the Cards screen came out.
enum CardSwitch: Equatable, Sendable {
    case switched, already
    /// The game left the preset it had (in a battle: the locked cards differ).
    case refused
    /// No preset of that name on the screen: what it does show.
    case unknown([String])
    case unread
}

/// With the Cards screen showing: taps a preset until its edge is green.
func tapCardPreset(_ name: String) -> CardSwitch {
    var taps = 0
    for _ in 0..<6 where !stopRequested {
        guard let seen = look(), cardsHeading(in: seen.words) != nil else { pause(0.5); continue }
        // The screen's own list, for a phone that has none from an export yet.
        let shown = cardPresetButtons(in: seen.words).map { $0.text.trimmingCharacters(in: .whitespaces) }
        if shown.count >= 2 { remoteFacts.withLock { if $0.cardPresets.isEmpty { $0.cardPresets = shown } } }
        guard let button = cardPresetButton(name, in: seen.words) else {
            return .unknown(cardPresetButtons(in: seen.words).map { $0.text.trimmingCharacters(in: .whitespaces) })
        }
        if cardPresetChosen(button, in: seen.image) { return taps == 0 ? .already : .switched }
        guard taps < 2 else { return .refused }
        taps += 1
        tap(seen.point(button), wait: 0.9)
    }
    return .unread
}

/// What a card switch is said to have come to, and the news of it kept.
private func cardOutcome(_ outcome: CardSwitch, _ name: String) -> DriverOutcome {
    switch outcome {
    case .switched, .already:
        remoteFacts.withLock { $0.cardPreset = name }
        if outcome == .switched { recordEvent("cardPreset", ["to": name, "by": "remote"]) }
        return .did(outcome == .switched ? "the game is on the card preset \(name)" : "the game was already on the card preset \(name)")
    case .refused:
        return .failed("the game stayed on the preset it had")
    case .unknown(let shown):
        return .failed("the Cards screen has no preset named \(name)" + (shown.isEmpty ? "" : " (it has \(shown.joined(separator: ", ")))"))
    case .unread:
        return .failed("the Cards screen could not be read")
    }
}

/// At the main menu: the bar's cards tab, the preset, and back to the battle tab.
func switchCardPresetAtHome(_ name: String) -> DriverOutcome {
    guard let seen = look(), seen.screen == .mainMenu else { return .failed("the main menu is not showing") }
    tap(pointIn(seen.window, fx: MenuPlace.homeCards.fx, fy: MenuPlace.homeCards.fy), wait: 1.0)
    guard let cards = look(), cardsHeading(in: cards.words) != nil else { return .failed("the Cards screen did not open") }
    let outcome = tapCardPreset(name)
    for _ in 0..<4 where !stopRequested {
        guard let now = look() else { pause(0.4); continue }
        if now.screen == .mainMenu { break }
        tap(pointIn(now.window, fx: MenuPlace.homeBattle.fx, fy: MenuPlace.homeBattle.fy), wait: 0.9)
    }
    return cardOutcome(outcome, name)
}
