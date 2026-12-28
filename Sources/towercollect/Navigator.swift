// Getting about the game quickly: the modal closed and opened by where its X and the Tier / Wave
// tile were last found, the speed read from its own strip, and each move checked on the frames as
// they come by what the screen shows (its pixels, a glyph read of the health bar), not after a
// fixed wait by a reading of the whole window.
//
// Before this every trip away from STATS (a sweep, an upgrade visit, a gem look, the perks, the
// heat, a stall check) closed the modal, paused, opened and came back the careful way: `bring`
// loops of recognised looks (170 to 260 ms each) with a 0.4 s wait after each click, about a dozen
// looks a trip, and the pause-and-back sequence written out eight times over. The careful ways are
// still here: each quick move hands over to its careful way when the screen does not answer as
// it should in time (a pop-up in front, a place not known yet, a battle that has ended).

import AppKit
import CoreGraphics
import Foundation

// MARK: - What a picture shows, by its pixels

/// Whether a picture is of the battle screen with the modal closed: no title where the modal's is,
/// and the tower's health bar (which the modal covers) read by its glyphs, or else the Tier / Wave
/// tile read where it was last found.
func bareBattle(_ image: CGImage) -> Bool {
    guard case .neither = showing(image) else { return false }
    if !healthTemplates.isEmpty, readHealth(image, words: [], mayVote: false) != nil { return true }
    return tileInSight(image)
}

/// Whether the Tier / Wave tile shows where it was last found: read from its own small part of the
/// picture. (The box a battle ends on has its PERKS button there.)
func tileInSight(_ image: CGImage) -> Bool {
    guard let tile = healthPlaces.tile else { return false }
    let part = CGRect(x: max(0, tile.x - 0.16), y: max(0, 1 - tile.y - 0.05), width: 0.32, height: 0.1)
    return recognise(image, region: part).contains { firstMatch(#"^(Tier|Wave)\s*\d+"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
}

/// Whether a picture shows the modal, on either tab.
func modalShowing(_ image: CGImage) -> Bool {
    if case .neither = showing(image) { return false }
    return true
}

// MARK: - The moves

/// How long each quick move waits for the screen to answer before it goes the careful way, and
/// when it clicks again. The modal takes about a quarter of a second to come or go.
enum QuickTiming {
    static let modalDeadline = 1.2
    static let clickAgainAfter = 0.45
    static let speedDeadline = 0.8
}

/// Closes the modal by its X and gives the first picture of the battle screen. A modal already
/// closed costs one picture. Goes the careful way (`closeModal`, recognised looks) when the X has
/// not been found yet, when something other than the modal is in front, or when the screen has
/// not answered in time.
@discardableResult
func closeModalQuick() -> CGImage? {
    let clock = TimedScope("quick: close the modal")
    defer { clock.end() }
    guard let window = findWindow(owner: options.app), let now = picture(of: window) else { return closeModal()?.image }
    clickWindow = window
    if bareBattle(now) { return now }
    guard let closeAt = healthPlaces.close, modalShowing(now) else { return carefulClose("the modal's X is not known, or the modal is not what is in front") }
    let point = pointIn(window, fx: Double(closeAt.x), fy: Double(closeAt.y))
    tap(point, wait: 0, purpose: .modal)
    var clicked = Date()
    let closed = waitUntil("the modal closed", deadline: QuickTiming.modalDeadline, in: window) { image in
        if bareBattle(image) { return true }
        // Still showing the modal after a while: the click did not take.
        if Date().timeIntervalSince(clicked) > QuickTiming.clickAgainAfter, modalShowing(image) {
            tap(point, wait: 0, purpose: .modal)
            clicked = Date()
        }
        return false
    }
    return closed ?? carefulClose("the battle screen did not show after the X was clicked")
}

private func carefulClose(_ why: String) -> CGImage? {
    timings.add("quick: close the modal, the careful way", 0)
    if environment["TOWER_DRIVE_DEBUG"] != nil { FileHandle.standardError.write("quick close: \(why); the careful way\n".data(using: .utf8)!) }
    return closeModal()?.image
}

/// Opens the modal by the Tier / Wave tile and brings STATS up, and gives the picture of STATS.
/// The tile is clicked only with the battle screen in sight and the tower alive (the box a battle
/// ends on has its PERKS button where the tile is). Nil when the modal could not be brought up
/// this way: the caller goes the careful way (`showStats`).
func openModalQuick() -> (shot: Screenshot, key: String)? {
    let clock = TimedScope("quick: open the modal")
    defer { clock.end() }
    guard let tileAt = healthPlaces.tile, let window = findWindow(owner: options.app), let now = takeShot() else { return nil }
    clickWindow = window
    switch showing(now.image) {
    case .stats(let key): return (now, key)
    case .waveInfo: return switchTo(stats: true)
    case .neither: break
    }
    // The tile is clicked only where it is seen, with the tower alive: a pop-up over it (All Coins
    // Bonuses covers it) would take the click, and so would the box a battle ends on.
    guard readHealth(now.image, words: [], mayVote: false).map(tileMayBeClicked) ?? true, tileInSight(now.image) else { return nil }
    let tile = pointIn(window, fx: Double(tileAt.x), fy: Double(tileAt.y))
    tap(tile, wait: 0, purpose: .modal)
    var clicked = Date()
    guard let opened = waitUntil("the modal opened", deadline: QuickTiming.modalDeadline, in: window, { image in
        if modalShowing(image) { return true }
        if Date().timeIntervalSince(clicked) > QuickTiming.clickAgainAfter,
           readHealth(image, words: [], mayVote: false).map(tileMayBeClicked) ?? false, tileInSight(image) {
            tap(tile, wait: 0, purpose: .modal)
            clicked = Date()
        }
        return false
    }) else { return nil }
    switch showing(opened) {
    case .stats(let key):
        let (capturedAt, name) = captureStamp()
        return (Screenshot(path: "\(outDir)/\(name).png", capturedAt: capturedAt, name: name, image: opened), key)
    case .waveInfo:
        return switchTo(stats: true)
    case .neither:
        return nil
    }
}

/// Sets the game's speed from the battle screen (the control is under the modal): the speed read
/// from its strip of `given` (or of a new picture), the clicks it takes sent together, and the
/// strip watched until it has stopped changing; then again from what it shows, three bursts at
/// the most. Goes the careful way (`setSpeed`, recognised looks and a click at a time) when the
/// step of a click is not known yet, when the strip cannot be read or trusted, or when the speed
/// asked for does not come.
@discardableResult
func setSpeedQuick(_ target: Double, from given: CGImage? = nil, bare: Bool = false) -> SpeedOutcome {
    let clock = TimedScope("quick: set the speed")
    defer { clock.end() }
    guard let window = findWindow(owner: options.app), let step = speedStep, step > 0, var image = given ?? picture(of: window) else {
        return carefulSpeed(target, "the speed's step is not known, or no picture")
    }
    // The strip is trusted only with the Tier / Wave tile in sight beside it: All Coins Bonuses,
    // whose rows are multipliers written as the speed is ("x1.25"), covers both. The careful way
    // closes such a pop-up first. (`bare`: the caller's picture was just found the bare battle
    // screen, by `closeModalQuick`: not read again.)
    guard (bare && given != nil) || tileInSight(image) else { return carefulSpeed(target, "the tile is not in sight beside the strip") }
    clickWindow = window
    for attempt in 0..<3 where !stopRequested {
        // The first burst goes by the speed the strip last read, where it read it, when that was
        // in the last half minute and the speed is what the tool set it to: the read after the
        // burst checks it, and a speed set by hand meanwhile costs one more burst. (A read of the
        // strip before every burst was a tenth of each change.)
        let known = attempt == 0 ? speedStripSeen.flatMap { $0.at.timeIntervalSinceNow > -30 && abs($0.value - (driver.speedSeen ?? -1)) < 0.001
                                                             && abs($0.value - target) >= 0.001 ? $0 : nil } : nil
        guard let shown = known.map({ (value: $0.value, x: $0.x, y: $0.y) }) ?? speedInStrip(image) else { return carefulSpeed(target, "the strip could not be read") }
        if known != nil { timings.add("quick: set the speed, by the strip last read", 0) }
        if abs(shown.value - target) < 0.001 { driver.speedSeen = target; return .reached }
        if attempt > 0 { timings.add("quick: set the speed, another burst", 0) }
        // The buttons sit either side of the number, a little under a tenth of the window away.
        let button = pointIn(window, fx: Double(shown.x) + (shown.value > target ? -0.075 : 0.075), fy: 1 - Double(shown.y))
        // To x0.0, two clicks more than it takes: the speed goes no lower, and a click the game
        // did not take no longer costs another burst (eight changes in eighteen took two, on the
        // run of 2026-12-05 21:33).
        let clicks = max(1, speedClicks(from: shown.value, to: target, step: step)) + (target == 0 ? 2 : 0)
        burst(button, count: clicks, quick: target == 0)
        // The strip changes as the clicks are taken: its pixels are watched until they have moved
        // from before the burst and stood still two frames, and then it is read once. (It was read
        // on every frame until two readings agreed: a request each, most of a second a change.)
        // The figure's own part of the strip: the strip runs across the battle, which never stands
        // still, and a wait on it read the figure part way through the clicks (a second burst on
        // eight changes in twenty-two, 2026-12-05 22:55). Still for three frames, longer than the
        // clicks are apart; and a figure short of the one asked for is believed on two reads.
        let figure = CGRect(x: Double(shown.x) - 0.07, y: Double(shown.y) - 0.022, width: 0.14, height: 0.044).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let before = regionSignature(image, region: figure)
        var moved = false, still = StillWatch(frames: 3, tolerance: 1.5), reached = false, lastRead: Double? = nil
        guard let settled = waitUntil("the speed after a burst", deadline: QuickTiming.speedDeadline, in: window, { picture in
            guard let now = regionSignature(picture, region: figure) else { return false }
            if !moved { moved = before.flatMap { now.distance(to: $0) }.map { $0 > 2 } ?? true }
            guard moved, still.saw(now), let read = speedInStrip(picture) else { return false }
            speedStripSeen = (read.value, read.x, read.y, Date())
            reached = abs(read.value - target) < 0.001
            defer { lastRead = read.value }
            return reached || (read.value != shown.value && read.value == lastRead)
        }) else { return carefulSpeed(target, "the strip did not change after a burst") }
        // That read says it: not read again.
        if reached { driver.speedSeen = target; return .reached }
        image = settled
    }
    if let shown = speedInStrip(image), abs(shown.value - target) < 0.001 { driver.speedSeen = target; return .reached }
    return carefulSpeed(target, "three bursts did not bring the strip to x\(target)")
}

/// Opens the upgrade panel when it is folded away (`panelFolded`), by its Attack icon, so that the
/// speed control, the tile and the bar stand where every reader looks for them. The icons do not
/// move when the panel folds. Gives whether the speed then reads in its strip. The icon is tapped
/// again only while the screen still shows the panel folded: a tap on the icon of the tab that is
/// open folds the panel.
@discardableResult
func unfoldUpgradePanel(_ window: GameWindow, why: String) -> Bool {
    let clock = TimedScope("quick: unfold the upgrade panel")
    defer { clock.end() }
    clickWindow = window
    let icon = pointIn(window, fx: upgradeTabAcross[.attack]!, fy: upgradeTabsDown)
    tap(icon, wait: 0, purpose: .panel)
    var clicked = Date(), taps = 1
    let opened = waitUntil("the upgrade panel unfolded", deadline: QuickTiming.modalDeadline, in: window) { image in
        if speedInStrip(image) != nil { return true }
        if Date().timeIntervalSince(clicked) > QuickTiming.clickAgainAfter, taps < 2, panelFolded(recogniseParts(image, [foldedBand])) {
            tap(icon, wait: 0, purpose: .panel)
            clicked = Date()
            taps += 1
        }
        return false
    } != nil
    recordEvent("panelUnfolded", ["why": why, "opened": opened, "taps": taps])
    say(opened ? paint("✓", .green) + " the upgrade panel was folded away: opened on ATTACK UPGRADES"
               : warning("The upgrade panel is folded away and did not open on its Attack icon (\(taps) taps)"))
    return opened
}

/// The speed the strip last read, where its figure stood, and when (`setSpeedQuick`).
nonisolated(unsafe) var speedStripSeen: (value: Double, x: CGFloat, y: CGFloat, at: Date)? = nil

private func carefulSpeed(_ target: Double, _ why: String) -> SpeedOutcome {
    timings.add("quick: set the speed, the careful way", 0)
    if environment["TOWER_DRIVE_DEBUG"] != nil { FileHandle.standardError.write("quick speed: \(why); the careful way\n".data(using: .utf8)!) }
    return setSpeed(target, must: false)
}

// MARK: - A pause for work, and back

/// What a pause for some work came to: how the pause went, the picture of the battle screen once
/// the modal was closed, and when the game was paused (for `pausedSeconds`).
struct PausedForWork {
    var pause: SpeedOutcome?
    var closed: CGImage?
    var since: AwakeClock
    var paused: Bool { pause?.isAt(0) ?? false }
}

/// Closes the modal, takes a gem in sight, and pauses the game: the start of every trip that
/// needs the game to stand still (a sweep, an upgrade visit, the perks).
func pauseForWork(_ what: String) -> PausedForWork {
    let closed = closeModalQuick()
    let gemsTaken = takeGemsInSight(picture: closed, during: what)
    let since = AwakeClock()
    guard !stopRequested else { return PausedForWork(pause: nil, closed: closed, since: since) }
    // After a gem was taken the picture is old: the speed is read from a new one.
    let pause = setSpeedQuick(0, from: gemsTaken ? nil : closed, bare: true)
    return PausedForWork(pause: pause, closed: closed, since: since)
}

/// The end of a trip paused for work: the modal closed if it is open, and the speed set again
/// whenever a pause was tried, confirmed or not (`AfterPause`). Gives the outcome, nil when the
/// speed was left alone; and the seconds the game stood still.
/// `toolsOwn`: the pause was the tool's (a visit, a card swap), not the player's, which says itself how it is left.
func resumeAfterWork(_ paused: PausedForWork, what: String, toolsOwn: Bool = true) -> (back: SpeedOutcome?, pausedSeconds: Double) {
    guard !stopRequested, AfterPause.step(pause: paused.pause) == .setSpeedAgain else {
        // A stop that came while the game stood paused for the tool: it is left as it is, which is paused, and that
        // is said. (Not said until 2026-12-27: a capture stopped during a visit to the upgrades, which the game stands
        // still for a tenth of a battle or more, left the battle at x0.0 with nothing to tell the player why.)
        if toolsOwn, stopRequested, AfterPause.step(pause: paused.pause) == .setSpeedAgain {
            print(timePrefix(stamp()) + warning("Stopped while the game was paused \(what): the game is left paused, at x0.0. Set its speed in the game, or start a capture, which sets it."))
        }
        return (nil, paused.since.seconds())
    }
    let closed = closeModalQuick()
    let asked = speedToSet()
    let back = setSpeedQuick(asked, from: closed, bare: true)
    noteSpeedOffered(back, asked: asked)
    let seconds = paused.since.seconds()
    if let text = AfterPause.warning(for: back, after: what) { print(timePrefix(stamp()) + warning(text)) }
    return (back, seconds)
}

/// Back on STATS with Total Enemies in view, after a trip: the modal opened by its tile, and the
/// picture sent to be read when it shows the wave the driver is on; the careful way
/// (`showStats`) when that does not bring it up or the list is not on Total Enemies.
@discardableResult
func backToStats() -> Bool {
    let clock = TimedScope("quick: back to STATS")
    defer { clock.end() }
    if let (shot, key) = openModalQuick() {
        if key == lastPanelKey { sendStats(shot) }
        // The list may have been left elsewhere: the reader says so, and the loop finds it again.
        return true
    }
    timings.add("quick: back to STATS, the careful way", 0)
    return showStats() != nil
}

// MARK: - Gems, from a picture

/// --gems: a gem in sight in a picture of the battle screen is taken (`takeGemsInSight`). The
/// cheap checks come first, the floating gem by its pixels and the ad gem's CLAIM in its strip;
/// a whole look is made only when one of them shows. True when a look was made for a gem.
@discardableResult
func takeGemsInSight(picture image: CGImage?, during: String) -> Bool {
    guard options.gems, !stopRequested, recogniser.failure == nil, let image = image else { return false }
    // A sighting at home is answered by this look, whatever it finds (`GemWatch.takeSighting`).
    _ = driver.gems.takeSighting()
    let floating = floatingGemShown(in: [image], atLeast: 1)
    let ad = driver.gems.claimsToday(Date()) < driver.gems.rules.adClaimsPerDay && claimInStrip(recognise(image, region: claimStrip))
    guard floating || ad else { return false }
    takeGemsInSight(look(), during: during)
    return true
}

// MARK: - Scrolling by the wheel

/// One turn of the scroll wheel over `point` (screen points), `pixels` by the pixel (down is
/// positive: the list's later rows come up), handed to the game's process the way a background
/// click is. A list scrolled by the wheel moves by what it is told and does not coast on, where a
/// drag leaves it its speed (a uGUI ScrollRect keeps about e^(−10·hold) of it: 8% after the 0.25 s
/// hold a drag makes). Whether the game takes the wheel at all is what `--scroll-probe` finds out.
func scrollWheel(at point: CGPoint, pixels: Int) {
    recordTap("scroll", at: point, purpose: .list, count: pixels)
    guard sendsToGame, let window = clickWindow,
          let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-pixels), wheel2: 0, wheel3: 0) else { return }
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    if clickMode == .background {
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        setWindowLocation?(event, CGPoint(x: point.x - window.bounds.minX, y: point.y - window.bounds.minY))
        event.location = point
        event.postToPid(window.pid)
    } else {
        event.location = point
        event.post(tap: .cghidEventTap)
    }
    // The list moves under what the reader keeps of where its rows are.
    listMoves.add(1, ordering: .relaxed)
    camera.clicked()
}

/// --scroll-probe: whether the game's STATS list takes the scroll wheel. With the modal open on
/// STATS, the wheel is turned over the list, a little at a time, and the list's rows are read
/// before and after: how far it went, and whether it went on moving afterwards. Then it is turned
/// back. Says what it found, and changes nothing else.
func probeScrolling() {
    guard AXIsProcessTrusted() else { fail("--scroll-probe needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    guard let first = look(), first.modalOpen, !first.onWaveInfo, let title = first.title else {
        fail("--scroll-probe needs the Tier / Wave modal open on its STATS tab. Open it and run the probe again.")
    }
    clickWindow = first.window
    let window = first.window
    let over = pointIn(window, fx: 0.5, fy: 1 - Double(title.box.midY) + 0.35)
    let listRegion = CGRect(x: 0.15, y: 0.1, width: 0.7, height: max(0.1, Double(title.box.minY) - 0.2))
    func turn(_ pixels: Int, _ times: Int) {
        for _ in 0..<times {
            scrollWheel(at: over, pixels: pixels)
            Thread.sleep(forTimeInterval: 0.016)
        }
    }
    print("Turning the wheel over the STATS list: 10 turns of 30 pixels down, then the same up.")
    let began = Date()
    turn(30, 10)
    let stillAt = waitUntilStill("the list after the wheel", region: listRegion, frames: 3, deadline: 1.5, in: window)
    let settled = Date().timeIntervalSince(began)
    guard let after = look() else { fail("could not capture the game window") }
    let went = listShift(from: first.words, to: after.words)
    if let went = went, abs(went) > 0.005 {
        print(String(format: "The list moved %.3f of the window's height for 300 pixels of wheel, and was still %.2f s after the first turn%@.",
                     went, settled, stillAt == nil ? " (it did not come to rest within the wait)" : ""))
        print("The wheel scrolls the list: lists can be moved by it, with no fling and no hold.")
    } else {
        print("The list did not move: the game does not take the scroll wheel here. Lists are dragged.")
        print("(The game's Settings window on the Mac has a Touch Alternatives tab whose \"Scroll Drag\" turns the wheel into a drag; it is the player's to change.)")
    }
    turn(-30, 10)
    _ = waitUntilStill("the list back", region: listRegion, frames: 3, deadline: 1.5, in: window)
    recordEvent("scrollProbe", ["moved": went ?? 0, "settledSeconds": (settled * 100).rounded() / 100])
}
