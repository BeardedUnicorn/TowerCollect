// A finished run read back from its folder: its waves, counts, events and sweeps, in the order
// they happened, as the steps of a replay.

import Foundation

/// Reads a finished run's folder back into wave and STATS records, in the order they were taken.
func loadRun(_ folder: String) -> [(wave: WaveRecord, stats: StatsRecord?)] {
    guard let rows = readRun(folder) else { fail("--replay needs a run's folder with readings.jsonl in it; \(folder) has none") }
    return rows
}

/// The same, or nil for a folder with no readings.jsonl (one of a run's folders may have none:
/// the tool was started again and stopped before it read a wave).
func readRun(_ folder: String) -> [(wave: WaveRecord, stats: StatsRecord?)]? {
    guard let text = textOfFile("\(folder)/readings.jsonl") else { return nil }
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
                record.passedOver = object["wavesPassedOver"] as? Int ?? 0
                out[index].1 = record
                if out[index].0.passedOver == nil { out[index].0.passedOver = object["wavesPassedOver"] as? Int }
                if out[index].0.seconds == nil { out[index].0.seconds = object["waveSeconds"] as? Double }
            }
            continue
        }
        guard let tier = object["tier"] as? Int, let waveNumber = object["panelWave"] as? Int else { continue }
        var wave = WaveRecord(tier: tier, wave: waveNumber)
        wave.battle = object["battle"] as? Int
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
        wave.skipsShown = object["skipCountersShown"] as? Bool ?? true
        wave.activeEnemies = object["activeEnemies"] as? Int
        wave.visitSeconds = object["tabVisitSeconds"] as? Double
        wave.readSeconds = object["readSeconds"] as? Double
        wave.learned = object["learned"] as? Int
        wave.seconds = object["waveSeconds"] as? Double
        // A run made since the rows said so has the field's absence mean none; one made before has no rows that say.
        if object["battle"] != nil { wave.skippedBefore = object["wavesSkippedBefore"] as? Int ?? 0 }
        wave.unseenBefore = object["wavesUnseenBefore"] as? Int
        wave.passedOver = object["wavesPassedOver"] as? Int
        wave.tournament = object["tournament"] as? Bool ?? false
        takeCash(object["cash"] as? [String: Any], into: &wave)
        if object["stale"] as? Bool == true { wave.stale = object["headerWave"] as? Int ?? waveNumber }
        wave.complete = object["complete"] as? Bool ?? false
        wave.reader = (object["reader"] as? String) == "match" ? "glyph" : "vote"
        if let at = (object["capturedAt"] as? String).flatMap({ $0.count == 19 ? stampDate($0) : nil }) { wave.at = at }
        var stats: StatsRecord? = nil
        if let texts = object["stats"] as? [String: String] {
            // Runs written before the row named its STATS reader count as read by glyph.
            var record = StatsRecord(wave: waveNumber, byGlyph: (object["statsReader"] as? String) != "vote", atEnd: (object["statsAt"] as? String) == "end")
            for (name, value) in texts { record.take(name, value) }
            record.more = object["statsMore"] as? [String: String] ?? [:]
            record.passedOver = wave.passedOver ?? 0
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
    /// The run's next folder begins here (a run joined from several: RunLibrary.swift): its
    /// first row's tier and wave, and whether the folder saw its first battle begin. The battle
    /// in hand carries on across it, or the folder's first wave begins another.
    case seam(tier: Int, wave: Int, startSeen: Bool)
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
        guard let text = textOfFile("\(folder)/\(file)") else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }
    var out: [(at: Date, extra: ReplayExtra)] = []
    for var object in lines("events.jsonl") {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp), let kind = object["kind"] as? String else { continue }
        // A copy of the game's export is named from its own folder: a run of several folders
        // has its copies in each, so the folder goes with it.
        if kind == "exportSaved", let file = object["file"] as? String { object["path"] = "\(folder)/\(file)" }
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
func replaySteps(_ folder: String) -> [ReplayStep] { replaySteps(of: loadRun(folder), in: folder).steps }

/// A folder's rows as steps with its events and sweeps in their places. `loose` is what a
/// folder with no rows has: there is no wave to set it before.
private func replaySteps(of rows: [(wave: WaveRecord, stats: StatsRecord?)], in folder: String) -> (steps: [ReplayStep], loose: [ReplayExtra]) {
    var steps = rows.map { ReplayStep(wave: $0.wave, stats: $0.stats) }
    var extras = loadExtras(folder)[...]
    guard !steps.isEmpty else { return ([], extras.map { $0.extra }) }
    for index in steps.indices {
        while let next = extras.first, next.at < steps[index].wave.at {
            steps[index].before.append(next.extra)
            extras.removeFirst()
        }
    }
    steps[steps.count - 1].after = extras.map { $0.extra }
    return (steps, [])
}

/// A run of several folders as one replay: each folder's steps after the one before's, with a
/// seam where a folder begins. What a folder with no rows kept comes after the last wave so far.
func replaySteps(folders: [String]) -> [ReplayStep] {
    var all: [ReplayStep] = []
    var waiting: [ReplayExtra] = []
    for folder in folders {
        var (steps, loose) = replaySteps(of: readRun(folder) ?? [], in: folder)
        if steps.isEmpty {
            if all.isEmpty { waiting += loose } else { all[all.count - 1].after += loose }
            continue
        }
        if !all.isEmpty {
            let startSeen = steps[0].before.contains { extra in
                if case .facts(let facts) = extra { return facts.kind == "battleStarted" }
                return false
            }
            steps[0].before.insert(.seam(tier: steps[0].wave.tier, wave: steps[0].wave.wave, startSeen: startSeen), at: 0)
        } else {
            steps[0].before = waiting + steps[0].before
        }
        all += steps
    }
    return all
}

extension CaptureModel {
    /// One step of a replay, in the order it happened.
    func replay(_ step: ReplayStep) {
        func apply(_ extra: ReplayExtra) {
            switch extra {
            case .sweep(let sweep): record(sweep)
            case .event(let event): record(event)
            case .facts(let facts): take(facts)
            case .seam(let tier, let wave, let startSeen):
                // The same rule the folders were joined by: a battle not ended, met part way
                // at a wave no lower, is the one in hand; anything else is the next battle.
                joinSeam(tier: tier, wave: wave, startSeen: startSeen)
                addEvent("The capture was started again, and the run goes on from here", wave: wave, kind: .note)
            }
        }
        step.before.forEach(apply)
        record(step.wave, stats: step.stats)
        step.after.forEach(apply)
    }

    /// A folder of the run ends and its next begins with a wave of `tier` at `wave`. By the
    /// rule the folders were joined by, a battle not ended and met part way at a wave no lower
    /// is the one in hand carried on; anything else is the run's next battle.
    func joinSeam(tier: Int, wave: Int, startSeen: Bool) {
        let next = BattleSummary(id: 0, tier: tier, firstWave: wave, lastWave: wave, began: now, lastAt: now)
        if let before = battles.last, !before.carriesOn(into: next, startSeen: startSeen) { battleBegins() }
    }

    /// The run's earlier folders, played in before a capture's first wave: the dashboard of a
    /// tool started again shows the run whole. The capture is not a replay, and is not said to
    /// have begun until its own first wave.
    func preload(_ steps: [ReplayStep]) {
        let was = (replaying: replaying, status: status)
        replaying = true
        for step in steps { replay(step) }
        replaying = was.replaying
        status = was.status
        if let first = steps.first { startedAt = min(startedAt, first.wave.at) }
        if !steps.isEmpty { addEvent("This capture carries on a run: its \(battles.count == 1 ? "battle" : "\(battles.count) battles") so far were read back from before it was started again", kind: .note) }
    }
}
