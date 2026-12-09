// (Further down: the main menu's Dissonant Run, learned 2026-12-09.)
//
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

import ApplicationServices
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

/// What a card switch came to, in words: whether it was done, and what to say of it.
func cardSwitchSaid(_ outcome: CardSwitch, _ name: String) -> DriverOutcome {
    switch outcome {
    case .switched: return .did("the game is on the card preset \(name)")
    case .already: return .did("the game was already on the card preset \(name)")
    case .refused: return .failed("the game stayed on the preset it had")
    case .unknown(let shown): return .failed("the Cards screen has no preset named \(name)" + (shown.isEmpty ? "" : " (it has \(shown.joined(separator: ", ")))"))
    case .unread: return .failed("the Cards screen could not be read")
    }
}

/// At the main menu: the bar's cards tab, the preset, and back to the battle tab. Nil with why,
/// when the Cards screen was not reached.
func cardSwitchAtHome(_ name: String) -> (outcome: CardSwitch?, why: String?) {
    guard let seen = look(), seen.screen == .mainMenu else { return (nil, "the main menu is not showing") }
    // The tabs of the bar have no words: the taps go by place, and to the game's own window. A
    // tool still waiting for its first battle has not chosen how it clicks yet, and a click on
    // the screen would land on whatever is in front of the game (2026-12-09: "the Cards screen
    // did not open", from a monitor waiting at the main menu).
    clickMode = options.foregroundClicks ? .screen : .background
    clickWindow = seen.window
    var opened = false
    var last = seen
    for attempt in 0..<3 where !stopRequested && !opened {
        tap(pointIn(seen.window, fx: MenuPlace.homeCards.fx, fy: MenuPlace.homeCards.fy), wait: attempt == 0 ? 1.0 : 1.5)
        // The screen slides in: a look too soon still has the menu.
        for _ in 0..<3 where !opened {
            guard let cards = look() else { pause(0.4); continue }
            last = cards
            if cardsHeading(in: cards.words) != nil { opened = true } else { pause(0.5) }
        }
    }
    guard opened else {
        // Kept, so that what the game showed in its place can be seen.
        if !outDir.isEmpty, FileManager.default.fileExists(atPath: outDir) { _ = keepPicture(last.image, to: "\(outDir)/cards-did-not-open-\(captureStamp().name).png") }
        return (nil, "the Cards screen did not open")
    }
    let outcome = tapCardPreset(name)
    for _ in 0..<4 where !stopRequested {
        guard let now = look() else { pause(0.4); continue }
        if now.screen == .mainMenu { break }
        tap(pointIn(now.window, fx: MenuPlace.homeBattle.fx, fy: MenuPlace.homeBattle.fy), wait: 0.9)
    }
    return (outcome, nil)
}

/// The same for a run: the phone is told the preset in use, and the change is kept as an event.
func switchCardPresetAtHome(_ name: String) -> DriverOutcome {
    let tried = cardSwitchAtHome(name)
    guard let outcome = tried.outcome else { return .failed(tried.why ?? "the Cards screen did not open") }
    if outcome == .switched || outcome == .already { remoteFacts.withLock { $0.cardPreset = name } }
    if outcome == .switched { recordEvent("cardPreset", ["to": name, "by": "remote"]) }
    return cardSwitchSaid(outcome, name)
}

/// When a run stops on the box a battle ended on: the game is left at its main menu, and a card
/// preset that was waiting for the main menu is taken there. (A tournament's box is the
/// player's to close.) What was done, in words, or nil when there was nothing to do.
func leaveForHome() -> String? {
    guard options.stats, driver.screenSeen == .battleEnded, !driver.tournament.isTournament, !stopRequested else { return nil }
    guard goHome() else { return "the game was left on the box the battle ended on: HOME did not lead to the main menu" }
    guard let cards = driver.nextCards else { return "the game is at its main menu" }
    driver.nextCards = nil
    remoteFacts.withLock { $0.cardPresetNext = nil }
    let outcome = switchCardPresetAtHome(cards)
    return "the game is at its main menu; cards: " + (outcome.message ?? cards)
}

/// --card-preset NAME: switches the game's card preset with no capture running, and ends. The
/// agent runs it for the phone when no capture is attached. One line of JSON is printed: whether
/// it was done, what to say, and the presets the Cards screen has.
func cardPresetOnce(_ name: String) -> Never {
    func answer(_ done: Bool, _ message: String, current: String? = nil) -> Never {
        var object: [String: Any] = ["done": done, "message": message, "presets": remoteFacts.withLock { $0.cardPresets }]
        if let current = current { object["cardPreset"] = current }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        print(String(data: data, encoding: .utf8) ?? "{}")
        exit(done ? 0 : 1)
    }
    guard AXIsProcessTrusted() else { answer(false, "the tool has no Accessibility permission on the Mac: it cannot tap in the game") }
    guard setWindowLocation != nil else { answer(false, "the tool cannot click in the background on this Mac") }
    clickMode = .background
    guard let first = look() else { answer(false, "the game's window was not found: is the game open on the Mac?") }
    if case .battle = first.screen { answer(false, "a battle is in progress: the game changes cards only between battles") }
    // The box of a battle that ended: HOME first. (A tournament's box has no HOME.)
    if homeButton(in: first.words) != nil { _ = goHome() }
    let tried = cardSwitchAtHome(name)
    guard let outcome = tried.outcome else { answer(false, tried.why ?? "the Cards screen did not open") }
    let said = cardSwitchSaid(outcome, name)
    answer(said.done, said.message ?? name, current: said.done ? name : nil)
}

// MARK: - A Dissonant run
//
// Learned on the game on 2026-12-09: under the main menu's BATTLE is a Dissonant Run button. It
// opens a box of that name: "Choose an upgrade tab to be disabled", four tabs (Attack, Defense,
// Utility, Ultimate Weapons), the one chosen crossed out and remembered from the last time, a
// line "Dissonant Boost" with what the choice gives under it, and a BATTLE that starts the run.

/// The tab a Dissonant run goes without, and the boost the box names for it.
enum DissonantTab: String, CaseIterable, Sendable {
    case attack, defense, utility, weapons

    /// The tab's word in the box. (Ultimate Weapons is two lines: its first word is enough.)
    var word: String {
        switch self {
        case .attack: return #"^Attack$"#
        case .defense: return #"^Defense$"#
        case .utility: return #"^Utility$"#
        case .weapons: return #"^Ultimate$|^Weapons$|^Ultimate\s*Weapons$"#
        }
    }
    /// What the box says under "Dissonant Boost" when this tab is the one disabled.
    var boost: String {
        switch self {
        case .attack: return #"^Damage$"#
        case .defense: return #"^Health$"#
        case .utility: return #"^Coins$"#
        case .weapons: return #"^Ultimate\s*Weapon\s*Damage$"#
        }
    }
    var name: String { self == .weapons ? "Ultimate Weapons" : rawValue.capitalized }
}

/// The main menu's Dissonant Run button: low on the screen, under BATTLE. (The box it opens has
/// the same words for its title, higher up.)
func dissonantButton(in words: [Word]) -> Word? {
    menuWord(#"(?i)^Dissonant\s*Run$"#, in: words) { $0.box.midY < 0.2 }
}

/// The open box's "Dissonant Boost" line, by which the box is known.
func dissonantBoostLine(in words: [Word]) -> Word? {
    guard menuWord(#"(?i)^Choose an upgrade tab"#, in: words) != nil else { return nil }
    return menuWord(#"(?i)^Dissonant\s*Boost$"#, in: words)
}

/// The tab the open box has disabled, told by the boost it names.
func dissonantChoice(in words: [Word]) -> DissonantTab? {
    guard let line = dissonantBoostLine(in: words) else { return nil }
    let under = words.filter { (0.005...0.06).contains(line.box.midY - $0.box.midY) && abs($0.box.midX - line.box.midX) < 0.15 }
    return DissonantTab.allCases.first { tab in under.contains { firstMatch(tab.boost, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil } }
}

/// The box's own BATTLE: under its boost line.
func dissonantBattleButton(in words: [Word]) -> Word? {
    guard let line = dissonantBoostLine(in: words) else { return nil }
    return menuWord(#"^BATTLE$"#, in: words) { $0.box.midY < line.box.midY && abs($0.box.midX - 0.5) < 0.15 }
}

/// From the main menu: the Dissonant Run button, the tab asked for (nil: as the game has it),
/// the box's BATTLE. Done when BATTLE has been tapped; the message is the tab disabled.
func startDissonantRun(_ tab: DissonantTab?) -> DriverOutcome {
    var opened = 0, chosen = 0
    for _ in 0..<12 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        guard dissonantBoostLine(in: seen.words) != nil else {
            guard let button = dissonantButton(in: seen.words), opened < 3 else {
                if opened >= 3 { return .failed("the Dissonant Run box did not open") }
                if case .battle = seen.screen { return .did("already in a battle") }
                pause(0.5)
                continue
            }
            opened += 1
            tap(seen.point(button), wait: 0.9)
            continue
        }
        let has = dissonantChoice(in: seen.words)
        if let tab = tab, has != tab {
            guard chosen < 3, let word = seen.word(tab.word) else {
                // Left closed: the X is to the right of the title and above it.
                if let title = menuWord(#"(?i)^Dissonant\s*Run$"#, in: seen.words, where: { $0.box.midY > 0.5 }) { tap(seen.point(title, right: 0.30, up: 0.10), wait: 0.5) }
                return .failed("the \(tab.name) tab could not be chosen in the Dissonant Run box")
            }
            chosen += 1
            tap(seen.point(word), wait: 0.7)
            continue
        }
        guard let battle = dissonantBattleButton(in: seen.words) else { pause(0.4); continue }
        tap(seen.point(battle), wait: 0.2)
        let name = (has ?? tab)?.name
        remoteFacts.withLock { $0.dissonant = name ?? "on" }
        return .did(name.map { "\($0) disabled" } ?? "the tab the game had")
    }
    return .failed("the Dissonant Run box could not be worked")
}
