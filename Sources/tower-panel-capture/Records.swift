// What is written: the CSV and JSONL lines, and which reading of a wave is the one recorded.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

// MARK: - Output

func csvField(_ value: String) -> String {
    value.contains(",") || value.contains("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
}

let csvHeader = (["capturedAt", "file", "tier", "panelWave", "headerWave", "stale", "complete"]
    + enemyNames.map { "\($0.lowercased())Chance" }
    + ["basicHealth", "basicAttack", "rangedAttack", "basicSpeed", "basicMass", "activeEnemies", "spawnRate", "attackSkips", "healthSkips"])
    .joined(separator: ",")

func csvLine(_ reading: Reading, capturedAt: String, file: String) -> String {
    func text(_ value: Int?) -> String { value.map(String.init) ?? "" }
    func cell(_ name: String, _ index: Int) -> String {
        guard let values = reading.enemies[name], values.count > index else { return "" }
        return values[index]
    }
    let fields = [capturedAt, file, text(reading.tier), text(reading.panelWave), text(reading.headerWave),
                  reading.stale ? "yes" : "no", reading.complete ? "yes" : "no"]
        + enemyNames.map { cell($0, 0) }
        + [cell("Basic", 1), cell("Basic", 2), cell("Ranged", 2), cell("Basic", 3), cell("Basic", 4),
           text(reading.activeEnemies), text(reading.spawnRate), text(reading.attackSkips), text(reading.healthSkips)]
    return fields.map(csvField).joined(separator: ",")
}

func jsonLine(_ reading: Reading, capturedAt: String, file: String) -> String {
    var enemies: [String: [String: String]] = [:]
    for (name, values) in reading.enemies {
        var row: [String: String] = [:]
        for (index, value) in values.enumerated() where index < columnNames.count { row[columnNames[index]] = value }
        enemies[name] = row
    }
    var object: [String: Any] = ["capturedAt": capturedAt, "file": file, "stale": reading.stale, "complete": reading.complete, "enemies": enemies,
                                 "rowsFoundByPosition": reading.rowsFoundByPosition, "rowsReadAgain": reading.rowsReadAgain,
                                 "unsettled": reading.unsettled, "reader": reading.reader]
    if let stats = statsToWrite, stats.wave == reading.panelWave, stats.tier == reading.tier {
        object["stats"] = stats.texts
    }
    object["tier"] = reading.tier
    object["panelWave"] = reading.panelWave
    object["headerWave"] = reading.headerWave
    object["activeEnemies"] = reading.activeEnemies
    object["spawnRate"] = reading.spawnRate
    object["attackSkips"] = reading.attackSkips
    object["healthSkips"] = reading.healthSkips
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

func append(_ line: String, to path: String) {
    let data = (line + "\n").data(using: .utf8)!
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(data)
        handle.closeFile()
    } else {
        FileManager.default.createFile(atPath: path, contents: data)
    }
}

func describe(_ reading: Reading) -> String {
    guard reading.panelOpen else { return warning("Wave Info panel not found in the capture") }
    func chance(_ name: String) -> String { reading.enemies[name]?.first ?? "?" }
    // A zero chance is dimmed so the rows that matter stand out.
    func value(_ text: String, width: Int = 0) -> String {
        let padded = padLeft(text, width)
        return text == "0%" ? paint(padded, .dim) : padded
    }
    let separator = paint(" │ ", .dim)
    let ordinary = [("Basic", "Basic"), ("Fast", "Fast"), ("Tank", "Tank"), ("Ranged", "Ranged"), ("Prot", "Protector")]
        .map { paint($0.0, .dim) + " " + value(chance($0.1), width: 4) }.joined(separator: "  ")
    // The elite and fleet chances are part of what counts as a change, so they are shown too. The
    // three in each group are normally equal and are then shown once.
    func group(_ label: String, _ names: [String]) -> String {
        let chances = names.map(chance)
        let shown = Set(chances).count == 1 ? value(chances[0], width: 5) : chances.map { value($0) }.joined(separator: " / ")
        return paint(label, .dim) + " " + shown
    }
    let speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    var line = paint("T\(reading.tier!)", .bold, .cyan) + " " + paint("W" + padLeft(String(reading.panelWave!), 5), .bold)
    line += separator + ordinary
    line += separator + group("elites", ["Vampire", "Scatter", "Ray"])
    line += separator + group("fleets", ["Saboteur", "Commander", "Overcharge"])
    line += separator + paint("speed", .dim) + " " + padLeft(speed, 5)
    line += separator + paint("rate", .dim) + " " + padLeft(reading.spawnRate.map(String.init) ?? "?", 2)
    // Which reader gave this reading. Under --reader auto, "vote" marks one the matcher passed on.
    line += separator + (reading.reader == "match" ? paint("glyph", .dim) : paint("vote ", readerKind == "auto" ? .yellow : .dim))
    if !reading.complete { line += "  " + paint("✗ incomplete read", .bold, .red) }
    if reading.stale { line += "  " + paint("⚠ panel is stale: header shows \(reading.headerWave!)", .magenta) }
    return line
}

var lastSignature: String? = nil
var previousUnkept: String? = nil // the last screenshot, if nothing has made it worth keeping yet
var count = 0
var missing = 0

/// What a reading is compared on, by name: every chance but the Boss's, and the spawn rate.
func watchedValues(_ reading: Reading) -> [(name: String, value: String)] {
    enemyNames.filter { $0 != "Boss" }.map { (name: $0, value: reading.enemies[$0]?.first ?? "?") }
        + [(name: "tier", value: reading.tier.map(String.init) ?? "?"), (name: "spawn rate", value: reading.spawnRate.map(String.init) ?? "?")]
}
var lastWatched: [(name: String, value: String)] = []

/// Writes one reading to the CSV and JSONL and decides whether its screenshot is kept.
func record(_ reading: Reading, capturedAt: String, path: String) {
    count += 1
    let changed = reading.panelOpen && reading.signature != lastSignature
    let sample = options.keepEvery > 0 && count % options.keepEvery == 1
    // Keep a changed reading and the one before it, so each step has a before and an after.
    // An incomplete read is kept too: the screenshot is then the only record.
    let keep = options.keepAll || changed || sample || (reading.panelOpen && !reading.complete)
    if changed, lastSignature != nil { previousUnkept = nil }
    if let stale = previousUnkept { try? FileManager.default.removeItem(atPath: stale) }
    previousUnkept = keep ? nil : path
    if keep, options.cropKept { cropToPanel(path, reading) }
    // Name what changed, so a misread cell can be told from a real step.
    var differences = ""
    if changed, count > 1, reading.panelOpen {
        let now = watchedValues(reading)
        differences = zip(lastWatched, now).filter { $0.value != $1.value }
            .map { "\($1.name) " + paint($0.value, .dim) + " → " + paint($1.value, .bold) }.joined(separator: ", ")
    }
    if reading.panelOpen {
        lastSignature = reading.signature
        lastWatched = watchedValues(reading)
    }

    let name = (path as NSString).lastPathComponent
    append(csvLine(reading, capturedAt: capturedAt, file: name), to: csvPath)
    append(jsonLine(reading, capturedAt: capturedAt, file: name), to: jsonPath)
    _ = differences
    guard reading.panelOpen else {
        print(timePrefix(capturedAt) + describe(reading))
        return
    }
    var stats: StatsRecord? = nil
    if let taken = statsToWrite, taken.wave == reading.panelWave, taken.tier == reading.tier { stats = statsRecord(taken, byGlyph: statsWasByGlyph) }
    emit(wave: waveRecord(reading), stats: stats, capturedAt: capturedAt, stale: reading.stale ? reading.headerWave : nil, learned: learnedCount, waiting: waitingDrawings)
}

/// A reading as the dashboard and the log take it: the chances as numbers, and the few other
/// values they show.
func waveRecord(_ reading: Reading) -> WaveRecord {
    var record = WaveRecord(tier: reading.tier ?? 0, wave: reading.panelWave ?? 0)
    for name in enemyNames {
        if let text = reading.enemies[name]?.first, text.hasSuffix("%"), let value = Double(text.dropLast()) { record.chances[name] = value }
    }
    record.speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    record.health = reading.enemies["Basic"].flatMap { $0.count > 1 ? $0[1] : nil }
    record.attack = reading.enemies["Basic"].flatMap { $0.count > 2 ? $0[2] : nil }
    record.spawnRate = reading.spawnRate
    record.attackSkips = reading.attackSkips
    record.healthSkips = reading.healthSkips
    record.activeEnemies = reading.activeEnemies
    record.complete = reading.complete
    record.reader = reading.reader == "match" ? "glyph" : "vote"
    return record
}

/// Whether the last STATS reading was read wholly by glyph.
var statsWasByGlyph = true

func statsRecord(_ stats: StatsReading, byGlyph: Bool) -> StatsRecord {
    var record = StatsRecord(wave: stats.wave ?? 0, complete: stats.complete, byGlyph: byGlyph)
    for (name, text) in stats.texts {
        if firstMatch(#"^\d+$"#, in: text) != nil, let value = Double(text) { record.counts[name] = value } else { record.texts[name] = text }
    }
    return record
}

// --every-wave state: the wave being watched, whether a complete reading of it is written, and
// the best incomplete reading of it so far, held back in case a later look reads it completely.
var watchedWave: (tier: Int, wave: Int)? = nil
var watchedWaveWritten = false
var heldIncomplete: (reading: Reading, capturedAt: String, path: String)? = nil

func flushHeld() {
    if let held = heldIncomplete { record(held.reading, capturedAt: held.capturedAt, path: held.path) }
    heldIncomplete = nil
}

/// One reading per wave: the first complete read of each wave is written, and every later look at
/// the same wave is discarded. A wave that never reads completely is written as incomplete.
func recordOncePerWave(_ reading: Reading, capturedAt: String, path: String) {
    guard reading.panelOpen, let tier = reading.tier, let wave = reading.panelWave else {
        try? FileManager.default.removeItem(atPath: path)
        return
    }
    if watchedWave == nil || watchedWave!.tier != tier || watchedWave!.wave != wave {
        flushHeld()
        watchedWave = (tier, wave)
        watchedWaveWritten = false
    }
    if watchedWaveWritten {
        try? FileManager.default.removeItem(atPath: path)
    } else if reading.complete {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = nil
        record(reading, capturedAt: capturedAt, path: path)
        watchedWaveWritten = true
    } else {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = (reading, capturedAt, path)
    }
}
