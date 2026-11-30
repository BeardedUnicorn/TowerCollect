// The command line: the options, their parsing, and the few switches read from the environment.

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
    var noMotion = false
    var captureCheck = false
}

/// The options this run was started with. Set first thing, before anything reads them.
var options = Options()

func fail(_ message: String) -> Never {
    reportFailure(message)
    // What has been screenshotted is still read and written. (Not from a lane: it cannot wait for itself.)
    if capturing, !(Thread.current.name ?? "").hasSuffix("reader"), Thread.current.name != "writer" {
        capturing = false
        pipeline.drain()
    }
    endProgram(1)
}

/// Set once a capture has somewhere to write, so a failure knows there may be readings to save.
var capturing = false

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
        case "--no-motion": options.noMotion = true
        case "--capture-check": options.captureCheck = true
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
    // Looking every two seconds catches every wave at the game's fastest speed. Under --stats a
    // look is a screenshot of STATS, and the sooner a new wave is seen the sooner its WAVE INFO
    // is screenshotted, so it looks every second.
    if options.everyWave, !options.intervalGiven { options.interval = options.stats ? 1 : 2 }
    return options
}
