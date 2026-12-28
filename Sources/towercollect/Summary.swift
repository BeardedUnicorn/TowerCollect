// summary.json: each battle of a run's folder in the figures a coach decides by.
//
// The rows of readings.jsonl, the events and the passes through STATS are the record, wave by wave,
// and TheTowerSDK's fixtures and checks read them. Whoever plans an account from the runs (the
// tower-pro-coach skill's towercollect_runs.py) wants a battle's end, its income, its real speed,
// the stats it had and a coarse curve of how it went: worked out from those files the same way each
// time. This writes that, once per folder, beside the files it is made from:
//
// - at each battle's end, when the run stops, and every ten minutes of a battle (`SummaryClock`);
// - for a finished run, or every run under out/, by `--summary-json <folder>`.
//
// The field names are the ones towercollect_runs.py's --json gives, where it has the field, so the
// script can take a battle from here and fall back to the files for a folder that has none. A
// figure that was not read is left out or null, never made up, and `warnings` says what is missing.
// A folder whose first battle carries on the folder before's (a start after a crash, or by hand in
// the middle of a battle) says so (`continues`, and `metPartWay` on that battle): the battles are
// this folder's pieces, and joining them is the reader's, as RunLibrary does for the dashboard.

import Foundation

/// The version of summary.json's shape: raised when a field changes meaning or goes.
let summarySchema = 1

/// How far apart the points of a battle's `curve` are, in waves.
let summaryCurveStep = 100

/// What the end box names when no enemy killed the tower: the player ended the battle.
private let playerEndedKillers: Set<String> = ["", "apathy", "none", "unknown", "player", "quit", "ended"]

/// A figure as the game writes it, as a number: "1.23B", "$4.5M", "x5.47", "28779 [17.8%]".
func summaryAmount(_ any: Any?) -> Double? {
    if let number = any as? Double { return number }
    if let number = any as? Int { return Double(number) }
    guard var text = (any as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
    if let bracket = text.firstIndex(of: "[") { text = String(text[..<bracket]).trimmingCharacters(in: .whitespaces) }
    // "x5,47" is the recogniser's x5.47; "1,234,567" is a thousands separator.
    if firstMatch(#"^\D*\d+,\d{1,2}\D*$"#, in: text) != nil { text = text.replacingOccurrences(of: ",", with: ".") } else { text = text.replacingOccurrences(of: ",", with: "") }
    while let first = text.first, "$x×".contains(first) { text.removeFirst() }
    text = text.trimmingCharacters(in: .whitespaces)
    if text.hasSuffix("%") { text.removeLast() }
    // The recogniser's lookalikes for a suffix letter: "2.19฿" is 2.19B.
    let lookalikes: [Character: Character] = ["฿": "B", "Ⲙ": "M", "К": "K", "В": "B", "М": "M", "Т": "T"]
    text = String(text.map { lookalikes[$0] ?? $0 })
    guard let m = firstMatch(#"^(-?\d+(?:\.\d+)?)\s*([KMBTqQsSOND]?)$"#, in: text, caseSensitive: true), let number = Double(m[1]) else { return nil }
    return suffixUnits[m[2]].map { number * $0 }
}

/// One battle's part of a folder: its rows, its events and its passes through STATS.
struct SummaryPart {
    var battle: Int
    var rows: [[String: Any]] = []
    var events: [[String: Any]] = []
    var sweeps: [[String: Any]] = []
    var warnings: [String] = []
}

/// The lines of a JSON-lines file, as objects; a line cut by a crash is passed over.
private func objects(_ path: String) -> [[String: Any]] {
    guard let data = FileManager.default.contents(atPath: path) else { return [] }
    return data.split(separator: 10).compactMap { (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any] }
}

/// The passes through STATS a summary reads: each battle's at its highest wave, and those at
/// `near` waves. A line is parsed only when it is one of those, found by its battle and wave as
/// written (the keys are sorted, and no row of the list is named "battle" or "sweepWave").
private func sweepObjects(_ path: String, near: Set<Int>) -> [[String: Any]] {
    guard let data = FileManager.default.contents(atPath: path) else { return [] }
    var last: [Int: (wave: Int, line: Data)] = [:]
    var kept: [(wave: Int, battle: Int, line: Data)] = []
    /// The whole number written after `key` in a line, looked for from its start or its end.
    func number(after key: String, in line: Data, backwards: Bool) -> Int? {
        guard let found = line.range(of: Data(key.utf8), options: backwards ? [.backwards] : []) else { return nil }
        var value = 0, digits = 0
        for byte in line[found.upperBound...] {
            guard (48...57).contains(byte), digits < 9 else { break }
            value = value * 10 + Int(byte - 48)
            digits += 1
        }
        return digits > 0 ? value : nil
    }
    for slice in data.split(separator: 10) {
        let line = Data(slice)
        guard line.range(of: Data("\"sections\"".utf8)) != nil else { continue }
        let battle = number(after: "\"battle\":", in: line, backwards: false) ?? 1
        let wave = number(after: "\"sweepWave\":", in: line, backwards: true) ?? number(after: "-Wave", in: line, backwards: true) ?? 0
        if near.contains(wave) { kept.append((wave, battle, line)) }
        if wave >= (last[battle]?.wave ?? Int.min) { last[battle] = (wave, line) }
    }
    var lines = kept.map(\.line)
    for (battle, top) in last where !kept.contains(where: { $0.battle == battle && $0.wave == top.wave && $0.line == top.line }) { lines.append(top.line) }
    return lines.compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }.filter { $0["sections"] is [String: Any] }
}

/// A run's file as `--mend` left it, when it did (the same lines, misread figures put right). One with
/// fewer lines than the run's own was made before the run had ended, and hid all that came after: the run's
/// own is read.
private func runFile(_ folder: String, _ name: String) -> String {
    let own = "\(folder)/\(name)", mended = "\(folder)/\((name as NSString).deletingPathExtension).mended.jsonl"
    guard FileManager.default.fileExists(atPath: mended) else { return own }
    func lines(_ path: String) -> Int {
        (try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe))?.split(separator: 10).count ?? 0
    }
    return lines(mended) >= lines(own) ? mended : own
}

/// A folder's battles, each with its own rows, events and passes. Every line since 2026-12-04 names
/// its battle; one that does not is the first's. Before 9c73688 a battle the tool did not start
/// went on as the one before in every event and pass, while the rows counted it: where the events
/// do not name every battle the rows have, they are put in battles by time, each battle from its
/// first row (as towercollect_runs.py and run-battles.ts do).
func summaryParts(_ folder: String) -> [SummaryPart] {
    let rows = objects(runFile(folder, "readings.jsonl")).filter { $0["kind"] as? String != "lateStats" }
    var events = objects(runFile(folder, "events.jsonl"))
    let battleOf = { (object: [String: Any]) in object["battle"] as? Int ?? 1 }
    let numbers = Set(rows.map(battleOf)).sorted()
    // The driver's number of a battle, and the rows' for it, where a row says both (see below).
    var rowsBattle: [Int: Int] = [:]
    for row in rows { if let drivers = row["driverBattle"] as? Int, rowsBattle[drivers] == nil { rowsBattle[drivers] = battleOf(row) } }
    // (Rows that say both are of a tool that numbers its events: they are not put in battles by time.)
    let byTime = rowsBattle.isEmpty && numbers.count > 1 && !Set(numbers).isSubset(of: Set(events.map(battleOf)))
    // Of the passes, only each battle's last and those beside a Health pop-up read are used: the
    // rest (a pass a wave, 20 MB in a long run) are not parsed. Put in battles by time, all are.
    let infoWaves = Set(events.filter { $0["kind"] as? String == "upgradeInfo" }.compactMap(eventWave).flatMap { [$0 - 1, $0, $0 + 1] })
    var sweeps = byTime ? objects(runFile(folder, "stats-sections.jsonl")).filter { $0["sections"] is [String: Any] }
                        : sweepObjects(runFile(folder, "stats-sections.jsonl"), near: infoWaves)
    var warnings: [String] = []
    if byTime {
        let starts = numbers.compactMap { number in
            rows.filter { battleOf($0) == number }.compactMap { $0["capturedAt"] as? String }.min().map { (start: $0, battle: number) }
        }.sorted { $0.start < $1.start }
        func byTime(_ object: [String: Any]) -> [String: Any] {
            let at = object["at"] as? String ?? ""
            var placed = object
            placed["battle"] = starts.last { at >= $0.start }?.battle ?? starts.first?.battle ?? 1
            return placed
        }
        events = events.map(byTime)
        sweeps = sweeps.map(byTime)
        warnings.append("events put in battles by time (a run made before TowerCollect 9c73688)")
    }
    // The rows count a run's battles their own way and the events go by the driver's (`battlesApart`), and a row
    // says the driver's beside its own where the two differ (`driverBattle`). Where any does, an event's battle is
    // made the rows': that of the rows that say its number. Joined number to number, a battle the driver had counted
    // and the rows had not (a title misread lower) gave every battle after it the end, the ROUND STATS, the perks
    // and the gems of the battle before, and the last battle's fell out. (Seen in the code on 2026-12-27: no row of
    // the 247 folders kept then says the two parted.)
    if !rowsBattle.isEmpty {
        for row in rows where row["driverBattle"] == nil && rowsBattle[battleOf(row)] == nil { rowsBattle[battleOf(row)] = battleOf(row) }
        // (A number no row says, of a battle that got no row: the battle of the nearest number below it.)
        func placed(_ object: [String: Any]) -> [String: Any] {
            let drivers = battleOf(object)
            var placed = object
            placed["battle"] = rowsBattle[drivers] ?? rowsBattle.keys.filter { $0 < drivers }.max().flatMap { rowsBattle[$0] } ?? numbers.first ?? 1
            return placed
        }
        events = events.map(placed)
        sweeps = sweeps.map(placed)
        warnings.append("events put in the rows' battles (the capture counted the run's battles otherwise)")
    }
    return numbers.map { number in
        SummaryPart(battle: number,
                    rows: rows.filter { battleOf($0) == number },
                    events: events.filter { battleOf($0) == number },
                    sweeps: sweeps.filter { battleOf($0) == number },
                    warnings: warnings)
    }
}

/// A Battle Report's rows as the coach reads them, with the times in seconds and the figures as numbers.
private func reportObject(_ report: [String: String], source: String) -> [String: Any] {
    var out: [String: Any] = ["source": source, "text": report]
    out["gameTime"] = report["Game Time"]
    out["realTime"] = report["Real Time"]
    out["gameSeconds"] = report["Game Time"].flatMap(gameDuration)
    out["realSeconds"] = report["Real Time"].flatMap(gameDuration)
    out["coinsEarned"] = summaryAmount(report["Coins Earned"])
    out["coinsPerHour"] = summaryAmount(report["Coins Per Hour"])
    out["cellsEarned"] = summaryAmount(report["Cells Earned"])
    out["cellsPerHour"] = summaryAmount(report["Cells Per Hour"])
    return out
}

private func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

private func rounded(_ value: Double, _ places: Int) -> Double {
    let scale = pow(10, Double(places))
    return (value * scale).rounded() / scale
}

/// The wave an event was at: its own `wave`, else its title's.
private func eventWave(_ event: [String: Any]) -> Int? { event["wave"] as? Int ?? titleWave(event["title"] as? String) }

/// One battle of a folder in the coach's figures. `folder` is its run's folder; `first` says it is
/// the folder's first battle (which alone can carry on the folder before's).
func summariseBattle(_ part: SummaryPart, folder: String, first: Bool, runFacts: [String: Any]) -> [String: Any] {
    var warnings = part.warnings
    let rows = part.rows, events = part.events, sweeps = part.sweeps
    let kinds = { (kind: String) in events.filter { $0["kind"] as? String == kind } }
    let waves = Set(rows.compactMap { $0["panelWave"] as? Int }).sorted()
    let tiers = rows.compactMap { $0["tier"] as? Int }
    let tier = Dictionary(grouping: tiers, by: { $0 }).max { $0.value.count < $1.value.count }?.key
    let tournament = rows.contains { $0["tournament"] as? Bool == true } || !kinds("tournament").isEmpty

    var out: [String: Any] = [
        "run": (folder as NSString).lastPathComponent,
        "battle": part.battle,
        "tournament": tournament,
        "wavesRead": waves.count,
    ]
    out["tier"] = tier
    out["firstWave"] = waves.first
    out["lastWaveRead"] = waves.last
    let passedOver = rows.compactMap { $0["wavesPassedOver"] as? Int }.reduce(0, +)
    if passedOver > 0 { out["wavesPassedOver"] = passedOver }
    out["displayedGameSpeed"] = rows.last(where: { $0["gameSpeed"] != nil })?["gameSpeed"]
    out["collect"] = kinds("collectMode").last?["mode"] ?? runFacts["collect"] ?? "full"

    // Met part way: a folder's first battle that did not start here (a later wave than 1 with no
    // start seen, or a folder that says it carries on the one before). One seen to start here is neither,
    // whatever its folder carries on: the tool started again on an end box begins a battle of its own.
    let started = !kinds("battleStarted").isEmpty
    let continues = first && !started ? runFacts["continues"] as? String : nil
    let metPartWay = first && (continues != nil || ((waves.first ?? 1) > 1 && !started))
    out["metPartWay"] = metPartWay
    if let continues = continues { out["continues"] = continues }
    if metPartWay, let wave = waves.first { warnings.append("recording began at wave \(wave): earlier waves were not seen") }

    // The end, as the box said it, with a rank a later look found.
    let ended = kinds("battleEnded")
    if let end = ended.last(where: { $0["wave"] != nil }) ?? ended.last {
        var said: [String: Any] = [:]
        for key in ["wave", "tier", "killedBy", "by", "league", "rank", "rankShown", "coinsEarned", "adCoinsEarned"] { said[key] = end[key] }
        if said["rank"] == nil, let rank = kinds("tournamentRank").last?["rank"] { said["rank"] = rank; said["rankShown"] = nil }
        let killer = ((end["killedBy"] as? String) ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        said["playerEnded"] = playerEndedKillers.contains(killer)
        if said["playerEnded"] as? Bool == true { warnings.append("the player ended this battle (no killer on the end box): its wave is not a death wave") }
        out["end"] = said
        if let league = end["league"] { out["league"] = league }
    } else {
        out["end"] = NSNull()
        warnings.append("no battleEnded event: the battle was still running or the capture stopped first")
    }

    // The game's own account: ROUND STATS, else the pass through STATS at the highest wave (a pass
    // made as the next battle began reads zeros).
    let sectionsOf = { (object: [String: Any]?) in object?["sections"] as? [String: [String: String]] }
    let roundStats = sectionsOf(kinds("roundStats").last { sectionsOf($0) != nil })
    let sweepWave = { (sweep: [String: Any]) in sweep["sweepWave"] as? Int ?? titleWave(sweep["title"] as? String) ?? 0 }
    let sweepSections = sectionsOf(sweeps.max { sweepWave($0) < sweepWave($1) })
    let lastSections = roundStats ?? sweepSections
    if let report = roundStats?["Battle Report"] {
        out["report"] = reportObject(report, source: "roundStats")
    } else if let report = sweepSections?["Battle Report"] {
        out["report"] = reportObject(report, source: "last STATS sweep")
        warnings.append(roundStats == nil ? "no ROUND STATS read for this battle: report figures are from the last STATS sweep, not the end"
                        : "ROUND STATS was read without its Battle Report: report figures are from the last STATS sweep, not the end")
    } else {
        out["report"] = NSNull()
    }

    // The game's clocks in its export: game seconds per real second; else the Battle Report's.
    let clocks = kinds("gameExport").filter { ($0["gameplayTime"] as? Double ?? 0) > 0 && ($0["realTime"] as? Double ?? 0) > 0 }
    if clocks.count >= 2, let a = clocks.first, let b = clocks.last,
       let ag = a["gameplayTime"] as? Double, let bg = b["gameplayTime"] as? Double, let ar = a["realTime"] as? Double, let br = b["realTime"] as? Double {
        out["realGameSpeed"] = ["value": br > ar ? rounded((bg - ag) / (br - ar), 3) as Any : NSNull(), "from": "export clocks", "exports": clocks.count]
    } else if let report = out["report"] as? [String: Any], let game = report["gameSeconds"] as? Double, let real = report["realSeconds"] as? Double, real > 0 {
        out["realGameSpeed"] = ["value": rounded(game / real, 3), "from": "Battle Report (includes pauses)"]
    } else {
        out["realGameSpeed"] = NSNull()
    }

    // The game build: the export the game wrote during the battle, else the run's own record.
    out["gameBuild"] = kinds("gameExport").last(where: { $0["gameVersion"] is Int })?["gameVersion"] ?? runFacts["gameVersion"]

    // Cash: the game's own count of cash earned this battle, over the battle and between the last two exports.
    let paid = kinds("gameExport").filter { $0["cashEarned"] is Double || $0["cashEarned"] is Int }.filter { ($0["realTime"] as? Double ?? 0) > 0 }
    if let last = paid.last, let earned = summaryAmount(last["cashEarned"]), let real = last["realTime"] as? Double {
        var cash: [String: Any] = ["earned": earned, "perMinute": (earned / (real / 60)).rounded()]
        cash["wave"] = last["wave"]
        if paid.count >= 2, let before = summaryAmount(paid[paid.count - 2]["cashEarned"]), let realBefore = paid[paid.count - 2]["realTime"] as? Double,
           earned >= before, real > realBefore {
            cash["latestPerMinute"] = ((earned - before) / ((real - realBefore) / 60)).rounded()
        } else {
            cash["latestPerMinute"] = NSNull()
        }
        out["cash"] = cash
    } else {
        out["cash"] = NSNull()
    }

    // Wave Skip as the game counted it.
    if let last = kinds("gameExport").last(where: { summaryAmount($0["wavesSkipped"]) != nil && (($0["wave"] as? Int) ?? 0) > 0 }),
       let skipped = summaryAmount(last["wavesSkipped"]), let wave = last["wave"] as? Int {
        out["waveSkip"] = ["skipped": skipped, "wave": wave, "share": rounded(skipped / Double(wave), 4), "from": "game export"]
    } else {
        out["waveSkip"] = NSNull()
    }

    // The coin bonus as the battle screen showed it.
    if let last = kinds("coinBonuses").last {
        var bonus: [String: Any] = [:]
        bonus["wave"] = eventWave(last)
        bonus["multiplier"] = last["multiplier"]
        bonus["total"] = last["total"]
        bonus["rows"] = last["rows"]
        out["coinBonus"] = bonus
    } else {
        out["coinBonus"] = NSNull()
    }

    // The Death Wave health bonus as the Health pop-up showed it, with the tagged kills of a pass
    // within a wave of it.
    var taggedByWave: [Int: Double] = [:]
    for sweep in sweeps {
        let sections = sweep["sections"] as? [String: [String: String]]
        if let tagged = summaryAmount(sections?["Killed With Effect Active"]?["Death Wave"]), sweepWave(sweep) > 0 { taggedByWave[sweepWave(sweep)] = tagged }
    }
    var deathWave: [[String: Any]] = []
    for info in kinds("upgradeInfo") {
        for detail in info["details"] as? [[String: Any]] ?? [] where ((detail["label"] as? String) ?? "").lowercased().hasPrefix("bonus from death wave") {
            let wave = eventWave(info)
            var reading: [String: Any] = ["multiplier": summaryAmount(detail["value"]) as Any? ?? NSNull(), "text": detail["value"] ?? NSNull()]
            reading["wave"] = wave
            let near = wave.map { wave in taggedByWave.keys.filter { abs($0 - wave) <= 1 }.min { abs($0 - wave) < abs($1 - wave) } } ?? nil
            reading["taggedKills"] = near.flatMap { taggedByWave[$0] } ?? NSNull()
            deathWave.append(reading)
        }
    }
    out["deathWaveHealth"] = deathWave.isEmpty ? NSNull() : deathWave
    if let sections = lastSections {
        out["deathWaveTaggedKills"] = summaryAmount(sections["Killed With Effect Active"]?["Death Wave"])
        out["bonusHealthFromDeathWave"] = sections["Bonus Health Gained"]?["From Death Wave"]
    }

    // Enemies per played wave, from the count each wave ended on. A row with waves passed over
    // after it (`wavesPassedOver`) has the count the last of them ended on: its gain is spread over
    // them all.
    var counts: [Int: (total: Double, span: Int)] = [:]
    for row in rows where row["statsAt"] as? String == "end" {
        guard let wave = row["panelWave"] as? Int, let total = summaryAmount((row["stats"] as? [String: Any])?["Total Enemies"]) else { continue }
        let passed = max(0, row["wavesPassedOver"] as? Int ?? 0)
        counts[wave + passed] = (total, passed + 1)
    }
    let gains = counts.compactMap { end, count in
        counts[end - count.span].flatMap { count.total >= $0.total ? (count.total - $0.total) / Double(count.span) : nil }
    }
    if let middle = median(gains) { out["enemiesPerWave"] = ["median": middle, "waves": gains.count] } else { out["enemiesPerWave"] = NSNull() }

    // The upgrade cards as the game showed them: in-battle values, every card, module and lab applied.
    var towerStats: [String: Any] = [:]
    for event in kinds("towerStats") {
        for (name, stat) in event["stats"] as? [String: [String: Any]] ?? [:] {
            var kept: [String: Any] = [:]
            for key in ["value", "number", "unit", "level"] { kept[key] = stat[key] ?? NSNull() }
            kept["wave"] = stat["wave"] ?? eventWave(event) ?? NSNull()
            towerStats[name] = kept
        }
    }
    out["towerStats"] = towerStats.isEmpty ? NSNull() : towerStats

    // The perks at the battle's last read of the list.
    if let perks = kinds("perks").last(where: { !(($0["active"] as? [Any]) ?? []).isEmpty })?["active"] as? [[String: Any]] {
        out["perks"] = perks.map { $0["perk"] ?? $0["raw"] ?? NSNull() }
    } else {
        out["perks"] = NSNull()
    }

    // The survival totals at the last wave that read them.
    if let row = rows.last(where: { $0["survival"] != nil && $0["survivalComplete"] as? Bool != false }) {
        out["survival"] = ["wave": row["panelWave"] ?? NSNull(), "rows": row["survival"] ?? NSNull()]
    } else {
        out["survival"] = NSNull()
    }

    // What TowerCollect adds to the script's fields: what was played with, and what the tool did.
    out["cardPreset"] = (kinds("gameExport") + kinds("exportSaved") + kinds("upgradePreset")).sorted { ($0["at"] as? String ?? "") < ($1["at"] as? String ?? "") }
        .last(where: { $0["cardPreset"] is String })?["cardPreset"]
    out["upgradePreset"] = kinds("upgradePreset").last?["to"]
    var gems: [String: Int] = ["ad": 0, "floating": 0]
    for event in kinds("adGems") + kinds("floatingGem") {
        let kind = event["kind"] as? String ?? ""
        let paid = gemsPaid(kind, claimed: event["claimed"] as? Int, before: event["gemsBefore"] as? Int, after: event["gemsAfter"] as? Int) ?? 0
        gems[kind == "floatingGem" ? "floating" : "ad", default: 0] += paid
    }
    out["gems"] = ["ad": gems["ad"] ?? 0, "floating": gems["floating"] ?? 0, "total": (gems["ad"] ?? 0) + (gems["floating"] ?? 0)]
    var byStat: [String: [String: Double]] = [:]
    for buy in kinds("upgradeBought") {
        guard let stat = buy["stat"] as? String else { continue }
        byStat[stat, default: ["levels": 0, "cash": 0]]["levels", default: 0] += Double(buy["levels"] as? Int ?? 0)
        byStat[stat, default: ["levels": 0, "cash": 0]]["cash", default: 0] += summaryAmount(buy["spent"]) ?? summaryAmount(buy["cost"]) ?? 0
        if let level = buy["level"] as? Int { byStat[stat]?["level"] = Double(level) }
    }
    out["upgrades"] = [
        "visits": kinds("upgradeVisit").count,
        "levels": byStat.values.reduce(0) { $0 + ($1["levels"] ?? 0) },
        "cash": byStat.values.reduce(0) { $0 + ($1["cash"] ?? 0) },
        "byStat": byStat,
    ] as [String: Any]
    out["secondWind"] = kinds("secondWind").compactMap { $0["wave"] }
    out["demonMode"] = kinds("demonMode").map { ["wave": $0["wave"] ?? NSNull(), "byTool": $0["byTool"] ?? false] }
    if let raised = kinds("gameSpeedRaised").first { out["gameSpeedRaised"] = ["wave": raised["wave"] ?? NSNull(), "to": raised["to"] ?? NSNull()] }
    if tournament {
        if let heat = kinds("tournamentHeat").last {
            out["heat"] = [
                "wave": eventWave(heat) as Any? ?? NSNull(),
                "conditions": (heat["heat"] as? [[String: Any]] ?? []).map { ["name": $0["name"] ?? NSNull(), "level": $0["level"] ?? NSNull()] },
                "overheat": (kinds("tournamentHeat").compactMap { $0["overheat"] as? [[String: Any]] }.last ?? []).map { ["name": $0["name"] ?? NSNull(), "wave": $0["wave"] ?? NSNull()] },
            ] as [String: Any]
        }
    }

    out["curve"] = summaryCurve(rows)
    out["warnings"] = warnings
    return out
}

/// A battle's course in a point every `summaryCurveStep` waves: the first row at or past each step,
/// and the last row. Every figure there is the row's own, as read; one not read is left out.
func summaryCurve(_ rows: [[String: Any]]) -> [[String: Any]] {
    let waved = rows.filter { $0["panelWave"] is Int }.sorted { ($0["panelWave"] as! Int) < ($1["panelWave"] as! Int) }
    var points: [[String: Any]] = []
    var nextStep = Int.min
    for (index, row) in waved.enumerated() {
        let wave = row["panelWave"] as! Int
        guard wave >= nextStep || index == waved.count - 1 else { continue }
        nextStep = (wave / summaryCurveStep + 1) * summaryCurveStep
        var point: [String: Any] = ["wave": wave]
        point["at"] = row["capturedAt"]
        if let cash = row["cash"] as? [String: Any] {
            point["cash"] = cash["cashValue"]
            point["coins"] = cash["coinsValue"]
        }
        if let health = row["health"] as? [String: Any] { point["maxHealth"] = health["maxValue"] }
        point["enemies"] = summaryAmount((row["stats"] as? [String: Any])?["Total Enemies"])
        point["attackSkips"] = row["attackSkips"]
        point["healthSkips"] = row["healthSkips"]
        if let utility = row["utility"] as? [String: Any] {
            let free = ["Free Attack Upgrade", "Free Defense Upgrade", "Free Utility Upgrade"].compactMap { summaryAmount(utility[$0]) }
            if free.count == 3 { point["freeUpgrades"] = free.reduce(0, +) }
            point["recoveryPackages"] = summaryAmount(utility["Recovery Packages"])
        }
        if points.last?["wave"] as? Int == wave { points[points.count - 1] = point } else { points.append(point) }
    }
    return points
}

/// A folder's summary as summary.json holds it, or nil for a folder that is no run's.
func folderSummary(_ folder: String, now: Date = Date()) -> [String: Any]? {
    let files = FileManager.default
    let runFacts = files.contents(atPath: "\(folder)/run.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
    guard !runFacts.isEmpty || files.fileExists(atPath: "\(folder)/readings.jsonl") else { return nil }
    var facts = runFacts
    // A start by hand in the middle of a battle says what it carries on in a file of its own.
    if facts["continues"] == nil, let named = try? String(contentsOfFile: "\(folder)/continues", encoding: .utf8) {
        let name = named.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { facts["continues"] = name }
    }
    let parts = summaryParts(folder)
    var summary: [String: Any] = [
        "schema": summarySchema,
        "tool": "towercollect",
        "run": (folder as NSString).lastPathComponent,
        "writtenAt": ISO8601DateFormatter().string(from: now),
        "battles": parts.enumerated().map { index, part in summariseBattle(part, folder: folder, first: index == 0, runFacts: facts) },
    ]
    for key in ["startedAt", "commit", "gameVersion", "continues", "collect"] { summary[key] = facts[key] }
    return summary
}

/// Writes a folder's summary.json, whole or not at all (a reader never meets half a file). Returns
/// what it wrote, or nil.
@discardableResult
func writeSummary(_ folder: String) -> [String: Any]? {
    guard let summary = folderSummary(folder), JSONSerialization.isValidJSONObject(summary),
          let data = try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
    let path = "\(folder)/summary.json"
    // A name of its own: two writers at once (the capture's end and --summary-json) once wrote
    // the same temporary file, and the one's rename could take the other's half-written file.
    let partial = "\(folder)/.summary.json.\(UUID().uuidString).partial"
    guard FileManager.default.createFile(atPath: partial, contents: data), rename(partial, path) == 0 else {
        unlink(partial)
        return nil
    }
    return summary
}

/// `--summary-json <folder>`: a run's folder, or a folder of them (out/), each given its summary.json.
/// Returns what to print: a line for each folder written.
func summaryJSONCommand(_ path: String) -> [String] {
    let files = FileManager.default
    let isRun = files.fileExists(atPath: "\(path)/run.json") || files.fileExists(atPath: "\(path)/readings.jsonl")
    let folders: [String]
    if isRun {
        folders = [path]
    } else {
        let names = (try? files.contentsOfDirectory(atPath: path)) ?? []
        folders = names.sorted().map { "\(path)/\($0)" }.filter { files.fileExists(atPath: "\($0)/run.json") || files.fileExists(atPath: "\($0)/readings.jsonl") }
    }
    return folders.map { folder in
        let name = (folder as NSString).lastPathComponent
        guard let summary = writeSummary(folder) else { return "\(name): no summary written" }
        let battles = summary["battles"] as? [[String: Any]] ?? []
        let said = battles.map { battle -> String in
            let tier = (battle["tier"] as? Int).map { "T\($0)" } ?? "T?"
            let kind = battle["tournament"] as? Bool == true ? " tournament" : ""
            let end = (battle["end"] as? [String: Any])?["wave"] as? Int
            return "\(tier)\(kind) to W\(end ?? battle["lastWaveRead"] as? Int ?? 0)" + (end == nil ? " (no end)" : "")
        }
        return "\(name): \(battles.count) battle\(battles.count == 1 ? "" : "s")" + (said.isEmpty ? "" : ": " + said.joined(separator: "; "))
    }
}

/// When a running capture writes its folder's summary again: at a battle's end, at stop, and every
/// ten minutes between. The writing reads the run's files (four seconds for a run of 8,000 waves,
/// 44 MB), so it is done off the driver at background priority: on the efficiency cores, out of the
/// way of the text recognition the capture waits on.
final class SummaryClock: @unchecked Sendable {
    private let lock = NSLock()
    private var lastWritten = Date.distantPast
    private var writing = false
    /// The summary was asked for while it was being written: it is written once more.
    private var askedMeanwhile = false
    let every: TimeInterval
    private let queue = DispatchQueue(label: "summary", qos: .background)

    init(every: TimeInterval = 600) { self.every = every }

    /// Writes the summary on its own thread when it is due, or `now` when asked (a battle's end).
    func tick(_ folder: String, now: Bool = false, at date: Date = Date()) {
        guard !folder.isEmpty else { return }
        lock.lock()
        let due = (now || date.timeIntervalSince(lastWritten) >= every) && !writing
        // (A battle's end is three events in a few seconds, and the first one's writing takes as long: what
        // the others said was in no summary until the next was due, ten minutes on.)
        if now, writing { askedMeanwhile = true }
        if due { writing = true; lastWritten = date }
        lock.unlock()
        guard due else { return }
        queue.async { [self] in
            var again = true
            while again {
                writeSummary(folder)
                lock.lock()
                (again, askedMeanwhile) = (askedMeanwhile, false)
                if !again { writing = false }
                lock.unlock()
            }
        }
    }

    /// Writes it at once, on this thread: the run is ending and the process with it.
    @discardableResult
    func finish(_ folder: String) -> Bool {
        queue.sync {}
        return writeSummary(folder) != nil
    }
}

let summaryClock = SummaryClock()
