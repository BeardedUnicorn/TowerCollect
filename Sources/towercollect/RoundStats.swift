// The ROUND STATS box of a battle that has ended: the game's own account of the whole battle.

import CoreGraphics
import Foundation

// MARK: - ROUND STATS
//
// The GAME STATS box a battle ends on has a MORE STATS button. It opens ROUND STATS: a panel
// over the box with the same kind of list as the STATS tab (a centred heading over rows of a
// label and a figure), beginning with "Battle Report" (Game Time, Real Time, Tier, Wave, Killed
// By, Coins Earned, Coins Per Hour, Cells Earned, Cells Per Hour), then "Records", "Damage" and
// more below: it scrolls. The battle is over, so nothing is lost by reading it: where the
// tool drives the game it is read once, top to end, when the battle ends, and written as a `roundStats` event.
//
// Places are from the user's picture of 2026-12-03: the title 0.166 down the window, its X
// 0.774 across on the same line, the panel from 0.174 to 0.828 across and down to 0.905, the
// first heading 0.234 down. A copy button sits over the lower right of the list (0.77 across,
// 0.855 down) and covers the figure under it: every row is seen twice, once higher up.

/// The panel's part of the window, below its title: where the list is. A row whose middle is
/// outside this is cut by the list's edge, and reads as other letters ("projecunes" for
/// "Projectiles" on 2026-12-03).
private let roundStatsList = (left: 0.18, right: 0.83, top: 0.213, bottom: 0.872)
/// Where the list is dragged from and to for its next screen: a little over half of what it shows.
private let roundStatsDrag = (across: 0.5, from: 0.80, to: 0.42)
/// Below this a row's figure may be under the copy button.
private let roundStatsButtonTop = 0.835

/// The words of a look that are in the ROUND STATS list (not behind the panel, not its title).
func roundStatsWords(_ words: [Word]) -> [Word] {
    words.filter {
        let across = Double($0.box.midX), down = 1 - Double($0.box.midY)
        return across > roundStatsList.left && across < roundStatsList.right && down > roundStatsList.top && down < roundStatsList.bottom
    }
}

/// The rows of the ROUND STATS list in a look's words, top to bottom. A heading is a line of one
/// word in the middle; a label begins at the list's left edge (0.232 across), also when it is
/// long and has no figure read beside it ("Hits Absorbed By Energy Shield" is a row).
func roundStatsRows(_ words: [Word]) -> [(row: StatsRow, label: Word)] {
    var rows: [(row: StatsRow, label: Word)] = []
    var section: String? = nil
    for line in groupIntoRows(roundStatsWords(words)) {
        guard let first = line.first, firstMatch(#"[A-Za-z]{2}"#, in: first.text) != nil else { continue }
        if line.count == 1, first.box.minX > 0.27, abs(first.box.midX - 0.5) < 0.06 {
            section = first.text.trimmingCharacters(in: .whitespaces)
        } else if first.box.minX < 0.27 {
            let label = line.filter { $0.box.minX <= 0.5 }.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            // A time is several words ("21h 43m 16s"): it is kept as written.
            let value = line.dropFirst().filter { $0.box.minX > 0.5 }.map { $0.text }.joined(separator: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            rows.append((StatsRow(section: section, label: label, value: value.isEmpty ? nil : cleanFigure(value)), first))
        }
    }
    return rows
}

/// One screen of the list as read: its rows, and how far down the window each is.
struct RoundStatsScreen: Sendable {
    var rows: [StatsRow]
    var down: [Double]
    /// Rows whose figure the recogniser read with its letter as a digit and the glyphs could not
    /// spell, by their place in `rows`: the text as read. Their figure is left unread.
    var misread: [Int: String] = [:]

    /// A frame taken while the list moved has a row cut by each of the list's edges, which reads
    /// as other letters: its first and last rows are left to the frames either side, where they
    /// stand whole.
    var withoutItsEdges: RoundStatsScreen {
        guard rows.count > 2 else { return RoundStatsScreen(rows: [], down: []) }
        var kept = RoundStatsScreen(rows: Array(rows[1..<(rows.count - 1)]), down: Array(down[1..<(down.count - 1)]))
        for (row, text) in misread where row > 0 && row < rows.count - 1 { kept.misread[row - 1] = text }
        return kept
    }
}

/// How ROUND STATS is filmed (ListFilm.swift): TOWER_ROUND_FILM=pages reads it screen by screen
/// as before, and TOWER_ROUND_FILM=speed,spacing sets the film. The battle is over, so there is
/// no wave to hurry for: it is dragged slower than the STATS list at home.
let roundStatsRecording = SweepRecording(environment["TOWER_ROUND_FILM"], speed: 1.8, spacing: 0.4)
/// The film of the panel's list: its part of the window (`roundStatsList`, in the recogniser's
/// fractions), pressed from low in it as the screen-by-screen drag is.
let roundStatsFilmKind = FilmKind(name: "ROUND STATS", region: CGRect(x: roundStatsList.left, y: 1 - roundStatsList.bottom, width: roundStatsList.right - roundStatsList.left,
                                                                    height: roundStatsList.bottom - roundStatsList.top),
                                  across: roundStatsDrag.across, from: roundStatsDrag.from, longest: 0.5, speed: roundStatsRecording.speed, spacing: roundStatsRecording.spacing, minShared: 3)
/// How far the list is dragged, in window heights: read screen by screen it took twelve drags of
/// 0.38 to reach the end (13 screens on every run kept), and the film goes a little past it.
private let roundStatsLength = 5.2

/// The frames of a film as the list's screens, in the order taken: a frame taken while the list
/// moved without its edge rows.
func roundStatsScreens(_ frames: [(screen: RoundStatsScreen, moving: Bool)]) -> RoundStatsRead {
    var read = RoundStatsRead()
    read.filmed = true
    for frame in frames { read.add(frame.moving ? frame.screen.withoutItsEdges : frame.screen, atRest: !frame.moving) }
    return read
}

/// ROUND STATS read by film: flung to its top, then filmed to its end in one go, each frame read
/// as a screen of the list is. Nil when no film could be made, its frames do not cover the list,
/// or they came to less than a whole list: it is then read screen by screen. `kept` are the
/// pictures of its top and its end.
private func filmRoundStats(in window: GameWindow) -> (read: RoundStatsRead, frames: Int, kept: [CGImage])? {
    guard roundStatsRecording.on, !stopRequested else { return nil }
    let clock = TimedScope("ROUND STATS: filmed"); defer { clock.end() }
    let kind = roundStatsFilmKind
    let reader = FilmFrameReader<RoundStatsScreen>("round stats frames", keepTagged: true) { image, words in
        let read = words ?? filmWords(image, regions: [kind.region])
        return (read, roundStatsScreen(read, shot: Shot(image)))
    }
    // The panel opens where it was last left, which after a read is its end, five window heights
    // down: it is flung towards its top until a fling no longer changes what it shows. (One
    // round of flings left it short on 2026-12-09: the film began at Damage, and Battle Report
    // and Records were not read.)
    var top: CGImage? = nil
    var showing = ""
    for _ in 0..<6 where !stopRequested {
        guard let rest = flingList(kind, in: window, towardsTop: true) ?? picture(of: window) else { return nil }
        top = rest
        let here = roundStatsRows(filmWords(rest, regions: [kind.region])).map { $0.row.label }.joined(separator: "|")
        if here == showing { break }
        showing = here
    }
    guard let top = top else { return nil }
    reader.add(top, tag: "top")
    let presses = FilmCover.presses(distance: roundStatsLength, speed: kind.speed, longest: kind.longest)
    guard filmList(kind, in: window, presses: presses, reader: reader) else { return nil }
    let frames = reader.all()
    // Labels repeat between sections, so two frames are held together by the labels they share,
    // whichever section each is under.
    let anchors = frames.map { frame in Dictionary(zip(frame.read.rows.map(\.label), frame.read.down), uniquingKeysWith: { first, _ in first }) }
    if let why = FilmCover.gap(anchors, minShared: frames.count > 2 ? 3 : 1, endSeen: true) {
        timings.add("ROUND STATS: film dropped", 0)
        FileHandle.standardError.write("round stats: the film did not cover the list (\(why), \(frames.count) frames)\n".data(using: .utf8)!)
        return nil
    }
    let read = roundStatsScreens(frames.map { ($0.read, $0.moving) })
    // A whole list has sixteen sections and about 145 rows: a film that came to much less went
    // wrong somewhere the frames do not show, and the list is read the slow way.
    let sweep = read.sweep
    // (And it begins with the Battle Report: a film without it did not start at the top. A
    // section that is not one of the game's is a heading misread, and nothing under it can be
    // trusted to be where it belongs.)
    let unknown = sweep.sections.map(\.name).filter { !StatsNames.sections.contains($0) }
    if !unknown.isEmpty { FileHandle.standardError.write("round stats: the film has sections the game has not: \(unknown.joined(separator: ", "))\n".data(using: .utf8)!) }
    guard unknown.isEmpty, sweep.sections.count >= 10, sweep.rowCount >= 100, sweep.sections.contains(where: { $0.name == "Battle Report" }) else {
        timings.add("ROUND STATS: film dropped", 0)
        FileHandle.standardError.write("round stats: the film read \(sweep.rowCount) rows in \(sweep.sections.count) sections, not the whole list from its top\n".data(using: .utf8)!)
        return nil
    }
    return (read, frames.count, frames.compactMap(\.image))
}

/// A figure of one digit, told from its pixels: the recogniser gives nothing for a lone "0" or
/// "1" in this list, shown the row alone or enlarged. Level with the label, in the figures'
/// column, a single glyph that is a ring is "0" and one that is a narrow stroke is "1"; anything
/// else is left unread.
func loneDigit(_ pixels: Pixels, label: CGRect) -> String? {
    let width = Double(pixels.width), height = Double(pixels.height)
    let columns = Int(0.56 * width)..<Int(0.775 * width)
    // Not past the row's own height (rows are 0.0277 of the window apart): a label with a letter
    // that hangs down ("Attack Chip") has a taller box, and reached the figure of the row below.
    let middle = (1 - Double(label.midY)) * height, reach = min(Double(label.height) * 0.9, 0.0125) * height
    let rows = max(0, Int(middle - reach))..<min(pixels.height, Int(middle + reach))
    var inked: [Int] = [], top = Int.max, bottom = Int.min
    for x in columns {
        var any = false
        for y in rows where pixels.isInk(x, y, white: false) { any = true; top = min(top, y); bottom = max(bottom, y) }
        if any { inked.append(x) }
    }
    // One glyph: its columns are one run, with no gap.
    guard let first = inked.first, let last = inked.last, last - first + 1 == inked.count else { return nil }
    // And whole: not a figure cut by the list's edge above or below.
    guard top > rows.lowerBound, bottom < rows.upperBound - 1 else { return nil }
    let piece = Piece(x0: first, x1: last + 1, y0: top, y1: bottom + 1)
    if isLoneZero(pixels, piece) { return "0" }
    return piece.height >= 8 && piece.width * 2 <= piece.height ? "1" : nil
}

/// A figure the recogniser read with its letter as a digit. The list writes a large figure with
/// two decimals and a letter ("542.78q", "32.96Q"); three decimals and no letter is no form it
/// writes. On the battle of 2026-12-04 those two came back as "542.789" and "32.960".
func suffixReadAsDigit(_ value: String) -> Bool {
    firstMatch(#"^\$?\d+\.\d{3}$"#, in: FigureFormat.compact(value)) != nil
}

/// What stands for such a figure: its spelling from the glyphs, when that ends in a letter and
/// keeps every character the recogniser read before it. Otherwise nothing: the row's sighting on
/// the next screen gives its figure, or it is left unread. A letter guessed wrong is a figure a
/// thousand times off, which is worse than no figure.
func repairedSuffix(_ read: String, spelled: String?) -> String? {
    guard let spelled = spelled, let last = spelled.last, last.isLetter,
          FigureFormat.compact(spelled).dropLast() == FigureFormat.compact(read).dropLast() else { return nil }
    return spelled
}

/// A screen's rows with their figures: what the recogniser read on the whole picture, and for a
/// row it read no figure on (it drops short numbers: "0", "3", "11"), the figure spelled from its
/// glyphs by the drawings the STATS list is read with, which is the same lettering; failing
/// that, the lone digit its pixels show. A figure read with its letter as a digit is spelled
/// from its glyphs too (`suffixReadAsDigit`), and is not kept as read.
func roundStatsScreen(_ words: [Word], shot: Shot) -> RoundStatsScreen {
    var screen = RoundStatsScreen(rows: [], down: [])
    let pixels = Pixels(shot.image)
    let placed = roundStatsRows(words)
    if matcherAvailable { _ = glyphTemplates() }
    let drawings = statsIndex
    // Each row's glyphs, level with its label and within the row's own height.
    var cut: [[Piece]] = []
    if let pixels = pixels {
        let height = Double(pixels.height), width = Double(pixels.width)
        for row in placed {
            let middle = (1 - Double(row.label.box.midY)) * height, reach = min(Double(row.label.box.height) * 0.9, 0.0125) * height
            let band = max(0, Int(middle - reach))..<min(pixels.height, Int(middle + reach))
            cut.append(band.isEmpty ? [] : glyphPieces(pixels, white: false, x: Int(0.5 * width)..<Int(0.775 * width), line: band))
        }
    }
    // A digit's height: the commonest height of all the glyphs.
    let unit = median(cut.flatMap { $0 }.map { $0.height })
    for (index, placed) in placed.enumerated() {
        var row = placed.row
        let misread = row.value.map(suffixReadAsDigit) ?? false
        // Not under the copy button: its frame is drawn in the figures' colour.
        if row.value == nil || misread, let pixels = pixels, 1 - Double(placed.label.box.midY) < roundStatsButtonTop {
            var spelled: String? = nil
            if let unit = unit, !cut[index].isEmpty {
                let pieces = cut[index]
                let top = pieces.filter { $0.height * 10 >= unit * 8 }.map { $0.y0 }.min() ?? pieces.map { $0.y0 }.min() ?? 0
                let run = GlyphRun(pieces: pieces, top: top, unit: unit)
                spelled = spellFigure(pieces.map { GlyphShape(pixels, $0, in: run, white: false) }, in: drawings)
            }
            if let read = row.value, misread {
                row.value = repairedSuffix(read, spelled: spelled)
                if row.value == nil { screen.misread[screen.rows.count] = read }
            } else {
                row.value = spelled ?? loneDigit(pixels, label: placed.label.box)
            }
        } else if let read = row.value, misread {
            row.value = nil
            screen.misread[screen.rows.count] = read
        }
        screen.rows.append(row)
        screen.down.append(1 - Double(placed.label.box.midY))
    }
    return screen
}

/// The whole list from its screens, top to end. Labels repeat between sections ("Death Wave" is
/// in eight), so a row with no heading above it on its screen takes its section from the same
/// row on the screen before: the screens overlap, and the rows a screen begins with are the rows
/// the one before ended with.
struct RoundStatsRead {
    private var screens: [RoundStatsScreen] = []
    /// The screens are a film's frames: every row is on several of them, so nothing has to be
    /// guessed from one. Rows that cannot be laid on the frame before are left out of their
    /// frame, and a row or a section seen on one frame only is left out of the list.
    var filmed = false
    /// The screens taken with the list at rest (a film's top and end), by their place: what they
    /// show is sure, though it is on no other frame whole.
    private var atRest: Set<Int> = []

    private func same(_ a: String, _ b: String) -> Bool { a == b || editDistance(a.lowercased(), b.lowercased()) <= max(1, min(a.count, b.count) / 6) }

    mutating func add(_ screen: RoundStatsScreen, atRest still: Bool = false) {
        var screen = screen
        if still { atRest.insert(screens.count) }
        let headless = screen.rows.prefix { $0.section == nil }.count
        if headless > 0, let before = screens.last?.rows, !before.isEmpty {
            let labels = screen.rows.map { $0.label }
            var placed = false
            // From its first row, or its second or third when the first was misread.
            for skip in 0..<min(3, labels.count) where !placed {
                // The longest overlap first: a label that repeats (Golden Tower is a row of Coins and
                // of Cash) matched one row at the end of the screen before, and took the wrong section.
                for start in before.indices where !placed {
                    let overlap = min(before.count - start, labels.count - skip)
                    guard overlap > 0, (0..<overlap).allSatisfy({ same(before[start + $0].label, labels[skip + $0]) }) else { continue }
                    for at in 0..<headless { screen.rows[at].section = before[max(0, min(before.count - 1, start + at - skip))].section }
                    placed = true
                }
            }
            // A frame of a film has a row misread now and then, and no run of rows matches whole:
            // the two are then laid where most of their rows agree (three at least, and three in
            // four of those that overlap).
            if !placed {
                var best: (agree: Int, start: Int, skip: Int)? = nil
                for skip in 0..<min(3, labels.count) {
                    for start in before.indices {
                        let overlap = min(before.count - start, labels.count - skip)
                        guard overlap >= 3 else { continue }
                        let agree = (0..<overlap).filter { same(before[start + $0].label, labels[skip + $0]) }.count
                        if agree >= 3, agree * 4 >= overlap * 3, agree > (best?.agree ?? 0) { best = (agree, start, skip) }
                    }
                }
                if let best = best {
                    for at in 0..<headless { screen.rows[at].section = before[max(0, min(before.count - 1, best.start + at - best.skip))].section }
                    placed = true
                }
            }
            if !placed, filmed {
                // Not guessed: the frames either side have these rows under their heading.
                let kept = Set(headless..<screen.rows.count)
                screen = RoundStatsScreen(rows: kept.sorted().map { screen.rows[$0] }, down: kept.sorted().map { screen.down[$0] },
                                          misread: Dictionary(uniqueKeysWithValues: screen.misread.compactMap { kept.contains($0.key) ? ($0.key - headless, $0.value) : nil }))
            } else if !placed {
                for at in 0..<headless { screen.rows[at].section = before.last?.section }
            }
        }
        screens.append(screen)
    }

    /// The list. A figure that may be under the copy button is taken from the next screen, where
    /// the row is higher up; on the last screen there is no next, and it is kept as read.
    var sweep: StatsSweep { reading.sweep }

    /// Figures read with their letter as a digit that no screen could spell, by row
    /// ("Damage/Death Ray"): the text as the recogniser read it. Their rows are in `sweep`, unread.
    var misread: [String: String] { reading.misread }

    private var reading: (sweep: StatsSweep, misread: [String: String]) {
        var sweep = StatsSweep()
        var asRead: [String: String] = [:]
        var sure: Set<String> = []
        for (at, screen) in screens.enumerated() {
            var rows = screen.rows
            if atRest.contains(at) { for row in rows { if let section = row.section { sure.insert("\(section)/\(row.label)") } } }
            if at < screens.count - 1 { for row in rows.indices where screen.down[row] > roundStatsButtonTop { rows[row].value = nil } }
            sweep.add(rows)
            for (row, text) in screen.misread {
                let label = rows[row].label
                // The row's own section where it has one: a label can be a row of two sections.
                guard let section = rows[row].section.map({ StatsNames.section($0) ?? $0 })
                        ?? sweep.sections.last(where: { $0.rows.contains { $0.label == label } })?.name else { continue }
                asRead["\(section)/\(label)"] = text
            }
        }
        // Such a row is kept unread even when it was seen once: it is a row, not a line cut by the
        // list's edge, and a row missing says less than a row unread.
        sweep.settle(keeping: Set(asRead.keys))
        // A film shows every row on several frames: one seen on a single frame is a row misread
        // while the list moved ("Jrbs" for "Orbs", "Daldge Dtocneu" for a heading), and is not kept.
        if filmed {
            for section in sweep.sections {
                for row in section.rows where sweep.sightings(of: section.name, row.label) < 2 && asRead["\(section.name)/\(row.label)"] == nil && !sure.contains("\(section.name)/\(row.label)") {
                    sweep.remove(row.label, from: section.name)
                }
            }
            // A heading misread makes a section of its own ("otny"), with rows that are also under
            // their true heading from the frames either side: it goes, and they stay where they are.
            for section in sweep.sections where !StatsNames.sections.contains(section.name) {
                let elsewhere = Set(sweep.sections.filter { StatsNames.sections.contains($0.name) }.flatMap { $0.rows.map(\.label) })
                if section.rows.allSatisfy({ row in elsewhere.contains(where: { same($0, row.label) }) }) {
                    for row in section.rows { sweep.remove(row.label, from: section.name) }
                }
            }
        }
        var misread: [String: String] = [:]
        for section in sweep.sections {
            for row in section.rows where row.value == nil { if let text = asRead["\(section.name)/\(row.label)"] { misread["\(section.name)/\(row.label)"] = text } }
        }
        return (sweep, misread)
    }
}

/// What a `roundStats` event says: every section's rows, and the battle's own line of it. A row
/// whose figure was read with its letter as a digit is unread ("") in `sections`, and `misread`
/// has the text the recogniser gave for it.
func roundStatsFields(_ sweep: StatsSweep, files: [String], closed: Bool, misread: [String: String] = [:]) -> [String: Any] {
    var fields: [String: Any] = ["sections": sweep.object, "rows": sweep.rowCount, "pages": sweep.pages, "closed": closed]
    if !misread.isEmpty { fields["misread"] = misread }
    if let file = files.first { fields["file"] = file }
    if files.count > 1 { fields["files"] = files }
    let report = (sweep.object["Battle Report"] as? [String: String]) ?? [:]
    if let wave = report["Wave"].flatMap({ Int($0) }) { fields["wave"] = wave }
    if let tier = report["Tier"].flatMap({ Int($0) }) { fields["tier"] = tier }
    return fields
}

/// The list's letters held to the battle's totals as STATS last had them (RunningTotals.swift): a
/// figure read with its letter as a digit is given the one letter they allow, and an "S" that they
/// contradict its own. (Until 2026-12-22 the first were left unread: 13 ROUND STATS had some.)
func settleRoundStats(_ sweep: StatsSweep, misread: [String: String], totals: RunningTotals, battle: Int) -> (sweep: StatsSweep, misread: [String: String]) {
    var sweep = sweep, misread = misread, totals = totals
    for section in sweep.sections {
        guard let name = StatsNames.section(section.name) else { continue }
        for row in section.rows {
            guard let label = StatsNames.row(row.label, in: name), let text = row.value ?? misread["\(section.name)/\(row.label)"] else { continue }
            let sure: Set<String> = sweep.readers["\(section.name)/\(row.label)"] == .glyph ? ["\(name)/\(label)"] : []
            let settled = totals.settle([name: [label: text]], battle: battle, sure: sure)
            guard let figure = settled.sections[name]?[label], figure != row.value else { continue }
            if figure.isEmpty {
                sweep.put(nil, for: row.label, in: section.name)
                misread["\(section.name)/\(row.label)"] = text
            } else {
                sweep.put(figure, for: row.label, in: section.name)
                misread["\(section.name)/\(row.label)"] = nil
            }
        }
    }
    return (sweep, misread)
}

/// On the GAME STATS box: opens ROUND STATS by the MORE STATS button, reads the list from its
/// top to its end, keeps each screenshot, and closes the panel by its X. Taps the button, drags
/// the list and taps the X; nothing else. If the button opens something else, or the panel will
/// not close, it is said and recorded, and not tried again this run.
func readRoundStats(from first: Look, verbose: Bool = false) {
    let clock = TimedScope("ROUND STATS read"); defer { clock.end() }
    guard let button = first.word(#"^MORE\s*STATS$"#) else { return }
    tap(first.point(button), wait: 0.8, purpose: .info)
    guard !stopRequested, var now = look() else { return }
    let stampName = captureStamp().name
    var files: [String] = []
    func keep(_ image: CGImage) {
        let file = "round-stats-\(stampName)" + (files.isEmpty ? "" : "-\(files.count + 1)") + ".png"
        if keepPicture(image, to: "\(outDir)/\(file)") { files.append(file) }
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
    var read = RoundStatsRead()
    var pages = 0
    var before = ""
    // By film, as STATS is read at home: one pass from the top to the end, a few seconds for the
    // forty the screens took.
    var filmed = false
    if let film = filmRoundStats(in: now.window) {
        (read, pages, filmed) = (film.read, film.frames, true)
        for image in film.kept { keep(image) }
        if verbose { say("filmed in one scroll (\(film.frames) frames)") }
    } else {
        // To the top: the panel may open where it was last left (and a film that was dropped left
        // it at its end).
        for _ in 0..<20 where !stopRequested {
            guard let here = look(), open(here) else { break }
            now = here
            let was = labels(now)
            drag(now, toTop: true)
            guard let next = look(), open(next) else { break }
            now = next
            if labels(next) == was { break }
        }
    }
    // Screen by screen, so that every row is seen twice: where there was no film.
    for _ in 0..<40 where !stopRequested && !filmed {
        let here = labels(now)
        if here == before { break }
        before = here
        let screen = roundStatsScreen(now.words, shot: Shot(now.image))
        read.add(screen)
        pages += 1
        keep(now.image)
        if verbose {
            say("screen \(pages)" + (files.last.map { "   (kept as \($0))" } ?? ""))
            for row in screen.rows { say("  " + (row.section ?? "?") + " / " + row.label + ": " + (row.value ?? "?")) }
        }
        drag(now, toTop: false)
        guard let next = look(), open(next) else { break }
        now = next
    }
    let (sweep, misread) = settleRoundStats(read.sweep, misread: read.misread, totals: driver.totals, battle: driver.battles)
    // Closed by its X, until the GAME STATS box shows again.
    var closed = false
    for _ in 0..<3 where !closed {
        guard let seen = look() else { continue }
        if isGameStats(seen.words), !open(seen) { closed = true; break }
        guard let close = seen.popUpClose else { break }
        tap(close, wait: 0.6, purpose: .close)
    }
    if !closed, let seen = look() { closed = isGameStats(seen.words) && !open(seen) }
    let fields = roundStatsFields(sweep, files: files, closed: closed, misread: misread)
    recordEvent("roundStats", fields)
    // The game's own count of the battle's enemies may confirm the last count kept.
    if let total = ((sweep.object["Total Enemies"] as? [String: String])?["Total Enemies"]).flatMap(panelAmount) {
        pipeline.roundStatsTotal(total, wave: fields["wave"] as? Int)
    }
    let report = (sweep.object["Battle Report"] as? [String: String]) ?? [:]
    let said = ["Game Time", "Real Time", "Coins Earned", "Cells Earned"].compactMap { name in report[name].flatMap { $0.isEmpty ? nil : "\(name.lowercased()) \($0)" } }
    print(timePrefix(stamp()) + paint("ROUND STATS read: \(sweep.rowCount) rows in \(sweep.sections.count) sections" + (filmed ? ", filmed in one scroll (\(pages) frames)" : ", screen by screen (\(pages))")
          + (said.isEmpty ? "" : " (" + said.joined(separator: ", ") + ")"), .bold, .cyan)
          + paint(files.isEmpty ? "" : "  (\(files.count) picture\(files.count == 1 ? "" : "s"), \(files[0]) on)", .dim))
    if !misread.isEmpty {
        print(timePrefix(stamp()) + warning("round stats: left unread, its letter read as a digit and not spelled by the drawings: "
              + misread.sorted { $0.key < $1.key }.map { "\($0.key) (read as \($0.value))" }.joined(separator: ", ")))
    }
    if !closed {
        driver.roundStatsGivenUp = true
        print(timePrefix(stamp()) + warning("round stats: the ROUND STATS panel would not close. It is left as it is."))
    }
}

/// --round-stats-read <picture|folder>: the ROUND STATS rows a kept picture shows, as the driver
/// reads them; for a folder, the whole list from its round-stats-*.png in the order kept.
func readRoundStatsPicture(_ path: String) {
    var folder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &folder) else { fail("could not read \(path)") }
    func name(_ row: StatsRow) -> String {
        "  " + (row.section ?? "?").padding(toLength: 26, withPad: " ", startingAt: 0) + row.label.padding(toLength: 34, withPad: " ", startingAt: 0) + (row.value ?? "?")
    }
    guard folder.boolValue else {
        guard let image = loadImage(path) else { fail("could not read \(path)") }
        let words = recognise(image)
        print("screen: \(classify(words).name)")
        let screen = roundStatsScreen(words, shot: Shot(image))
        for (index, row) in screen.rows.enumerated() { print(name(row) + (screen.misread[index].map { "  (read as \($0))" } ?? "")) }
        return
    }
    func page(_ file: String) -> Int { firstMatch(#"-\d{3}-(\d+)\.png$"#, in: file).flatMap { $0.count > 1 ? Int($0[1]) : nil } ?? 1 }
    let files = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasPrefix("round-stats-") && $0.hasSuffix(".png") }
        .sorted { ($0.prefix(35), page($0)) < ($1.prefix(35), page($1)) }
    var read = RoundStatsRead()
    for file in files {
        guard let image = loadImage("\(path)/\(file)") else { continue }
        read.add(roundStatsScreen(recognise(image), shot: Shot(image)))
    }
    let sweep = read.sweep, misread = read.misread
    print("\(files.count) pictures, \(sweep.rowCount) rows in \(sweep.sections.count) sections")
    for section in sweep.sections {
        for row in section.rows {
            print(name(StatsRow(section: section.name, label: row.label, value: row.value)) + (misread["\(section.name)/\(row.label)"].map { "  (read as \($0))" } ?? ""))
        }
    }
}
