// Working the game for --stats: looking, clicking, the set-up, and the two probes.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

// MARK: - Driving the game for --stats
//
// The modal's second tab, STATS, has a "Total Enemies" section: a running count of every enemy
// type. Reading it each wave gives what the battle record only gives once, when the run ends. To
// do that the script has to work the game itself: open the modal, change tabs, scroll, set the
// game's speed. Every click is aimed at something just found on a fresh screenshot, and what the
// screen shows afterwards is checked before going on.

/// One look at the game: the window, a screenshot of it, and the words on it.
struct Look {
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
    var tile: Word? { modalOpen ? nil : word(#"^Wave\s*\d+$"#) }
    /// The game's speed, written "x5.0" between its minus and plus buttons.
    var speed: (value: Double, word: Word)? {
        for candidate in words {
            let text = candidate.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "O", with: "0")
            if let m = firstMatch(#"^[x×]\s?(\d+(?:\.\d+)?)$"#, in: text), let value = Double(m[1]),
               candidate.box.midY > 0.3, candidate.box.midY < 0.75 { return (value, candidate) }
        }
        return nil
    }
    /// A row of the Total Enemies section, by its label.
    func statRow(_ name: String) -> Word? {
        // The section's heading says "Total Enemies" too; the row is the one further left.
        words.filter { $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }.min { $0.box.minX < $1.box.minX }
    }
}

var lookPath: String { "\(outDir)/look.png" }
func look() -> Look? {
    guard let window = findWindow(owner: options.app), capture(window, to: lookPath), let image = loadImage(lookPath) else { return nil }
    clickWindow = window
    return Look(window: window, image: image, words: recognise(image))
}

// Ways to stop that do not need the terminal. Ctrl-C needs the terminal in front, and when the
// script is clicking with the real mouse (--foreground-clicks) the user cannot get there.

var escapeHeldSince: Date? = nil
/// Looks for a request to stop: Escape held for a second, whichever app is in front; or, when the
/// script is using the real mouse, the pointer pushed into the top-left corner of the screen.
func pollStop() {
    if CGEventSource.keyState(.combinedSessionState, key: 53) {
        if escapeHeldSince == nil { escapeHeldSince = Date() }
        if Date().timeIntervalSince(escapeHeldSince!) >= 1, !stopRequested {
            print(warning("Escape held: stopping."))
            requestStop()
        }
    } else {
        escapeHeldSince = nil
    }
    if clickMode == .screen, !stopRequested, let pointer = CGEvent(source: nil)?.location, pointer.x < 3, pointer.y < 3 {
        print(warning("pointer in the top-left corner: stopping."))
        requestStop()
    }
}

/// Waits, watching for a request to stop.
func pause(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        pollStop()
        Thread.sleep(forTimeInterval: 0.05)
    } while Date() < end && !stopRequested
}

/// Where the script last left the real pointer, when it is the one moving it.
var pointerLeftAt: CGPoint? = nil
/// With the real mouse: if the user has moved the pointer since the script's last click, they want
/// the machine. Clicking is held off until the pointer has been still for three seconds, which is
/// time enough to reach the terminal or to push the pointer into the corner.
func yieldToUser() {
    guard clickMode == .screen, let left = pointerLeftAt, var now = CGEvent(source: nil)?.location, hypot(now.x - left.x, now.y - left.y) > 4 else { return }
    say(warning("the mouse was moved: holding off clicking until it has been still for three seconds."))
    var stillSince = Date()
    while !stopRequested, Date().timeIntervalSince(stillSince) < 3 {
        pause(0.1)
        guard let pointer = CGEvent(source: nil)?.location else { break }
        if hypot(pointer.x - now.x, pointer.y - now.y) > 2 { now = pointer; stillSince = Date() }
    }
}

func tap(_ point: CGPoint, wait: Double = 0.4) {
    yieldToUser()
    guard !stopRequested else { return }
    click(at: point)
    if clickMode == .screen { pointerLeftAt = point }
    pause(wait)
}

/// A slow drag, as a finger would scroll a list: press, move in steps, hold so it does not fling, lift.
func drag(from start: CGPoint, to end: CGPoint) {
    yieldToUser()
    guard !stopRequested else { return }
    defer { if clickMode == .screen { pointerLeftAt = end } }
    let window = clickMode == .background ? clickWindow : nil
    func post(_ type: CGEventType, _ point: CGPoint) {
        guard let window = window else { screenMouse(type, at: point); return }
        backgroundMouse(type == .leftMouseDown ? .leftMouseDown : (type == .leftMouseUp ? .leftMouseUp : .leftMouseDragged), at: point, window)
    }
    if let window = window { backgroundBegin(window, at: start) }
    post(.leftMouseDown, start)
    Thread.sleep(forTimeInterval: 0.08)
    let steps = 14
    for step in 1...steps {
        let t = CGFloat(step) / CGFloat(steps)
        post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        Thread.sleep(forTimeInterval: 0.03)
    }
    Thread.sleep(forTimeInterval: 0.25)
    post(.leftMouseUp, end)
    if let window = window { backgroundNotice(active: false, window) }
    Thread.sleep(forTimeInterval: 0.5)
}

/// Stops from inside a step: writes what is held, prints the totals, and leaves.
func stopNow() -> Never {
    beginClosing()
    print("")
    // Everything screenshotted is read and written before the totals are said.
    pipeline.drain()
    try? FileManager.default.removeItem(atPath: lookPath)
    sayClosingSummary()
    endProgram(0)
}

func say(_ text: String) {
    print("  " + text)
    fflush(stdout)
}

/// Looks, and while the screen is not yet as it should be, acts and looks again.
///
/// During the set-up a step that cannot be done ends the run: nothing has been recorded yet and
/// the message says what to check. Once the capture is running it does not: the step gives nil,
/// and the loop waits for the game to come back (see `findTheWayBack`).
var settingUp = false
func giveUp(_ message: String) -> Look? {
    if settingUp { fail(message) }
    return nil
}

@discardableResult
func bring(_ what: String, tries: Int = 8, until done: (Look) -> Bool, by act: (Look) -> Bool) -> Look? {
    for _ in 0..<tries {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if done(seen) { return seen }
        if !act(seen) { Thread.sleep(forTimeInterval: 0.5) }
    }
    return giveUp("--stats could not \(what). The game is left as it is. Check that its window is visible and nothing covers it.")
}

/// Clicks the minus or plus button until the speed reads `target`. The modal must be closed: it
/// covers the speed control.
/// How much one click on "+" or "-" changes the speed, once a click has shown it.
var speedStep: Double? = nil

func setSpeed(_ target: Double) {
    var stuck = 0, last: Double? = nil
    for _ in 0..<40 {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look(), let speed = seen.speed else { Thread.sleep(forTimeInterval: 0.5); stuck += 1; if stuck > 6 { break }; continue }
        if abs(speed.value - target) < 0.001 { say(paint("✓", .green) + " game speed x\(speed.value)"); return }
        if let before = last, before != speed.value, speedStep == nil { speedStep = abs(speed.value - before) }
        stuck = speed.value == last ? stuck + 1 : 0
        if stuck > 3 {
            say(warning("the game speed stays at x\(speed.value); x\(target) is not on offer. Carrying on at x\(speed.value)."))
            return
        }
        last = speed.value
        // The buttons sit either side of the number, a little under a tenth of the window away.
        let button = seen.point(speed.word, right: speed.value > target ? -0.075 : 0.075)
        if let step = speedStep, step > 0 {
            // The size of a step is known: send the rest of the clicks together, then look once.
            burst(button, count: min(40, Int((abs(target - speed.value) / step).rounded())))
            pause(0.25)
        } else {
            tap(button, wait: 0.3)
        }
    }
    fail("--stats could not read the game's speed (the \"x5.0\" between the minus and plus buttons). Is the modal closed and the battle screen showing?")
}

@discardableResult
func openModal() -> Look? {
    bring("open the Wave Info modal by clicking the Tier / Wave tile", until: { $0.modalOpen }) { seen in
        guard let tile = seen.tile else { return false }
        tap(seen.point(tile))
        return true
    }
}

func closeModal() {
    bring("close the modal", until: { !$0.modalOpen }) { seen in
        guard let title = seen.title else { return false }
        // The X is a third of the window to the right of the title's middle and sits a little
        // higher than the title's own middle line.
        tap(seen.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012))
        return true
    }
}

func showWaveInfo() {
    bring("switch to the WAVE INFO tab", until: { $0.onWaveInfo }) { seen in
        guard let tab = seen.tab(stats: false) else { return false }
        tap(tab)
        return true
    }
}

/// Whether the whole Total Enemies section is on screen.
func statsInView(_ seen: Look) -> Bool {
    seen.modalOpen && !seen.onWaveInfo && seen.statRow("Total Enemies") != nil && seen.statRow("Summoned Enemies") != nil
}

/// Switches to STATS and scrolls its list until the whole Total Enemies section shows.
func showStats() -> Look? {
    var same = 0, before = ""
    for _ in 0..<45 {
        pollStop()
        guard !stopRequested else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if !seen.modalOpen {
            guard openModal() != nil else { return nil }
            continue
        }
        if seen.onWaveInfo {
            if let tab = seen.tab(stats: true) { tap(tab) }
            continue
        }
        if statsInView(seen) { return seen }
        guard let title = seen.title else { continue }
        // Drag inside the list, well below the tabs. Up moves on through the list; if the section's
        // end is showing but not its start, the list has gone too far and is dragged back a little.
        let x = seen.window.bounds.midX
        let top = seen.window.bounds.minY + seen.window.bounds.height * (1 - title.box.midY + 0.16)
        let bottom = seen.window.bounds.minY + seen.window.bounds.height * 0.86
        let tooFar = seen.statRow("Summoned Enemies") != nil && seen.statRow("Total Enemies") == nil
        if tooFar { drag(from: CGPoint(x: x, y: top), to: CGPoint(x: x, y: top + (bottom - top) * 0.4)) }
        else if let heading = seen.statRow("Total Enemies") {
            // The section starts here: bring its first row up to the top of the list.
            let row = seen.window.bounds.minY + seen.window.bounds.height * (1 - heading.box.midY)
            drag(from: CGPoint(x: x, y: row), to: CGPoint(x: x, y: max(top, row - (row - top) * 0.9)))
        } else { drag(from: CGPoint(x: x, y: bottom), to: CGPoint(x: x, y: top)) }
        let now = seen.words.map { $0.text }.joined(separator: "|")
        same = now == before ? same + 1 : 0
        before = now
        if same >= 3 { break }
    }
    return giveUp("--stats could not find the Total Enemies section on the STATS tab. Scroll to it by hand and start again with --no-setup.")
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
    guard let cropped = image.cropping(to: pixels),
          let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, cropped, nil)
    CGImageDestinationFinalize(destination)
}

/// The visit to STATS the driver is on, counted from the set-up's (0), and what the WAVE INFO
/// title showed when it was made.
var currentTrip = 0
var lastPanelKey: String? = nil

/// What the WAVE INFO tab's title shows, without reading the panel; nil when the table is not
/// showing. The driver compares it from one look to the next to see a new wave begin.
///
/// The panel is found by its pixels and the title spelled from the stored drawings, which takes a
/// few hundredths of a second. A title with a drawing not yet known is told apart by its shapes.
/// Where the layout cannot be found by pixels at all (a window size the cut does not fit), the
/// recogniser is asked.
func panelKey(_ image: CGImage) -> String? {
    if let pixels = Pixels(image), let glyphs = panelGlyphs(pixels) {
        if matcherAvailable {
            // The Wave Info lane adds to the templates as it learns.
            learningLock.lock()
            defer { learningLock.unlock() }
            let title = spell(pixels, glyphs.title, with: glyphTemplates().title, white: true)
            if title.sure { return title.text }
        }
        var hasher = Hasher()
        for piece in glyphs.title.pieces { hasher.combine(GlyphShape(pixels, piece, in: glyphs.title, white: true)) }
        return "#\(hasher.finalize())"
    }
    let words = recognise(image)
    guard words.contains(where: { firstMatch(#"^Chance\b"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }),
          let title = words.first(where: { firstMatch(titlePattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) else { return nil }
    return title.text.filter { !$0.isWhitespace }
}

/// The modal's title, "Tier 1 - Wave 50", as the recogniser returns it.
let titlePattern = #"^Tier\s*\d+\s*[-–—]\s*Wave\s*\d+$"#

/// Goes to STATS, takes two screenshots of Total Enemies for the STATS lane, and comes straight
/// back. Nothing is read here: a reading that will not come out costs the game no time.
func statsVisit(trip: Int, last: Bool) {
    let left = Date()
    pipeline.visitBegins(trip)
    defer { pipeline.visitEnds(trip, seconds: Date().timeIntervalSince(left)) }
    guard let seen = showStats() else {
        pipeline.finishTrip(trip)
        return
    }
    let (capturedAt, shot) = captureStamp()
    let first = "\(outDir)/\(shot)-stats.png"
    try? FileManager.default.copyItem(atPath: lookPath, toPath: first)
    var paths = [first]
    // A second one a moment later: the counts have moved on, so a digit that would not read in
    // the first is likely a different digit, or sits differently, in the second.
    pause(0.15)
    let second = "\(outDir)/\(shot)-stats-b.png"
    if !stopRequested, capture(seen.window, to: second) { paths.append(second) }
    pipeline.read(StatsJob(paths: paths, capturedAt: capturedAt, name: "\(shot)-stats.png", trip: trip, crop: modalBox(seen), last: last))
    showWaveInfo()
}

/// The user's set-up: pause, open the modal, find Total Enemies on STATS, close, set the speed,
/// open again on WAVE INFO.
func setUpForStats() {
    settingUp = true
    defer { settingUp = false }
    print(paint("Setting the game up…", .dim))
    fflush(stdout)
    if pausedAfter != nil { say(paint("✓", .green) + " pause sent as soon as the battle was seen") }
    if let seen = look(), seen.modalOpen { closeModal() }
    setSpeed(0)
    let opened = openModal()
    say(paint("✓", .green) + " modal open")
    // Say which wave the game was caught at, so a late start shows here and not later in the data.
    if let title = opened?.title, let m = firstMatch(#"Wave\s*(\d+)"#, in: title.text), let wave = Int(m[1]) {
        say(wave <= 1 ? paint("✓", .green) + " paused at wave \(wave)"
            : warning("paused at wave \(wave): waves 1 to \(wave - 1) of this battle were over before the script could pause it."))
    }
    // While the game is still paused, both tabs are screenshotted for the wave it is paused at.
    // Once it runs again that wave is nearly over before the first look, and its count would be
    // the next wave's.
    statsVisit(trip: 0, last: true)
    say(paint("✓", .green) + " STATS scrolled to Total Enemies, and read for this wave")
    if let window = findWindow(owner: options.app) {
        let (capturedAt, shot) = captureStamp()
        let path = "\(outDir)/\(shot).png"
        if capture(window, to: path), let image = loadImage(path), let key = panelKey(image) {
            lastPanelKey = key
            pipeline.read(WaveJob(path: path, capturedAt: capturedAt, trip: 0))
        } else {
            try? FileManager.default.removeItem(atPath: path)
            pipeline.finishTrip(0)
        }
    }
    closeModal()
    setSpeed(options.gameSpeed)
    openModal()
    showWaveInfo()
    say(paint("✓", .green) + " modal open on WAVE INFO")
    print("")
}

/// When the game last showed something the driver knows: the modal, the tile that opens it, or
/// the speed control. Nil while it does.
var nothingKnownSince: Date? = nil

/// The WAVE INFO table is not showing. Looks once and takes one step back towards it, clicking
/// only at something just found: the WAVE INFO tab if the modal is open, the Tier / Wave tile if
/// it is closed. If neither is there (a pop-up, a covered window) it clicks nothing and waits.
///
/// Returns true when the battle has ended: for a full minute the screen has shown no modal, no
/// tile and no speed control. That screenshot is kept as battle-ended.png.
func findTheWayBack() -> Bool {
    guard let seen = look() else { return false }
    if seen.modalOpen {
        nothingKnownSince = nil
        if !seen.onWaveInfo, let tab = seen.tab(stats: false) { tap(tab) }
    } else if let tile = seen.tile {
        nothingKnownSince = nil
        tap(seen.point(tile))
    } else if seen.speed != nil {
        nothingKnownSince = nil
    } else {
        let since = nothingKnownSince ?? Date()
        nothingKnownSince = since
        if Date().timeIntervalSince(since) >= 60 {
            try? FileManager.default.removeItem(atPath: "\(outDir)/battle-ended.png")
            try? FileManager.default.copyItem(atPath: lookPath, toPath: "\(outDir)/battle-ended.png")
            return true
        }
    }
    return false
}

/// --stats-probe: says what it can find on the screen as it is, and clicks nothing.
func probeForStats() {
    guard let seen = look() else { fail("could not capture the game window") }
    func place(_ word: Word?) -> String {
        guard let word = word else { return paint("not found", .yellow) }
        return String(format: "\"%@\" at %.3f, %.3f of the window", word.text, word.box.midX, 1 - word.box.midY)
    }
    print("modal open:      \(seen.modalOpen)" + (seen.modalOpen ? "  (on \(seen.onWaveInfo ? "WAVE INFO" : "STATS"))" : ""))
    print("title:           " + place(seen.title))
    print("WAVE INFO tab:   " + place(seen.word(#"^WAVE\s*INFO$"#)))
    print("STATS tab:       " + place(seen.word(#"^[S5]TAT[S5]$"#)))
    print("Tier/Wave tile:  " + place(seen.tile))
    print("game speed:      " + (seen.speed.map { "x\($0.value)  " + place($0.word) } ?? paint("not found", .yellow)))
    print("Total Enemies section in view: \(statsInView(seen))")
    if seen.modalOpen, !seen.onWaveInfo { print(describe(readStats(seen.image))) }
    print("accessibility permission (needed to click): \(AXIsProcessTrusted())")
    try? FileManager.default.removeItem(atPath: lookPath)
}

/// --click-probe: checks that background clicks work here. With the game not in front it opens
/// the modal, changes tab, drags the STATS list and closes the modal, and says which of those the
/// game acted on, and whether the cursor or the front app moved. It never sends a real click to
/// the screen, which with the game behind other windows would land on whatever is in front.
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
        tap(seen.point(tile), wait: 0.7)
        opened = look()?.modalOpen ?? false
    }
    if var seen = look(), seen.modalOpen {
        let wasOnWaveInfo = seen.onWaveInfo
        if let tab = seen.tab(stats: wasOnWaveInfo) { tap(tab, wait: 0.7) }
        tabs = look().map { $0.modalOpen && $0.onWaveInfo != wasOnWaveInfo } ?? false
        if let now = look(), now.onWaveInfo, let tab = now.tab(stats: true) { tap(tab, wait: 0.7) }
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
        if let now = look(), let title = now.title {
            tap(now.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012), wait: 0.7)
            closed = !(look()?.modalOpen ?? true)
        }
    }
    let moved = hypot(cursor().x - before.x, cursor().y - before.y) > 2
    print("open the modal: \(yes(opened))   change tab: \(yes(tabs))   drag the list: \(yes(dragged))   close the modal: \(yes(closed))")
    print("cursor moved meanwhile: \(moved)   front app: \(frontBefore) → \(front())")
    try? FileManager.default.removeItem(atPath: lookPath)
}
