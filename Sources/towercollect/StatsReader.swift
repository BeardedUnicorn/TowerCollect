// Reading the STATS tab's Total Enemies section.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Vision

// MARK: - Reading the STATS tab
//
// The modal's second tab, STATS, has a "Total Enemies" section: a running count of every enemy
// type. Reading it each wave gives what the battle record only gives once, when the run ends.

let statNames = ["Total Enemies", "Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampires", "Rays", "Scatters",
                 "Saboteur", "Commander", "Overcharge", "Summoned Enemies"]
/// The rows that add up to Total Enemies. Summoned Enemies are counted apart.
let statParts = Array(statNames[1...12])

/// What the Total Enemies section showed, each row as it was written: "4329", "0", "1.00K".
struct StatsReading: Sendable {
    var tier: Int? = nil
    /// The wave the count is put down as. A count filmed as a wave turned is put down as the wave
    /// that ended (the trip's), which in a lean battle is many waves before the one on its title.
    var wave: Int? = nil
    /// The wave its title showed, when that is not `wave` (set as the count is put down as another
    /// wave's). What the counts are checked by from one reading to the next (`shownAt`).
    var shownWave: Int? = nil
    var texts: [String: String] = [:]
    /// The rows the glyph matcher could not read, so the recogniser did.
    var voteRows: [String] = []
    /// The recogniser gave no word at all, however the screenshot was shown to it. The driver
    /// only sends screenshots whose pixels show the STATS tab, so this is the recogniser failing
    /// and says nothing about what the tab showed.
    var unread: Bool = false
    /// The battle's untyped enemies as they stood when this was read: what Total Enemies may
    /// exceed the type rows by. It is kept with the reading because that figure moves (a Scatter
    /// is destroyed, a new battle begins) and the reading is asked whether it is complete long
    /// afterwards, on another thread: the answer must not change with it.
    var untypedAllowed: Double = 0
    /// The rows of the other sections on the same screenshot, by "Section/Label", as the
    /// recogniser wrote them ("Killed With Effect Active/Spotlight": "1 [4.2%]"). Not checked.
    var more: [String: String] = [:]
    /// Rows beside the counts whose figure is no form the game writes, as the recogniser gave
    /// them: kept apart from `more` (`settledMore`).
    var moreUnread: [String: String] = [:]
    /// Read with the recogniser failing: by glyph alone, from where the rows last were
    /// (`StatsLayout`). Such a reading has no `more`.
    var fromLayout: Bool = false
    /// The rows whose label was not on the screenshot: the list stood elsewhere.
    var outOfView: [String] = []
    /// Why a reading that passed the sum was not taken (its total is then taken out).
    var rejected: String? = nil
    /// Whether every row it has was read by glyph.
    var byGlyph: Bool { voteRows.isEmpty && !texts.isEmpty }
    /// The wave on its title: when the counts were taken, which is what orders two readings.
    var shownAt: Int? { shownWave ?? wave }

    /// Why it is not complete, in a few words; nil when it is. Said beside "✗ incomplete read"
    /// and written to stats.csv, so that what is left of the incomplete reads can be counted by
    /// cause without opening their pictures.
    /// `why` without its particulars, for counting: "out of view", "gap unconfirmed", "title".
    var whyKind: String? { why.map { String($0.split(separator: ":", maxSplits: 1)[0]) } }

    var why: String? {
        if complete { return nil }
        if unread { return "unread" }
        if let rejected = rejected { return rejected }
        let away = outOfView.filter { texts[$0] == nil }
        if !away.isEmpty { return "out of view: " + away.joined(separator: ", ") }
        let missing = statNames.filter { value($0) == nil }
        if !missing.isEmpty { return "not read: " + missing.joined(separator: ", ") }
        if shownAt == nil { return "title" }
        if let gap = untyped, gap != untypedAllowed {
            let scatters = value("Scatters") ?? 0
            return gap > untypedAllowed && gap <= UntypedGap.splitsPerScatter * scatters
                ? "gap unconfirmed: \(Int(gap)), \(Int(untypedAllowed)) taken" : "sum: gap \(Int(gap)), \(Int(untypedAllowed)) taken"
        }
        return "sum"
    }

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
        if let untyped = untyped { return untyped == untypedAllowed }
        let sum = statParts.reduce(0.0) { $0 + value($1)! } + untypedAllowed
        // Each abbreviated row may be out by one of its last digit, and no row by more. (This
        // was once a hundredth of the total, however the rows were written: a hundred times
        // looser for a total with two decimals.)
        let slack = (["Total Enemies"] + statParts).reduce(0.0) { $0 + lastDigit(of: texts[$1]!) }
        return abs(sum - total) <= slack
    }
}

/// Where the Total Enemies section's title and row labels were the last time the recogniser read
/// the tab completely: boxes only, never what the counts said.
///
/// The recogniser can stop answering in the middle of a run, and does not come back for as long
/// as the process lives. (On 2026-12-01 and 2026-12-02 a Debug build of `towercollect`,
/// started beside a run, rebuilt the model cache the two shared, and the run's recogniser failed
/// when it was done: see `Recogniser`.) The counts were read by glyph all along: only where the
/// rows are came from the recogniser. The driver keeps the list scrolled to Total Enemies, so
/// they stand where they were, and the counts go on being read from there (`readStatsByLayout`).
struct StatsLayout: Sendable {
    /// The screenshot's size in pixels: the boxes are fractions of it.
    let width: Int
    let height: Int
    /// The title's words ("Tier 7 - Wave 311"), for where the title is.
    let title: [Word]
    /// Each row's label, with the row's name as its text.
    let labels: [Word]
    /// The rows of the other sections that were on the screenshot, each as it was read there and
    /// with its label: where they are to be read again, and what a row whose glyphs have not
    /// changed still says (`readStatsByGlyph`).
    var others: [(read: ReadRow, label: Word)] = []
    /// When the screenshot was taken: the wave's trip, and how many drags the driver had made
    /// (`StatsMoment`). Nil for a screenshot read outside a capture.
    var moment: StatsMoment? = nil

    /// Where `words` put the title row and the labels, when they have the title and every label.
    init?(width: Int, height: Int, title: [Word], words: [Word]) {
        let labels = statsLabels(words)
        guard !title.isEmpty, labels.count == statNames.count else { return nil }
        (self.width, self.height, self.title) = (width, height, title)
        self.labels = labels.map { Word(text: $0.name, box: $0.word.box) }
    }

    func fits(_ pixels: Pixels) -> Bool { pixels.width == width && pixels.height == height }
}

/// When the driver took a STATS screenshot: the wave's trip, and how many drags it had made by
/// then (`listMoves`). Two screenshots of one moment show the list in one place: nothing has
/// scrolled it between them.
struct StatsMoment: Equatable, Sendable {
    var trip: Int
    var moves: Int
}

/// How many drags the driver has made: every one may have moved the STATS list.
let listMoves = Atomic<Int>(0)

/// The enemies in a battle's Total Enemies that are in none of its type rows, and the rule for
/// when that figure may move.
///
/// They are the splits of Scatters. A Scatter splits four times, into two each time (the wiki's
/// "Enemies" page, and the SDK's ENEMY_TYPE_SUMMARIES: splitCount 4), so one Scatter leaves
/// 2 + 4 + 8 + 16 = 30 splits. The Scatters row counts the Scatter itself; each split destroyed
/// adds one to Total Enemies and to no row. So:
/// - the gap is never more than 30 for each Scatter the row shows. Measured over four runs a
///   Scatter added 28, 28, 28, 26, 30 and 30: not every split ends up counted;
/// - the splits are destroyed after the Scatter, so the gap rises after the Scatters row does,
///   and not always in the same reading. On the Tier 1 run of 2026-12-01 the row went 2 to 3 at
///   wave 1003 with the gap still 56, and the gap went to 86 at wave 1004. Where splits live
///   longer it may rise in several steps.
/// (The rule was once that the gap moved only in the reading where the Scatters row rose. That
/// run's gap was then refused at every wave from 1004 on, and no STATS reading was complete again.)
///
/// The gap may therefore rise in any reading, to no more than `splitsPerScatter` for each Scatter
/// its row shows, once two separate looks agree on the new figure: the counts move between
/// looks, and a misread digit does not keep the same gap. It never falls within a battle. A gap
/// above what the Scatters row allows (any gap at all, with no Scatter) is a misread.
struct UntypedGap: Sendable {
    /// The splits one Scatter leaves: it splits four times, into two each time.
    static let splitsPerScatter = Double((1...4).reduce(0) { $0 + (1 << $1) })
    /// How many waves after the Scatters row rose its splits are taken to be still about. (Only
    /// for what is learned from a reading with a row missing; the gap itself may rise later.)
    static let waves = 3

    /// What Total Enemies may stand above the type rows by.
    private(set) var allowed: Double = 0
    /// A gap seen once and not yet confirmed, with the look it was seen on.
    private(set) var seen: (gap: Double, look: Int)? = nil
    /// The wave of the accepted reading in which the Scatters row last rose.
    private(set) var scatterWave: Int? = nil
    /// The battle after the last accepted reading's, as last looked at with none of its readings accepted yet.
    private var begun: (tier: Int?, wave: Int)? = nil

    /// Whether `reading` is of the battle the last accepted reading was of. Counts only ever
    /// rise within a battle; a wave lower than the last one read is a new battle.
    static func sameBattle(_ reading: StatsReading, as last: StatsReading?) -> Bool {
        last.map { $0.tier == reading.tier && ($0.shownAt ?? 0) <= (reading.shownAt ?? 0) } ?? false
    }

    /// Whether a Scatter was destroyed in `reading` or shortly before the accepted reading
    /// `last`, so that its splits are likely being destroyed now and the gap is on the move.
    func scatterLately(in reading: StatsReading, after last: StatsReading?) -> Bool {
        guard let scatters = reading.value("Scatters") else { return true }
        guard Self.sameBattle(reading, as: last), let last = last else { return scatters > 0 }
        if scatters > last.value("Scatters") ?? 0 { return true }
        guard let rose = scatterWave, let wave = last.shownAt else { return false }
        return wave >= rose && wave - rose <= Self.waves
    }

    /// What `reading` may stand above its type rows by. `look` numbers the screenshot it was read
    /// from; `last` is the last accepted reading. A new battle starts the figure again, and a
    /// higher gap that the Scatters row allows is taken once a second look shows the same one.
    mutating func allowance(for reading: StatsReading, after last: StatsReading?, look: Int) -> Double {
        if !Self.sameBattle(reading, as: last), last != nil, let wave = reading.shownAt {
            // Once for the battle, not at each look at it: started again at each, a gap was never seen twice,
            // and a battle with a Scatter in its first count had none complete.
            if let begun = begun, begun.tier == reading.tier, wave >= begun.wave { self.begun = (reading.tier, wave) } else {
                self = UntypedGap()
                begun = (reading.tier, wave)
            }
        }
        if let gap = reading.untyped, gap > allowed, reading.shownAt != nil,
           let scatters = reading.value("Scatters"), gap <= Self.splitsPerScatter * scatters {
            if let seen = seen, seen.gap == gap, seen.look != look {
                allowed = gap
                self.seen = nil
            } else if seen?.gap != gap {
                seen = (gap, look)
            }
        }
        return allowed
    }

    /// `reading` passed every check and is the new last accepted reading, after `last`.
    mutating func accepted(_ reading: StatsReading, after last: StatsReading?) {
        let before = Self.sameBattle(reading, as: last) ? last?.value("Scatters") ?? 0 : 0
        if let scatters = reading.value("Scatters"), scatters > before { scatterWave = reading.shownAt }
        seen = nil
        begun = nil
    }
}

/// What one of the last digit of a count is worth, as the tab wrote it: nothing for a whole
/// number, which is exact, and 10,000 for "1.31M".
func lastDigit(of text: String) -> Double {
    guard let m = firstMatch(#"^\d+(?:\.(\d+))?([KMBTqQsSOND]?)$"#, in: text, caseSensitive: true), !m[1].isEmpty || !m[2].isEmpty,
          let unit = panelAmount("1" + m[2]) else { return 0 }
    return unit / pow(10, Double(m[1].count))
}



/// A count as the tab writes it, with the recogniser's lookalikes put right: in a whole number an
/// O or D is a 0 and an l or I is a 1. An abbreviated count ("1.00K") is left as it is.
func repairCount(_ text: String) -> String {
    let bare = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
    guard firstMatch(#"^[0-9OoDlI]+$"#, in: bare) != nil else { return bare }
    return String(bare.map { c -> Character in "OoD".contains(c) ? "0" : ("lI".contains(c) ? "1" : c) })
}

/// The STATS tab's title, spelled from the title's stored drawings: the recogniser says where
/// the title is (`row`, its words) and the glyphs are found there by their ink. Nil when any
/// glyph is not known for sure, or what is spelled is not a title.
///
/// `widen` looks that many of the title's heights further to each side: for a title found where
/// it was some waves ago, which may have gained a digit since. (The title is centred, and the
/// modal's X is about six heights to the right of its end.)
func statsTitleByGlyph(_ pixels: Pixels, row: [Word], widen: CGFloat = 0) -> (tier: Int, wave: Int)? {
    guard matcherAvailable, let first = row.first else { return nil }
    let box = row.dropFirst().reduce(first.box) { $0.union($1.box) }
    let width = CGFloat(pixels.width), height = CGFloat(pixels.height), pad = box.height * 0.5
    let across = pad + box.height * widen
    let span = max(0, Int((box.minX - across) * width))..<min(pixels.width, Int((box.maxX + across) * width))
    let band = max(0, Int((1 - box.maxY - pad) * height))..<min(pixels.height, Int((1 - box.minY + pad) * height))
    guard span.lowerBound < span.upperBound, band.lowerBound < band.upperBound,
          let line = inkLines(pixels, white: true, x: span, y: band).max(by: { $0.count < $1.count }) else { return nil }
    let pieces = glyphPieces(pixels, white: true, x: span, line: line)
    guard pieces.count >= 10, let unit = median(pieces.map { $0.height }) else { return nil }
    // The Wave Info lane adds to the templates as it learns.
    learningLock.lock()
    let title = spell(pixels, GlyphRun(pieces: pieces, top: median(pieces.map { $0.y0 }) ?? line.lowerBound, unit: unit), with: glyphTemplates().title, white: true)
    learningLock.unlock()
    guard title.sure, let m = firstMatch(#"^Tier(\d+)-Wave(\d+)$"#, in: title.text), let tier = Int(m[1]), let wave = Int(m[2]) else { return nil }
    return (tier, wave)
}

/// The tier and wave a STATS reading is for. The title spelled from its drawings is taken over
/// what the recogniser read: the recogniser reads the title once, with no vote, and takes one
/// digit for another now and then (a 3 for a 5), which put a wave's count under the wave two on
/// and left its own wave with none. Either way a title that is not the wave expected, or one of
/// the two after it, is taken as misread: nil.
func statsTitle(byGlyph spelled: (tier: Int, wave: Int)?, read: (tier: Int, wave: Int)?, expecting expected: (tier: Int, wave: Int)?) -> (tier: Int, wave: Int)? {
    guard let title = spelled ?? read else { return nil }
    if let expected = expected, title.tier != expected.tier || title.wave < expected.wave || title.wave > expected.wave + 2 { return nil }
    return title
}

/// Each row's label among the words, by the row's name. The section's heading says
/// "Total Enemies" too; the row is the one further left.
func statsLabels(_ words: [Word]) -> [(name: String, word: Word)] {
    statNames.compactMap { name in
        words.filter { $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }
            .min { $0.box.minX < $1.box.minX }.map { (name, $0) }
    }
}

/// Where each row's count is, cut into glyphs: the row is found by its label (which the recogniser
/// reads reliably) and the glyphs by their ink, in a band of pixel rows level with the label.
func statsCells(_ pixels: Pixels, words: [Word]) -> [String: GlyphRun] {
    let labels = statsLabels(words)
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
/// know (see the notes at the head of GlyphLearner.swift: the same two-wave rule applies).
///
/// `expecting` is the tier and wave the Wave Info tab had just shown. The title here is read once,
/// with no vote, so a title that is not that wave or one of the two after it is taken as misread
/// and the reading is left without a wave (which leaves it incomplete).
///
/// `moment` is when the driver took the screenshot. With the list where the last complete
/// reading left it (the same trip, no drag since), the recogniser is not asked at all when the
/// glyphs settle everything: see `readStatsByGlyph`.
func readStats(_ image: CGImage, expecting expected: (tier: Int, wave: Int)? = nil, moment: StatsMoment? = nil, regions: [CGRect]? = nil) -> StatsReading {
    var best = StatsReading()
    var anyWords = false
    var othersRead = false
    var others: [(read: ReadRow, label: Word)] = []
    statsLooks += 1
    let look = statsLooks
    let pixels = Pixels(image)
    if matcherAvailable { _ = glyphTemplates() }
    let shot = Shot(image)
    if moment != nil, statsLayout?.moment != moment { timings.add("readStats: not by glyph alone, the list may have moved", 0) }
    if statsByGlyph != .never, let moment = moment, let pixels = pixels, let layout = statsLayout, layout.moment == moment, layout.fits(pixels),
       recogniser.failure == nil, let quick = timed("readStats: by glyph alone", { readStatsByGlyph(pixels, layout, shot: shot, expecting: expected, look: look) }) {
        guard statsByGlyph == .checked else { return quick }
        // TOWER_STATS_BY_GLYPH=check: the recogniser reads it too, and says where the two differ.
        let full = readStats(image, expecting: expected, moment: nil)
        let same = full.complete && full.texts == quick.texts && full.wave == quick.wave && full.tier == quick.tier && full.more == quick.more
        timings.add(same ? "readStats: by glyph alone, as the recogniser read it" : "readStats: by glyph alone, NOT as the recogniser read it", 0)
        if !same {
            let differing = Set(full.more.keys).union(quick.more.keys).filter { full.more[$0] != quick.more[$0] }.sorted().map { "\($0): \(quick.more[$0] ?? "none") / \(full.more[$0] ?? "none")" }
            FileHandle.standardError.write("stats by glyph: wave \(quick.wave ?? 0) differs (by glyph / by the recogniser). complete \(full.complete); counts \(full.texts == quick.texts ? "the same" : "\(quick.texts) / \(full.texts)"); other rows: \(differing.joined(separator: "; "))\n".data(using: .utf8)!)
        }
        return quick
    }
    for preparation in preparations {
        var reading = StatsReading()
        // `regions`: the parts of a whole window that hold the title and the list, cut out before
        // each preparation (a film's frame, Home.swift); else the whole picture (a kept, cropped one).
        let words = regions.map { recogniseParts(shot, as: preparation, regions: $0) } ?? recognise(shot, as: preparation)
        if words.isEmpty, recogniser.failure != nil {
            // The recogniser is failing, and will for every preparation alike. The counts are
            // read by glyph from where the rows last were, when that is known.
            if let pixels = pixels, let layout = statsLayout, layout.fits(pixels) {
                return readStatsByLayout(pixels, layout, expecting: expected, look: look)
            }
            break
        }
        if !words.isEmpty { anyWords = true }
        // The other sections' rows on the screenshot, once: from the first preparation that
        // gave any words, with the figures it dropped looked for cell by cell.
        if !othersRead, !words.isEmpty {
            let placed = statsRowsPlaced(words).filter { placed in
                !((placed.row.section == nil || placed.row.section == "Total Enemies") && statNames.contains { $0.caseInsensitiveCompare(placed.row.label) == .orderedSame })
            }
            let rows = readRows(placed, shot: shot, pixels: pixels, cells: false)
            others = zip(rows, placed).map { ($0, $1.label) }
            othersRead = !rows.isEmpty
        }
        var read: [String: String] = [:] // what the recogniser gave for each row
        var titleMisread = false
        var titleRow: [Word] = []
        for row in groupIntoRows(words) {
            let text = row.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if reading.wave == nil, !titleMisread, let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: text) {
                let read = Int(m[1]).flatMap { tier in Int(m[2]).map { (tier: tier, wave: $0) } }
                let title = statsTitle(byGlyph: pixels.flatMap { statsTitleByGlyph($0, row: row) }, read: read, expecting: expected)
                reading.tier = title?.tier
                reading.wave = title?.wave
                titleMisread = title == nil
                // The title's own words: not a stray word the recogniser put on its line.
                titleRow = row.filter { firstMatch(#"\d|Tier|Wave|^\s*[-–—]\s*$"#, in: $0.text) != nil }
            }
            guard let m = firstMatch(#"^(.*?)\s+([0-9OoDlI,.]+[KMBTqQsSOND]?)$"#, in: text) else { continue }
            let label = m[1].trimmingCharacters(in: .whitespaces)
            guard let name = statNames.first(where: { $0.caseInsensitiveCompare(label) == .orderedSame }), read[name] == nil else { continue }
            let count = repairCount(m[2])
            // Only a form the tab writes: "26.75K" read as "2675K" (its point lost) was taken at
            // wave 3077 on 2026-12-05, and every count after it looked to have fallen below it.
            if panelAmount(count) != nil, isWrittenFigure(count) { read[name] = count }
        }
        let cells = pixels.map { statsCells($0, words: words) } ?? [:]
        if !words.isEmpty {
            let labelled = Set(statsLabels(words).map { $0.name })
            reading.outOfView = statNames.filter { !labelled.contains($0) }
        }
        var glyphRows: Set<String> = []
        for name in statNames {
            // By glyph, when every glyph of the count is a known drawing.
            if let pixels = pixels, let run = cells[name] {
                let spelled = spell(pixels, run, with: statsIndex, white: false)
                if spelled.sure, panelAmount(spelled.text) != nil {
                    reading.texts[name] = spelled.text
                    glyphRows.insert(name)
                    continue
                }
            }
            if let text = read[name] { reading.texts[name] = text; continue }
            // A lone zero the recogniser dropped: a single glyph that is a ring.
            if let pixels = pixels, let run = cells[name], run.pieces.count == 1, isLoneZero(pixels, run.pieces[0]) {
                reading.texts[name] = "0"
                continue
            }
            // Last, the recogniser shown just this row's cell.
            guard let word = words.filter({ $0.text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }).min(by: { $0.box.minX < $1.box.minX }) else { continue }
            let tall = word.box.height
            let cell = CGRect(x: 0.55, y: word.box.midY - tall * 1.2, width: 0.42, height: tall * 2.4).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
                guard let text = recognise(shot, as: preparation, region: cell, level: level).first?.text else { continue }
                let count = repairCount(text)
                if panelAmount(count) != nil, isWrittenFigure(count) { reading.texts[name] = count; break }
            }
        }
        let notFallen = statsNotFallen(&reading, look: look)
        if reading.complete, notFallen {
            reading.voteRows = statNames.filter { reading.texts[$0] != nil && !glyphRows.contains($0) }
            statsGap.accepted(reading, after: lastStats)
            if let pixels = pixels {
                timed("learnStats") { learnStats(pixels, cells, reading) }
                if var layout = StatsLayout(width: pixels.width, height: pixels.height, title: titleRow, words: words) {
                    layout.others = others
                    layout.moment = moment
                    statsLayout = layout
                }
            }
            // The shares are held to the total this reading has just proved.
            (reading.more, reading.moreUnread) = settledMore(others.map { $0.read }, total: reading.texts["Total Enemies"].flatMap { figureRange($0) })
            return reading
        }
        // One type row unread and everything else in place: the row can only be the total less
        // the others. That figure is not written into the reading (it would make the sum check
        // prove nothing), but it does say what the unread glyphs are, so they can be learned and
        // the row read by glyph from then on.
        let unread = statParts.filter { reading.texts[$0] == nil }
        if unread.count == 1, notFallen, let pixels = pixels, let total = reading.value("Total Enemies"), reading.wave != nil,
           firstMatch(#"^\d+$"#, in: reading.texts["Total Enemies"] ?? "") != nil {
            // (Not when a Scatter has been destroyed now or lately: its splits are being destroyed,
            // and the untyped enemies are moving with them.)
            let others = statParts.filter { $0 != unread[0] }.compactMap { reading.value($0) }.reduce(0, +) + statsGap.allowed
            let scattersSteady = unread[0] != "Scatters" && !statsGap.scatterLately(in: reading, after: lastStats)
            if total >= others, scattersSteady {
                var filled = reading
                filled.texts[unread[0]] = String(Int(total - others))
                learnStats(pixels, cells, filled, only: unread[0])
            }
        }
        if betterAttempt(reading, than: best) {
            best = reading
            best.voteRows = statNames.filter { reading.texts[$0] != nil && !glyphRows.contains($0) }
        }
    }
    // Nothing passed every check. The best attempt goes back with its total taken out, so it
    // cannot be mistaken for a complete reading.
    if best.complete {
        best.texts["Total Enemies"] = nil
        best.voteRows.removeAll { $0 == "Total Enemies" }
        best.rejected = "a count below the last reading's"
    }
    best.unread = !anyWords
    (best.more, best.moreUnread) = settledMore(others.map { $0.read }, total: nil)
    return best
}

/// Allows in `reading` for the battle's untyped enemies, and says whether none of its counts is
/// below the last accepted reading's. Counts only ever rise within a battle. A wave lower than the
/// last one read is a new battle, and there the counts start again: the untyped enemies with them.
func statsNotFallen(_ reading: inout StatsReading, look: Int) -> Bool {
    let sameBattle = UntypedGap.sameBattle(reading, as: lastStats)
    reading.untypedAllowed = statsGap.allowance(for: reading, after: lastStats, look: look)
    // (A row not read has not fallen: every reading taken is complete as well, which needs every row.
    // Counted as -1, it kept the one-row-unread learning from ever running within a battle.)
    return !sameBattle || statNames.allSatisfy { name in reading.value(name).map { $0 >= (lastStats!.value(name) ?? 0) * 0.999 } ?? true }
}

/// Puts a count down as the wave that ended, with the wave on its title kept beside it (`shownWave`).
///
/// One whose title was not read has no wave to be complete by, and nothing was held to the count before
/// it (`readStats`). Given the wave here it would be complete unchecked, so it is checked here: against the
/// wave its film was made at.
func putDown(_ read: inout StatsReading, as ended: (tier: Int, wave: Int), filmWave: Int?) {
    let untitled = read.wave == nil
    read.shownWave = read.wave
    (read.tier, read.wave) = (ended.tier, ended.wave)
    guard untitled, read.texts["Total Enemies"] != nil else { return }
    var checked = read
    checked.shownWave = filmWave
    let stands = statsNotFallen(&checked, look: statsLooks)
    read.untypedAllowed = checked.untypedAllowed
    if !stands {
        read.texts["Total Enemies"] = nil
        read.voteRows.removeAll { $0 == "Total Enemies" }
        read.rejected = "a count below the last reading's"
    }
}

/// Whether a STATS screenshot is read by glyph alone when it can be. TOWER_STATS_BY_GLYPH=0:
/// never, the recogniser reads every one, as it did until 2026-12-04. =check: both, and what
/// differs is said on stderr and counted in the timings.
enum StatsByGlyph { case usual, never, checked }
let statsByGlyph: StatsByGlyph = environment["TOWER_STATS_BY_GLYPH"] == "0" ? .never : environment["TOWER_STATS_BY_GLYPH"] == "check" ? .checked : .usual

/// A STATS screenshot read with no request to the recogniser: for one taken with the list where
/// the last complete reading left it (`layout`, of the same moment), which is most of them. The
/// driver looked twice a second while it stayed on STATS (until 2026-12-05), and the recogniser took a sixth of a second and more over each
/// screenshot only to say again where the title and the labels are: the counts were read by
/// glyph all along.
///
/// It stands only where the recogniser's reading would have been the same: the title and all
/// fourteen counts spelled from drawings the matcher is sure of, every check passed, and every
/// row of the other sections the layout has either spelled by glyph too or drawn with the very
/// glyphs it had on the layout's screenshot (a figure that has not changed says what it said
/// there; so does the half of a row the list's foot cuts off). Anything less is nil, and the
/// screenshot is read the usual way, which is also where anything new is learned.
func readStatsByGlyph(_ pixels: Pixels, _ layout: StatsLayout, shot: Shot, expecting expected: (tier: Int, wave: Int)?, look: Int) -> StatsReading? {
    /// Why not, for the timings.
    func no(_ why: String) -> StatsReading? {
        timings.add("readStats: not by glyph alone, \(why)", 0)
        return nil
    }
    guard matcherAvailable, let spelled = statsTitleByGlyph(pixels, row: layout.title, widen: 2),
          let title = statsTitle(byGlyph: spelled, read: nil, expecting: expected) else { return no("the title") }
    var reading = StatsReading()
    (reading.tier, reading.wave) = (title.tier, title.wave)
    let cells = statsCells(pixels, words: layout.labels)
    for name in statNames {
        guard let run = cells[name] else { return no("a count") }
        let spelled = spell(pixels, run, with: statsIndex, white: false)
        guard spelled.sure, panelAmount(spelled.text) != nil else { return no("a count") }
        reading.texts[name] = spelled.text
    }
    // Each row is looked for with no figure given: what the recogniser said of it then is not
    // what it would say now.
    var rows = readRows(layout.others.map { placed in
        var row = placed.read.row
        row.value = nil
        return (row, placed.label)
    }, shot: shot, pixels: pixels, cells: false)
    for (index, then) in layout.others.enumerated() where rows[index].by != .glyph {
        guard rows[index].shapes == then.read.shapes else {
            if timings.each { FileHandle.standardError.write("stats by glyph: \(then.read.row.key) is not spelled by its glyphs, and they have changed\n".data(using: .utf8)!) }
            return no("a row of another section")
        }
        rows[index] = then.read
    }
    guard statsNotFallen(&reading, look: look), reading.complete else { return no("the checks") }
    statsGap.accepted(reading, after: lastStats)
    (reading.more, reading.moreUnread) = settledMore(rows, total: reading.texts["Total Enemies"].flatMap { figureRange($0) })
    return reading
}

/// The Total Enemies section read by glyph alone, from where `layout` says the title and the rows
/// are: for a screenshot the recogniser could not read. It is held to every check any reading is,
/// and nothing is learned from it (it takes only glyphs the matcher knows for sure). One that
/// does not pass goes back `unread`, as a screenshot with no words always has, so it says nothing
/// about where the list is: with the recogniser failing it could not be found again anyway.
func readStatsByLayout(_ pixels: Pixels, _ layout: StatsLayout, expecting expected: (tier: Int, wave: Int)?, look: Int) -> StatsReading {
    var reading = StatsReading()
    reading.fromLayout = true
    let title = statsTitle(byGlyph: statsTitleByGlyph(pixels, row: layout.title, widen: 2), read: nil, expecting: expected)
    reading.tier = title?.tier
    reading.wave = title?.wave
    let cells = statsCells(pixels, words: layout.labels)
    for name in statNames {
        guard let run = cells[name] else { continue }
        let spelled = spell(pixels, run, with: statsIndex, white: false)
        if spelled.sure, panelAmount(spelled.text) != nil {
            reading.texts[name] = spelled.text
        } else if run.pieces.count == 1, isLoneZero(pixels, run.pieces[0]) {
            reading.texts[name] = "0"
        }
    }
    if statsNotFallen(&reading, look: look), reading.complete {
        statsGap.accepted(reading, after: lastStats)
        return reading
    }
    // As below: an attempt that fails the checks cannot be mistaken for a complete reading.
    if reading.complete {
        reading.texts["Total Enemies"] = nil
        reading.rejected = "a count below the last reading's"
    }
    reading.unread = true
    return reading
}

/// Which of two attempts that failed the checks goes back: one whose title was read, over one
/// whose was not; otherwise the one with more rows. (With no title read by any, the last attempt
/// once went back whatever it had, and one with few rows sends the driver looking for the list.)
func betterAttempt(_ new: StatsReading, than best: StatsReading) -> Bool {
    if (new.wave != nil) != (best.wave != nil) { return new.wave != nil }
    return new.texts.count > best.texts.count
}

/// --build-stats-templates: rebuilds the STATS set of the templates file from a folder's STATS
/// screenshots and the stats.csv (or reread-stats.csv) that says what each one shows. The Wave
/// Info sets in the file are left as they are.
func buildStatsTemplates(from folder: String) {
    guard let data = FileManager.default.contents(atPath: templatesPath), var templates = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else {
        fail("\(templatesPath) is missing. Build it with --build-templates first.")
    }
    var seen: [GlyphShape: [String: Int]] = [:]
    guard let count = collectStatsDrawings(from: folder, note: { _, character, shape, _ in seen[shape, default: [:]][character, default: 0] += 1 }) else {
        fail("no stats.csv or reread-stats.csv with a header in \(folder)")
    }
    let (used, cellsUsed, miscounted) = (count.used, count.cells - count.miscounted, count.miscounted)
    var made: [GlyphTemplate] = []
    var conflicts = 0
    for (shape, labels) in seen {
        let total = labels.values.reduce(0, +)
        if labels.count > 1 { conflicts += 1 }
        // Every label here comes from a reading whose rows added up, so a drawing seen once is kept.
        guard let character = settledLabel(labels, least: 1) else { continue }
        made.append(GlyphTemplate(character: character, shape: shape, samples: total))
    }
    templates.stats = made.sorted(by: templateOrder)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let out = try? encoder.encode(templates), (try? out.write(to: URL(fileURLWithPath: templatesPath), options: .atomic)) != nil else { fail("could not write \(templatesPath)") }
    let summary = Dictionary(grouping: templates.stats, by: { $0.character }).sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value.count)" }.joined(separator: " ")
    print("Read \(used) STATS screenshots; \(cellsUsed) counts, \(miscounted) skipped because the glyph count did not match.")
    print("STATS drawings kept per character: \(summary)")
    print("\(conflicts) drawings were labelled as more than one character. Wave Info sets unchanged: \(templates.values.count) and \(templates.title.count) drawings.")
    print("Wrote \(templatesPath).")
}

/// `filmWave` is the wave on the screenshot's title where the count is put down as another's (a
/// count filmed as a wave turned goes down as the wave that ended); `why` says why a count is not
/// complete. Both were added on 2026-12-14, after `battle`.
let statsCsvHeader = (["capturedAt", "file", "tier", "wave", "complete"] + statNames.map { $0.replacingOccurrences(of: " ", with: "") } + ["battle", "filmWave", "why"]).joined(separator: ",")
func statsCsvLine(_ stats: StatsReading, capturedAt: String, file: String, battle: Int? = nil) -> String {
    ([capturedAt, file, stats.tier.map(String.init) ?? "", stats.wave.map(String.init) ?? "", stats.complete ? "yes" : "no"]
        + statNames.map { stats.texts[$0] ?? "" } + [battle.map(String.init) ?? "", stats.shownWave.map(String.init) ?? "", stats.why ?? ""]).map(csvField).joined(separator: ",")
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
    line += paint(" │ ", .dim) + (stats.byGlyph ? paint("glyph", .dim) : paint("vote \(stats.texts.count - stats.voteRows.count)/\(statNames.count) by glyph", .dim))
    if !stats.complete {
        line += "  " + paint(stats.unread ? "✗ not read: text recognition gave nothing" : "✗ incomplete read", .bold, .red)
        if !stats.unread, let why = stats.why { line += paint(" (\(why))", .red) }
    }
    return line
}
