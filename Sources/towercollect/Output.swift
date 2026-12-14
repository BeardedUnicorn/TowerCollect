// One place every message goes through.
//
// The capture code says three kinds of thing: a line of text (set-up steps, warnings, totals), a
// recorded wave, and a STATS reading. Where they go depends on the view:
//
//   plain      text is printed; a wave is printed as one compact coloured line
//   dashboard  text and records go to the model the dashboard draws from. (A run told only to
//              the remote, --remote with no terminal, is this view with no dashboard program:
//              the model is kept all the same, and RemoteLink sends from it.)
//
// In both, every line is also appended, without colour, to capture.log in the run's folder, so a
// dashboard run leaves a complete record even though it leaves nothing in the scrollback.

import Foundation

enum OutputView { case plain, dashboard }


/// Guards the log and the lines kept for after the dashboard closes: the capture thread and the
/// main thread both write.
private let outputLock = NSLock()

/// The log, and what ending the program needs. Every use is made with `outputLock` held.
private final class OutputState: @unchecked Sendable {
    var logHandle: FileHandle? = nil
    /// Once the run is ending, text is kept and printed after the dashboard has left the screen.
    var closing = false
    var closingLines: [String] = []
    var endCode: Int32 = 0
    var workHasEnded = false
    /// Standard error as it was before `openLog` sent it to the log, while it is: -1 otherwise.
    var terminalStandardError: Int32 = -1
}
private let kept = OutputState()

func stripColor(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
}

/// Starts capture.log in a run's folder.
func openLog(in folder: String) {
    let path = "\(folder)/capture.log"
    // Append mode: stderr is sent to the same file below, and each write must land at the end.
    let descriptor = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    outputLock.lock()
    kept.logHandle = descriptor >= 0 ? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) : nil
    outputLock.unlock()
    if outputView == .dashboard {
        // A stray system message on stderr would draw over the dashboard. Send it to the log,
        // keeping where it went before for when the run is the plain log again.
        outputLock.lock()
        if kept.terminalStandardError < 0 { kept.terminalStandardError = dup(STDERR_FILENO) }
        outputLock.unlock()
        freopen(path, "a", stderr)
        setvbuf(stderr, nil, _IONBF, 0)
    } else {
        restoreStandardError()
    }
}

/// Standard error back where it went before the dashboard sent it to the log. The run is the plain
/// log from here (no dashboard program, or one that stopped twice): a message that ends the run
/// (`reportFailure`) goes to standard error, and was written to capture.log alone, twice, with
/// nothing said in the terminal.
func restoreStandardError() {
    outputLock.lock()
    defer { outputLock.unlock() }
    guard kept.terminalStandardError >= 0 else { return }
    fflush(stderr)
    dup2(kept.terminalStandardError, STDERR_FILENO)
    close(kept.terminalStandardError)
    kept.terminalStandardError = -1
}

private func log(_ text: String) {
    outputLock.lock()
    // (The log is not worth ending the run for: a write that fails, on a full disk, is let go.)
    try? kept.logHandle?.write(contentsOf: Data((stripColor(text) + "\n").utf8))
    outputLock.unlock()
}

/// Every `print` in this program comes here; it stands in front of Swift's own.
func print(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    let text = items.map { "\($0)" }.joined(separator: separator)
    if terminator == "\n" { log(text) }
    switch outputView {
    case .plain:
        Swift.print(text, terminator: terminator)
    case .dashboard:
        outputLock.lock()
        let keep = kept.closing
        if keep { kept.closingLines.append(text) }
        outputLock.unlock()
        let plain = stripColor(text)
        if !keep { onMain { dashboardModel.note(plain); if terminator == "\n" { dashboardModel.log(plain) } } }
    }
}

/// Runs on the main thread, in order, without waiting.
func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            work()
            // The dashboard's program is told of it within a tenth of a second (DashboardLink.swift),
            // and the agent, when there is one, within a quarter (RemoteLink.swift).
            modelChanged()
        }
    }
}

/// From here on the run is ending: what is printed is the closing summary.
func beginClosing() {
    outputLock.lock()
    kept.closing = true
    outputLock.unlock()
}

func takeClosingLines() -> [String] {
    outputLock.lock()
    defer { outputLock.unlock() }
    let lines = kept.closingLines
    kept.closingLines = []
    return lines
}

/// A message that ends the program. In the dashboard it is shown after the screen is restored.
func reportFailure(_ message: String) {
    log("✗ " + message)
    if outputView == .dashboard {
        beginClosing()
        outputLock.lock()
        kept.closingLines.append(message)
        outputLock.unlock()
    } else {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    }
}

// MARK: - Ending the program

private let workEnded = DispatchSemaphore(value: 0)

/// Ends the program. From the capture thread under the dashboard it cannot simply exit, because
/// the terminal is in the dashboard's hands: it tells the dashboard the work has ended and waits
/// there; the main thread exits (`finishAfterDashboard`), which restores the screen and prints
/// what was kept.
func endProgram(_ code: Int32) -> Never {
    // The learned drawings and kept pictures are written on threads of their own: waited for.
    finishSavingLearned()
    pictureWriter.drain()
    if outputView == .dashboard, !Thread.isMainThread {
        beginClosing()
        outputLock.lock()
        kept.endCode = code
        kept.workHasEnded = true
        outputLock.unlock()
        workEnded.signal()
        onMain { dashboardModel.status = .stopped; dashboardModel.finished = true }
        while true { Thread.sleep(forTimeInterval: 3600) }
    }
    exit(code)
}

/// On the main thread, to end a dashboard run: waits for the capture thread to finish what it was
/// doing, then exits. The closing lines are printed on the way out (`printClosingLines`), once
/// the terminal is back. `screenRestored` says whether the dashboard has already left the screen.
func finishAfterDashboard(screenRestored: Bool) -> Never {
    outputLock.lock()
    let ended = kept.workHasEnded
    outputLock.unlock()
    if !ended {
        // The dashboard is closing first (quit twice, or the terminal went away). Ask the loop to stop.
        requestStop()
        // With the dashboard still up, its header already says the run is stopping.
        if screenRestored { Swift.print("Finishing the look in hand (20 seconds at most)…") }
        if workEnded.wait(timeout: .now() + 20) == .timedOut {
            reportFailure("The capture was still busy and was left as it stood: a reading it was holding may not be written.")
            // The capture thread may be inside the recogniser still. exit() would tear the
            // program down under it, and a crash there reads to ./capture as one to start again
            // from: what exit() would do for us is done here, and the process ends at once.
            outputLock.lock()
            let code = kept.endCode
            outputLock.unlock()
            finishSavingLearned()
            pictureWriter.drain()
            printClosingLines()
            fflush(nil)
            _exit(code)
        }
    }
    outputLock.lock()
    let code = kept.endCode
    outputLock.unlock()
    exit(code)
}

/// Prints the lines kept for after the dashboard, as ordinary text. Runs as the program exits,
/// after the dashboard's library has given the terminal back.
func printClosingLines() {
    outputView = .plain
    for line in takeClosingLines() { Swift.print(line) }
    fflush(stdout)
}

// MARK: - Colour for the plain log

/// The colour each enemy type has everywhere: the log, the panels and the single-series graphs.
/// The values are the 256-colour codes nearest the dashboard's.
let typeInk: [String: String] = ["Basic": "38;5;203", "Fast": "38;5;221", "Tank": "38;5;208", "Ranged": "38;5;80",
                                 "Boss": "38;5;176", "Protector": "38;5;114",
                                 "Vampire": "38;5;141", "Scatter": "38;5;141", "Ray": "38;5;141", "Vampires": "38;5;141", "Scatters": "38;5;141", "Rays": "38;5;141",
                                 "Saboteur": "38;5;180", "Commander": "38;5;180", "Overcharge": "38;5;180"]

func ink(_ text: String, _ code: String) -> String {
    useColor ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
}

// MARK: - Records


/// A recorded wave, with the STATS reading taken for it if there was one.
func emit(wave: WaveRecord, stats: StatsRecord?, capturedAt: String, stale: Int?, learned: Int, waiting: Int, disputed: Int = 0) {
    switch outputView {
    case .dashboard:
        let line = stripColor(plainLine(wave: wave, stats: stats, capturedAt: capturedAt, stale: stale))
        log(line)
        onMain {
            dashboardModel.record(wave, stats: stats)
            dashboardModel.learned = learned
            dashboardModel.waiting = waiting
            dashboardModel.disputed = disputed
            dashboardModel.log(line)
        }
    case .plain:
        print(plainLine(wave: wave, stats: stats, capturedAt: capturedAt, stale: stale))
        plainWaves += 1
        if plainWaves % 25 == 0, let stats = stats, stats.complete { print(plainTotals(stats)) }
    }
}

/// A STATS reading that did not read completely. (A complete one travels with its wave.)
func emitIncomplete(stats: StatsRecord, detail: String) {
    switch outputView {
    case .dashboard:
        let line = "          ✗ STATS incomplete read  " + detail
        log(line)
        onMain { dashboardModel.record(stats); dashboardModel.log(line) }
    case .plain:
        print("          " + paint("✗ STATS incomplete read", .bold, .red) + "  " + paint(detail, .dim))
    }
}

/// One line for one wave: chances in each type's colour, what changed lit up, the enemies added.
private func plainLine(wave: WaveRecord, stats: StatsRecord?, capturedAt: String, stale: Int?) -> String {
    let bar = paint(" │ ", .dim)
    let previous = plainPrevious.flatMap { $0.tier == wave.tier ? $0 : nil }
    func changed(_ name: String) -> Bool {
        guard let before = previous?.chances[name], let after = wave.chances[name] else { return false }
        return before != after
    }
    func chance(_ letter: String, _ name: String) -> String {
        let value = wave.chances[name].map(percent) ?? "?"
        let text = letter + " " + padLeft(value, 2)
        if value == "0" { return paint(text, .dim) }
        return ink(text, (changed(name) ? "1;" : "") + (typeInk[name] ?? "0"))
    }
    func group(_ label: String, _ names: [String]) -> String {
        let values = names.map { wave.chances[$0].map(percent) ?? "?" }
        let shown = Set(values).count == 1 ? values[0] : values.joined(separator: "/")
        let text = label + " " + shown
        return values.allSatisfy { $0 == "0" } ? paint(text, .dim) : paint(text, .bold, .magenta)
    }
    var line = timePrefix(capturedAt) + paint("T\(wave.tier)", .bold, .cyan) + " " + paint("W" + padLeft(String(wave.wave), 5), .bold)
    var chances = [chance("B", "Basic"), chance("F", "Fast"), chance("T", "Tank"), chance("R", "Ranged")].joined(separator: " ")
    if (wave.chances["Protector"] ?? 0) > 0 { chances += " " + chance("P", "Protector") }
    let groups = chanceGroups.map { group($0.label, $0.names) }.joined(separator: " ")
    // The chances stand for hundreds of waves at a time. They are written when they change, on
    // a battle's first line and every twenty-fifth line (with the totals); a line between says
    // only that they stand, in the same width, so the columns after them stay in line.
    let stand = previous != nil && wave.complete && plainWaves % 25 != 0 && !(ordinaryTypes + eliteTypes + fleetTypes).contains(where: changed)
    if stand {
        let width = stripColor(chances).count + 3 + stripColor(groups).count
        let note = "chances as before"
        line += bar + paint(note.count <= width ? note + String(repeating: " ", count: width - note.count) : String(note.prefix(width)), .dim)
    } else {
        line += bar + chances + bar + groups
    }
    let rateChanged = previous?.spawnRate != nil && previous?.spawnRate != wave.spawnRate
    let rate = "rate " + padLeft(wave.spawnRate.map(String.init) ?? "?", 2)
    line += bar + paint("speed ", .dim) + padLeft(wave.speed, 5) + " " + (rateChanged ? paint(rate, .bold, .yellow) : rate)
    var readers = wave.reader
    if let stats = stats, stats.complete, let total = stats.counts["Total Enemies"] {
        // A gain is written with the wave it was added in. A count read as the wave ended has
        // gained this wave's enemies; one read as a wave began (older runs), the wave before's.
        var gain = String(repeating: " ", count: 14)
        if plainLastTotal == nil, stats.atEnd, stats.wave == 1 { plainLastTotal = (0, 0) }
        if let last = plainLastTotal, stats.wave > last.wave, total >= last.total {
            let amount = "+" + grouped(total - last.total)
            let single = stats.lastWave - last.wave == 1
            let during = stats.atEnd ? (single ? " in W\(stats.wave)" : " since W\(last.wave)") : (single ? " in W" : " since W") + String(last.wave)
            gain = paint(amount, .bold, .green) + paint(during, .dim) + String(repeating: " ", count: max(0, 14 - amount.count - during.count))
        }
        line += bar + padLeft(grouped(total), 7) + "  " + gain
        plainLastTotal = (stats.lastWave, total)
        readers += "/" + (stats.byGlyph ? "glyph" : "vote")
    }
    line += bar + (readers.contains("vote") ? paint(readers, .yellow) : paint(readers, .dim))
    // The tail is for what happened.
    var tail: [String] = []
    if let previous = previous, wave.complete, previous.complete {
        for name in ordinaryTypes + eliteTypes + fleetTypes where changed(name) {
            tail.append(ink("\(name) \(percent(previous.chances[name]!))→\(percent(wave.chances[name]!))", "1;" + (typeInk[name] ?? "35")))
        }
        if rateChanged { tail.append(paint("rate \(previous.spawnRate!)→\(wave.spawnRate.map(String.init) ?? "?")", .bold, .yellow)) }
    }
    if !tail.isEmpty { line += "  " + paint("▲", .bold, .yellow) + " " + tail.joined(separator: " ") }
    // Wave numbers the game never showed on the way to this one (its Wave Skip card).
    if let skipped = wave.skippedBefore, skipped > 0 { line += "  " + paint("⤼ \(skipped) skipped", .dim) }
    if let unseen = wave.unseenBefore, unseen > 0 { line += "  " + paint("⤼ \(unseen) not seen", .dim) }
    // Waves after this one the tool let by unfilmed (`WavePass`).
    if let passed = wave.passedOver, passed > 0 { line += "  " + paint("⤼ the next \(passed == 1 ? "" : "\(passed) ")passed over", .dim) }
    if !wave.complete { line += "  " + paint("✗ incomplete read", .bold, .red) }
    if let header = stale { line += "  " + paint("⚠ panel is stale: header shows \(header)", .magenta) }
    if wave.complete { plainPrevious = wave }
    return line
}

/// Every 25 waves: the counts by type, with each type's share.
private func plainTotals(_ stats: StatsRecord) -> String {
    guard let total = stats.counts["Total Enemies"], total > 0 else { return "" }
    var line = "          " + paint("totals", .dim) + " " + paint(grouped(total), .bold)
    for name in mainTypes + rarerStatRows {
        guard let count = stats.counts[name], count > 0 else { continue }
        let share = String(format: " %.1f%%", 100 * count / total)
        line += "  " + ink(name + " " + grouped(count), typeInk[name] ?? "0") + paint(share, .dim)
    }
    if let summoned = stats.shown("Summoned Enemies") { line += paint("  summoned ", .dim) + summoned }
    return line
}
