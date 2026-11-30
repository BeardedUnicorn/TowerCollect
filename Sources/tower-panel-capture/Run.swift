// The modes, the capture loops, and the program's entry.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Vision

// Ctrl-C asks the loop to finish its current look and stop, so the last held reading is written
// and the closing totals are printed. A second Ctrl-C quits at once. (Under the dashboard the
// terminal hands Ctrl-C over as a key, and the dashboard sets the same flag.)
private let stopFlag = Atomic<Bool>(false)
/// Whether a stop has been asked for. Read on every thread.
var stopRequested: Bool { stopFlag.load(ordering: .relaxed) }
func requestStop() { stopFlag.store(true, ordering: .relaxed) }

func watchForInterrupt() {
    // The flag is made before the handler can run: a handler must not be the one to create it.
    _ = stopRequested
    signal(SIGINT) { _ in
        if stopFlag.exchange(true, ordering: .relaxed) { _exit(130) }
    }
}

private let stampFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    return formatter
}()
func stamp(_ date: Date = Date()) -> String { stampFormatter.string(from: date) }

/// The time for a reading and the name its screenshot is kept under, from one reading of the
/// clock. The name carries milliseconds: two captures can fall in one second.
func captureStamp() -> (capturedAt: String, name: String) {
    let now = Date()
    let capturedAt = stamp(now)
    return (capturedAt, "\(capturedAt)-\(String(format: "%03d", Int(now.timeIntervalSince1970 * 1000) % 1000))")
}

/// Where this run writes. Set once, when a capture starts.
var outDir = ""
var csvPath: String { "\(outDir)/readings.csv" }
var jsonPath: String { "\(outDir)/readings.jsonl" }
/// When --hours says to stop.
var deadline: Date? = nil

var modeNote: String {
    (options.everyWave ? "one reading per wave, looking every \(options.interval)s" : "capturing every \(Int(options.interval))s")
    + ", read by the " + ["vote": "text recogniser (five-way vote)", "match": "glyph matcher",
                          "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!
}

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
                state = options.stats ? "the game window is found; the set-up will open the Wave Info panel"
                    : warning("the game window is found, but the Wave Info panel is not showing. Open it in the game.")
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

/// A problem that lasts (no window, a capture that fails) is said when it starts and then once a
/// minute, not on every look.
var standingProblem: (text: String, saidAt: Date)? = nil
func sayStanding(_ text: String) {
    if let standing = standingProblem, standing.text == text, Date().timeIntervalSince(standing.saidAt) < 60 { return }
    standingProblem = (text, Date())
    print(timePrefix(stamp()) + text)
}
let noWindowText = { warning("no window owned by \"\(options.app)\" is on screen") }
let captureFailedText = paint("✗ capture failed. Check Screen Recording permission for the app running this script.", .bold, .red)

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
    while !stopRequested, deadline.map({ Date() < $0 }) ?? true {
        let started = Date()
        if let window = findWindow(owner: options.app) {
            let (capturedAt, shot) = captureStamp()
            let path = "\(outDir)/\(shot).png"
            if capture(window, to: path), let image = loadImage(path) {
                standingProblem = nil
                let reading = readPanel(image)
                if reading.panelOpen {
                    lost = 0
                    rememberReading(reading)
                    if let wave = reading.panelWave, wave != statsWave {
                        statsWave = wave
                        takeStats(expecting: reading.tier.map { (tier: $0, wave: wave) })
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
            } else {
                sayStanding(captureFailedText)
            }
        } else {
            sayStanding(noWindowText())
        }
        while !stopRequested, Date().timeIntervalSince(started) < options.interval { pause(0.1) }
    }
    stopNow()
}

func runLoop() {
  while !stopRequested, deadline.map({ Date() < $0 }) ?? true {
    let started = Date()
    if let window = findWindow(owner: options.app) {
        if let r = options.reopen {
            click(at: pointIn(window, fx: r[0], fy: r[1]))
            Thread.sleep(forTimeInterval: 0.6)
            click(at: pointIn(window, fx: r[2], fy: r[3]))
            Thread.sleep(forTimeInterval: 0.8)
        }
        let (capturedAt, shot) = captureStamp()
        let path = "\(outDir)/\(shot).png"
        if capture(window, to: path), let image = loadImage(path) {
            standingProblem = nil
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
            sayStanding(captureFailedText)
        }
    } else {
        sayStanding(noWindowText())
    }
    if options.once { break }
    // Wait out the interval in short steps, so Ctrl-C is answered straight away.
    while !stopRequested, Date().timeIntervalSince(started) < options.interval { Thread.sleep(forTimeInterval: 0.1) }
}
  beginClosing()
  if stopRequested { print("") }
  flushHeld()
  sayClosingSummary()
}

/// Where the readings went and how they were read: the last thing a capture says.
func sayClosingSummary() {
    print(paint("Stopped.", .bold, .green) + " Readings are in \(csvPath)" + (options.stats ? ", enemy totals in \(statsCsvPath)." : "."))
    if readerKind == "auto", matcherAvailable {
        print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote)."
            + (learnedCount > 0 ? " New drawings learned: \(learnedCount), saved in \(learnedPath)." : ""))
    }
}

/// The whole run, start to finish. Under the dashboard this is what the capture thread does.
func runAll() {
    // First, before anything slow: a --stats run pauses the game the moment it can.
    if options.stats, !options.noSetup {
        pauseAtOnce(app: options.app, folder: outDir, foreground: options.foregroundClicks)
        // Asked to stop while it was still waiting for a battle.
        if stopRequested { stopNow() }
    }
    announce()
    getReady()
    if options.stats { runStats() }
    runLoop()
}

/// The program, start to finish: the option decides the mode.
func runMain() -> Never {
    launched = Date()
    options = parseOptions()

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
            dashboardModel.logLimit = 100_000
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
            // Five hundred steps of a fiftieth of a second, so a run of any length plays through in
            // about ten seconds. It stops the way a capture does: the flag is seen, the closing line
            // is said, and the screen is left.
            var shown = 0
            let stride = max(1, run.count / 500)
            while shown < run.count, !stopRequested {
                let batch = Array(run[shown..<min(run.count, shown + stride)])
                onMain {
                    for step in batch {
                        if let stats = step.stats { dashboardModel.record(stats) }
                        dashboardModel.record(step.wave)
                    }
                }
                shown += batch.count
                Thread.sleep(forTimeInterval: 0.02)
            }
            while !stopRequested { Thread.sleep(forTimeInterval: 0.1) }
            beginClosing()
            print(paint("Stopped.", .bold, .green) + " Replayed \(shown) of \(run.count) waves from \(folder).")
        }
    }

    watchForInterrupt()

    // Beside the package, where .gitignore keeps a player's screenshots out of the repository.
    outDir = options.outDir ?? "\(packageFolder?.path ?? ".")/out/\(stamp())"
    learningPersists = true
    do { try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) } catch { fail("cannot create \(outDir): \(error)") }
    if !FileManager.default.fileExists(atPath: csvPath) { append(csvHeader, to: csvPath) }
    deadline = options.hours.map { Date().addingTimeInterval($0 * 3600) }

    if options.statsProbe {
        probeForStats()
        exit(0)
    }

    if options.clickProbe {
        probeClicks()
        exit(0)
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
    exit(0)
}
