// --repair <dir>: a finished run's own files put right, with the originals kept.
//
// `--mend` writes what it mends beside a run's files, and only the summary reads that. This
// corrects the files themselves, so that every reader of them (the history, the dashboard, the
// scripts, the spreadsheet) has the figures right. It was made for what a review of every run up to
// 2026-12-22 found: each rule below is one cause, since put right in the tool, whose marks were
// left in the runs recorded before.
//
// - `running-total`: a total's letter read as a digit or as another letter (RunningTotals.swift),
//   by the battle's own series on both sides;
// - what `auditRun` settles (Audit.swift): the forms no game writes, the shares, the times;
// - `outside-its-series`: a total that stands out of its battle's rising series, given the one
//   other letter that fits, or left unread;
// - `health-suffix`: a wave whose enemies' health is a thousand times under the waves around it,
//   its "Q" read as a "q", where the table then agrees with itself;
// - `checks-pass`: a wave marked incomplete whose values pass every check the reader makes today,
//   with the battle's own Boss health perk, or the run's where its lists never named it;
// - `battle-after-end`, `tournament-tier`, `health-after-end`, `bar-far-from-panel`,
//   `count-from-stats-csv`, `gap-counted`, `left-not-ended`: see each step.
//
// A figure changes only where the run's own records settle it. One that is no figure and that nothing
// settles goes to the row's unread field. No line is added or taken away, and no picture or export
// is touched. For each run:
// - every file that changes is first copied to out/repair-backup/<day>/<run>/, and the copy compared
//   with it, before anything is written. A copy that is there already is the older one and stands;
// - each file is written whole beside itself and then takes its place;
// - corrections.jsonl gets a line for every change: where, what it was, what it is, by which rule;
// - the files an older --mend wrote are moved to the backup: the summary would read them for these;
// - summary.json is made again.

import Foundation
import Synchronization

/// One change to one field of one line.
struct RepairChange {
    var file: String
    /// The line in the file, from 0 (a CSV's heading is line 0).
    var line: Int
    var battle: Int? = nil
    var wave: Int? = nil
    var path: String
    var was: String?
    var now: String?
    var rule: String
    var evidence: [String: String] = [:]

    var json: [String: Any] {
        var fields: [String: Any] = ["file": file, "line": line, "path": path, "rule": rule, "class": "repair", "was": was ?? NSNull(), "now": now ?? NSNull()]
        if let battle = battle { fields["battle"] = battle }
        if let wave = wave { fields["wave"] = wave }
        if !evidence.isEmpty { fields["evidence"] = evidence }
        return fields
    }
}

/// The first wave of the folder after a run's, for a battle that went on there.
struct NextStart: Equatable {
    var tier: Int
    var wave: Int
    /// The folder says it started the battle itself.
    var started: Bool
    /// When that wave was read.
    var at: String
}

/// A CSV line's fields, its quotes taken off.
func csvFields(_ line: String) -> [String] {
    var fields: [String] = [], field = "", quoted = false
    var characters = Substring(line)
    while let character = characters.popFirst() {
        if quoted {
            if character != "\"" { field.append(character) } else if characters.first == "\"" { field.append("\""); characters.removeFirst() } else { quoted = false }
        } else if character == "\"" { quoted = true } else if character == "," { fields.append(field); field = "" } else { field.append(character) }
    }
    return fields + [field]
}

/// The places in a series that stand out of its longest rising part: what is misread in a total.
func outsideRising(_ ranges: [ClosedRange<Double>]) -> [Int] {
    guard ranges.count > 2 else { return [] }
    // The usual patience method, each reading held by the least it can stand for against the most
    // the one before can: a total read twice, rounded either way, still rises.
    var tails: [Int] = [], before = [Int?](repeating: nil, count: ranges.count)
    for (index, range) in ranges.enumerated() {
        var low = 0, high = tails.count
        while low < high { let middle = (low + high) / 2; if ranges[tails[middle]].lowerBound <= range.upperBound { low = middle + 1 } else { high = middle } }
        before[index] = low > 0 ? tails[low - 1] : nil
        if low == tails.count { tails.append(index) } else { tails[low] = index }
    }
    var kept = Set<Int>(), at = tails.last
    while let index = at { kept.insert(index); at = before[index] }
    return ranges.indices.filter { !kept.contains($0) }
}

/// A run's files in memory, and what is changed in them.
struct RunRepair {
    let folder: String
    private(set) var changes: [RepairChange] = []
    /// The files' lines by name, as they are and as they will be.
    private(set) var original: [String: [String]] = [:]
    private var objects: [String: [Int: [String: Any]]] = [:]
    private var tables: [String: [[String]]] = [:]
    private var touched: [String: Set<Int>] = [:]

    static let recordFiles = ["readings.jsonl", "stats-sections.jsonl", "events.jsonl"]
    static let tableFiles = ["readings.csv", "stats.csv", "utility.csv", "health.csv"]

    init(_ folder: String) {
        self.folder = folder
        for name in Self.recordFiles + Self.tableFiles {
            guard let text = textOfFile("\(folder)/\(name)") else { continue }
            original[name] = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        }
        for name in Self.recordFiles {
            for (index, line) in (original[name] ?? []).enumerated() {
                if let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] { objects[name, default: [:]][index] = object }
            }
        }
        for name in Self.tableFiles { tables[name] = original[name]?.map(csvFields) }
    }

    /// The lines of a file as they stand now.
    func lines(_ name: String) -> [String] {
        let changed = touched[name] ?? []
        return (original[name] ?? []).enumerated().map { index, line in
            guard changed.contains(index) else { return line }
            if let table = tables[name] { return table[index].map(csvField).joined(separator: ",") }
            return objects[name]?[index].flatMap(sortedJSON) ?? line
        }
    }
    var changedFiles: [String] { (Self.recordFiles + Self.tableFiles).filter { !(touched[$0] ?? []).isEmpty } }

    // MARK: Changing

    private mutating func change(_ file: String, _ line: Int, _ path: String, was: String?, now: String?, rule: String, evidence: [String: String] = [:],
                                 _ edit: (inout [String: Any]) -> Void) {
        guard var object = objects[file]?[line] else { return }
        edit(&object)
        objects[file]?[line] = object
        touched[file, default: []].insert(line)
        changes.append(RepairChange(file: file, line: line, battle: object["battle"] as? Int, wave: object["panelWave"] as? Int ?? titleWave(object["title"] as? String) ?? object["wave"] as? Int,
                                    path: path, was: was, now: now, rule: rule, evidence: evidence))
    }

    /// The same in a table: the cell under a heading, when it is there and says otherwise.
    private mutating func set(_ file: String, _ line: Int, _ heading: String, to value: String, rule: String) {
        guard let head = tables[file]?.first, let column = head.firstIndex(of: heading), let row = tables[file]?[line], row.count > column, row[column] != value else { return }
        tables[file]?[line][column] = value
        touched[file, default: []].insert(line)
        func number(_ name: String) -> Int? { head.firstIndex(of: name).flatMap { row.count > $0 ? Int(row[$0]) : nil } }
        changes.append(RepairChange(file: file, line: line, battle: number("battle"), wave: number("panelWave") ?? number("wave"), path: heading, was: row[column], now: value, rule: rule))
    }

    /// The wave rows, by their line, in order. (A `lateStats` line is no row.)
    private var rows: [Int] {
        (objects["readings.jsonl"] ?? [:]).filter { $0.value["kind"] == nil && $0.value["panelWave"] is Int }.keys.sorted()
    }
    private func row(_ line: Int) -> [String: Any] { objects["readings.jsonl"]?[line] ?? [:] }
    private func battle(_ object: [String: Any]) -> Int { object["battle"] as? Int ?? 1 }
    private func events(_ kind: String) -> [(line: Int, event: [String: Any])] {
        (objects["events.jsonl"] ?? [:]).filter { $0.value["kind"] as? String == kind }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// The row of readings.csv beside a row of readings.jsonl: the two are written together, so they
    /// go by their place, held to the picture's name.
    private func tableLine(_ place: Int, of line: Int) -> Int? {
        guard let table = tables["readings.csv"], table.count == rows.count + 1, table[place + 1].count > 1, table[place + 1][1] == row(line)["file"] as? String else { return nil }
        return place + 1
    }

    // MARK: The steps

    mutating func run(next: NextStart? = nil) {
        settleRunningTotals()
        // Until nothing more is settled: a figure set aside as unread may stand between two that agree, and one
        // put right is a witness for the next.
        for _ in 0..<5 {
            let before = changes.count
            takeAudit()
            settleOutsiders()
            putUnreadAside()
            if changes.count == before { break }
        }
        countBattleAfterEnd()
        keepTournamentTier()
        dropFarBars()
        settleHealthSuffix()
        passChecks()
        takeHealthAfterEnd()
        joinCounts()
        countGaps()
        leaveUnended(next)
    }

    /// The sweeps in the order they were made, in runs with no fall of the wave: one battle each. (Their
    /// own count of the battles stood at 1 through the second of 2026-12-05 23:51.)
    private var sweepBattles: [[Int]] {
        var found: [[Int]] = [], last: (battle: Int, wave: Int)? = nil
        let sweeps = (objects["stats-sections.jsonl"] ?? [:]).sorted { ($0.value["at"] as? String ?? "", $0.key) < ($1.value["at"] as? String ?? "", $1.key) }
        for (line, sweep) in sweeps {
            let number = battle(sweep), wave = titleWave(sweep["title"] as? String) ?? last?.wave ?? 0
            if let last = last, last.battle == number, wave >= last.wave { found[found.count - 1].append(line) } else { found.append([line]) }
            last = (number, wave)
        }
        return found
    }

    private mutating func settleRunningTotals() {
        let file = "stats-sections.jsonl"
        let ends = events("roundStats")
        for part in sweepBattles {
            guard let first = part.first.flatMap({ objects[file]?[$0] }) else { continue }
            // ROUND STATS is the battle's last reading.
            let from = first["at"] as? String ?? "", last = part.last.flatMap { objects[file]?[$0]?["at"] as? String } ?? ""
            let end = ends.first { battle($0.event) == battle(first) && ($0.event["at"] as? String ?? "") > last && last >= from }
            var series: [String: [(file: String, line: Int, text: String)]] = [:]
            func take(_ name: String, _ line: Int, _ sections: [String: Any], _ misread: [String: String]) {
                for (section, rows) in sections {
                    for (label, value) in rows as? [String: Any] ?? [:] where isRunningTotal(section, label) {
                        let key = "\(section)/\(label)", text = (value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? misread[key]
                        if let text = text { series[key, default: []].append((name, line, text)) }
                    }
                }
            }
            for line in part { take(file, line, objects[file]?[line]?["sections"] as? [String: Any] ?? [:], [:]) }
            if let end = end { take("events.jsonl", end.line, end.event["sections"] as? [String: Any] ?? [:], end.event["misread"] as? [String: String] ?? [:]) }
            for (key, readings) in series.sorted(by: { $0.key < $1.key }) {
                let settled = settledSeries(readings.map(\.text))
                for (index, reading) in readings.enumerated() where settled[index].now != reading.text {
                    var evidence: [String: String] = [:]
                    if index > 0 { evidence["before"] = settled[index - 1].now ?? readings[index - 1].text }
                    if index + 1 < readings.count { evidence["after"] = settled[index + 1].now ?? readings[index + 1].text }
                    put(settled[index].now, at: key, was: reading.text, file: reading.file, line: reading.line, rule: settled[index].now == nil ? "unread" : "running-total", evidence: evidence)
                }
            }
        }
    }

    /// A row of a sweep or of ROUND STATS given its figure, or left unread with its text kept.
    private mutating func put(_ now: String?, at key: String, was: String, file: String, line: Int, rule: String, evidence: [String: String]) {
        let (section, label) = statsKeyParts(key)
        let misread = file == "events.jsonl" ? "misread" : "sectionsMisread"
        if now == nil, (objects[file]?[line]?[misread] as? [String: String])?[key] == was { return }
        change(file, line, "sections/\(key)", was: was, now: now, rule: rule, evidence: evidence) { object in
            var sections = object["sections"] as? [String: Any] ?? [:], rows = sections[section] as? [String: Any] ?? [:]
            rows[label] = now ?? ""
            sections[section] = rows
            object["sections"] = sections
            var unread = object[misread] as? [String: String] ?? [:]
            unread[key] = now == nil ? was : nil
            object[misread] = unread.isEmpty ? nil : unread
            if now != nil {
                var mended = object["sectionsMended"] as? [String: String] ?? [:]
                mended[key] = mended[key] ?? was
                object["sectionsMended"] = mended
            }
        }
    }

    /// What `--mend` settles, on the files as the step before left them.
    private mutating func takeAudit() {
        let names = ["readings", "stats-sections", "events"]
        guard let audit = auditRun(folder, lines: Dictionary(uniqueKeysWithValues: names.map { ($0, lines("\($0).jsonl")) })) else { return }
        for name in names {
            let file = "\(name).jsonl"
            for (line, mended) in (audit.mended[name] ?? [:]).sorted(by: { $0.key < $1.key }) {
                var object = mended
                // A figure settled now is no longer unread.
                for field in ["sectionsMisread", "misread"] {
                    guard let unread = object[field] as? [String: String] else { continue }
                    let still = unread.filter { key, _ in
                        let (section, label) = statsKeyParts(key)
                        return ((object["sections"] as? [String: Any])?[section] as? [String: Any])?[label] as? String ?? "" == ""
                    }
                    object[field] = still.isEmpty ? nil : still
                }
                objects[file]?[line] = object
                touched[file, default: []].insert(line)
            }
        }
        for finding in audit.findings where finding.now != nil || finding.rule == "unknown-label" {
            changes.append(RepairChange(file: "\(finding.file).jsonl", line: finding.line, battle: finding.battle, wave: finding.wave, path: finding.path, was: finding.was,
                                        now: finding.now, rule: finding.rule, evidence: finding.evidence))
        }
    }

    /// A well formed total that stands out of its battle's rising series ("844B" is no form, but
    /// "117.61N" between two of 117M is one): the one other letter that fits between the readings
    /// either side of it, or unread.
    private mutating func settleOutsiders() {
        // A total stands the same through many sweeps, and a run has a million figures: each text once.
        var known: [String: ClosedRange<Double>?] = [:]
        func range(_ text: String) -> ClosedRange<Double>? {
            if let range = known[text] { return range }
            let range = figureRange(text)
            known[text] = .some(range)
            return range
        }
        func settled(_ texts: [String]) -> [Int: (now: String?, before: String?, after: String?)] {
            let read = texts.map(range), places = read.indices.filter { read[$0] != nil }, ranges = read.compactMap { $0 }
            let outside = Set(outsideRising(ranges))
            var found: [Int: (now: String?, before: String?, after: String?)] = [:]
            for index in outside {
                let before = (0..<index).last { !outside.contains($0) }, after = ((index + 1)..<ranges.count).first { !outside.contains($0) }
                // The battle's last reading has none after it: a total does not fall, and that is all that is known.
                guard after != nil || index == ranges.count - 1 else { continue }
                let low = before.map { ranges[$0].lowerBound } ?? 0, high = after.map { ranges[$0].upperBound } ?? .infinity
                // The game moves on between two looks: a figure within a fiftieth of its place stands.
                if ranges[index].upperBound * 1.02 >= low, ranges[index].lowerBound <= high * 1.02 { continue }
                let was = texts[places[index]], compact = FigureFormat.compact(was)
                var right: [String] = []
                if let m = firstMatch(#"^(\d+\.\d{2})[KMBTqQsSOND]?$"#, in: compact, caseSensitive: true) {
                    right = suffixUnits.keys.map { m[1] + $0 }.filter { figure in figureRange(figure).map { $0.upperBound >= low && $0.lowerBound <= high } ?? false }
                }
                found[places[index]] = (right.count == 1 ? right[0] : nil, before.map { texts[places[$0]] }, after.map { texts[places[$0]] })
            }
            return found
        }
        func evidence(_ one: (now: String?, before: String?, after: String?)) -> [String: String] { ["before": one.before, "after": one.after].compactMapValues { $0 } }
        for part in sweepBattles {
            var series: [String: [(line: Int, text: String)]] = [:]
            for line in part {
                for (section, rows) in objects["stats-sections.jsonl"]?[line]?["sections"] as? [String: Any] ?? [:] {
                    for (label, value) in rows as? [String: Any] ?? [:] where isRunningTotal(section, label) {
                        if let text = value as? String, !text.isEmpty { series["\(section)/\(label)", default: []].append((line, text)) }
                    }
                }
            }
            for (key, readings) in series.sorted(by: { $0.key < $1.key }) {
                for (index, one) in settled(readings.map(\.text)).sorted(by: { $0.key < $1.key }) {
                    put(one.now, at: key, was: readings[index].text, file: "stats-sections.jsonl", line: readings[index].line, rule: "outside-its-series", evidence: evidence(one))
                }
            }
        }
        for (field, unread) in [("statsMore", "statsMoreUnread"), ("utility", "utilityUnread")] {
            var series: [String: [(place: Int, line: Int, text: String)]] = [:]
            for (place, line) in rows.enumerated() {
                let object = row(line)
                for (key, text) in object[field] as? [String: String] ?? [:] {
                    let (section, label) = statsKeyParts(key)
                    if field == "utility" || isRunningTotal(section, label) { series["\(battle(object))|\(key)", default: []].append((place, line, text)) }
                }
            }
            for (name, readings) in series.sorted(by: { $0.key < $1.key }) {
                let key = String(name[name.index(after: name.firstIndex(of: "|")!)...])
                for (index, one) in settled(readings.map(\.text)).sorted(by: { $0.key < $1.key }) {
                    let reading = readings[index]
                    change("readings.jsonl", reading.line, "\(field)/\(key)", was: reading.text, now: one.now, rule: "outside-its-series", evidence: evidence(one)) { object in
                        var values = object[field] as? [String: String] ?? [:]
                        values[key] = one.now
                        object[field] = values
                        guard one.now == nil else { return }
                        object[unread] = (object[unread] as? [String: String] ?? [:]).merging([key: reading.text]) { first, _ in first }
                    }
                    guard field == "utility", let at = row(reading.line)["utilityCapturedAt"] as? String,
                          let place = tables["utility.csv"]?.firstIndex(where: { $0.first == at }) else { continue }
                    set("utility.csv", place, key.replacingOccurrences(of: " ", with: ""), to: one.now ?? "", rule: "outside-its-series")
                }
            }
        }
    }

    /// What is still no figure the game writes is no value: it is kept as read, under unread.
    private mutating func putUnreadAside() {
        var known: [String: Bool] = [:]
        func isFigure(_ text: String) -> Bool {
            if let said = known[text] { return said }
            let written = text == "NaN" || isWrittenFigure(text)
            known[text] = written
            return written
        }
        for line in (objects["stats-sections.jsonl"] ?? [:]).keys.sorted() {
            for (section, rows) in (objects["stats-sections.jsonl"]?[line]?["sections"] as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) {
                for (label, value) in (rows as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) {
                    guard let text = value as? String, !text.isEmpty, !isFigure(text) else { continue }
                    put(nil, at: "\(section)/\(label)", was: text, file: "stats-sections.jsonl", line: line, rule: "unread", evidence: [:])
                }
            }
        }
        for line in rows {
            for (key, text) in (row(line)["statsMore"] as? [String: String] ?? [:]).sorted(by: { $0.key < $1.key }) where !isFigure(text) {
                change("readings.jsonl", line, "statsMore/\(key)", was: text, now: nil, rule: "unread") { object in
                    var values = object["statsMore"] as? [String: String] ?? [:]
                    values[key] = nil
                    object["statsMore"] = values
                    object["statsMoreUnread"] = (object["statsMoreUnread"] as? [String: String] ?? [:]).merging([key: text]) { first, _ in first }
                }
            }
        }
    }

    /// A battle that ended, and the next first read at no lower a wave: its rows said the battle
    /// before (`rowBattle`), and the driver's own count beside it (`driverBattle`).
    private mutating func countBattleAfterEnd() {
        let ends = events("battleEnded"), starts = events("battleStarted")
        var moved = 0
        for (place, line) in rows.enumerated() {
            let object = row(line), number = battle(object), at = object["capturedAt"] as? String ?? ""
            if let driver = object["driverBattle"] as? Int, driver == number + moved + 1,
               ends.contains(where: { battle($0.event) == driver - 1 && ($0.event["at"] as? String ?? "") < at }),
               starts.contains(where: { battle($0.event) == driver && ($0.event["at"] as? String ?? "") < at }) { moved += 1 }
            guard moved > 0 else { continue }
            let right = number + moved
            change("readings.jsonl", line, "battle", was: String(number), now: String(right), rule: "battle-after-end") { object in
                object["battle"] = right
                if object["driverBattle"] as? Int == right { object["driverBattle"] = nil }
            }
            if let table = tableLine(place, of: line) { set("readings.csv", table, "battle", to: String(right), rule: "battle-after-end") }
            let wave = object["panelWave"] as? Int ?? 0
            for (index, count) in (tables["stats.csv"] ?? []).enumerated() where index > 0 && count.count > 3 && count[3] == String(wave) && count[0] > at { set("stats.csv", index, "battle", to: String(right), rule: "battle-after-end") }
        }
    }

    /// The title of a tournament's last wave says the farm's tier: the tile's, and the rows', stands.
    private mutating func keepTournamentTier() {
        let said = events("tournament").compactMap { one in (one.event["tier"] as? String).flatMap { Int($0.prefix { $0.isNumber }) }.map { (battle: battle(one.event), tier: $0) } }
        for (place, line) in rows.enumerated() where place > 0 {
            let object = row(line), before = row(rows[place - 1])
            guard object["tournament"] as? Bool == true, before["tournament"] as? Bool == true, battle(object) == battle(before), let tier = object["tier"] as? Int,
                  let right = before["tier"] as? Int, tier != right, said.contains(where: { $0.battle == battle(object) && $0.tier == right }) else { continue }
            change("readings.jsonl", line, "tier", was: String(tier), now: String(right), rule: "tournament-tier") { $0["tier"] = right; $0["tierRead"] = tier }
            if let table = tableLine(place, of: line) { set("readings.csv", table, "tier", to: String(right), rule: "tournament-tier") }
        }
    }

    private mutating func dropFarBars() {
        for (place, line) in rows.enumerated() {
            var reading = Reading(row: row(line))
            guard let bar = reading.headerWave else { continue }
            reading.dropFarBar()
            guard reading.headerWave == nil else { continue }
            change("readings.jsonl", line, "headerWave", was: String(bar), now: nil, rule: "bar-far-from-panel") { $0["headerWave"] = nil; $0["stale"] = false }
            if let table = tableLine(place, of: line) {
                set("readings.csv", table, "headerWave", to: "", rule: "bar-far-from-panel")
                set("readings.csv", table, "stale", to: "no", rule: "bar-far-from-panel")
            }
        }
    }

    /// What the battle's lists of perks say is left of the Boss's health, at any time in it: a perk
    /// once taken stays, and a list may not have been read until long after.
    /// A battle whose lists never named the perk is held to the run's others: the figure is the account's.
    /// (In the run of 2026-12-31 11:50 the list was not opened again after one missed tap, and two
    /// battles had the perk with no list to say so.)
    private func bossPerks() -> (_ battle: Int) -> Set<Double> {
        var found: [Int: Set<Double>] = [:]
        for (_, event) in events("perks") {
            // Only the texts as read: beside each stands the perk's name in the catalogue, which has
            // the figure before the labs ("-50.0%" beside "- 72.4%").
            for list in event.values {
                let texts = (list as? [[String: Any]] ?? []).compactMap { $0["raw"] as? String }
                if let kept = bossHealthKept(in: texts) { found[battle(event), default: []].insert(kept) }
            }
        }
        let any = found.values.reduce(into: Set<Double>()) { $0.formUnion($1) }
        return { [found] in found[$0] ?? any }
    }

    /// The panel's "Q" read as a "q" by the vote, on every health of the table that has one: the
    /// wave stands a thousand times under the wave before. The table says which of its cells were
    /// read so: it passes its checks with one choice of them.
    private mutating func settleHealthSuffix() {
        let perks = bossPerks()
        let times: [String: Double] = ["Fast": 1, "Ranged": 1, "Ray": 1, "Tank": 5, "Saboteur": 20, "Commander": 20, "Overcharge": 20, "Protector": 0.6, "Vampire": 2, "Scatter": 2]
        var before: (battle: Int, health: Double)? = nil
        for (place, line) in rows.enumerated() {
            let object = row(line), reading = Reading(row: object), number = battle(object)
            guard let text = reading.enemies["Basic"].flatMap({ $0.count > 1 ? $0[1] : nil }), let health = panelAmount(text) else { continue }
            guard let last = before, last.battle == number, health * 1000 > last.health * 0.4, health * 1000 < last.health * 2.5, text.hasSuffix("q") else {
                if reading.passes(bossPerks: perks(number)) { before = (number, health) }
                continue
            }
            func larger(_ cell: String) -> String { cell.hasSuffix("q") ? cell.dropLast() + "Q" : cell }
            var right = reading
            right.enemies["Basic"]?[1] = larger(text)
            for (name, factor) in times {
                guard let cell = right.enemies[name].flatMap({ $0.count > 1 ? $0[1] : nil }), let amount = panelAmount(cell) else { continue }
                if amount * 100 < factor * health * 1000 { right.enemies[name]?[1] = larger(cell) }
            }
            if let cell = right.enemies["Boss"].flatMap({ $0.count > 1 ? $0[1] : nil }), let amount = panelAmount(cell), amount < health * 1000 { right.enemies["Boss"]?[1] = larger(cell) }
            guard right.passes(bossPerks: perks(number)) else { continue }
            for name in enemyNames {
                guard let was = reading.enemies[name]?[1], let now = right.enemies[name]?[1], was != now else { continue }
                change("readings.jsonl", line, "enemies/\(name)/health", was: was, now: now, rule: "health-suffix") { object in
                    var enemies = object["enemies"] as? [String: Any] ?? [:], cells = enemies[name] as? [String: Any] ?? [:]
                    cells["health"] = now
                    enemies[name] = cells
                    object["enemies"] = enemies
                }
            }
            if let table = tableLine(place, of: line) { set("readings.csv", table, "basicHealth", to: larger(text), rule: "health-suffix") }
            before = (number, health * 1000)
        }
    }

    /// A wave marked incomplete is held to the checks the reader makes today.
    private mutating func passChecks() {
        let perks = bossPerks(), rows = rows
        // A battle with neither skip counter on any wave: the panel does not show them (a Dissonant run
        // without Utility), and its STATS list says none was skipped.
        let counted = rows.contains { row($0)["attackSkips"] != nil || row($0)["healthSkips"] != nil }
        let skipped = (objects["stats-sections.jsonl"] ?? [:]).values.contains { sweep in
            let rows = (sweep["sections"] as? [String: Any])?["Utility"] as? [String: Any] ?? [:]
            return ["Enemy Attack Levels Skipped", "Enemy Health Levels Skipped"].contains { name in (rows[name] as? String).map { $0 != "0" && !$0.isEmpty } ?? false }
        }
        for (place, line) in rows.enumerated() where row(line)["complete"] as? Bool == false {
            var reading = Reading(row: row(line))
            let hidden = !counted && !skipped && reading.attackSkips == nil && reading.healthSkips == nil
            if hidden { reading.skipsNotShown = true }
            // The five chances as the wave before or after has them, read apart from this one: a
            // total of 99 or 101 is then the panel's rounding (`chancesRoundOff`).
            let beside = [place - 1, place + 1].filter { rows.indices.contains($0) }.map { Reading(row: row(rows[$0])) }
            if beside.contains(where: { $0.ordinaryChances == reading.ordinaryChances }) { reading.chancesRoundOff = true }
            guard reading.passes(bossPerks: perks(battle(row(line)))) else { continue }
            change("readings.jsonl", line, "complete", was: "false", now: "true", rule: "checks-pass") { object in
                object["complete"] = true
                if hidden { object["skipCountersShown"] = false }
            }
            if let table = tableLine(place, of: line) { set("readings.csv", table, "complete", to: "yes", rule: "checks-pass") }
        }
    }

    /// Until 2026-12-21 the bar read after a battle's end, which is the next battle's, was put down to
    /// the wave the last one ended at. Its lines of health.csv lose that wave, and its row has the
    /// last health read before the end.
    private mutating func takeHealthAfterEnd() {
        let file = "health.csv"
        guard let head = tables[file]?.first, let waveColumn = head.firstIndex(of: "wave"), let current = head.firstIndex(of: "current"), let most = head.firstIndex(of: "max"),
              let currentValue = head.firstIndex(of: "currentValue"), let maxValue = head.firstIndex(of: "maxValue") else { return }
        let rows = rows
        var lastOf: [Int: Int] = [:]
        for line in rows { lastOf[battle(row(line))] = line }
        for (number, line) in lastOf.sorted(by: { $0.key < $1.key }) {
            let object = row(line)
            guard let wave = object["panelWave"] as? Int, let health = object["health"] as? [String: Any] else { continue }
            let next = rows.first { battle(row($0)) > number }
            let until = next.flatMap { row($0)["capturedAt"] as? String } ?? "9"
            var end = events("battleEnded").first { battle($0.event) == number }?.event["at"] as? String
            let samples = (tables[file] ?? []).indices.dropFirst().filter { (tables[file]?[$0].count ?? 0) > maxValue }
            if end == nil, next != nil {
                // No end was recorded (battle 1 of 2026-12-05 23:51): on the last wave the maximum falls to under
                // a half, to what the next battle begins with. The battle was over some time after the
                // look before that.
                let begins = rows.filter { battle(row($0)) == number + 1 }.compactMap { (row($0)["health"] as? [String: Any])?["maxValue"] as? Double }.first ?? 0
                var before: (at: String, most: Double)? = nil
                for index in samples {
                    guard let sample = tables[file]?[index], sample[0] < until, let value = Double(sample[maxValue]), value > 0 else { continue }
                    if let last = before, value * 2 < last.most, sample[waveColumn] == String(wave), begins > 0, abs(value / begins - 1) < 0.25 { end = last.at; break }
                    before = (sample[0], value)
                }
            }
            guard let end = end else { continue }
            for index in samples {
                guard let sample = tables[file]?[index], sample[0] > end, sample[0] < until, sample[waveColumn] == String(wave) else { continue }
                set(file, index, "wave", to: "", rule: "health-after-end")
                set(file, index, "tier", to: "", rule: "health-after-end")
            }
            guard let at = health["capturedAt"] as? String, at > end else { continue }
            let own = samples.compactMap { tables[file]?[$0] }.filter { $0[0] <= end && $0[waveColumn] == String(wave) && $0.last == "" }
            let last = own.last, least = own.min { (Double($0[currentValue]) ?? .infinity) < (Double($1[currentValue]) ?? .infinity) }
            change("readings.jsonl", line, "health", was: "\(health["current"] ?? "") of \(health["max"] ?? "") at \(at)", now: last.map { "\($0[current]) of \($0[most]) at \($0[0])" },
                   rule: "health-after-end", evidence: ["ended": end]) { object in
                guard let last = last, let least = least else { object["health"] = nil; return }
                var fields: [String: Any] = ["capturedAt": last[0], "current": last[current], "max": last[most], "min": least[current], "looks": own.count, "from": "health.csv"]
                fields["currentValue"] = Double(last[currentValue])
                fields["maxValue"] = Double(last[maxValue])
                fields["minValue"] = Double(least[currentValue])
                if let column = head.firstIndex(of: "reader") { fields["reader"] = last[column] }
                object["health"] = fields
            }
        }
    }

    /// A row written before its wave's count had come is given the count that stats.csv has of the same
    /// battle, tier and wave (`tools/join-late-stats.py`), or its own `lateStats` line, where it stands
    /// between the counts of the rows either side.
    private mutating func joinCounts() {
        let head = tables["stats.csv"]?.first ?? []
        let columns = statNames.compactMap { name in head.firstIndex(of: name.replacingOccurrences(of: " ", with: "")).map { (name, $0) } }
        var counts: [String: (at: String, texts: [String: String], shown: Int?)] = [:]
        var number = 1, lastWave: Int? = nil
        for line in (tables["stats.csv"] ?? []).dropFirst() {
            guard line.count > 5, let wave = Int(line[3]) else { continue }
            if let last = lastWave, wave < last { number += 1 }
            lastWave = wave
            guard line[4] == "yes", columns.allSatisfy({ line.count > $0.1 }) else { continue }
            let named = head.firstIndex(of: "battle").flatMap { line.count > $0 ? Int(line[$0]) : nil } ?? number
            counts["\(named)|\(line[2])|\(wave)"] = (line[1].replacingOccurrences(of: "-stats.png", with: ""), Dictionary(uniqueKeysWithValues: columns.map { ($0.0, line[$0.1]) }),
                                                     head.firstIndex(of: "filmWave").flatMap { line.count > $0 ? Int(line[$0]) : nil })
        }
        var late: [String: [String: Any]] = [:]
        for object in (objects["readings.jsonl"] ?? [:]).values where object["kind"] as? String == "lateStats" {
            late["\(battle(object))|\(object["tier"] as? Int ?? 0)|\(object["wave"] as? Int ?? 0)"] = object
        }
        func total(_ object: [String: Any]) -> Double? { (object["stats"] as? [String: String])?["Total Enemies"].flatMap(panelAmount) }
        let rows = rows
        for (place, line) in rows.enumerated() where row(line)["stats"] == nil {
            let object = row(line), key = "\(battle(object))|\(object["tierRead"] as? Int ?? object["tier"] as? Int ?? 0)|\(object["panelWave"] as? Int ?? 0)"
            let line2 = late[key], count = counts[key]
            guard let texts = line2?["stats"] as? [String: String] ?? count?.texts, let here = texts["Total Enemies"].flatMap(panelAmount) else { continue }
            let before = rows[..<place].last { total(row($0)) != nil }.map { row($0) }, after = rows[(place + 1)...].first { total(row($0)) != nil }.map { row($0) }
            if let before = before, battle(before) == battle(object), let low = total(before), here < low { continue }
            if let after = after, battle(after) == battle(object), let high = total(after), here > high { continue }
            change("readings.jsonl", line, "stats", was: nil, now: "Total Enemies \(texts["Total Enemies"] ?? "")", rule: "count-from-stats-csv", evidence: ["from": line2 != nil ? "its lateStats line" : "stats.csv"]) { object in
                object["stats"] = texts
                object["statsJoined"] = true
                object["statsAt"] = "end"
                if let line2 = line2 {
                    for name in ["statsMore", "statsMoreRaw", "statsMoreUnread", "statsMoreAside", "statsMoreFlagged", "statsReader", "statsCapturedAt", "statsWave", "confirmedBy", "waveSeconds", "wavesPassedOver"] where object[name] == nil {
                        object[name] = line2[name]
                    }
                } else if let count = count {
                    object["statsCapturedAt"] = count.at
                    if let shown = count.shown, shown != object["panelWave"] as? Int { object["statsWave"] = shown }
                }
            }
        }
    }

    /// The wave numbers between two rows that no field counts: the wave of a trip whose WAVE INFO went
    /// unread, and what was skipped before it (`startNextTrip`). They are "not seen": skipped or
    /// played, and which is not known.
    private mutating func countGaps() {
        let rows = rows
        for (place, line) in rows.enumerated() where place > 0 {
            let object = row(line), before = row(rows[place - 1])
            guard battle(object) == battle(before), let wave = object["panelWave"] as? Int, let last = before["panelWave"] as? Int, wave > last + 1 else { continue }
            let unseen = object["wavesUnseenBefore"] as? Int ?? 0
            let missing = wave - last - 1 - (object["wavesSkippedBefore"] as? Int ?? 0) - unseen - (before["wavesPassedOver"] as? Int ?? 0)
            guard missing > 0 else { continue }
            change("readings.jsonl", line, "wavesUnseenBefore", was: unseen == 0 ? nil : String(unseen), now: String(unseen + missing), rule: "gap-counted", evidence: ["rowBefore": String(last)]) {
                $0["wavesUnseenBefore"] = unseen + missing
            }
        }
    }

    /// A minute on a screen the tool did not know was put down as the battle's end. Where the next
    /// folder goes on with the battle, it was left and not ended.
    private mutating func leaveUnended(_ next: NextStart?) {
        guard let next = next, !next.started, let line = rows.last, let end = events("battleEnded").last, (end.event["by"] as? String)?.hasPrefix("nothing known") == true else { return }
        // No longer after than a run is joined to the one before (`runJoinGapSeconds`): battle 5 of 2026-12-15
        // 20:22 was given up at a question box, and the next folder's wave 8 was four hours and a half later.
        guard let from = (end.event["at"] as? String).flatMap(stampSeconds), let to = stampSeconds(next.at), to - from < runJoinGapSeconds else { return }
        let last = row(line)
        guard battle(last) == battle(end.event), next.tier == last["tier"] as? Int, let wave = last["panelWave"] as? Int, next.wave > 1, next.wave >= wave else { return }
        change("events.jsonl", end.line, "kind", was: "battleEnded", now: "battleLeft", rule: "left-not-ended", evidence: ["nextFolderBeginsAt": String(next.wave)]) { $0["kind"] = "battleLeft" }
    }
}

extension Reading {
    /// A row of readings.jsonl as the reading it was written from: the panel's values.
    init(row: [String: Any]) {
        self.init()
        tier = row["tier"] as? Int
        panelWave = row["panelWave"] as? Int
        headerWave = row["headerWave"] as? Int
        spawnRate = row["spawnRate"] as? Int
        activeEnemies = row["activeEnemies"] as? Int
        attackSkips = row["attackSkips"] as? Int
        healthSkips = row["healthSkips"] as? Int
        skipsNotShown = row["skipCountersShown"] as? Bool == false
        unsettled = row["unsettled"] as? [String] ?? []
        for (name, cells) in row["enemies"] as? [String: [String: String]] ?? [:] { enemies[name] = columnNames.compactMap { cells[$0] } }
    }

    /// Whether every check passes with any of these for what the Boss health perk leaves.
    func passes(bossPerks: Set<Double>) -> Bool { complete(bossHealthKept: nil) || bossPerks.contains { complete(bossHealthKept: $0) } }
}

// MARK: - The command

/// Where the originals of a repair made on `day` are kept, beside the runs.
func repairBackupFolder(for folder: String, day: String) -> String {
    let url = URL(fileURLWithPath: folder).standardizedFileURL
    return url.deletingLastPathComponent().appendingPathComponent("repair-backup/\(day)/\(url.lastPathComponent)").path
}

struct RepairFailure: Error, CustomStringConvertible { var description: String }

/// Copies a file to the backup and holds the copy to it. One there already is an earlier repair's
/// original, and stands.
private func keepOriginal(_ name: String, of folder: String, in backup: String) throws {
    let files = FileManager.default, from = "\(folder)/\(name)", to = "\(backup)/\(name)"
    guard files.fileExists(atPath: from), !files.fileExists(atPath: to) else { return }
    try files.createDirectory(atPath: backup, withIntermediateDirectories: true)
    try files.copyItem(atPath: from, toPath: to)
    guard files.contentsEqual(atPath: from, andPath: to) else { throw RepairFailure(description: "the copy of \(name) in \(backup) is not the same: nothing was changed") }
}

/// Writes a run's repair: the originals kept first, all of them, then each file in its place.
func writeRepair(_ repair: RunRepair, day: String) throws {
    let files = FileManager.default, folder = repair.folder, backup = repairBackupFolder(for: folder, day: day)
    let overlays = ((try? files.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".mended.jsonl") || $0 == "corrections.jsonl" }
    let older = overlays.contains { $0.hasSuffix(".mended.jsonl") }
    // Nothing to change, and nothing of an older --mend's to put away: nothing is copied either.
    guard !repair.changes.isEmpty || older else { return }
    for name in repair.changedFiles + overlays + ["summary.json"] { try keepOriginal(name, of: folder, in: backup) }
    for name in repair.changedFiles {
        let lines = repair.lines(name)
        guard lines.count == repair.original[name]?.count else { throw RepairFailure(description: "\(name) would change its number of lines: it is left as it is") }
        // The file keeps its date, but for a second: a run being written is told by it (`runMayBeLive`), and a
        // file that changed by it and its length (`fingerprint`), which one letter for another leaves.
        let date = (try? files.attributesOfItem(atPath: "\(folder)/\(name)"))?[.modificationDate]
        try (lines.joined(separator: "\n") + "\n").write(toFile: "\(folder)/\(name)", atomically: true, encoding: .utf8)
        if let date = date as? Date { try? files.setAttributes([.modificationDate: date.addingTimeInterval(1)], ofItemAtPath: "\(folder)/\(name)") }
    }
    for name in overlays where name.hasSuffix(".mended.jsonl") { try files.removeItem(atPath: "\(folder)/\(name)") }
    guard !repair.changes.isEmpty else { return }
    // An older --mend's corrections are of its own files, and go with them. A repair's are added to.
    let said = older ? "" : textOfFile("\(folder)/corrections.jsonl") ?? ""
    let news = repair.changes.compactMap { sortedJSON($0.json) }.joined(separator: "\n") + "\n"
    try (said + news).write(toFile: "\(folder)/corrections.jsonl", atomically: true, encoding: .utf8)
}

/// How the folder after a run's begins: its first row, and whether it started that battle itself.
func nextStart(_ folder: String) -> NextStart? {
    guard let first = (textOfFile("\(folder)/readings.jsonl") ?? "").split(separator: "\n").first,
          let row = (try? JSONSerialization.jsonObject(with: Data(first.utf8))) as? [String: Any], let tier = row["tier"] as? Int, let wave = row["panelWave"] as? Int else { return nil }
    let at = row["capturedAt"] as? String ?? ""
    let started = (textOfFile("\(folder)/events.jsonl") ?? "").split(separator: "\n").contains { line in
        guard line.contains("\"battleStarted\""), let event = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return false }
        return event["kind"] as? String == "battleStarted" && (event["at"] as? String ?? "") < at
    }
    return NextStart(tier: tier, wave: wave, started: started, at: at)
}

/// --repair: a run's folder, or a folder of runs. `day` names the backup.
func repairCommand(_ path: String, dryRun: Bool, day: String = String(captureStamp().name.prefix(10))) {
    let folders = runFolders(under: path)
    guard !folders.isEmpty else { fail("no readings.jsonl or stats-sections.jsonl in \(path), or in the folders under it.") }
    // The folders beside each, for a battle that went on in the next.
    let parent = URL(fileURLWithPath: folders[0]).standardizedFileURL.deletingLastPathComponent().path
    let beside = runFolders(under: parent)
    let said = Mutex<[Int: (text: String, rules: [String: Int])]>([:])
    // Six at a time: a run is read and held to itself alone, and a long one takes a good part of a gigabyte.
    // (Beside a capture: `taskpolicy -b`, as for a build.)
    let lanes = OperationQueue()
    lanes.maxConcurrentOperationCount = 6
    lanes.qualityOfService = .userInitiated
    for (index, folder) in folders.enumerated() {
        lanes.addOperation {
            autoreleasepool {
                let name = (folder as NSString).lastPathComponent
                guard !runMayBeLive(folder) else {
                    said.withLock { $0[index] = (warning("\(name)  written to in the last ten minutes: it may still be running, and is left alone"), [:]) }
                    return
                }
                let after = beside.first { ($0 as NSString).lastPathComponent > name }
                var repair = RunRepair(folder)
                repair.run(next: after.flatMap(nextStart))
                var line = "\(name)  \(repair.changes.count) change\(repair.changes.count == 1 ? "" : "s")" + (repair.changedFiles.isEmpty ? "" : " in " + repair.changedFiles.joined(separator: ", "))
                let summed = FileManager.default.fileExists(atPath: "\(folder)/summary.json")
                if !dryRun {
                    do {
                        try writeRepair(repair, day: day)
                        if !repair.changes.isEmpty || !summed, writeSummary(folder) != nil { line += "; summary.json written" }
                    } catch { line += "  " + warning("not repaired: \(error)") }
                } else if !summed { line += "; no summary.json yet" }
                let rules = Dictionary(repair.changes.map { ("\($0.file)  \($0.rule)", 1) }, uniquingKeysWith: +)
                said.withLock { $0[index] = (line, rules) }
            }
        }
    }
    lanes.waitUntilAllOperationsAreFinished()
    let all = said.withLock { $0 }.sorted { $0.key < $1.key }.map(\.value)
    for one in all { print(one.text) }
    print("")
    print(paint("What was changed, by file and rule", .bold))
    for (rule, count) in Dictionary(all.flatMap { $0.rules.map { ($0.key, $0.value) } }, uniquingKeysWith: +).sorted(by: { $0.key < $1.key }) { print(String(format: "%8d  ", count) + rule) }
    print("")
    print(dryRun ? "A dry run: nothing was written." : "The originals are in \(repairBackupFolder(for: folders[0], day: day).components(separatedBy: "/").dropLast().joined(separator: "/")). Each run's corrections.jsonl has every change.")
}
