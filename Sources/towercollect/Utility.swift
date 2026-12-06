// The STATS tab's Utility section, read with every wave.

import AppKit
import CoreGraphics
import Foundation
import Synchronization
import Vision

// MARK: - Utility, wave by wave
//
// Utility is six running counts for the battle: recovery packages, the three free upgrades, and
// the enemy attack and health levels skipped. A sweep of the whole list gives them every ten
// minutes, about every 75 waves; what happens across one skipped wave or one boss wave needs them
// every wave.
//
// The section is not on the screen the driver keeps. Measured on the screenshots of 2026-12-01
// and the sweeps of 2026-12-03 (a window 1284 x 1902 pixels): the list shows 1350 pixels, a row
// is 52.7 and a heading takes 95 more; between Utility's first row and the Total Enemies row lie
// Utility's own six rows, Counts (9), Enemies Hit By (16), Killed With Effect Active (8) and four
// headings: 46.2 rows, 2436 pixels, 1.8 times what the list shows. No one place shows both.
//
// So the driver goes there once a wave: right after the wave's WAVE INFO screenshot, while the
// wave is young, it drags the list up to Utility, takes one screenshot, drags back, and checks by
// a recognised look that the whole of Total Enemies is in view again before it carries on. The
// game is not paused. The looks at Total Enemies that close the wave come after the visit; a wave
// too short for that is not left (`UtilityPlan.worthLeaving`), and when visits still run over the
// end of waves they are made every second wave, then every fourth (`UtilityState.noted`).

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

/// Where the Total Enemies row stands, as the STATS lane last read it completely.
struct StatsHome: Sendable {
    /// The row's middle and the distance between rows, as fractions of the height from the top.
    var y: Double
    var pitch: Double
    var at: Date
}

/// Where the Total Enemies row stood on the STATS screenshots the lane read of the list at rest
/// (`listSettled`) since the last drag: what the driver judges a visit's return by.
struct ListRest: Sendable, Equatable {
    /// The row's middle, as a fraction of the height from the top: by its label on a complete
    /// reading, by the rows under it (`StatsReading.rowsStand`) on one the list's top cut short.
    /// Nil while no reading has said.
    var y: Double?
    var complete: Bool
    /// How many drags the driver had made when the screenshots were taken (`listMoves`).
    var moves: Int
    /// The readings since that drag that said nothing of where the row is.
    var blind: Int = 0
}

/// What the lane made of a visit's screenshot, for the driver to steer the next visit by.
struct UtilityFeedback: Sendable {
    var trip: Int
    var firstRowY: Double?
    var found: Int
}

/// Everything the Utility visits keep. Each part belongs to one thread: the driver's to the
/// thread that works the game, the lane's to the STATS lane, the writer's to the writer. What
/// passes between them goes through the two locked values.
final class UtilityState: @unchecked Sendable {
    // From the STATS lane to the driver.
    let home = Mutex<StatsHome?>(nil)
    let feedback = Mutex<UtilityFeedback?>(nil)
    let rest = Mutex<ListRest?>(nil)

    // The STATS lane's.
    var watch = UtilityWatch()

    // The writer's.
    var byWave: [String: (reading: UtilityReading, at: String, taken: Date?)] = [:]
    var visitsByWave: [String: (seconds: Double, overran: Bool)] = [:]
    var readings = 0, completeReadings = 0, differed = 0, keptIncomplete = 0
    var standing: (attack: Int, health: Int, times: Int) = (0, 0, 0)

    // The driver's.
    /// From the Total Enemies row up to Utility's first row, as a fraction of the window's
    /// height: what a visit drags. Nil until a visit or a search has shown it.
    var gap: Double? = nil
    /// What the drags back fall short by, learned from where each one left the list.
    var backBias = 0.0
    /// Where the Total Enemies row is kept.
    var homeY: Double? = nil
    var visitedTrip = -1, lastVisitTrip = -1_000, declinedTrip = -1
    /// A visit's length, there and back, as the last ones went.
    var roundTrip = 2.0
    /// The last three visits' lengths. A visit is begun only when the longest of them fits in
    /// what is left of the wave: the average let visits of 5 to 7 seconds begin with 4 to spare
    /// (2026-12-04), and the wave's count stopped at the visit.
    var lastTrips: [Double] = []
    /// What a visit is taken to need.
    var expectedTrip: Double { max(roundTrip, lastTrips.max() ?? 0) }
    /// After a visit: where the Total Enemies row was meant to come back to, the distance between
    /// rows, how many drags had been made at the end of the way back, and the visit's trip, until
    /// a reading of the list at rest says where it came to rest (`utilityReturnLost`).
    var returnCheck: (homeY: Double, pitch: Double, moves: Int, trip: Int)? = nil
    var watchedTrip = -1, watchedAge = 0.0
    var lastWaveSeconds: Double? = nil
    /// The visit whose screenshot the lane has yet to answer for: its trip and where the first
    /// row was meant to land.
    var pending: (trip: Int, target: Double)? = nil
    /// When the last visit came back, until a reading of the list at rest has followed it.
    var returnedAt: Date? = nil
    /// Trips the loop has watched begin since the run started.
    var watchedTrips = 0
    var misses = 0, failedSearches = 0
    var searchedAt: Date? = nil
    var off = false
    /// A visit is made every so many waves: one, until visits run over the ends of waves.
    var every = 1
    var recent: [Bool] = []
    var visits = 0, overruns = 0, declined = 0, lostReturns = 0, corrected = 0
    /// How often the list was found a row or so off Total Enemies and dragged back (`statsNudged`).
    var nudged = 0
    var secondsInAll = 0.0

    /// A visit is over. When three of the last twenty ran over the end of their wave, visits are
    /// made half as often (every eighth wave at the least); after twenty running that did not,
    /// twice as often again. True when how often has just changed.
    func noted(overran: Bool) -> Bool {
        visits += 1
        if overran { overruns += 1 }
        recent.append(overran)
        if recent.count > 20 { recent.removeFirst() }
        if recent.filter({ $0 }).count >= 3, every < 8 {
            every *= 2
        } else if recent.count == 20, !recent.contains(true), every > 1 {
            every /= 2
        } else {
            return false
        }
        recent = []
        return true
    }

    /// As a run starts. (For tests: a run has one of these.)
    func reset() {
        home.withLock { $0 = nil }
        feedback.withLock { $0 = nil }
        rest.withLock { $0 = nil }
        watch = UtilityWatch()
        (byWave, visitsByWave) = ([:], [:])
        (readings, completeReadings, differed, keptIncomplete) = (0, 0, 0, 0)
        standing = (0, 0, 0)
        (gap, backBias, homeY) = (nil, 0, nil)
        (visitedTrip, lastVisitTrip, declinedTrip) = (-1, -1_000, -1)
        (roundTrip, watchedTrip, watchedAge, lastWaveSeconds) = (2.0, -1, 0, nil)
        pending = nil
        (lastTrips, returnCheck) = ([], nil)
        (returnedAt, watchedTrips) = (nil, 0)
        (misses, failedSearches, searchedAt, off) = (0, 0, nil, false)
        (every, recent) = (1, [])
        (visits, overruns, declined, lostReturns, corrected, secondsInAll) = (0, 0, 0, 0, 0, 0)
        nudged = 0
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
    var image: CGImage
}

extension ReadPipeline {
    /// The lane the Total Enemies screenshots are read on reads this too, in the order taken: the
    /// reading reaches the writer before the wave's end does.
    func read(_ job: UtilityJob) {
        statsLane.async {
            var reading = timed("readUtility") { readUtility(job.image, title: job.title) }
            utilityState.feedback.withLock { $0 = UtilityFeedback(trip: job.trip, firstRowY: reading.firstRowY, found: reading.found) }
            // Second Wind and Demon Mode, for the driver (DemonMode.swift).
            if !reading.counts.isEmpty {
                let sighting = CountsSighting(secondWind: reading.counts[secondWindName].flatMap { Int($0) }, demonMode: reading.counts[demonModeName].flatMap { Int($0) },
                                              tier: reading.tier, wave: reading.wave)
                countsSightings.withLock { $0.append(sighting) }
            }
            utilityState.watch.check(&reading)
            let read = reading
            self.writer.async { utilityRead(read, name: job.name, crop: job.crop, image: job.image) }
        }
    }
}

/// The STATS lane has read Total Enemies completely: where its rows stand is kept for the driver.
/// The row's middle, as kept.
@discardableResult
func noteStatsHome() -> Double? {
    guard let layout = statsLayout, let first = layout.labels.first(where: { $0.text == "Total Enemies" }),
          let last = layout.labels.first(where: { $0.text == "Summoned Enemies" }) else { return nil }
    let y = Double(1 - first.box.midY), pitch = (Double(1 - last.box.midY) - y) / Double(statNames.count - 1)
    guard pitch > 0 else { return nil }
    utilityState.home.withLock { $0 = StatsHome(y: y, pitch: pitch, at: Date()) }
    return y
}

/// The STATS lane has read a screenshot: where the Total Enemies row stood, if the list was at
/// rest (`moves` is nil for one taken while it may still have been coasting) and the reading
/// says. `homeY` is what `noteStatsHome` kept of a complete reading.
/// A reading that says nothing (the rows too few, the recogniser silent) is counted; one that
/// does not take the place of one that said, until the list is dragged again.
func noteStatsRest(_ stats: StatsReading, homeY: Double?, moves: Int?) {
    guard let moves = moves else { return }
    let y = stats.complete ? homeY : stats.rowsStand
    utilityState.rest.withLock { rest in
        let same = rest.flatMap { $0.moves == moves ? $0 : nil }
        if let y = y {
            rest = ListRest(y: y, complete: stats.complete, moves: moves, blind: same?.blind ?? 0)
        } else if let same = same, same.y != nil {
            rest?.blind = same.blind + 1
        } else {
            rest = ListRest(y: nil, complete: false, moves: moves, blind: (same?.blind ?? 0) + 1)
        }
    }
}

/// Where the Total Enemies row stands (`StatsReading.rowsStand`), when three readings running
/// have been incomplete: for the driver, which drags the list down when that is too near the
/// list's top for the row to show whole (`statsNudged`). Nil otherwise.
///
/// On the live runs of 2026-12-04 a quicker drag back from Utility left the list coasting: one
/// complete reading confirmed the return, the list came to rest a row on with Total Enemies cut
/// in two, and every reading of the next eighteen waves was incomplete. Nothing looked for a
/// list a row off its place: the rows were all there, and the slow search takes the half row
/// the recogniser still reads for the section in view. (It is held to the list's top and not to
/// where the last complete reading had the row: that place creeps up with the list, a third of
/// a row at a time, until the row is cut.)
///
/// Only readings of the list as it is now count: each says how many drags had been made when its
/// screenshot was taken, and a drag since starts the count again. Readings taken before the
/// driver dragged the list back once set off a second drag, down past the row.
let statsOff = Mutex<(stands: Double, moves: Int)?>(nil)
/// How many readings running have been incomplete, and the drags made when they were taken.
/// Only the STATS lane touches them.
nonisolated(unsafe) var statsOffLooks = 0
nonisolated(unsafe) var statsOffMoves: Int? = nil

/// The STATS lane has read a screenshot: where its rows stand, if it was not complete. `moves` is
/// nil for a screenshot of a list that may still have been coasting after a drag, which says
/// nothing of where it rests.
func noteStatsOff(_ stats: StatsReading, moves: Int?) {
    guard let moves = moves else { return }
    guard !stats.complete, let stands = stats.rowsStand else {
        // A reading with no word says nothing of where the list is.
        if !stats.unread { statsOffLooks = 0 }
        if stats.complete { statsOff.withLock { $0 = nil } }
        return
    }
    if moves != statsOffMoves { (statsOffLooks, statsOffMoves) = (0, moves) }
    statsOffLooks += 1
    if statsOffLooks >= 3 { statsOff.withLock { $0 = (stands, moves) } }
}

extension UtilityPlan {
    /// How far down the list is to be dragged for the Total Enemies row to show whole, as a
    /// fraction of the height: the row's middle is `stands`, the list begins at `listTop`, and
    /// rows are `pitch` apart. A row whose middle is six tenths of a row under the top or lower
    /// shows whole, and nothing is to be done: nil. One higher is brought to a whole row under it.
    static func nudge(stands: Double, listTop: Double, pitch: Double) -> Double? {
        guard pitch > 0, stands < listTop + 0.6 * pitch else { return nil }
        let down = listTop + pitch - stands
        return down < 0.3 ? down : nil
    }
}

/// Three readings running were incomplete with the Total Enemies row cut by the list's top: one
/// careful drag brings it down. True when the drag was made.
func statsNudged() -> Bool {
    guard let off = statsOff.withLock({ $0 }) else { return false }
    statsOff.withLock { $0 = nil }
    // The list has been dragged since those readings: they say nothing of where it is now.
    guard off.moves == listMoves.load(ordering: .relaxed) else { return false }
    let stands = off.stands
    guard let place = titlePlace, let pitch = utilityState.home.withLock({ $0?.pitch }) else { return false }
    let titleY = Double(place.line.lowerBound + place.line.upperBound) / 2 / Double(place.height)
    guard let down = UtilityPlan.nudge(stands: stands, listTop: titleY + 0.095, pitch: pitch), !stopRequested, let window = findWindow(owner: options.app) else { return false }
    clickWindow = window
    utilityState.nudged += 1
    let x = window.bounds.midX
    drag(from: CGPoint(x: x, y: window.bounds.minY + window.bounds.height * 0.6),
         to: CGPoint(x: x, y: window.bounds.minY + window.bounds.height * (0.6 + down)), settle: 0.3)
    if environment["TOWER_UTILITY_DEBUG"] != nil {
        FileHandle.standardError.write(String(format: "utility: the Total Enemies row stood at %.3f of the height, cut by the list's top, and the list was dragged %.3f down\n", stands, down).data(using: .utf8)!)
    }
    return true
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

/// The driver's visit to Utility during a wave is over: how long it was away from Total
/// Enemies, and whether the wave had turned by the time it was back.
func utilityVisited(tier: Int, wave: Int, seconds: Double, overran: Bool) {
    utilityState.visitsByWave["\(tier)|\(wave)"] = (seconds, overran)
}

/// What a wave's row says of Utility: the counts, when and how they were read, what was doubted,
/// how the two skip counts stand beside the Wave Info modal's, and what the visit cost.
func utilityFields(for reading: Reading, capturedAt: String) -> [String: Any] {
    let state = utilityState
    guard let tier = reading.tier, let wave = reading.panelWave, !(state.byWave.isEmpty && state.visitsByWave.isEmpty) else { return [:] }
    let key = "\(tier)|\(wave)"
    var fields: [String: Any] = [:]
    if let visit = state.visitsByWave.removeValue(forKey: key) {
        fields["utilityVisitSeconds"] = (visit.seconds * 100).rounded() / 100
        // The wave turned while the list was away from Total Enemies: this row's count is the
        // last look before the visit, not the last before the wave ended.
        if visit.overran { fields["utilityOverran"] = true }
    }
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
    if state.visitsByWave.count > 64 { state.visitsByWave = [:] }
    return fields
}

// MARK: - The visit

/// The rules of a visit, apart from the game.
enum UtilityPlan {
    /// From the Total Enemies row up to Utility's first row, in rows: 39 rows and four headings,
    /// a heading taking 1.8 rows more than a row, which is 46.2; and what a visit's quick drags
    /// fall short by (on the live run of 2026-12-03 the first visit, dragging 46.2 rows, landed
    /// 2.8 short). The first guess; each visit corrects it.
    static let gapInRows = 47.6
    /// Where Utility's first row is put: so many rows under the top of the list. (At two rows
    /// a landing two rows short, which happens, hides the first row.)
    static let targetRows = 3.0
    /// The seconds of a wave kept clear of the visit, for the looks at Total Enemies that close it
    /// (one every half second).
    static let margin = 1.2

    /// How many drags cover a distance when one covers `longest` at the most.
    static func drags(_ distance: Double, longest: Double) -> Int {
        guard distance > 0, longest > 0 else { return 0 }
        return max(1, Int((distance / longest - 1e-9).rounded(.up)))
    }

    /// Whether a wave `age` seconds old leaves time for a visit of `roundTrip` seconds and the
    /// closing looks after it, going by how long the last wave was (seven seconds at x5, when
    /// that is not known: the wiki's 26 seconds of wave and 9 of cooldown).
    static func worthLeaving(age: Double, lastWave: Double?, roundTrip: Double, speed: Double) -> Bool {
        let expected = lastWave ?? StallWatch.waveSeconds / max(speed, 0.25)
        return age + roundTrip + margin <= expected
    }
}

/// How a visit's drags are timed: quicker than the careful drag the set-up scrolls with, and
/// still held before the lift so that the list does not fling. TOWER_UTILITY_DRAG gives other
/// figures for a run ("steps,secondsAStep,hold,settle"), for finding what the game will take.
///
/// Four more figures time the drags on the way there apart from those on the way back (without
/// them the way there has the same steps and settle, and a hold of 0.2 seconds at the most). A
/// ninth is the wait between two drags one after the other, and a tenth, 0, makes each way as
/// many drags as fit inside the list instead of one carried past its edge.
///
/// One drag each way: the list follows the pointer past its own edge and past the window's, so
/// the whole distance (1.2 to 1.3 of the window's height) is one press, one hold and one lift.
/// On the live runs of 2026-12-04 two drags each way took 3.6 seconds a visit and one took 1.7,
/// landing within half a row either way over 45 visits, every one read completely. Quicker than
/// that did not hold: with twelve steps of 0.012 seconds and a hold of 0.2 on the way back, and
/// ten steps and 0.1 on the way there (1.1 seconds a visit), the list coasted after the lift
/// and came to rest one to six rows off, wave after wave.
///
/// The way back is held half a second before the lift. The list keeps a smoothed speed while it
/// is dragged, which falls away by about e^(-10t) while the pointer is still, and what is left at
/// the lift it coasts on: a drag of 1.25 heights in a quarter of a second, held 0.3 seconds, left
/// about a twentieth of its speed, some two rows of coast, which the picture taken on the way
/// back (0.15 seconds after the lift) did not see, and every so often it cut Total Enemies in two
/// (2026-12-04). Held 0.5 seconds, under a hundredth is left: a third of a row.
struct UtilityDrag: Sendable {
    struct Timing: Sendable, Equatable {
        var steps: Int, step: Double, hold: Double, settle: Double
    }
    var back: Timing
    var there: Timing
    /// Between two drags the list is left longer than after the last (see `visitUtility`).
    var between: Double
    var oneDrag: Bool

    // On the live runs of 2026-12-03: ten even steps of 0.02 seconds landed within a row or so;
    // twenty-four of 0.008 left the list coasting after the lift, and it came to rest two rows
    // from where the look that followed had seen it. So the steps slow towards the end (`drag`'s
    // `slowing`) and the hold is a little longer.
    static let usual = UtilityDrag(back: Timing(steps: 16, step: 0.015, hold: 0.5, settle: 0.15),
                                   there: Timing(steps: 16, step: 0.015, hold: 0.2, settle: 0.15), between: 0.3, oneDrag: true)

    /// What "steps,secondsAStep,hold,settle[,the same four for the way there[,between[,oneDrag]]]" asks for.
    init(_ text: String?) {
        self = UtilityDrag.usual
        let given = (text ?? "").split(separator: ",").compactMap { Double($0) }
        guard given.count >= 4, given.allSatisfy({ $0 >= 0 && $0 < 100 }) else { return }
        func timing(_ four: ArraySlice<Double>) -> Timing? {
            let four = Array(four)
            return four[0] >= 2 ? Timing(steps: Int(four[0]), step: four[1], hold: four[2], settle: four[3]) : nil
        }
        guard let back = timing(given[0..<4]) else { return }
        self.back = back
        there = Timing(steps: back.steps, step: back.step, hold: min(0.2, back.hold), settle: back.settle)
        between = max(0.3, back.settle)
        if given.count >= 8, let there = timing(given[4..<8]) { self.there = there }
        if given.count >= 9 { between = given[8] }
        if given.count >= 10 { oneDrag = given[9] != 0 }
    }

    init(back: Timing, there: Timing, between: Double, oneDrag: Bool) {
        (self.back, self.there, self.between, self.oneDrag) = (back, there, between, oneDrag)
    }
}

let utilityDrag = UtilityDrag(environment["TOWER_UTILITY_DRAG"])

/// Whether the driver, on STATS with the wave's WAVE INFO in hand, should visit Utility now.
func utilityVisitDue(now: Date = Date()) -> Bool {
    let state = utilityState
    guard options.utilityEvery > 0, !state.off else { return false }
    // How long the last wave was: the age the last trip had reached when this one began.
    let age = driver.tripSeconds(at: now)
    if state.watchedTrip != currentTrip {
        if state.watchedTrip == currentTrip - 1 {
            state.lastWaveSeconds = state.watchedAge + options.interval
        } else if let last = driver.lastTripSeconds {
            // The last wave went by unwatched here (waves of a second and a half, in a
            // tournament's Intro Sprint): the driver timed it. Without this no wave was ever
            // timed, and no visit made or declined, in the tournaments of 2026-12-05.
            state.lastWaveSeconds = last
        }
        state.watchedTrip = currentTrip
        state.watchedTrips += 1
    }
    state.watchedAge = age
    // Waiting for Second Wind to tap Demon Mode (--demon-on-second-wind): the visit, which reads
    // the Counts rows, is made every second wave however short the waves are, so a Second Wind
    // is seen a wave or two after it. The wave it leaves in may go without its Total Enemies.
    let forCounts = countsVisitDue(since: state.lastVisitTrip, demonOnSecondWind: options.demonOnSecondWind, demon: driver.demon)
    guard state.visitedTrip != currentTrip, state.declinedTrip != currentTrip, driver.tableTaken, recogniser.failingSince == nil,
          forCounts || currentTrip - state.lastVisitTrip >= max(state.every, options.utilityEvery),
          state.searchedAt.map({ state.failedSearches == 0 || now.timeIntervalSince($0) >= 300 }) ?? true else { return false }
    // The wave the set-up paused in is long by the set-up, and the one the game carries on in
    // is only part of a wave: no visit until a whole wave has been timed after those. (The live
    // runs of 2026-12-03 left on that part wave, which had under four seconds to go.)
    guard state.lastWaveSeconds != nil, state.watchedTrips >= 3 else { return false }
    guard forCounts || UtilityPlan.worthLeaving(age: age, lastWave: state.lastWaveSeconds, roundTrip: state.expectedTrip, speed: options.gameSpeed) else {
        // A wave too short, or already too old: it will not be younger at the next look.
        state.declinedTrip = currentTrip
        state.declined += 1
        return false
    }
    // Where Total Enemies stands must be known, and known lately: the lane says after each reading.
    return utilityState.home.withLock { $0 }.map { now.timeIntervalSince($0.at) < 3 } ?? false
}

/// Whether the Utility visit is due for its Counts rows, whatever the wave's length: Demon Mode
/// is to be tapped when Second Wind fires, it is waiting for one, and the last visit was two waves
/// (trips) ago or more.
func countsVisitDue(since lastVisitTrip: Int, demonOnSecondWind: Bool, demon: DemonWatch, trip: Int = currentTrip) -> Bool {
    demonOnSecondWind && demon.waitingForSecondWind && trip - lastVisitTrip >= 2
}

/// TOWER_UTILITY_DEBUG=1 says how each visit went, for tuning the drags.
func utilityDebug(_ text: @autoclosure () -> String) {
    guard environment["TOWER_UTILITY_DEBUG"] != nil else { return }
    FileHandle.standardError.write(("utility: " + text() + "\n").data(using: .utf8)!)
}

extension UtilityPlan {
    /// How many readings of the list at rest that say nothing of where the row is make a return
    /// lost. Time away from STATS does not count against a return: on the live run of
    /// 2026-12-04 a floating gem was looked for straight after one, the modal closed for four
    /// seconds, and a limit of two seconds sent the driver searching for a list in its place.
    static let blindReadings = 2
    /// The seconds after which a return with no reading of the list at rest at all is lost.
    static let restWait = 10.0

    /// What is known of a visit's return.
    enum ReturnVerdict: Equatable {
        /// No reading of the list at rest since the way back, yet.
        case wait
        /// Where the Total Enemies row came to rest: `off` from its place (down is positive), and
        /// whether that is far enough off to drag it back.
        case rested(off: Double, correct: Bool)
        /// The list has been dragged again since: nothing will say where the return left it.
        case moved
        /// No reading of the list at rest in time: the section is to be found again.
        case lost
    }

    /// The return, from the lane's readings of the list at rest (`rest`), where the row was meant
    /// to come back to (`homeY`, rows `pitch` apart), the drags made by the end of the way back
    /// (`moves`) and since (`movesNow`), and the seconds since the return.
    ///
    /// A row more than a row off is dragged back (within three tenths of the height: one further
    /// is not where any drag back could leave it). A row the list's top cuts in two is always
    /// that far: the row is kept two and a half rows under the top.
    static func returnVerdict(rest: ListRest?, homeY: Double, pitch: Double, moves: Int, movesNow: Int, waited: Double) -> ReturnVerdict {
        if movesNow != moves { return .moved }
        if let rest = rest, rest.moves == moves {
            if let y = rest.y {
                let off = y - homeY
                return .rested(off: off, correct: abs(off) > pitch && abs(off) < 0.3)
            }
            if rest.blind >= blindReadings { return .lost }
        }
        return waited >= restWait ? .lost : .wait
    }
}

/// Whether the last visit's return has gone unconfirmed, and the section had to be found again.
///
/// The return is judged where the list came to rest: by the first reading of a screenshot taken
/// half a second or more after the way back let go of it (`listSettled`), complete or not. The
/// picture taken on the way back does not count: the list can still be coasting then. On the
/// live runs of 2026-12-04 it was, every so often: that picture confirmed the return, and the
/// list went on two rows and cut Total Enemies in two. What the drags back fall short or go past
/// by is learned from where it rests, and a row or more off is put right by one careful drag.
/// After two readings of the list at rest that say nothing of where the row is (or ten seconds
/// with none at all) the section is found the slow way, which is one recognised look when it is
/// in view after all.
func utilityReturnLost(now: Date = Date()) -> Bool {
    let state = utilityState
    guard let returned = state.returnedAt, let check = state.returnCheck else { return false }
    let verdict = UtilityPlan.returnVerdict(rest: state.rest.withLock { $0 }, homeY: check.homeY, pitch: check.pitch, moves: check.moves,
                                            movesNow: listMoves.load(ordering: .relaxed), waited: now.timeIntervalSince(returned))
    if verdict == .wait { return false }
    (state.returnedAt, state.returnCheck) = (nil, nil)
    switch verdict {
    case .wait, .moved:
        return false
    case let .rested(off, correct):
        state.backBias = min(0.3, max(-0.3, state.backBias + 0.5 * off))
        let complete = state.rest.withLock { $0?.complete } ?? false
        utilityDebug("trip \(check.trip): the list came to rest \(String(format: "%+.2f", off / check.pitch)) rows from Total Enemies' place"
            + (complete ? "" : ", the reading incomplete") + (correct ? ", and was dragged back" : ""))
        if correct, !stopRequested, let window = findWindow(owner: options.app) {
            state.corrected += 1
            clickWindow = window
            let x = window.bounds.midX
            drag(from: CGPoint(x: x, y: window.bounds.minY + window.bounds.height * 0.6),
                 to: CGPoint(x: x, y: window.bounds.minY + window.bounds.height * (0.6 - off)), settle: 0.3)
        }
        return false
    case .lost:
        state.lostReturns += 1
        state.homeY = nil
        utilityDebug("trip \(check.trip): nothing said where the list came to rest; Total Enemies is searched for")
        if showStats() != nil {
            statsLost.store(false, ordering: .relaxed)
            statsSearchFailedAt = nil
        } else {
            statsSearchFailedAt = Date()
        }
        return true
    }
}

/// One visit: up to Utility, a screenshot for the lane, and back to Total Enemies, checked.
func visitUtility() {
    let clock = TimedScope("Utility visit"); defer { clock.end() }
    let state = utilityState
    let began = Date(), trip = currentTrip, key = lastPanelKey
    func debug(_ text: @autoclosure () -> String) { utilityDebug(text()) }
    // (A visit that cannot be made is not asked for again this wave: the loop has other work.)
    guard let place = titlePlace, let window = findWindow(owner: options.app), let home = state.home.withLock({ $0 }) else {
        state.declinedTrip = trip
        return
    }
    state.visitedTrip = trip
    state.lastVisitTrip = trip
    // What the lane made of the last visit's screenshot corrects this one.
    if let pending = state.pending, let answer = state.feedback.withLock({ $0 }), answer.trip == pending.trip {
        state.pending = nil
        if let landed = answer.firstRowY, answer.found >= 2, let gap = state.gap {
            // Lower than meant is too far.
            state.gap = gap + 0.5 * (pending.target - landed)
            debug("the visit of trip \(pending.trip) landed \(String(format: "%+.2f", (landed - pending.target) / home.pitch)) rows from its place (\(answer.found) labels found)")
            state.misses = 0
        } else {
            state.misses += 1
        }
    }
    if state.misses >= 2 {
        searchForUtility()
        return
    }
    // The survival leg's last picture corrects this one's drag (Survival.swift).
    let legState = survivalState
    if let pending = legState.pending, let answer = legState.feedback.withLock({ $0 }), answer.trip == pending.trip {
        legState.pending = nil
        if let landed = answer.headingY, answer.found >= 3, let gap = legState.gap {
            legState.gap = gap + 0.5 * (pending.target - landed)
            debug("the survival picture of trip \(pending.trip) landed \(String(format: "%+.2f", (landed - pending.target) / home.pitch)) rows from its place (\(answer.found) rows found)")
        }
        legState.emptyRunning = answer.found == 0 ? legState.emptyRunning + 1 : 0
        if legState.emptyRunning >= 5, !legState.off {
            legState.off = true
            recordEvent("survivalOff", ["why": "five survival pictures running showed none of the sections"])
            print(timePrefix(stamp()) + warning("five survival pictures running showed none of Damage Taken, Health Regenerated or Damage Blocked: the survival rows are not read again this run."))
        }
    }
    let legPlan = SurvivalPlan.takes(trip: trip, lastTrip: legState.lastTrip, every: options.survivalEvery, age: driver.tripSeconds(at: began),
                                     lastWave: state.lastWaveSeconds, utilityTrip: state.expectedTrip, leg: legState.legSeconds, speed: options.gameSpeed)
    let takeLeg = !legState.off && legPlan.due && legPlan.fits
    if !legState.off, legPlan.due, !legPlan.fits, case let (tier?, wave?) = titleTierWave(key) {
        legState.skippedLegs += 1
        pipeline.writer.async { survivalSkipped(tier: tier, wave: wave, why: "the wave was too short for it") }
    }
    let titleY = Double(place.line.lowerBound + place.line.upperBound) / 2 / Double(place.height)
    // Drags stay inside the list: from just under the tabs to just above its foot.
    let top = titleY + 0.108, bottom = 0.958, listTop = titleY + 0.095
    let gap = state.gap ?? UtilityPlan.gapInRows * home.pitch
    state.gap = gap
    // Another part of the tool has put the list somewhere else (a sweep, a look for a gem).
    if state.homeY.map({ abs(home.y - $0) > 3 * home.pitch }) ?? true { state.homeY = home.y }
    let homeY = state.homeY ?? home.y
    let target = listTop + UtilityPlan.targetRows * home.pitch
    let distance = gap + target - home.y
    guard distance > 0.2, distance < 4 else {
        state.gap = nil
        return
    }
    clickWindow = window
    let x = window.bounds.midX
    func point(_ fraction: Double) -> CGPoint { CGPoint(x: x, y: window.bounds.minY + window.bounds.height * fraction) }
    func scroll(_ distance: Double, down: Bool) {
        let count = utilityDrag.oneDrag ? (distance > 0 ? 1 : 0) : UtilityPlan.drags(distance, longest: bottom - top)
        guard count > 0 else { return }
        let each = distance / Double(count)
        // Where the list comes to rest matters on the way back; on the way there a row or two is nothing.
        let timing = down ? utilityDrag.there : utilityDrag.back
        for index in 0..<count where !stopRequested {
            // Between two drags the list is left a little longer than after the last: on the live
            // run of 2026-12-03, with 0.15 seconds between them, the game's window came forward
            // twice in some two hundred drags, which no drag of a sweep has done.
            drag(from: point(down ? top : bottom), to: point(down ? top + each : bottom - each),
                 settle: index < count - 1 ? utilityDrag.between : timing.settle, steps: timing.steps, step: timing.step, hold: timing.hold, slowing: true)
        }
    }
    var laps = Laps()
    scroll(distance, down: true)
    laps.lap("Utility visit: drags there")
    var overran = false, onStats = false
    // The section's screenshot waits for the lane until the one that follows the way back has
    // gone to it: the lane reads one at a time, and the return is confirmed by its reading of
    // Total Enemies (`utilityReturnLost`, which gives it a second and a half), while nothing
    // waits on these six counts.
    var taken: UtilityJob? = nil
    var survivalTaken: SurvivalJob? = nil
    defer { if let job = taken { pipeline.read(job) } }
    defer { if let job = survivalTaken { pipeline.read(job) } }
    if !stopRequested, let shot = takeShot(), case .stats(let shown) = showing(shot.image) {
        onStats = true
        taken = UtilityJob(capturedAt: shot.capturedAt, name: "\(shot.name)-utility.png", trip: trip, title: shown, crop: statsCropBox, image: shot.image)
        state.pending = (trip, target)
        overran = shown != key
    }
    guard !stopRequested else { return }
    laps.lap("Utility visit: the picture there")
    // The survival leg: on up the list to Damage Taken, a picture, and back to Utility's view, from
    // where the way back to Total Enemies is the visit's own (Survival.swift).
    var legSeconds = 0.0
    if takeLeg, onStats, !stopRequested {
        let legBegan = Date()
        let legGap = legState.gap ?? SurvivalPlan.rowsFromUtility * home.pitch
        legState.gap = legGap
        legState.lastTrip = trip
        scroll(legGap, down: true)
        laps.lap("Utility visit: survival drags")
        if !stopRequested, let shot = takeShot(), case .stats(let shown) = showing(shot.image) {
            survivalTaken = SurvivalJob(capturedAt: shot.capturedAt, name: "\(shot.name)-survival.png", trip: trip, title: shown, crop: statsCropBox, image: shot.image)
            legState.pending = (trip, listTop + SurvivalPlan.targetRows * home.pitch)
            if shown != key { overran = true }
        }
        laps.lap("Utility visit: the survival picture")
        if !stopRequested { scroll(legGap, down: false) }
        laps.lap("Utility visit: survival drags back")
        legSeconds = Date().timeIntervalSince(legBegan)
        legState.legs += 1
        legState.secondsInAll += legSeconds
        legState.legSeconds += 0.3 * (min(legSeconds, 6) - legState.legSeconds)
    }
    guard !stopRequested else { return }
    if onStats { scroll(max(0, distance + state.backBias + (home.y - homeY)), down: false) }
    laps.lap("Utility visit: drags back")
    // Back on STATS? A picture says, by the title's glyphs: no recognised look, which took a
    // second or two of the wave. Where the Total Enemies row came to rest is the lane's to say,
    // with its first reading of the list at rest (`utilityReturnLost`): this picture is taken
    // while it may still be coasting.
    var back = false
    if onStats, !stopRequested, let shot = takeShot(), case .stats(let shown) = showing(shot.image) {
        back = true
        state.returnCheck = (homeY, home.pitch, listMoves.load(ordering: .relaxed), trip)
        debug("trip \(trip): dragged \(String(format: "%.3f", distance)) of the height, and back on STATS")
        if shown == key { sendStats(shot) } else { overran = true }
    }
    if let job = taken {
        pipeline.read(job)
        taken = nil
    }
    if let job = survivalTaken {
        pipeline.read(job)
        survivalTaken = nil
    }
    laps.lap("Utility visit: the picture back")
    if !back {
        defer { laps.lap("Utility visit: Total Enemies searched for") }
        state.lostReturns += 1
        state.homeY = nil
        if showStats() != nil {
            statsLost.store(false, ordering: .relaxed)
            statsSearchFailedAt = nil
        } else {
            statsSearchFailedAt = Date()
        }
        // The search takes seconds: the wave's closing looks are taken as lost.
        overran = true
    }
    // The lane's first reading of the list at rest says where the return left it
    // (`utilityReturnLost`). A return found the slow way has been looked at already.
    state.returnedAt = back ? Date() : nil
    let seconds = Date().timeIntervalSince(began)
    debug("trip \(trip): \(String(format: "%.2f", seconds))s" + (back ? "" : ", Total Enemies searched for") + (overran ? ", the wave turned meanwhile" : ""))
    // What the visit takes without the survival leg, which is judged apart (`SurvivalPlan.takes`).
    let utilitySeconds = max(0, seconds - legSeconds)
    state.roundTrip += 0.3 * (min(utilitySeconds, 12) - state.roundTrip)
    state.lastTrips = Array((state.lastTrips + [min(utilitySeconds, 12)]).suffix(3))
    state.secondsInAll += seconds
    let ranOver = overran
    if case let (tier?, wave?) = titleTierWave(key) { pipeline.writer.async { utilityVisited(tier: tier, wave: wave, seconds: seconds, overran: ranOver) } }
    if state.noted(overran: overran) {
        recordEvent("utilityEvery", ["every": state.every, "why": overran ? "three of the last twenty visits ran over the end of their wave" : "twenty visits running ended within their wave"])
        print(timePrefix(stamp()) + (overran ? warning("visits to the Utility section are running over the ends of waves: they are now made every \(state.every) waves.")
            : paint("Visits to the Utility section are keeping within their waves: they are now made every \(state.every == 1 ? "wave" : "\(state.every) waves").", .dim)))
    }
}

/// Two visits running showed nothing of Utility: the section is looked for with recognised
/// looks, a careful drag at a time from Total Enemies, measuring how far the list has moved by
/// its labels. Then back to Total Enemies the slow way. A search that fails is tried again five
/// minutes on; after three the visits stop for the run.
func searchForUtility() {
    let state = utilityState
    state.misses = 0
    state.pending = nil
    state.searchedAt = Date()
    let began = Date()
    var gap: Double? = nil, pitch = 0.0
    if let first = look(), statsInView(first), let row = first.statRow("Total Enemies"), let last = first.statRow("Summoned Enemies"), let title = first.title {
        let homeY = Double(1 - row.box.midY), top = Double(1 - title.box.midY) + 0.115
        pitch = (Double(1 - last.box.midY) - homeY) / Double(statNames.count - 1)
        let x = first.window.bounds.midX
        func point(_ fraction: Double) -> CGPoint { CGPoint(x: x, y: first.window.bounds.minY + first.window.bounds.height * fraction) }
        var moved = 0.0, before = first
        for _ in 0..<9 where !stopRequested {
            drag(from: point(top), to: point(top + 0.45), settle: 0.25)
            guard let seen = look(), seen.modalOpen, !seen.onWaveInfo, let shift = listShift(from: before.words, to: seen.words) else { break }
            moved += shift
            before = seen
            if let places = utilityRowsPlaced(seen.words), places.found >= 5, places.firstRowY > top - 0.02 + places.pitch,
               places.firstRowY + 5 * places.pitch < 0.95 {
                gap = homeY + moved - places.firstRowY
                break
            }
        }
    }
    guard !stopRequested else { return }
    state.homeY = nil
    if showStats() != nil {
        statsLost.store(false, ordering: .relaxed)
        statsSearchFailedAt = nil
    } else {
        statsSearchFailedAt = Date()
    }
    let seconds = (Date().timeIntervalSince(began) * 100).rounded() / 100
    if let found = gap, pitch > 0 {
        state.gap = found
        state.failedSearches = 0
        recordEvent("utilityFound", ["rowsAboveTotalEnemies": (found / pitch * 10).rounded() / 10, "seconds": seconds])
        print(timePrefix(stamp()) + paint(String(format: "The Utility section was found %.1f rows above Total Enemies.", found / pitch), .dim))
    } else {
        state.failedSearches += 1
        state.off = state.failedSearches >= 3
        recordEvent("utilityNotFound", ["seconds": seconds, "searches": state.failedSearches, "visitsStopped": state.off])
        print(timePrefix(stamp()) + warning("the Utility section could not be found on the STATS list. "
            + (state.off ? "It is not looked for again in this run: rows carry no utility counts from here." : "It is looked for again in five minutes.")))
    }
}

/// What the Utility visits came to, for the closing lines. `ran` is how long the run lasted.
func utilityAccount(ran: Double) -> [String] {
    let state = utilityState
    guard state.visits > 0 || state.readings > 0 || state.declined > 0 else { return [] }
    var text = "Utility: \(state.readings) wave\(state.readings == 1 ? "" : "s") read, \(state.completeReadings) completely, in \(utilityCsvPath)."
    if state.visits > 0 {
        text += String(format: " A visit took %.1fs on average (%.0f%% of the run away from Total Enemies).", state.secondsInAll / Double(state.visits),
                       ran > 0 ? 100 * state.secondsInAll / ran : 0)
    }
    var lines = [text]
    var notes: [String] = []
    if state.overruns > 0 { notes.append("\(state.overruns) visit\(state.overruns == 1 ? "" : "s") ran over the end of the wave (utilityOverran)") }
    if state.declined > 0 { notes.append("\(state.declined) wave\(state.declined == 1 ? " was" : "s were") too short to leave") }
    if state.lostReturns > 0 { notes.append("Total Enemies had to be searched for after \(state.lostReturns)") }
    if state.corrected + state.nudged > 0 { notes.append("the list was dragged back onto Total Enemies after \(state.corrected + state.nudged)") }
    if state.every > 1 { notes.append("visits ended at every \(state.every) waves") }
    if state.differed > 0 { notes.append("the skipped levels differed from the Wave Info modal's in \(state.differed) row\(state.differed == 1 ? "" : "s") (utilitySkipsDiffer)") }
    if !notes.isEmpty { lines.append("  " + notes.joined(separator: "; ") + ".") }
    return lines
}
