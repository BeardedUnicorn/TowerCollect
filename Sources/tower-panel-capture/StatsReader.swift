// Reading the STATS tab's Total Enemies section.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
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
///
/// `expecting` is the tier and wave the Wave Info tab had just shown. The title here is read once,
/// with no vote, so a title that is not that wave or one of the two after it is taken as misread
/// and the reading is left without a wave (which leaves it incomplete).
func readStats(_ image: CGImage, expecting expected: (tier: Int, wave: Int)? = nil) -> StatsReading {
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
        var titleMisread = false
        for row in groupIntoRows(words) {
            let text = row.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if reading.wave == nil, !titleMisread, let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: text) {
                reading.tier = Int(m[1])
                reading.wave = Int(m[2])
                if let expected = expected, let tier = reading.tier, let wave = reading.wave,
                   tier != expected.tier || wave < expected.wave || wave > expected.wave + 2 {
                    reading.tier = nil
                    reading.wave = nil
                    titleMisread = true
                }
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
