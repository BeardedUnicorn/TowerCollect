// The STATS tab's Utility section, read with every wave.

import AppKit
import CoreGraphics
import Foundation
import Synchronization
import Vision

// MARK: - Utility, wave by wave
//
// Utility is six running counts for the battle: recovery packages, the three free upgrades, and
// the enemy attack and health levels skipped. What happens across one skipped wave or one boss wave
// needs them every wave (the old loop's sweep of the whole list gave them about every 75 waves).
// Each wave's film of STATS stops with Utility's heading at the top of the list's view, Counts
// under it, and that frame is read for them (Home.swift).
//
// Why the film, and not a screenshot where Total Enemies is read. Measured on the screenshots of 2026-12-01
// and the sweeps of 2026-12-03 (a window 1284 x 1902 pixels): the list shows 1350 pixels, a row
// is 52.7 and a heading takes 95 more; between Utility's first row and the Total Enemies row lie
// Utility's own six rows, Counts (9), Enemies Hit By (16), Killed With Effect Active (8) and four
// headings: 46.2 rows, 2436 pixels, 1.8 times what the list shows. No one place shows both.
//
// Until 2026-12-05, when the driver stayed on Total Enemies, it went to Utility once a wave: it
// dragged the list up, took one screenshot and dragged back, and left out waves too short for it.

/// The section's rows, in the order the list has them.
let utilityNames = ["Recovery Packages", "Free Attack Upgrade", "Free Defense Upgrade", "Free Utility Upgrade",
                    "Enemy Attack Levels Skipped", "Enemy Health Levels Skipped"]

/// What the Utility section showed, each count as it was written: "131", "0", "1.09K".
struct UtilityReading: Sendable {
    var tier: Int? = nil
    var wave: Int? = nil
    var texts: [String: String] = [:]
    /// The rows the glyph matcher could not spell, which two readings by the recogniser agreed on.
    var voteRows: [String] = []
    /// What was left out and why: a count not read, or one below the last ("Free Attack Upgrade:
    /// 53 after 59"). A count named here is not in `texts`.
    var suspect: [String] = []
    /// How many of the six labels the recogniser found, and where the first row sits (a fraction
    /// of the screenshot's height, from the top): what the driver steers its next visit by.
    var found = 0
    var firstRowY: Double? = nil
    /// The recogniser gave no words at all.
    var unread = false
    /// The Counts section's Second Wind and Demon Mode rows, which stand under Utility on the same
    /// screenshot, read by the same rules: how many times each has fired this battle (DemonMode.swift).
    var counts: [String: String] = [:]

    /// Every count read and none doubted.
    var complete: Bool { wave != nil && suspect.isEmpty && utilityNames.allSatisfy { texts[$0] != nil } }
    /// "glyph" when every count was spelled from stored drawings, "vote" when any was the recogniser's.
    var reader: String { voteRows.isEmpty ? "glyph" : "vote" }
}

/// Which of the six rows a label is, if any: its name, or within two letters of it and nearer to
/// it than to any other. (A row cut by the list's edge reads as "Rocovory Dackagos": four letters
/// out, and not taken.)
func utilityIndex(_ label: String) -> Int? {
    let text = label.trimmingCharacters(in: .whitespaces).lowercased()
    let distances = utilityNames.map { editDistance(text, $0.lowercased()) }
    guard let best = distances.min(), best <= 2, distances.filter({ $0 == best }).count == 1 else { return nil }
    return distances.firstIndex(of: best)
}

/// Where the six rows are in a look's words.
struct UtilityPlaces {
    /// Each row that is in view, with its label: the recogniser's word, or where the row must be
    /// (a row's label the recogniser missed, placed from the others).
    var rows: [(row: StatsRow, label: Word)]
    /// Where the first row is, from the top, and how far apart rows are: fractions of the height.
    var firstRowY: Double
    var pitch: Double
    /// Labels the recogniser found.
    var found: Int
}

func middle(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    return values.sorted()[values.count / 2]
}

/// The six rows among a look's words. They stand one under another at one pitch, so two labels
/// place all six, and a label that does not stand where the others put it is not one of them:
/// "Recovery Packages" is also a row of Health Regenerated, some forty rows up the list.
func utilityRowsPlaced(_ words: [Word]) -> UtilityPlaces? {
    let candidates = statsRowsPlaced(words).compactMap { placed -> (index: Int, row: StatsRow, label: Word, y: Double)? in
        utilityIndex(placed.row.label).map { ($0, placed.row, placed.label, Double(1 - placed.label.box.midY)) }
    }
    var pitches: [Double] = []
    for a in candidates { for b in candidates where b.index > a.index { pitches.append((b.y - a.y) / Double(b.index - a.index)) } }
    guard let pitch = middle(pitches.filter { $0 > 0.008 && $0 < 0.08 }),
          let first = middle(candidates.map { $0.y - Double($0.index) * pitch }) else { return nil }
    var kept: [Int: (row: StatsRow, label: Word, y: Double)] = [:]
    for candidate in candidates {
        let off = abs(candidate.y - (first + Double(candidate.index) * pitch))
        guard off < 0.4 * pitch else { continue }
        if let held = kept[candidate.index], abs(held.y - (first + Double(candidate.index) * pitch)) <= off { continue }
        kept[candidate.index] = (candidate.row, candidate.label, candidate.y)
    }
    guard kept.count >= 2, let tall = middle(kept.values.map { Double($0.label.box.height) }) else { return nil }
    // The list begins under the tabs and ends a little above the window's foot.
    let tabs = words.first { firstMatch(#"^(WAVE\s*INFO|[S5]TAT[S5])$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
    let listTop = tabs.map { Double(1 - $0.box.minY) + 0.01 }
        ?? words.first { firstMatch(titlePattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }.map { Double(1 - $0.box.midY) + 0.095 } ?? 0.2
    var rows: [(row: StatsRow, label: Word)] = []
    for (index, name) in utilityNames.enumerated() {
        if let held = kept[index] {
            rows.append((StatsRow(section: "Utility", label: name, value: held.row.value), held.label))
        } else {
            let y = first + Double(index) * pitch
            guard y > listTop + 0.6 * pitch, y < 0.955 else { continue }
            rows.append((StatsRow(section: "Utility", label: name, value: nil),
                         Word(text: name, box: CGRect(x: 0.19, y: 1 - y - tall / 2, width: 0.2, height: tall))))
        }
    }
    return UtilityPlaces(rows: rows, firstRowY: first, pitch: pitch, found: kept.count)
}

/// The Counts section's rows `countsNames` among a look's words: under Utility's last row
/// (`below`, a fraction of the height from the top), by their names within two letters.
func countsRowsPlaced(_ words: [Word], below: Double) -> [(row: StatsRow, label: Word)] {
    var rows: [(row: StatsRow, label: Word)] = []
    for placed in statsRowsPlaced(words) where Double(1 - placed.label.box.midY) > below {
        let text = placed.row.label.trimmingCharacters(in: .whitespaces).lowercased()
        let distances = countsNames.map { editDistance(text, $0.lowercased()) }
        guard let best = distances.min(), best <= 2, distances.filter({ $0 == best }).count == 1, let index = distances.firstIndex(of: best),
              !rows.contains(where: { $0.row.label == countsNames[index] }) else { continue }
        rows.append((StatsRow(section: "Counts", label: countsNames[index], value: placed.row.value), placed.label))
    }
    return rows
}

/// A figure as a running count writes it, "131" or "1.09K", without spaces. Nil for anything else.
func utilityCount(_ text: String?) -> String? {
    guard let text = text else { return nil }
    let compact = FigureFormat.compact(text)
    guard let format = FigureFormat.of(compact), format == .count || format == .short else { return nil }
    return compact
}

/// The Utility section in a screenshot of the STATS tab.
///
/// The labels are found by the recogniser and held to the six names. Each count is spelled glyph
/// by glyph from the STATS drawings, as Total Enemies' counts are. A count the drawings do not
/// settle is taken from the recogniser only when two of its readings agree: the whole screenshot,
/// the row's cell alone, and the cell shown another way. (One reading is not enough: the
/// recogniser drops a lone digit and takes one digit for another, and these rows have no sum to
/// catch it.) A count that is neither is left out and named in `suspect`.
///
/// `title` is the title the driver read off this screenshot by its pixels, when it did.
func readUtility(_ image: CGImage, title given: String? = nil) -> UtilityReading {
    var reading = UtilityReading()
    if case let (tier?, wave?) = titleTierWave(given) { (reading.tier, reading.wave) = (tier, wave) }
    let pixels = Pixels(image)
    if matcherAvailable { _ = glyphTemplates() }
    let shot = Shot(image)
    var anyWords = false
    for preparation in preparations.prefix(3) {
        // The list only, and its title while the wave is still to be read off it. Its cells, when
        // asked again, are read from the whole picture (`shot`).
        let words = recogniseParts(shot, as: preparation, regions: reading.wave == nil ? [statsReadRegion, statsTitleRegion] : [statsReadRegion])
        if words.isEmpty {
            if recogniser.failure != nil { break }
            continue
        }
        anyWords = true
        if reading.wave == nil {
            for row in groupIntoRows(words) {
                let text = row.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                guard let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: text) else { continue }
                let read = Int(m[1]).flatMap { tier in Int(m[2]).map { (tier: tier, wave: $0) } }
                let title = statsTitle(byGlyph: pixels.flatMap { statsTitleByGlyph($0, row: row) }, read: read, expecting: nil)
                (reading.tier, reading.wave) = (title?.tier, title?.wave)
                break
            }
        }
        guard let places = utilityRowsPlaced(words) else { continue }
        reading.found = places.found
        reading.firstRowY = places.firstRowY
        reading.texts = [:]
        reading.voteRows = []
        reading.suspect = []
        // Under Utility's last row, Counts: Second Wind and Demon Mode, read the same way.
        let counts = countsRowsPlaced(words, below: places.firstRowY + (Double(utilityNames.count) - 0.5) * places.pitch)
        reading.counts = [:]
        let rows = readRows(places.rows + counts, shot: shot, pixels: pixels, witness: true, cells: true)
        for (read, placed) in zip(rows, places.rows + counts) {
            let name = read.row.label
            let isCount = read.row.section == "Counts"
            switch settleRowFigure(read, label: placed.label, shot: shot, accept: utilityCount) {
            case .glyph(let count):
                if isCount { reading.counts[name] = count } else { reading.texts[name] = count }
            case .vote(let count):
                if isCount { reading.counts[name] = count; continue }
                reading.texts[name] = count
                reading.voteRows.append(name)
            case .zero:
                if isCount { reading.counts[name] = "0"; continue }
                reading.texts[name] = "0"
                reading.voteRows.append(name)
            case .unread(let witnesses):
                if !isCount { reading.suspect.append("\(name): not read" + (witnesses.isEmpty ? "" : " (the recogniser gave \(witnesses.joined(separator: ", ")))")) }
            }
        }
        for name in utilityNames where !places.rows.contains(where: { $0.row.label == name }) { reading.suspect.append("\(name): not in view") }
        if places.rows.count == utilityNames.count { return reading }
    }
    reading.unread = !anyWords
    if reading.texts.isEmpty, reading.suspect.isEmpty { reading.suspect.append(anyWords ? "the Utility section was not in view" : "text recognition gave nothing") }
    return reading
}

/// How a row's figure was settled: spelled from the drawings, agreed by two of the recogniser's
/// readings, a lone ring taken as "0", or not at all (with what the recogniser gave).
enum RowFigure: Equatable, Sendable {
    case glyph(String), vote(String), zero, unread(witnesses: [String])
}

/// A row's figure as the Utility and survival readers take it. Spelled from the STATS drawings,
/// it stands when it is a form `accept` takes. Otherwise it is the recogniser's only when two of its
/// readings agree: the whole screenshot, the row's cell alone, and the cell shown without the
/// inversion the first reading had (asked here when the first two did not agree). A lone ring is
/// "0", which the recogniser drops more often than it reads. One reading is not enough: the
/// recogniser drops a lone digit and takes one digit for another, and these rows have no sum.
func settleRowFigure(_ read: ReadRow, label: Word, shot: Shot, accept: (String?) -> String?) -> RowFigure {
    if read.by == .glyph, let figure = accept(read.row.value) { return .glyph(figure) }
    var witnesses = read.saw.compactMap { accept($0) }
    func agreed() -> String? { Dictionary(grouping: witnesses, by: { $0 }).first { $0.value.count >= 2 }?.key }
    if agreed() == nil {
        let tall = label.box.height
        let cell = CGRect(x: 0.55, y: label.box.midY - tall * 1.2, width: 0.42, height: tall * 2.4).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let text = recognise(shot, as: preparations[2], region: cell).map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if let figure = accept(text.isEmpty ? nil : cleanFigure(text)) { witnesses.append(figure) }
    }
    if let figure = agreed() { return .vote(figure) }
    if read.by == .zero { return .zero }
    return .unread(witnesses: witnesses)
}

// MARK: - The checks

/// Holds each count to the last one accepted: a running count never falls within a battle.
///
/// A count below the last is left out of the reading and named in `suspect`. Should the same
/// count stay below for three readings running, never falling among themselves, it was the
/// earlier, higher reading that was wrong: the lower count is taken from then on, and the
/// reading says so.
struct UtilityWatch: Sendable {
    private(set) var last: [String: String] = [:]
    private(set) var tier: Int? = nil
    private(set) var wave: Int? = nil
    private var doubts: [String: (value: Double, times: Int)] = [:]

    mutating func check(_ reading: inout UtilityReading) {
        // A wave lower than the last one read is a new battle, and the counts start again.
        if let now = reading.wave, let before = wave, now < before || reading.tier != tier { self = UtilityWatch() }
        if reading.wave != nil { (tier, wave) = (reading.tier, reading.wave) }
        for name in utilityNames {
            guard let text = reading.texts[name], let value = panelAmount(text) else { continue }
            guard let held = last[name], let before = panelAmount(held), value < before - lastDigit(of: text) - lastDigit(of: held) else {
                last[name] = text
                doubts[name] = nil
                continue
            }
            let times = (doubts[name].map { value >= $0.value ? $0.times : 0 } ?? 0) + 1
            if times >= 3 {
                reading.suspect.append("\(name): \(text) taken after three readings below \(held), which is taken as misread")
                last[name] = text
                doubts[name] = nil
            } else {
                doubts[name] = (value, times)
                reading.texts[name] = nil
                reading.voteRows.removeAll { $0 == name }
                reading.suspect.append("\(name): \(text) after \(held)")
            }
        }
    }
}

/// The Utility section's two skip counts less the ones the Wave Info modal gave for the same
/// wave: "attack" and "health", each only when the two differ. The counts are the same counters,
/// so a difference is a misread, a count that moved between the two screenshots (the Utility one
/// is taken a second or two later), or a rule not yet understood: it is written, not hidden.
func utilitySkipDifference(_ utility: [String: String], attackSkips: Int?, healthSkips: Int?) -> [String: Int] {
    var differ: [String: Int] = [:]
    for (key, name, panel) in [("attack", "Enemy Attack Levels Skipped", attackSkips), ("health", "Enemy Health Levels Skipped", healthSkips)] {
        guard let text = utility[name], let count = panelAmount(text), let panel = panel else { continue }
        // An abbreviated count ("1.09K") can only be held to its last digit.
        if abs(count - Double(panel)) > lastDigit(of: text) { differ[key] = Int(count) - panel }
    }
    return differ
}

// MARK: - What is written

var utilityCsvPath: String { "\(outDir)/utility.csv" }
let utilityCsvHeader = (["capturedAt", "file", "tier", "wave", "complete"] + utilityNames.map { $0.replacingOccurrences(of: " ", with: "") } + ["reader", "suspect"])
    .joined(separator: ",")
func utilityCsvLine(_ reading: UtilityReading, capturedAt: String, file: String) -> String {
    ([capturedAt, file, reading.tier.map(String.init) ?? "", reading.wave.map(String.init) ?? "", reading.complete ? "yes" : "no"]
        + utilityNames.map { reading.texts[$0] ?? "" } + [reading.texts.isEmpty ? "" : reading.reader, reading.suspect.joined(separator: "; ")]).map(csvField).joined(separator: ",")
}

/// What the Utility readings keep. Each part belongs to one thread: the STATS lane's watch, the
/// writer's rows.
final class UtilityState: @unchecked Sendable {
    // The STATS lane's.
    var watch = UtilityWatch()
    // The writer's.
    var byWave: [String: (reading: UtilityReading, at: String, taken: Date?)] = [:]
    var readings = 0, completeReadings = 0, differed = 0, keptIncomplete = 0
    var standing: (attack: Int, health: Int, times: Int) = (0, 0, 0)

    /// As a run starts. (For tests: a run has one of these.)
    func reset() {
        watch = UtilityWatch()
        byWave = [:]
        (readings, completeReadings, differed, keptIncomplete) = (0, 0, 0, 0)
        standing = (0, 0, 0)
    }
}
let utilityState = UtilityState()

/// A screenshot of the STATS tab scrolled to Utility, for the STATS lane.
struct UtilityJob: Sendable {
    var capturedAt: String
    /// The file's name, if it is kept.
    var name: String
    var trip: Int
    /// The title the driver read off the screenshot ("Tier6-Wave86"): the wave the counts are for.
    var title: String?
    var crop: CGRect?
    var image: CGImage?
    /// Where the screenshot waits while the readers are behind (`ReadPipeline.park`).
    var parkedAt: String? = nil
}

extension ReadPipeline {
    /// The lane the Total Enemies screenshots are read on reads this too, in the order taken: the
    /// reading reaches the writer before the wave's end does.
    func read(_ given: UtilityJob) {
        var waiting = given
        (waiting.image, waiting.parkedAt) = park(given.image, name: given.name)
        let job = waiting
        statsLane.async {
            guard let image = self.unpark(job.image, parkedAt: job.parkedAt) else { return }
            var reading = timed("readUtility") { readUtility(image, title: job.title) }
            // Second Wind and Demon Mode, for the driver (DemonMode.swift).
            if !reading.counts.isEmpty {
                let sighting = CountsSighting(secondWind: reading.counts[secondWindName].flatMap { Int($0) }, demonMode: reading.counts[demonModeName].flatMap { Int($0) },
                                              tier: reading.tier, wave: reading.wave)
                countsSightings.withLock { $0.append(sighting) }
            }
            utilityState.watch.check(&reading)
            let read = reading
            self.writer.async { utilityRead(read, name: job.name, crop: job.crop, image: image) }
        }
    }
}

/// A wave's Utility reading has arrived: a line of utility.csv, and it waits for the wave's row.
/// Its screenshot is kept when the reading is not complete (it is then the only record; two
/// hundred a run at most), and when every screenshot is kept. `name` is the screenshot's file
/// name, which begins with when it was taken, to the millisecond.
func utilityRead(_ reading: UtilityReading, name: String, crop: CGRect? = nil, image: CGImage? = nil) {
    let state = utilityState
    let at = name.hasSuffix("-utility.png") ? String(name.dropLast("-utility.png".count)) : (name as NSString).deletingPathExtension
    state.readings += 1
    if reading.complete { state.completeReadings += 1 }
    var kept = false
    if let image = image, options.keepAll || (!reading.complete && state.keptIncomplete < 200) {
        if !reading.complete { state.keptIncomplete += 1 }
        kept = writePNG(options.cropKept ? crop.flatMap { cropped(image, to: $0) } ?? image : image, to: "\(outDir)/\(name)")
    }
    if !FileManager.default.fileExists(atPath: utilityCsvPath) { append(utilityCsvHeader, to: utilityCsvPath) }
    append(utilityCsvLine(reading, capturedAt: at, file: kept ? name : ""), to: utilityCsvPath)
    guard let tier = reading.tier, let wave = reading.wave else { return }
    state.byWave["\(tier)|\(wave)"] = (reading, at, shotDate(name))
}

/// What a wave's row says of Utility: the counts, when and how they were read, what was doubted,
/// how the two skip counts stand beside the Wave Info modal's, and what the visit cost.
func utilityFields(for reading: Reading, capturedAt: String) -> [String: Any] {
    let state = utilityState
    guard let tier = reading.tier, let wave = reading.panelWave, !state.byWave.isEmpty else { return [:] }
    let key = "\(tier)|\(wave)"
    var fields: [String: Any] = [:]
    // A reading for a wave of this number left by an earlier battle is not this wave's.
    let rowAt = stampDate(capturedAt)
    if let held = state.byWave.removeValue(forKey: key),
       rowAt == nil || held.taken == nil || abs(held.taken!.timeIntervalSince(rowAt!)) < 120 {
        if !held.reading.texts.isEmpty {
            fields["utility"] = held.reading.texts
            fields["utilityReader"] = held.reading.reader
        }
        if !held.reading.counts.isEmpty { fields["counts"] = held.reading.counts }
        fields["utilityCapturedAt"] = held.at
        fields["utilityComplete"] = held.reading.complete
        if !held.reading.suspect.isEmpty { fields["utilitySuspect"] = held.reading.suspect }
        let differ = utilitySkipDifference(held.reading.texts, attackSkips: reading.attackSkips, healthSkips: reading.healthSkips)
        if !differ.isEmpty {
            fields["utilitySkipsDiffer"] = differ
            state.differed += 1
        }
        // The same difference wave after wave is not a count caught moving: it is said once.
        let now = (differ["attack"] ?? 0, differ["health"] ?? 0)
        state.standing = now == (state.standing.attack, state.standing.health) ? (now.0, now.1, state.standing.times + 1) : (now.0, now.1, 1)
        if state.standing.times == 5, now != (0, 0) {
            print(timePrefix(capturedAt) + warning("for five waves running the Utility section's skipped levels have stood apart from the Wave Info modal's by the same figure "
                + "(attack \(now.0 >= 0 ? "+" : "")\(now.0), health \(now.1 >= 0 ? "+" : "")\(now.1)). Each row says so in utilitySkipsDiffer."))
        }
    }
    // What is left for waves long past will never be asked for.
    if state.byWave.count > 8 { state.byWave = state.byWave.filter { entry in entry.value.taken.map { Date().timeIntervalSince($0) < 600 } ?? false } }
    return fields
}

/// What the Utility readings came to, for the closing lines (read on each wave's film of STATS).
func utilityAccount() -> [String] {
    let state = utilityState
    guard state.readings > 0 else { return [] }
    var lines = ["Utility: \(state.readings) wave\(state.readings == 1 ? "" : "s") read, \(state.completeReadings) completely, in \(utilityCsvPath)."]
    if state.differed > 0 { lines.append("  the skipped levels differed from the Wave Info modal's in \(state.differed) row\(state.differed == 1 ? "" : "s") (utilitySkipsDiffer).") }
    return lines
}
