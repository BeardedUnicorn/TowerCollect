// A finished run read back from its folder: its waves, counts, events and sweeps, in the order
// they happened, as the steps of a replay.

import Foundation

/// Reads a finished run's folder back into wave and STATS records, in the order they were taken.
func loadRun(_ folder: String) -> [(wave: WaveRecord, stats: StatsRecord?)] {
    guard let text = try? String(contentsOfFile: "\(folder)/readings.jsonl", encoding: .utf8) else {
        fail("--replay needs a run's folder with readings.jsonl in it; \(folder) has none")
    }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    func chance(_ text: String?) -> Double? { text.flatMap { $0.hasSuffix("%") ? Double($0.dropLast()) : nil } }
    var out: [(WaveRecord, StatsRecord?)] = []
    /// Each row's battle, where the row says it.
    var battles: [Int?] = []
    for line in text.split(whereSeparator: \.isNewline) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
        // A count that came after its wave's row: it joins the row it names.
        if object["kind"] as? String == "lateStats", let tier = object["tier"] as? Int, let wave = object["wave"] as? Int,
           let texts = object["stats"] as? [String: String] {
            let battle = object["battle"] as? Int
            if let index = out.indices.last(where: { out[$0].0.tier == tier && out[$0].0.wave == wave && (battle == nil || battles[$0] == battle) }), out[index].1 == nil {
                var record = StatsRecord(wave: wave, byGlyph: (object["statsReader"] as? String) != "vote", atEnd: true)
                for (name, value) in texts { record.take(name, value) }
                record.more = object["statsMore"] as? [String: String] ?? [:]
                out[index].1 = record
                if out[index].0.seconds == nil { out[index].0.seconds = object["waveSeconds"] as? Double }
            }
            continue
        }
        guard let tier = object["tier"] as? Int, let waveNumber = object["panelWave"] as? Int else { continue }
        var wave = WaveRecord(tier: tier, wave: waveNumber)
        let enemies = object["enemies"] as? [String: [String: String]] ?? [:]
        for (name, row) in enemies {
            if let value = chance(row["chance"]) { wave.chances[name] = value }
            wave.table[name] = columnNames.map { row[$0] ?? "" }
        }
        wave.speed = enemies["Basic"]?["speed"] ?? "?"
        wave.health = enemies["Basic"]?["health"]
        wave.attack = enemies["Basic"]?["attack"]
        wave.spawnRate = object["spawnRate"] as? Int
        wave.attackSkips = object["attackSkips"] as? Int
        wave.healthSkips = object["healthSkips"] as? Int
        wave.activeEnemies = object["activeEnemies"] as? Int
        wave.visitSeconds = object["tabVisitSeconds"] as? Double
        wave.readSeconds = object["readSeconds"] as? Double
        wave.learned = object["learned"] as? Int
        wave.seconds = object["waveSeconds"] as? Double
        // A run made since the rows said so has the field's absence mean none; one made before has no rows that say.
        if object["battle"] != nil { wave.skippedBefore = object["wavesSkippedBefore"] as? Int ?? 0 }
        wave.unseenBefore = object["wavesUnseenBefore"] as? Int
        takeCash(object["cash"] as? [String: Any], into: &wave)
        if object["stale"] as? Bool == true { wave.stale = object["headerWave"] as? Int ?? waveNumber }
        wave.complete = object["complete"] as? Bool ?? false
        wave.reader = (object["reader"] as? String) == "match" ? "glyph" : "vote"
        if let at = (object["capturedAt"] as? String).flatMap({ formatter.date(from: $0) }) { wave.at = at }
        var stats: StatsRecord? = nil
        if let texts = object["stats"] as? [String: String] {
            // Runs written before the row named its STATS reader count as read by glyph.
            var record = StatsRecord(wave: waveNumber, byGlyph: (object["statsReader"] as? String) != "vote", atEnd: (object["statsAt"] as? String) == "end")
            for (name, value) in texts { record.take(name, value) }
            record.more = object["statsMore"] as? [String: String] ?? [:]
            stats = record
        }
        out.append((wave, stats))
        battles.append(object["battle"] as? Int)
    }
    return out
}

/// What a run kept beside its readings: a pass through the STATS list, or an event.
enum ReplayExtra: Sendable {
    case sweep(SweepRecord)
    case event(GameEvent)
    /// An event as the dashboard counts it (every event; `event` is only the news).
    case facts(EventFacts)
}

/// One wave of a run being played back, with what happened before it (since the wave before)
/// and, for the run's last wave, after it.
struct ReplayStep: Sendable {
    var before: [ReplayExtra] = []
    var wave: WaveRecord
    var stats: StatsRecord?
    var after: [ReplayExtra] = []
}

/// The run's events.jsonl and stats-sections.jsonl, in the order they happened. A run made
/// before either was kept has none.
func loadExtras(_ folder: String) -> [(at: Date, extra: ReplayExtra)] {
    func lines(_ file: String) -> [[String: Any]] {
        guard let text = try? String(contentsOfFile: "\(folder)/\(file)", encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }
    var out: [(at: Date, extra: ReplayExtra)] = []
    for object in lines("events.jsonl") {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp), let kind = object["kind"] as? String else { continue }
        out.append((at, .facts(EventFacts(kind: kind, fields: object, at: at))))
        if let event = gameEvent(kind, object) { out.append((at, .event(event))) }
    }
    for object in lines("stats-sections.jsonl") {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp),
              let sections = object["sections"] as? [String: [String: String]], !sections.isEmpty else { continue }
        var sweep = SweepRecord(wave: titleWave(object["title"] as? String), sections: sections)
        sweep.at = at
        out.append((at, .sweep(sweep)))
    }
    return out.sorted { $0.at < $1.at }
}

/// A finished run as the steps of its replay: each wave with the events and sweeps that came
/// before it.
func replaySteps(_ folder: String) -> [ReplayStep] {
    var steps = loadRun(folder).map { ReplayStep(wave: $0.wave, stats: $0.stats) }
    var extras = loadExtras(folder)[...]
    for index in steps.indices {
        while let next = extras.first, next.at < steps[index].wave.at {
            steps[index].before.append(next.extra)
            extras.removeFirst()
        }
    }
    if !steps.isEmpty { steps[steps.count - 1].after = extras.map { $0.extra } }
    return steps
}

extension CaptureModel {
    /// One step of a replay, in the order it happened.
    func replay(_ step: ReplayStep) {
        func apply(_ extra: ReplayExtra) {
            switch extra {
            case .sweep(let sweep): record(sweep)
            case .event(let event): record(event)
            case .facts(let facts): take(facts)
            }
        }
        step.before.forEach(apply)
        record(step.wave, stats: step.stats)
        step.after.forEach(apply)
    }
}
