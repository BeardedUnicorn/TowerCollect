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
    /// The recogniser doubted a word of the figure (`Word.doubted`).
    var doubted = false
    var key: String { "\(section ?? "?")/\(label)" }
}

/// The rows of the STATS list in a look's words, top to bottom. A line with one centred word is
/// a heading; a line with a word in the left half and another starting in the right half is a
/// row. The modal's title and its two tabs are neither.
func statsRows(_ words: [Word]) -> [StatsRow] { statsRowsPlaced(words).map { $0.row } }

/// A figure with the recogniser's lookalikes put right, when that makes it a number: a lone "O"
/// is the game's zero, and a Cyrillic "З" its three. Anything else is left as it was read.
///
/// So is what the text allows one reading of and changes no digit (`mendFigureCertain`): a baht
/// sign for the B ("5.73฿"), a mark after the figure ("2787 [1.4%]]"), a time's "s" read as a 5
/// ("6h 59m 445", 88 of the 26,668 Game Times of 18 runs) or its zero as an O ("Os", 92 of them).
func cleanFigure(_ text: String) -> String {
    let cleaned = cleanedFigure(text)
    return isWrittenFigure(cleaned) ? cleaned : mendFigureCertain(text)?.text ?? cleaned
}

private func cleanedFigure(_ text: String) -> String {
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
            rows.append((StatsRow(section: section, label: label, value: value.isEmpty ? nil : cleanFigure(value), doubted: values.contains { $0.doubted }), first))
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
    /// The row stands at the list's edge and its glyphs are shorter than a digit: the edge cuts
    /// it. What the recogniser makes of half a row is no reading of it ("Golden Tower 34824
    /// [14.0%]" came back as "uutuer ruvver 040<4{14.070]", wave 3101 of 2026-12-07).
    var cut = false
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
/// `cells: false` leaves that last step out. While the tool stayed on STATS (until 2026-12-05) the
/// STATS lane read a screenshot every look, twice a second, and a cell is a request to the
/// recogniser of its own: eight rows of them a second is a load the recogniser was not under
/// before, and it stopped answering fifteen minutes into the run of 2026-12-02. A sweep, which is
/// one pass through the list, asks.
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
    // The rows at the list's two edges: the highest and the lowest on the screenshot.
    let edges = Set([rows.indices.max { rows[$0].label.box.midY < rows[$1].label.box.midY }, rows.indices.min { rows[$0].label.box.midY < rows[$1].label.box.midY }].compactMap { $0 })
    return rows.enumerated().map { index, placed in
        var read = ReadRow(row: placed.row)
        if let seen = placed.row.value { read.saw.append(seen) }
        // Every figure has a digit, and a digit is `unit` tall: an edge row whose tallest glyph is
        // a tenth short of that is cut by the edge. (Three rows at least, for the unit to be a whole row's.)
        if rows.count >= 3, edges.contains(index), let pieces = cut[index], let unit = unit, let tallest = pieces.map({ $0.height }).max(), tallest * 10 < unit * 9 {
            read.cut = true
        }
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

/// The rows beside the counts as a reading keeps them, and those it does not.
///
/// A row is kept when its figure was spelled from its glyphs, or is a form the list writes (and,
/// where it writes a share, the share is its count over `total`, the Total Enemies of the same
/// screenshot). A figure that is not is put right where the text allows one reading
/// (`mendFigure`: a suffix's lookalike, a stray mark, a bracket or a percent sign the share
/// settles). What is left is `unread`, by its key and as the recogniser gave it: on the 18 runs
/// of 2026-12-05 to 2026-12-07 1.6% of these rows were written down as figures no game writes
/// ("3 40R", "1910.470]"), and the sweep filmed with the screenshot had each of them right. A row
/// the list's edge cuts (`ReadRow.cut`) is in neither.
func settledMore(_ rows: [ReadRow], total: ClosedRange<Double>?) -> (more: [String: String], unread: [String: String]) {
    var more: [String: String] = [:], unread: [String: String] = [:]
    for read in rows where !read.cut {
        guard let (key, value) = otherStats([read.row]).first else { continue }
        // A name that is no row's, however its figure was read: "an 42424" stood under Total
        // Enemies at wave 2293 of 2026-12-07, the Tank row with its label half read.
        if StatsNames.places(of: read.row.label).isEmpty { unread[key] = value; continue }
        if read.by == .glyph || read.by == .zero { more[key] = value; continue }
        // A figure the recogniser itself doubted is not taken on its word.
        if read.row.doubted { unread[key] = value; continue }
        // Only Killed With Effect Active writes a share: a row under it, or one with no heading
        // on the screenshot whose figure has a bracket or a percent sign in it.
        let section = read.row.section.flatMap { StatsNames.section($0) }
        let shared = section == shareSection || (section == nil && value.contains(where: { "[%]".contains($0) }))
        let witness = FigureWitness(total: shared ? total : nil)
        if figureSuspect(value, total: witness.total) == nil {
            more[key] = value
        } else if !isWrittenFigure(value), let mended = mendFigure(value, witness) {
            more[key] = mended.now
        } else {
            unread[key] = value
        }
    }
    return (more, unread)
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
    /// How many screenshots a row was seen on.
    func sightings(of section: String, _ label: String) -> Int { sightings["\(section)/\(label)", default: 0] }

    /// Takes a row out: one found to be another row misread.
    mutating func remove(_ label: String, from section: String) {
        guard let at = sections.firstIndex(where: { $0.name == section }) else { return }
        sections[at].rows.removeAll { $0.label == label }
        if sections[at].rows.isEmpty { sections.remove(at: at) }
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
    /// scrolled past the heading of: the one above the first heading the screenshot shows, in the
    /// list's own order (`StatsNames.before`; for a heading that is not the game's, the one met
    /// just before it), or, on a screenshot with no heading, the one the last screenshot ended
    /// in. (The one met last stood in for a heading not met yet, and a heading misread "counts"
    /// was met after Enemies Hit By: in 12 filmed sweeps up to 2026-12-08 the end of Enemies Hit
    /// By went under it, and its Flame Bot took the place of Damage Blocked's.) (It went
    /// under the last section that had a row of its label: Golden Tower is a row of Coins, Cash and
    /// more, and Cash's figure was Coins' in 16 of 161 filmed sweeps on 2026-12-04, the moment
    /// Coins' heading had gone above the frame and Cash's was on it.) Only with neither does the
    /// label say where it goes, and then the last section met. A figure spelled by glyph
    /// stands: one the recogniser gave on a later screenshot does not take its place (a row the
    /// list's edge cut was read "LS" for 15 on the survey of 2026-12-04, after its glyphs had been
    /// spelled whole). Nor does a figure that is no form the list writes (`FigureFormat`) take the
    /// place of one that is: the two are one row read twice (a moment apart, when the list is
    /// filmed with the game going), and the one that is no form is the misreading (ROUND STATS of 2026-12-04 read Inner
    /// Land Mines as "606.80B" on one screen and "606.80฿" on the next, and kept the second).
    mutating func add(_ rows: [StatsRow]) { add(rows.map { ReadRow(row: $0) }) }

    mutating func add(_ all: [ReadRow]) {
        // A row the list's edge cuts is left to the screenshot that shows it whole.
        // A heading goes by the game's name for it: read "counts", it is still Counts, and makes
        // no section of its own after the ones met since.
        let rows = all.filter { !$0.cut }.map { read -> ReadRow in
            guard let section = read.row.section, let named = StatsNames.section(section), named != section else { return read }
            var read = read
            read.row.section = named
            return read
        }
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
        // The list's own order says what is above a heading of the game's, met yet or not.
        if StatsNames.sections.contains(heading) { return StatsNames.before(heading) }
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
    /// The rows whose figure was spelled from its glyphs, under the game's own names.
    var spelledRows: Set<String> {
        Set(sections.flatMap { section in
            section.rows.filter { readers["\(section.name)/\($0.label)"] == .glyph }.map { row in
                let name = StatsNames.section(section.name) ?? section.name
                return "\(name)/\(StatsNames.row(row.label, in: name) ?? row.label)"
            }
        })
    }
    /// Gives a row its figure, by its section's and its own name in the list.
    mutating func put(_ value: String?, for label: String, in section: String) {
        guard let at = sections.firstIndex(where: { $0.name == section }), let row = sections[at].rows.firstIndex(where: { $0.label == label }) else { return }
        sections[at].rows[row].value = value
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
            if seen.onWaveInfo { if let tab = seen.tab(stats: true) { tap(tab, purpose: .modal) }; continue }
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
    let pitch: Double? = nil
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
    if film, let pass = filmPass(from: seen, pitch: pitch, keepImages: keep != nil) {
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

/// The frames of a recorded pass of STATS, each read as it comes (`FilmFrameReader`): the list's
/// part of the frame only (`statsReadRegion`), then its rows, figures spelled by glyph where they can be.
typealias StatsFrameReader = FilmFrameReader<[ReadRow]>

func statsFrameReader(witness: Bool, keepImages: Bool, unread: Bool = false) -> StatsFrameReader {
    FilmFrameReader("sweep frames", keepImages: keepImages, unread: unread) { image, known in
        let words = known ?? filmWords(image, regions: [statsReadRegion])
        return (words, readRows(statsRowsPlaced(words), shot: Shot(image), pixels: Pixels(image), witness: witness))
    }
}

/// A pass down the list that has been filmed, its frames still being read (`StatsFrameReader`).
struct FilmedPass: @unchecked Sendable {
    let reader: StatsFrameReader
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
/// is off, the stream is not in use, or the map cannot place the look at the top). `unread` makes
/// the film for its stops alone: `onStop` has their pictures, and no frame is read.
func filmPass(from seen: Look, pitch: Double?, keepImages: Bool = false, unread: Bool = false, stops: [StatsListMap.Item] = [],
              onStop: ((StatsListMap.Item, CGImage) -> Void)? = nil) -> FilmedPass? {
    let clock = TimedScope("sweep: filmed"); defer { clock.end() }
    let setting = sweepRecording
    guard setting.on, let place = StatsListMap.place(seen.words, pitch: pitch), let last = place.y(of: StatsListMap.last) else { return nil }
    // Past the end by three tenths of the height: the list stops there. The list moves as far as
    // the press: a row at `y` stands where it is wanted (`filmStopPlace`) once it has gone `y - there`.
    let distance = last + place.pitch / 2 - listFoot + 0.3
    let stopsOnTheWay = stops.compactMap { item in place.y(of: item).map { (name: "\(item.section)/\(item.row ?? "")", at: $0 - filmStopPlace(item, pitch: place.pitch).at) } }
    let kind = setting.kind
    let presses = StatsListMap.sweepPresses(distance: distance, speed: kind.speed, longest: kind.longest, stops: stopsOnTheWay)
    guard !presses.isEmpty else { return nil }
    let reader = statsFrameReader(witness: learningEnabled, keepImages: keepImages, unread: unread)
    // The top at rest is the first frame, read whole; its words are in hand already.
    reader.add(seen.image, words: seen.words, tag: "top")
    // The list springs back from past its end: the page it comes to rest on is the last frame.
    let named = Dictionary(stops.map { ("\($0.section)/\($0.row ?? "")", $0) }, uniquingKeysWith: { a, _ in a })
    // Where each stop left the list: by the headings on its picture, else by its words. One off
    // its place is put right, and looked at again.
    let pitch = place.pitch
    let offBy: (String, CGImage) -> StopCheck = { name, image in
        guard let item = named[name] else { return .unknown }
        let wanted = filmStopPlace(item, pitch: pitch)
        guard let miss = stopMissSeen(image, item: item, wanted: wanted.at, pitch: pitch) else {
            timings.add("film: a stop's place not told", 0)
            if timings.each { FileHandle.standardError.write("film stop \(name): place not told\n".data(using: .utf8)!) }
            return .unknown
        }
        if timings.each { FileHandle.standardError.write("film stop \(name): \(String(format: "off by %+.3f", miss))\n".data(using: .utf8)!) }
        return StatsListMap.stopCorrection(miss: miss, pitch: pitch, room: wanted.room).map { .off($0) } ?? .inPlace
    }
    guard filmList(kind, in: seen.window, presses: presses, reader: reader, offBy: offBy, onStop: { name, image in named[name].map { onStop?($0, image) } }) else { return nil }
    return FilmedPass(reader: reader, pitch: place.pitch, window: seen.window)
}

/// Where a stop of a film puts its row, as a fraction of the window's height from the top: at the
/// top of the list's view (0.28 to 0.94 down), so that the section under it is in view whole
/// (Total Enemies is 15.8 rows of 0.0277, the survival sections 21, Utility and Counts 20.6).
/// Until 2026-12-14 every stop was held here; now only a stop whose span the map cannot measure.
let statsStopAt = 0.31

/// Where a wave film's stop holds its heading, and the room it has either way: with the sections
/// its frame is read for (`filmStopReach`) in the middle of the list's view.
func filmStopPlace(_ item: StatsListMap.Item, pitch: Double) -> (at: Double, room: StatsListMap.StopRoom) {
    StatsListMap.stopPlace(item, through: filmStopReach[item.section], pitch: pitch) ?? (statsStopAt, StatsListMap.StopRoom(past: 0, short: 1.8))
}

/// How far a stop's picture stands from `wanted` (`StatsListMap.stopMiss`): by the headings' ink,
/// which costs nothing; where they cannot tell, by the list's words, one request to the recogniser
/// (about a quarter of a second), which places the list whatever part of it is in view.
func stopMissSeen(_ image: CGImage, item: StatsListMap.Item, wanted: Double, pitch: Double) -> Double? {
    if let pixels = Pixels(image), let miss = StatsListMap.stopMiss(headings: statsHeadingsByInk(pixels, pitch: pitch), stop: item, wanted: wanted, pitch: pitch) {
        return miss
    }
    guard recogniser.failure == nil else { return nil }
    let words = timed("film: a stop placed by its words") { filmWords(image, regions: [statsReadRegion]) }
    return StatsListMap.place(words, pitch: pitch)?.y(of: item).map { $0 - wanted }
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
        // last show the list at rest, at its top and at its end, and the stops show it held
        // still: those are read whole.
        let moving = frame.moving && index > 0 && index < frames.count - 1
        // Rows under a heading that is a misreading go by the headings they had on the frames before.
        let rows = (moving ? Array(frame.read.dropFirst().dropLast()) : frame.read).map { read -> ReadRow in
            guard let section = read.row.section, misread.contains(section) else { return read }
            var row = read
            row.row.section = nil
            return row
        }
        sweep.add(rows)
        if let image = frame.image { keep?(Look(window: window, image: image, words: frame.words), sweep.pages) }
    }
    sweep.settle()
    return .read(sweep)
}

var statsSectionsPath: String { "\(outDir)/stats-sections.jsonl" }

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
    /// Films that may wait to be read, the one being read among them. Each is some thirty whole
    /// pictures, 300 MB, and nothing else bounds them (`ReadPipeline.crowded` counts the other
    /// lanes'): the tool was seen at 3.4 GB on 2026-12-22. No more than two waited on the runs of
    /// 2026-12-22 and 23.
    static let filmsAtMost = 3
    static func full(waiting: Int) -> Bool { waiting >= filmsAtMost }
    /// Whether the next film's frames are left unread. Its stops go to their own lanes all the same.
    var full: Bool { SweepFinisher.full(waiting: lane.waiting) }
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
    @discardableResult
    func drain(unless givingUp: () -> Bool) -> Bool { lane.drain(unless: givingUp) }
}

let sweepFinisher = SweepFinisher()

/// Records the sweeps whose frames have been read since the last pass of the loop. A film that
/// did not cover the list is not made again: its event says why, and the next wave's is made as
/// usual. Called on the driver's thread.
func takeFinishedSweeps() {
    for done in sweepFinisher.take() {
        switch done.outcome {
        case .read(let sweep):
            recordSweep(sweep, done.made, taught: done.taught)
        case .dropped(let why):
            recordDroppedSweep(why, done.made)
            print(timePrefix(stamp()) + warning("The film of STATS did not cover the list (\(why)): the next wave's is made as usual."))
        case .notMade:
            break
        }
    }
}

/// A film whose frames were not taken for a sweep, and why. Called on the driver's thread.
func recordDroppedSweep(_ why: String, _ made: SweepMade) {
    recordEvent("statsSweep", ["dropped": why, "paused": made.paused, "pausedSeconds": ((made.pausedSeconds ?? 0) * 100).rounded() / 100,
                               "seconds": (made.seconds * 100).rounded() / 100, "battle": made.battle],
                at: made.at, title: made.title)
}

/// Writes a sweep: its line of stats-sections.jsonl, its event, the dashboard's record of it, the
/// counts it read, and a line of the log.
func recordSweep(_ sweep: StatsSweep, _ made: SweepMade, taught: (taught: Int, learned: Int)) {
    guard sweep.rowCount > 0 else {
        print(timePrefix(stamp()) + warning("The STATS list could not be swept this time."))
        return
    }
    let seconds = made.seconds
    let paused = made.paused
    // The wave the film was made at, by its own title, else the driver's.
    let sweptWave = sweep.wave ?? made.wave
    let sweptTier = sweep.tier ?? titleTierWave(made.title).tier
    let sweptKey = sweptWave.flatMap { wave in sweptTier.map { "Tier\($0)-Wave\(wave)" } } ?? made.title
    let how: [String: Any] = ["readBy": sweep.readBy, "taught": taught.taught, "learned": taught.learned]
    // The names as the game writes them (StatsNames.swift); `sectionsRaw` keeps what was read.
    var named = foldStatsSections(sweep.object as? [String: [String: String]] ?? [:])
    // A letter read as a digit, or an "s" as an "S", by the battle's totals so far (RunningTotals.swift).
    let settled = driver.totals.settle(named.sections, battle: made.battle, sure: sweep.spelledRows)
    named.sections = settled.sections
    namesTally.withLock { $0.add(named.names) }
    var fields = how.merging(nameFields(named.names, raw: "sectionsRaw", flagged: "sectionsFlagged", aside: "sectionsAside")) { first, _ in first }
    if !settled.mended.isEmpty { fields["sectionsMended"] = settled.mended }
    if !settled.misread.isEmpty { fields["sectionsMisread"] = settled.misread }
    // The rows counted are the game's own: a name misread on one frame is a second key for one
    // row, and `rowsRead` counts it twice. The rows of the list the sweep lacks are named.
    let rowsNamed = named.sections.values.reduce(0) { $0 + $1.count }
    let missing = statsRowsMissing(named.sections)
    if !missing.isEmpty { fields["missing"] = missing }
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
    // Second Wind and Demon Mode, as each wave's film reads them (DemonMode.swift).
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
    recordEvent("statsSweep", ["sections": named.sections.count, "rows": rowsNamed, "rowsRead": sweep.rowCount, "seconds": (seconds * 100).rounded() / 100, "paused": paused,
                               "backOnTotalEnemies": made.backOnTotalEnemies].merging(held) { first, _ in first }.merging(how) { first, _ in first }
                    .merging(missing.isEmpty ? [:] : ["missing": missing]) { first, _ in first }
                    .merging(gaps) { first, _ in first }.merging(way) { first, _ in first },
                at: made.at, title: made.title)
    let pausedText = made.pausedSeconds.map { String(format: " (the game paused %.1fs of it)", $0) } ?? ""
    // Every wave is filmed (Home.swift): said only for the set-up's, made with the game paused.
    if !missing.isEmpty {
        print(timePrefix(stamp()) + warning("The sweep of STATS lacks \(missing.count) of the list's \(rowsNamed + missing.count) rows: \(missing.joined(separator: ", "))."))
    }
    if !paused { return }
    print(timePrefix(stamp()) + paint("STATS swept: \(rowsNamed) rows in \(named.sections.count) sections, \(sweep.readBy["glyph"] ?? 0) read by glyph, in \(String(format: "%.0f", seconds))s\(pausedText)"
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
