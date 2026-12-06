// The STATS tab's survival rows, read with every wave: what the tower took and what kept it up.
//
// Damage Taken (Tower, Wall), Bonus Health Gained (From Death Wave), Health Regenerated
// (Lifesteal, Tower Health Regen, Wall Health Regen, Recovery Packages) and Damage Blocked (seven
// layers) are running totals for the battle. The sweeps give them every ten waves; TheTowerSDK's
// survival model fits its hits to totals, and a wave's worth pins it far better than ten.
//
// The four sections stand just above Utility in the list: 21.2 rows' height with their headings,
// against the 25.6 one screenshot of the list shows. With Utility and Counts they are 39.8, so the
// Utility visit takes a second picture: from Utility's view it drags on about 21.6 rows up the list
// to put Damage Taken's heading two rows under the list's top, takes the picture, and drags back
// to Utility's view, from where the visit's own way back to Total Enemies is unchanged. About a
// second and a half more, on a visit of 1.9. The leg is left out of a wave too short for it
// (`survivalSkipped` on the row), before the visit itself is.

import CoreGraphics
import Foundation
import Synchronization

/// The sections read, in the list's order.
let survivalSections = ["Damage Taken", "Bonus Health Gained", "Health Regenerated", "Damage Blocked"]

/// Every row of the four, keyed "Section/Row" as `statsMore` is.
let survivalKeys: [String] = survivalSections.flatMap { section in StatsNames.rows(of: section).map { "\(section)/\($0)" } }

/// A figure as these rows write it: a count ("0"), a total ("48.60B"), or Bonus Health's "0.00".
func survivalFigure(_ text: String?) -> String? {
    guard let text = text else { return nil }
    let compact = FigureFormat.compact(text)
    guard let format = FigureFormat.of(compact), format == .count || format == .short || format == .decimal else { return nil }
    return compact
}

/// What the four sections showed, each figure as written.
struct SurvivalReading: Sendable {
    var tier: Int? = nil
    var wave: Int? = nil
    /// "Damage Taken/Tower": "48.60B".
    var texts: [String: String] = [:]
    var voteRows: [String] = []
    var suspect: [String] = []
    /// Rows the recogniser found, and where Damage Taken's heading stands (a fraction of the
    /// screenshot's height from the top): what the next visit steers by.
    var found = 0
    var headingY: Double? = nil
    var unread = false

    var complete: Bool { wave != nil && suspect.isEmpty && survivalKeys.allSatisfy { texts[$0] != nil } }
    var reader: String { voteRows.isEmpty ? "glyph" : "vote" }
}

/// The four sections' rows among a look's words, each with its label: the recogniser's word, or
/// where the row must be when the look is placed on the list (`StatsListMap.place`) and its label
/// was missed. A row is named within its section: Recovery Packages, Flame Bot and Chrono Field
/// are rows of other sections too.
func survivalRowsPlaced(_ words: [Word]) -> (rows: [(key: String, row: StatsRow, label: Word)], found: Int, headingY: Double?) {
    let lines = statsLinesPlaced(words)
    var placed: [String: (row: StatsRow, label: Word)] = [:]
    // Rows above the first heading the catalog knows are the end of the section before it: a leg
    // a row or two short leaves Damage Taken's heading above the list's top, and its rows in view.
    let firstKnown = lines.headings.first { StatsNames.section($0.text) != nil }
    let above = firstKnown.flatMap { StatsNames.section($0.text) }.flatMap(StatsNames.before)
    for (row, label) in lines.rows {
        let isAbove = firstKnown.map { label.box.midY > $0.word.box.midY } ?? false
        let known = row.section.flatMap { StatsNames.section($0) }
        guard let section = isAbove ? above : known, survivalSections.contains(section),
              let name = StatsNames.row(row.label, in: section) else { continue }
        let key = "\(section)/\(name)"
        if placed[key] == nil { placed[key] = (StatsRow(section: section, label: name, value: row.value), label) }
    }
    let place = StatsListMap.place(words)
    var headingY = lines.headings.first { StatsNames.section($0.text) == "Damage Taken" }.map { 1 - Double($0.word.box.midY) }
    if headingY == nil { headingY = place?.y(of: StatsListMap.Item(section: "Damage Taken", row: nil)) }
    let tall = placed.values.map { Double($0.label.box.height) }.sorted().dropFirst(placed.count / 2).first ?? 0.016
    var rows: [(key: String, row: StatsRow, label: Word)] = []
    for key in survivalKeys {
        if let held = placed[key] { rows.append((key, held.row, held.label)); continue }
        let parts = statsKeyParts(key)
        guard let place = place, let y = place.y(of: StatsListMap.Item(section: parts.section, row: parts.label)), y > 0.2, y < 0.955 else { continue }
        rows.append((key, StatsRow(section: parts.section, label: parts.label, value: nil),
                     Word(text: parts.label, box: CGRect(x: 0.19, y: 1 - y - tall / 2, width: 0.2, height: tall))))
    }
    return (rows, placed.count, headingY)
}

/// The four sections in a screenshot of the STATS tab, read as Utility is (`settleRowFigure`).
func readSurvival(_ image: CGImage, title given: String? = nil) -> SurvivalReading {
    var reading = SurvivalReading()
    if case let (tier?, wave?) = titleTierWave(given) { (reading.tier, reading.wave) = (tier, wave) }
    let pixels = Pixels(image)
    if matcherAvailable { _ = glyphTemplates() }
    let shot = Shot(image)
    var anyWords = false
    for preparation in preparations.prefix(2) {
        // The list only: its cells, when asked again, are read from the whole picture (`shot`).
        let words = recogniseParts(shot, as: preparation, regions: [statsReadRegion])
        if words.isEmpty {
            if recogniser.failure != nil { break }
            continue
        }
        anyWords = true
        let places = survivalRowsPlaced(words)
        guard !places.rows.isEmpty else { continue }
        (reading.found, reading.headingY) = (places.found, places.headingY)
        (reading.texts, reading.voteRows, reading.suspect) = ([:], [], [])
        let rows = readRows(places.rows.map { ($0.row, $0.label) }, shot: shot, pixels: pixels, witness: true, cells: true)
        for (read, placed) in zip(rows, places.rows) {
            switch settleRowFigure(read, label: placed.label, shot: shot, accept: survivalFigure) {
            case .glyph(let figure): reading.texts[placed.key] = figure
            case .vote(let figure): reading.texts[placed.key] = figure; reading.voteRows.append(placed.key)
            case .zero: reading.texts[placed.key] = "0"; reading.voteRows.append(placed.key)
            case .unread(let witnesses):
                reading.suspect.append("\(placed.key): not read" + (witnesses.isEmpty ? "" : " (the recogniser gave \(witnesses.joined(separator: ", ")))"))
            }
        }
        for key in survivalKeys where !places.rows.contains(where: { $0.key == key }) { reading.suspect.append("\(key): not in view") }
        if places.rows.count == survivalKeys.count { return reading }
    }
    reading.unread = !anyWords
    if reading.texts.isEmpty, reading.suspect.isEmpty { reading.suspect.append(anyWords ? "the survival sections were not in view" : "text recognition gave nothing") }
    return reading
}

// MARK: - The checks

/// Holds each total to the last one accepted, as `UtilityWatch` does Utility's: a running total
/// never falls within a battle. One below is left out and named; three running below, the earlier
/// was the misread.
struct SurvivalWatch: Sendable {
    private(set) var last: [String: String] = [:]
    private(set) var tier: Int? = nil
    private(set) var wave: Int? = nil
    private var doubts: [String: (value: Double, times: Int)] = [:]

    mutating func check(_ reading: inout SurvivalReading) {
        if let now = reading.wave, let before = wave, now < before || reading.tier != tier { self = SurvivalWatch() }
        if reading.wave != nil { (tier, wave) = (reading.tier, reading.wave) }
        for key in survivalKeys {
            guard let text = reading.texts[key], let value = panelAmount(text) else { continue }
            guard let held = last[key], let before = panelAmount(held), value < before - lastDigit(of: text) - lastDigit(of: held) else {
                last[key] = text
                doubts[key] = nil
                continue
            }
            let times = (doubts[key].map { value >= $0.value ? $0.times : 0 } ?? 0) + 1
            if times >= 3 {
                reading.suspect.append("\(key): \(text) taken after three readings below \(held), which is taken as misread")
                last[key] = text
                doubts[key] = nil
            } else {
                doubts[key] = (value, times)
                reading.texts[key] = nil
                reading.voteRows.removeAll { $0 == key }
                reading.suspect.append("\(key): \(text) after \(held)")
            }
        }
    }
}

// MARK: - What is written

var survivalCsvPath: String { "\(outDir)/survival.csv" }
let survivalCsvHeader = (["capturedAt", "file", "tier", "wave", "complete"]
    + survivalKeys.map { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "/", with: ".").replacingOccurrences(of: "%", with: "Percent") }
    + ["reader", "suspect"]).joined(separator: ",")
func survivalCsvLine(_ reading: SurvivalReading, capturedAt: String, file: String) -> String {
    ([capturedAt, file, reading.tier.map(String.init) ?? "", reading.wave.map(String.init) ?? "", reading.complete ? "yes" : "no"]
        + survivalKeys.map { reading.texts[$0] ?? "" } + [reading.texts.isEmpty ? "" : reading.reader, reading.suspect.joined(separator: "; ")]).map(csvField).joined(separator: ",")
}

/// What the lane made of a visit's survival picture, for the driver to steer the next leg by.
struct SurvivalFeedback: Sendable {
    var trip: Int
    var headingY: Double?
    var found: Int
}

/// Everything the survival leg keeps. As `UtilityState`, each part belongs to one thread.
final class SurvivalState: @unchecked Sendable {
    // From the STATS lane to the driver.
    let feedback = Mutex<SurvivalFeedback?>(nil)
    // The STATS lane's.
    var watch = SurvivalWatch()
    // The writer's.
    var byWave: [String: (reading: SurvivalReading, at: String, taken: Date?)] = [:]
    var skipped: [String: String] = [:]
    var readings = 0, completeReadings = 0, keptIncomplete = 0
    // The driver's.
    /// From Utility's view up to the survival view, as a fraction of the height: what the leg drags.
    var gap: Double? = nil
    var pending: (trip: Int, target: Double)? = nil
    var lastTrip = -1_000
    /// A leg's seconds, as the last ones went.
    var legSeconds = 1.6
    var legs = 0, skippedLegs = 0, emptyRunning = 0, secondsInAll = 0.0
    var off = false

    func reset() {
        feedback.withLock { $0 = nil }
        watch = SurvivalWatch()
        (byWave, skipped) = ([:], [:])
        (readings, completeReadings, keptIncomplete) = (0, 0, 0)
        (gap, pending, lastTrip, legSeconds) = (nil, nil, -1_000, 1.6)
        (legs, skippedLegs, emptyRunning, secondsInAll, off) = (0, 0, 0, 0, false)
    }
}
let survivalState = SurvivalState()

/// From Utility's first row (where a visit puts it, `UtilityPlan.targetRows` under the list's top)
/// to Damage Taken's heading two rows under the top: 22.6 rows up the list, less the one row between.
enum SurvivalPlan {
    static let targetRows = 2.0
    static var rowsFromUtility: Double {
        let up = -(StatsListMap.rows(from: .init(section: "Utility", row: "Recovery Packages"), to: .init(section: "Damage Taken", row: nil)) ?? -22.6)
        return up - (UtilityPlan.targetRows - targetRows)
    }

    /// Whether this wave's visit takes the survival leg: due by `every` waves (trips), and the wave
    /// leaves time for the visit with the leg and the closing looks after it.
    static func takes(trip: Int, lastTrip: Int, every: Int, age: Double, lastWave: Double?, utilityTrip: Double, leg: Double, speed: Double) -> (due: Bool, fits: Bool) {
        let due = every > 0 && trip - lastTrip >= every
        return (due, UtilityPlan.worthLeaving(age: age, lastWave: lastWave, roundTrip: utilityTrip + leg, speed: speed))
    }
}

/// A screenshot of the STATS tab scrolled to the survival sections, for the STATS lane.
struct SurvivalJob: Sendable {
    var capturedAt: String
    var name: String
    var trip: Int
    var title: String?
    var crop: CGRect?
    var image: CGImage
}

extension ReadPipeline {
    /// Read on the lane the Total Enemies screenshots are, after the visit's Utility picture.
    func read(_ job: SurvivalJob) {
        statsLane.async {
            var reading = timed("readSurvival") { readSurvival(job.image, title: job.title) }
            survivalState.feedback.withLock { $0 = SurvivalFeedback(trip: job.trip, headingY: reading.headingY, found: reading.found) }
            survivalState.watch.check(&reading)
            let read = reading
            self.writer.async { survivalRead(read, name: job.name, crop: job.crop, image: job.image) }
        }
    }
}

/// A wave's survival reading has arrived: a line of survival.csv, and it waits for the wave's row.
func survivalRead(_ reading: SurvivalReading, name: String, crop: CGRect? = nil, image: CGImage? = nil) {
    let state = survivalState
    let at = name.hasSuffix("-survival.png") ? String(name.dropLast("-survival.png".count)) : (name as NSString).deletingPathExtension
    state.readings += 1
    if reading.complete { state.completeReadings += 1 }
    var kept = false
    if let image = image, options.keepAll || (!reading.complete && state.keptIncomplete < 200) {
        if !reading.complete { state.keptIncomplete += 1 }
        kept = writePNG(options.cropKept ? crop.flatMap { cropped(image, to: $0) } ?? image : image, to: "\(outDir)/\(name)")
    }
    if !FileManager.default.fileExists(atPath: survivalCsvPath) { append(survivalCsvHeader, to: survivalCsvPath) }
    append(survivalCsvLine(reading, capturedAt: at, file: kept ? name : ""), to: survivalCsvPath)
    guard let tier = reading.tier, let wave = reading.wave else { return }
    state.byWave["\(tier)|\(wave)"] = (reading, at, shotDate(name))
}

/// The leg was due on this wave and left out: why, for the wave's row.
func survivalSkipped(tier: Int, wave: Int, why: String) {
    survivalState.skipped["\(tier)|\(wave)"] = why
}

/// What a wave's row says of the survival sections.
func survivalFields(for reading: Reading, capturedAt: String) -> [String: Any] {
    let state = survivalState
    guard let tier = reading.tier, let wave = reading.panelWave, !(state.byWave.isEmpty && state.skipped.isEmpty) else { return [:] }
    let key = "\(tier)|\(wave)"
    var fields: [String: Any] = [:]
    if let why = state.skipped.removeValue(forKey: key) { fields["survivalSkipped"] = why }
    let rowAt = stampDate(capturedAt)
    if let held = state.byWave.removeValue(forKey: key),
       rowAt == nil || held.taken == nil || abs(held.taken!.timeIntervalSince(rowAt!)) < 120 {
        if !held.reading.texts.isEmpty {
            fields["survival"] = held.reading.texts
            fields["survivalReader"] = held.reading.reader
        }
        fields["survivalCapturedAt"] = held.at
        fields["survivalComplete"] = held.reading.complete
        if !held.reading.suspect.isEmpty { fields["survivalSuspect"] = held.reading.suspect }
    }
    if state.byWave.count > 8 { state.byWave = state.byWave.filter { entry in entry.value.taken.map { Date().timeIntervalSince($0) < 600 } ?? false } }
    if state.skipped.count > 64 { state.skipped = [:] }
    return fields
}

/// The closing line: how many waves had their survival rows, and what the leg cost.
func survivalAccount() -> String? {
    let state = survivalState
    guard options.stats, options.survivalEvery > 0, state.legs + state.skippedLegs > 0 else { return nil }
    return "Survival rows (Damage Taken, Bonus Health Gained, Health Regenerated, Damage Blocked): read on \(state.readings) waves, \(state.completeReadings) complete, in \(survivalCsvPath)."
        + (state.legs > 0 ? String(format: " The leg took %.2fs a visit.", state.secondsInAll / Double(state.legs)) : "")
        + (state.skippedLegs > 0 ? " Left out of \(state.skippedLegs) wave\(state.skippedLegs == 1 ? "" : "s") too short for it." : "")
        + (state.off ? " " + warning("The leg was given up (see the log).") : "")
}
