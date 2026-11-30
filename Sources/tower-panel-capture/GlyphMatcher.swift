// Reading the Wave Info panel by matching glyphs against stored drawings, and learning new ones.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

// MARK: - Reading the panel by matching glyphs
//
// The second reader (--reader match). The panel always draws the same characters in the same
// font: flat cyan for values, white for the title, on one background colour. So instead of asking
// the text recogniser what a cell says, this finds the panel by its background, the lines of text
// by their colour, cuts each line into glyphs at the gaps between them, and compares every glyph
// with a stored picture of each character (glyph-templates.json, built from screenshots whose
// values are known by --build-templates).

/// A screenshot's pixels, top row first, four bytes each (red, green, blue, alpha).
struct Pixels: Sendable {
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
struct Piece: Sendable {
    var x0: Int, x1: Int, y0: Int, y1: Int
    var width: Int { x1 - x0 }
    var height: Int { y1 - y0 }
}

/// A run of glyphs that form one value, the row of pixels their tops sit on, and the digit height.
struct GlyphRun: Sendable {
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
struct PanelGlyphs: Sendable {
    var table: [[GlyphRun]] = [] // twelve enemy rows of five cells
    var footer: [GlyphRun] = [] // active enemies and spawn rate, attack skips, health skips
    var title: GlyphRun
    /// The columns and the rows of pixels the title is looked for in. The modal draws its title
    /// in the same place on both tabs.
    var titleSpan: Range<Int>
    var titleLine: Range<Int>
    var box: CGRect // the panel's text, in the recogniser's fractions, for --save-all
}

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
    return PanelGlyphs(table: table, footer: footer, title: title, titleSpan: titleSpan, titleLine: titleLine, box: box)
}

/// A glyph as the pixels it inks, at the size the game drew it: a window of rows that starts a
/// quarter of a digit above the line's top (brackets rise that far) and runs to three quarters
/// below a digit's foot (tails of "q" and "Q"), by the glyph's own width. Where it sits in that
/// window is what tells "s" from "S" and a point from anything else.
struct GlyphShape: Codable, Hashable, Sendable {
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

    init(width: Int, rows: Int, ink: [UInt8]) {
        self.width = width
        self.rows = rows
        self.ink = ink
    }

    // Stored as hexadecimal, four pixels a digit, so the templates file stays small. A mask that
    // is not hexadecimal, or not the length its size needs, is not a drawing and is refused:
    // filling it out with blanks would make a template of something the game never drew.
    enum CodingKeys: String, CodingKey { case width, rows, ink }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        width = try values.decode(Int.self, forKey: .width)
        rows = try values.decode(Int.self, forKey: .rows)
        let packed = try values.decode(String.self, forKey: .ink)
        guard width > 0, rows > 0, packed.count == (width * rows + 3) / 4 else {
            throw DecodingError.dataCorruptedError(forKey: .ink, in: values, debugDescription: "a \(width) by \(rows) glyph needs \((max(0, width * rows) + 3) / 4) digits of ink, not \(packed.count)")
        }
        var bits: [UInt8] = []
        bits.reserveCapacity(packed.count * 4)
        for digit in packed {
            guard let value = digit.hexDigitValue else {
                throw DecodingError.dataCorruptedError(forKey: .ink, in: values, debugDescription: "\"\(digit)\" is not a hexadecimal digit")
            }
            let nibble = UInt8(value)
            bits += [(nibble >> 3) & 1, (nibble >> 2) & 1, (nibble >> 1) & 1, nibble & 1]
        }
        ink = Array(bits.prefix(width * rows))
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
struct GlyphTemplate: Codable, Sendable {
    var character: String
    var shape: GlyphShape
    var samples: Int
    // Where a learned drawing came from: when it was learned, and the tier and waves whose votes
    // named it. A drawing from the shipped templates file has none of these.
    var learnedAt: String? = nil
    var tier: Int? = nil
    var waves: [Int]? = nil
}

/// A learned drawing taken out of use because complete votes read it as another character.
struct RetiredGlyph: Codable, Sendable {
    var set: GlyphSet
    var template: GlyphTemplate
    var retiredAt: String
    /// What the vote that retired it read the drawing as, and at which wave.
    var votedAs: String
    var wave: Int
}

struct GlyphTemplates: Codable, Sendable {
    var values: [GlyphTemplate] = [] // the cyan of the table and the footer
    var title: [GlyphTemplate] = [] // the white of the title
    var stats: [GlyphTemplate] = [] // the cyan counts of the STATS tab, a lighter typeface
    /// Learned drawings taken out of use. Only the learned file has any.
    var retired: [RetiredGlyph]? = nil
    /// Drawings a vote has named once, waiting for a second sighting. Only the learned file has any.
    var pending: [PendingGlyph]? = nil
    /// Entries of the file that were not drawings (see GlyphShape) and were left out. Not written.
    var rejected = 0

    enum CodingKeys: String, CodingKey { case values, title, stats, retired, pending }

    init(values: [GlyphTemplate] = [], title: [GlyphTemplate] = [], stats: [GlyphTemplate] = []) {
        self.values = values
        self.title = title
        self.stats = stats
    }
    // A templates file written before the STATS set existed has no "stats" and still loads. An
    // entry that is not a drawing is left out and counted, so one bad entry does not cost the rest.
    init(from decoder: Decoder) throws {
        struct Entry: Decodable {
            let template: GlyphTemplate?
            init(from decoder: Decoder) throws { template = try? GlyphTemplate(from: decoder) }
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var left = 0
        func list(_ key: CodingKeys) throws -> [GlyphTemplate] {
            let entries = try container.decodeIfPresent([Entry].self, forKey: key) ?? []
            left += entries.count - entries.compactMap { $0.template }.count
            return entries.compactMap { $0.template }
        }
        values = try list(.values)
        title = try list(.title)
        stats = try list(.stats)
        retired = try? container.decodeIfPresent([RetiredGlyph].self, forKey: .retired)
        pending = try? container.decodeIfPresent([PendingGlyph].self, forKey: .pending)
        rejected = left
    }

    subscript(set: GlyphSet) -> [GlyphTemplate] {
        get {
            switch set {
            case .values: return values
            case .title: return title
            case .stats: return stats
            }
        }
        set {
            switch set {
            case .values: values = newValue
            case .title: title = newValue
            case .stats: stats = newValue
            }
        }
    }
}

/// glyph-templates.json sits beside this script; TOWER_TEMPLATES names another. A compiled copy
/// may be run from any folder, so the file is looked for beside the script as it was compiled,
/// beside the program itself, and in the current folder, in that order. A new one is written
/// beside the script if the script is there, else in the current folder.
let templatesPath: String = {
    if let named = environment["TOWER_TEMPLATES"] { return named }
    let home = packageFolder ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    return home.appendingPathComponent("glyph-templates.json").path
}()

/// The package's folder (the one with Package.swift and glyph-templates.json), or nil if the
/// program has been copied away from it.
///
/// It is looked for upwards from the program itself first, so a build made in one checkout uses
/// that checkout's templates and learned drawings wherever it is run from; then upwards from this
/// source file as it was compiled, which is what a test run has.
let packageFolder: URL? = {
    let exists = { (folder: URL, name: String) in FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }
    let starts = [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(),
                  URL(fileURLWithPath: #filePath).deletingLastPathComponent()].compactMap { $0 }
    for start in starts {
        var folder = start
        for _ in 0..<6 {
            if exists(folder, "Package.swift"), exists(folder, "glyph-templates.json") { return folder }
            folder = folder.deletingLastPathComponent()
        }
    }
    return nil
}()
/// A glyph's pixels packed sixty-four to a word, so two can be compared a word at a time.
struct PackedGlyph: Sendable {
    let character: String
    let shape: GlyphShape
    let words: [UInt64]
    let inked: Int
    /// The same glyph cut down to the rows it inks, a word a row, with a spare column each side
    /// to slide into; and how many rows below the window's top the first of them is. This is how
    /// two drawings are compared wherever each sits in its window (see `nearest`). Empty for a
    /// piece too wide for a word, which is no single glyph.
    let lines: [UInt64]
    let offset: Int
    /// Whether the character is a digit, a point, a bracket or a percent sign (see `GlyphPlace`).
    let isFigure: Bool

    init(_ shape: GlyphShape, character: String = "") {
        self.character = character
        self.shape = shape
        isFigure = figureCharacters.contains(character)
        var packed = [UInt64](repeating: 0, count: (shape.ink.count + 63) / 64)
        var count = 0
        for (index, bit) in shape.ink.enumerated() where bit != 0 {
            packed[index / 64] |= 1 << UInt64(index % 64)
            count += 1
        }
        words = packed
        inked = count
        var rows: [UInt64] = []
        var first = 0
        if shape.width <= 62, count > 0 {
            var all = [UInt64](repeating: 0, count: shape.rows)
            for (index, bit) in shape.ink.enumerated() where bit != 0 { all[index / shape.width] |= 1 << UInt64(index % shape.width + 1) }
            first = all.firstIndex { $0 != 0 } ?? 0
            let last = all.lastIndex { $0 != 0 } ?? 0
            rows = Array(all[first...last])
        }
        lines = rows
        offset = first
    }

    /// Whether the two could be drawings of one character: nearly the same size, with their ink
    /// at nearly the same height in the window.
    func isComparable(to other: PackedGlyph) -> Bool {
        !lines.isEmpty && !other.lines.isEmpty && abs(shape.width - other.shape.width) <= 1 && abs(shape.rows - other.shape.rows) <= 4
            && abs(lines.count - other.lines.count) <= 2 && abs(offset - other.offset) <= 2
    }
}

/// The templates of one colour, by glyph width and height of window: only those can match.
typealias TemplateIndex = [Int: [PackedGlyph]]
func indexed(_ templates: [GlyphTemplate]) -> TemplateIndex {
    var index: TemplateIndex = [:]
    for template in templates { index[template.shape.width * 1000 + template.shape.rows, default: []].append(PackedGlyph(template.shape, character: template.character)) }
    return index
}

func glyphTemplates() -> (values: TemplateIndex, title: TemplateIndex) {
    learningLock.lock()
    defer { learningLock.unlock() }
    if let ready = loadedTemplates { return ready }
    // With no templates file the matcher starts with no drawings and learns them all from the
    // vote (under --reader auto; --reader match has nothing to learn from). A file that is there
    // and cannot be read is another matter: that is said, not passed over.
    var decoded = GlyphTemplates()
    if let data = FileManager.default.contents(atPath: templatesPath) {
        guard let found = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else { fail("\(templatesPath) could not be read. Build it again with --build-templates <folder of read screenshots>, or remove it to learn every drawing afresh.") }
        decoded = found
    } else if readerKind == "match" {
        fail("--reader match needs \(templatesPath). Build it with --build-templates <folder of read screenshots>, or use --reader auto, which learns the drawings from the vote.")
    }
    if decoded.rejected > 0 { print(warning("\(decoded.rejected) entries of \(templatesPath) are not drawings and were left out.")) }
    // Drawings learned from the vote in earlier runs sit in their own file beside the templates.
    let earlier = readLearned(from: learnedPath)
    learned = earlier.templates
    learning.learnedFileSuspect = earlier.suspect
    if let suspect = earlier.suspect {
        print(warning("\(learnedPath): \(suspect). It will be kept under another name before anything new is saved."))
    }
    let ready = (indexed(decoded.values + learned.values), indexed(decoded.title + learned.title))
    statsIndex = indexed(decoded.stats + learned.stats)
    loadedTemplates = ready
    // What earlier runs left waiting, less what is too old and what the templates now read.
    let waiting = recentPending(learned.pending ?? [])
    for set in GlyphSet.allCases {
        learning.learners[set]!.load(waiting.filter { $0.set == set })
        settleWaiting(set)
    }
    return ready
}

let learnedPath = (templatesPath as NSString).deletingPathExtension + ".learned.json"

/// How far off the best template may be, and how much better than the best template of any other
/// character it must be, for a glyph to be taken as read.
///
/// `glyphMaxDistance` is the limit for a letter. The values' suffixes are an open set (the game
/// shows a new one as the numbers grow), and a suffix the templates had never seen (O) came
/// within 0.10 of one they had (Q), so for letters the limit has to stay well under that.
///
/// `glyphLooseDistance` is the limit for a digit, a point, a bracket or a percent sign, and for
/// the title. Those are closed sets: every character the game can draw there has templates. Read
/// from drawings of the same character at other places on the screen only, 99.8% of the Wave Info
/// drawings and 97.4% of the STATS drawings came within this limit with the margin to spare, and
/// none was taken for another character.
let glyphMaxDistance: Float = 0.06
let glyphLooseDistance: Float = 0.12
let glyphMinMargin: Float = 0.05

/// A digit, a point, a bracket or a percent sign: what a value is made of, bar its suffix.
let figureCharacters: Set<String> = Set("0123456789.%()".map { String($0) })

/// What a place in a value can hold. A suffix only ever ends a value, after its two decimals
/// ("28.39M"); a percent sign can stand there too ("1.33%"). Everywhere else is a figure. Going by
/// the place keeps a digit from being weighed against a letter that looks like it (8 and B, 0 and
/// O, 5 and S), which no comparison of pixels does well. The title is its own set of drawings.
enum GlyphPlace: String, Codable, Sendable {
    case figure, ending, title

    func holds(_ glyph: PackedGlyph) -> Bool {
        switch self {
        case .title: return true
        case .figure: return glyph.isFigure
        case .ending: return !glyph.isFigure || glyph.character == "%"
        }
    }
}

/// The place of the glyph that follows `text` in a value, and is or is not its last.
func glyphPlace(after text: String, last: Bool) -> GlyphPlace {
    guard last else { return .figure }
    // Digits, a point, two digits: only then can a suffix follow.
    let characters = Array(text.utf8)
    guard characters.count >= 4, characters[characters.count - 3] == UInt8(ascii: ".") else { return .figure }
    let isDigit = { (byte: UInt8) in byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") }
    for (index, byte) in characters.enumerated() where index != characters.count - 3 && !isDigit(byte) { return .figure }
    return .ending
}

/// What a glyph was matched to.
struct GlyphMatch: Sendable {
    /// The character, how far the glyph is from its nearest template, and how much further the
    /// nearest template of any other character is.
    var character: String
    var distance: Float
    var margin: Float
    /// The template it was nearest to.
    var template: GlyphShape? = nil
    /// How far off this character may be and still be taken as read.
    var limit: Float = glyphMaxDistance
    var sure: Bool { distance <= limit && margin >= glyphMinMargin }
}

/// How far apart two drawings are once each is cut to its own ink and the one is slid a pixel
/// any way over the other: the pixels that differ at the best fit, as a share of the ink.
///
/// The game sets text at fractions of a pixel, so the same character lands a pixel higher in one
/// row than in the next and its edge pixels come out differently. Compared window to window, a
/// drawing learned in one row is then a stranger in every other row. Compared this way it is not.
func slidDistance(_ glyph: PackedGlyph, _ template: PackedGlyph) -> Float {
    var least = Int.max
    for down in -1...1 {
        for across in -1...1 {
            var differ = 0
            for row in min(0, down)..<max(glyph.lines.count, template.lines.count + down) {
                let own = row >= 0 && row < glyph.lines.count ? glyph.lines[row] : 0
                let theirs = row - down >= 0 && row - down < template.lines.count ? template.lines[row - down] : 0
                differ += (own ^ (across > 0 ? theirs << 1 : across < 0 ? theirs >> 1 : theirs)).nonzeroBitCount
                if differ >= least { break }
            }
            least = min(least, differ)
        }
    }
    return Float(least) / Float(max(1, max(glyph.inked, template.inked)))
}

/// The character a glyph is. Only templates of characters its `place` can hold are weighed, for
/// the match and for the margin; with no place given, all are.
///
/// Nearly every glyph matches a stored drawing pixel for pixel in its window, and those are
/// compared first. When none of them is close, the glyph is compared to every template of nearly
/// its size wherever each sits in its window (`slidDistance`), which is what lets a drawing seen
/// in one row be read in all of them. Where a glyph's ink sits in its window still counts: a
/// template whose ink starts more than two rows higher or lower is another character (a point,
/// a lower-case suffix).
func nearest(_ shape: GlyphShape, in templates: TemplateIndex, at place: GlyphPlace? = nil, exactSizeOnly: Bool = false) -> GlyphMatch {
    var best = GlyphMatch(character: "?", distance: .infinity, margin: 0)
    var byCharacter: [String: Float] = [:]
    func consider(_ template: PackedGlyph, _ distance: Float) {
        if distance < byCharacter[template.character] ?? .infinity { byCharacter[template.character] = distance }
        if distance < best.distance {
            best.character = template.character
            best.distance = distance
            best.template = template.shape
        }
    }
    let glyph = PackedGlyph(shape)
    for template in templates[shape.width * 1000 + shape.rows] ?? [] where place?.holds(template) ?? true {
        var differ = 0
        for index in glyph.words.indices { differ += (glyph.words[index] ^ template.words[index]).nonzeroBitCount }
        consider(template, Float(differ) / Float(max(1, max(glyph.inked, template.inked))))
    }
    if best.distance > glyphMaxDistance, !exactSizeOnly, !glyph.lines.isEmpty {
        for (key, group) in templates {
            let width = key / 1000, rows = key % 1000
            guard abs(width - shape.width) <= 1, abs(rows - shape.rows) <= 4 else { continue }
            for template in group where glyph.isComparable(to: template) && (place?.holds(template) ?? true) {
                consider(template, slidDistance(glyph, template))
            }
        }
    }
    best.margin = (byCharacter.filter { $0.key != best.character }.values.min() ?? .infinity) - best.distance
    // The two halves of a piece cut in two are held to the strict limit: the cut is a guess. So
    // is any glyph while the templates do not yet have every digit at this size: the loose limit
    // rests on every character that could stand here having drawings to be weighed against, and
    // a matcher still learning its digits would take one it has not met for one it has.
    best.limit = glyphMaxDistance
    if !exactSizeOnly, place == .title || figureCharacters.contains(best.character), best.distance > glyphMaxDistance, best.distance <= glyphLooseDistance,
       hasEveryDigit(templates, rows: shape.rows) {
        best.limit = glyphLooseDistance
    }
    return best
}

/// Whether the templates have a drawing of each of the ten digits in a window of about `rows` rows.
func hasEveryDigit(_ templates: TemplateIndex, rows: Int) -> Bool {
    var missing: Set<String> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
    for (key, group) in templates where abs(key % 1000 - rows) <= 4 {
        var last = ""
        for template in group where template.character != last {
            last = template.character
            missing.remove(last)
        }
        if missing.isEmpty { return true }
    }
    return false
}

/// The characters a run of glyphs spells, and whether every one was matched with confidence.
func spell(_ pixels: Pixels, _ run: GlyphRun, with templates: TemplateIndex, white: Bool) -> (text: String, sure: Bool) {
    var text = "", sure = true
    func take(_ piece: Piece, after before: String, last: Bool, exactSizeOnly: Bool = false) -> GlyphMatch {
        nearest(GlyphShape(pixels, piece, in: run, white: white), in: templates, at: white ? .title : glyphPlace(after: before, last: last), exactSizeOnly: exactSizeOnly)
    }
    for (index, piece) in run.pieces.enumerated() {
        let last = index == run.pieces.count - 1
        var found = [take(piece, after: text, last: last)]
        if found[0].distance > found[0].limit, piece.width > 6 {
            // Two glyphs set so close that no empty column parts them come out as one piece. Cut it
            // where both halves match best.
            var best: Float = .infinity
            for cut in (piece.x0 + 3)..<(piece.x1 - 3) {
                let left = take(Piece(x0: piece.x0, x1: cut, y0: piece.y0, y1: piece.y1), after: text, last: false, exactSizeOnly: true)
                guard left.distance <= glyphMaxDistance else { continue }
                let right = take(Piece(x0: cut, x1: piece.x1, y0: piece.y0, y1: piece.y1), after: text + left.character, last: last, exactSizeOnly: true)
                if max(left.distance, right.distance) < best {
                    best = max(left.distance, right.distance)
                    found = [left, right]
                }
            }
        }
        for glyph in found {
            if environment["TOWER_MATCH_GLYPHS"] != nil { print("glyph \(glyph.character) \(glyph.distance) \(glyph.margin) w\(piece.width)") }
            text += glyph.character
            if !glyph.sure { sure = false }
        }
    }
    return (text, sure)
}


/// Whether --reader auto can use the matcher. Without the templates file it still can, as long
/// as it may learn: it starts with what earlier runs learned (or nothing) and takes every other
/// drawing from the vote. With learning off and no file there is nothing to match against.
let matcherAvailable: Bool = {
    if FileManager.default.fileExists(atPath: templatesPath) { return true }
    guard learningEnabled else {
        print(warning("\(templatesPath) is missing and learning is off, so --reader auto will read by vote only."))
        return false
    }
    print(warning("\(templatesPath) is missing: the matcher starts from the drawings learned so far and learns the rest from the vote."))
    return true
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
