// What the dashboard shows. The capture loop hands it one record per wave and one per STATS
// reading; everything else here (gains, ratios, shares, events) is worked out from those, for
// display only. Nothing in this file is written to the data files.

import Foundation
import Observation

/// The enemy types that share the ordinary spawn draw, in the panel's order.
let ordinaryTypes = ["Basic", "Fast", "Tank", "Ranged", "Protector"]

/// One wave of the Wave Info panel, as far as the dashboard needs it.
struct WaveRecord: Sendable {
    var tier: Int
    var wave: Int
    /// The Chance column, in percent, by enemy name.
    var chances: [String: Double] = [:]
    var spawnRate: Int? = nil
    var speed: String = "?"
    /// Basic's health and attack as the panel writes them ("279.94K").
    var health: String? = nil
    var attack: String? = nil
    var attackSkips: Int? = nil
    var healthSkips: Int? = nil
    var activeEnemies: Int? = nil
    var complete = true
    /// "glyph" or "vote".
    var reader = "glyph"
    var at = Date()
}

/// One reading of the STATS tab's Total Enemies section.
struct StatsRecord: Sendable {
    var wave: Int
    /// The counts by row name ("Total Enemies", "Basic", …), where they read as numbers.
    var counts: [String: Double] = [:]
    /// "Summoned Enemies" and anything else the game abbreviates, as written.
    var texts: [String: String] = [:]
    var complete = true
    var byGlyph = true
}

/// A line of the log, as the dashboard keeps it.
struct LogLine: Sendable, Identifiable {
    enum Kind: Sendable { case wave, vote, learned, warning, problem, note }
    var id: Int
    var text: String
    var kind: Kind

    /// What a line is, from how the tool writes it.
    static func kind(of line: String) -> Kind {
        let text = line.replacingOccurrences(of: #"^\s*\d\d:\d\d:\d\d(\.\d+)?\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("+") || text.contains("matcher learned") { return .learned }
        if text.hasPrefix("·") { return .vote }
        if text.hasPrefix("✗") || text.contains("incomplete read") && !text.hasPrefix("T") { return .problem }
        if text.hasPrefix("!") { return .warning }
        if text.range(of: #"^T\d+ W\s*\d+"#, options: .regularExpression) != nil { return .wave }
        return .note
    }
}

enum LogFilter: Sendable { case all, readers, off }

struct EventRecord: Sendable, Identifiable {
    enum Kind: Sendable { case change, warning, problem, note }
    var id: Int
    var wave: Int?
    var text: String
    var kind: Kind
}

/// How many enemies one wave added, from two STATS readings.
struct WaveGain: Sendable {
    var wave: Int
    var total: Double
    var parts: [String: Double]
    var spawnRate: Int?
}

enum RunStatus: Sendable { case starting, capturing, stopping, stopped }

@MainActor
@Observable
final class CaptureModel {
    // What the run is.
    var folder = ""
    var modeNote = ""
    var gameSpeed: Double? = nil
    var replaying = false
    var status = RunStatus.starting
    var startedAt = Date()
    var now = Date()
    /// Set when the capture loop has ended; the dashboard closes when it sees this.
    var finished = false

    // What has been read.
    var waves: [WaveRecord] = []
    var stats: [StatsRecord] = []
    var gains: [WaveGain] = []
    var events: [EventRecord] = []
    /// Set-up lines, shown until the first wave arrives.
    var notes: [String] = []

    // Counters for the footer.
    var incompleteWaves = 0
    var incompleteStats = 0
    var waveByGlyph = 0
    var waveByVote = 0
    var statsByGlyph = 0
    var statsByVote = 0
    var learned = 0
    /// Drawings a vote has named once, waiting for a second wave before they are learned.
    var waiting = 0

    // The log, as written to capture.log.
    var logLines: [LogLine] = []
    /// What the log panel shows. Until `l` is pressed it is everything, where there is room.
    var logFilter = LogFilter.all
    var logFilterChosen = false
    /// How far back from the newest line the panel is scrolled.
    var logScroll = 0
    /// How many lines are kept. A capture keeps the last thousand; a replay keeps the run's whole log.
    var logLimit = 1000
    private var nextLogLine = 0

    func log(_ line: String) {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let entry = LogLine(id: nextLogLine, text: line, kind: LogLine.kind(of: line))
        logLines.append(entry)
        nextLogLine += 1
        if logLines.count > logLimit { logLines.removeFirst(logLines.count - logLimit) }
        // A panel that is scrolled back stays on the lines it was showing.
        if logScroll > 0, shows(entry) { logScroll += 1 }
    }

    /// Whether the panel's filter shows a line. A wave line counts as a reader line when a vote
    /// read any of it.
    func shows(_ line: LogLine) -> Bool {
        switch logFilter {
        case .all, .off: return true
        case .readers: return line.kind == .vote || line.kind == .learned || (line.kind == .wave && line.text.contains("vote"))
        }
    }

    var shownLog: [LogLine] { logFilter == .readers ? logLines.filter(shows) : logLines }

    /// Which graph is showing, 0 to 5. Until one is chosen it is the first that has data: enemies
    /// per wave when STATS is being read, the spawn chances when it is not.
    var chosenGraph: Int? = nil
    var graph: Int {
        get { chosenGraph ?? (stats.isEmpty && !waves.isEmpty ? 3 : 0) }
        set { chosenGraph = newValue }
    }

    /// The names whose value changed in the newest wave, so the panel can light them up.
    var changedNow: Set<String> = []

    private var nextEvent = 0

    var latest: WaveRecord? { waves.last }
    var latestStats: StatsRecord? { stats.last { $0.complete } }

    func addEvent(_ text: String, wave: Int? = nil, kind: EventRecord.Kind) {
        events.append(EventRecord(id: nextEvent, wave: wave, text: text, kind: kind))
        nextEvent += 1
        if events.count > 400 { events.removeFirst(events.count - 400) }
    }

    /// A line the tool printed. Before the first wave these are the set-up checklist; afterwards
    /// only the ones that need attention are kept, as events.
    func note(_ line: String) {
        // A line may lead with the time it was written ("01:59:43  ! …").
        let text = line.replacingOccurrences(of: #"^\s*\d\d:\d\d:\d\d(\.\d+)?\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if waves.isEmpty {
            notes.append(text)
            if notes.count > 14 { notes.removeFirst(notes.count - 14) }
        }
        if text.hasPrefix("!") {
            addEvent(String(text.dropFirst()).trimmingCharacters(in: .whitespaces), wave: latest?.wave, kind: .warning)
        } else if text.hasPrefix("✗") {
            addEvent(String(text.dropFirst()).trimmingCharacters(in: .whitespaces), wave: latest?.wave, kind: .problem)
        } else if !waves.isEmpty, text.hasPrefix("learned") || text.contains("learned ") {
            addEvent(text, wave: latest?.wave, kind: .note)
        }
    }

    func record(_ wave: WaveRecord) {
        if status == .starting { status = .capturing }
        changedNow = []
        if let previous = waves.last {
            if previous.tier == wave.tier, previous.wave == wave.wave {
                // A second reading of the same wave replaces the first.
                waves.removeLast()
                if !previous.complete { incompleteWaves -= 1 }
                if previous.reader == "glyph" { waveByGlyph -= 1 } else { waveByVote -= 1 }
            } else if wave.wave < previous.wave || wave.tier != previous.tier {
                addEvent("a new battle: Tier \(wave.tier), wave \(wave.wave)", wave: wave.wave, kind: .note)
            }
        }
        if let previous = waves.last, previous.tier == wave.tier, wave.complete, previous.complete {
            var changes: [String] = []
            for name in ordinaryTypes + ["Vampire", "Scatter", "Ray", "Saboteur", "Commander", "Overcharge"] {
                if let before = previous.chances[name], let after = wave.chances[name], before != after {
                    changes.append("\(name) \(percent(before))→\(percent(after))")
                    changedNow.insert(name)
                }
            }
            if let before = previous.spawnRate, let after = wave.spawnRate, before != after {
                changes.append("rate \(before)→\(after)")
                changedNow.insert("rate")
            }
            if previous.speed != wave.speed { changedNow.insert("speed") }
            if !changes.isEmpty { addEvent(changes.joined(separator: "  "), wave: wave.wave, kind: .change) }
        }
        if !wave.complete {
            incompleteWaves += 1
            addEvent("WAVE INFO incomplete read", wave: wave.wave, kind: .problem)
        }
        if wave.reader == "glyph" { waveByGlyph += 1 } else { waveByVote += 1 }
        waves.append(wave)
    }

    func record(_ reading: StatsRecord) {
        if reading.byGlyph { statsByGlyph += 1 } else { statsByVote += 1 }
        guard reading.complete, let total = reading.counts["Total Enemies"] else {
            incompleteStats += 1
            addEvent("STATS incomplete read", wave: reading.wave, kind: .problem)
            stats.append(reading)
            return
        }
        // The count is read as a wave starts, so the difference between two readings is what the
        // waves between them added. A count that is lower than the last is a new battle.
        if let previous = latestStats, let before = previous.counts["Total Enemies"], reading.wave > previous.wave, total >= before {
            let span = Double(reading.wave - previous.wave)
            var parts: [String: Double] = [:]
            for (name, count) in reading.counts where name != "Total Enemies" {
                parts[name] = (count - (previous.counts[name] ?? 0)) / span
            }
            for wave in previous.wave..<reading.wave {
                let rate = waves.last { $0.wave == wave }?.spawnRate ?? waves.last { $0.wave <= wave }?.spawnRate
                gains.append(WaveGain(wave: wave, total: (total - before) / span, parts: parts, spawnRate: rate))
            }
        }
        stats.append(reading)
    }

    // MARK: Figures for the panels and graphs

    var lastGain: WaveGain? { gains.last }

    /// Enemies added per unit of the panel's spawn rate, wave by wave.
    var ratios: [(wave: Int, value: Double)] {
        gains.compactMap { gain in
            guard let rate = gain.spawnRate, rate > 0 else { return nil }
            return (gain.wave, gain.total / Double(rate))
        }
    }

    /// The same ratio over the whole run so far: everything added, over the summed spawn rates.
    var overallRatio: Double? {
        let withRate = gains.filter { ($0.spawnRate ?? 0) > 0 }
        let rate = withRate.reduce(0.0) { $0 + Double($1.spawnRate!) }
        return rate > 0 ? withRate.reduce(0.0) { $0 + $1.total } / rate : nil
    }

    /// Each ordinary type's share of the ordinary enemies added over the last `span` waves, beside
    /// the mean chance the panel gave it over the same waves.
    func mix(last span: Int = 50) -> [(name: String, seen: Double, panel: Double)] {
        let recent = gains.suffix(span)
        guard !recent.isEmpty else { return [] }
        var added: [String: Double] = [:]
        for gain in recent { for name in ordinaryTypes { added[name, default: 0] += gain.parts[name] ?? 0 } }
        let all = added.values.reduce(0, +)
        guard all > 0 else { return [] }
        let range = Set(recent.map { $0.wave })
        let rows = waves.filter { range.contains($0.wave) }
        return ordinaryTypes.compactMap { name in
            let chances = rows.compactMap { $0.chances[name] }
            let panel = chances.isEmpty ? 0 : chances.reduce(0, +) / Double(chances.count)
            let seen = 100 * (added[name] ?? 0) / all
            return panel == 0 && seen == 0 ? nil : (name, seen, panel)
        }
    }

    /// A type's share of every enemy counted so far.
    func share(_ name: String) -> Double? {
        guard let stats = latestStats, let total = stats.counts["Total Enemies"], total > 0, let count = stats.counts[name] else { return nil }
        return 100 * count / total
    }

    /// Seconds each wave took to come round, from the times the readings were taken.
    var paces: [(wave: Int, value: Double)] {
        zip(waves, waves.dropFirst()).compactMap { before, after in
            guard after.wave > before.wave else { return nil }
            let seconds = after.at.timeIntervalSince(before.at) / Double(after.wave - before.wave)
            return seconds > 0 && seconds < 600 ? (after.wave, seconds) : nil
        }
    }

    var recentPace: Double? {
        let recent = paces.suffix(10)
        return recent.isEmpty ? nil : recent.reduce(0.0) { $0 + $1.value } / Double(recent.count)
    }
}

/// Means of a series over `count` equal stretches, so a chart never gets more points than it has
/// columns. Each bucket keeps the wave it starts at.
func buckets(_ series: [(wave: Int, value: Double)], into count: Int) -> [(wave: Int, value: Double)] {
    guard count > 0, series.count > count else { return series }
    return (0..<count).map { index in
        let from = index * series.count / count, to = max(from + 1, (index + 1) * series.count / count)
        let slice = series[from..<to]
        return (slice.first!.wave, slice.reduce(0.0) { $0 + $1.value } / Double(slice.count))
    }
}

/// A chance without its sign: 12 → "12", 0.5 → "0.5".
func percent(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
}

/// 22479 → "22,479".
func grouped(_ value: Double) -> String {
    let digits = String(Int(value.rounded()))
    var out = ""
    for (index, digit) in digits.enumerated() {
        if index > 0, (digits.count - index) % 3 == 0, digit != "-" { out.append(",") }
        out.append(digit)
    }
    return out
}
