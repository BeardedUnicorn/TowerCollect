// Driving the game (unless --no-stats): looking, clicking, the set-up, and the two probes.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Vision

// MARK: - Driving the game
//
// The modal's second tab, STATS, has a "Total Enemies" section: a running count of every enemy
// type. Reading it each wave gives what the battle record only gives once, when the run ends. To
// do that the script has to work the game itself: open the modal, change tabs, scroll, set the
// game's speed. Every click is aimed at something just found on a fresh screenshot, and what the
// screen shows afterwards is checked before going on.

/// One look at the game: the window, a screenshot of it, and the words on it.
struct Look: Sendable {
    let window: GameWindow
    let image: CGImage
    let words: [Word]

    /// The point on screen at the middle of a word, moved right by a fraction of the window's width.
    func point(_ word: Word, right: CGFloat = 0, up: CGFloat = 0) -> CGPoint {
        pointIn(window, fx: Double(word.box.midX + right), fy: Double(1 - word.box.midY - up))
    }
    func word(_ pattern: String, where test: (Word) -> Bool = { _ in true }) -> Word? {
        words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && test($0) }
    }
    /// The modal's title, "Tier 1 - Wave 50". It is there on both tabs and nowhere else.
    var title: Word? { word(titlePattern) }
    var modalOpen: Bool { title != nil }
    /// Where to click for a tab. The tab's own word is used when it was read; the recogniser
    /// sometimes misses the lit tab's, and then the tab is placed from the title, which it sits
    /// under: a little less than a fifth of the window to either side, a twentieth below.
    func tab(stats: Bool) -> CGPoint? {
        if let word = word(stats ? #"^[S5]TAT[S5]$"# : #"^WAVE\s*INFO$"#) { return point(word) }
        guard let title = title else { return nil }
        return point(title, right: stats ? 0.1825 : -0.1825, up: -0.05)
    }
    /// WAVE INFO shows the enemy table under its column headings; STATS does not.
    var onWaveInfo: Bool { modalOpen && word(#"^Chance\b"#) != nil }
    /// The tile on the battle screen that opens the modal: "Wave 64" under "Tier 1".
    /// (Not the "Wave 80" of the GAME STATS box a battle ends on.)
    /// The one with its tier over it, where there are several words of the form (`tileWave`).
    var tile: Word? { modalOpen || popUp != nil || isGameStats(words) ? nil : tileWave(in: words) ?? word(#"^Wave\s*\d+$"#) }
    /// The game's speed, written "x5.0" between its minus and plus buttons.
    ///
    /// It is not the only figure written that way. The panel to the left of the Tier / Wave tile
    /// gives the coins multiplier ("x190.91") on nearly the same line, and clicking beside that
    /// one, as if it were the speed with its minus button, opens the game's All Coins Bonuses
    /// pop-up over the tile: set-up then failed, on the runs where the recogniser happened to
    /// list the multiplier first. So the speed is only looked for where the control is (the
    /// strip `speedInStrip` reads), and not at all while that pop-up, whose rows are multipliers
    /// too, is showing.
    var speed: (value: Double, word: Word)? {
        guard popUp == nil else { return nil }
        return speedWord(in: words)
    }
    /// The title of the game's All Coins Bonuses pop-up, when it is open.
    var coinBonuses: Word? { word(#"^All\s*Coins\s*Bonuses$"#) }
    /// Where that pop-up's X is: to the right of its title and above it.
    var coinBonusesClose: CGPoint? { coinBonuses == nil ? nil : popUpClose }
    /// A row of the Total Enemies section, by its label.
    func statRow(_ name: String) -> Word? {
        // The section's heading says "Total Enemies" too; the row is the one further left.
        words.filter { $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }.min { $0.box.minX < $1.box.minX }
    }
}

func look() -> Look? {
    stampAlive()
    if let game = scriptedGame {
        let seen = game.look()
        if let seen = seen { clickWindow = seen.window }
        return seen
    }
    let clock = TimedScope("look (a whole window read)"); defer { clock.end() }
    guard let window = findWindow(owner: options.app), let image = picture(of: window) else { return nil }
    clickWindow = window
    let seen = Look(window: window, image: image, words: recognise(image))
    // Where the two tabs are, as fractions of the window, for switching without a recognised look.
    if seen.modalOpen, let waveInfo = seen.tab(stats: false), let stats = seen.tab(stats: true) {
        func fraction(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - window.bounds.minX) / window.bounds.width, y: (point.y - window.bounds.minY) / window.bounds.height)
        }
        tabPlaces = (fraction(waveInfo), fraction(stats))
    }
    // The tower's health bar is in sight only with the modal closed (HealthBar.swift).
    if options.stats { noteHealth(seen) }
    // The cash and coins are among the words read (Cash.swift).
    if options.stats { hudReader.take(words: seen.words, hudPlace(at: captureStamp().name)) }
    // A tile that says "Tier 5+", or the heat modal: the battle is a tournament (Tournament.swift).
    if options.stats { noteBattleKind(seen) }
    // The coin multiplier beside the tile: taken, or watched for a change (CoinBonuses.swift).
    if options.stats { noteCoinMultiplier(seen) }
    // The upgrade cards in sight: their values (TowerStats.swift).
    if options.stats, !seen.modalOpen { noteTowerStats(seen.upgradePanel) }
    return seen
}


// Ways to stop that do not need the terminal. Ctrl-C needs the terminal in front, and when the
// script is clicking with the real mouse (--foreground-clicks) the user cannot get there.

/// Whether a speed is one the control steps to by halves (x1.0, x1.5 … x6.0), and not the top the speed perk gives.
func onTheHalves(_ speed: Double) -> Bool { abs(speed * 2 - (speed * 2).rounded()) < 0.01 }

/// How many clicks take the speed from `speed` to `target`, `step` at a time: forty at most.
/// (The limit is put on before the figure is made a whole number, which a huge one cannot be.)
///
/// The game has no speed between x0.0 and x1.0: one click goes from the one to the other, and
/// from there each click is a step. Counted as steps all the way, x0.0 to x5.0 at 0.5 a step is
/// ten clicks, and the tenth goes on to x5.5 where the game allows it (a battle with the
/// "Increase Max Game Speed" perk: the run of 2026-12-03 20:44).
///
/// With that perk the control's last click is not a step: the perk adds x1.00 and a part more by the Standard
/// Perks Bonus lab (x1.14 on 2026-12-27), so the ladder ends x5.5, x6.0, x6.1, and from x6.1 a click down is
/// x6.0. A speed between two steps is that top, and stands one rung over the step under it. (Counted as a fifth
/// of a step, x6.1 was eleven clicks from x0.0, which is x6.0, and a twelfth sent after a look: two bursts for
/// each of the tool's pauses of 2026-12-27 from 18:19 on.)
func speedClicks(from speed: Double, to target: Double, step: Double) -> Int {
    /// Where a speed stands on the ladder of steps: x0.0 one step under x1.0, the top one over the step under it.
    func rung(_ value: Double) -> Double {
        if value == 0 && step > 0 && step < 1 { return 1 - step }
        guard step > 0, value.isFinite, value < 1000 else { return value }
        let steps = value / step
        return abs(steps - steps.rounded()) < 0.01 ? value : steps.rounded(.up) * step
    }
    let clicks = (abs(rung(target) - rung(speed)) / step).rounded()
    return clicks.isFinite ? Int(min(40, max(0, clicks))) : 40
}

/// What `setSpeed` has seen go wrong, kept apart: looks that showed no speed (a pop-up in the
/// way, a look that failed), and clicks that left the speed where it was. Counted together, a
/// few looks that showed nothing and one click that missed were taken for a speed the game does
/// not offer, and set-up went on with the game not paused.
struct SpeedWatch {
    private(set) var unread = 0, unchanged = 0
    /// A look showed no speed. True when that has gone on too long to carry on.
    mutating func sawNothing() -> Bool {
        unread += 1
        return unread > 6
    }
    /// A look showed the speed. True when it has stayed the same through too many clicks.
    mutating func saw(_ speed: Double, last: Double?) -> Bool {
        unread = 0
        unchanged = speed == last ? unchanged + 1 : 0
        return unchanged > 3
    }
}

/// Looks for a request to stop: Escape held for a second, whichever app is in front.
/// When the capture thread last showed it was going on (the system's uptime, in nanoseconds):
/// stamped at every wait and every look. The link to the agent says how old it is every ten
/// seconds (`RemoteBeat`). A thread held in a call that never comes back stops stamping, which is
/// how the agent tells a tool that is stuck from one that is quiet: it sends only what changes,
/// and a run with nothing new looked the same as one that had hung.
let captureAliveAt = Atomic<UInt64>(0)

func stampAlive() { captureAliveAt.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed) }

/// How long since the capture thread last showed it was going on, in seconds; nil before it has.
func captureLoopAge(now: UInt64 = DispatchTime.now().uptimeNanoseconds) -> Double? {
    let stamped = captureAliveAt.load(ordering: .relaxed)
    guard stamped > 0 else { return nil }
    return now >= stamped ? Double(now - stamped) / 1e9 : 0
}

func pollStop() {
    stampAlive()
    if CGEventSource.keyState(.combinedSessionState, key: 53) {
        if escapeHeldSince == nil { escapeHeldSince = Date() }
        if Date().timeIntervalSince(escapeHeldSince!) >= 1, !stopRequested {
            print(warning("Escape held: stopping."))
            requestStop()
        }
    } else {
        escapeHeldSince = nil
    }
}

/// Waits, watching for a request to stop.
func pause(_ seconds: Double) {
    // (A test's game answers at once: nothing is waited for.)
    if scriptedGame != nil { stampAlive(); return }
    let end = Date().addingTimeInterval(seconds)
    repeat {
        pollStop()
        // In steps of a twentieth at the most, and no longer than asked: a poll of 0.03 s once
        // waited 0.05 s, a step whatever was asked.
        Thread.sleep(forTimeInterval: max(0.001, min(0.05, end.timeIntervalSinceNow)))
    } while Date() < end && !stopRequested
}

/// With the real mouse: if the user has moved the pointer since the script's last click, they want
/// the machine. Clicking is held off until the pointer has been still for three seconds, which is
/// time enough to reach the terminal.
func yieldToUser() {
    guard clickMode == .screen, let left = pointerLeftAt, var now = CGEvent(source: nil)?.location, hypot(now.x - left.x, now.y - left.y) > 4 else { return }
    say(warning("The mouse was moved: holding off clicking until it has been still for three seconds."))
    var stillSince = Date()
    while !stopRequested, Date().timeIntervalSince(stillSince) < 3 {
        pause(0.1)
        guard let pointer = CGEvent(source: nil)?.location else { break }
        if hypot(pointer.x - now.x, pointer.y - now.y) > 2 { now = pointer; stillSince = Date() }
    }
}

/// With background clicks the game's window is meant to stay where it is among the others. This
/// says so when it has come forward since the driver last checked (a window that was in front of
/// it is now behind it), and what the driver had just done, so that whatever brings it forward
/// can be found. A window opening or closing in front of the game is not that, and neither is
/// someone bringing the game forward by hand, which makes it the front app first.
func watchWindowOrder(after what: String) {
    var laps = Laps()
    defer { laps.lap("watchWindowOrder") }
    guard clickMode == .background, let window = clickWindow, let now = windowsInFront(of: window) else { return }
    let isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
    let wasFront = gameWasFrontApp, before = windowsInFrontSeen, rankBefore = windowRankSeen
    windowsInFrontSeen = now.inFront
    windowRankSeen = now.inFront.count
    gameWasFrontApp = isFront
    guard let before = before, !isFront, !wasFront else { return }
    let passed = before.intersection(now.all).subtracting(now.inFront)
    guard !passed.isEmpty else { return }
    let sinceClick = lastClickAt.map { String(format: ", %.2f s after the last click", Date().timeIntervalSince($0)) } ?? ", before any click"
    print(timePrefix(stamp()) + warning("The game's window came forward past \(passed.count) other\(passed.count == 1 ? "" : "s") (place \(rankBefore ?? before.count) → \(now.inFront.count) from the top) after \(what)\(sinceClick)."))
    fflush(stdout)
}

/// One tap, and the wait after it. `purpose` says what it is for (GameIO.swift): it is written
/// down with the tap, sent or not.
func tap(_ point: CGPoint, wait: Double = 0.4, purpose: TapPurpose = .step) {
    // (A test's game has no pointer to give way to and no windows to watch.)
    if scriptedGame == nil { yieldToUser() }
    guard !stopRequested else { return }
    recordTap("tap", at: point, purpose: purpose)
    click(at: point)
    if clickMode == .screen { pointerLeftAt = point }
    pause(wait)
    if scriptedGame == nil { watchWindowOrder(after: "the wait that follows a click") }
}

/// A slow drag, as a finger would scroll a list: press, move in steps, hold so it does not fling, lift.
/// (The steps, the time each takes and the hold before the lift can be given: a visit to the
/// Utility section drags faster than this, and slows towards its end. `purpose` is what is dragged when it is
/// not a list.)
func drag(from start: CGPoint, to end: CGPoint, settle: Double = 0.5, steps: Int = 14, step stepSeconds: Double = 0.03, hold: Double = 0.25, slowing: Bool = false, shortFirst: Bool = false, purpose: TapPurpose = .list) {
    if scriptedGame == nil { yieldToUser() }
    guard !stopRequested else { return }
    recordTap("drag", at: start, to: end, purpose: purpose)
    // (A test's game has moved its list by now: there is no finger to wait for.)
    guard scriptedGame == nil else { return }
    var laps = Laps()
    defer { laps.lap("drag") }
    // The STATS list may be about to move: what the reader keeps of where its rows are is for
    // screenshots taken before this.
    listMoves.add(1, ordering: .relaxed)
    defer { if clickMode == .screen { pointerLeftAt = end } }
    let window = clickMode == .background ? clickWindow : nil
    func post(_ type: CGEventType, _ point: CGPoint) {
        guard let window = window else { screenMouse(type, at: point); return }
        // Command held throughout, as for a click: it keeps the press from bringing the window forward.
        backgroundMouse(type == .leftMouseDown ? .leftMouseDown : (type == .leftMouseUp ? .leftMouseUp : .leftMouseDragged), at: point, command: true, located: true, window)
    }
    if let window = window { backgroundBegin(window, at: start) }
    post(.leftMouseDown, start)
    Thread.sleep(forTimeInterval: 0.08)
    if slowing || shortFirst {
        // The list does not follow a drag's first move (the game takes it to tell a drag from a
        // tap). A slowing drag's first step is its longest, and all of it was lost: on the live
        // run of 2026-12-03 such drags fell a tenth short. So a short move goes first.
        // (`shortFirst`: the same for an even drag, whose first step is lost whole as well.)
        let length = max(1, hypot(end.x - start.x, end.y - start.y)), first = min(8, length / 4)
        post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * first / length, y: start.y + (end.y - start.y) * first / length))
        Thread.sleep(forTimeInterval: 0.03)
    }
    for step in 1...max(1, steps) {
        // `slowing` covers most of the way at once and the rest ever more slowly, so that the
        // list is nearly still when the hold begins and does not coast on after the lift.
        let even = CGFloat(step) / CGFloat(max(1, steps)), t = slowing ? 1 - (1 - even) * (1 - even) * (1 - even) : even
        post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        Thread.sleep(forTimeInterval: stepSeconds)
    }
    Thread.sleep(forTimeInterval: hold)
    post(.leftMouseUp, end)
    if let window = window { backgroundEnd(window) }
    lastClickAt = Date()
    lastLiftAt = lastClickAt
    Thread.sleep(forTimeInterval: settle)
    watchWindowOrder(after: "a drag")
}

/// Stops from inside a step: writes what is held, prints the totals, and leaves.
func stopNow(code: Int32 = 0) -> Never {
    beginClosing()
    print("")
    // (A recogniser out at the check before the run ends it before the first look of the loop.)
    recordRecogniserTroubles()
    // With a request hung in the recogniser the lanes waiting on it never finish: what is
    // written stands, and the rest is let go. (Asked again while waiting: a request may hang
    // after the stop, or have hung just before it, with nothing yet waiting behind it to say so.)
    // A sweep whose frames are still being read is finished and written.
    if options.stats, sweepFinisher.drain(unless: { recognitionGate.stuck }) {
        takeFinishedSweeps()
    }
    // Everything screenshotted is read and written before the totals are said.
    pipeline.drain()
    sayClosingSummary()
    endProgram(code)
}

/// Ends a run that `./capture` started, its recogniser having failed for a minute or three times
/// in two (`RecogniserOutage`), for the script to start the tool again. Everything screenshotted is read
/// and written first, as at any stop; the game is left as it is, and the new process sets it up
/// from there.
func restartForRecognition() -> Never {
    let often = recogniser.failingsBegun.filter { Date().timeIntervalSince($0) <= RecogniserOutage.flapWindow }.count
    let why = recogniser.failure ?? (often >= RecogniserOutage.flapLimit ? "it failed \(often) times in two minutes, answering in between" : "no answer")
    print(timePrefix(stamp()) + paint("✗ Text recognition has failed for a minute or keeps failing (\(why)). The capture ends here to be started again, which brings it back.", .bold, .red))
    recordEvent("recogniserRestart", ["failure": why])
    stopNow(code: RecogniserOutage.exitCode)
}

func say(_ text: String) {
    print("  " + text)
    fflush(stdout)
}

/// Why a look cannot be acted on, when the recogniser failed for it: nothing it shows is known,
/// and a click made on what it seems to show (no modal, so "open the modal") would be made blind.
func unreadable(_ seen: Look) -> String? {
    guard seen.words.isEmpty, let why = recogniser.failure else { return nil }
    return "The capture could not read the screen: text recognition is failing (\(why))"
}

func giveUp(_ message: String) -> Look? {
    if settingUp { fail(message) }
    return nil
}

/// Looks, and while the screen is not yet as it should be, acts and looks again. `act` says
/// whether it clicked. `missing` is what to say when it never did: the thing to click was not
/// on the screen, which is another matter than a click that did nothing.
@discardableResult
func bring(_ what: String, tries: Int = 8, missing: String? = nil, until done: (Look) -> Bool, by act: (Look) -> Bool) -> Look? {
    var clicked = false
    for _ in 0..<tries {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if let unread = unreadable(seen) { return giveUp(unread) }
        if done(seen) { return seen }
        // A pop-up of the game's over the screen hides what is to be clicked: close it first.
        if closePopUp(seen) { continue }
        if act(seen) { clicked = true } else { Thread.sleep(forTimeInterval: 0.5) }
    }
    if !clicked, let missing = missing { return giveUp(missing) }
    return giveUp("The capture could not \(what). The game is left as it is. Check that its window is visible and nothing covers it")
}

/// Closes a pop-up of the game's that the script knows (`knownPopUps`) when a look shows it, by
/// its X. All Coins Bonuses covers the tile and the speed control, and the script is not the
/// only thing that can open it: a click on the coins figure beside the tile does.
@discardableResult
func closePopUp(_ seen: Look) -> Bool {
    guard let open = seen.popUp, let close = seen.popUpClose else { return false }
    say(warning("The game's \(open.popUp.name) pop-up is open: closing it."))
    // An upgrade's info says its level: read and logged before it goes.
    if open.popUp.name == upgradeInfoPopUp, let read = UpgradeInfoRead(seen.words) { noteUpgradeInfo(seen, read, why: "found open") }
    tap(close, wait: 0.5, purpose: .close)
    return true
}


/// How a try at setting the game's speed came out.
enum SpeedOutcome: Equatable, Sendable {
    /// The control reads the speed asked for.
    case reached
    /// The game does not offer that speed: it was left at the nearest it has.
    case notOffered(Double)
    /// The control could not be read (too many looks without it). Clicks may have been sent
    /// before that: the speed is not known to be what it was.
    case unread
    /// The battle ended meanwhile: its GAME STATS box, or the main menu, is where the control was.
    case battleOver

    /// Whether the game is known to stand at `target` now.
    func isAt(_ target: Double) -> Bool {
        switch self {
        case .reached: return true
        case .notOffered(let speed): return abs(speed - target) < 0.001
        case .unread, .battleOver: return false
        }
    }
}

/// What a pause of the tool's (an upgrade visit, a perk choice) does about the speed once it is done,
/// by how its pause came out. Whenever a pause was tried the speed is set again, also when the
/// pause could not be confirmed: the clicks may have stopped the game all the same, and a game
/// left at x0.0 stays there (2026-12-03: three minutes, then the night). Setting a speed the
/// game already has clicks nothing.
enum AfterPause: Equatable {
    case setSpeedAgain, leaveIt
    static func step(pause: SpeedOutcome?) -> AfterPause {
        switch pause {
        case nil, .battleOver?: return .leaveIt
        case .reached?, .notOffered?, .unread?: return .setSpeedAgain
        }
    }
    /// What to say when the speed could not be set again, nil when there is nothing to say.
    static func warning(for outcome: SpeedOutcome, after what: String) -> String? {
        switch outcome {
        case .reached, .notOffered: return nil
        case .battleOver: return nil
        case .unread: return "The game was paused \(what) and its speed could not be set again. Set it by hand."
        }
    }
}

/// The speed a look shows: among its words, or, when the recogniser gave none for the whole
/// window, by reading the control's strip alone (which reads it larger, as the first pause of a
/// battle does). Nil under a pop-up, which covers the control.
func speedShown(_ seen: Look) -> (value: Double, word: Word)? {
    if let speed = seen.speed { return speed }
    guard seen.popUp == nil, let strip = speedInStrip(seen.image) else { return nil }
    return (strip.value, Word(text: "x\(strip.value)", box: CGRect(x: strip.x - 0.03, y: strip.y - 0.01, width: 0.06, height: 0.02)))
}

/// `must` is for the set-up, where a speed that cannot be read ends the run. During the run
/// (a perk choice pauses the game) the outcome is given and the run carries on. `firstSeen` is
/// given the speed the control showed before any click.
@discardableResult
func setSpeed(_ target: Double, must: Bool = true, firstSeen: ((Double) -> Void)? = nil) -> SpeedOutcome {
    let clock = TimedScope("setSpeed"); defer { clock.end() }
    var watch = SpeedWatch(), last: Double? = nil
    var firstSeen = firstSeen
    /// How many clicks the last look was followed by.
    var sent = 1
    for _ in 0..<40 {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); if watch.sawNothing() { break }; continue }
        // The pop-up covers the speed control, and its rows of multipliers are not the speed.
        if closePopUp(seen) { if watch.sawNothing() { break }; continue }
        guard let speed = speedShown(seen) else {
            // No control: the battle may have ended under the hand that was setting it.
            if !must, [Screen.battleEnded, .mainMenu].contains(seen.screen) { return .battleOver }
            Thread.sleep(forTimeInterval: 0.5); if watch.sawNothing() { break }; continue
        }
        driver.speedSeen = speed.value
        if let report = firstSeen { firstSeen = nil; report(speed.value) }
        if abs(speed.value - target) < 0.001 { if must { say(paint("✓", .green) + " game speed x\(speed.value)") }; return .reached }
        if let before = last, (before - target) * (speed.value - target) < 0, sent == 1 {
            // One click took the speed from one side of the target to the other: the game has no
            // such speed (it goes x0.0, x1.0, x1.5, …), and more clicks would only go back and forth.
            // (Several clicks sent together may only have gone too far: the next are counted from here.)
            say(warning("x\(target) is not a speed the game offers: it goes from x\(min(before, speed.value)) to x\(max(before, speed.value)). Carrying on at x\(speed.value)."))
            return .notOffered(speed.value)
        }
        // The step of a click, from one that moved the speed between two speeds of x1.0 or more:
        // from x0.0 a click goes to x1.0, which is no step. (Learned from that, it was 1.0 where the
        // step is 0.5: every burst sent half the clicks it should, and a speed took several looks
        // to reach. Seen on the live run of 2026-12-05.)
        // (Nor from the click between x6.0 and the top with the speed perk, x6.1: a tenth is no step either.)
        if let before = last, before != speed.value, speedStep == nil, sent == 1, before >= 1, speed.value >= 1, onTheHalves(before), onTheHalves(speed.value) {
            speedStep = abs(speed.value - before)
        }
        if watch.saw(speed.value, last: last) {
            say(warning("The game speed stays at x\(speed.value); x\(target) is not on offer. Carrying on at x\(speed.value)."))
            return .notOffered(speed.value)
        }
        last = speed.value
        // The buttons sit either side of the number, a little under a tenth of the window away.
        let button = seen.point(speed.word, right: speed.value > target ? -0.075 : 0.075)
        if let step = speedStep, step > 0 {
            // The size of a step is known: send the rest of the clicks together, then look once.
            sent = max(1, speedClicks(from: speed.value, to: target, step: step))
            burst(button, count: sent, purpose: .speed)
            pause(0.25)
        } else {
            sent = 1
            tap(button, wait: 0.3, purpose: .speed)
        }
    }
    guard must else { return .unread }
    fail("The capture could not read the game's speed (the \"x5.0\" between the minus and plus buttons). Is the modal closed and the battle screen showing?")
}

@discardableResult
func openModal() -> Look? {
    let clock = TimedScope("openModal"); defer { clock.end() }
    return bring("open the Wave Info modal by tapping the Tier / Wave tile",
          missing: "The capture could not find the Tier / Wave tile on the battle screen, so it could not open the Wave Info modal. The game is left as it is. Check that a battle is showing and that nothing covers the game's window",
          until: { $0.modalOpen }) { seen in
        guard let tile = seen.tile else { return false }
        tap(seen.point(tile), purpose: .modal)
        return true
    }
}

/// Closes the modal, and gives the look that showed it closed (for what else it shows: a gem,
/// `takeGemsInSight`).
@discardableResult
func closeModal() -> Look? {
    let clock = TimedScope("closeModal"); defer { clock.end() }
    return bring("close the modal", until: { !$0.modalOpen }) { seen in
        guard let title = seen.title else { return false }
        // The X is a third of the window to the right of the title's middle and sits a little
        // higher than the title's own middle line.
        tap(seen.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012), purpose: .modal)
        return true
    }
}

@discardableResult
func showWaveInfo() -> Bool {
    return nil != bring("switch to the WAVE INFO tab", until: { $0.onWaveInfo }) { seen in
        guard let tab = seen.tab(stats: false) else { return false }
        tap(tab, purpose: .modal)
        return true
    }
}

/// Whether the whole Total Enemies section is on screen.
func statsInView(_ seen: Look) -> Bool {
    seen.modalOpen && !seen.onWaveInfo && seen.statRow("Total Enemies") != nil && seen.statRow("Summoned Enemies") != nil
}

/// The labels a look shows at the left of the list: they stay put while the figures move.
func listLabels(_ seen: Look) -> String {
    seen.words.filter { $0.box.minX < 0.5 && firstMatch(#"[A-Za-z]{2}"#, in: $0.text) != nil }.map { $0.text }.joined(separator: "|")
}

/// Drags the STATS list `distance` of the window's height (down is positive: the rows above come
/// into view), `listTop` being where the list begins on the screen, as a fraction of the height.
/// Under a third of the height is one careful drag inside the list. More is carried in long
/// presses, past the list's edge and the window's,
/// 1.2 heights at the most each, held before the lift so that the list does not coast on.
func dragList(by distance: Double, in window: GameWindow, listTop: Double) {
    guard abs(distance) > 0.002 else { return }
    clickWindow = window
    let x = window.bounds.midX
    func point(_ fraction: Double) -> CGPoint { CGPoint(x: x, y: window.bounds.minY + window.bounds.height * fraction) }
    let down = distance > 0, top = listTop + 0.013, bottom = 0.958
    if abs(distance) < 1.0 / 3 {
        let from = down ? top + 0.05 : bottom - 0.05
        drag(from: point(from), to: point(from + distance), settle: 0.3)
        return
    }
    // 16 steps of 15 ms, held 0.5 s before the lift, 0.3 s between: the drags the old loop's Utility visits made.
    let count = Int((abs(distance) / 1.2).rounded(.up)), each = distance / Double(count), timing = (steps: 16, step: 0.015, hold: 0.5)
    for _ in 0..<count where !stopRequested {
        let from = down ? top : bottom
        drag(from: point(from), to: point(from + each), settle: 0.3,
             steps: timing.steps, step: timing.step, hold: timing.hold, slowing: true)
    }
}

/// Where the STATS list begins on a look's screen, as a fraction of the height: just under the tabs.
func statsListTop(_ seen: Look) -> Double? { seen.title.map { 1 - Double($0.box.midY) + 0.095 } }

/// Where the STATS list ends on the screen, as a fraction of the height.
let listFoot = 0.958

/// Switches to STATS and scrolls its list until the whole Total Enemies section shows.
///
/// Where a look stands in the list (`StatsListMap`) says which way Total Enemies is and how far:
/// the list is dragged there at once, and the next look checks. A look the map cannot place (too
/// few rows read, or a part of the list the game has changed) goes the old way, below.
///
/// The list is searched one way until it stops moving (its end), and then the other. It once
/// only went on through the list: left at its end by a sweep, or scrolled past the section by
/// hand, it was dragged against the end until the search gave up, and no count was read for the
/// rest of the run (2026-12-01, 129 waves). `back` starts the search towards the top, for a
/// caller that knows the list is past the section.
func showStats(back startBack: Bool = false) -> Look? {
    let clock = TimedScope("showStats"); defer { clock.end() }
    var same = 0, before = "", back = startBack, turned = false
    // Drags the map has sized. A map put wrong by rows the game has added could keep the list
    // going back and forth: after four, the old way finishes.
    var placed = 0
    let pitch: Double? = nil
    for _ in 0..<90 {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if let unread = unreadable(seen) { return giveUp(unread) }
        if !seen.modalOpen {
            guard openModal() != nil else { return nil }
            continue
        }
        if seen.onWaveInfo {
            if let tab = seen.tab(stats: true) { tap(tab, purpose: .modal) }
            continue
        }
        if statsInView(seen) {
            statsCropBox = modalBox(seen)
            return seen
        }
        guard let title = seen.title else { continue }
        // The row is put half a row under where the old way below puts it.
        if placed < 4, let top = statsListTop(seen), let place = StatsListMap.place(seen.words, pitch: pitch),
           let distance = place.distance(toPut: StatsListMap.totalEnemies, at: 1 - Double(title.box.midY) + 0.16 + place.pitch / 2),
           abs(distance) > place.pitch / 2 {
            placed += 1
            dragList(by: distance, in: seen.window, listTop: top)
            continue
        }
        // Drag inside the list, well below the tabs. If the section's end is showing but not its
        // start, the list has gone too far and is dragged back a little.
        let x = seen.window.bounds.midX
        let top = seen.window.bounds.minY + seen.window.bounds.height * (1 - title.box.midY + 0.16)
        let bottom = seen.window.bounds.minY + seen.window.bounds.height * 0.86
        let tooFar = seen.statRow("Summoned Enemies") != nil && seen.statRow("Total Enemies") == nil
        if tooFar { drag(from: CGPoint(x: x, y: top), to: CGPoint(x: x, y: top + (bottom - top) * 0.4)) }
        else if let heading = seen.statRow("Total Enemies") {
            // The section starts here: bring its first row up to the top of the list.
            let row = seen.window.bounds.minY + seen.window.bounds.height * (1 - heading.box.midY)
            drag(from: CGPoint(x: x, y: row), to: CGPoint(x: x, y: max(top, row - (row - top) * 0.9)))
        } else if back { drag(from: CGPoint(x: x, y: top), to: CGPoint(x: x, y: bottom)) }
        else { drag(from: CGPoint(x: x, y: bottom), to: CGPoint(x: x, y: top)) }
        let now = listLabels(seen)
        same = now == before ? same + 1 : 0
        before = now
        if same >= 2 {
            // The list has stopped moving: this is one of its ends. Turn round, once.
            guard !turned else { break }
            turned = true
            back.toggle()
            same = 0
        }
    }
    return giveUp("The capture could not find the Total Enemies section on the STATS tab. Scroll to it by hand and start the capture again")
}

var statsCsvPath: String { "\(outDir)/stats.csv" }

/// The modal's part of a STATS screenshot, in the recogniser's fractions, as --save-all keeps it.
func modalBox(_ seen: Look) -> CGRect? {
    guard let title = seen.title, let last = seen.statRow("Summoned Enemies") ?? seen.words.min(by: { $0.box.minY < $1.box.minY }) else { return nil }
    return CGRect(x: 0.17, y: last.box.minY - 0.04, width: 0.70, height: title.box.maxY - last.box.minY + 0.07)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
}

/// Rewrites a kept screenshot as one part of itself. Lossless, so it reads the same afterwards.
func cropFile(_ path: String, to box: CGRect) {
    guard let image = loadImage(path) else { return }
    // The recogniser measures up from the bottom; pixels are counted down from the top.
    let width = CGFloat(image.width), height = CGFloat(image.height)
    let pixels = CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height).integral
    guard let cropped = image.cropping(to: pixels) else { return }
    writePNG(cropped, to: path)
}

// The order of a wave where the tool drives the game is in Home.swift: at home on the battle
// screen until the tile shows a new wave, then the modal opened by the tile, STATS filmed, WAVE
// INFO screenshotted (the table does not change within a wave) and the modal closed. Until
// 2026-12-05 the driver stayed on STATS, read Total Enemies on every look and went to WAVE INFO
// and straight back as each wave began.


/// The modal's title, "Tier 1 - Wave 50", as the recogniser returns it.
let titlePattern = #"^Tier\s*\d+\s*[-–—]\s*Wave\s*\d+$"#

/// Where the title sits in a screenshot, learned from a WAVE INFO screenshot (whose layout the
/// matcher can find). It is in the same place on STATS, which has no layout to find it by.
struct TitlePlace: Sendable {
    var span: Range<Int>
    var line: Range<Int>
    var top: Int
    var unit: Int
    var width: Int
    var height: Int
}

/// What the title says, as a key to compare from one look to the next: "Tier1-Wave50". Nil when
/// there is no title where it should be (the modal is closed or covered), or its place is unknown.
///
/// The title is spelled from the stored drawings, which takes hundredths of a second. If a glyph
/// is not known for sure, the recogniser reads just the title's strip.
func titleKey(_ pixels: Pixels, _ image: CGImage) -> String? {
    guard let place = titlePlace, place.width == pixels.width, place.height == pixels.height else { return nil }
    let pieces = glyphPieces(pixels, white: true, x: place.span, line: place.line)
    guard pieces.count >= 10 else { return nil }
    var laps = Laps()
    defer { laps.lap("titleKey") }
    if matcherAvailable {
        // The Wave Info lane adds to the templates as it learns.
        timed("titleKey: waiting for the learning lock") { learningLock.lock() }
        let title = spell(pixels, GlyphRun(pieces: pieces, top: place.top, unit: place.unit), with: glyphTemplates().title, white: true)
        learningLock.unlock()
        if title.sure, firstMatch(#"^Tier\d+-Wave\d+$"#, in: title.text) != nil { return title.text }
    }
    let tall = CGFloat(place.line.count) / CGFloat(place.height)
    let strip = CGRect(x: 0, y: 1 - CGFloat(place.line.upperBound) / CGFloat(place.height) - tall, width: 1, height: tall * 3)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    return timed("titleKey: by the recogniser") { recognise(image, region: strip).lazy.compactMap { titleKey(in: $0.text) }.first }
}

/// A title the recogniser read, as the same key the matcher gives.
func titleKey(in text: String) -> String? {
    guard let m = firstMatch(#"^Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)$"#, in: text.trimmingCharacters(in: .whitespaces)) else { return nil }
    return "Tier\(m[1])-Wave\(m[2])"
}

/// What a screenshot shows, as far as the driver needs: which tab, and the title's key.
enum Showing {
    case waveInfo(String)
    case stats(String)
    case neither
}

/// Tells the two tabs apart without reading them. WAVE INFO is the one whose table the matcher
/// can find by its pixels; with the title in place and no table, the modal is on STATS. Where the
/// layout cannot be found by pixels at all (a window size the cut does not fit), the recogniser
/// is asked, which is slower.
func showing(_ image: CGImage) -> Showing { timed("showing") { showingUntimed(image) } }

private func showingUntimed(_ image: CGImage) -> Showing {
    guard let pixels = Pixels(image) else { return .neither }
    if let glyphs = timed("showing: panelGlyphs", { panelGlyphs(pixels) }) {
        titlePlace = TitlePlace(span: glyphs.titleSpan, line: glyphs.titleLine, top: glyphs.title.top, unit: glyphs.title.unit,
                                width: pixels.width, height: pixels.height)
        if let key = titleKey(pixels, image) { return .waveInfo(key) }
    } else if let key = titleKey(pixels, image) {
        return .stats(key)
    }
    guard titlePlace == nil || titlePlace!.width != pixels.width || titlePlace!.height != pixels.height else { return .neither }
    // No WAVE INFO screenshot has been cut yet at this size: read the screen once.
    let words = recognise(image)
    guard let key = words.lazy.compactMap({ titleKey(in: $0.text) }).first else { return .neither }
    return words.contains { firstMatch(#"^Chance\b"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil } ? .waveInfo(key) : .stats(key)
}

/// One screenshot of the game, in memory, with the file it would be kept as.
struct Screenshot: Sendable {
    var path: String
    var capturedAt: String
    /// The file's name without its extension.
    var name: String
    var image: CGImage
}

func takeShot() -> Screenshot? { timed("takeShot") { takeShotUntimed() } }

private func takeShotUntimed() -> Screenshot? {
    guard let window = findWindow(owner: options.app) else { return nil }
    let (capturedAt, name) = captureStamp()
    let path = "\(outDir)/\(name).png"
    guard let image = picture(of: window) else { return nil }
    clickWindow = window
    watchWindowOrder(after: "a screenshot")
    return Screenshot(path: path, capturedAt: capturedAt, name: name, image: image)
}

/// Clicks a tab and looks until the screen shows it, and gives the screenshot that does.
///
/// The click goes where the tab was last found, and the screen is told by its pixels, so this is
/// a click and a screenshot or two. If that does not bring the tab up (the tabs have moved, the
/// STATS list is no longer on Total Enemies), the slow way is used: recognised looks, as in the set-up.
func switchTo(stats: Bool) -> (shot: Screenshot, key: String)? {
    var looked = 0
    func arrived() -> (shot: Screenshot, key: String)? {
        guard let shot = takeShot() else { return nil }
        looked += 1
        switch showing(shot.image) {
        case .stats(let key) where stats: return (shot, key)
        case .waveInfo(let key) where !stats: return (shot, key)
        default:
            return nil
        }
    }
    let began = Date()
    /// TOWER_DRIVE_DEBUG=1 says how each switch went, for timing the driver.
    func note(_ text: String) {
        guard environment["TOWER_DRIVE_DEBUG"] != nil else { return }
        FileHandle.standardError.write(String(format: "switch to %@: %@ after %.2fs (pictures by %@, %d looked at)\n", stats ? "STATS" : "WAVE INFO", text, Date().timeIntervalSince(began), camera.lastWay, looked).data(using: .utf8)!)
    }
    /// The quick way: a click where the tab was last found, and pictures until it shows.
    func byPlace() -> (shot: Screenshot, key: String)? {
        guard let places = tabPlaces, let window = findWindow(owner: options.app) else {
            note("no place known for the tab")
            return nil
        }
        clickWindow = window
        let place = stats ? places.stats : places.waveInfo
        // A picture costs nothing, so the screen is watched closely for the tab to come up. A
        // click that has not brought it up within half a second is made again.
        let point = pointIn(window, fx: Double(place.x), fy: Double(place.y))
        var taps = 0
        let limit = Date().addingTimeInterval(2.2)
        while Date() < limit {
            guard !stopRequested else { return nil }
            tap(point, wait: 0.05, purpose: .modal)
            taps += 1
            let again = Date().addingTimeInterval(0.5)
            while Date() < again {
                if let found = arrived() {
                    note("by its place, \(taps) click\(taps == 1 ? "" : "s")")
                    return found
                }
                pause(0.04)
            }
        }
        note("NOT by its place")
        if environment["TOWER_DRIVE_DEBUG"] != nil, let shot = takeShot() {
            // What the screen showed when the quick way gave up, and what the driver made of it.
            var seen = "neither"
            if case .stats(let key) = showing(shot.image) { seen = "STATS \(key)" }
            if case .waveInfo(let key) = showing(shot.image) { seen = "WAVE INFO \(key)" }
            let pixels = Pixels(shot.image)
            FileHandle.standardError.write("  the driver saw: \(seen); table found: \(pixels.flatMap(panelGlyphs) != nil) (\(matchFailure)); title key: \(pixels.flatMap { titleKey($0, shot.image) } ?? "none"); place \(place)\n".data(using: .utf8)!)
            keepPicture(shot.image, to: "\(outDir)/debug-\(stats ? "stats" : "waveinfo")-\(shot.name).png")
        }
        return nil
    }
    if let found = byPlace() { return found }
    guard !stopRequested else { return nil }
    if stats {
        // The tab by a look: where its list stands does not matter, each wave's film starts by
        // flinging it to its top (Home.swift).
        guard let seen = look(), let tab = seen.tab(stats: true) else { return nil }
        tap(tab, purpose: .modal)
    } else {
        guard showWaveInfo() else { return nil }
    }
    note("the slow way")
    return arrived()
}


/// How long after a drag lets go of the STATS list it is taken to be at rest. A drag leaves the
/// list a little of its speed, and it coasts on after the lift: on the live runs of 2026-12-04
/// the return from Utility coasted two rows, and the picture taken 0.15 s after the lift saw it
/// still moving.
let listSettleSeconds = 0.5

/// Whether a screenshot taken at `at` shows the list at rest: half a second or more after the
/// last drag let go of it.
func listSettled(at: Date, lifted: Date?) -> Bool {
    lifted.map { at.timeIntervalSince($0) >= listSettleSeconds } ?? true
}

/// A STATS screenshot goes to be read, under the name STATS screenshots are kept by. One taken
/// while the list may still be coasting after a drag goes with no moment (`StatsMoment`): it is
/// read and counted all the same, but it says nothing of where the list rests, and no glyph-only
/// reading takes its layout for where the rows are.
func sendStats(_ shot: Screenshot) {
    // A run started with --no-setup has not yet found the modal's edges to cut kept screenshots to.
    if statsCropBox == nil, options.cropKept, let seen = look(), statsInView(seen) { statsCropBox = modalBox(seen) }
    let name = "\(shot.name)-stats.png"
    let settled = listSettled(at: shotDate(name) ?? Date(), lifted: lastLiftAt)
    pipeline.read(StatsJob(path: "\(outDir)/\(name)", capturedAt: shot.capturedAt, name: name, trip: currentTrip, crop: statsCropBox, image: shot.image,
                           moves: settled ? listMoves.load(ordering: .relaxed) : nil))
}

/// The wave has changed (or its WAVE INFO has to be looked at again): go to WAVE INFO for one
/// screenshot and come straight back to STATS. `count`: the STATS screenshot on the way back is
/// sent as one of the wave's counts (not when the wave's film takes the count: Home.swift).
func visitWaveInfo(count: Bool = true) {
    let left = Date(), trip = currentTrip
    pipeline.visitBegins(trip)
    defer { pipeline.visitEnds(trip, seconds: Date().timeIntervalSince(left)) }
    if let (shot, key) = timed("WAVE INFO visit: there", { switchTo(stats: false) }) {
        if key != lastPanelKey {
            // The wave turned again on the way here: this is the next wave's table, and the one
            // meant has gone unread.
            pipeline.noWaveInfo(for: currentTrip)
            pipeline.finishTrip(currentTrip, seconds: driver.tripSeconds())
            // How long the title went unseen says whether a jump was watched (skipped) or not
            // (unseen): a visit stalled by a capture outage took two minutes on 2026-12-04, and
            // the four waves it missed were counted as two skipped and two gone with no word.
            let now = Date()
            let away = now.timeIntervalSince(driver.titleSeenAt)
            driver.titleSeenAt = now
            driver.startNextTrip(key, away: away)
        }
        pipeline.read(WaveJob(path: shot.path, capturedAt: shot.capturedAt, trip: currentTrip, image: shot.image, title: key, skippedBefore: driver.tripSkippedBefore, unseenBefore: driver.tripUnseenBefore, battle: driver.battles, context: driver.rowContext))
        driver.tableTaken = true
    } else {
        pipeline.noWaveInfo(for: currentTrip)
    }
    if let (shot, key) = timed("WAVE INFO visit: back", { switchTo(stats: true) }), key == lastPanelKey, count { sendStats(shot) }
}

/// The user's set-up: pause, open the modal, find Total Enemies on STATS, screenshot WAVE INFO
/// for the wave it is paused at, set the speed, and open again on STATS.
///
/// `again` is for a battle the script started itself after another ended (--auto-restart): the
/// wave it is paused at begins a new trip, where the first battle's is the run's first.
func setUpForStats(again: Bool = false) {
    settingUp = true
    defer { settingUp = false }
    print(paint("Setting the game up…", .dim))
    fflush(stdout)
    if let pause = driver.pauseReport {
        say(pause.confirmed
            ? paint("✓", .green) + String(format: " paused %.1fs after the battle was seen", pause.seconds) + (pause.bursts > 1 ? " (it took \(pause.bursts) bursts of clicks)" : "")
            : warning("A pause was sent as soon as the battle was seen, but the speed did not read x0.0 afterwards: pausing now, step by step."))
        driver.pauseReport = nil
    }
    if let seen = look(), seen.modalOpen { closeModal() }
    // --keep-speed, and the pause at once did not see the control: the modal or a pop-up was over
    // it, as a capture stopped in the middle of a film leaves it. The speed is the first the pause
    // reads. (On 2026-12-11 a battle at x6.0 was found under the modal and set to --speed's x5.0,
    // and every capture after it found x5.0.)
    let keepFirst: ((Double) -> Void)? = options.keepSpeed && !speedFoundRead ? { found in
        keepFoundSpeed(found)
        if found > 0 { say(paint("✓", .green) + " the game was found at x\(found): that speed is kept") }
    } : nil
    setSpeed(0, firstSeen: keepFirst)
    let opened = openModal()
    say(paint("✓", .green) + " modal open")
    // Say which wave the game was caught at, so a late start shows here and not later in the data.
    // (Kept for the buying at the set-up, should the WAVE INFO screenshot not give the title.)
    var seenWave: Int? = nil
    if let title = opened?.title, let m = firstMatch(#"Wave\s*(\d+)"#, in: title.text), let wave = Int(m[1]) {
        seenWave = wave
        say(wave <= 1 ? paint("✓", .green) + " paused at wave \(wave)"
            : warning("Paused at wave \(wave): waves 1 to \(wave - 1) of this battle were over before the capture could pause it."))
    }
    // --tier is only acted on at the main menu. A battle that was already running is recorded as it is.
    let titleTier = opened?.title.flatMap { firstMatch(#"Tier\s*(\d+)"#, in: $0.text) }.flatMap { Int($0[1]) }
    if let wanted = options.tier, let tier = titleTier, tier != wanted {
        say(warning("Tier \(wanted) was not picked: a battle was already running, on Tier \(tier)."))
    }
    // A battle the capture started on a tier it picked: its own title is held to that tier. (Until 2026-12-24
    // nothing was: the check above goes by `options.tier`, which is nil once the menu has been set.)
    if let wanted = driver.tierAsked, let tier = titleTier, tier != wanted {
        say(warning("The battle is on Tier \(tier), not the Tier \(wanted) asked for: the main menu was set to Tier \(wanted), and the game started another."))
        recordEvent("tierNotAsAsked", ["asked": wanted, "tier": tier])
    }
    driver.tierAsked = nil
    _ = showStats()
    say(paint("✓", .green) + " STATS scrolled to Total Enemies")
    // While the game is still paused, WAVE INFO is screenshotted for the wave it is paused at:
    // once it runs again that wave may be over before the first look.
    showWaveInfo()
    if let shot = takeShot(), case .waveInfo(let key) = showing(shot.image) {
        if again {
            pipeline.finishTrip(currentTrip, seconds: driver.lastWaveSeconds ?? driver.tripSeconds(), passedOver: driver.passedSinceTrip, through: driver.spineWave)
            pipeline.battleBegins()
            driver.startNextTrip(key)
        } else {
            lastPanelKey = key
            driver.tripsBegun += 1
            driver.tripBeganAt = Date()
            driver.tripHeld = 0
        }
        pipeline.read(WaveJob(path: shot.path, capturedAt: shot.capturedAt, trip: currentTrip, image: shot.image, title: key, skippedBefore: driver.tripSkippedBefore, unseenBefore: driver.tripUnseenBefore, battle: driver.battles, context: driver.rowContext))
        driver.tableTaken = true
        say(paint("✓", .green) + " WAVE INFO screenshotted for this wave")
    } else if !again {
        pipeline.noWaveInfo(for: currentTrip)
    } else {
        // The new battle's table not read: the old battle's trip is ended all the same, and its
        // last wave forgotten. Kept, the new battle's first wave is lower than it, and `newWave`
        // counts the battle `restartBattle` has already counted a second time.
        // (So are the waves let by in it: `waveNow` went on saying the last battle's.)
        pipeline.finishTrip(currentTrip, seconds: driver.lastWaveSeconds ?? driver.tripSeconds(), passedOver: driver.passedSinceTrip, through: driver.spineWave)
        pipeline.battleBegins()
        lastPanelKey = nil
        driver.spineWave = nil
        driver.passedSinceTrip = 0
    }
    driver.lastWaveSeconds = nil
    let closed = closeModal()
    if seenWave == nil, let tile = closed?.tile, let m = firstMatch(#"Wave\s*(\d+)"#, in: tile.text) { seenWave = Int(m[1]) }
    // The coin multiplier, and the All Coins Bonuses pop-up it opens, while the game is paused.
    readCoinBonusesAtSetUp(closed)
    // (Cleared before the buying, which reads some: cleared after it, Damage's was read again.)
    driver.infoReadThisVisit = []
    if let state = driver.upgrades { upgradesAtSetUp(state, again: again, seenWave: seenWave) }
    // Every card's value, the three tabs read through while the game is paused (TowerStats.swift).
    towerStatsPass()
    // Health and Damage's info pop-ups, read while the game is paused (UpgradeInfoPopUp.swift).
    readScheduledInfo()
    // A battle starts at the speed asked for, whatever the last was slowed or raised to (Home.swift).
    startAtChosenSpeed()
    // Home is the battle screen (Home.swift). While the game is still paused, the STATS list is
    // filmed once for this wave's Utility and survival, and left at its top for the next film.
    if let (shot, key) = openModalQuick() ?? openModal().flatMap({ _ in switchTo(stats: true) }), key == lastPanelKey {
        filmStatsAtTurn(from: shot, ending: nil, paused: true)
        if let window = findWindow(owner: options.app) { flingList(sweepRecording.kind, in: window, towardsTop: true, count: statsFlings) }
    }
    _ = closeModalQuick()
    noteSpeedOffered(setSpeed(options.gameSpeed), asked: options.gameSpeed)
    // The wave's length is counted from here: the game stood paused for all of the above.
    (driver.tripBeganAt, driver.tripHeld) = (Date(), 0)
    home = HomeState()
    say(paint("✓", .green) + " on the battle screen: STATS is filmed and WAVE INFO screenshotted as each wave begins")
    print("")
}


/// When the title has shown one wave for too long.
///
/// A battle that is lost while the modal is open stays behind it: the GAME STATS box comes up
/// under the modal, the background only goes a little darker, and the modal goes on showing the
/// last wave. The driver, which goes by the modal, then waited on that wave for good (on
/// 2026-12-02, two and a half minutes, until a look for a gem happened to close the modal).
///
/// A wave is 26 seconds and its cooldown 9 at the game's own pace (the wiki's "Gameplay" page),
/// so at speed x5 a new one comes every seven. When the title has not changed for three waves'
/// worth, and twenty seconds at the least, the modal is closed for a look. If the battle is
/// still on (the game is paused, or slower than asked) the modal is opened again and the next
/// look waits twice as long, up to five minutes.
///
/// Not made since 2026-12-05: at home the modal is closed, and a battle's end is seen there
/// (`NotBattleClock`, Home.swift). `waveSeconds` is still what `WaveJump` goes by.
enum StallWatch {
    static let waveSeconds = 35.0
    static func limit(speed: Double, checks: Int) -> Double {
        let first = max(20, 3 * waveSeconds / max(speed, 0.25))
        return min(300, first * pow(2, Double(checks)))
    }
    static func due(since waveSeenAt: Date, now: Date, speed: Double, checks: Int) -> Bool {
        now.timeIntervalSince(waveSeenAt) >= limit(speed: speed, checks: checks)
    }
    /// Whether a look behind the modal that found the battle still on should set the speed: the
    /// control reads x0.0 (the game stands paused, and the tool is not the one holding it: it
    /// does not look behind the modal during its own pauses), or it could not be read on a
    /// second look or later. A game that runs slower than asked is left: that may be all it offers.
    static func shouldSetSpeed(seen speed: Double?, checks: Int) -> Bool {
        guard let speed = speed else { return checks >= 2 }
        return speed <= 0
    }
}

/// Whether a jump in the title was seen as it happened: the driver had the title before it a
/// moment ago. A wave takes 35 seconds at the game's own pace (`StallWatch`), 7 at x5; away for
/// less than six tenths of one, the driver cannot have missed a whole wave being played, so the
/// numbers jumped were skipped. Never less than two looks' worth: the title is only seen once a look.
enum WaveJump {
    static func limit(speed: Double, interval: Double) -> Double {
        max(2 * interval + 0.5, 0.6 * StallWatch.waveSeconds / max(speed, 0.25))
    }
    static func seen(away: Double, speed: Double, interval: Double) -> Bool {
        away <= limit(speed: speed, interval: interval)
    }
}

/// Seconds awake since a moment. The wall clock counts the time a Mac sleeps and the system's
/// uptime does not, so a visit the Mac slept through is as long as it was worked on.
struct AwakeClock: Sendable {
    let uptime: TimeInterval
    init(uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) { self.uptime = uptime }
    func seconds(uptime now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double { max(0, now - uptime) }
}

/// Tells that the Mac has slept: the wall clock went on by more than the uptime did.
///
/// On 2026-12-03 a Mac on battery slept from 08:31 to 13:55 with the game left at x0.0. The
/// time was charged to the visit that was under way, and after the wake nothing set the game
/// going. The loop asks this on every look; a sleep is recorded, taken off the wave's length,
/// and followed by a look at the speed (`afterWake`).
struct SleepWatch: Sendable {
    private(set) var wall: Date
    private(set) var uptime: TimeInterval
    /// A difference under this is the two clocks' own drift over a long look.
    static let least = 30.0
    init(wall: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.wall = wall
        self.uptime = uptime
    }
    /// The seconds slept since the last call, nil when the Mac has been awake throughout.
    mutating func slept(wall now: Date = Date(), uptime up: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double? {
        let asleep = now.timeIntervalSince(wall) - (up - uptime)
        wall = now
        uptime = up
        return asleep >= SleepWatch.least ? asleep : nil
    }
}

/// The Mac has woken from `seconds` of sleep: the sleep is recorded and taken off the wave's
/// length, the modal closed, and the speed set to the one asked for if it reads anything else
/// (a game that was paused when the Mac slept is still paused). Then back to STATS.
func afterWake(slept seconds: Double) {
    let clock = TimedScope("after a sleep"); defer { clock.end() }
    driver.held(seconds)
    takeGemsInSight(picture: closeModalQuick(), during: "look after a wake")
    let seen = stopRequested ? nil : look()
    let speed = seen.flatMap(speedShown)?.value
    var fields: [String: Any] = ["seconds": (seconds * 10).rounded() / 10]
    if let speed = speed { fields["speedSeen"] = speed }
    var said = "The Mac slept for \(ageText(seconds))"
    if let seen = seen, [Screen.battleEnded, .mainMenu].contains(seen.screen) {
        // The loop's next look ends the run or starts the next battle.
        recordEvent("slept", fields)
        print(timePrefix(stamp()) + warning(said + "; the battle is over."))
        return
    }
    let wanted = speedToSet()
    if speed != wanted, !stopRequested {
        let back = setSpeedQuick(wanted)
        fields["speedSet"] = back.isAt(wanted)
        // Nothing could be read yet: the window gives no picture for a while after a wake (ten of the
        // eleven sleeps of 2026-12-15 ended so). Set from home when it does (`homeDuties`).
        driver.speedOwed = back == .unread
        said += speed.map { "; the game was at x\($0)" } ?? "; the game's speed could not be read"
        switch back {
        case .notOffered(let nearest): said += " and is at x\(nearest), the nearest to x\(wanted) the game offers."
        case .reached: said += " and is set going again at x\(wanted)."
        case .unread: said += " yet: it is set to x\(wanted) when it can be."
        case .battleOver: said += "; the battle is over."
        }
    } else {
        said += "; the game is at x\(wanted)."
    }
    recordEvent("slept", fields)
    print(timePrefix(stamp()) + warning(said))
    fflush(stdout)
    if !stopRequested { backToStats() }
    nothingKnownSince = nil
    driver.waveSeenAt = Date()
}

/// The name the screen a battle ended on is kept under. With --auto-restart a run has several.
func endedFile() -> String { options.autoRestart ? "battle-ended-\(captureStamp().name).png" : "battle-ended.png" }

/// Clicks RETRY on the box a battle ended on until the box has gone: true when it has. A panel
/// left open over the box is closed first. A box with no RETRY (a tournament's) is never tapped,
/// and stays: false.
///
/// A look the recogniser gave nothing for says nothing of the box: it is looked at again, for as long as an
/// outage is waited out, and the run is ended for `./capture` to start again when one is due
/// (`restartIfRecognitionIsOut`). Until 2026-12-27 such a look was "the box has gone": with recognition failing
/// as a battle ended (the end box's perk list and ROUND STATS are the most it reads in a battle), RETRY was said
/// to be tapped with nothing tapped, a battle was waited for ten minutes, and the run ended with a status
/// `./capture` does not start again for.
func clickRetry() -> Bool {
    var tries = 0
    let unreadUntil = Date().addingTimeInterval(RecogniserOutage.patience + 30)
    while tries < 6, !stopRequested {
        guard let seen = look() else { tries += 1; pause(0.5); continue }
        if seen.screen == .unreadable, Date() < unreadUntil {
            restartIfRecognitionIsOut()
            pause(1)
            continue
        }
        tries += 1
        // A panel left open over the box (ROUND STATS, the perks) hides RETRY: close it first.
        if closePopUp(seen) { continue }
        guard let retry = retryButton(in: seen.words) else {
            if seen.screen != .battleEnded, seen.screen != .unreadable { return true }
            pause(0.5)
            continue
        }
        tap(seen.point(retry), wait: 1.2, purpose: .retry)
    }
    return false
}

/// Between a battle's end and the next one's set-up the loop's own asking is not reached (`runStats`): asked here,
/// whether text recognition has been out long enough for the run to end itself and be started again.
func restartIfRecognitionIsOut(now: Date = Date()) {
    guard scriptedGame == nil else { return }
    if RecogniserOutage.restartDue(failingSince: recogniser.failingSince, now: now, underScript: RecogniserOutage.underScript, stuck: recognitionGate.stuck,
                                   failingsBegun: recogniser.failingsBegun) {
        recordRecogniserTroubles()
        restartForRecognition()
    }
}

/// Whether the tournament asked for waits for the Mac to be plugged in: said, in the log and to the
/// phone, and it is asked again when the next battle ends.
func tournamentHeld(_ power: PowerState) -> Bool {
    guard let why = power.tournamentRefusal else { return false }
    print(timePrefix(stamp()) + warning("The tournament is not entered yet. \(why). It is tried again when the next battle ends."))
    recordEvent("tournamentHeld", ["charge": power.charge ?? NSNull(), "least": PowerState.tournamentLeast])
    return true
}

/// Whether a card preset or a Workshop preset is to be set for the battle that comes now. Those asked for with a
/// tournament that is held back wait with it (since 2026-12-23): the farm battle meanwhile keeps its own.
func presetsForNextBattle(tournamentHeld: Bool) -> Bool {
    !tournamentHeld && (driver.nextCards != nil || driver.nextWorkshop != nil)
}

/// --auto-restart: the battle has ended on its GAME STATS box. Clicks RETRY, waits for the new
/// battle, and sets it up as the first was. False when the box would not go (the run then ends).
/// After a Dissonant run it is a usual battle that comes, by HOME (`farmAfterDissonant`).
func restartBattle() -> Bool {
    driver.restartFailure = nil
    var left = false
    var by = "RETRY"
    let dissonantMade = farmAfterDissonant()
    // At the main menu already (a battle the tool ended may come out there): no RETRY to click.
    var atMenu = driver.screenSeen == .mainMenu
    // A tournament asked for after this battle: entered from the main menu. One that cannot be
    // entered is said, and the run goes on as it was.
    // (On a battery that is running out it is kept for the next battle's end: Power.swift.)
    let held = driver.nextTournament != nil && tournamentHeld(drivingPower)
    if let gems = driver.nextTournament, !held {
        driver.nextTournament = nil
        takeSpeedNext()
        // (Queued as the tool started, the battle's tier was not read yet: it is by its end.)
        driver.farmAfterTournament = driver.farmAfterTournament ?? farmInHand()
        if let why = goHome() { driver.restartFailure = why; return false }
        guard !stopRequested else { return false }
        atMenu = true
        _ = prepareCards(dissonant: nil)
        takePresetsForTournament()
        let entered = enterTournament(ticketGems: gems)
        print(timePrefix(stamp()) + paint(entered.message ?? (entered.done ? "The tournament was entered" : "The tournament was not entered"), entered.done ? .cyan : .yellow))
        if entered.done {
            // The battle is under way: set up below, as after RETRY.
            by = "Tournament"
            left = true
        } else {
            // Not entered: the farm goes on from the main menu, as it was. (As the tournament's own farm
            // says it: a Dissonant run ended for the tournament is made again, one played out is not.)
            if driver.nextTier == nil, let farm = driver.farmAfterTournament {
                driver.nextTier = farm.tier
                options.ask(dissonant: farm.dissonant, endWave: farm.endWave)
            }
            driver.farmAfterTournament = nil
        }
    }
    // (A Dissonant run is started from the main menu: RETRY is not known to keep the kind.)
    // (So is one after a battle a card was swapped in: RETRY would start it on the swapped cards.)
    // (And so is the usual battle after a Dissonant run, its tier known or not.)
    // (And one whose preset has other perks than the battle that ended: they are the main menu's to set.)
    let presets = presetsForNextBattle(tournamentHeld: held)
    // The kind of the battle asked for, now that it is the one that comes. (Not into a tournament just entered:
    // it has none, and what was asked for before it was let go as it was asked.)
    // (And its upgrade preset, before the perks are held against it.)
    if !left, driver.nextTier != nil { takeKindNext(); takePresetNext() }
    if !left, atMenu || dissonantMade || driver.nextTier != nil || presets || options.dissonant != nil || cardsSwapped() != nil || perksDifferNow() {
        // Asked for from the phone: another tier, another card preset or Workshop preset, and all are
        // the main menu's. HOME, the cards, and the BATTLE button is `pauseAtOnce`'s to click (with the
        // tier's arrows first).
        let tier = driver.nextTier
        driver.nextTier = nil
        // (Its speed with it. Not where a tournament is held back for the battery: the speed is that one's.)
        if tier != nil, !held { takeSpeedNext() }
        if let why = goHome() { driver.restartFailure = why; return false }
        guard !stopRequested else { return false }
        if presets {
            _ = takeCardsNext()
            _ = takeWorkshopNext()
        }
        options.autoStart = true
        options.tier = tier
        by = tier.map { "BATTLE on Tier \($0)" } ?? "BATTLE"
        left = true
    }
    if !left {
        left = clickRetry()
        if !left { driver.restartFailure = "RETRY was tapped on the box the battle ended on, and the box stayed" }
    }
    guard left, !stopRequested else { return false }
    writeTowerStats(why: "battle end")
    driver.battles += 1
    driver.titleIsLastBattles = true
    // (What was asked for after the battle that ended has been taken above: none waits now.)
    tellStartNext()
    driver.battleAfterEnd = driver.battles
    battleCounted()
    // The battle's own counts of waves not shown start again here: when the new battle's WAVE INFO
    // is not read, no lower wave is seen to reset them (`startNextTrip`).
    driver.wavesNotShownThisBattle = 0
    driver.wavesUnseenThisBattle = 0
    // Before the new battle's export is read: it says the new battle's cards.
    driver.demon.newBattle()
    driver.nuke.newBattle()
    driver.barrage.newBattle()
    driver.cardSwap = CardSwapWatch()
    driver.coinMultiplier.newBattle()
    driver.towerStats.newBattle()
    driver.upgradeMaps = [:]
    driver.healthInfoWave = nil
    print(timePrefix(stamp()) + paint("↻ \(by) \(by == "RETRY" ? "tapped" : "is next"): battle \(driver.battles) of this run is starting.", .bold, .cyan))
    // (By HOME, the click on BATTLE is `pauseAtOnce`'s, and so is the news of it.)
    if by == "RETRY" || by == "Tournament" { recordEvent("battleStarted", ["by": by, "battle": driver.battles]) }
    // (By RETRY the cards are the last battle's. From the main menu they may be others, and the
    // export there is was written before: `StartCopyCards`.)
    keepExport(.start, cards: by == "RETRY" ? .asBefore : .notKnown)
    // The new battle's counts start again, and so do the things counted by the battle: before
    // the set-up, whose WAVE INFO row carries the battle's context (a tournament's, or not).
    driver.gems.newBattle()
    driver.perks.newBattle()
    driver.tournament.newBattle()
    // RETRY starts the same battle again: after a usual one, a usual one. (After a Dissonant run it is
    // not known to keep the kind.) By HOME, the kind is known once the battle is started there.
    let kind: BattleKind = by == "Tournament" || (by == "RETRY" && driver.battleKind == .usual) ? .usual : .unknown
    pauseAtOnce(app: options.app, folder: outDir, foreground: options.foregroundClicks, kind: kind)
    if stopRequested { stopNow() }
    setUpForStats(again: true)
    driver.waveSeenAt = Date()
    driver.stallChecks = 0
    statsSearchFailedAt = nil
    nothingKnownSince = nil
    // The new battle's waves are counted to its first sweep from its first wave seen.
    return true
}

/// The WAVE INFO table is not showing. Looks once, says what the screen is, and takes one step
/// back towards the table, clicking only at something just found: a known pop-up's X, the WAVE
/// INFO tab if the modal is open, the Tier / Wave tile if it is closed. On a screen it does not
/// know it clicks nothing and waits.
///
/// Returns why the battle has ended, when it has: the main menu has shown on two looks running,
/// or for a full minute the screen has shown nothing the driver knows. That screenshot is kept
/// as battle-ended.png.
func findTheWayBack() -> String? {
    let clock = TimedScope("findTheWayBack"); defer { clock.end() }
    guard let seen = look() else { return nil }
    let screen = seen.screen
    // The box that asks how to leave the battle: the battle is on behind it. The player may have opened
    // it, so it is left for a minute; then it is closed and the game set going. (On 2026-12-16 one the
    // tool had left open was taken after that minute for the battle's end, and the run stopped.)
    if exitBoxOpen(seen.words) {
        sawScreen(screen)
        guard driver.nothingKnown(at: Date()) else { return nil }
        nothingKnownSince = nil
        print(timePrefix(stamp()) + warning("The game's box to leave the battle has been open for a minute: closing it, and the battle goes on."))
        if closeExitBox() {
            closeGameMenu()
            setSpeed(options.gameSpeed, must: false)
        }
        return nil
    }
    sawScreen(screen, image: seen.image)
    switch screen {
    case .battle(_, popUp: .some):
        nothingKnownSince = nil
        closePopUp(seen)
    case .battle(modal: .none, _):
        // The tile, or only the speed control (the tile is covered): the battle is still on.
        nothingKnownSince = nil
        // The upgrade panel folded away (its open tab's icon tapped, by hand or by a key): the
        // bar, the tile and the speed have dropped below where they are watched for. Opened, and
        // the loop finds the battle screen it knows.
        if panelFolded(seen.words) { unfoldUpgradePanel(seen.window, why: "way back") }
        else if let tile = seen.tile { tap(seen.point(tile), purpose: .modal) }
    case .battle:
        // The loop could not tell the tab by its pixels, so no WAVE INFO screenshot has been cut
        // since the screen last changed: bring WAVE INFO up, and the loop takes it from there.
        nothingKnownSince = nil
        if !seen.onWaveInfo, let tab = seen.tab(stats: false) { tap(tab, purpose: .modal) }
    case .battleEnded:
        driver.battleSeenOver()
        let box = endBox(seen.words) ?? .game
        var seen = seen
        if box == .tournament, gameStats(seen.words)["rank"] == nil {
            // The rank comes a moment after the box: "currently at rank: ..." first (2026-12-05,
            // wave 741). Waited for, ten seconds at most: the battle is over, nothing is missed.
            for _ in 0..<20 where !stopRequested {
                pause(0.5)
                guard let again = look(), endBox(again.words) == .tournament else { continue }
                seen = again
                if gameStats(again.words)["rank"] != nil { break }
            }
        }
        keepPicture(seen.image, to: "\(outDir)/\(endedFile())")
        if box == .tournament, !driver.tournament.isTournament {
            // Not seen as one before its end (a run started late, its tile never read): it is one
            // all the same, so no perks are looked for and no RETRY is clicked.
            driver.tournament.tier = titleTierWave(lastPanelKey).tier.map { "\($0)+" } ?? "+"
            driver.tournament.by = "end box"
        }
        var said = gameStats(seen.words)
        if said["tournament"] == nil, let league = driver.tournament.tier { said["tournament"] = league }
        if let set = driver.endedForWave { said["endWave"] = set }
        recordEvent("battleEnded", said.merging(["by": box.rawValue]) { first, _ in first })
        // The box's PERKS button lists every perk the battle took (--perk-list). A tournament has none.
        if options.perkList, !driver.perks.listGivenUp, !driver.tournament.isTournament, recogniser.failure == nil { readPerksAtEnd(seen) }
        // And MORE STATS opens ROUND STATS, the game's account of the whole battle. (A tournament's
        // box has its More Stats too; if what it opens is not ROUND STATS, that is said once.)
        if options.stats, !driver.roundStatsGivenUp, recogniser.failure == nil, !stopRequested, let again = look(), isGameStats(again.words) { readRoundStats(from: again) }
        // A rank not shown yet gets one more look, on the box ROUND STATS hands back to: on the
        // second entry of the tournament of 2026-12-11 the box still said "currently at rank: ..."
        // after the ten seconds above. Its own line, since battleEnded is written by now.
        if box == .tournament, said["rank"] == nil, recogniser.failure == nil, !stopRequested,
           let later = look(), endBox(later.words) == .tournament, let rank = gameStats(later.words)["rank"] as? Int {
            said["rank"] = rank
            said["rankShown"] = nil
            recordEvent("tournamentRank", ["rank": rank, "wave": said["wave"] ?? NSNull(), "by": "a later look at the box"])
        }
        keepExport(.end)
        return "the game shows \(box.rawValue)" + ((said["wave"] as? Int).map { ", at wave \($0)" } ?? "") + ((said["killedBy"] as? String).map { ", killed by \($0)" } ?? "")
            + ((said["league"] as? String).map { ", \($0) League" } ?? "") + ((said["rank"] as? Int).map { ", at rank \($0)" } ?? "")
            + (said["rankShown"] as? Bool == false ? " (the box had not shown the rank: \"currently at rank: ...\")" : "")
    case .mainMenu where battleInHand(seen.words):
        // The battle was left for the main menu and is still in hand (RESUME BATTLE): not its end. The
        // player is waited for as long as for a window that has gone.
        nothingKnownSince = nil
        let since = driver.battleLeftSince ?? Date()
        if driver.battleLeftSince == nil {
            driver.battleLeftSince = since
            print(timePrefix(stamp()) + warning("The game is at its main menu with the battle waiting (RESUME BATTLE). Waiting for it to be resumed."))
        }
        guard WindowGone.ends(since: since) else { return nil }
        recordEvent("battleLeft", ["seconds": Int(Date().timeIntervalSince(since))])
        return "The battle was left for the main menu \(Int(WindowGone.patience / 60)) minutes ago and has not been resumed"
    case .mainMenu:
        driver.battleLeftSince = nil
        driver.battleSeenOver()
        // Seen, not inferred. Twice, so a screen passing through is not taken for the end.
        driver.menuLooks += 1
        guard driver.menuLooks >= 2 else { return nil }
        keepPicture(seen.image, to: "\(outDir)/\(endedFile())")
        recordEvent("battleEnded", ["by": "main menu"].merging(driver.endedForWave.map { ["endWave": $0] } ?? [:]) { first, _ in first } as [String: Any])
        keepExport(.end)
        return "the game is back at its main menu"
    case .unknown, .unreadable, .home:
        // A home screen is not taken for the battle's end: the battle's menu opens some of them.
        if driver.nothingKnown(at: Date()) {
            keepPicture(seen.image, to: "\(outDir)/\(endedFile())")
            // Left, not ended: no box said so. On 2026-12-19 a minute on the GUILD page was put down
            // as the end of the battle at wave 2022, which was resumed and recorded on in the next
            // folder, and the history had one battle as two (`carriesOn` joins none that has ended).
            recordEvent("battleLeft", ["by": "nothing known for a minute", "screen": screen.name, "seconds": 60])
            keepExport(.end)
            return "no modal, tile or speed control for a minute"
        }
    }
    return nil
}

/// --stats-probe: says what it can find on the screen as it is, and clicks nothing.
func probeForStats() {
    guard let seen = look() else { fail("could not capture the game window") }
    func place(_ word: Word?) -> String {
        guard let word = word else { return paint("not found", .yellow) }
        return String(format: "\"%@\" at %.3f, %.3f of the window", word.text, word.box.midX, 1 - word.box.midY)
    }
    print("screen:          \(seen.screen.name)")
    print("ad gem button:   " + (seen.claim.map { place($0.word) + ($0.gems.map { "  (\($0) gems)" } ?? "") } ?? paint("not found", .yellow)))
    print("gem counter:     " + (seen.gemsShown.map(String.init) ?? paint("not read", .yellow)))
    print("modal open:      \(seen.modalOpen)" + (seen.modalOpen ? "  (on \(seen.onWaveInfo ? "WAVE INFO" : "STATS"))" : ""))
    print("title:           " + place(seen.title))
    print("WAVE INFO tab:   " + place(seen.word(#"^WAVE\s*INFO$"#)))
    print("STATS tab:       " + place(seen.word(#"^[S5]TAT[S5]$"#)))
    print("Tier/Wave tile:  " + place(seen.tile))
    print("game speed:      " + (seen.speed.map { "x\($0.value)  " + place($0.word) } ?? paint("not found", .yellow)))
    print("Total Enemies section in view: \(statsInView(seen))")
    if seen.modalOpen, !seen.onWaveInfo {
        let stats = readStats(seen.image)
        print(describe(stats))
        for (key, value) in stats.more.sorted(by: { $0.key < $1.key }) { print("  " + key.padding(toLength: 44, withPad: " ", startingAt: 0) + value) }
    }
    print("accessibility permission (needed to click): \(AXIsProcessTrusted())")
}

/// Part of --click-probe: what a background click does to where the game's window sits among the
/// others. The front app and the cursor can both stay put while the window still comes forward, so
/// its rank is read around each part of a click, around each way of making one, and around clicks
/// made in quick succession. The modal has to be open: the clicks go to its two tabs.
func probeWindowOrder(_ seen: Look) {
    let window = seen.window
    guard let waveInfoTab = seen.tab(stats: false), let statsTab = seen.tab(stats: true) else {
        print("window order: not tried (the tabs were not found)")
        return
    }
    func rank() -> Int { windowRank(window) ?? -1 }
    /// Puts the other windows back over the game after it has come forward, by leaving the front
    /// app and coming back to it.
    func cover(to wanted: Int) {
        guard rank() < wanted, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != window.pid else { return }
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" && $0.processIdentifier != app.processIdentifier }?.activate()
        Thread.sleep(forTimeInterval: 0.5)
        app.activate(options: [.activateAllWindows])
        Thread.sleep(forTimeInterval: 0.9)
        if rank() < wanted { print("    (the game could not be covered again: rank \(rank()); what follows starts from there)") }
    }
    let start = rank()
    print("window order: the game's window is at rank \(start) (0 is on top)")
    if start <= 0 {
        print("  the game is already on top, so nothing can be learned: put another window over it and run this again.")
        return
    }
    func report(_ name: String, _ was: Int, extra: String = "") {
        let now = rank()
        print("  " + name.padding(toLength: 44, withPad: " ", startingAt: 0) + "rank \(was) → \(now)" + (now < was ? "  ROSE" : "") + extra)
        cover(to: start)
    }

    print(" the parts of one click, each on its own:")
    func part(_ name: String, _ send: () -> Void) {
        let was = rank()
        send()
        Thread.sleep(forTimeInterval: 0.4)
        report(name, was)
    }
    part("the notice that the app is active") { backgroundNotice(active: true, window) }
    part("a Command-click at the corner") {
        backgroundMouse(.leftMouseDown, at: .zero, command: true, window)
        backgroundMouse(.leftMouseUp, at: .zero, command: true, window)
    }
    part("the pointer moved to the tab") { backgroundMouse(.mouseMoved, at: statsTab, window) }
    part("the press") { backgroundMouse(.leftMouseDown, at: statsTab, window) }
    part("the release") { backgroundMouse(.leftMouseUp, at: statsTab, window) }
    part("the notice that the app is not active") { backgroundNotice(active: false, window) }

    print(" ways of making a click (each one changes tab, to show whether the game took it):")
    func way(_ name: String, _ recipe: ClickRecipe) {
        guard let before = look(), before.modalOpen else { print("  \(name): the modal is gone"); return }
        let was = rank()
        backgroundClick(window, at: before.onWaveInfo ? statsTab : waveInfoTab, recipe: recipe)
        Thread.sleep(forTimeInterval: 0.7)
        let took = look().map { $0.modalOpen && $0.onWaveInfo != before.onWaveInfo } ?? false
        report(name, was, extra: took ? "   the game took it" : "   the game IGNORED it")
    }
    way("as the driver clicks now", ClickRecipe())
    way("without Command on the press", ClickRecipe(commandOnPress: false))
    way("without the Command-click at the corner", ClickRecipe(cornerClick: false))
    way("without the two notices", ClickRecipe(notices: false))
    way("the press alone", ClickRecipe(notices: false, cornerClick: false, commandOnPress: false))

    print(" five clicks on one tab, one after another:")
    for gap in [0.05, 0.4] {
        let was = rank()
        for _ in 0..<5 {
            backgroundClick(window, at: statsTab)
            Thread.sleep(forTimeInterval: gap)
        }
        Thread.sleep(forTimeInterval: 0.4)
        report(String(format: "%.2f s apart", gap), was)
    }
}

/// --click-probe: checks that background clicks work here. With the game not in front it opens
/// the modal, changes tab, drags the STATS list and closes the modal, and says which of those the
/// game acted on, and whether the cursor or the front app moved. It never sends a real click to
/// the screen, which with the game behind other windows would land on whatever is in front.
/// --look / --tap-at: for learning a screen of the game the tool does not know yet. Clicks once
/// at the point given (if one is), then keeps a picture and prints every word with its place.
func probeLook() {
    guard let first = look() else { fail("could not capture the game window") }
    if let at = options.tapAt {
        guard AXIsProcessTrusted() else { fail("--tap-at needs Accessibility permission for the app this runs from.") }
        clickMode = options.foregroundClicks ? .screen : .background
        tap(pointIn(first.window, fx: at.x, fy: at.y), wait: 1.0)
    }
    guard let seen = options.tapAt == nil ? first : look() else { fail("could not capture the game window") }
    if let path = options.lookTo { _ = writePNG(seen.image, to: path) }
    print("screen: \(seen.screen.name)")
    for button in cardPresetButtons(in: seen.words) { print("card preset: \(button.text)\(cardPresetChosen(button, in: seen.image) ? "  (in use)" : "")") }
    for word in seen.words.sorted(by: { ($0.box.midY, $0.box.midX) < ($1.box.midY, $1.box.midX) }) {
        print(String(format: "%.3f,%.3f  w%.3f  %@", word.box.midX, word.box.midY, word.box.width, word.text))
    }
}

func probeClicks() {
    guard AXIsProcessTrusted() else { fail("--click-probe needs Accessibility permission for the app this runs from.") }
    func front() -> String { NSWorkspace.shared.frontmostApplication?.localizedName ?? "?" }
    func cursor() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
    guard let first = look() else { fail("could not capture the game window") }
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == first.window.pid {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }?.activate()
        Thread.sleep(forTimeInterval: 0.8)
    }
    print("front app: \(front()); window-position function available: \(setWindowLocation != nil)")
    func yes(_ ok: Bool?) -> String { ok == nil ? "not tried" : (ok! ? "works" : "no") }
    clickMode = .background
    let before = cursor(), frontBefore = front()
    var opened: Bool? = nil, tabs: Bool? = nil, dragged: Bool? = nil, closed: Bool? = nil
    if let seen = look(), !seen.modalOpen, let tile = seen.tile {
        tap(seen.point(tile), wait: 0.7, purpose: .modal)
        opened = look()?.modalOpen ?? false
    }
    if var seen = look(), seen.modalOpen {
        let wasOnWaveInfo = seen.onWaveInfo
        if let tab = seen.tab(stats: wasOnWaveInfo) { tap(tab, wait: 0.7, purpose: .modal) }
        tabs = look().map { $0.modalOpen && $0.onWaveInfo != wasOnWaveInfo } ?? false
        if let now = look(), now.onWaveInfo, let tab = now.tab(stats: true) { tap(tab, wait: 0.7, purpose: .modal) }
        // Drag the STATS list and see whether its labels moved. (Its counts change by themselves.)
        func rowPlaces(_ seen: Look) -> String {
            seen.words.filter { firstMatch(#"^[A-Za-z][A-Za-z /]+$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && $0.box.midY < 0.72 }
                .map { "\($0.text)@\(Int($0.box.midY * 100))" }.joined(separator: "|")
        }
        if let now = look(), now.modalOpen, !now.onWaveInfo {
            seen = now
            let was = rowPlaces(now), x = now.window.bounds.midX
            let low = now.window.bounds.minY + now.window.bounds.height * 0.70, high = now.window.bounds.minY + now.window.bounds.height * 0.55
            drag(from: CGPoint(x: x, y: low), to: CGPoint(x: x, y: high))
            dragged = look().map { rowPlaces($0) != was } ?? false
            if dragged == true { drag(from: CGPoint(x: x, y: high), to: CGPoint(x: x, y: low)) }
        }
        if let now = look(), now.modalOpen { probeWindowOrder(now) }
        if let now = look(), let title = now.title {
            tap(now.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012), wait: 0.7, purpose: .modal)
            closed = !(look()?.modalOpen ?? true)
        }
    }
    let moved = hypot(cursor().x - before.x, cursor().y - before.y) > 2
    print("open the modal: \(yes(opened))   change tab: \(yes(tabs))   drag the list: \(yes(dragged))   close the modal: \(yes(closed))")
    print("cursor moved meanwhile: \(moved)   front app: \(frontBefore) → \(front())")
}
