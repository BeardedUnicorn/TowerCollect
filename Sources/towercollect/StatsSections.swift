// The rest of the STATS tab: every section's rows, read by where they sit.

import AppKit
import Vision
import CoreGraphics
import Foundation
import Synchronization

// MARK: - The STATS tab's other sections
//
// STATS is one long list of sections, each a centred heading over rows of a label at the left
// and a figure at the right: "Killed With Effect Active" stands just above "Total Enemies", and
// there are more above and below. No row's name is known in advance, so a section the game adds
// is picked up without a change here.
//
// Only Total Enemies has a rule its rows can be held to (they add up). The others are read the
// same way all the same, glyph by glyph against stored drawings, and what the drawings do not
// cover falls to the recogniser. Their drawings are learned too, but with no rule to prove a
// reading right the proof is agreement: see `StatsSweep.lessons`.

struct StatsRow: Equatable, Sendable {
    /// The heading the row stands under, when it is on the same screenshot.
    var section: String?
    var label: String
    /// The figure as written ("1 [4.2%]", "30.30M"). Nil when the recogniser gave none: it
    /// drops a lone digit now and then.
    var value: String?
    var key: String { "\(section ?? "?")/\(label)" }
}

/// The rows of the STATS list in a look's words, top to bottom. A line with one centred word is
/// a heading; a line with a word in the left half and another starting in the right half is a
/// row. The modal's title and its two tabs are neither.
func statsRows(_ words: [Word]) -> [StatsRow] { statsRowsPlaced(words).map { $0.row } }

/// A figure with the recogniser's lookalikes put right, when that makes it a number: a lone "O"
/// is the game's zero, and a Cyrillic "З" its three. Anything else is left as it was read.
func cleanFigure(_ text: String) -> String {
    let latin = String(text.map { c -> Character in ["З": "3", "О": "0", "о": "0", "Б": "6"][c] ?? c })
    // With no digit in it, only a run of the zero's lookalikes is a number ("O"): "OI" is not "01".
    if latin.rangeOfCharacter(from: .decimalDigits) == nil {
        let bare = latin.trimmingCharacters(in: .whitespaces)
        return !bare.isEmpty && bare.allSatisfy({ "OoD".contains($0) }) ? String(repeating: "0", count: bare.count) : text
    }
    let repaired = repairCount(latin)
    return firstMatch(#"^\$?\d[\d.]*[A-Za-z]?$"#, in: repaired) != nil ? repaired : text
}

/// The same, each row with the word that is its label: where its figure is to be looked for.
func statsRowsPlaced(_ words: [Word]) -> [(row: StatsRow, label: Word)] { statsLinesPlaced(words).rows }

/// The list's lines in a look's words: its rows, each with the word that is its label, and its
/// headings, each with its word (for where it sits: `StatsListMap`).
func statsLinesPlaced(_ words: [Word]) -> (rows: [(row: StatsRow, label: Word)], headings: [(text: String, word: Word)]) {
    var rows: [(row: StatsRow, label: Word)] = []
    var headings: [(text: String, word: Word)] = []
    var section: String? = nil
    // The list begins under the tabs. What is above them is not the list (the window's own
    // title, the modal's title and its X), and a line just under them is cut off by the list's
    // edge: on the survey of 2026-12-01 those came back as rows named "Ine Tower" and
    // "Lalaest wave onip". (A word's box measures up from the bottom.)
    let tabs = words.first { firstMatch(#"^(WAVE\s*INFO|[S5]TAT[S5])$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
    let listTop = tabs.map { $0.box.midY - 0.035 }
        ?? words.first { firstMatch(titlePattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }.map { $0.box.midY - 0.085 }
    for line in groupIntoRows(words) {
        if let top = listTop, let first = line.first, first.box.midY > top { continue }
        let text = line.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if firstMatch(titlePattern, in: text) != nil || firstMatch(#"^(WAVE\s*INFO|[S5]TAT[S5])(\s+(WAVE\s*INFO|[S5]TAT[S5]))?$"#, in: text) != nil { continue }
        guard let first = line.first, firstMatch(#"[A-Za-z]{2}"#, in: first.text) != nil else { continue }
        let values = line.dropFirst().filter { $0.box.minX > 0.5 }
        if line.count == 1, abs(first.box.midX - 0.5) < 0.12, first.box.minX > 0.2 {
            section = text
            headings.append((text, first))
        } else if first.box.minX < 0.4 {
            let label = line.filter { $0.box.minX <= 0.5 }.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            let value = values.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            rows.append((StatsRow(section: section, label: label, value: value.isEmpty ? nil : cleanFigure(value)), first))
        }
    }
    return (rows, headings)
}

/// The ways the STATS list writes a figure. A text that is none of these is not taken from the
/// matcher and is not taught to it: the forms are what stand in for a rule the figures obey.
enum FigureFormat: CaseIterable, Sendable {
    /// "98"
    case count
    /// "0.00"
    case decimal
    /// "1.12K": two decimals and a suffix
    case short
    /// "$28.40K", "$0"
    case cash
    /// "7s", "20m 43s"
    case time
    /// "10 [11.8%]": a count and its share
    case share

    private static let amount = #"(?:\d+|\d+\.\d{1,2}|\d+\.\d{2}[KMBTqQsSOND])"#
    private var pattern: String {
        switch self {
        case .count: return #"^\d+$"#
        case .decimal: return #"^\d+\.\d{1,2}$"#
        case .short: return #"^\d+\.\d{2}[KMBTqQsSOND]$"#
        case .cash: return #"^\$"# + Self.amount + "$"
        case .time: return #"^(?:\d+[dhms])+$"#
        case .share: return "^" + Self.amount + #"\[\d+(?:\.\d+)?%\]$"#
        }
    }

    /// A figure with its spaces taken out: how its glyphs stand, one character each.
    static func compact(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// Which form a figure (given without spaces) is written in, if any.
    static func of(_ compact: String) -> FigureFormat? {
        allCases.first { firstMatch($0.pattern, in: compact, caseSensitive: true) != nil }
    }

    /// The figure as the tab writes it: a time's parts and a share's bracket stand apart.
    static func spaced(_ compact: String) -> String {
        switch of(compact) {
        case .time: return compact.replacingOccurrences(of: #"([dhms])(?=\d)"#, with: "$1 ", options: .regularExpression)
        case .share: return compact.replacingOccurrences(of: "[", with: " [")
        default: return compact
        }
    }

    /// The place a character stands in, for weighing a glyph only against what could be there.
    static func place(of character: String) -> GlyphPlace { figureCharacters.contains(character) ? .figure : .ending }
}

/// Whether a figure as read (spaces and all) is one of the forms the list writes.
func isWrittenFigure(_ text: String) -> Bool { FigureFormat.of(FigureFormat.compact(text)) != nil }

/// What the matcher is sure a glyph could be: as a figure (a digit, a point, a percent sign)
/// and as anything else (a letter, "$", a bracket). Each kind is weighed only against its own,
/// which is what keeps an 8 from a B and a 0 from an O; which kind stands where is settled by
/// the forms a figure can take.
func sureCharacters(_ shape: GlyphShape, in drawings: TemplateIndex) -> [String] {
    var found: [String] = []
    for place in [GlyphPlace.figure, .ending] {
        let match = nearest(shape, in: drawings, at: place)
        if match.sure, !found.contains(match.character) { found.append(match.character) }
    }
    return found
}

/// A figure spelled from its glyphs: every glyph is a drawing the matcher is sure of, and of the
/// ways they can be read exactly one is a form the list writes. Nil otherwise.
func spellFigure(_ shapes: [GlyphShape], in drawings: TemplateIndex) -> String? {
    guard !shapes.isEmpty else { return nil }
    var readings = [""]
    for shape in shapes {
        let characters = sureCharacters(shape, in: drawings)
        guard !characters.isEmpty else { return nil }
        readings = readings.flatMap { before in characters.map { before + $0 } }
        guard readings.count <= 64 else { return nil }
    }
    let formed = Set(readings.filter { FigureFormat.of($0) != nil })
    return formed.count == 1 ? FigureFormat.spaced(formed.first!) : nil
}

/// Whether a figure's text is contradicted by its glyphs: some glyph the matcher is sure of,
/// and sure it is another character. The text is then the weaker witness and is not taught.
func contradicted(_ shapes: [GlyphShape], by letters: [String], in drawings: TemplateIndex) -> Bool {
    for (shape, letter) in zip(shapes, letters) {
        let characters = sureCharacters(shape, in: drawings)
        if !characters.isEmpty, !characters.contains(letter) { return true }
    }
    return false
}

/// How a row's figure was read.
enum FigureReader: String, Sendable {
    /// Spelled from stored drawings.
    case glyph
    /// The recogniser's reading of the whole screenshot.
    case vote
    /// A lone ring, taken as "0".
    case zero
    /// The recogniser shown just the row's cell.
    case cell
}

/// A row as it was read on one screenshot, with what is needed to learn from it afterwards.
struct ReadRow: Sendable {
    var row: StatsRow
    var by: FigureReader? = nil
    /// What the recogniser made of the figure on this screenshot, each way it was asked.
    var saw: [String] = []
    /// The figure's glyphs, as cut from this screenshot.
    var shapes: [GlyphShape] = []
}

/// Whether a glyph is a lone zero: a ring, with ink at the middle of each side and none at its
/// centre. No other digit is. (The recogniser drops a lone "0" more often than it reads it.)
func isLoneZero(_ pixels: Pixels, _ piece: Piece) -> Bool {
    guard piece.width >= 6, piece.height >= 8 else { return false }
    func ink(x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
        let columns = (piece.x0 + Int(Double(piece.width - 1) * x.lowerBound))...(piece.x0 + Int(Double(piece.width - 1) * x.upperBound))
        let rows = (piece.y0 + Int(Double(piece.height - 1) * y.lowerBound))...(piece.y0 + Int(Double(piece.height - 1) * y.upperBound))
        return rows.contains { row in columns.contains { pixels.isInk($0, row, white: false) } }
    }
    return ink(x: 0.4...0.6, y: 0...0.2) && ink(x: 0.4...0.6, y: 0.8...1) && ink(x: 0...0.25, y: 0.4...0.6) && ink(x: 0.75...1, y: 0.4...0.6)
        && !ink(x: 0.35...0.65, y: 0.25...0.75)
}

/// Reads each row's figure, level with its label, as Total Enemies' counts are read: spelled
/// from stored drawings when every glyph is known and the result is a form the list writes;
/// failing that what the recogniser read on the whole screenshot (it drops most short figures:
/// on the screenshot of 2026-12-01, every count but one); a lone ring taken as "0"; and last the
/// recogniser shown just that cell. `witness` asks the recogniser about the cell as well whenever
/// the glyphs did not settle it, so that there are two readings to hold against each other.
///
/// `cells: false` leaves that last step out. The STATS lane reads a screenshot every look (twice a second),
/// and a cell is a request to the recogniser of its own: eight rows of them a second is a load
/// the recogniser was not under before, and it stopped answering fifteen minutes into the run
/// of 2026-12-02. A sweep, which is one pass with the game paused, asks.
func readRows(_ rows: [(row: StatsRow, label: Word)], shot: Shot, pixels: Pixels?, witness: Bool = false, cells: Bool = true) -> [ReadRow] {
    if matcherAvailable { _ = glyphTemplates() }
    let drawings = statsIndex
    var cut: [Int: [Piece]] = [:]
    if let pixels = pixels, let shortest = rows.map({ $0.label.box.height }).min() {
        let height = CGFloat(pixels.height), width = CGFloat(pixels.width), reach = shortest * 0.8
        for (index, placed) in rows.enumerated() {
            let band = max(0, Int((1 - placed.label.box.midY - reach) * height))..<min(pixels.height, Int((1 - placed.label.box.midY + reach) * height))
            guard band.lowerBound < band.upperBound else { continue }
            let pieces = glyphPieces(pixels, white: false, x: Int(0.55 * width)..<Int(0.97 * width), line: band)
            if !pieces.isEmpty { cut[index] = pieces }
        }
    }
    // A digit's height: the commonest height of all the glyphs.
    let unit = median(cut.values.flatMap { $0 }.map { $0.height })
    return rows.enumerated().map { index, placed in
        var read = ReadRow(row: placed.row)
        if let seen = placed.row.value { read.saw.append(seen) }
        func askCell() -> String? {
            let tall = placed.label.box.height
            let cell = CGRect(x: 0.55, y: placed.label.box.midY - tall * 1.2, width: 0.42, height: tall * 2.4).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
                let text = recognise(shot, region: cell, level: level).map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { return cleanFigure(text) }
            }
            return nil
        }
        if let pixels = pixels, let pieces = cut[index], let unit = unit {
            let top = pieces.filter { $0.height * 10 >= unit * 8 }.map { $0.y0 }.min() ?? pieces.map { $0.y0 }.min() ?? 0
            let run = GlyphRun(pieces: pieces, top: top, unit: unit)
            read.shapes = pieces.map { GlyphShape(pixels, $0, in: run, white: false) }
            if let spelled = spellFigure(read.shapes, in: drawings) {
                read.row.value = spelled
                read.by = .glyph
                return read
            }
        }
        var asked = false
        if placed.row.value != nil {
            read.by = .vote
        } else if let pixels = pixels, let pieces = cut[index], pieces.count == 1, isLoneZero(pixels, pieces[0]) {
            read.row.value = "0"
            read.by = .zero
        } else if !cells {
            asked = true
        } else if let text = askCell() {
            asked = true
            read.row.value = text
            read.by = .cell
            read.saw.append(text)
        } else {
            asked = true
        }
        if witness, cells, !asked, let text = askCell() { read.saw.append(text) }
        return read
    }
}

/// The same, as rows alone.
func readFigures(_ rows: [(row: StatsRow, label: Word)], shot: Shot, pixels: Pixels?, cells: Bool = true) -> [StatsRow] {
    readRows(rows, shot: shot, pixels: pixels, cells: cells).map { $0.row }
}

/// The rows outside Total Enemies, as a reading keeps them: by "Section/Label".
func otherStats(_ rows: [StatsRow]) -> [String: String] {
    var found: [String: String] = [:]
    for row in rows {
        // Total Enemies' own rows are read by glyph and checked, elsewhere. (With its heading off
        // the top of the screenshot such a row has no section.)
        let counted = (row.section == nil || row.section == "Total Enemies") && statNames.contains { $0.caseInsensitiveCompare(row.label) == .orderedSame }
        guard let value = row.value, !counted else { continue }
        found[row.key] = value
    }
    return found
}

/// One pass through the whole STATS list.
struct StatsSweep: Sendable {
    /// Sections in the order met, each with its rows in order.
    var sections: [(name: String, rows: [(label: String, value: String?)])] = []
    var pages = 0
    /// How the pass went down the list: "recorded" (filmed in one scroll, `sweepRecorded`) or "pages".
    var way = "pages"
    /// Why a recorded pass was not taken, when one was made and the pass went page by page after it.
    var dropped: String? = nil
    /// The tier and wave the list's title showed.
    var tier: Int? = nil
    var wave: Int? = nil
    /// How many screenshots each row was on.
    private var sightings: [String: Int] = [:]
    /// Each row as each screenshot showed it, and how its figure was last read.
    private var seen: [String: [ReadRow]] = [:]
    /// The section the last screenshot's last row stood in.
    private var lastPageEnded: String? = nil
    private(set) var readers: [String: FigureReader] = [:]

    /// How many figures were read each way.
    var readBy: [String: Int] {
        var counts: [String: Int] = [:]
        for section in sections { for row in section.rows { if let by = readers["\(section.name)/\(row.label)"] { counts[by.rawValue, default: 0] += 1 } } }
        return counts
    }

    /// A figure to teach the matcher: a row's glyphs from one screenshot, and what they spell.
    struct Lesson: Sendable {
        var cell: String
        var truth: String
        var shapes: [GlyphShape]
    }

    /// What this pass can teach. No rule says a figure here is right, so a figure is only taught
    /// when all of this holds:
    /// - the recogniser was asked about it at least twice (on two screenshots, which overlap, or
    ///   on one as the whole screenshot and again as the cell alone) and gave the same text
    ///   every time. The game is paused for a pass, so the figure itself does not move;
    /// - that text is a form the list writes (`FigureFormat`);
    /// - the glyphs cut from the screenshot are as many as the text's characters;
    /// - no glyph the matcher is already sure of says otherwise (`contradicted`).
    /// A figure the matcher spelled by itself has nothing to teach. And a drawing taught is not
    /// yet used: it has to be named the same at a second sighting (see GlyphLearner.swift).
    func lessons(contradicted: ([GlyphShape], [String]) -> Bool) -> [Lesson] {
        var found: [Lesson] = []
        for (cell, pages) in seen.sorted(by: { $0.key < $1.key }) {
            let witnesses = pages.flatMap { $0.saw }.map(FigureFormat.compact)
            guard witnesses.count >= 2, Set(witnesses).count == 1, let truth = witnesses.first, FigureFormat.of(truth) != nil else { continue }
            let letters = truth.map(String.init)
            for page in pages where page.by != .glyph && !page.saw.isEmpty && page.shapes.count == letters.count && !contradicted(page.shapes, letters) {
                found.append(Lesson(cell: cell, truth: truth, shapes: page.shapes))
            }
        }
        return found
    }
    /// Rows seen on one screenshot only and never with a figure are dropped: a line cut by the
    /// list's lower edge reads as a label of its own, with nothing beside it. Rows named in
    /// `kept` ("section/label") are known to be rows, and stay.
    mutating func settle(keeping kept: Set<String> = []) {
        for at in sections.indices {
            let name = sections[at].name
            sections[at].rows.removeAll { $0.value == nil && sightings["\(name)/\($0.label)", default: 0] < 2 && !kept.contains("\(name)/\($0.label)") }
        }
        sections.removeAll { $0.rows.isEmpty }
    }

    /// Adds a screenshot's rows. Screenshots overlap, so a row already held only has its figure
    /// filled in. A row with no heading above it on this screenshot is of the section the list was
    /// scrolled past the heading of: the one met just before the first heading the screenshot
    /// shows, or, on a screenshot with no heading, the one the last screenshot ended in. (It went
    /// under the last section that had a row of its label: Golden Tower is a row of Coins, Cash and
    /// more, and Cash's figure was Coins' in 16 of 161 filmed sweeps on 2026-12-04, the moment
    /// Coins' heading had gone above the frame and Cash's was on it.) Only with neither does the
    /// label say where it goes, and then the last section met. A figure spelled by glyph
    /// stands: one the recogniser gave on a later screenshot does not take its place (a row the
    /// list's edge cut was read "LS" for 15 on the survey of 2026-12-04, after its glyphs had been
    /// spelled whole). Nor does a figure that is no form the list writes (`FigureFormat`) take the
    /// place of one that is: the list stands still while it is read, so the two are one figure read
    /// twice, and the one that is no form is the misreading (ROUND STATS of 2026-12-04 read Inner
    /// Land Mines as "606.80B" on one screen and "606.80฿" on the next, and kept the second).
    mutating func add(_ rows: [StatsRow]) { add(rows.map { ReadRow(row: $0) }) }

    mutating func add(_ rows: [ReadRow]) {
        pages += 1
        let above = sectionAbove(firstHeading: rows.lazy.compactMap { $0.row.section }.first)
        defer { lastPageEnded = rows.last.map { $0.row.section ?? above ?? lastPageEnded } ?? lastPageEnded }
        for read in rows {
            let row = read.row
            let name = row.section ?? headingless(row.label, above: above) ?? "?"
            let at = sections.firstIndex { $0.name == name } ?? { sections.append((name, [])); return sections.count - 1 }()
            let key = "\(name)/\(row.label)"
            sightings[key, default: 0] += 1
            seen[key, default: []].append(read)
            let held = sections[at].rows.firstIndex(where: { $0.label == row.label })
            let spelled = readers[key] == .glyph && read.by != .glyph
            let formless = held.flatMap { sections[at].rows[$0].value }.map(isWrittenFigure) == true && !(row.value.map(isWrittenFigure) ?? false)
            let stands = spelled || formless
            if let by = read.by, row.value != nil, !stands { readers[key] = by }
            if let held = held {
                if let value = row.value, !stands { sections[at].rows[held].value = value }
            } else {
                sections[at].rows.append((row.label, row.value))
            }
        }
    }
    /// The section rows with no heading above them belong to, on a screenshot whose first heading
    /// is `firstHeading` (nil: it shows none). See `add`.
    private func sectionAbove(firstHeading: String?) -> String? {
        guard let heading = firstHeading else { return lastPageEnded }
        guard let at = sections.firstIndex(where: { $0.name == heading }) else { return sections.last?.name }
        return at > 0 ? sections[at - 1].name : nil
    }

    /// Where a row with no heading above it goes, the section scrolled past being `above`: there,
    /// when the list has such a row in it (`statsCatalog`); else in the last section met up to it
    /// that has a row of its label, for a heading the recogniser missed on the screenshot (Orbs
    /// above Total Enemies' rows, its heading unread, is still Killed With Effect Active's); else
    /// in `above`, or the last section met.
    private func headingless(_ label: String, above: String?) -> String? {
        if let above = above, StatsListMap.places[.init(section: above, row: label)] != nil { return above }
        let upTo = above.flatMap { name in sections.firstIndex { $0.name == name } } ?? sections.count - 1
        if upTo >= 0, let known = sections[...upTo].last(where: { $0.rows.contains { $0.label == label } }) { return known.name }
        return above ?? sections.last?.name
    }
    var rowCount: Int { sections.reduce(0) { $0 + $1.rows.count } }
    var object: [String: Any] {
        Dictionary(uniqueKeysWithValues: sections.map { section in
            (section.name, Dictionary(section.rows.map { ($0.label, $0.value ?? "") }, uniquingKeysWith: { first, _ in first }) as Any)
        })
    }
}

/// Scrolls the STATS list from its top to its end, reading every screenshot's rows. The modal
/// is opened and put on STATS if it is not. `keep` is given each screenshot, for --stats-survey.
/// The list is left at its end: the caller scrolls back to Total Enemies (`showStats`).
///
/// Where the list stands (`StatsListMap`) says how far its top is: it is dragged there at once,
/// with no look between the drags, and one look sees the top. An end is known by a drag that moved
/// the list less than the others (`StatsListMap.atEnd`): the page it brought is the last, and no
/// drag is made to find that nothing moves. Two looks with the same labels still end a pass.
/// Swipes the STATS list down quickly `count` times, so it is flung towards its top: a quick swipe
/// with no hold before the lift carries the list on after it, and the top stops it. Then waits
/// for it to come to rest. `list` is where the list stands on the screen (its middle across, and
/// its top and bottom), in screen points.
func flingStatsList(_ list: (x: CGFloat, top: CGFloat, bottom: CGFloat), count: Int = 3) {
    for index in 0..<count where !stopRequested {
        drag(from: CGPoint(x: list.x, y: list.top), to: CGPoint(x: list.x, y: list.bottom), settle: index < count - 1 ? 0.1 : 0, steps: 4, step: 0.012, hold: 0)
    }
    // At rest against its top: watched for, where it was a fixed 0.8 s.
    if waitUntilStill("the list after a fling", region: statsListRegion, frames: 3, deadline: 0.8) == nil { pause(0.1) }
}

/// What a pass down the list came to: read, filmed (its frames still being read), or nothing.
enum SweepPass {
    case read(StatsSweep)
    case filmed(FilmedPass)
    case none
}

func sweepStats(keep: ((Look, Int) -> Void)? = nil) -> StatsSweep? {
    switch passDownStats(keep: keep, deferReading: false) {
    case .read(let sweep): return sweep
    case .filmed(let pass):
        // Not asked for: read here.
        if case .read(let sweep) = readFilmedPass(pass, keep: keep) { return sweep }
        return nil
    case .none: return nil
    }
}

/// The pass down the list. With `deferReading` a pass that is filmed is given back as soon as the
/// filming is done, its frames still being read: the caller can set the game going again before
/// they are. A pass made page by page is read as it goes, as before.
func passDownStats(keep: ((Look, Int) -> Void)? = nil, deferReading: Bool, film: Bool = true) -> SweepPass {
    let clock = TimedScope("sweep: to the top and down the list"); defer { clock.end() }
    func statsLook() -> Look? {
        for _ in 0..<6 {
            guard !stopRequested, let seen = look() else { Thread.sleep(forTimeInterval: 0.3); continue }
            if unreadable(seen) != nil { return nil }
            if !seen.modalOpen { guard openModal() != nil else { return nil }; continue }
            if seen.onWaveInfo { if let tab = seen.tab(stats: true) { tap(tab) }; continue }
            return seen
        }
        return nil
    }
    /// The list's labels, which stay put while its figures move.
    func labels(_ seen: Look) -> String { statsRows(seen.words).map { $0.key }.joined(separator: "|") }
    func ends(_ seen: Look) -> (x: CGFloat, top: CGFloat, bottom: CGFloat)? {
        guard let title = seen.title else { return nil }
        let bounds = seen.window.bounds
        return (bounds.midX, bounds.minY + bounds.height * (1 - title.box.midY + 0.16), bounds.minY + bounds.height * 0.86)
    }
    let pitch = utilityState.home.withLock { $0?.pitch }
    func place(_ seen: Look) -> ListPlace? { StatsListMap.place(seen.words, pitch: pitch) }
    /// How far a drag moved the list between two looks, the way it was dragged (`down`), as a
    /// fraction of the height.
    func moved(_ before: Look, _ after: Look, down: Bool) -> Double? { listShift(from: before.words, to: after.words).map { down ? $0 : -$0 } }

    /// To the top: flung there by quick swipes (the list coasts on after each and stops at its top),
    /// and one look to see it there. Short of it, by the map, past the top by two rows; and a look
    /// the map cannot place, or one the top is not on yet, goes down a list's height at a time.
    /// (Those careful drags, made not to coast, were the only way until 2026-12-05: a section at a
    /// time, with a look between.)
    func toTop() -> Look? {
        guard var seen = statsLook(), let list = ends(seen) else { return nil }
        if !(place(seen)?.topInView ?? false) {
            flingStatsList(list)
            guard let next = statsLook() else { return nil }
            seen = next
        }
        if let at = place(seen), !at.topInView, let top = statsListTop(seen) {
            dragList(by: top - at.origin + 2 * at.pitch, in: seen.window, listTop: top)
            guard let next = statsLook() else { return nil }
            seen = next
        }
        for _ in 0..<30 {
            if place(seen)?.topInView ?? false { break }
            guard let list = ends(seen) else { return nil }
            drag(from: CGPoint(x: list.x, y: list.top), to: CGPoint(x: list.x, y: list.bottom), settle: 0.3)
            guard let next = statsLook() else { return nil }
            let asked = Double(list.bottom - list.top) / Double(seen.window.bounds.height)
            let startAbove = statsListTop(next).flatMap { top in place(next)?.startAbove(top) } ?? false
            let end = StatsListMap.atEnd(moved: moved(seen, next, down: true), asked: asked, usual: nil, same: labels(next) == labels(seen), endOutOfView: startAbove)
            seen = next
            if end { break }
        }
        return seen
    }
    guard var seen = toTop() else { return .none }
    // Down through it filmed in one scroll, when that can be made and covers the list.
    var dropped: String? = nil
    if film, let pass = filmPass(from: seen, pitch: pitch) {
        if deferReading { return .filmed(pass) }
        switch readFilmedPass(pass, keep: keep) {
        case .read(let recorded):
            return .read(recorded)
        case .dropped(let why):
            dropped = why
            FileHandle.standardError.write("sweep: the recorded pass was dropped (\(why)); the list is read page by page\n".data(using: .utf8)!)
            guard let top = toTop() else { return .none }
            seen = top
        case .notMade:
            break
        }
    }
    // Or a little over half a screen at a time, so every row is seen twice.
    var sweep = StatsSweep()
    sweep.dropped = dropped
    var previous: Look? = nil
    var usual: [Double] = []
    for _ in 0..<60 {
        guard let list = ends(seen) else { return sweep.pages > 0 ? .read(sweep) : .none }
        // Nothing moved: the page is the last one read.
        if let before = previous, labels(seen) == labels(before) { break }
        if let m = seen.title.flatMap({ firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: $0.text) }) { (sweep.tier, sweep.wave) = (Int(m[1]), Int(m[2])) }
        sweep.add(readRows(statsRowsPlaced(seen.words), shot: Shot(seen.image), pixels: Pixels(seen.image), witness: learningEnabled))
        keep?(seen, sweep.pages)
        if let before = previous, let last = ends(before) {
            // The drag that brought this page: short of the others, it met the list's end.
            let asked = 0.6 * Double(last.bottom - last.top) / Double(before.window.bounds.height)
            let went = moved(before, seen, down: false)
            let endBelow = place(seen)?.endBelow(listFoot) ?? false
            if StatsListMap.atEnd(moved: went, asked: asked, usual: middle(usual), same: false, endOutOfView: endBelow) { break }
            if let went = went { usual.append(went) }
        }
        previous = seen
        drag(from: CGPoint(x: list.x, y: list.bottom), to: CGPoint(x: list.x, y: list.bottom - (list.bottom - list.top) * 0.6), settle: 0.3)
        guard let next = statsLook() else { break }
        seen = next
    }
    sweep.settle()
    return .read(sweep)
}

/// How a recorded pass went.
enum RecordedPass {
    /// Not made: recording is off (TOWER_SWEEP=pages), the stream is not in use, or the map
    /// cannot place the look at the top.
    case notMade
    /// Made, and the frames do not cover the list: why not.
    case dropped(String)
    case read(StatsSweep)
}

/// The frames of a recorded pass, each read as it comes, three at a time.
final class FrameReader: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "sweep frames", attributes: .concurrent)
    private let group = DispatchGroup()
    private let slots = DispatchSemaphore(value: 3)
    private let witness: Bool
    private var count = 0
    private var read: [Int: (image: CGImage, words: [Word], rows: [ReadRow])] = [:]

    init(witness: Bool) { self.witness = witness }

    /// A frame to read. `words`, when the frame's words were read already (the look at the top
    /// of the list), are not read again.
    func add(_ image: CGImage, words known: [Word]? = nil) {
        let index = lock.withLock { () -> Int in
            defer { count += 1 }
            return count
        }
        group.enter()
        queue.async { [self] in
            slots.wait()
            defer {
                slots.signal()
                group.leave()
            }
            let words = known ?? recognise(image)
            let rows = readRows(statsRowsPlaced(words), shot: Shot(image), pixels: Pixels(image), witness: witness)
            lock.withLock { read[index] = (image, words, rows) }
        }
    }

    /// Every frame, read, in the order taken: once all are.
    func all() -> [(image: CGImage, words: [Word], rows: [ReadRow])] {
        group.wait()
        return lock.withLock { read.sorted { $0.key < $1.key }.map { $0.value } }
    }
}

/// The pass down the list, filmed: from its top (`seen`), the list is dragged to its end at an
/// even speed without a stop while the window's stream keeps a frame every so often
/// (`sweepRecording`), and the frames are read as they come, three at a time. A page-by-page pass
/// spent about a second on each of thirteen drags, held and settled before each look.
///
/// The pass is taken only when every two frames in a row overlap and the last shows the list's
/// end (`StatsListMap.recordingGap`). The list is left at its end, as by the page-by-page pass.
/// The first frame is the look at the top, at rest; the last, the list at rest at its end.
func sweepRecorded(from seen: Look, pitch: Double?, keep: ((Look, Int) -> Void)?) -> RecordedPass {
    switch filmPass(from: seen, pitch: pitch) {
    case .none: return .notMade
    case .some(let pass): return readFilmedPass(pass, keep: keep)
    }
}

/// A pass down the list that has been filmed, its frames still being read (`FrameReader`).
struct FilmedPass: @unchecked Sendable {
    let reader: FrameReader
    let pitch: Double
    let window: GameWindow
}

/// The part of the window the STATS list scrolls in, in the recogniser's fractions: for telling
/// when it has come to rest (`waitUntilStill`).
let statsListRegion = CGRect(x: 0.15, y: 0.06, width: 0.7, height: 0.66)

/// What the survival and Utility readers read of a STATS picture: the modal's list with its
/// headings, down to its foot and up to the tab bar (`statsListRegion` cuts a row at each end), and
/// on a ROUND STATS page its first rows, which stand higher (to 0.78). The words outside it, the
/// battle behind the modal, the cash and the title, are left unread.
let statsReadRegion = CGRect(x: 0.12, y: 0.015, width: 0.76, height: 0.79)

/// The modal's title ("Tier 2 - Wave 2", at 0.82 to 0.85 down from the top in the kept pictures),
/// read with `statsReadRegion` when the wave is to be read off it.
let statsTitleRegion = CGRect(x: 0.12, y: 0.80, width: 0.76, height: 0.08)

/// Films the pass down the list: the frames go to a `FrameReader` as they come, and are read
/// there, three at a time; this does not wait for them. Nil when no film can be made (recording
/// is off, the stream is not in use, or the map cannot place the look at the top).
func filmPass(from seen: Look, pitch: Double?) -> FilmedPass? {
    let clock = TimedScope("sweep: filmed"); defer { clock.end() }
    let setting = sweepRecording
    guard setting.on, let place = StatsListMap.place(seen.words, pitch: pitch), let last = place.y(of: StatsListMap.last) else { return nil }
    // Past the end by three tenths of the height: the list stops there.
    let distance = last + place.pitch / 2 - listFoot + 0.3
    let presses = StatsListMap.sweepPresses(distance: distance, speed: setting.speed)
    guard !presses.isEmpty else { return nil }
    let reader = FrameReader(witness: learningEnabled)
    // The top at rest is the first frame, read whole; its words are in hand already.
    reader.add(seen.image, words: seen.words)
    guard camera.record(seen.window, every: setting.every, deliver: { image, _ in reader.add(image) }) else { return nil }
    let window = seen.window
    clickWindow = window
    let x = window.bounds.midX, from = window.bounds.minY + window.bounds.height * 0.9
    for press in presses where !stopRequested {
        drag(from: CGPoint(x: x, y: from), to: CGPoint(x: x, y: from - window.bounds.height * press.distance), settle: 0, steps: press.steps, step: press.step, hold: 0)
    }
    // The list springs back from past its end: the page it comes to rest on is the last frame.
    // (It was a fixed 0.4 s.)
    let rest = waitUntilStill("the list at its end", region: statsListRegion, frames: 3, deadline: 0.6, in: window)
    camera.stopRecording()
    if let rest = rest ?? picture(of: window) { reader.add(rest) }
    return FilmedPass(reader: reader, pitch: place.pitch, window: window)
}

/// Reads a filmed pass, once every frame has been read: whether the frames cover the list, and
/// what they show of it.
func readFilmedPass(_ pass: FilmedPass, keep: ((Look, Int) -> Void)? = nil) -> RecordedPass {
    let clock = TimedScope("sweep: the frames read"); defer { clock.end() }
    let window = pass.window
    let frames = pass.reader.all()
    if let why = StatsListMap.recordingGap(frames.map { $0.words }, pitch: pass.pitch) { return .dropped(why + ", \(frames.count) frames") }
    var sweep = StatsSweep()
    sweep.way = "recorded"
    let misread = StatsListMap.headingsSeenOnce(frames.map { $0.words })
    for (index, frame) in frames.enumerated() {
        if let m = frame.words.first(where: { firstMatch(titlePattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil })
            .flatMap({ firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: $0.text) }) {
            (sweep.tier, sweep.wave) = (Int(m[1]), Int(m[2]))
        }
        // A frame taken while the list moved has a row cut by each of the list's edges, which the
        // recogniser reads as rows of their own ("Lana Mlnes", "uems"): its first and last rows
        // are left to the frames either side, where they stand whole. The first frame and the
        // last show the list at rest, at its top and at its end, and are read whole.
        let moving = index > 0 && index < frames.count - 1
        // Rows under a heading that is a misreading go by the headings they had on the frames before.
        let rows = (moving ? Array(frame.rows.dropFirst().dropLast()) : frame.rows).map { read -> ReadRow in
            guard let section = read.row.section, misread.contains(section) else { return read }
            var row = read
            row.row.section = nil
            return row
        }
        sweep.add(rows)
        keep?(Look(window: window, image: frame.image, words: frame.words), sweep.pages)
    }
    sweep.settle()
    return .read(sweep)
}

var statsSectionsPath: String { "\(outDir)/stats-sections.jsonl" }

/// Whether a sweep of the whole STATS list falls due: `every` waves (0: never) on from the wave
/// of the last one (`since`), by the wave numbers the title shows, so that waves skipped count as
/// gone by. `ahead` brings it so many waves early, for a sweep made under the pause of a visit to
/// the upgrade panel; at least one wave goes by all the same.
///
/// `trips` is how many waves the title has shown since (the driver's trips), when it is known: at
/// least half as many must have been seen as the numbers counted. A Wave Skip card skips a wave
/// in five or so and leaves the count as it was; a tournament's Intro Sprint, whose title goes
/// ten at a time, would otherwise have a sweep on almost every wave (16 sweeps in 28 waves, 342 s
/// paused against 87 s played, on 2026-12-05).
func sweepDue(every: Int, wave: Int?, since: Int?, trips: Int? = nil, ahead: Int = 0) -> Bool {
    guard every > 0, let wave = wave, let since = since else { return false }
    let need = max(1, every - ahead)
    if let trips = trips, trips < (need + 1) / 2 { return false }
    return wave - since >= need
}

/// The wave a sweep was made at: the one its own screenshots' title showed (`swept`), which may be
/// on from the title the driver last saw (the wave turned while the game was being paused), when
/// it is no lower than that and not far past it; else the driver's. (The driver's alone was taken,
/// so a sweep at 370 that saw 380 was counted from 370 and made again at 380, with the same
/// figures, on 2026-12-05.)
func sweptAt(title: Int?, swept: Int?, every: Int) -> Int? {
    guard let swept = swept else { return title }
    guard let title = title else { return swept }
    return swept >= title && swept - title <= 2 * max(every, 10) ? swept : title
}

/// Whether the run's sweep is due at the wave the driver is on (`sweepDue`), or within `ahead`
/// waves. The count starts at the first wave seen, of the run and of each battle, and again
/// whenever the title shows a wave lower than the one counted from.
func sweepIsDue(ahead: Int = 0) -> Bool {
    guard let wave = driver.wave else { return false }
    // A film that did not cover the list: made again once the wave has moved on.
    if let dropped = driver.sweepRetryAfterWave, wave > dropped { return true }
    if driver.lastSweepWave.map({ $0 > wave }) ?? true {
        driver.lastSweepWave = wave
        driver.lastSweepTrip = driver.tripsBegun
    }
    return sweepDue(every: options.statsSweep, wave: wave, since: driver.lastSweepWave,
                    trips: driver.lastSweepTrip.map { driver.tripsBegun - $0 }, ahead: ahead)
}

/// --stats-sweep, during a run: one pass through the list, written as a line of
/// stats-sections.jsonl, and back to Total Enemies.
///
/// The game is paused for the pass, so that no wave goes by unread and the figures are all of
/// one moment; but only for as long as the list is being filmed. The film's frames are read on a
/// lane of their own (`sweepFinisher`) once the game is going again, and the sweep is recorded
/// when they have been (`takeFinishedSweeps`). It was paused for all of it: the frames read, the
/// list scrolled back to Total Enemies, about 19 s a sweep, against about 4 s of filming. A pass
/// made page by page (no stream to film, or two films in a row that did not cover the list) is
/// read as it goes, paused, as before.
///
/// `handedOver`: a visit to the upgrade panel has the game paused and the modal closed already.
func sweepDuringRun(handedOver: PausedForWork? = nil) {
    let clock = TimedScope("sweep"); defer { clock.end() }
    let began = AwakeClock()
    var laps = Laps()
    let filmedAt = captureStamp().name, filmedTitle = lastPanelKey
    // How long the game stood still for the sweep: from the clicks that pause it (or from the
    // hand-over) to the ones that set it going again.
    let paused = handedOver.map { PausedForWork(pause: $0.pause, closed: $0.closed, since: AwakeClock()) } ?? pauseForWork("sweep")
    laps.lap("sweep: pause")
    // After films that did not cover the list, a few sweeps go page by page, with no film.
    let pageByPage = driver.pagedSweepsLeft > 0
    if pageByPage { driver.pagedSweepsLeft -= 1 }
    // The modal opened by its tile; failing that, the pass opens it the careful way (`statsLook`).
    if !stopRequested, paused.pause != .battleOver, paused.paused { _ = openModalQuick() }
    let pass: SweepPass = stopRequested || paused.pause == .battleOver ? .none : passDownStats(deferReading: !pageByPage, film: !pageByPage)
    laps.lap("sweep: the pass")
    let resumed = resumeAfterWork(paused, what: "for a sweep of STATS")
    laps.lap("sweep: unpause")
    // Back to Total Enemies with the game going: the list is at its end.
    var found = false
    if resumed.back == .battleOver {
        // The battle ended as the sweep did: the loop's next look finds its GAME STATS box.
        print(timePrefix(stamp()) + paint("the battle ended while the speed was being set after the sweep", .dim))
    } else if !stopRequested, paused.pause != .battleOver {
        _ = openModalQuick()
        found = showStats(back: true) != nil
    }
    laps.lap("sweep: back to Total Enemies")
    if found {
        statsLost.store(false, ordering: .relaxed)
        statsSearchFailedAt = nil
    }
    nothingKnownSince = nil
    // The next sweep is counted from the wave this one was made at: the driver's title now, and
    // the sweep's own once its frames have been read (`recordSweep`, `sweptAt`).
    let sweptAt = driver.wave
    driver.lastSweepWave = sweptAt ?? driver.lastSweepWave
    driver.lastSweepTrip = driver.tripsBegun
    driver.sweepRetryAfterWave = nil
    // The game stood still for the sweep: the wave has not been standing all that time.
    driver.waveSeenAt = Date()
    let pausedSeconds = paused.paused ? resumed.pausedSeconds : nil
    if let held = pausedSeconds { driver.held(held) }
    // What the sweep is recorded with is taken now, as it was made: its frames may be read after
    // the battle has moved on, or ended and another begun.
    let made = SweepMade(at: filmedAt, title: filmedTitle, wave: sweptAt, began: began, seconds: began.seconds(), pausedSeconds: pausedSeconds, paused: paused.paused,
                         backOnTotalEnemies: found, battle: driver.battles, wavesNotShown: driver.wavesNotShownThisBattle, wavesUnseen: driver.wavesUnseenThisBattle)
    switch pass {
    case .read(let sweep):
        recordSweep(sweep, made, taught: paused.paused ? learnMore(sweep) : (taught: 0, learned: 0))
    case .filmed(let film):
        sweepFinisher.finish(film, made)
    case .none:
        print(timePrefix(stamp()) + warning("the STATS list could not be swept this time."))
    }
}

/// A sweep as it was made, for recording once its frames have been read.
struct SweepMade: Sendable {
    /// When it was filmed, and the title then.
    var at: String
    var title: String?
    var wave: Int?
    var began: AwakeClock
    /// How long the driver spent on it: from the pause to STATS again (its frames read after).
    var seconds: Double
    var pausedSeconds: Double?
    var paused: Bool
    var backOnTotalEnemies: Bool
    /// The battle it was made in, and the wave numbers gone by unseen in it so far.
    var battle: Int
    var wavesNotShown: Int
    var wavesUnseen: Int
}

/// Reads filmed passes once the game is going again: waits for their frames, checks that they
/// cover the list, puts the sweep together and learns from it (the frames were taken with the
/// game paused). The driver takes each finished one on its next pass (`takeFinishedSweeps`):
/// events are written from its thread.
final class SweepFinisher: @unchecked Sendable {
    private let lane = Lane("sweep reader")
    private let finished = Mutex<[(made: SweepMade, outcome: RecordedPass, taught: (taught: Int, learned: Int))]>([])

    func finish(_ pass: FilmedPass, _ made: SweepMade) {
        lane.async { [self] in
            let outcome = readFilmedPass(pass)
            var taught = (taught: 0, learned: 0)
            if case .read(let sweep) = outcome, made.paused { taught = learnMore(sweep) }
            finished.withLock { $0.append((made, outcome, taught)) }
        }
    }

    /// The sweeps whose frames have been read, oldest first.
    func take() -> [(made: SweepMade, outcome: RecordedPass, taught: (taught: Int, learned: Int))] {
        finished.withLock { all in
            defer { all = [] }
            return all
        }
    }

    func drain() { lane.drain() }
}

let sweepFinisher = SweepFinisher()

/// Records the sweeps whose frames have been read since the last pass of the loop. A film that
/// did not cover the list is made again at the next wave; after two in a row the next sweep goes
/// page by page. Called on the driver's thread.
func takeFinishedSweeps() {
    for done in sweepFinisher.take() {
        switch done.outcome {
        case .read(let sweep):
            driver.sweepsDroppedInARow = 0
            recordSweep(sweep, done.made, taught: done.taught)
        case .dropped(let why):
            driver.sweepsDroppedInARow += 1
            driver.sweepRetryAfterWave = done.made.wave
            let paged = driver.sweepsDroppedInARow >= 2
            if paged {
                driver.sweepsDroppedInARow = 0
                driver.pagedSweepsLeft = 5
            }
            recordEvent("statsSweep", ["dropped": why, "paused": done.made.paused, "pausedSeconds": ((done.made.pausedSeconds ?? 0) * 100).rounded() / 100,
                                       "seconds": (done.made.seconds * 100).rounded() / 100, "battle": done.made.battle],
                        at: done.made.at, title: done.made.title)
            print(timePrefix(stamp()) + warning("the filmed sweep did not cover the STATS list (\(why)): it is made again at the next wave"
                + (paged ? "; that and the four after it page by page, not filmed." : ".")))
        case .notMade:
            break
        }
    }
}

/// Writes a sweep: its line of stats-sections.jsonl, its event, the dashboard's record of it, the
/// counts it read, and a line of the log.
func recordSweep(_ sweep: StatsSweep, _ made: SweepMade, taught: (taught: Int, learned: Int)) {
    guard sweep.rowCount > 0 else {
        print(timePrefix(stamp()) + warning("the STATS list could not be swept this time."))
        return
    }
    let seconds = made.seconds
    let paused = made.paused
    // The wave the sweep was made at, by its own title (`sweptAt`): the next sweep is counted from
    // it, when it is on from where the driver counted when the sweep was made, in the same battle.
    let sweptWave = sweptAt(title: made.wave, swept: sweep.wave, every: options.statsSweep)
    if let wave = sweptWave, made.battle == driver.battles, let counted = driver.lastSweepWave, wave > counted, made.wave == counted {
        driver.lastSweepWave = wave
    }
    let sweptTier = sweep.tier ?? titleTierWave(made.title).tier
    let sweptKey = sweptWave.flatMap { wave in sweptTier.map { "Tier\($0)-Wave\(wave)" } } ?? made.title
    let how: [String: Any] = ["readBy": sweep.readBy, "taught": taught.taught, "learned": taught.learned]
    // The names as the game writes them (StatsNames.swift); `sectionsRaw` keeps what was read.
    let named = foldStatsSections(sweep.object as? [String: [String: String]] ?? [:])
    namesTally.withLock { $0.add(named.names) }
    let fields = how.merging(nameFields(named.names, raw: "sectionsRaw", flagged: "sectionsFlagged", aside: "sectionsAside")) { first, _ in first }
    append(eventLine("statsSweep", ["sections": named.sections, "seconds": (seconds * 100).rounded() / 100, "paused": paused, "battle": made.battle].merging(fields) { first, _ in first },
                     at: made.at, title: sweptKey), to: statsSectionsPath)
    if outputView == .dashboard {
        let record = SweepRecord(wave: titleWave(sweptKey), sections: named.sections)
        onMain { dashboardModel.record(record) }
    }
    // Wave numbers the title jumped over this battle, beside the game's own count of the waves
    // its Wave Skip card skipped: the two should keep step.
    // The numbers the title was found past on coming back to it are given apart: the game's own
    // count lies between the tool's without them and with them. `sweepWave` is the wave the
    // sweep's own screenshots showed, which may be one on from the title the driver last saw.
    // The tool's two counts are as of the title it saw when the sweep was made (`wavesCountedTo`),
    // which may be behind `sweepWave`: the waves between are in neither yet.
    var gaps: [String: Any] = ["wavesNotShown": made.wavesNotShown, "wavesUnseen": made.wavesUnseen, "battle": made.battle]
    if let wave = made.wave { gaps["wavesCountedTo"] = wave }
    if let wave = sweep.wave { gaps["sweepWave"] = wave }
    if let skipped = named.sections["Counts"]?["Waves Skipped"] { gaps["wavesSkipped"] = skipped }
    // Second Wind and Demon Mode, as the Utility visits read them (DemonMode.swift).
    let counts = named.sections["Counts"] ?? [:]
    if counts[secondWindName] != nil || counts[demonModeName] != nil {
        let sighting = CountsSighting(secondWind: counts[secondWindName].flatMap { Int($0) }, demonMode: counts[demonModeName].flatMap { Int($0) },
                                      tier: titleTierWave(made.title).tier, wave: sweep.wave ?? made.wave)
        countsSightings.withLock { $0.append(sighting) }
    }
    // How the pass went down the list, and over how many screenshots (frames, when filmed).
    var way: [String: Any] = ["way": sweep.way, "pages": sweep.pages]
    if let dropped = sweep.dropped { way["recordingDropped"] = dropped }
    var held: [String: Any] = [:]
    if paused { held["pausedSeconds"] = ((made.pausedSeconds ?? seconds) * 100).rounded() / 100 }
    recordEvent("statsSweep", ["sections": sweep.sections.count, "rows": sweep.rowCount, "seconds": (seconds * 100).rounded() / 100, "paused": paused,
                               "backOnTotalEnemies": made.backOnTotalEnemies].merging(held) { first, _ in first }.merging(how) { first, _ in first }
                    .merging(gaps) { first, _ in first }.merging(way) { first, _ in first },
                at: made.at, title: made.title)
    let pausedText = made.pausedSeconds.map { String(format: " (the game paused %.1fs of it)", $0) } ?? ""
    print(timePrefix(stamp()) + paint("STATS swept: \(sweep.rowCount) rows in \(sweep.sections.count) sections, \(sweep.readBy["glyph"] ?? 0) read by glyph, in \(String(format: "%.0f", seconds))s\(pausedText)"
        + (sweep.way == "recorded" ? ", filmed in one scroll (\(sweep.pages) frames)" : ", page by page (\(sweep.pages) pages)")
        + (paused ? "." : ". The game could not be paused for it."), .dim))
}

/// --stats-survey: one pass through the list, each screenshot kept, and the list of sections
/// and rows printed and written to stats-survey.json. It scrolls the list and changes nothing else.
func surveyStats() {
    guard AXIsProcessTrusted() else { fail("--stats-survey scrolls the STATS list, which needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil { fail("--stats-survey cannot click in the background on this system. Run it with --foreground-clicks instead.") }
    print("Surveying the STATS tab: the list is scrolled from its top to its end. Start a battle first.")
    // The screenshots are written after the pass, which is timed without them.
    let began = Date()
    var kept: [(page: Int, image: CGImage)] = []
    let swept = sweepStats(keep: { seen, page in kept.append((page, seen.image)) })
    let seconds = Date().timeIntervalSince(began)
    for (page, image) in kept { writePNG(image, to: "\(outDir)/survey-\(String(format: "%02d", page)).png") }
    guard let sweep = swept, sweep.rowCount > 0 else {
        fail("could not read the STATS list. Is a battle showing, with nothing over the game's window?")
    }
    for section in sweep.sections {
        print(paint(section.name, .bold))
        for row in section.rows { print(surveyLine(row.label, row.value, sweep.readers["\(section.name)/\(row.label)"])) }
    }
    let object: [String: Any] = ["sections": sweep.sections.map { ["name": $0.name, "rows": $0.rows.map { ["label": $0.label, "value": $0.value ?? ""] }] as [String: Any] }]
    if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
        FileManager.default.createFile(atPath: "\(outDir)/stats-survey.json", contents: data)
    }
    print("\(sweep.rowCount) rows in \(sweep.sections.count) sections, from \(sweep.pages) screenshots (\(sweep.way == "recorded" ? "filmed in one scroll" : "page by page")"
        + (sweep.dropped.map { "; the recording was dropped: \($0)" } ?? "") + String(format: ", %.1fs", seconds) + "). Written to \(outDir)/stats-survey.json.")
    print(readBySummary(sweep))
    _ = showStats(back: true)
}

private func surveyLine(_ label: String, _ value: String?, _ by: FigureReader?) -> String {
    "  " + label.padding(toLength: 34, withPad: " ", startingAt: 0) + (value ?? paint("(no figure read)", .yellow)).padding(toLength: 16, withPad: " ", startingAt: 0)
        + paint(by.map { $0 == .glyph ? "glyph" : $0 == .zero ? "ring" : $0 == .cell ? "recogniser (cell)" : "recogniser" } ?? "", .dim)
}

private func readBySummary(_ sweep: StatsSweep) -> String {
    let by = sweep.readBy
    return "Read by glyph: \(by["glyph"] ?? 0). By the recogniser: \((by["vote"] ?? 0) + (by["cell"] ?? 0)). Lone rings taken as 0: \(by["zero"] ?? 0)."
}

/// --learn-survey: reads the screenshots a --stats-survey kept (they are one pass through the
/// list) and learns from them as a pass during a run does. Nothing is clicked and no game is
/// needed. Reading the same folder again teaches nothing new (it is the same sighting), but
/// shows what the matcher now reads by itself.
func learnSurvey(_ folder: String) {
    let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasPrefix("survey-") && $0.hasSuffix(".png") }.sorted()
    guard !files.isEmpty else { fail("no survey-NN.png screenshots in \(folder). They are kept by --stats-survey.") }
    learningPersists = true
    var sweep = StatsSweep()
    for file in files {
        autoreleasepool {
            guard let image = loadImage("\(folder)/\(file)") else { print(warning("\(file)  could not be read")); return }
            let words = recognise(image)
            if let m = words.lazy.compactMap({ firstMatch(#"^Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }).first {
                (sweep.tier, sweep.wave) = (Int(m[1]), Int(m[2]))
            }
            sweep.add(readRows(statsRowsPlaced(words), shot: Shot(image), pixels: Pixels(image), witness: true))
        }
    }
    sweep.settle()
    for section in sweep.sections {
        print(paint(section.name, .bold))
        for row in section.rows { print(surveyLine(row.label, row.value, sweep.readers["\(section.name)/\(row.label)"])) }
    }
    let taught = learnMore(sweep, run: "survey:" + (folder as NSString).lastPathComponent)
    print("\(sweep.rowCount) rows in \(sweep.sections.count) sections, from \(files.count) screenshots.")
    print(readBySummary(sweep))
    print("Figures two readings agreed on and the matcher could not yet spell: \(taught.taught). Drawings learned from them: \(taught.learned)."
        + (waitingSummary.map { " Waiting for a second sighting: \($0)." } ?? ""))
}
