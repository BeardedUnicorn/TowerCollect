// The ROUND STATS box of a battle that has ended: the game's own account of the whole battle.

import CoreGraphics
import Foundation

// MARK: - ROUND STATS
//
// The GAME STATS box a battle ends on has a MORE STATS button. It opens ROUND STATS: a panel
// over the box with the same kind of list as the STATS tab (a centred heading over rows of a
// label and a figure), beginning with "Battle Report" (Game Time, Real Time, Tier, Wave, Killed
// By, Coins Earned, Coins Per Hour, Cells Earned, Cells Per Hour), then "Records", "Damage" and
// more below: it scrolls. The battle is over, so nothing is lost by reading it: under --stats
// it is read once, top to end, when the battle ends, and written as a `roundStats` event.
//
// Places are from the user's picture of 2026-12-03: the title 0.166 down the window, its X
// 0.774 across on the same line, the panel from 0.174 to 0.828 across and down to 0.905, the
// first heading 0.234 down. A copy button sits over the lower right of the list (0.77 across,
// 0.855 down) and covers the figure under it: every row is seen twice, once higher up.

/// The panel's part of the window, below its title: where the list is.
private let roundStatsList = (left: 0.18, right: 0.83, top: 0.205, bottom: 0.905)
/// Where the list is dragged from and to for its next screen: a little over half of what it shows.
private let roundStatsDrag = (across: 0.5, from: 0.80, to: 0.42)

/// The words of a look that are in the ROUND STATS list (not behind the panel, not its title).
func roundStatsWords(_ words: [Word]) -> [Word] {
    words.filter {
        let across = Double($0.box.midX), down = 1 - Double($0.box.midY)
        return across > roundStatsList.left && across < roundStatsList.right && down > roundStatsList.top && down < roundStatsList.bottom
    }
}

/// The rows of the ROUND STATS list in a look's words.
func roundStatsRows(_ words: [Word]) -> [(row: StatsRow, label: Word)] {
    statsRowsPlaced(roundStatsWords(words)).map { placed in
        var row = placed.row
        // A time is several words ("21h 43m 16s"): it is kept as written.
        if let value = row.value { row.value = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression) }
        return (row, placed.label)
    }
}

/// What a `roundStats` event says: every section's rows, and the battle's own line of it.
func roundStatsFields(_ sweep: StatsSweep, files: [String], closed: Bool) -> [String: Any] {
    var fields: [String: Any] = ["sections": sweep.object, "rows": sweep.rowCount, "pages": sweep.pages, "closed": closed]
    if let file = files.first { fields["file"] = file }
    if files.count > 1 { fields["files"] = files }
    let report = (sweep.object["Battle Report"] as? [String: String]) ?? [:]
    if let wave = report["Wave"].flatMap({ Int($0) }) { fields["wave"] = wave }
    if let tier = report["Tier"].flatMap({ Int($0) }) { fields["tier"] = tier }
    return fields
}

/// On the GAME STATS box: opens ROUND STATS by the MORE STATS button, reads the list from its
/// top to its end, keeps each screenshot, and closes the panel by its X. Taps the button, drags
/// the list and taps the X; nothing else. If the button opens something else, or the panel will
/// not close, it is said and recorded, and not tried again this run.
func readRoundStats(from first: Look, verbose: Bool = false) {
    guard let button = first.word(#"^MORE\s*STATS$"#) else { return }
    tap(first.point(button), wait: 0.8)
    guard !stopRequested, var now = look() else { return }
    let stampName = captureStamp().name
    var files: [String] = []
    func keep(_ image: CGImage) {
        let file = "round-stats-\(stampName)" + (files.isEmpty ? "" : "-\(files.count + 1)") + ".png"
        if writePNG(image, to: "\(outDir)/\(file)") { files.append(file) }
    }
    func labels(_ seen: Look) -> String { roundStatsRows(seen.words).map { $0.row.key }.joined(separator: "|") }
    func open(_ seen: Look) -> Bool { seen.popUp?.popUp.name == "Round Stats" }
    guard open(now) else {
        keep(now.image)
        driver.roundStatsGivenUp = true
        sawScreen(now.screen, image: now.image)
        recordEvent("roundStats", ["rows": 0, "screen": now.screen.name, "file": files.first ?? ""])
        print(timePrefix(stamp()) + warning("round stats: MORE STATS did not open the ROUND STATS panel" + (files.first.map { " (kept as \($0))" } ?? "") + ". It is not tried again this run."))
        return
    }
    func drag(_ seen: Look, toTop: Bool) {
        let low = pointIn(seen.window, fx: roundStatsDrag.across, fy: roundStatsDrag.from), high = pointIn(seen.window, fx: roundStatsDrag.across, fy: roundStatsDrag.to)
        towercollect.drag(from: toTop ? high : low, to: toTop ? low : high, settle: 0.4)
    }
    // To the top: the panel may open where it was last left.
    for _ in 0..<20 where !stopRequested {
        let before = labels(now)
        drag(now, toTop: true)
        guard let next = look(), open(next) else { break }
        now = next
        if labels(next) == before { break }
    }
    // And down through it, so that every row is seen twice.
    var sweep = StatsSweep()
    var before = ""
    for _ in 0..<40 where !stopRequested {
        let here = labels(now)
        if here == before { break }
        before = here
        let rows = readFigures(roundStatsRows(now.words), shot: Shot(now.image), pixels: nil)
        sweep.add(rows)
        keep(now.image)
        if verbose {
            say("screen \(sweep.pages)" + (files.last.map { "   (kept as \($0))" } ?? ""))
            for row in rows { say("  " + (row.section ?? "?") + " / " + row.label + ": " + (row.value ?? "?")) }
        }
        drag(now, toTop: false)
        guard let next = look(), open(next) else { break }
        now = next
    }
    sweep.settle()
    // Closed by its X, until the GAME STATS box shows again.
    var closed = false
    for _ in 0..<3 where !closed {
        guard let seen = look() else { continue }
        if isGameStats(seen.words), !open(seen) { closed = true; break }
        guard let close = seen.popUpClose else { break }
        tap(close, wait: 0.6)
    }
    if !closed, let seen = look() { closed = isGameStats(seen.words) && !open(seen) }
    recordEvent("roundStats", roundStatsFields(sweep, files: files, closed: closed))
    let report = (sweep.object["Battle Report"] as? [String: String]) ?? [:]
    let said = ["Game Time", "Real Time", "Coins Earned", "Cells Earned"].compactMap { name in report[name].flatMap { $0.isEmpty ? nil : "\(name.lowercased()) \($0)" } }
    print(timePrefix(stamp()) + paint("ROUND STATS read: \(sweep.rowCount) rows in \(sweep.sections.count) sections" + (said.isEmpty ? "" : " (" + said.joined(separator: ", ") + ")"), .bold, .cyan)
          + paint(files.isEmpty ? "" : "  (\(files.count) picture\(files.count == 1 ? "" : "s"), \(files[0]) on)", .dim))
    if !closed {
        driver.roundStatsGivenUp = true
        print(timePrefix(stamp()) + warning("round stats: the ROUND STATS panel would not close. It is left as it is."))
    }
}

/// --round-stats-read <picture>: the ROUND STATS rows a kept picture shows, as the driver reads them.
func readRoundStatsPicture(_ path: String) {
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    let words = recognise(image)
    print("screen: \(classify(words).name)")
    for row in readFigures(roundStatsRows(words), shot: Shot(image), pixels: nil) {
        print("  " + (row.section ?? "?").padding(toLength: 16, withPad: " ", startingAt: 0) + row.label.padding(toLength: 34, withPad: " ", startingAt: 0) + (row.value ?? "?"))
    }
}
