// tower-panel-capture
//
// Screenshots the game's window on a timer, reads the Wave Info panel out of each screenshot with
// the system text recogniser, and writes what it read to a CSV and a JSONL file. It keeps the
// screenshots that matter (the ones either side of any change) and deletes the rest.
//
// It is a Swift package (Package.swift, two folders up). Run it through the wrapper beside that
// file, which builds it when the sources have changed and keeps the Mac awake:
//
//   ./capture --every-wave --reader auto
//   ./capture --stats --reader auto --save-all
//
// The first build fetches and compiles SwiftTUI and SwiftTUICharts, which takes a few minutes.
//
// In a terminal a capture shows a live dashboard (Dashboard.swift): the wave being read, the
// enemy totals, graphs of what has been collected, and what has changed. Keys: 1 to 6 or the
// left and right arrows choose the graph; l switches the log panel between everything, only the
// lines about votes and glyph training, and off; the up and down arrows (and Page Up, Page Down,
// Home, End) scroll it; q or Ctrl-C stops (the look in hand is finished first; press again to
// leave at once). Everything said during the run is also written to capture.log in the run's
// folder.
//
// Options:
//   --plain                The scrolling log instead of the dashboard: one coloured line a wave.
//                          Used by itself when the output is not a terminal.
//   --replay <dir>         Show a finished run's folder in the dashboard, played through quickly.
//                          Captures nothing and writes nothing. With --plain it prints the run as
//                          the log would have; with --render 120x34 it draws each graph's
//                          dashboard once, as text, at that size.
//   --every-wave           Record one reading for every wave. Looks at the game every 2 seconds
//                          (change with --interval) and writes a row the first time each wave
//                          reads completely. A wave the Wave Skip card skips is never shown by
//                          the game, so it cannot be recorded.
//   --interval <seconds>   Time between captures (default 45, or 2 with --every-wave).
//   --out <dir>            Where to write (default ./out/<start time>).
//   --app <name>           Window owner to capture (default "The Tower").
//   --keep-every <n>       Also keep every nth screenshot as an audit sample (default 20, 0 = off).
//   --keep-all             Keep the screenshot of every reading written, whole and as captured.
//   --save-all             The same, with each screenshot cut down to the Wave Info panel so it
//                          takes about half the space (roughly 0.7 MB a reading). With
//                          --every-wave that is one screenshot for every wave, and --reread can
//                          read any of them again later.
//   --hours <n>            Stop after this many hours (default: run until Ctrl-C).
//   --once                 One capture, then exit.
//   --ocr-file <image>     Read one existing image, print what was parsed, and exit. No capture.
//   --reread <dir>         Read every .png in a folder of earlier captures again and write
//                          reread.csv and reread.jsonl beside them. No capture.
//   --reader vote|match|auto
//                          How the panel is read. "vote" (the default) asks the system text
//                          recogniser several ways and votes. "match" compares each glyph with
//                          stored pictures of the game's own characters (glyph-templates.json);
//                          it is much faster in a compiled build but only fits the window size
//                          the pictures were cut at. "auto" matches first and falls back to the
//                          vote for any screenshot the matcher cannot read completely.
//   --no-learning          Under --reader auto the matcher keeps any drawing it was unsure of once the
//                          vote has given it the same character at two different waves, and writes
//                          it to glyph-templates.learned.json for later runs. This turns that off.
//   --build-templates <dir>  Build glyph-templates.json from a folder of screenshots and the
//                          reread.jsonl (or readings.jsonl) that says what each one shows.
//   --build-stats-templates <dir>
//                          Rebuild only the STATS set of glyph-templates.json, from a folder of
//                          STATS screenshots and its stats.csv. The Wave Info sets are kept.
//   --no-cross-checks      Do not require cells the panel repeats to agree with each other. Use on
//                          a tier or account where an enemy-specific lab or battle condition makes
//                          them differ, or every reading will be marked incomplete.
//   --no-sequence-checks   Do not require the wave and the two skip counters to follow on from the
//                          reading before. Use where a counter can fall (the Skip Decay battle
//                          condition).
//   --stats                Also record the STATS tab's Total Enemies each wave (a running count of
//                          every enemy type). The script works the game itself: it pauses it,
//                          opens the modal, scrolls STATS to Total Enemies, sets the game speed,
//                          then switches between the two tabs every wave. Implies --every-wave.
//                          Its clicks go to the game in the background: the mouse is left alone
//                          and the game window can sit behind other windows (not minimised).
//                          Counts go to stats.csv and into each wave's row of readings.jsonl.
//                          Stop it with Ctrl-C, or by holding Escape for a second in any app.
//   --foreground-clicks    With --stats: click with the real mouse instead, for a system where
//                          background clicks do not work. The game window must then be in front
//                          and uncovered. Stop by holding Escape for a second or by pushing the
//                          pointer into the top-left corner of the screen; moving the mouse makes
//                          the script hold off until it has been still for three seconds.
//   --click-probe          Check that background clicks work here: opens the modal, changes tab,
//                          drags the STATS list and closes the modal, and reports each.
//                          Launch it before starting a battle and it waits for the battle and
//                          pauses it the moment it appears, so wave 1 is recorded; launched during
//                          a battle, it pauses that battle within about two seconds.
//   --speed <n>            The game speed --stats sets after its set-up (default 5.0). Lower it if
//                          a wave ends before both tabs have been read.
//   --no-setup             With --stats: skip the set-up and start switching tabs at once. The
//                          modal must be open and STATS already scrolled to Total Enemies.
//   --stats-probe          Print what --stats can find on the screen as it is. Clicks nothing.
//   --where                Print the mouse position as window fractions once a second, to find
//                          the two points --reopen needs. No capture.
//   --reopen cx,cy,ox,oy   Before each capture, click the panel's close button at (cx,cy) and
//                          then whatever opens the panel at (ox,oy). Fractions of the window,
//                          from --where. OFF unless given: it sends real mouse clicks to the game.
//
// The Wave Info panel has to be open for a capture to be useful. If the panel does not update
// by itself while open, the CSV's `stale` column will read `yes` (panel wave far behind the wave
// in the header bar) and you need --reopen.
//
// Permissions (System Settings > Privacy & Security), for the app you run this from:
//   Screen & System Audio Recording — always.
//   Accessibility — only for --reopen and --stats.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

/// Whether a reading must also pass the cross-checks between cells. Off with --no-cross-checks.
var crossChecksEnabled = true

/// Whether the wave and the skip counters are held to the reading before. Off with
/// --no-sequence-checks.
var sequenceChecksEnabled = true

/// Which reader reads the panel: "vote", "match", or "auto" (match, then vote). Set with --reader.
var readerKind = "vote"

/// Measurement switches, read from the environment, for scoring the recogniser against screenshots
/// whose values are known. TOWER_OCR_RAW=1 stops after the vote: no second looks, no cross-check
/// repairs, no sequence check. TOWER_OCR_READS=n lets at most n preparations vote (1, 3 or 5).
/// TOWER_CROP_TO=<path>, with --ocr-file, also writes the screenshot as --save-all would keep it.
let environment = ProcessInfo.processInfo.environment
let repairsEnabled = environment["TOWER_OCR_RAW"] == nil
let maxReads = max(1, Int(environment["TOWER_OCR_READS"] ?? "") ?? 5)

// MARK: - Arguments

struct Options {
    var interval: Double = 45
    var outDir: String? = nil
    var app = "The Tower"
    var keepEvery = 20
    var keepAll = false
    var cropKept = false
    var buildTemplates: String? = nil
    var buildStatsTemplates: String? = nil
    var hours: Double? = nil
    var once = false
    var ocrFile: String? = nil
    var whereMode = false
    var reopen: [Double]? = nil
    var reread: String? = nil
    var everyWave = false
    var intervalGiven = false
    var stats = false
    var statsProbe = false
    var clickProbe = false
    var foregroundClicks = false
    var noSetup = false
    var gameSpeed = 5.0
    var plain = false
    var replay: String? = nil
    var render: (width: Int, height: Int)? = nil
}

func fail(_ message: String) -> Never {
    reportFailure(message)
    endProgram(1)
}

// Colour for the terminal log. Only when the output is a terminal: piped or redirected output, a
// terminal that says it is dumb, and a NO_COLOR environment all get plain text.
let useColor = isatty(STDOUT_FILENO) != 0
    && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    && ProcessInfo.processInfo.environment["TERM"] != "dumb"
enum Ink: String {
    case bold = "1", dim = "2", red = "31", green = "32", yellow = "33", magenta = "35", cyan = "36"
}
func paint(_ text: String, _ inks: Ink...) -> String {
    guard useColor, !inks.isEmpty else { return text }
    return "\u{1B}[" + inks.map { $0.rawValue }.joined(separator: ";") + "m" + text + "\u{1B}[0m"
}
func padLeft(_ text: String, _ width: Int) -> String {
    String(repeating: " ", count: max(0, width - text.count)) + text
}
/// "2026-11-28T07-03-42" → "07:03:42", and "…T07-03-42-754" → "07:03:42.754". The date is already
/// in the folder name.
func clock(_ capturedAt: String) -> String {
    guard let time = capturedAt.split(separator: "T").last, capturedAt.contains("T") else { return capturedAt }
    // A reread takes the time from the file name, which also carries milliseconds.
    let parts = time.split(separator: "-").map(String.init)
    return parts.prefix(3).joined(separator: ":") + (parts.count > 3 ? "." + parts[3] : "")
}
/// A log line's leading time, dimmed.
func timePrefix(_ capturedAt: String) -> String { paint(clock(capturedAt), .dim) + "  " }
func warning(_ text: String) -> String { paint("! " + text, .yellow) }

func parseOptions() -> Options {
    var options = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    func value(_ flag: String) -> String {
        guard !args.isEmpty else { fail("\(flag) needs a value") }
        return args.removeFirst()
    }
    while !args.isEmpty {
        let flag = args.removeFirst()
        switch flag {
        case "--interval":
            guard let v = Double(value(flag)), v >= 0.5 else { fail("--interval needs a number of seconds, 0.5 or more") }
            options.interval = v
            options.intervalGiven = true
        case "--out": options.outDir = value(flag)
        case "--app": options.app = value(flag)
        case "--keep-every":
            guard let v = Int(value(flag)), v >= 0 else { fail("--keep-every needs a whole number") }
            options.keepEvery = v
        case "--keep-all": options.keepAll = true
        case "--save-all":
            options.keepAll = true
            options.cropKept = true
        case "--every-wave": options.everyWave = true
        case "--no-cross-checks": crossChecksEnabled = false
        case "--no-sequence-checks": sequenceChecksEnabled = false
        case "--reader":
            readerKind = value(flag)
            guard ["vote", "match", "auto"].contains(readerKind) else { fail("--reader is vote, match or auto") }
        case "--build-templates": options.buildTemplates = value(flag)
        case "--build-stats-templates": options.buildStatsTemplates = value(flag)
        case "--no-learning": learningEnabled = false
        case "--hours":
            guard let v = Double(value(flag)), v > 0 else { fail("--hours needs a positive number") }
            options.hours = v
        case "--once": options.once = true
        case "--plain": options.plain = true
        case "--replay": options.replay = value(flag)
        case "--render":
            let parts = value(flag).lowercased().split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts[0] >= 60, parts[1] >= 20 else { fail("--render needs a size such as 120x34 (60x20 or more)") }
            options.render = (parts[0], parts[1])
        case "--ocr-file": options.ocrFile = value(flag)
        case "--where": options.whereMode = true
        case "--reread": options.reread = value(flag)
        case "--stats":
            options.stats = true
            options.everyWave = true
        case "--stats-probe": options.statsProbe = true
        case "--click-probe": options.clickProbe = true
        case "--foreground-clicks": options.foregroundClicks = true
        case "--no-setup": options.noSetup = true
        case "--speed":
            guard let v = Double(value(flag)), v > 0 else { fail("--speed needs a game speed above 0, such as 5.0") }
            options.gameSpeed = v
        case "--reopen":
            let parts = value(flag).split(separator: ",").compactMap { Double($0) }
            guard parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 1 }) else {
                fail("--reopen needs four fractions between 0 and 1: closeX,closeY,openX,openY")
            }
            options.reopen = parts
        default: fail("unknown option: \(flag)")
        }
    }
    // Looking every two seconds catches every wave at the game's fastest speed.
    if options.everyWave, !options.intervalGiven { options.interval = 2 }
    return options
}

// MARK: - Finding and capturing the window

struct GameWindow {
    let id: CGWindowID
    let bounds: CGRect
    let pid: pid_t
}

func findWindow(owner: String) -> GameWindow? {
    let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: GameWindow? = nil
    for entry in list {
        guard (entry[kCGWindowOwnerName as String] as? String) == owner,
              (entry[kCGWindowLayer as String] as? Int) == 0,
              let number = entry[kCGWindowNumber as String] as? Int,
              let pid = entry[kCGWindowOwnerPID as String] as? Int,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
        if best == nil || bounds.width * bounds.height > best!.bounds.width * best!.bounds.height {
            best = GameWindow(id: CGWindowID(number), bounds: bounds, pid: pid_t(pid))
        }
    }
    return best
}

func capture(_ window: GameWindow, to path: String) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    // -x no sound, -o no window shadow, -l capture this window id.
    process.arguments = ["-x", "-o", "-l\(window.id)", path]
    do { try process.run() } catch { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
}

/// How a click reaches the game.
///
/// - background: the events are handed to the game's own process. The cursor does not move, the
///   front app does not change, and the game window can sit behind other windows.
/// - screen: a real click at a point on the screen. The cursor goes there and the game window has
///   to be in front and uncovered.
enum ClickMode: String {
    case background, screen
}
var clickMode = ClickMode.screen
/// The game window the last look was at: where a background click is meant for.
var clickWindow: GameWindow? = nil

/// Sets where in its window an event happened. An event handed straight to a process skips the
/// step where the system works that out, and the game goes by it. The function is part of
/// CoreGraphics but not of its public headers, so it is looked up by name; without it background
/// clicks cannot work and the script says so.
let setWindowLocation: (@convention(c) (CGEvent, CGPoint) -> Void)? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)
}()

// Background mouse events. An iOS app on the Mac ignores the mouse while it believes it is
// inactive, and goes by where in its window an event happened, not where on the screen. So a click
// or drag goes out as this sequence, which is what the game was seen to act on (found by listening
// to the events its process receives from a tool that could already do this):
//
//   1. the notice an app gets when it becomes active;
//   2. a Command-click at the window's corner, as when a person Command-clicks a window that is
//      not in front;
//   3. the real events, each built as a window event (so it carries the window's number), marked
//      as a touch and as meant for this window, with its position inside the window measured from
//      the window's top left;
//   4. the notice an app gets when it stops being active.
var backgroundEventNumber = 0
func backgroundNotice(active: Bool, _ window: GameWindow) {
    NSEvent.otherEvent(with: .appKitDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: Int(window.id), context: nil, subtype: active ? 1 : 2, data1: 0, data2: 0)?.cgEvent?.postToPid(window.pid)
}
func backgroundMouse(_ type: NSEvent.EventType, at point: CGPoint, command: Bool = false, _ window: GameWindow) {
    if type == .leftMouseDown { backgroundEventNumber += 1 }
    let made = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: Int(window.id), context: nil, eventNumber: backgroundEventNumber, clickCount: 1,
                                  pressure: type == .leftMouseUp ? 0 : 1)
    guard let event = made?.cgEvent else { return }
    if !command {
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventSubtype, value: 3)
        setWindowLocation?(event, CGPoint(x: point.x - window.bounds.minX, y: point.y - window.bounds.minY))
    }
    event.postToPid(window.pid)
}
func backgroundBegin(_ window: GameWindow, at point: CGPoint) {
    backgroundNotice(active: true, window)
    backgroundMouse(.leftMouseDown, at: .zero, command: true, window)
    backgroundMouse(.leftMouseUp, at: .zero, command: true, window)
    backgroundMouse(.mouseMoved, at: point, window)
}

func screenMouse(_ type: CGEventType, at point: CGPoint) {
    CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}

func click(at point: CGPoint, press: Double = 0.08) {
    if clickMode == .background, let window = clickWindow {
        backgroundBegin(window, at: point)
        backgroundMouse(.leftMouseDown, at: point, window)
        Thread.sleep(forTimeInterval: press)
        backgroundMouse(.leftMouseUp, at: point, window)
        backgroundNotice(active: false, window)
        return
    }
    for type in [CGEventType.leftMouseDown, CGEventType.leftMouseUp] {
        screenMouse(type, at: point)
        Thread.sleep(forTimeInterval: press)
    }
}

/// Several quick clicks on one spot, for a button that steps a value (the game's speed).
func burst(_ point: CGPoint, count: Int) {
    for _ in 0..<max(0, count) {
        click(at: point, press: 0.025)
        Thread.sleep(forTimeInterval: 0.035)
    }
}

/// The game's speed and where its text is, from the strip of the window the speed control sits
/// in. Reading just that strip is several times quicker than reading the whole window.
func speedInStrip(_ image: CGImage) -> (value: Double, x: CGFloat, y: CGFloat)? {
    let strip = CGRect(x: 0.5, y: 0.40, width: 0.46, height: 0.22)
    for word in recognise(image, region: strip) {
        let text = word.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "O", with: "0")
        guard let m = firstMatch(#"^[x×]\s?(\d+(?:\.\d+)?)$"#, in: text), let value = Double(m[1]) else { continue }
        // A region's words are placed within the region: put this one back in the window.
        return (value, strip.minX + word.box.midX * strip.width, strip.minY + word.box.midY * strip.height)
    }
    return nil
}

/// When the script was launched, and how long after that the game was paused.
let launched = Date()
var pausedAfter: Double? = nil

/// Pauses the game as the very first thing --stats does. Everything after it is slow (loading the
/// readers, then the set-up), and until the game is paused waves go by unrecorded: early waves at
/// x5.0 last only a few seconds. One screenshot, one read of the speed strip, then enough quick
/// clicks on "-" to reach zero from the speed shown (clicks past zero do nothing). The set-up
/// that follows confirms the pause and finishes it step by step if the burst fell short.
func pauseAtOnce(app: String, folder: String, foreground: Bool) {
    guard AXIsProcessTrusted(), foreground || setWindowLocation != nil else { return }
    let path = "\(folder)/pause.png"
    defer { try? FileManager.default.removeItem(atPath: path) }
    var waiting = false
    let giveUp = Date().addingTimeInterval(600)
    while Date() < giveUp {
        guard let window = findWindow(owner: app), capture(window, to: path), let image = loadImage(path) else {
            Thread.sleep(forTimeInterval: 0.5)
            continue
        }
        if let speed = speedInStrip(image) {
            clickMode = foreground ? .screen : .background
            clickWindow = window
            if speed.value > 0 {
                // The buttons sit either side of the number. A step is half a unit or less.
                burst(pointIn(window, fx: Double(speed.x - 0.075), fy: Double(1 - speed.y)), count: Int((speed.value / 0.25).rounded(.up)) + 2)
            }
            pausedAfter = Date().timeIntervalSince(launched)
            return
        }
        if !waiting {
            // No speed control. If the modal is open it is only hidden, and the set-up will close
            // the modal and pause. Otherwise no battle is showing yet: wait for one, so the script
            // can be launched first and the battle paused the moment it starts.
            if recognise(image).contains(where: { firstMatch(#"^Tier\s*\d+\s*[-–—]\s*Wave\s*\d+$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) { return }
            waiting = true
            print(paint("Waiting for a battle to start. Start one now; it will be paused at once. (Ctrl-C to give up.)", .bold, .yellow))
            fflush(stdout)
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
}

func pointIn(_ window: GameWindow, fx: Double, fy: Double) -> CGPoint {
    CGPoint(x: window.bounds.minX + window.bounds.width * fx, y: window.bounds.minY + window.bounds.height * fy)
}

// MARK: - Reading the panel

struct Word {
    let text: String
    let box: CGRect // Vision's normalised box: origin bottom-left, 0...1.
}

func loadImage(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// One way of showing a screenshot to the recogniser.
struct Preparation: Hashable {
    let scale: CGFloat
    let grey: Bool
    let invert: Bool
}

/// The recogniser misreads the game's font now and then (a 6 as a 5, a lone 9 as "g"), and no
/// way of preparing the screenshot stops it. But each preparation makes different mistakes: the
/// plain screenshot gave fifteen 6-as-5 misreads in eighty screenshots, the inverted one none of
/// those and five others. So every screenshot is read several ways and each cell is put to a vote
/// (readPanel). The first three are read always, the last two only when those three disagree.
let preparations = [
    Preparation(scale: 1, grey: true, invert: true),
    Preparation(scale: 2, grey: false, invert: true),
    Preparation(scale: 1, grey: false, invert: false),
    Preparation(scale: 1, grey: false, invert: true),
    Preparation(scale: 2, grey: true, invert: true),
]
var activePreparation = preparations[0]

let ciContext = CIContext()
var preparedFor: CGImage? = nil
var preparedImages: [Preparation: CGImage] = [:]

/// The screenshot as `activePreparation` shows it. Kept until a different screenshot is asked for.
func prepared(_ image: CGImage) -> CGImage {
    let preparation = activePreparation
    if preparation.scale == 1, !preparation.grey, !preparation.invert { return image }
    if preparedFor !== image {
        preparedFor = image
        preparedImages = [:]
    }
    if let ready = preparedImages[preparation] { return ready }
    var result = image
    if preparation.grey || preparation.invert {
        var filtered = CIImage(cgImage: image)
        if preparation.grey { filtered = filtered.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]) }
        if preparation.invert { filtered = filtered.applyingFilter("CIColorInvert") }
        if let made = ciContext.createCGImage(filtered, from: filtered.extent) { result = made }
    }
    if preparation.scale != 1 {
        let width = Int(CGFloat(result.width) * preparation.scale), height = Int(CGFloat(result.height) * preparation.scale)
        if let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.interpolationQuality = .high
            context.draw(result, in: CGRect(x: 0, y: 0, width: width, height: height))
            if let made = context.makeImage() { result = made }
        }
    }
    preparedImages[preparation] = result
    return result
}

func recognise(_ original: CGImage, region: CGRect? = nil, level: VNRequestTextRecognitionLevel = .accurate) -> [Word] {
    let image = prepared(original)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    if let region = region { request.regionOfInterest = region }
    do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return [] }
    return (request.results ?? []).compactMap { observation in
        guard let candidate = observation.topCandidates(1).first else { return nil }
        return Word(text: candidate.string, box: observation.boundingBox)
    }
}

/// The height of one line of panel text. The median over every word read, because the box around
/// any single word can come back a fifth taller than its neighbours'.
func lineHeight(of words: [Word]) -> CGFloat {
    let heights = words.map { $0.box.height }.sorted()
    return heights.isEmpty ? 0.016 : heights[heights.count / 2]
}

/// The footer's counters sit to the right of a two-line label, level with the gap between its
/// lines. This is the cell one of them occupies, given the label's first line.
func valueCell(beside label: Word, lineHeight height: CGFloat) -> CGRect {
    let minX = min(label.box.maxX + 0.01, 0.99)
    let cell = CGRect(x: minX, y: label.box.midY - 0.5 * height - 0.95 * height, width: min(0.16, 1 - minX), height: 1.9 * height)
    return cell.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
}

/// A counter that the whole-image pass missed. A lone "0" is dropped when the recogniser reads
/// the full screenshot and comes back (as "o") only when it is shown that one cell.
func readCell(_ image: CGImage, beside label: Word, lineHeight: CGFloat) -> String? {
    let cell = valueCell(beside: label, lineHeight: lineHeight)
    guard cell.width > 0, cell.height > 0 else { return nil }
    for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
        if let text = recognise(image, region: cell, level: level).first?.text { return text }
    }
    return nil
}

/// Words that sit on one line of the image, left to right.
func groupIntoRows(_ words: [Word]) -> [[Word]] {
    var rows: [[Word]] = []
    for word in words.sorted(by: { $0.box.midY > $1.box.midY }) {
        if let last = rows.last, let anchor = last.first, abs(anchor.box.midY - word.box.midY) < max(anchor.box.height, word.box.height) * 0.6 {
            rows[rows.count - 1].append(word)
        } else {
            rows.append([word])
        }
    }
    return rows.map { $0.sorted(by: { $0.box.minX < $1.box.minX }) }
}

func firstMatch(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        guard let r = Range(match.range(at: index), in: text) else { return "" }
        return String(text[r])
    }
}

/// The game's characters are sometimes read as lookalikes: its 0 as "O", its 6 as the Cyrillic
/// "Б", a K suffix as the Cyrillic "К" and a B suffix as the baht sign "฿".
/// A token is repaired only when the repair turns it into a number the panel could have written;
/// anything else (a label such as "Boss") is returned untouched.
func repairNumber(_ token: String) -> String {
    // Latin O and D and Cyrillic О for 0, Cyrillic З for 3 and Б for 6, Cyrillic К М В Т for the
    // K M B T suffixes, ฿ for B, and g for the q suffix ("919.10g").
    let swaps: [Character: Character] = ["O": "0", "o": "0", "D": "0", "О": "0", "о": "0", "З": "3", "з": "3", "Б": "6", "б": "6",
                                         "К": "K", "М": "M", "В": "B", "Т": "T", "฿": "B", "g": "q"]
    var result = token
    if token.contains(where: { swaps[$0] != nil }) {
        let repaired = String(token.map { swaps[$0] ?? $0 })
        if firstMatch(#"^\(?\d+(\.\d+)?\)?(%|[KMBTqsm])?$"#, in: repaired) != nil { result = repaired }
    }
    // A chance above 100 has lost its point. The panel writes a fractional chance with exactly two
    // decimals, so "133%" can only have been "1.33%".
    if let m = firstMatch(#"^(\d+)(\d{2})%$"#, in: result), let value = Double(m[1] + m[2]), value > 100 {
        result = "\(m[1]).\(m[2])%"
    }
    // The panel writes exactly two decimals, so a third that is a 5 is the s suffix: "1.41s" read
    // as "1.415".
    if let m = firstMatch(#"^(\d+\.\d{2})5$"#, in: result) {
        result = m[1] + "s"
    }
    // Likewise a third decimal that is a 9 is the q suffix: "2.44q" read as "2.449".
    if let m = firstMatch(#"^(\d+\.\d{2})9$"#, in: result) {
        result = m[1] + "q"
    }
    // And a third decimal that is a zero is the O suffix, which the game draws as a zero. (A q or
    // Q is now and then read as a zero too; settleSuffixCase tells those apart by size.)
    if let m = firstMatch(#"^(\d+\.\d{2})0$"#, in: result) {
        result = m[1] + "O"
    }
    return result
}

/// Two neighbouring cells are sometimes read as one word with no space between them: an attack
/// and the speed after it as "484.08M5.47". A suffix letter can only end a cell, so a number that
/// carries on after one is two cells.
func splitMergedCells(_ token: String) -> [String] {
    guard let m = firstMatch(#"^(\d+\.\d{2}[KMBTqsOND])(\d+\.\d{2}[KMBTqsOND]?)$"#, in: token) else { return [token] }
    return [m[1], m[2]]
}

let enemyNames = ["Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampire", "Scatter", "Ray", "Saboteur", "Commander", "Overcharge"]
let columnNames = ["chance", "health", "attack", "speed", "mass"]

/// Digits the recogniser takes for one another in the game's font. Its 6 read as a 5 is by far
/// the commonest ("2.61" as "2.51", wave "6672" as "6572"); the skip counters also show a 3 read
/// as a 5 and a 7 read as a 1.
let lookalikeDigits: [Character: [Character]] = ["5": ["6", "3"], "6": ["5"], "3": ["5"], "1": ["7"], "7": ["1"]]

/// Every spelling of `text` with one or two of its digits exchanged for a lookalike.
func lookalikeSpellings(_ text: String) -> [String] {
    var found: Set<String> = []
    func exchange(_ base: [Character], from start: Int, left: Int) {
        guard left > 0, start < base.count else { return }
        for index in start..<base.count {
            for other in lookalikeDigits[base[index]] ?? [] {
                var next = base
                next[index] = other
                found.insert(String(next))
                exchange(next, from: index + 1, left: left - 1)
            }
        }
    }
    exchange(Array(text), from: 0, left: 2)
    return Array(found)
}

/// Tank, Boss and Protector mass stand alone in their column, so a misread digit there ("14.46"
/// read as "14.45") agrees with nothing. Each is a fixed fraction of Saboteur mass, which is large
/// enough to pin them to the hundredth: 0.0051 and 0.013 on tiers 1, 7 and 20, and 0.0021 for the
/// Protector on tiers 1 to 12.
let massFractionsOfSaboteur: [(name: String, fraction: Double)] = [("Tank", 0.0051), ("Boss", 0.013), ("Protector", 0.0021)]
/// Half a hundredth of display rounding, and a little for the arithmetic.
let massFractionTolerance = 0.0056

/// The last complete reading: Basic health for settleSuffixCase, and the wave and skip counters
/// for settleBySequence.
var lastBasicHealth: Double? = nil
var lastSeen: (tier: Int, wave: Int, attackSkips: Int, healthSkips: Int)? = nil
/// Waves in a row whose counters would not follow on from `lastSeen`, and the last such wave.
var sequenceMisses = 0
var lastSequenceMissWave: Int? = nil

func rememberReading(_ reading: Reading) {
    guard reading.complete else { return }
    if let text = reading.enemies["Basic"], text.count > 1, let value = panelAmount(text[1]) { lastBasicHealth = value }
    if let tier = reading.tier, let wave = reading.panelWave, let attack = reading.attackSkips, let health = reading.healthSkips {
        lastSeen = (tier, wave, attack, health)
        sequenceMisses = 0
    }
}

/// A panel number as a value: "28.39M" is 28,390,000.
func panelAmount(_ text: String) -> Double? {
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?)([KMBTqsOND]?)$"#, in: text), let number = Double(m[1]) else { return nil }
    // The suffix after q (1e15) is a capital Q (1e18): Saboteur health reads "1.06Q" by wave 4663
    // on tier 1. After Q come s (1e21) and S (1e24): Boss health reads "1.12s" at wave 6146. Each
    // pair differs only by case; settleSuffixCase and the health multiples deal with one read as
    // the other. After S comes O (1e27): Boss health reads "1.10O" at wave 9598. The game's O is
    // close to its zero and the recogniser returns one ("1.100"); repairNumber turns a third
    // decimal that is a zero back into the suffix. N (1e30) and D (1e33) follow and have not been
    // seen.
    let units: [String: Double] = ["": 1, "K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12, "q": 1e15, "Q": 1e18, "s": 1e21, "S": 1e24,
                                   "O": 1e27, "N": 1e30, "D": 1e33]
    return number * (units[m[2]] ?? 1)
}

struct Reading {
    var tier: Int? = nil
    var panelWave: Int? = nil
    var headerWave: Int? = nil
    var enemies: [String: [String]] = [:] // name -> the five column values, as written
    var activeEnemies: Int? = nil
    var spawnRate: Int? = nil
    var attackSkips: Int? = nil
    var healthSkips: Int? = nil
    var rowsFoundByPosition: [String] = []
    var rowsReadAgain: [String] = []
    /// Values the preparations could not agree on (see readPanel). Any leaves the reading incomplete.
    var unsettled: [String] = []
    /// Which reader produced this: "vote" or "match".
    var reader = "vote"
    /// The part of the screenshot the panel's text covers, in the recogniser's fractions.
    var panelBox: CGRect? = nil

    var panelOpen: Bool { tier != nil && panelWave != nil }
    var stale: Bool {
        guard let panel = panelWave, let header = headerWave else { return false }
        return abs(header - panel) > 2
    }
    /// What must change for a screenshot to be worth keeping: every chance, and the spawn rate.
    /// Boss is left out: it reads 100% on every boss wave and 0% otherwise, which is not a step.
    var signature: String {
        let chances = enemyNames.filter { $0 != "Boss" }.map { enemies[$0]?.first ?? "?" }.joined(separator: "|")
        return "\(tier ?? -1)|\(chances)|\(spawnRate ?? -1)"
    }
    /// Basic, Fast, Tank, Ranged and Protector share one draw, so their chances total 100. A total
    /// that is off by one is a misread digit: the game's 6 has been read as a 5.
    var ordinaryChancesTotal: Double? {
        var total = 0.0
        for name in ["Basic", "Fast", "Tank", "Ranged", "Protector"] {
            guard let text = enemies[name]?.first, text.hasSuffix("%"), let value = Double(text.dropLast()) else { return nil }
            total += value
        }
        return total
    }
    /// q and Q are different suffixes, as are s and S, and the recogniser sometimes returns the
    /// wrong case ("4.14S" where the rows beside it read "4.14s"). The wrong case is a thousand
    /// times off, and no health in the panel is that far from Basic health, so the case is settled
    /// by size: Basic, Fast, Ranged and Ray show one health and take the spelling most of them
    /// have; every other row takes whichever case puts it between half and 500 times Basic. The same
    /// rule recovers a suffix read as a zero.
    mutating func settleSuffixCase() {
        let otherCase: [Character: Character] = ["q": "Q", "Q": "q", "s": "S", "S": "s"]
        func flipped(_ text: String) -> String? {
            guard let last = text.last, let other = otherCase[last] else { return nil }
            return String(text.dropLast()) + String(other)
        }
        func health(_ name: String) -> String? {
            guard let values = enemies[name], values.count > 1 else { return nil }
            return values[1]
        }
        let shared = ["Basic", "Fast", "Ranged", "Ray"]
        let spellings = shared.compactMap(health)
        guard var basicText = spellings.max(by: { a, b in spellings.filter { $0 == a }.count < spellings.filter { $0 == b }.count }),
              var basic = panelAmount(basicText), basic > 0 else { return }
        // All four can be read in the wrong case at once, and then every row follows them and the
        // reading agrees with itself a thousand times off. Basic health moves by a few percent a
        // wave, so the last complete reading says which case is right.
        if let anchor = lastBasicHealth, anchor > 0, let other = flipped(basicText), let alternative = panelAmount(other) {
            func near(_ value: Double) -> Bool { value / anchor > 1.0 / 30 && value / anchor < 30 }
            if !near(basic), near(alternative) {
                basicText = other
                basic = alternative
            }
        }
        // With no earlier reading to go by, the rows whose suffix has no other case decide: Boss
        // health "1.10O" is twenty times "55.17S" and twenty thousand times "55.17s".
        if lastBasicHealth == nil, let other = flipped(basicText), let alternative = panelAmount(other) {
            func rowsThatFit(_ base: Double) -> Int {
                enemyNames.filter { name in
                    guard !shared.contains(name), let text = health(name), let own = panelAmount(text) else { return false }
                    let either = [own] + (flipped(text).flatMap(panelAmount).map { [$0] } ?? [])
                    return either.contains { $0 / base >= 0.5 && $0 / base < 500 }
                }.count
            }
            if rowsThatFit(alternative) > rowsThatFit(basic) {
                basicText = other
                basic = alternative
            }
        }
        // A q or Q suffix is also sometimes read as a zero, leaving three decimals ("7.44q" as
        // "7.440"), and the O suffix is drawn as a zero to begin with. The panel writes exactly two
        // decimals, so the third is the suffix, and the same size rule says which one. The row still
        // has to agree with the rows that repeat it.
        for name in enemyNames {
            guard let text = health(name), text.hasSuffix("O") || text.hasSuffix("0"),
                  let m = firstMatch(#"^(\d+\.\d{2})[0O]$"#, in: text) else { continue }
            for suffix in ["q", "Q", "O"] {
                let candidate = m[1] + suffix
                guard let amount = panelAmount(candidate) else { continue }
                let fits = shared.contains(name) ? candidate == basicText : (amount / basic >= 0.5 && amount / basic < 500)
                if fits {
                    enemies[name]?[1] = candidate
                    break
                }
            }
        }
        for name in enemyNames {
            guard let text = health(name), let other = flipped(text) else { continue }
            if shared.contains(name) {
                if other == basicText { enemies[name]?[1] = other }
                continue
            }
            guard let own = panelAmount(text), let alternative = panelAmount(other) else { continue }
            func plausible(_ value: Double) -> Bool { value / basic >= 0.5 && value / basic < 500 }
            if !plausible(own), plausible(alternative) { enemies[name]?[1] = other }
        }
    }

    /// A 6 read as a 5 leaves a well-formed cell that a second look at the row often reads the
    /// same way. Two things say what the cell really shows. Where three or more cells always
    /// match and exactly one differs, the others outvote it. And Tank, Boss and Protector mass
    /// are pinned by Saboteur mass. Either is used only when the cell as read is one or two
    /// lookalike digits away from the value it should have; anything further off is left alone
    /// and the reading stays incomplete.
    mutating func settleRepeatedCells() {
        // Chance 0, health 1, attack 2, speed 3, mass 4.
        let groups: [(names: [String], column: Int)] = [
            (["Vampire", "Scatter", "Ray"], 0),
            (["Basic", "Fast", "Ranged", "Ray"], 1), (["Saboteur", "Commander", "Overcharge"], 1),
            (["Basic", "Fast", "Tank", "Boss", "Protector", "Vampire", "Ray"], 2),
            (["Protector", "Vampire", "Ray"], 3),
            (["Basic", "Fast", "Ranged"], 4), (["Saboteur", "Commander", "Overcharge"], 4),
        ]
        for group in groups {
            let cells = group.names.compactMap { name -> String? in
                guard let values = enemies[name], values.count > group.column else { return nil }
                return values[group.column]
            }
            guard cells.count == group.names.count,
                  let majority = cells.first(where: { cell in cells.filter { $0 == cell }.count == cells.count - 1 }),
                  let odd = cells.firstIndex(where: { $0 != majority }),
                  lookalikeSpellings(cells[odd]).contains(majority) else { continue }
            enemies[group.names[odd]]?[group.column] = majority
        }
        guard let saboteur = enemies["Saboteur"], saboteur.count > 4, let whole = panelAmount(saboteur[4]) else { return }
        for (name, fraction) in massFractionsOfSaboteur {
            guard let values = enemies[name], values.count > 4, let mass = panelAmount(values[4]) else { continue }
            func fits(_ value: Double) -> Bool { abs(value - whole * fraction) < massFractionTolerance }
            if fits(mass) { continue }
            let candidates = lookalikeSpellings(values[4]).filter { panelAmount($0).map(fits) ?? false }
            if candidates.count == 1 { enemies[name]?[4] = candidates[0] }
        }
    }

    /// The wave and the two skip counters stand alone on the panel, so nothing in one reading
    /// says a digit of theirs was misread. The reading before does: on one tier the wave only goes
    /// up, and a counter never falls and gains at most one a wave. A value that breaks that is
    /// replaced by the one lookalike spelling that keeps it, or dropped (which leaves the reading
    /// incomplete and its screenshot kept). Three waves in a row that will not fit are taken as
    /// read, since then it is the remembered reading that was wrong.
    mutating func settleBySequence() {
        guard sequenceChecksEnabled, let last = lastSeen, tier == last.tier, var wave = panelWave else { return }
        // Only a wave that went backwards is repaired. A jump forwards is normal when a folder of
        // kept screenshots is read again, and "repairing" one there would corrupt a good reading.
        if wave < last.wave {
            let candidates = Set(lookalikeSpellings(String(wave)).compactMap { Int($0) }.filter { $0 >= last.wave && $0 <= last.wave + 3 })
            if candidates.count == 1, let repaired = candidates.first {
                wave = repaired
                panelWave = repaired
            }
        }
        // A wave below the last one is a new run: nothing carries over.
        guard wave >= last.wave else { return }
        // One a wave, and one more for a counter that moves before the wave number does.
        let room = wave - last.wave + 1
        func settled(_ value: Int?, after previous: Int) -> Int? {
            guard let value = value else { return nil }
            if value >= previous, value <= previous + room { return value }
            let candidates = Set(lookalikeSpellings(String(value)).compactMap { Int($0) }.filter { $0 >= previous && $0 <= previous + room })
            return candidates.count == 1 ? candidates.first : nil
        }
        let attack = settled(attackSkips, after: last.attackSkips), health = settled(healthSkips, after: last.healthSkips)
        if (attackSkips != nil && attack == nil) || (healthSkips != nil && health == nil) {
            if lastSequenceMissWave != wave {
                sequenceMisses += 1
                lastSequenceMissWave = wave
            }
            if sequenceMisses >= 3 { return }
        }
        attackSkips = attack
        healthSkips = health
    }

    var complete: Bool {
        // Every row has five cells and every cell reads as the panel writes it: a percentage for
        // the chance, and a number with an optional K M B T q suffix for the rest.
        guard panelOpen, unsettled.isEmpty, spawnRate != nil, attackSkips != nil, healthSkips != nil else { return false }
        for name in enemyNames where !rowIsWellFormed(enemies[name] ?? []) { return false }
        return ordinaryChancesTotal == 100 && (!crossChecksEnabled || cellsAgree)
    }

    /// The panel repeats itself: several rows always show the same health, attack, speed or mass,
    /// and Tank, Boss, Protector and Vampire health are fixed multiples of Basic. A misread digit
    /// in one cell ("13.00" read as "15.00") is well-formed, so only its disagreement with the
    /// cells that should match gives it away.
    ///
    /// These held in every reading on tiers 1 and 7. An enemy-specific lab or a battle condition
    /// could break one legitimately; --no-cross-checks turns them off.
    ///
    /// The Boss row has four forms, from two trade-off perks seen in one tier 1 run. "Boss health
    /// -70.3%, but boss speed +50%" (wave 1500) takes health from 20 times Basic to 5.93 times and
    /// speed from the Protector's to the Tank's. "Bosses have x8 health" (wave 5638) multiplies
    /// either by eight. The -70.3% is that account's figure; another account's may differ.
    var cellsAgree: Bool {
        func cell(_ name: String, _ column: Int) -> String? {
            guard let values = enemies[name], values.count > column else { return nil }
            return values[column]
        }
        func same(_ names: [String], _ column: Int) -> Bool {
            let cells = names.map { cell($0, column) }
            return cells.allSatisfy { $0 != nil && $0 == cells[0] }
        }
        func amount(_ text: String?) -> Double? { text.flatMap(panelAmount) }
        // Health 1, attack 2, speed 3, mass 4.
        guard same(["Basic", "Fast", "Ranged", "Ray"], 1), same(["Saboteur", "Commander", "Overcharge"], 1), same(["Vampire", "Scatter"], 1),
              same(["Basic", "Fast", "Tank", "Boss", "Protector", "Vampire", "Ray"], 2),
              same(["Protector", "Vampire", "Ray"], 3), same(["Tank", "Scatter"], 3), same(["Commander", "Overcharge"], 3),
              same(["Boss", "Protector"], 3) || same(["Boss", "Tank"], 3),
              same(["Basic", "Fast", "Ranged"], 4), same(["Vampire", "Scatter"], 4), same(["Saboteur", "Commander", "Overcharge"], 4),
              // The three elites always share one chance, and no chance is above 100 ("1.33%"
              // read without its point is "133%").
              same(["Vampire", "Scatter", "Ray"], 0),
              enemyNames.allSatisfy({ name in Double((cell(name, 0) ?? "").dropLast()).map { $0 <= 100 } ?? false })
        else { return false }
        guard let basic = amount(cell("Basic", 1)), basic > 0 else { return false }
        // The panel cuts a health to two decimals, so a written "426.70B" stands for anything from
        // there to just under "426.71B" (and half a step below, in case a value is rounded
        // instead). An exact multiple has to fall inside the range the other cell stands for: a
        // looser test lets a 3 read as a 5 through ("2.13T" as "2.15T" beside five times 426.70B).
        // The two Boss forms that come from the -70.3% perk are measured, not exact, and keep 1%.
        func range(_ name: String) -> (low: Double, high: Double)? {
            guard let text = cell(name, 1), let m = firstMatch(#"^\d+\.\d{2}([KMBTqsOND]?)$"#, in: text),
                  let value = panelAmount(text), let unit = panelAmount("1" + String(text.suffix(m[1].count))) else { return nil }
            return (value - 0.005 * unit, value + 0.01 * unit)
        }
        func multiple(_ name: String, _ exact: [Double], roughly: [Double] = []) -> Bool {
            guard let health = amount(cell(name, 1)), let own = range(name), let base = range("Basic") else { return false }
            return exact.contains { $0 * base.low * (1 - 1e-6) < own.high && $0 * base.high * (1 + 1e-6) > own.low }
                || roughly.contains { abs(health / basic / $0 - 1) < 0.01 }
        }
        func massFraction(_ name: String, _ fraction: Double) -> Bool {
            guard let mass = amount(cell(name, 4)), let saboteur = amount(cell("Saboteur", 4)) else { return false }
            return abs(mass - saboteur * fraction) < massFractionTolerance
        }
        return multiple("Tank", [5]) && multiple("Saboteur", [20]) && multiple("Boss", [20, 160], roughly: [5.93, 47.44])
            && multiple("Protector", [0.6]) && multiple("Vampire", [2])
            && massFractionsOfSaboteur.allSatisfy { massFraction($0.name, $0.fraction) }
    }
}

/// The whole number in the cell beside `label`: from the words already read, else from a second
/// look at just that cell. Never a number from a neighbouring row.
func numberBeside(_ label: Word, in words: [Word], image: CGImage) -> Int? {
    let height = lineHeight(of: words)
    let cell = valueCell(beside: label, lineHeight: height)
    // A counter is a whole number and nothing else, so a "g" or "q" in it is a 9: a lone "9" is
    // dropped from the whole screenshot and comes back from its own cell as "g".
    func counter(_ text: String) -> Int? {
        Int(String(repairNumber(text.trimmingCharacters(in: .whitespaces)).map { $0 == "g" || $0 == "q" ? "9" : $0 }))
    }
    for word in words where cell.contains(CGPoint(x: word.box.midX, y: word.box.midY)) {
        if let value = counter(word.text) { return value }
    }
    return readCell(image, beside: label, lineHeight: height).flatMap(counter)
}

func activeAndSpawnRate(in text: String) -> (active: Int, rate: Int)? {
    // "56 (34)": active enemies, then the spawn rate in brackets.
    let pieces = text.split(separator: " ").map { repairNumber(String($0)) }.joined(separator: " ")
    guard let m = firstMatch(#"^\s*(\d+)\s*\((\d+)\)\s*$"#, in: pieces), let active = Int(m[1]), let rate = Int(m[2]) else { return nil }
    return (active, rate)
}

/// One preparation's reading of the screenshot, and where each enemy row sits in it.
func parseOnce(_ words: [Word], image: CGImage) -> (reading: Reading, bands: [String: CGRect]) {
    var reading = Reading()
    var panelText: [CGRect] = [] // the title, the enemy rows and the footer labels, for --save-all
    for word in words {
        if reading.panelWave == nil, let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: word.text) {
            reading.tier = Int(m[1])
            reading.panelWave = Int(m[2])
            panelText.append(word.box)
        }
        // The battle header above the panel: "1602 / 1620".
        if reading.headerWave == nil, word.box.midY > 0.85, let m = firstMatch(#"^\s*(\d+)\s*/\s*(\d+)\s*$"#, in: word.text) {
            reading.headerWave = Int(m[1])
        }
        if reading.spawnRate == nil, let found = activeAndSpawnRate(in: word.text) {
            reading.activeEnemies = found.active
            reading.spawnRate = found.rate
        }
    }
    // The footer is only meaningful with the panel open: the battle screen behind it has its own
    // "Enemy Attack Level Skip" upgrade tile.
    if reading.panelOpen {
        for word in words {
            if word.text.range(of: "Attack Level", options: .caseInsensitive) != nil, reading.attackSkips == nil {
                reading.attackSkips = numberBeside(word, in: words, image: image)
                panelText.append(word.box)
            }
            if word.text.range(of: "Health Level", options: .caseInsensitive) != nil, reading.healthSkips == nil {
                reading.healthSkips = numberBeside(word, in: words, image: image)
                panelText.append(word.box)
            }
            if word.text.range(of: "Active Enemies", options: .caseInsensitive) != nil, reading.spawnRate == nil,
               let text = readCell(image, beside: word, lineHeight: lineHeight(of: words)), let found = activeAndSpawnRate(in: text) {
                reading.activeEnemies = found.active
                reading.spawnRate = found.rate
            }
        }
    }
    // The twelve enemy rows, top to bottom. A row is normally found by its label. The recogniser
    // sometimes drops a label, leaving five bare values; such a row is accepted only by position,
    // and only when all twelve rows are present and every label that WAS read is in its place.
    var table: [(name: String?, values: [String], band: CGRect)] = []
    let height = lineHeight(of: words)
    for row in groupIntoRows(words) {
        // The strip of the screenshot this row occupies, for a second look at it alone.
        let middle = row.map { $0.box.midY }.reduce(0, +) / CGFloat(row.count)
        let band = CGRect(x: 0.08, y: middle - 1.1 * height, width: 0.9, height: 2.2 * height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        var tokens = row.flatMap { $0.text.split(separator: " ").flatMap { splitMergedCells(repairNumber(String($0))) } }
        // The row's icon is occasionally read as a stray word ("0000") ahead of the label.
        if tokens.count == 7, enemyNames.contains(where: { $0.caseInsensitiveCompare(tokens[1]) == .orderedSame }) {
            tokens.removeFirst()
        }
        guard let first = tokens.first else { continue }
        if let name = enemyNames.first(where: { $0.caseInsensitiveCompare(first) == .orderedSame }) {
            if !table.contains(where: { $0.name == name }) {
                table.append((name, Array(tokens.dropFirst()), band))
                panelText += row.map { $0.box }
            }
        } else if !table.isEmpty, table.count < enemyNames.count, tokens.count == 5, first.contains("%") {
            table.append((nil, tokens, band))
            panelText += row.map { $0.box }
        }
    }
    let inPlace = table.count == enemyNames.count
        && table.enumerated().allSatisfy { $0.element.name == nil || $0.element.name == enemyNames[$0.offset] }
    var bands: [String: CGRect] = [:]
    for (index, entry) in table.enumerated() {
        if let name = entry.name {
            reading.enemies[name] = entry.values
            bands[name] = entry.band
        } else if inPlace {
            reading.enemies[enemyNames[index]] = entry.values
            bands[enemyNames[index]] = entry.band
            reading.rowsFoundByPosition.append(enemyNames[index])
        }
    }

    reading.settleSuffixCase()
    if reading.panelOpen, table.count == enemyNames.count, let first = panelText.first {
        reading.panelBox = panelText.dropFirst().reduce(first) { $0.union($1) }
    }
    return (reading, bands)
}

/// What several readings of one screenshot agree on. A row votes only where it came out
/// well-formed. On the first pass a value stands only if every reading gave it; after that, if at
/// least three did. Anything else is listed in `unsettled`, with the commonest value kept.
func voted(_ reads: [Reading], firstPass: Bool) -> Reading {
    var result = Reading()
    func pick<Value: Hashable>(_ name: String, _ votes: [Value?]) -> Value? {
        let cast = votes.compactMap { $0 }
        guard var top = cast.first else { return nil }
        var counts: [Value: Int] = [:]
        for vote in cast { counts[vote, default: 0] += 1 }
        for vote in cast where counts[vote]! > counts[top]! { top = vote }
        let settled = firstPass ? counts[top]! == reads.count : counts[top]! >= min(3, reads.count)
        if !settled { result.unsettled.append(name) }
        return top
    }
    if let title = pick("wave", reads.map { $0.panelOpen ? [$0.tier!, $0.panelWave!] : nil }) {
        result.tier = title[0]
        result.panelWave = title[1]
    }
    result.headerWave = reads.compactMap { $0.headerWave }.first
    result.panelBox = reads.compactMap { $0.panelBox }.first
    if let footer = pick("spawn rate", reads.map { r in r.spawnRate.map { [r.activeEnemies ?? -1, $0] } }) {
        result.activeEnemies = footer[0] < 0 ? nil : footer[0]
        result.spawnRate = footer[1]
    }
    result.attackSkips = pick("attack skips", reads.map { $0.attackSkips })
    result.healthSkips = pick("health skips", reads.map { $0.healthSkips })
    for name in enemyNames {
        let rows = reads.map { r -> [String]? in
            guard let values = r.enemies[name], rowIsWellFormed(values) else { return nil }
            return values
        }
        if rows.allSatisfy({ $0 == nil }) {
            // No preparation read the row whole: keep the first attempt for the second looks.
            if let attempt = reads.compactMap({ $0.enemies[name] }).first { result.enemies[name] = attempt }
            continue
        }
        result.enemies[name] = columnNames.indices.map { column in
            pick("\(name) \(columnNames[column])", rows.map { $0?[column] }) ?? ""
        }
        if reads.contains(where: { $0.rowsFoundByPosition.contains(name) }) { result.rowsFoundByPosition.append(name) }
    }
    return result
}

/// The panel in a screenshot, by whichever reader --reader names.
/// The last wave a vote reading was announced for.
var lastVoteSaidWave = -1

func readPanel(_ image: CGImage) -> Reading {
    if readerKind == "match" { return matchPanel(image) }
    guard readerKind == "auto", matcherAvailable else { return votePanel(image) }
    // The matcher is quick and, when it reads a panel completely, was never wrong on the
    // screenshots it was tested on. Anything else goes to the vote: a glyph it is unsure of, a
    // window size its templates do not fit, or no panel at all. What the vote then reads teaches
    // the matcher the drawings it was unsure of.
    let matched = matchPanel(image)
    if matched.complete {
        readerCounts.match += 1
        return matched
    }
    readerCounts.vote += 1
    let voted = votePanel(image)
    // Said once a wave: the loop looks at the same wave several times.
    if voted.complete, let wave = voted.panelWave, wave != lastVoteSaidWave {
        lastVoteSaidWave = wave
        print(paint("          · W\(wave) WAVE INFO read by vote" + (matched.unsettled.isEmpty ? "" : " (the matcher was unsure of \(matched.unsettled.prefix(6).joined(separator: ", ")))"), .yellow))
    }
    learnFromVote(image, voted)
    return voted
}

/// The panel in a screenshot by the text recogniser: read several ways, voted on, then checked.
func votePanel(_ image: CGImage) -> Reading {
    var reads: [(reading: Reading, bands: [String: CGRect])] = []
    func read(_ preparation: Preparation) {
        activePreparation = preparation
        reads.append(parseOnce(recognise(image), image: image))
    }
    defer { activePreparation = preparations[0] }
    read(preparations[0])
    // Nothing to vote on if the panel is not showing.
    guard reads[0].reading.panelOpen else { return reads[0].reading }
    let first = min(3, maxReads)
    for preparation in preparations[1..<first] { read(preparation) }
    var reading = voted(reads.map { $0.reading }, firstPass: true)
    if !reading.unsettled.isEmpty, maxReads > first {
        for preparation in preparations[first..<min(maxReads, preparations.count)] { read(preparation) }
        reading = voted(reads.map { $0.reading }, firstPass: false)
    }
    let bands = reads.first(where: { $0.bands.count == enemyNames.count })?.bands ?? reads[0].bands
    // A row that came out whole in only one or two readings has too few votes to settle (small
    // values such as "0.00" are the ones dropped). Its strip is read alone under each preparation
    // for more votes, and the row stands once three agree on every cell.
    for name in enemyNames where reading.unsettled.contains(where: { $0.hasPrefix(name + " ") }) {
        guard let band = bands[name] else { continue }
        var rows = reads.compactMap { $0.reading.enemies[name] }.filter(rowIsWellFormed)
        for preparation in preparations.prefix(maxReads) {
            activePreparation = preparation
            if let values = rereadRow(image, band: band, name: name) { rows.append(values) }
        }
        var agreed: [String] = []
        for column in columnNames.indices {
            let cells = rows.map { $0[column] }
            guard let top = cells.first(where: { cell in cells.filter { $0 == cell }.count >= 3 }) else { break }
            agreed.append(top)
        }
        if agreed.count == columnNames.count {
            reading.enemies[name] = agreed
            reading.unsettled.removeAll { $0.hasPrefix(name + " ") }
        }
    }
    activePreparation = preparations[0]
    guard repairsEnabled else { return reading }

    // Second looks, for what the vote left malformed or at odds with the rest of the panel. Reading
    // one row's strip alone usually gets it right, and the result is taken only if all five cells
    // are well-formed.
    func lookAgain(_ name: String) {
        guard let band = bands[name], let values = rereadRow(image, band: band, name: name) else { return }
        if values != reading.enemies[name] {
            reading.enemies[name] = values
            if !reading.rowsReadAgain.contains(name) { reading.rowsReadAgain.append(name) }
        }
    }
    for name in enemyNames where !rowIsWellFormed(reading.enemies[name] ?? []) { lookAgain(name) }
    if let total = reading.ordinaryChancesTotal, total != 100 {
        for name in ["Basic", "Fast", "Tank", "Ranged", "Protector"] { lookAgain(name) }
    }
    reading.settleSuffixCase()
    if crossChecksEnabled, enemyNames.allSatisfy({ rowIsWellFormed(reading.enemies[$0] ?? []) }), !reading.cellsAgree {
        for name in enemyNames { lookAgain(name) }
        reading.settleSuffixCase()
        reading.settleRepeatedCells()
    }
    reading.settleBySequence()
    return reading
}

/// Five cells, each as the panel writes it. The chance is a whole percentage or one with two
/// decimals ("8%", "1.33%"). The other four always carry exactly two decimals and an optional
/// K M B T q suffix ("28.39M", "0.00", "1000.00"), so a dropped point ("2839M") or a suffix read
/// as a digit ("1.638") is not well-formed.
func rowIsWellFormed(_ values: [String]) -> Bool {
    guard values.count == 5, firstMatch(#"^\d+(\.\d{2})?%$"#, in: values[0]) != nil else { return false }
    return values.dropFirst().allSatisfy { firstMatch(#"^\d+\.\d{2}[KMBTqsOND]?$"#, in: $0) != nil }
}

/// One enemy row read from its own strip of the screenshot, or nil if that does not give five
/// well-formed cells either.
func rereadRow(_ image: CGImage, band: CGRect, name: String) -> [String]? {
    guard band.width > 0, band.height > 0 else { return nil }
    // The same strip can garble the same cell again, so a taller and a shorter strip are tried too.
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let strips = [1.0, 1.35, 0.8].map { band.insetBy(dx: 0, dy: band.height * (1 - $0) / 2).intersection(whole) }
    for (strip, level) in strips.flatMap({ strip in [VNRequestTextRecognitionLevel.accurate, .fast].map { (strip, $0) } }) {
        let words = recognise(image, region: strip, level: level).sorted { $0.box.minX < $1.box.minX }
        var tokens = words.flatMap { $0.text.split(separator: " ").flatMap { splitMergedCells(repairNumber(String($0))) } }
        if let label = tokens.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            tokens = Array(tokens[(label + 1)...])
        } else if tokens.count > 5 {
            tokens = Array(tokens.suffix(5))
        }
        if rowIsWellFormed(tokens) { return tokens }
    }
    return nil
}

/// Rewrites a kept screenshot as just the panel: the text's box and a margin for the row icons,
/// the footer's second lines and the panel's border. Lossless, so it reads the same afterwards.
/// A screenshot whose panel was not found is left whole.
func cropToPanel(_ path: String, _ reading: Reading) {
    guard let box = reading.panelBox, let image = loadImage(path) else { return }
    let padded = CGRect(x: box.minX - 0.07, y: box.minY - 0.05, width: box.width + 0.10, height: box.height + 0.07)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    // The recogniser measures up from the bottom; pixels are counted down from the top.
    let width = CGFloat(image.width), height = CGFloat(image.height)
    let pixels = CGRect(x: padded.minX * width, y: (1 - padded.maxY) * height, width: padded.width * width, height: padded.height * height).integral
    guard let cropped = image.cropping(to: pixels),
          let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, cropped, nil)
    CGImageDestinationFinalize(destination)
}

// MARK: - Reading the panel by matching glyphs
//
// The second reader (--reader match). The panel always draws the same characters in the same
// font: flat cyan for values, white for the title, on one background colour. So instead of asking
// the text recogniser what a cell says, this finds the panel by its background, the lines of text
// by their colour, cuts each line into glyphs at the gaps between them, and compares every glyph
// with a stored picture of each character (glyph-templates.json, built from screenshots whose
// values are known by --build-templates).

/// A screenshot's pixels, top row first, four bytes each (red, green, blue, alpha).
struct Pixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let base = context.data else { return nil }
        data = Array(UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// The panel's own background.
    @inline(__always) func isPanel(_ x: Int, _ y: Int) -> Bool {
        let i = (y * width + x) * 4
        return abs(Int(data[i]) - 20) <= 8 && abs(Int(data[i + 1]) - 19) <= 8 && abs(Int(data[i + 2]) - 53) <= 10
    }

    /// Part of a glyph: the cyan the values are drawn in, or the white of the title.
    @inline(__always) func isInk(_ x: Int, _ y: Int, white: Bool) -> Bool {
        let i = (y * width + x) * 4
        let r = data[i], g = data[i + 1], b = data[i + 2]
        return white ? (r > 200 && g > 200 && b > 200) : (b > 200 && g > 170 && r < 130)
    }
}

/// The box around one glyph, in pixels. The upper bounds are one past the last pixel.
struct Piece {
    var x0: Int, x1: Int, y0: Int, y1: Int
    var width: Int { x1 - x0 }
    var height: Int { y1 - y0 }
}

/// A run of glyphs that form one value, the row of pixels their tops sit on, and the digit height.
struct GlyphRun {
    var pieces: [Piece]
    var top: Int
    var unit: Int
}

/// The rows of pixels that hold ink, as runs.
func inkLines(_ pixels: Pixels, white: Bool, x: Range<Int>, y: Range<Int>) -> [Range<Int>] {
    var lines: [Range<Int>] = []
    var start: Int? = nil
    for row in y {
        var found = false
        for column in x where pixels.isInk(column, row, white: white) { found = true; break }
        if found, start == nil { start = row }
        if !found, let s = start { lines.append(s..<row); start = nil }
    }
    if let s = start { lines.append(s..<y.upperBound) }
    return lines
}

/// The glyphs on one line: runs of columns that hold ink, each trimmed to the rows it uses.
func glyphPieces(_ pixels: Pixels, white: Bool, x: Range<Int>, line: Range<Int>) -> [Piece] {
    var pieces: [Piece] = []
    var start: Int? = nil
    func close(_ end: Int) {
        guard let s = start else { return }
        var top = line.upperBound, bottom = line.lowerBound
        for row in line {
            for column in s..<end where pixels.isInk(column, row, white: white) {
                top = min(top, row)
                bottom = max(bottom, row + 1)
                break
            }
        }
        pieces.append(Piece(x0: s, x1: end, y0: top, y1: bottom))
        start = nil
    }
    for column in x {
        var found = false
        for row in line where pixels.isInk(column, row, white: white) { found = true; break }
        if found, start == nil { start = column }
        if !found { close(column) }
    }
    close(x.upperBound)
    return pieces
}

func median(_ values: [Int]) -> Int? {
    values.isEmpty ? nil : values.sorted()[values.count / 2]
}

/// Everything on the panel that has to be read, cut into glyphs but not yet recognised.
struct PanelGlyphs {
    var table: [[GlyphRun]] = [] // twelve enemy rows of five cells
    var footer: [GlyphRun] = [] // active enemies and spawn rate, attack skips, health skips
    var title: GlyphRun
    var box: CGRect // the panel's text, in the recogniser's fractions, for --save-all
}

/// Finds the panel and cuts its text into glyphs. Nil when the panel is not showing, or is not
/// laid out as expected (twelve rows of five cells, three footer counters, a title).
/// Why the last screenshot could not be cut into glyphs, for TOWER_MATCH_DEBUG.
var matchFailure = ""
func panelGlyphs(_ pixels: Pixels) -> PanelGlyphs? {
    // The panel is the widest run of columns that are mostly its background colour.
    var best = 0..<0, run: Int? = nil
    for x in 0...pixels.width {
        var share = 0
        if x < pixels.width { for y in stride(from: 0, to: pixels.height, by: 4) where pixels.isPanel(x, y) { share += 1 } }
        let inside = share * 4 * 100 > pixels.height * 35
        if inside, run == nil { run = x }
        if !inside, let s = run {
            if x - s > best.count { best = s..<x }
            run = nil
        }
    }
    let panel = best
    guard panel.count * 10 > pixels.width * 4 else { matchFailure = "step 1"; return nil }
    let wide = panel.count
    // Values start to the right of the longest enemy name; the footer's counters sit further right.
    let values = (panel.lowerBound + wide * 285 / 1000)..<panel.upperBound
    let counters = panel.lowerBound + wide * 6 / 10
    let textHeight = (wide * 14 / 1000)...(wide * 45 / 1000)

    let lines = inkLines(pixels, white: false, x: values, y: 0..<pixels.height).filter { textHeight.contains($0.count) }
    guard lines.count >= 15 else { matchFailure = "step 2"; return nil }
    let rows = lines.prefix(12).map { glyphPieces(pixels, white: false, x: values, line: $0) }
    guard let unit = median(rows.flatMap { $0 }.map { $0.height }.filter { $0 * 1000 > wide * 12 }) else { matchFailure = "step 3"; return nil }

    func top(_ pieces: [Piece]) -> Int { median(pieces.filter { $0.height * 10 >= unit * 8 }.map { $0.y0 }) ?? pieces.map { $0.y0 }.min() ?? 0 }
    // Columns are left-aligned, so the rows that split cleanly into five say where each starts.
    func tokens(_ pieces: [Piece]) -> [[Piece]] {
        var result: [[Piece]] = []
        for piece in pieces {
            if let last = result.last?.last, (piece.x0 - last.x1) * 10 <= unit * 6 { result[result.count - 1].append(piece) } else { result.append([piece]) }
        }
        return result
    }
    let clean = rows.map(tokens).filter { $0.count == 5 }
    guard !clean.isEmpty else { matchFailure = "step 4"; return nil }
    let starts = (0..<5).map { column in median(clean.map { $0[column][0].x0 })! }
    var table: [[GlyphRun]] = []
    for row in rows {
        var cells = [[Piece]](repeating: [], count: 5)
        for piece in row {
            guard let column = starts.lastIndex(where: { piece.x0 >= $0 - unit * 3 / 10 }) else { continue }
            cells[column].append(piece)
        }
        guard cells.allSatisfy({ !$0.isEmpty }) else { matchFailure = "step 5"; return nil }
        let rowTop = top(row)
        table.append(cells.map { GlyphRun(pieces: $0, top: rowTop, unit: unit) })
    }
    var footer: [GlyphRun] = []
    for line in lines[12..<15] {
        let pieces = glyphPieces(pixels, white: false, x: counters..<panel.upperBound, line: line)
        guard !pieces.isEmpty else { matchFailure = "step 6"; return nil }
        footer.append(GlyphRun(pieces: pieces, top: top(pieces), unit: unit))
    }
    // The title is the first tall white line above the table. The close button to its right is
    // white too, so the last eighth of the panel is left out.
    let titleSpan = (panel.lowerBound + wide / 20)..<(panel.upperBound - wide * 12 / 100)
    let whiteLines = inkLines(pixels, white: true, x: titleSpan, y: 0..<lines[0].lowerBound)
    guard let titleLine = whiteLines.first(where: { $0.count * 10 >= unit * 15 && $0.count * 10 <= unit * 35 }) else { matchFailure = "step 7"; return nil }
    let titlePieces = glyphPieces(pixels, white: true, x: titleSpan, line: titleLine)
    guard titlePieces.count >= 10, let titleUnit = median(titlePieces.map { $0.height }) else { matchFailure = "step 8"; return nil }
    let title = GlyphRun(pieces: titlePieces, top: median(titlePieces.map { $0.y0 }) ?? titleLine.lowerBound, unit: titleUnit)

    let width = CGFloat(pixels.width), height = CGFloat(pixels.height)
    let bottom = lines[14].upperBound
    let box = CGRect(x: CGFloat(panel.lowerBound + wide * 12 / 100) / width, y: 1 - CGFloat(bottom) / height,
                     width: CGFloat(wide * 85 / 100) / width, height: CGFloat(bottom - titleLine.lowerBound) / height)
    return PanelGlyphs(table: table, footer: footer, title: title, box: box)
}

/// A glyph as the pixels it inks, at the size the game drew it: a window of rows that starts a
/// quarter of a digit above the line's top (brackets rise that far) and runs to three quarters
/// below a digit's foot (tails of "q" and "Q"), by the glyph's own width. Where it sits in that
/// window is what tells "s" from "S" and a point from anything else.
struct GlyphShape: Codable, Hashable {
    var width: Int
    var rows: Int
    var ink: [UInt8] // one byte a pixel, row by row: 1 for ink

    init(_ pixels: Pixels, _ piece: Piece, in run: GlyphRun, white: Bool) {
        width = piece.width
        rows = run.unit * 2
        ink = [UInt8](repeating: 0, count: width * rows)
        let first = run.top - run.unit / 4
        for row in 0..<rows {
            let y = first + row
            guard y >= 0, y < pixels.height else { continue }
            for x in piece.x0..<piece.x1 where pixels.isInk(x, y, white: white) { ink[row * width + x - piece.x0] = 1 }
        }
    }

    // Stored as hexadecimal, four pixels a digit, so the templates file stays small.
    enum CodingKeys: String, CodingKey { case width, rows, ink }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        width = try values.decode(Int.self, forKey: .width)
        rows = try values.decode(Int.self, forKey: .rows)
        let packed = try values.decode(String.self, forKey: .ink)
        var bits: [UInt8] = []
        bits.reserveCapacity(packed.count * 4)
        for digit in packed {
            let nibble = UInt8(digit.hexDigitValue ?? 0)
            bits += [(nibble >> 3) & 1, (nibble >> 2) & 1, (nibble >> 1) & 1, nibble & 1]
        }
        ink = Array(bits.prefix(width * rows)) + [UInt8](repeating: 0, count: max(0, width * rows - bits.count))
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(width, forKey: .width)
        try values.encode(rows, forKey: .rows)
        var packed = ""
        for start in stride(from: 0, to: ink.count, by: 4) {
            var nibble = 0
            for offset in 0..<4 { nibble = nibble << 1 | (start + offset < ink.count ? Int(ink[start + offset]) : 0) }
            packed += String(nibble, radix: 16)
        }
        try values.encode(packed, forKey: .ink)
    }
}

/// One way the game was seen to draw a character. A character has several: the game places text
/// at fractions of a pixel, so the same glyph lands on the pixel grid a few different ways.
struct GlyphTemplate: Codable {
    var character: String
    var shape: GlyphShape
    var samples: Int
}

struct GlyphTemplates: Codable {
    var values: [GlyphTemplate] = [] // the cyan of the table and the footer
    var title: [GlyphTemplate] = [] // the white of the title
    var stats: [GlyphTemplate] = [] // the cyan counts of the STATS tab, a lighter typeface

    init(values: [GlyphTemplate] = [], title: [GlyphTemplate] = [], stats: [GlyphTemplate] = []) {
        self.values = values
        self.title = title
        self.stats = stats
    }
    // A templates file written before the STATS set existed has no "stats" and still loads.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        values = try container.decodeIfPresent([GlyphTemplate].self, forKey: .values) ?? []
        title = try container.decodeIfPresent([GlyphTemplate].self, forKey: .title) ?? []
        stats = try container.decodeIfPresent([GlyphTemplate].self, forKey: .stats) ?? []
    }
}

/// glyph-templates.json sits beside this script; TOWER_TEMPLATES names another. A compiled copy
/// may be run from any folder, so the file is looked for beside the script as it was compiled,
/// beside the program itself, and in the current folder, in that order. A new one is written
/// beside the script if the script is there, else in the current folder.
let templatesPath: String = {
    if let named = environment["TOWER_TEMPLATES"] { return named }
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let folders = [source.deletingLastPathComponent().deletingLastPathComponent(), source,
                   Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(),
                   URL(fileURLWithPath: FileManager.default.currentDirectoryPath)].compactMap { $0 }
    let exists = { (folder: URL, name: String) in FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }
    let home = folders.first { exists($0, "glyph-templates.json") } ?? folders.first { exists($0, "Package.swift") } ?? folders[folders.count - 1]
    return home.appendingPathComponent("glyph-templates.json").path
}()
/// A glyph's pixels packed sixty-four to a word, so two can be compared a word at a time.
struct PackedGlyph {
    let character: String
    let shape: GlyphShape
    let words: [UInt64]
    let inked: Int

    init(_ shape: GlyphShape, character: String = "") {
        self.character = character
        self.shape = shape
        var packed = [UInt64](repeating: 0, count: (shape.ink.count + 63) / 64)
        var count = 0
        for (index, bit) in shape.ink.enumerated() where bit != 0 {
            packed[index / 64] |= 1 << UInt64(index % 64)
            count += 1
        }
        words = packed
        inked = count
    }
}

/// The templates of one colour, by glyph width and height of window: only those can match.
typealias TemplateIndex = [Int: [PackedGlyph]]
func indexed(_ templates: [GlyphTemplate]) -> TemplateIndex {
    var index: TemplateIndex = [:]
    for template in templates { index[template.shape.width * 1000 + template.shape.rows, default: []].append(PackedGlyph(template.shape, character: template.character)) }
    return index
}

var loadedTemplates: (values: TemplateIndex, title: TemplateIndex)? = nil
func glyphTemplates() -> (values: TemplateIndex, title: TemplateIndex) {
    if let ready = loadedTemplates { return ready }
    guard let data = FileManager.default.contents(atPath: templatesPath), let decoded = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else {
        fail("--reader match needs \(templatesPath). Build it with --build-templates <folder of read screenshots>.")
    }
    // Drawings learned from the vote in earlier runs sit in their own file beside the templates.
    if let more = FileManager.default.contents(atPath: learnedPath), let extra = try? JSONDecoder().decode(GlyphTemplates.self, from: more) { learned = extra }
    let ready = (indexed(decoded.values + learned.values), indexed(decoded.title + learned.title))
    statsIndex = indexed(decoded.stats + learned.stats)
    loadedTemplates = ready
    return ready
}
/// The STATS tab's drawings, loaded with the others.
var statsIndex: TemplateIndex = [:]

/// Writes the drawings learned so far beside the templates, while capturing.
func saveLearned() {
    guard learningPersists else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    if let data = try? encoder.encode(learned) { FileManager.default.createFile(atPath: learnedPath, contents: data) }
}

// Learning from the vote. A character's drawing depends on where it lands on the pixel grid, which
// depends on the characters before it, so new drawings keep turning up (the O suffix after its
// number changed width; a 6 in a mass that had never started with one). Under --reader auto each
// one costs a slow vote for as long as it stays on the panel. So when the vote has read a
// screenshot completely, any drawing the matcher was unsure of is noted with the character the
// vote gave it, and once the same drawing has been given the same character at two different waves
// it becomes a template. A drawing the matcher already took for some other character, closely, is
// never learned: that is a disagreement, not a new drawing.

/// Whether the matcher learns from the vote. Off with --no-learning.
var learningEnabled = true
/// Whether what is learned is also written to `learnedPath`. On while capturing; off when old
/// screenshots are read again, so a re-read never changes what a later capture knows.
var learningPersists = false
let learnedPath = (templatesPath as NSString).deletingPathExtension + ".learned.json"
var learned = GlyphTemplates()
/// Drawings waiting to be learned: the character the vote gave each, and the waves it gave it at.
var noted: [Bool: [GlyphShape: [String: Set<Int>]]] = [false: [:], true: [:]]
var learnedCount = 0

func learnFromVote(_ image: CGImage, _ voted: Reading) {
    guard learningEnabled, voted.complete, let tier = voted.tier, let wave = voted.panelWave,
          let pixels = Pixels(image), let glyphs = panelGlyphs(pixels) else { return }
    _ = glyphTemplates()
    var fresh: [String] = []
    var notedNow: [String] = []
    var seenHere: Set<GlyphShape> = []
    func learn(_ run: GlyphRun, _ truth: String, white: Bool) {
        // Glyphs that touch come out as one piece, and then there is no telling which is which.
        guard run.pieces.count == truth.count else { return }
        for (piece, letter) in zip(run.pieces, truth) {
            let character = String(letter)
            let shape = GlyphShape(pixels, piece, in: run, white: white)
            let match = nearest(shape, in: white ? loadedTemplates!.title : loadedTemplates!.values)
            if match.character == character, match.distance <= glyphMaxDistance, match.margin >= glyphMinMargin { continue }
            guard match.character == character || match.distance > glyphMaxDistance, seenHere.insert(shape).inserted else { continue }
            // Several looks fall in one wave and show the same panel, so they are one sighting.
            let firstThisWave = noted[white]![shape, default: [:]][character, default: []].insert(wave).inserted
            guard let votes = noted[white]![shape], votes.count == 1, votes[character]!.count >= 2 else {
                if firstThisWave { notedNow.append(character) }
                continue
            }
            noted[white]![shape] = nil
            let key = shape.width * 1000 + shape.rows
            if white {
                loadedTemplates!.title[key, default: []].append(PackedGlyph(shape, character: character))
                learned.title.append(GlyphTemplate(character: character, shape: shape, samples: 2))
            } else {
                loadedTemplates!.values[key, default: []].append(PackedGlyph(shape, character: character))
                learned.values.append(GlyphTemplate(character: character, shape: shape, samples: 2))
            }
            fresh.append(character)
        }
    }
    for (index, name) in enemyNames.enumerated() {
        guard let values = voted.enemies[name], values.count == columnNames.count else { continue }
        for column in columnNames.indices { learn(glyphs.table[index][column], values[column], white: false) }
    }
    if let active = voted.activeEnemies, let rate = voted.spawnRate { learn(glyphs.footer[0], "\(active)(\(rate))", white: false) }
    if let skips = voted.attackSkips { learn(glyphs.footer[1], String(skips), white: false) }
    if let skips = voted.healthSkips { learn(glyphs.footer[2], String(skips), white: false) }
    learn(glyphs.title, "Tier\(tier)-Wave\(wave)", white: true)
    sayNoted(notedNow, wave: wave, what: "WAVE INFO")
    guard !fresh.isEmpty else { return }
    learnedCount += fresh.count
    saveLearned()
    print(paint("          + the matcher learned \(fresh.count) new drawing\(fresh.count == 1 ? "" : "s"): \(fresh.joined(separator: " "))", .dim))
}

/// Drawings the vote has named once and that wait for a second wave to name them the same.
var waitingDrawings: Int { noted[false]!.count + noted[true]!.count + notedStats.count }

/// Says which unknown drawings a vote has just put a name to. One is learned only when a second
/// wave gives it the same name, so this is the step between "read by vote" and "learned".
func sayNoted(_ characters: [String], wave: Int, what: String) {
    guard !characters.isEmpty else { return }
    print(paint("          · W\(wave) \(what) noted for training: \(characters.joined(separator: " "))  (\(waitingDrawings) drawing\(waitingDrawings == 1 ? "" : "s") waiting for a second wave)", .dim))
}

/// How far off the best template may be, and how much better than the best template of any other
/// character it must be, for a glyph to be taken as read. Nearly every glyph matches a stored
/// drawing pixel for pixel, and of those that do not almost all are within 0.04. The limit has to
/// stay well under 0.10: that is how close a character the templates had never seen (the O
/// suffix) came to one they had (Q).
let glyphMaxDistance: Float = 0.06
let glyphMinMargin: Float = 0.05

/// The character a glyph is, how far it is from the nearest template, and how much further the
/// nearest template of a different character is.
func nearest(_ shape: GlyphShape, in templates: TemplateIndex, exactSizeOnly: Bool = false) -> (character: String, distance: Float, margin: Float) {
    var best: (character: String, distance: Float) = ("?", .infinity)
    var byCharacter: [String: Float] = [:]
    func consider(_ character: String, _ distance: Float) {
        if distance < byCharacter[character] ?? .infinity { byCharacter[character] = distance }
        if distance < best.distance { best = (character, distance) }
    }
    let glyph = PackedGlyph(shape)
    for template in templates[shape.width * 1000 + shape.rows] ?? [] {
        var differ = 0
        for index in glyph.words.indices { differ += (glyph.words[index] ^ template.words[index]).nonzeroBitCount }
        consider(template.character, Float(differ) / Float(max(1, max(glyph.inked, template.inked))))
    }
    if best.distance > glyphMaxDistance, !exactSizeOnly {
        // Nothing of exactly this size is close. The same glyph can come out a pixel wider or
        // narrower, or in a window a few rows taller, so templates of nearly this size are tried
        // too, slid a pixel either way.
        for (key, group) in templates {
            let width = key / 1000, rows = key % 1000
            guard abs(width - shape.width) <= 1, abs(rows - shape.rows) <= 4, key != shape.width * 1000 + shape.rows else { continue }
            for template in group {
                for shift in -1...1 {
                    var differ = 0
                    for row in 0..<max(rows, shape.rows) {
                        for x in -1..<(max(width, shape.width) + 1) {
                            let own = row < shape.rows && x >= 0 && x < shape.width ? shape.ink[row * shape.width + x] : 0
                            let tx = x - shift
                            let other = row < rows && tx >= 0 && tx < width ? template.shape.ink[row * width + tx] : 0
                            if own != other { differ += 1 }
                        }
                    }
                    consider(template.character, Float(differ) / Float(max(1, max(glyph.inked, template.inked))))
                }
            }
        }
    }
    let other = byCharacter.filter { $0.key != best.character }.values.min() ?? .infinity
    return (best.character, best.distance, other - best.distance)
}

/// The characters a run of glyphs spells, and whether every one was matched with confidence.
func spell(_ pixels: Pixels, _ run: GlyphRun, with templates: TemplateIndex, white: Bool) -> (text: String, sure: Bool) {
    var text = "", sure = true
    func take(_ piece: Piece, exactSizeOnly: Bool = false) -> (character: String, distance: Float, margin: Float) {
        nearest(GlyphShape(pixels, piece, in: run, white: white), in: templates, exactSizeOnly: exactSizeOnly)
    }
    for piece in run.pieces {
        var found = [take(piece)]
        if found[0].distance > glyphMaxDistance, piece.width > 6 {
            // Two glyphs set so close that no empty column parts them come out as one piece. Cut it
            // where both halves match best.
            var best: Float = .infinity
            for cut in (piece.x0 + 3)..<(piece.x1 - 3) {
                let left = take(Piece(x0: piece.x0, x1: cut, y0: piece.y0, y1: piece.y1), exactSizeOnly: true)
                guard left.distance <= glyphMaxDistance else { continue }
                let right = take(Piece(x0: cut, x1: piece.x1, y0: piece.y0, y1: piece.y1), exactSizeOnly: true)
                if max(left.distance, right.distance) < best {
                    best = max(left.distance, right.distance)
                    found = [left, right]
                }
            }
        }
        for glyph in found {
            if environment["TOWER_MATCH_GLYPHS"] != nil { print("glyph \(glyph.character) \(glyph.distance) \(glyph.margin) w\(piece.width)") }
            text += glyph.character
            if glyph.distance > glyphMaxDistance || glyph.margin < glyphMinMargin { sure = false }
        }
    }
    return (text, sure)
}

/// How many readings each reader gave under --reader auto.
var readerCounts = (match: 0, vote: 0)

/// Whether --reader auto can use the matcher. Without the templates file it reads by vote alone.
let matcherAvailable: Bool = {
    if FileManager.default.fileExists(atPath: templatesPath) { return true }
    print(warning("\(templatesPath) is missing, so --reader auto will read by vote only."))
    return false
}()

/// The panel in a screenshot, read by matching glyphs.
func matchPanel(_ image: CGImage) -> Reading {
    var reading = Reading()
    reading.reader = "match"
    guard let pixels = Pixels(image), let glyphs = panelGlyphs(pixels) else {
        if environment["TOWER_MATCH_DEBUG"] != nil { FileHandle.standardError.write("no layout: \(matchFailure)\n".data(using: .utf8)!) }
        return reading
    }
    let templates = glyphTemplates()
    func value(_ run: GlyphRun, _ name: String) -> String {
        let spelled = spell(pixels, run, with: templates.values, white: false)
        if !spelled.sure { reading.unsettled.append(name) }
        return spelled.text
    }
    for (index, row) in glyphs.table.enumerated() {
        let name = enemyNames[index]
        reading.enemies[name] = row.enumerated().map { value($1, "\(name) \(columnNames[$0])") }
    }
    if let m = firstMatch(#"^(\d+)\((\d+)\)$"#, in: value(glyphs.footer[0], "spawn rate")) {
        reading.activeEnemies = Int(m[1])
        reading.spawnRate = Int(m[2])
    }
    reading.attackSkips = Int(value(glyphs.footer[1], "attack skips"))
    reading.healthSkips = Int(value(glyphs.footer[2], "health skips"))
    // "Tier 1 – Wave 5628" has no gaps once cut into glyphs: "Tier1-Wave5628".
    let title = spell(pixels, glyphs.title, with: templates.title, white: true)
    if let m = firstMatch(#"^Tier(\d+)-Wave(\d+)$"#, in: title.text) {
        reading.tier = Int(m[1])
        reading.panelWave = Int(m[2])
    }
    if !title.sure { reading.unsettled.append("wave") }
    if environment["TOWER_MATCH_DEBUG"] != nil {
        FileHandle.standardError.write("title \(title.text) pieces \(glyphs.title.pieces.map { "\($0.x0)+\($0.width)x\($0.height)@\($0.y0)" }) top \(glyphs.title.top) unit \(glyphs.title.unit)\n".data(using: .utf8)!)
    }
    reading.panelBox = glyphs.box
    guard repairsEnabled else { return reading }
    reading.settleSuffixCase()
    if crossChecksEnabled, enemyNames.allSatisfy({ rowIsWellFormed(reading.enemies[$0] ?? []) }), !reading.cellsAgree { reading.settleRepeatedCells() }
    reading.settleBySequence()
    return reading
}

/// --build-templates: cuts every glyph out of a folder of screenshots whose values are known (its
/// reread.jsonl or readings.jsonl) and averages them per character.
func buildTemplates(from folder: String) {
    let source = ["reread.jsonl", "readings.jsonl"].map { "\(folder)/\($0)" }.first { FileManager.default.fileExists(atPath: $0) }
    guard let path = source, let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("no reread.jsonl or readings.jsonl in \(folder)") }
    var seen: [Bool: [GlyphShape: [String: Int]]] = [false: [:], true: [:]]
    func learn(_ character: String, _ shape: GlyphShape, white: Bool) {
        seen[white]![shape, default: [:]][character, default: 0] += 1
    }
    var used = 0, notFound = 0, miscounted = 0, cells = 0
    for line in text.split(separator: "\n") {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], object["complete"] as? Bool == true,
              let file = object["file"] as? String, let enemies = object["enemies"] as? [String: [String: String]],
              let tier = object["tier"] as? Int, let wave = object["panelWave"] as? Int,
              let image = loadImage("\(folder)/\((file as NSString).lastPathComponent)"), let pixels = Pixels(image) else { continue }
        guard let glyphs = panelGlyphs(pixels) else { notFound += 1; continue }
        used += 1
        func learnRun(_ run: GlyphRun, _ truth: String, white: Bool) {
            cells += 1
            guard run.pieces.count == truth.count else {
                miscounted += 1
                if environment["TOWER_MATCH_DEBUG"] != nil { print("miscounted \(truth) pieces \(run.pieces.map { $0.width })") }
                return
            }
            for (piece, character) in zip(run.pieces, truth) { learn(String(character), GlyphShape(pixels, piece, in: run, white: white), white: white) }
        }
        for (index, name) in enemyNames.enumerated() {
            for (column, key) in columnNames.enumerated() {
                if let truth = enemies[name]?[key] { learnRun(glyphs.table[index][column], truth, white: false) }
            }
        }
        if let active = object["activeEnemies"] as? Int, let rate = object["spawnRate"] as? Int { learnRun(glyphs.footer[0], "\(active)(\(rate))", white: false) }
        if let skips = object["attackSkips"] as? Int { learnRun(glyphs.footer[1], String(skips), white: false) }
        if let skips = object["healthSkips"] as? Int { learnRun(glyphs.footer[2], String(skips), white: false) }
        learnRun(glyphs.title, "Tier\(tier)-Wave\(wave)", white: true)
    }
    // Each distinct drawing goes to the character it was labelled with most often. A value's
    // drawing seen only once could be a wrong label in the folder's readings, so those are left out.
    var conflicts = 0
    func collected(_ white: Bool) -> [GlyphTemplate] {
        var templates: [GlyphTemplate] = []
        for (shape, labels) in seen[white]! {
            let total = labels.values.reduce(0, +)
            // The title is seen once a screenshot, so its drawings are too few to drop any.
            guard let top = labels.max(by: { $0.value < $1.value }), total >= (white ? 1 : 2) else { continue }
            if labels.count > 1 { conflicts += 1 }
            templates.append(GlyphTemplate(character: top.key, shape: shape, samples: total))
        }
        return templates.sorted { a, b in
            if a.character != b.character { return a.character < b.character }
            if a.samples != b.samples { return a.samples > b.samples }
            return a.shape.ink.lexicographicallyPrecedes(b.shape.ink)
        }
    }
    // The STATS set is built apart (--build-stats-templates); what the file already has is kept.
    let kept = FileManager.default.contents(atPath: templatesPath).flatMap { try? JSONDecoder().decode(GlyphTemplates.self, from: $0) }?.stats ?? []
    let templates = GlyphTemplates(values: collected(false), title: collected(true), stats: kept)
    func summary(_ list: [GlyphTemplate]) -> String {
        Dictionary(grouping: list, by: { $0.character }).sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value.count)" }.joined(separator: " ")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(templates) else { fail("could not encode the templates") }
    guard FileManager.default.createFile(atPath: templatesPath, contents: data) else { fail("could not write \(templatesPath)") }
    print("Read \(used) screenshots (\(notFound) with no panel found); \(cells) values, \(miscounted) skipped because the glyph count did not match.")
    print("drawings kept per character, values: " + summary(templates.values))
    print("drawings kept per character, title:  " + summary(templates.title))
    print("\(conflicts) drawings were labelled as more than one character.")
    print("Wrote \(templatesPath).")
}

// MARK: - Reading the STATS tab
//
// The modal's second tab, STATS, has a "Total Enemies" section: a running count of every enemy
// type. Reading it each wave gives what the battle record only gives once, when the run ends.

let statNames = ["Total Enemies", "Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampires", "Rays", "Scatters",
                 "Saboteur", "Commander", "Overcharge", "Summoned Enemies"]
/// The rows that add up to Total Enemies. Summoned Enemies are counted apart.
let statParts = Array(statNames[1...12])

/// What the Total Enemies section showed, each row as it was written: "4329", "0", "1.00K".
struct StatsReading {
    var tier: Int? = nil
    var wave: Int? = nil
    var texts: [String: String] = [:]

    func value(_ name: String) -> Double? { texts[name].flatMap(panelAmount) }
    /// Total Enemies less the type rows, when every one of them read as a whole number.
    var untyped: Double? {
        guard let total = value("Total Enemies"), statParts.allSatisfy({ value($0) != nil }),
              (["Total Enemies"] + statParts).allSatisfy({ firstMatch(#"^\d+$"#, in: texts[$0]!) != nil }) else { return nil }
        return total - statParts.reduce(0.0) { $0 + value($1)! }
    }
    /// Every row read as a number, and the type rows, with the battle's untyped enemies, add up
    /// to Total Enemies. Whole numbers must add up exactly; a row the game abbreviates ("1.31M")
    /// can only be held to its last digit.
    var complete: Bool {
        guard wave != nil, statNames.allSatisfy({ value($0) != nil }), let total = value("Total Enemies") else { return false }
        if let untyped = untyped { return untyped == statsUntyped }
        let sum = statParts.reduce(0.0) { $0 + value($1)! } + statsUntyped
        return abs(sum - total) <= max(1, total * 0.01)
    }
}

/// Enemies in this battle's Total Enemies that are in none of its type rows.
///
/// The type rows add up to the total until a Scatter is destroyed. On the Tier 1 run read to wave
/// 1003 the first Scatter left the total 28 above the rows for the rest of the run, and the battle
/// record showed the same 28. So the sum check allows for this many. It only ever moves when the
/// Scatters row has risen, and then only once two separate looks agree on the new figure: the
/// counts move between looks, a misread digit does not keep the same gap.
var statsUntyped = 0.0
/// A gap seen once and not yet confirmed, with the look it was seen on.
var statsUntypedSeen: (gap: Double, look: Int)? = nil
var statsLooks = 0

/// The last complete STATS reading, which a new one may not fall below, and the one waiting to go
/// into its wave's row of readings.jsonl.
var lastStats: StatsReading? = nil
var statsToWrite: StatsReading? = nil

/// A count as the tab writes it, with the recogniser's lookalikes put right: in a whole number an
/// O or D is a 0 and an l or I is a 1. An abbreviated count ("1.00K") is left as it is.
func repairCount(_ text: String) -> String {
    let bare = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
    guard firstMatch(#"^[0-9OoDlI]+$"#, in: bare) != nil else { return bare }
    return String(bare.map { c -> Character in "OoD".contains(c) ? "0" : ("lI".contains(c) ? "1" : c) })
}

/// Where each row's count is, cut into glyphs: the row is found by its label (which the recogniser
/// reads reliably) and the glyphs by their ink, in a band of pixel rows level with the label.
func statsCells(_ pixels: Pixels, words: [Word]) -> [String: GlyphRun] {
    func label(_ name: String) -> Word? {
        // The section's heading says "Total Enemies" too; the row is the one further left.
        words.filter { $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }.min { $0.box.minX < $1.box.minX }
    }
    let labels = statNames.compactMap { name in label(name).map { (name, $0) } }
    // The band is as tall as the shortest label read plus a little: a label with a tail ("Rays")
    // has a taller box, and rows are only about twice a label's height apart.
    guard let shortest = labels.map({ $0.1.box.height }).min() else { return [:] }
    let height = CGFloat(pixels.height), width = CGFloat(pixels.width), reach = shortest * 0.8
    var found: [(String, [Piece])] = []
    for (name, word) in labels {
        let band = max(0, Int((1 - word.box.midY - reach) * height))..<min(pixels.height, Int((1 - word.box.midY + reach) * height))
        let pieces = glyphPieces(pixels, white: false, x: Int(0.55 * width)..<Int(0.97 * width), line: band)
        if !pieces.isEmpty { found.append((name, pieces)) }
    }
    // A digit's height, the same in every row: the commonest height of all the glyphs.
    guard let unit = median(found.flatMap { $0.1 }.map { $0.height }) else { return [:] }
    var cells: [String: GlyphRun] = [:]
    for (name, pieces) in found {
        let top = pieces.filter { $0.height * 10 >= unit * 8 }.map { $0.y0 }.min() ?? pieces.map { $0.y0 }.min() ?? 0
        cells[name] = GlyphRun(pieces: pieces, top: top, unit: unit)
    }
    return cells
}

/// Drawings from the STATS tab waiting to be learned: the character each was given, and at which waves.
var notedStats: [GlyphShape: [String: Set<Int>]] = [:]
/// How many rows of the last STATS reading came from glyphs, of the rows it has.
var statsRowsByGlyph = 0
/// The rows of the last STATS reading that the glyph matcher could not read, so the vote did.
var statsVoteRows: [String] = []

/// The Total Enemies section in a screenshot of the STATS tab.
///
/// The labels and the title are read by the recogniser, which it does reliably. The counts are
/// matched glyph by glyph against stored drawings, as the Wave Info table is: the recogniser drops
/// a lone digit now and then (a "3" as surely as a "0"), and a count is right-aligned, so a lone
/// digit is drawn exactly like the last digit of a longer number and is covered by drawings learned
/// from those. A count whose glyphs are not all known falls back to what the recogniser read.
///
/// A reading stands only if every row is a number, the type rows add up to the total, and no
/// count is lower than the last time. Readings that pass teach the matcher the drawings it did not
/// know (see the learning notes above learnFromVote: the same two-wave rule applies).
func readStats(_ image: CGImage) -> StatsReading {
    var best = StatsReading()
    statsLooks += 1
    let look = statsLooks
    let pixels = Pixels(image)
    if matcherAvailable { _ = glyphTemplates() }
    defer { activePreparation = preparations[0] }
    for preparation in preparations {
        activePreparation = preparation
        var reading = StatsReading()
        let words = recognise(image)
        var read: [String: String] = [:] // what the recogniser gave for each row
        for row in groupIntoRows(words) {
            let text = row.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if reading.wave == nil, let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: text) {
                reading.tier = Int(m[1])
                reading.wave = Int(m[2])
            }
            guard let m = firstMatch(#"^(.*?)\s+([0-9OoDlI,.]+[KMBTq]?)$"#, in: text) else { continue }
            let label = m[1].trimmingCharacters(in: .whitespaces)
            guard let name = statNames.first(where: { $0.caseInsensitiveCompare(label) == .orderedSame }), read[name] == nil else { continue }
            let count = repairCount(m[2])
            if panelAmount(count) != nil { read[name] = count }
        }
        let cells = pixels.map { statsCells($0, words: words) } ?? [:]
        var byGlyph = 0
        var glyphRows: Set<String> = []
        for name in statNames {
            // By glyph, when every glyph of the count is a known drawing.
            if let pixels = pixels, let run = cells[name] {
                let spelled = spell(pixels, run, with: statsIndex, white: false)
                if spelled.sure, panelAmount(spelled.text) != nil {
                    reading.texts[name] = spelled.text
                    byGlyph += 1
                    glyphRows.insert(name)
                    continue
                }
            }
            if let text = read[name] { reading.texts[name] = text; continue }
            // A lone zero the recogniser dropped: a single glyph that is a ring, with ink at the
            // middle of each side and none at its centre. No other digit is.
            if let pixels = pixels, let run = cells[name], run.pieces.count == 1, let piece = run.pieces.first, piece.width >= 6, piece.height >= 8 {
                func ink(x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
                    let columns = (piece.x0 + Int(Double(piece.width - 1) * x.lowerBound))...(piece.x0 + Int(Double(piece.width - 1) * x.upperBound))
                    let rows = (piece.y0 + Int(Double(piece.height - 1) * y.lowerBound))...(piece.y0 + Int(Double(piece.height - 1) * y.upperBound))
                    return rows.contains { row in columns.contains { pixels.isInk($0, row, white: false) } }
                }
                if ink(x: 0.4...0.6, y: 0...0.2) && ink(x: 0.4...0.6, y: 0.8...1) && ink(x: 0...0.25, y: 0.4...0.6) && ink(x: 0.75...1, y: 0.4...0.6)
                    && !ink(x: 0.35...0.65, y: 0.25...0.75) {
                    reading.texts[name] = "0"
                    continue
                }
            }
            // Last, the recogniser shown just this row's cell.
            guard let word = words.filter({ $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }).min(by: { $0.box.minX < $1.box.minX }) else { continue }
            let tall = word.box.height
            let cell = CGRect(x: 0.55, y: word.box.midY - tall * 1.2, width: 0.42, height: tall * 2.4).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
                guard let text = recognise(image, region: cell, level: level).first?.text else { continue }
                let count = repairCount(text)
                if panelAmount(count) != nil { reading.texts[name] = count; break }
            }
        }
        // Counts only ever rise within a battle. A wave lower than the last one read is a new
        // battle, and there the counts start again.
        let sameBattle = lastStats.map { $0.tier == reading.tier && ($0.wave ?? 0) <= (reading.wave ?? 0) } ?? false
        if !sameBattle, lastStats != nil, reading.wave != nil, statsUntyped != 0 {
            statsUntyped = 0
            statsUntypedSeen = nil
        }
        // A Scatter has been destroyed since the last accepted reading and the total now stands
        // further above the type rows: take the new gap once a second look shows the same one.
        if let gap = reading.untyped, gap > statsUntyped, reading.wave != nil,
           let scatters = reading.value("Scatters"), scatters > (sameBattle ? lastStats!.value("Scatters") ?? 0 : 0) {
            if let seen = statsUntypedSeen, seen.gap == gap, seen.look != look {
                statsUntyped = gap
                statsUntypedSeen = nil
            } else if statsUntypedSeen?.gap != gap {
                statsUntypedSeen = (gap, look)
            }
        }
        let notFallen = !sameBattle || statNames.allSatisfy { (reading.value($0) ?? -1) >= (lastStats!.value($0) ?? 0) * 0.999 }
        if reading.complete, notFallen {
            statsRowsByGlyph = byGlyph
            statsVoteRows = statNames.filter { reading.texts[$0] != nil && !glyphRows.contains($0) }
            if let pixels = pixels { learnStats(pixels, cells, reading) }
            return reading
        }
        // One type row unread and everything else in place: the row can only be the total less
        // the others. That figure is not written into the reading (it would make the sum check
        // prove nothing), but it does say what the unread glyphs are, so they can be learned and
        // the row read by glyph from then on.
        let unread = statParts.filter { reading.texts[$0] == nil }
        if unread.count == 1, notFallen, let pixels = pixels, let total = reading.value("Total Enemies"), reading.wave != nil,
           firstMatch(#"^\d+$"#, in: reading.texts["Total Enemies"] ?? "") != nil {
            // (Not when the Scatters count has just moved: the untyped enemies may have moved with it.)
            let others = statParts.filter { $0 != unread[0] }.compactMap { reading.value($0) }.reduce(0, +) + statsUntyped
            let scattersSteady = unread[0] != "Scatters" && reading.value("Scatters") == (sameBattle ? lastStats!.value("Scatters") : 0)
            if total >= others, scattersSteady {
                var filled = reading
                filled.texts[unread[0]] = String(Int(total - others))
                learnStats(pixels, cells, filled, only: unread[0])
            }
        }
        if reading.texts.count > best.texts.count || best.wave == nil {
            best = reading
            statsRowsByGlyph = byGlyph
            statsVoteRows = statNames.filter { reading.texts[$0] != nil && !glyphRows.contains($0) }
        }
    }
    // Nothing passed every check. The best attempt goes back with its total taken out, so it
    // cannot be mistaken for a complete reading.
    if best.complete { best.texts["Total Enemies"] = nil }
    return best
}

/// Teaches the matcher the STATS drawings it did not know, from a reading that passed every check.
/// The total and the twelve types are covered by the sum check. Summoned Enemies is not, but it is
/// the only row with a point and a suffix ("2.08K"), so it teaches too; like every drawing, one of
/// its glyphs is only kept once two different waves have given it the same character.
func learnStats(_ pixels: Pixels, _ cells: [String: GlyphRun], _ reading: StatsReading, only: String? = nil) {
    guard learningEnabled, let wave = reading.wave else { return }
    var fresh: [String] = []
    var notedNow: [String] = []
    var seenHere: Set<GlyphShape> = []
    for name in statNames where only == nil || name == only {
        guard let run = cells[name], let text = reading.texts[name], run.pieces.count == text.count else { continue }
        for (piece, letter) in zip(run.pieces, text) {
            let character = String(letter)
            let shape = GlyphShape(pixels, piece, in: run, white: false)
            let match = nearest(shape, in: statsIndex)
            if match.character == character, match.distance <= glyphMaxDistance, match.margin >= glyphMinMargin { continue }
            guard match.character == character || match.distance > glyphMaxDistance, seenHere.insert(shape).inserted else { continue }
            let firstThisWave = notedStats[shape, default: [:]][character, default: []].insert(wave).inserted
            guard let votes = notedStats[shape], votes.count == 1, votes[character]!.count >= 2 else {
                if firstThisWave { notedNow.append(character) }
                continue
            }
            notedStats[shape] = nil
            statsIndex[shape.width * 1000 + shape.rows, default: []].append(PackedGlyph(shape, character: character))
            learned.stats.append(GlyphTemplate(character: character, shape: shape, samples: 2))
            fresh.append(character)
        }
    }
    sayNoted(notedNow, wave: wave, what: "STATS")
    guard !fresh.isEmpty else { return }
    learnedCount += fresh.count
    saveLearned()
    print(paint("          + the matcher learned \(fresh.count) new STATS drawing\(fresh.count == 1 ? "" : "s"): \(fresh.joined(separator: " "))", .dim))
}

/// --build-stats-templates: rebuilds the STATS set of the templates file from a folder's STATS
/// screenshots and the stats.csv (or reread-stats.csv) that says what each one shows. The Wave
/// Info sets in the file are left as they are.
func buildStatsTemplates(from folder: String) {
    let source = ["stats.csv", "reread-stats.csv"].map { "\(folder)/\($0)" }.first { FileManager.default.fileExists(atPath: $0) }
    guard let path = source, let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("no stats.csv or reread-stats.csv in \(folder)") }
    guard let data = FileManager.default.contents(atPath: templatesPath), var templates = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else {
        fail("\(templatesPath) is missing. Build it with --build-templates first.")
    }
    let lines = text.split(whereSeparator: { $0.isNewline }).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    guard let header = lines.first, let fileColumn = header.firstIndex(of: "file"), let completeColumn = header.firstIndex(of: "complete") else { fail("\(path) has no header") }
    var seen: [GlyphShape: [String: Int]] = [:]
    var used = 0, cellsUsed = 0, miscounted = 0
    for line in lines.dropFirst() where line.count == header.count && line[completeColumn] == "yes" {
        guard let image = loadImage("\(folder)/\(line[fileColumn])"), let pixels = Pixels(image) else { continue }
        let cells = statsCells(pixels, words: recognise(image))
        used += 1
        for name in statNames {
            guard let column = header.firstIndex(of: name.replacingOccurrences(of: " ", with: "")), let run = cells[name] else { continue }
            let truth = line[column]
            guard run.pieces.count == truth.count else { miscounted += 1; continue }
            cellsUsed += 1
            for (piece, letter) in zip(run.pieces, truth) {
                seen[GlyphShape(pixels, piece, in: run, white: false), default: [:]][String(letter), default: 0] += 1
            }
        }
    }
    var made: [GlyphTemplate] = []
    var conflicts = 0
    for (shape, labels) in seen {
        let total = labels.values.reduce(0, +)
        // Every label here comes from a reading whose rows added up, so a drawing seen once is kept.
        guard let top = labels.max(by: { $0.value < $1.value }), total >= 1 else { continue }
        if labels.count > 1 { conflicts += 1 }
        made.append(GlyphTemplate(character: top.key, shape: shape, samples: total))
    }
    templates.stats = made.sorted { a, b in
        if a.character != b.character { return a.character < b.character }
        if a.samples != b.samples { return a.samples > b.samples }
        return a.shape.ink.lexicographicallyPrecedes(b.shape.ink)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let out = try? encoder.encode(templates), FileManager.default.createFile(atPath: templatesPath, contents: out) else { fail("could not write \(templatesPath)") }
    let summary = Dictionary(grouping: templates.stats, by: { $0.character }).sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value.count)" }.joined(separator: " ")
    print("Read \(used) STATS screenshots; \(cellsUsed) counts, \(miscounted) skipped because the glyph count did not match.")
    print("STATS drawings kept per character: \(summary)")
    print("\(conflicts) drawings were labelled as more than one character. Wave Info sets unchanged: \(templates.values.count) and \(templates.title.count) drawings.")
    print("Wrote \(templatesPath).")
}

let statsCsvHeader = (["capturedAt", "file", "tier", "wave", "complete"] + statNames.map { $0.replacingOccurrences(of: " ", with: "") }).joined(separator: ",")
func statsCsvLine(_ stats: StatsReading, capturedAt: String, file: String) -> String {
    ([capturedAt, file, stats.tier.map(String.init) ?? "", stats.wave.map(String.init) ?? "", stats.complete ? "yes" : "no"]
        + statNames.map { stats.texts[$0] ?? "" }).joined(separator: ",")
}

func describe(_ stats: StatsReading) -> String {
    func count(_ name: String) -> String { stats.texts[name] ?? "?" }
    var line = "          " + paint("enemies", .dim) + " " + paint(count("Total Enemies"), .bold)
    line += paint("  Basic ", .dim) + count("Basic") + paint("  Fast ", .dim) + count("Fast") + paint("  Tank ", .dim) + count("Tank")
        + paint("  Ranged ", .dim) + count("Ranged") + paint("  Boss ", .dim) + count("Boss")
    for name in ["Protector", "Vampires", "Rays", "Scatters", "Saboteur", "Commander", "Overcharge"] where (stats.value(name) ?? 1) > 0 {
        line += paint("  \(name) ", .dim) + count(name)
    }
    line += paint("  summoned ", .dim) + count("Summoned Enemies")
    // How the counts were read: all by glyph, or some by the recogniser.
    line += paint(" │ ", .dim) + (statsRowsByGlyph >= stats.texts.count && !stats.texts.isEmpty ? paint("glyph", .dim) : paint("vote \(statsRowsByGlyph)/\(statNames.count) by glyph", .dim))
    if !stats.complete { line += "  " + paint("✗ incomplete read", .bold, .red) }
    return line
}

// MARK: - Output

func csvField(_ value: String) -> String {
    value.contains(",") || value.contains("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
}

let csvHeader = (["capturedAt", "file", "tier", "panelWave", "headerWave", "stale", "complete"]
    + enemyNames.map { "\($0.lowercased())Chance" }
    + ["basicHealth", "basicAttack", "rangedAttack", "basicSpeed", "basicMass", "activeEnemies", "spawnRate", "attackSkips", "healthSkips"])
    .joined(separator: ",")

func csvLine(_ reading: Reading, capturedAt: String, file: String) -> String {
    func text(_ value: Int?) -> String { value.map(String.init) ?? "" }
    func cell(_ name: String, _ index: Int) -> String {
        guard let values = reading.enemies[name], values.count > index else { return "" }
        return values[index]
    }
    let fields = [capturedAt, file, text(reading.tier), text(reading.panelWave), text(reading.headerWave),
                  reading.stale ? "yes" : "no", reading.complete ? "yes" : "no"]
        + enemyNames.map { cell($0, 0) }
        + [cell("Basic", 1), cell("Basic", 2), cell("Ranged", 2), cell("Basic", 3), cell("Basic", 4),
           text(reading.activeEnemies), text(reading.spawnRate), text(reading.attackSkips), text(reading.healthSkips)]
    return fields.map(csvField).joined(separator: ",")
}

func jsonLine(_ reading: Reading, capturedAt: String, file: String) -> String {
    var enemies: [String: [String: String]] = [:]
    for (name, values) in reading.enemies {
        var row: [String: String] = [:]
        for (index, value) in values.enumerated() where index < columnNames.count { row[columnNames[index]] = value }
        enemies[name] = row
    }
    var object: [String: Any] = ["capturedAt": capturedAt, "file": file, "stale": reading.stale, "complete": reading.complete, "enemies": enemies,
                                 "rowsFoundByPosition": reading.rowsFoundByPosition, "rowsReadAgain": reading.rowsReadAgain,
                                 "unsettled": reading.unsettled, "reader": reading.reader]
    if let stats = statsToWrite, stats.wave == reading.panelWave, stats.tier == reading.tier {
        object["stats"] = stats.texts
    }
    object["tier"] = reading.tier
    object["panelWave"] = reading.panelWave
    object["headerWave"] = reading.headerWave
    object["activeEnemies"] = reading.activeEnemies
    object["spawnRate"] = reading.spawnRate
    object["attackSkips"] = reading.attackSkips
    object["healthSkips"] = reading.healthSkips
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

func append(_ line: String, to path: String) {
    let data = (line + "\n").data(using: .utf8)!
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(data)
        handle.closeFile()
    } else {
        FileManager.default.createFile(atPath: path, contents: data)
    }
}

func describe(_ reading: Reading) -> String {
    guard reading.panelOpen else { return warning("Wave Info panel not found in the capture") }
    func chance(_ name: String) -> String { reading.enemies[name]?.first ?? "?" }
    // A zero chance is dimmed so the rows that matter stand out.
    func value(_ text: String, width: Int = 0) -> String {
        let padded = padLeft(text, width)
        return text == "0%" ? paint(padded, .dim) : padded
    }
    let separator = paint(" │ ", .dim)
    let ordinary = [("Basic", "Basic"), ("Fast", "Fast"), ("Tank", "Tank"), ("Ranged", "Ranged"), ("Prot", "Protector")]
        .map { paint($0.0, .dim) + " " + value(chance($0.1), width: 4) }.joined(separator: "  ")
    // The elite and fleet chances are part of what counts as a change, so they are shown too. The
    // three in each group are normally equal and are then shown once.
    func group(_ label: String, _ names: [String]) -> String {
        let chances = names.map(chance)
        let shown = Set(chances).count == 1 ? value(chances[0], width: 5) : chances.map { value($0) }.joined(separator: " / ")
        return paint(label, .dim) + " " + shown
    }
    let speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    var line = paint("T\(reading.tier!)", .bold, .cyan) + " " + paint("W" + padLeft(String(reading.panelWave!), 5), .bold)
    line += separator + ordinary
    line += separator + group("elites", ["Vampire", "Scatter", "Ray"])
    line += separator + group("fleets", ["Saboteur", "Commander", "Overcharge"])
    line += separator + paint("speed", .dim) + " " + padLeft(speed, 5)
    line += separator + paint("rate", .dim) + " " + padLeft(reading.spawnRate.map(String.init) ?? "?", 2)
    // Which reader gave this reading. Under --reader auto, "vote" marks one the matcher passed on.
    line += separator + (reading.reader == "match" ? paint("glyph", .dim) : paint("vote ", readerKind == "auto" ? .yellow : .dim))
    if !reading.complete { line += "  " + paint("✗ incomplete read", .bold, .red) }
    if reading.stale { line += "  " + paint("⚠ panel is stale: header shows \(reading.headerWave!)", .magenta) }
    return line
}

// MARK: - Modes

let options = parseOptions()

// Ctrl-C asks the loop to finish its current look and stop, so the last held reading is written
// and the closing totals are printed. A second Ctrl-C quits at once. (Under the dashboard the
// terminal hands Ctrl-C over as a key, and the dashboard sets the same flag.)
var stopRequested: sig_atomic_t = 0
func watchForInterrupt() {
    signal(SIGINT) { _ in
        if stopRequested != 0 { _exit(130) }
        stopRequested = 1
    }
}

if let folder = options.buildTemplates {
    buildTemplates(from: folder)
    exit(0)
}

if let folder = options.buildStatsTemplates {
    buildStatsTemplates(from: folder)
    exit(0)
}

if let file = options.ocrFile {
    guard let image = loadImage(file) else { fail("could not read \(file)") }
    let reading = readPanel(image)
    rememberReading(reading)
    if environment["TOWER_PANEL_DUMP"] != nil {
        for row in groupIntoRows(recognise(image)) { print(row.map { $0.text }.joined(separator: " ¦ ")) }
    }
    if let copy = environment["TOWER_CROP_TO"] {
        try? FileManager.default.removeItem(atPath: copy)
        try? FileManager.default.copyItem(atPath: file, toPath: copy)
        cropToPanel(copy, reading)
    }
    print(describe(reading))
    print(csvHeader)
    print(csvLine(reading, capturedAt: "-", file: file))
    print(jsonLine(reading, capturedAt: "-", file: file))
    exit(reading.complete ? 0 : 2)
}

if let dir = options.reread {
    let pictures = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".png") && $0 != "look.png" }.sorted()
    let files = pictures.filter { !$0.hasSuffix("-stats.png") }
    let statsFiles = pictures.filter { $0.hasSuffix("-stats.png") }
    guard !pictures.isEmpty else { fail("no .png files in \(dir)") }
    if !statsFiles.isEmpty {
        // Screenshots of the STATS tab, kept by --stats.
        let csv = "\(dir)/reread-stats.csv"
        try? FileManager.default.removeItem(atPath: csv)
        append(statsCsvHeader, to: csv)
        var incomplete = 0
        for file in statsFiles {
            guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); continue }
            let stats = readStats(image)
            if stats.complete { lastStats = stats } else { incomplete += 1 }
            append(statsCsvLine(stats, capturedAt: (file as NSString).deletingPathExtension, file: file), to: csv)
            print(paint("W" + padLeft(stats.wave.map(String.init) ?? "?", 5), .bold) + describe(stats).dropFirst(9))
        }
        print(paint("Read \(statsFiles.count) STATS screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(csv).")
        if files.isEmpty { exit(0) }
    }
    let csv = "\(dir)/reread.csv", json = "\(dir)/reread.jsonl"
    try? FileManager.default.removeItem(atPath: csv)
    try? FileManager.default.removeItem(atPath: json)
    append(csvHeader, to: csv)
    var incomplete = 0
    for file in files {
        guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); continue }
        let reading = readPanel(image)
        rememberReading(reading)
        let capturedAt = (file as NSString).deletingPathExtension
        append(csvLine(reading, capturedAt: capturedAt, file: file), to: csv)
        append(jsonLine(reading, capturedAt: capturedAt, file: file), to: json)
        if reading.panelOpen, !reading.complete { incomplete += 1 }
        print(timePrefix(capturedAt) + describe(reading))
    }
    print(paint("Read \(files.count) screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(csv).")
    if readerKind == "auto", matcherAvailable {
        print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote). New drawings learned: \(learnedCount) (not saved: this was a re-read).")
    }
    exit(0)
}

if options.whereMode {
    print("Move the mouse over a point in the game window. Ctrl-C to stop.")
    while true {
        guard let window = findWindow(owner: options.app) else {
            print("no window owned by \"\(options.app)\" is on screen")
            Thread.sleep(forTimeInterval: 1)
            continue
        }
        let mouse = CGEvent(source: nil)?.location ?? .zero
        let fx = (mouse.x - window.bounds.minX) / window.bounds.width
        let fy = (mouse.y - window.bounds.minY) / window.bounds.height
        print(String(format: "%.3f,%.3f%@", fx, fy, (0...1).contains(fx) && (0...1).contains(fy) ? "" : "   (outside the window)"))
        Thread.sleep(forTimeInterval: 1)
    }
}

// --replay: a finished run's readings, shown in the dashboard (or, with --render, drawn once as
// text). Nothing is captured and nothing is written.
if let folder = options.replay {
    let run = loadRun(folder)
    MainActor.assumeIsolated {
        dashboardModel.folder = folder
        dashboardModel.replaying = true
        // The run's own log, when it kept one, so its votes and training can be read back.
        if let log = try? String(contentsOfFile: "\(folder)/capture.log", encoding: .utf8) {
            for line in log.split(whereSeparator: \.isNewline) { dashboardModel.log(String(line)) }
        }
        if let first = run.first { dashboardModel.startedAt = first.wave.at }
    }
    if let size = options.render {
        MainActor.assumeIsolated {
            for step in run {
                if let stats = step.stats { dashboardModel.record(stats) }
                dashboardModel.record(step.wave)
            }
            for graph in 0..<6 {
                dashboardModel.graph = graph
                Swift.print(renderDashboard(width: size.width, height: size.height))
                Swift.print("")
            }
        }
        exit(0)
    }
    if options.plain {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        for step in run { emit(wave: step.wave, stats: step.stats, capturedAt: formatter.string(from: step.wave.at), stale: nil, learned: 0, waiting: 0) }
        exit(0)
    }
    outputView = .dashboard
    runUnderDashboard {
        print("Replaying \(folder)")
        print(paint("✓", .green) + " \(run.count) waves loaded")
        Thread.sleep(forTimeInterval: 0.8)
        // About a hundred waves a second, so a long run plays through in seconds. It stops the
        // way a capture does: the flag is seen, the closing line is said, and the screen is left.
        var shown = 0
        for step in run {
            if stopRequested != 0 { break }
            onMain {
                if let stats = step.stats { dashboardModel.record(stats) }
                dashboardModel.record(step.wave)
            }
            shown += 1
            Thread.sleep(forTimeInterval: 0.01)
        }
        while stopRequested == 0 { Thread.sleep(forTimeInterval: 0.1) }
        beginClosing()
        print(paint("Stopped.", .bold, .green) + " Replayed \(shown) of \(run.count) waves from \(folder).")
    }
}

watchForInterrupt()

let stamp: () -> String = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    return formatter.string(from: Date())
}

let outDir = options.outDir ?? "out/\(stamp())"
learningPersists = true
do { try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) } catch { fail("cannot create \(outDir): \(error)") }
let csvPath = "\(outDir)/readings.csv"
let jsonPath = "\(outDir)/readings.jsonl"
if !FileManager.default.fileExists(atPath: csvPath) { append(csvHeader, to: csvPath) }

let modeNote = (options.everyWave ? "one reading per wave, looking every \(options.interval)s" : "capturing every \(Int(options.interval))s")
    + ", read by the " + ["vote": "text recogniser (five-way vote)", "match": "glyph matcher",
                          "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!

/// Says what this run is.
func announce() {
    print(paint("Tower panel capture", .bold, .cyan))
    print("  " + paint("writing to", .dim) + " " + paint(outDir, .bold))
    print("  " + paint("mode", .dim) + "       " + (options.everyWave
        ? "one reading per wave, looking every \(options.interval)s"
        : "capturing every \(Int(options.interval))s"))
    print("  " + paint("reader", .dim) + "     " + ["vote": "text recogniser, five-way vote", "match": "glyph matcher",
                                                       "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!
        + (readerKind == "auto" && learningEnabled ? paint(" (and it learns from the vote)", .dim) : ""))
    if options.cropKept {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, cut down to the panel (about 0.7 MB each)")
    } else if options.keepAll {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, whole (about 1.3 MB each)")
    }
    if options.reopen != nil { print("  " + warning("--reopen is on: this will click in the game window before every capture.")) }
    print("  " + paint(outputView == .dashboard ? "q or Ctrl-C to stop" : "Ctrl-C to stop", .dim))
    print("")
}

// Getting ready. The first use of each reader is slow (the templates are a few megabytes, and the
// text recogniser loads its models on its first request), so both are done once here, and then one
// look at the game says whether there is anything to read. Nothing from this look is recorded.
func getReady() {
    guard !options.once else { return }
    print(paint("Getting ready…", .dim))
    fflush(stdout)
    let began = Date()
    if readerKind == "match" || (readerKind == "auto" && matcherAvailable) {
        let templates = glyphTemplates()
        print("  " + paint("✓", .green) + " glyph templates loaded (\(templates.values.values.reduce(0) { $0 + $1.count } + templates.title.values.reduce(0) { $0 + $1.count }) drawings)")
    }
    if readerKind != "match" {
        if let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let blank = context.makeImage() {
            _ = recognise(blank)
        }
        print("  " + paint("✓", .green) + " text recogniser loaded")
    }
    var state = warning("no window owned by \"\(options.app)\" is on screen yet. Waiting for it.")
    if let window = findWindow(owner: options.app) {
        let probe = "\(outDir)/ready-check.png"
        if options.reopen == nil, capture(window, to: probe), let image = loadImage(probe) {
            let reading = readPanel(image)
            readerCounts = (0, 0)
            if reading.panelOpen {
                state = "the Wave Info panel is showing: " + paint("Tier \(reading.tier!), wave \(reading.panelWave!)", .bold)
            } else {
                state = warning("the game window is found, but the Wave Info panel is not showing. Open it in the game.")
            }
        } else if options.reopen != nil {
            state = "the game window is found"
        } else {
            state = paint("✗ the game window is found but could not be captured. Check Screen Recording permission.", .bold, .red)
        }
        try? FileManager.default.removeItem(atPath: probe)
    }
    print("  " + state)
    print(paint("● Ready", .bold, .green) + paint(String(format: " after %.1fs.", Date().timeIntervalSince(began)), .dim)
        + (options.everyWave ? " Each wave is written below as it is read." : " Each capture is written below."))
    print("")
    fflush(stdout)
}

let deadline = options.hours.map { Date().addingTimeInterval($0 * 3600) }
var lastSignature: String? = nil
var previousUnkept: String? = nil // the last screenshot, if nothing has made it worth keeping yet
var count = 0
var missing = 0

/// What a reading is compared on, by name: every chance but the Boss's, and the spawn rate.
func watchedValues(_ reading: Reading) -> [(name: String, value: String)] {
    enemyNames.filter { $0 != "Boss" }.map { (name: $0, value: reading.enemies[$0]?.first ?? "?") }
        + [(name: "tier", value: reading.tier.map(String.init) ?? "?"), (name: "spawn rate", value: reading.spawnRate.map(String.init) ?? "?")]
}
var lastWatched: [(name: String, value: String)] = []

/// Writes one reading to the CSV and JSONL and decides whether its screenshot is kept.
func record(_ reading: Reading, capturedAt: String, path: String) {
    count += 1
    let changed = reading.panelOpen && reading.signature != lastSignature
    let sample = options.keepEvery > 0 && count % options.keepEvery == 1
    // Keep a changed reading and the one before it, so each step has a before and an after.
    // An incomplete read is kept too: the screenshot is then the only record.
    let keep = options.keepAll || changed || sample || (reading.panelOpen && !reading.complete)
    if changed, lastSignature != nil { previousUnkept = nil }
    if let stale = previousUnkept { try? FileManager.default.removeItem(atPath: stale) }
    previousUnkept = keep ? nil : path
    if keep, options.cropKept { cropToPanel(path, reading) }
    // Name what changed, so a misread cell can be told from a real step.
    var differences = ""
    if changed, count > 1, reading.panelOpen {
        let now = watchedValues(reading)
        differences = zip(lastWatched, now).filter { $0.value != $1.value }
            .map { "\($1.name) " + paint($0.value, .dim) + " → " + paint($1.value, .bold) }.joined(separator: ", ")
    }
    if reading.panelOpen {
        lastSignature = reading.signature
        lastWatched = watchedValues(reading)
    }

    let name = (path as NSString).lastPathComponent
    append(csvLine(reading, capturedAt: capturedAt, file: name), to: csvPath)
    append(jsonLine(reading, capturedAt: capturedAt, file: name), to: jsonPath)
    _ = differences
    guard reading.panelOpen else {
        print(timePrefix(capturedAt) + describe(reading))
        return
    }
    var stats: StatsRecord? = nil
    if let taken = statsToWrite, taken.wave == reading.panelWave, taken.tier == reading.tier { stats = statsRecord(taken, byGlyph: statsWasByGlyph) }
    emit(wave: waveRecord(reading), stats: stats, capturedAt: capturedAt, stale: reading.stale ? reading.headerWave : nil, learned: learnedCount, waiting: waitingDrawings)
}

/// A reading as the dashboard and the log take it: the chances as numbers, and the few other
/// values they show.
func waveRecord(_ reading: Reading) -> WaveRecord {
    var record = WaveRecord(tier: reading.tier ?? 0, wave: reading.panelWave ?? 0)
    for name in enemyNames {
        if let text = reading.enemies[name]?.first, text.hasSuffix("%"), let value = Double(text.dropLast()) { record.chances[name] = value }
    }
    record.speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    record.health = reading.enemies["Basic"].flatMap { $0.count > 1 ? $0[1] : nil }
    record.attack = reading.enemies["Basic"].flatMap { $0.count > 2 ? $0[2] : nil }
    record.spawnRate = reading.spawnRate
    record.attackSkips = reading.attackSkips
    record.healthSkips = reading.healthSkips
    record.activeEnemies = reading.activeEnemies
    record.complete = reading.complete
    record.reader = reading.reader == "match" ? "glyph" : "vote"
    return record
}

/// Whether the last STATS reading was read wholly by glyph.
var statsWasByGlyph = true

func statsRecord(_ stats: StatsReading, byGlyph: Bool) -> StatsRecord {
    var record = StatsRecord(wave: stats.wave ?? 0, complete: stats.complete, byGlyph: byGlyph)
    for (name, text) in stats.texts {
        if firstMatch(#"^\d+$"#, in: text) != nil, let value = Double(text) { record.counts[name] = value } else { record.texts[name] = text }
    }
    return record
}

// --every-wave state: the wave being watched, whether a complete reading of it is written, and
// the best incomplete reading of it so far, held back in case a later look reads it completely.
var watchedWave: (tier: Int, wave: Int)? = nil
var watchedWaveWritten = false
var heldIncomplete: (reading: Reading, capturedAt: String, path: String)? = nil

func flushHeld() {
    if let held = heldIncomplete { record(held.reading, capturedAt: held.capturedAt, path: held.path) }
    heldIncomplete = nil
}

/// One reading per wave: the first complete read of each wave is written, and every later look at
/// the same wave is discarded. A wave that never reads completely is written as incomplete.
func recordOncePerWave(_ reading: Reading, capturedAt: String, path: String) {
    guard reading.panelOpen, let tier = reading.tier, let wave = reading.panelWave else {
        try? FileManager.default.removeItem(atPath: path)
        return
    }
    if watchedWave == nil || watchedWave!.tier != tier || watchedWave!.wave != wave {
        flushHeld()
        watchedWave = (tier, wave)
        watchedWaveWritten = false
    }
    if watchedWaveWritten {
        try? FileManager.default.removeItem(atPath: path)
    } else if reading.complete {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = nil
        record(reading, capturedAt: capturedAt, path: path)
        watchedWaveWritten = true
    } else {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = (reading, capturedAt, path)
    }
}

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
    var title: Word? { word(#"^Tier\s*\d+\s*[-–—]\s*Wave\s*\d+$"#) }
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

let lookPath = "\(outDir)/look.png"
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
        if Date().timeIntervalSince(escapeHeldSince!) >= 1, stopRequested == 0 {
            print(warning("Escape held: stopping."))
            stopRequested = 1
        }
    } else {
        escapeHeldSince = nil
    }
    if clickMode == .screen, stopRequested == 0, let pointer = CGEvent(source: nil)?.location, pointer.x < 3, pointer.y < 3 {
        print(warning("pointer in the top-left corner: stopping."))
        stopRequested = 1
    }
}

/// Waits, watching for a request to stop.
func pause(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        pollStop()
        Thread.sleep(forTimeInterval: 0.05)
    } while Date() < end && stopRequested == 0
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
    while stopRequested == 0, Date().timeIntervalSince(stillSince) < 3 {
        pause(0.1)
        guard let pointer = CGEvent(source: nil)?.location else { break }
        if hypot(pointer.x - now.x, pointer.y - now.y) > 2 { now = pointer; stillSince = Date() }
    }
}

func tap(_ point: CGPoint, wait: Double = 0.4) {
    yieldToUser()
    guard stopRequested == 0 else { return }
    click(at: point)
    if clickMode == .screen { pointerLeftAt = point }
    pause(wait)
}

/// A slow drag, as a finger would scroll a list: press, move in steps, hold so it does not fling, lift.
func drag(from start: CGPoint, to end: CGPoint) {
    yieldToUser()
    guard stopRequested == 0 else { return }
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
    flushHeld()
    try? FileManager.default.removeItem(atPath: lookPath)
    print(paint("Stopped.", .bold, .green) + " Readings are in \(csvPath)" + (options.stats ? ", enemy totals in \(statsCsvPath)." : "."))
    if readerKind == "auto", matcherAvailable {
        print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote)."
            + (learnedCount > 0 ? " New drawings learned: \(learnedCount), saved in \(learnedPath)." : ""))
    }
    endProgram(0)
}

func say(_ text: String) {
    print("  " + text)
    fflush(stdout)
}

/// Looks, and while the screen is not yet as it should be, acts and looks again.
func bring(_ what: String, tries: Int = 8, until done: (Look) -> Bool, by act: (Look) -> Bool) -> Look {
    for _ in 0..<tries {
        pollStop()
        guard stopRequested == 0 else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if done(seen) { return seen }
        if !act(seen) { Thread.sleep(forTimeInterval: 0.5) }
    }
    fail("--stats could not \(what). The game is left as it is. Check that its window is visible and nothing covers it.")
}

/// Clicks the minus or plus button until the speed reads `target`. The modal must be closed: it
/// covers the speed control.
/// How much one click on "+" or "-" changes the speed, once a click has shown it.
var speedStep: Double? = nil

func setSpeed(_ target: Double) {
    var stuck = 0, last: Double? = nil
    for _ in 0..<40 {
        pollStop()
        guard stopRequested == 0 else { stopNow() }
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

func openModal() -> Look {
    bring("open the Wave Info modal by clicking the Tier / Wave tile", until: { $0.modalOpen }) { seen in
        guard let tile = seen.tile else { return false }
        tap(seen.point(tile))
        return true
    }
}

func closeModal() {
    _ = bring("close the modal", until: { !$0.modalOpen }) { seen in
        guard let title = seen.title else { return false }
        // The X is a third of the window to the right of the title's middle and sits a little
        // higher than the title's own middle line.
        tap(seen.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012))
        return true
    }
}

func showWaveInfo() {
    _ = bring("switch to the WAVE INFO tab", until: { $0.onWaveInfo }) { seen in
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
func showStats() -> Look {
    var same = 0, before = ""
    for _ in 0..<45 {
        pollStop()
        guard stopRequested == 0 else { stopNow() }
        guard let seen = look() else { Thread.sleep(forTimeInterval: 0.5); continue }
        if !seen.modalOpen {
            _ = openModal()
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
    fail("--stats could not find the Total Enemies section on the STATS tab. Scroll to it by hand and start again with --no-setup.")
}

let statsCsvPath = "\(outDir)/stats.csv"

/// Cuts a kept STATS screenshot down to the modal, as --save-all does for WAVE INFO.
func cropToModal(_ path: String, _ seen: Look) {
    guard let title = seen.title, let last = seen.statRow("Summoned Enemies") ?? seen.words.min(by: { $0.box.minY < $1.box.minY }) else { return }
    let width = CGFloat(seen.image.width), height = CGFloat(seen.image.height)
    let box = CGRect(x: 0.17, y: last.box.minY - 0.04, width: 0.70, height: title.box.maxY - last.box.minY + 0.07)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    let pixels = CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height).integral
    guard let cropped = seen.image.cropping(to: pixels),
          let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, cropped, nil)
    CGImageDestinationFinalize(destination)
}

/// Switches to STATS, reads Total Enemies, and switches back.
func takeStats() {
    var stats = StatsReading()
    var seen = showStats()
    for attempt in 0..<3 {
        stats = readStats(seen.image)
        if stats.complete { break }
        Thread.sleep(forTimeInterval: 0.3)
        if attempt < 2 { seen = showStats() }
    }
    let capturedAt = stamp()
    let name = "\(capturedAt)-\(String(format: "%03d", Int(Date().timeIntervalSince1970 * 1000) % 1000))-stats.png"
    if options.keepAll || !stats.complete {
        try? FileManager.default.copyItem(atPath: lookPath, toPath: "\(outDir)/\(name)")
        if options.cropKept { cropToModal("\(outDir)/\(name)", seen) }
    }
    if !FileManager.default.fileExists(atPath: statsCsvPath) { append(statsCsvHeader, to: statsCsvPath) }
    append(statsCsvLine(stats, capturedAt: capturedAt, file: name), to: statsCsvPath)
    statsWasByGlyph = statsRowsByGlyph >= stats.texts.count && !stats.texts.isEmpty
    if stats.complete, !statsVoteRows.isEmpty {
        print(paint("          · W\(stats.wave ?? 0) STATS read by vote: \(statsVoteRows.joined(separator: ", "))  (\(statNames.count - statsVoteRows.count) of \(statNames.count) rows by glyph)", .yellow))
    }
    if stats.complete {
        lastStats = stats
        statsToWrite = stats
    } else {
        // A complete reading goes out with its wave; an incomplete one is reported here.
        var record = statsRecord(stats, byGlyph: statsWasByGlyph)
        record.complete = false
        emitIncomplete(stats: record, detail: stripColor(describe(stats)).trimmingCharacters(in: .whitespaces))
    }
    showWaveInfo()
}

/// The user's set-up: pause, open the modal, find Total Enemies on STATS, close, set the speed,
/// open again on WAVE INFO.
func setUpForStats() {
    print(paint("Setting the game up…", .dim))
    fflush(stdout)
    if pausedAfter != nil { say(paint("✓", .green) + " pause sent as soon as the battle was seen") }
    if let seen = look(), seen.modalOpen { closeModal() }
    setSpeed(0)
    let opened = openModal()
    say(paint("✓", .green) + " modal open")
    // Say which wave the game was caught at, so a late start shows here and not later in the data.
    if let title = opened.title, let m = firstMatch(#"Wave\s*(\d+)"#, in: title.text), let wave = Int(m[1]) {
        say(wave <= 1 ? paint("✓", .green) + " paused at wave \(wave)"
            : warning("paused at wave \(wave): waves 1 to \(wave - 1) of this battle were over before the script could pause it."))
    }
    _ = showStats()
    say(paint("✓", .green) + " STATS scrolled to Total Enemies")
    closeModal()
    setSpeed(options.gameSpeed)
    _ = openModal()
    showWaveInfo()
    say(paint("✓", .green) + " modal open on WAVE INFO")
    print("")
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

if options.statsProbe {
    probeForStats()
    exit(0)
}

if options.clickProbe {
    probeClicks()
    exit(0)
}

func runStats() -> Never {
    guard AXIsProcessTrusted() else {
        fail("--stats clicks in the game, which needs Accessibility permission for the app this runs from (System Settings > Privacy & Security > Accessibility).")
    }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil {
        fail("--stats cannot click in the background on this system (a function it relies on is missing). Run it with --foreground-clicks instead.")
    }
    if clickMode == .background {
        print("  " + paint("clicks", .dim) + "     in the background: the mouse is left alone and the game can sit behind other windows (not minimised)")
        print("  " + paint("to stop", .dim) + "    Ctrl-C here, or hold Escape for a second in any app")
    } else {
        print("  " + paint("clicks", .dim) + "     with the real mouse: keep the game window in front and uncovered")
        print("  " + paint("to stop", .dim) + "    hold Escape for a second, or push the pointer into the top-left corner of the screen.")
        print("             Moving the mouse makes the script hold off until it has been still for three seconds.")
    }
    print("")
    if !options.noSetup { setUpForStats() }
    var statsWave: Int? = nil
    var lost = 0
    while stopRequested == 0, deadline.map({ Date() < $0 }) ?? true {
        let started = Date()
        if let window = findWindow(owner: options.app) {
            let capturedAt = stamp()
            let path = "\(outDir)/\(capturedAt)-\(String(format: "%03d", Int(Date().timeIntervalSince1970 * 1000) % 1000)).png"
            if capture(window, to: path), let image = loadImage(path) {
                let reading = readPanel(image)
                if reading.panelOpen {
                    lost = 0
                    rememberReading(reading)
                    if let wave = reading.panelWave, wave != statsWave {
                        statsWave = wave
                        takeStats()
                    }
                    recordOncePerWave(reading, capturedAt: capturedAt, path: path)
                } else {
                    // The modal was closed, or was left on STATS. Put it back.
                    try? FileManager.default.removeItem(atPath: path)
                    lost += 1
                    if lost == 5 { print(timePrefix(capturedAt) + warning("the Wave Info table is not showing; trying to bring it back.")) }
                    if let seen = look() {
                        if !seen.modalOpen { _ = openModal() }
                        showWaveInfo()
                    }
                }
            }
        } else {
            print(timePrefix(stamp()) + warning("no window owned by \"\(options.app)\" is on screen"))
        }
        while stopRequested == 0, Date().timeIntervalSince(started) < options.interval { pause(0.1) }
    }
    stopNow()
}

func runLoop() {
  while stopRequested == 0, deadline.map({ Date() < $0 }) ?? true {
    let started = Date()
    if let window = findWindow(owner: options.app) {
        if let r = options.reopen {
            click(at: pointIn(window, fx: r[0], fy: r[1]))
            Thread.sleep(forTimeInterval: 0.6)
            click(at: pointIn(window, fx: r[2], fy: r[3]))
            Thread.sleep(forTimeInterval: 0.8)
        }
        // Milliseconds in the name: in --every-wave mode two captures can fall in one second.
        let capturedAt = stamp()
        let path = "\(outDir)/\(capturedAt)-\(String(format: "%03d", Int(Date().timeIntervalSince1970 * 1000) % 1000)).png"
        if capture(window, to: path), let image = loadImage(path) {
            let reading = readPanel(image)
            rememberReading(reading)
            if options.everyWave {
                recordOncePerWave(reading, capturedAt: capturedAt, path: path)
            } else {
                record(reading, capturedAt: capturedAt, path: path)
            }
            missing = reading.panelOpen ? 0 : missing + 1
            if missing == (options.everyWave ? 10 : 3) { print(timePrefix(capturedAt) + warning("The Wave Info panel is not showing. Open it in the game.")) }
        } else {
            print(timePrefix(capturedAt) + paint("✗ capture failed. Check Screen Recording permission for the app running this script.", .bold, .red))
        }
    } else {
        print(timePrefix(stamp()) + warning("no window owned by \"\(options.app)\" is on screen"))
    }
    if options.once { break }
    // Wait out the interval in short steps, so Ctrl-C is answered straight away.
    while stopRequested == 0, Date().timeIntervalSince(started) < options.interval { Thread.sleep(forTimeInterval: 0.1) }
}
  beginClosing()
  if stopRequested != 0 { print("") }
  flushHeld()
  print(paint("Stopped.", .bold, .green) + " Readings are in \(csvPath).")
  if readerKind == "auto", matcherAvailable {
      print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote)."
          + (learnedCount > 0 ? " New drawings learned: \(learnedCount), saved in \(learnedPath)." : ""))
  }
}

/// The whole run, start to finish. Under the dashboard this is what the capture thread does.
func runAll() {
    // First, before anything slow: a --stats run pauses the game the moment it can.
    if options.stats, !options.noSetup { pauseAtOnce(app: options.app, folder: outDir, foreground: options.foregroundClicks) }
    announce()
    getReady()
    if options.stats { runStats() }
    runLoop()
}

// The dashboard is the view in a terminal; --plain, a pipe or a dumb terminal get the log.
let useDashboard = !options.plain && !options.once && isatty(STDOUT_FILENO) != 0 && isatty(STDIN_FILENO) != 0
    && environment["TERM"] != "dumb"
if useDashboard {
    outputView = .dashboard
    openLog(in: outDir)
    MainActor.assumeIsolated {
        dashboardModel.folder = outDir
        dashboardModel.modeNote = modeNote
        dashboardModel.gameSpeed = options.stats ? options.gameSpeed : nil
    }
    runUnderDashboard(runAll)
}
openLog(in: outDir)
runAll()
