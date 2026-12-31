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
//   - In a battle's first waves the button says END ROUND, its name before the game's update of
//     2025-12-18 (seen at waves 1 and 2, on 2026-12-13 22:51 and 2026-12-15 19:53; EXIT BATTLE at
//     wave 4 and after; where between is not known, so nothing goes by the wave). While a
//     tournament is open the column has a trophy more, and the button stands a row lower. END ROUND
//     opens a box of its own (kept on 2026-12-16 06:58, wave 1): "Are you sure you want to end the
//     round?", No and Yes, and no X. Yes ends the battle on GAME STATS, as Surrender does (2026-12-16
//     13:13, wave 1). The main menu with no battle in hand is taken for the end too.
//   - GAME STATS has RETRY and HOME. HOME goes to the main menu, whose bar along the bottom has
//     no words either: battle, workshop, cards, modules, labs, shop. Every other screen out of a
//     battle, and the way from each to a tab of the bar, is HomeScreens.swift's (2026-12-14).
//   - The Cards screen (the bar's third tab at home) has a row of the player's presets between
//     BUY NEW CARD and ACTIVE. The one in use has a green edge, and a tap on another switches.
//     The game changes the preset only with no battle in hand: opened from a battle's menu the
//     others are dimmed and a tap does nothing. So the tool never tries there. (A single card can be
//     changed in a battle: CardSwap.swift.)

import ApplicationServices
import CoreGraphics
import Foundation
import Synchronization

/// Places with no word to aim at, as fractions of the window from its top left.
enum MenuPlace {
    /// The battle screen's menu button, and the open column's X.
    static let button = (fx: 0.95, fy: 0.067)
    /// The open column's Cards icon: the third row's left one, with a tournament's trophy further down
    /// the column and without (kept on 2026-12-07 17:42 and 2026-12-15 19:58).
    static let cards = (fx: 0.873, fy: 0.172)
}

private func menuWord(_ pattern: String, in words: [Word], where test: (Word) -> Bool = { _ in true }) -> Word? {
    words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && test($0) }
}

/// The two names the game has for leaving a battle: the button's, and its box's title.
private let exitNames = #"(?i)^(EXIT\s*BATTLE|END\s*ROUND)$"#

/// The open column's EXIT BATTLE button (END ROUND in a battle's first waves): at the right edge.
/// (The box it opens has the same words for its title, in the middle.)
func exitBattleButton(in words: [Word]) -> Word? {
    menuWord(exitNames, in: words) { $0.box.midX > 0.75 }
}

/// Whether the column's button is the one named END ROUND, whose tap may end the battle by itself.
func saysEndRound(_ button: Word) -> Bool {
    firstMatch(#"(?i)^END\s*ROUND$"#, in: button.text.trimmingCharacters(in: .whitespaces)) != nil
}

/// The exit box's title: one of the two names, in the middle.
private func exitBoxTitle(in words: [Word]) -> Word? {
    menuWord(exitNames, in: words) { (0.3...0.7).contains($0.box.midX) }
}

/// The exit box's Surrender button: only under the box's own title.
func surrenderButton(in words: [Word]) -> Word? {
    guard let title = exitBoxTitle(in: words) else { return nil }
    return menuWord(#"(?i)^Surrender$"#, in: words) { $0.box.midY < title.box.midY }
}

/// The box END ROUND opens: its Yes, which ends the battle, and its No. Only with the box's title, its
/// question and both answers read: a box that says anything else is not this one.
func endRoundBox(in words: [Word]) -> (yes: Word, no: Word)? {
    guard let title = exitBoxTitle(in: words), saysEndRound(title),
          let question = menuWord(#"(?i)^Are\s*you\s*sure\s*you\s*want\s*to\s*end\s*the\b"#, in: words, where: { $0.box.midY < title.box.midY }) else { return nil }
    func answer(_ pattern: String) -> Word? {
        menuWord(pattern, in: words) { $0.box.midY < question.box.midY && (0.2...0.8).contains($0.box.midX) }
    }
    guard let yes = answer(#"(?i)^Yes$"#), let no = answer(#"(?i)^No$"#) else { return nil }
    return (yes, no)
}

/// Whether a box that asks how to leave the battle is open, as the tool knows them.
func exitBoxOpen(_ words: [Word]) -> Bool { surrenderButton(in: words) != nil || endRoundBox(in: words) != nil }

/// Where the exit box's X is, from its title: to the right and a little above. (END ROUND's has none:
/// its No closes it.)
func exitBoxClose(in words: [Word]) -> (right: CGFloat, up: CGFloat, title: Word)? {
    exitBoxTitle(in: words).map { (0.273, 0.014, $0) }
}

/// Whether a look shows that the battle is over: the box it ended on, or the main menu with a BATTLE
/// to start. (With a battle left in hand the main menu's button says RESUME BATTLE.)
func battleIsOver(_ seen: Look) -> Bool {
    switch seen.screen {
    case .battleEnded: return true
    case .mainMenu: return !battleInHand(seen.words) && battleButton(in: seen.words) != nil
    default: return false
    }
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
        if exitBattleButton(in: seen.words) != nil || exitBoxOpen(seen.words) { return seen }
        if battleIsOver(seen) { return nil }
        if seen.modalOpen { closeModal(); continue }
        if closePopUp(seen) { continue }
        guard case .battle = seen.screen, tapped < 3 else { break }
        tapped += 1
        tap(pointIn(seen.window, fx: MenuPlace.button.fx, fy: MenuPlace.button.fy), wait: 0.9, purpose: .menu)
    }
    // Kept, to see what was in the way.
    if let last = last {
        _ = writePNG(last.image, to: "\(outDir)/menu-not-open-\(captureStamp().name).png")
        print(timePrefix(stamp()) + warning("The game's menu did not open after \(tapped) tap\(tapped == 1 ? "" : "s"): the screen is \(last.screen.name)."))
    }
    return nil
}

/// Closes the menu column if it is open.
func closeGameMenu() {
    for _ in 0..<3 where !stopRequested {
        guard let seen = look(), exitBattleButton(in: seen.words) != nil else { return }
        tap(pointIn(seen.window, fx: MenuPlace.button.fx, fy: MenuPlace.button.fy), wait: 0.6, purpose: .menu)
    }
}

/// Closes the exit box if one is open, with the battle left as it was: END ROUND's by its No, EXIT
/// BATTLE's by its X. True when none is open any more.
@discardableResult
func closeExitBox() -> Bool {
    for _ in 0..<3 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        if let box = endRoundBox(in: seen.words) {
            tap(seen.point(box.no), wait: 0.6, purpose: .close)
        } else if let close = exitBoxClose(in: seen.words) {
            tap(seen.point(close.title, right: close.right, up: close.up), wait: 0.6, purpose: .close)
        } else {
            return true
        }
    }
    return look().map { exitBoxClose(in: $0.words) == nil } ?? false
}

/// Ends the battle in hand: the menu, then EXIT BATTLE and Surrender, or END ROUND and Yes. Done when
/// the battle is seen to be over (`battleIsOver`), and when it was over before anything was tapped.
///
/// The game is paused first (x0.0), unless it stands paused already: nothing goes by behind the
/// menu while it is worked. If the battle does not end, the speed is put back.
///
/// `forWave`: the wave it is ended for (EndWave.swift), and not at the player's word.
func surrenderBattle(paused: Bool, forWave: Int? = nil) -> DriverOutcome {
    let outcome = surrender(paused: paused, forWave: forWave)
    if outcome.done { driver.endedByTool = true }
    return outcome
}

private let endedAlready = DriverOutcome.did("The battle had ended already")

private func surrender(paused: Bool, forWave: Int?) -> DriverOutcome {
    if !paused {
        if seenModalOpen() { closeModal() }
        switch setSpeed(0, must: false) {
        case .reached, .notOffered: break
        case .battleOver:
            // (The main menu is told as the battle's end there, and a battle may be left behind it.)
            return look().map(battleIsOver) == true ? endedAlready : .failed("The battle screen is not showing: the game is at its main menu, with the battle waiting to be resumed")
        case .unread: return .failed("The game could not be paused before its menu was opened. The battle was not ended")
        }
    }
    let outcome = surrenderPaused(forWave: forWave)
    if !outcome.done, !paused { setSpeed(options.gameSpeed, must: false) }
    return outcome
}

private func seenModalOpen() -> Bool { look()?.modalOpen ?? false }

private func surrenderPaused(forWave: Int?) -> DriverOutcome {
    guard let menu = openGameMenu() else {
        return look().map(battleIsOver) == true ? endedAlready : .failed("The game's menu did not open. The battle was not ended")
    }
    let name: String
    if exitBoxOpen(menu.words) {
        // Left open, by hand or by a try before this one.
        name = endRoundBox(in: menu.words) != nil ? "END ROUND" : "EXIT BATTLE"
    } else if let exit = exitBattleButton(in: menu.words) {
        name = saysEndRound(exit) ? "END ROUND" : "EXIT BATTLE"
        // Once only: it opens a box that asks.
        tap(menu.point(exit), wait: 0.8, purpose: .menu)
    } else {
        return .failed("The game's menu did not open. The battle was not ended")
    }
    var answers = 0
    for _ in 0..<12 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        if battleIsOver(seen) {
            driver.endedForWave = forWave
            recordEvent("surrendered", ["by": forWave == nil ? "remote" : "endWave", "button": name])
            return .did("The battle is ended")
        }
        if let ends = surrenderButton(in: seen.words) ?? endRoundBox(in: seen.words)?.yes, answers < 3 {
            answers += 1
            tap(seen.point(ends), wait: 1.2, purpose: .surrender)
        } else {
            pause(0.5)
        }
    }
    // What came in the box's place is kept, to be learned from. Nothing on it is pressed.
    var kept = ""
    if !stopRequested, !outDir.isEmpty, scriptedGame == nil, let seen = look() {
        let file = "end-battle-unknown-\(captureStamp().name).png"
        if writePNG(seen.image, to: "\(outDir)/\(file)") { kept = " (a picture was kept)" }
    }
    let why = answers > 0 ? "\(name) was answered, and the battle was not seen to end\(kept)"
                          : "\(name) was tapped, and no box the capture knows was read\(kept)"
    print(timePrefix(stamp()) + warning(why + "."))
    // Left as it was found: the box closed, the column closed.
    let closed = closeExitBox()
    closeGameMenu()
    return .failed(why + (closed ? "" : ". A box may still be open in the game"))
}

/// To the main menu: from the box a battle ended on by HOME, and from any other screen out of a
/// battle by its way back (`goToHomeTab`). Nil at the main menu, else why it was not reached. (A yes or a no until
/// 2026-12-24: the reason was dropped, and a run that stopped there said only that a box had not closed.)
func goHome() -> String? {
    let way = goToHomeTab(.battle)
    return way.look != nil ? nil : way.why ?? "the main menu was not reached"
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
        tap(seen.point(button), wait: 0.9, purpose: .menu)
    }
    return .unread
}

/// What a card switch came to, in words: whether it was done, and what to say of it.
func cardSwitchSaid(_ outcome: CardSwitch, _ name: String) -> DriverOutcome {
    switch outcome {
    case .switched: return .did("The game is on the card preset \(name)")
    case .already: return .did("The game was already on the card preset \(name)")
    case .refused: return .failed("The game stayed on the card preset it had")
    case .unknown(let shown): return .failed("The Cards screen has no preset named \(name)" + (shown.isEmpty ? "" : " (it has \(shown.joined(separator: ", ")))"))
    case .unread: return .failed("The Cards screen could not be read")
    }
}

/// From any screen out of a battle (a tab, a page, a box, the box a battle ended on): the Cards tab,
/// the preset, and back to the Battle tab. Nil with why, when the Cards screen was not reached.
func cardSwitchAtHome(_ name: String) -> (outcome: CardSwitch?, why: String?) {
    guard let seen = look() else { return (nil, "The game's window was not found") }
    // The tabs of the bar have no words: the taps go by place, and to the game's own window. A
    // tool still waiting for its first battle has not chosen how it clicks yet, and a click on
    // the screen would land on whatever is in front of the game (2026-12-09: "the Cards screen
    // did not open", from a monitor waiting at the main menu).
    clickMode = options.foregroundClicks ? .screen : .background
    clickWindow = seen.window
    let cards = goToHomeTab(.cards)
    guard cards.look != nil else { return (nil, "The Cards screen was not reached: " + (cards.why ?? "")) }
    let outcome = tapCardPreset(name)
    _ = goToHomeTab(.battle)
    return (outcome, nil)
}

/// The card preset the tool last set, or read in use off the Cards screen, and when. The game writes its export
/// every five minutes: until it writes one after that, what it says of the card preset is the one before.
///
/// The Workshop has had this since 2026-12-17 (`workshopSwitched`); the cards had nothing. A battle begun right
/// after a switch was bought for by the old card preset's upgrade preset until the next export, up to five
/// minutes; the farm after a Dissonant run, whose export names the run's own card preset, by none at all; and the
/// apps were told the old preset was in use, by which the queue could pass a switch over as made already (seen in
/// the code on 2026-12-27).
struct CardPresetKnown: Sendable, Equatable {
    var name: String
    var at: Date
}

let cardPresetKnown = Mutex<CardPresetKnown?>(nil)

/// The card preset in use, as the tool has just set or seen it: kept, and told to the apps.
func noteCardPreset(_ name: String, at: Date = Date()) {
    cardPresetKnown.withLock { $0 = CardPresetKnown(name: name, at: at) }
    remoteFacts.withLock { $0.cardPreset = name }
}

extension GameExport {
    /// The export with the card preset in use as it is now: its own, or, where it was written before the tool
    /// last set or saw one, that one.
    func withCardsNow() -> GameExport {
        guard let known = cardPresetKnown.withLock({ $0 }), writtenAt < known.at else { return self }
        var now = self
        now.cardPreset = known.name
        return now
    }
}

/// The same for a run: the phone is told the preset in use, and the change is kept as an event.
func switchCardPresetAtHome(_ name: String, stopping: Bool = false) -> DriverOutcome {
    let tried = cardSwitchAtHome(name)
    guard let outcome = tried.outcome else { return .failed(tried.why ?? "The Cards screen did not open") }
    if outcome == .switched || outcome == .already {
        noteCardPreset(name)
        // The player's choice: there is no going back to the preset before a Dissonant run's.
        keepCardsBefore(nil)
    }
    if outcome == .switched { recordEvent("cardPreset", ["to": name, "by": "remote"]) }
    var said = cardSwitchSaid(outcome, name)
    // (2026-12-16 06:57: "on the card preset Farm" was said to the phone, and three seconds later the
    // Dissonant run that was being started took DISSONANT.)
    if said.done, !stopping, let more = dissonantCardsNote() { said.message = (said.message ?? name) + more }
    return said
}

/// What to add to a card preset's answer when a Dissonant run is what comes next: it has its own.
func dissonantCardsNote() -> String? {
    // (By the kind a start said for the battle to come, where one did.)
    !(driver.nextKind.map { $0.tab != nil } ?? (options.dissonant != nil)) ? nil : ". A Dissonant run comes next, and takes its own card preset where its upgrade preset names one"
}

/// The card preset waiting for the main menu, taken there: before the next battle the tool starts, and
/// when a run stops on the box a battle ended on. What it came to; nil when none was waiting.
func takeCardsNext(stopping: Bool = false) -> DriverOutcome? {
    guard let name = driver.nextCards else { return nil }
    driver.nextCards = nil
    remoteFacts.withLock { $0.cardPresetNext = nil }
    let outcome = switchCardPresetAtHome(name, stopping: stopping)
    print(timePrefix(stamp()) + paint(outcome.message ?? "The card preset \(name) was \(outcome.done ? "set" : "not set")", outcome.done ? .dim : .yellow))
    if !outcome.done { presetNotSet("card", name, outcome) }
    return outcome
}

/// A preset asked for that the game was not set to: the battle is started all the same (the player's choice of
/// 2026-12-23), and the player is told. Until then only the log said so.
func presetNotSet(_ what: String, _ name: String, _ outcome: DriverOutcome) {
    // (Stopped on the way there, nothing was refused.)
    guard !stopRequested else { return }
    recordEvent("presetNotSet", ["what": what, "preset": name, "why": outcome.message ?? ""])
}

/// At the main menu, before a tournament is entered: the card preset and the Workshop preset asked for with it.
/// The cards in use before are kept, and gone back to for the farm after it (`prepareCards`). The Workshop is not
/// put back: a switch can cost coins.
///
/// Until 2026-12-23 they were taken only once the tournament had ended, and the farm was played with them.
func takePresetsForTournament() {
    let before = remoteFacts.withLock { $0.cardPreset }, name = driver.nextCards
    if let name = name, takeCardsNext()?.done == true, let before = before, presetNameKey(before) != presetNameKey(name) {
        keepCardsBefore(CardsBefore(from: before, to: name, after: "a tournament"))
    }
    _ = takeWorkshopNext()
}

/// When a run stops on the box a battle ended on: the game is left at its main menu, and a card
/// preset or a Workshop preset that was waiting for the main menu is taken there. (A tournament's box is the
/// player's to close.) What was done, in words, or nil when there was nothing to do.
func leaveForHome() -> String? {
    guard options.stats, driver.screenSeen == .battleEnded || (driver.screenSeen == .mainMenu && driver.endedByTool), !driver.tournament.isTournament, !stopRequested else { return nil }
    if let why = goToHomeTab(.battle).why { return "The game was not taken to its main menu: \(why)" }
    _ = undoCardSwap()
    let workshop = takeWorkshopNext().map { ". " + $0 } ?? ""
    guard let name = driver.nextCards, let cards = takeCardsNext(stopping: true) else { return "The game is at its main menu" + workshop }
    return "The game is at its main menu. " + (cards.message ?? name) + workshop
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
    guard AXIsProcessTrusted() else { answer(false, "TowerCollect has no Accessibility permission on the Mac: it cannot tap in the game") }
    guard setWindowLocation != nil else { answer(false, "TowerCollect cannot tap in the background on this Mac") }
    clickMode = .background
    guard let first = look() else { answer(false, "The game's window was not found: is the game open on the Mac?") }
    // A bare battle is refused here. A known pop-up (the heat boxes over the main menu or the
    // Tournament page look like the battle's) is closed on the way, and a battle under it refused then.
    if case .battle(_, nil) = first.screen { answer(false, "A battle is in progress: the game changes cards only between battles") }
    let tried = cardSwitchAtHome(name)
    guard let outcome = tried.outcome else { answer(false, tried.why ?? "The Cards screen did not open") }
    let said = cardSwitchSaid(outcome, name)
    if said.done { keepCardsBefore(nil) }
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

    /// The tab of the upgrade panel that reads DISABLED in the run. Ultimate Weapons has none.
    var upgradeTab: UpgradeTab? { UpgradeTab(rawValue: rawValue) }
    init?(_ tab: UpgradeTab) { self.init(rawValue: tab.rawValue) }
}

/// What kind of battle is in hand, as far as is known: from what the tool started, from a tab of the
/// upgrade panel that reads DISABLED, or from an export the game wrote in the battle. (The main
/// menu and an export of the battle before say nothing of this one.)
enum BattleKind: Equatable, Sendable {
    case unknown, usual
    /// The tab it goes without, or nil when only that it is Dissonant is known.
    case dissonant(DissonantTab?)

    /// The tab of the upgrade panel nothing can be bought on.
    var disabledTab: UpgradeTab? {
        if case .dissonant(let tab) = self { return tab?.upgradeTab }
        return nil
    }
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

/// Closes the open box: by its X as it is drawn, or where it stands from the title, to the right and above.
func closeDissonantBox(_ seen: Look) {
    if let mark = boxCloseMark(seen.image) { tap(pointIn(seen.window, fx: mark.x, fy: mark.y), wait: 0.5, purpose: .close); return }
    guard let title = menuWord(#"(?i)^Dissonant\s*Run$"#, in: seen.words, where: { $0.box.midY > 0.5 }) else { return }
    tap(seen.point(title, right: 0.30, up: 0.10), wait: 0.5, purpose: .close)
}

/// From the main menu: the tab the game has disabled in its Dissonant Run box, the box opened to
/// read it and closed again. Nil when it could not be read.
func dissonantTabInBox() -> DissonantTab? {
    var opened = 0, closed = 0
    var read: DissonantTab? = nil
    for _ in 0..<12 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        guard dissonantBoostLine(in: seen.words) != nil else {
            if opened > 0, read != nil || closed > 0 { return read }
            guard let button = dissonantButton(in: seen.words), opened < 3 else { pause(0.4); continue }
            opened += 1
            tap(seen.point(button), wait: 0.9, purpose: .menu)
            continue
        }
        opened = max(1, opened)
        read = read ?? dissonantChoice(in: seen.words)
        guard closed < 3 else { break }
        closed += 1
        closeDissonantBox(seen)
    }
    return read
}

/// From the main menu: the Dissonant Run button, the tab asked for (nil: as the game has it),
/// the box's BATTLE. Done when BATTLE has been tapped; the message is the tab disabled.
func startDissonantRun(_ tab: DissonantTab?) -> DriverOutcome {
    var opened = 0, chosen = 0
    for _ in 0..<12 where !stopRequested {
        guard let seen = look() else { pause(0.4); continue }
        guard dissonantBoostLine(in: seen.words) != nil else {
            guard let button = dissonantButton(in: seen.words), opened < 3 else {
                if opened >= 3 { return .failed("The Dissonant Run box did not open") }
                if case .battle = seen.screen { return .did("already in a battle") }
                pause(0.5)
                continue
            }
            opened += 1
            tap(seen.point(button), wait: 0.9, purpose: .menu)
            continue
        }
        let has = dissonantChoice(in: seen.words)
        if let tab = tab, has != tab {
            guard chosen < 3, let word = seen.word(tab.word) else {
                closeDissonantBox(seen)
                return .failed("The \(tab.name) tab could not be chosen in the Dissonant Run box")
            }
            chosen += 1
            tap(seen.point(word), wait: 0.7, purpose: .menu)
            continue
        }
        guard let battle = dissonantBattleButton(in: seen.words) else { pause(0.4); continue }
        tap(seen.point(battle), wait: 0.2, purpose: .start)
        let name = (has ?? tab)?.name
        driver.battleKind = .dissonant(has ?? tab)
        remoteFacts.withLock { $0.dissonant = name ?? "on" }
        return .did(name.map { "\($0) disabled" } ?? "the tab the game had")
    }
    return .failed("The Dissonant Run box could not be worked")
}
