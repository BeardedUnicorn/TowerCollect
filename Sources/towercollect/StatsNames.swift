// The STATS list's real names, and folding what the recogniser wrote onto them.

import Foundation
import Synchronization

// MARK: - The catalog
//
// The names of the STATS list's sections and rows come from the text recogniser, which now and
// then writes "Urbs" for "Orbs", "Loins / Kill" for "Coins / Kill" or "otal tnemie!" for "Total
// Enemies". Left alone, one stat ends up under several keys and a series read by its key has
// holes. So the names are held to a catalog: the list as the game writes it.
//
// The catalog was built from the sweeps on disk on 2026-12-03: the 142 rows below are the ones
// every one of 145 sweeps (11 runs, Tiers 2 to 7) had under these 16 headings, and no other name
// was in more than 14 of them. Sections and rows are in the list's own order, top to bottom, as
// the --stats-survey of 2026-12-01 met them. A row the game adds is not here: it stays as read
// and is counted as unmatched until it is added.
//
// Game build 1320 (v30) added two rows, which makes 144: "Smite" under Damage, after Chain
// Lightning, and "The Dome" at the end of Damage Blocked, as the --stats-survey of 2026-12-07
// met them. Until they were here every sweep set both aside, and the list map (StatsListMap)
// stood two rows short below them, so the stop at Total Enemies cut off Summoned Enemies.

let statsCatalog: [(section: String, rows: [String])] = [
    ("Battle Report", ["Game Time", "Real Time", "Coins Earned", "Coins Per Hour", "Cells Earned", "Cells Per Hour"]),
    ("Records", ["Highest Coins / Minute", "Largest Wave Skip", "Most Coins From Wave Skip", "Most Cells From Wave Skip", "Largest Smart Missile Stack",
                 "Largest Golden Combo", "Most Coins From Golden Combo", "Largest Inner Landmine Charge"]),
    ("Damage", ["Damage Dealt", "Projectiles", "Rend Armor", "Death Ray", "Thorns", "Orbs", "Land Mines", "Chain Lightning", "Smite", "Smart Missiles",
                "Inner Land Mines", "Poison Swamp", "Death Wave", "Black Hole", "Flame Bot", "Attack Chip", "Electrons"]),
    ("Damage Taken", ["Tower", "Wall"]),
    ("Bonus Health Gained", ["From Death Wave"]),
    ("Health Regenerated", ["Lifesteal", "Tower Health Regen", "Wall Health Regen", "Recovery Packages"]),
    ("Damage Blocked", ["Defense %", "Defense Absolute", "Chrono Field", "Chain Thunder", "Flame Bot", "Primordial Collapse", "Negative Mass Projector",
                        "The Dome"]),
    ("Utility", ["Recovery Packages", "Free Attack Upgrade", "Free Defense Upgrade", "Free Utility Upgrade", "Enemy Attack Levels Skipped",
                 "Enemy Health Levels Skipped"]),
    ("Counts", ["Projectiles Count", "Land Mines Spawned", "Thunder Bot Stuns", "Waves Skipped", "Death Defy", "Hits Absorbed By Energy Shield", "Nuke",
                "Second Wind", "Demon Mode"]),
    ("Enemies Hit By", ["Projectiles", "Thorns", "Orbs", "Death Ray", "Chain Lightning", "Smart Missiles", "Inner Land Mines", "Poison Swamp", "Death Wave",
                        "Black Hole", "Chrono Field", "Land Mines", "Thunder Bot", "Flame Bot", "Attack Chip", "Orbital Augment"]),
    ("Killed With Effect Active", ["Golden Tower", "Death Wave", "Spotlight", "Amplify Bot", "Golden Bot", "Death Penalty", "Black Hole", "Orbs"]),
    ("Total Enemies", ["Total Enemies", "Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampires", "Rays", "Scatters", "Saboteur", "Commander",
                       "Overcharge", "Summoned Enemies"]),
    ("Coins", ["Coins Earned", "Coins / Kill", "Other Coin Bonuses", "Critical Coin", "Golden Tower", "Golden Combo", "Death Wave", "Spotlight", "Black Hole",
               "Orbs", "Golden Bot", "Wave Skip", "Coins / Wave", "Coins Fetched", "Bounty Coins"]),
    ("Cash", ["Cash Earned", "Golden Tower", "Interest earned"]),
    ("Currencies", ["Cells Earned", "Gems", "Ad Gems", "Gem Blocks Tapped", "Fetch Gems", "Medals", "Reroll Shards Earned", "Reroll Shards Fetched",
                    "Cannon Shards", "Armor Shards", "Generator Shards", "Core Shards", "Common Modules", "Rare Modules"]),
    ("Enemies Destroyed By", ["Projectiles", "Thorns", "Land Mines", "Orbs", "Chain Lightning", "Smart Missiles", "Death Wave", "Inner Land Mines",
                              "Poison Swamp", "Death Ray", "Black Hole", "Flame Bot", "Other"]),
]

/// The catalog's rows a sweep does not have, as "section/row", in the list's order. `sections`
/// is under the game's own names (`foldStatsSections`).
func statsRowsMissing(_ sections: [String: [String: String]]) -> [String] {
    statsCatalog.flatMap { entry in entry.rows.filter { sections[entry.section]?[$0] == nil }.map { "\(entry.section)/\($0)" } }
}

/// The one section whose figures carry a share: "28779 [17.8%]".
let shareSection = "Killed With Effect Active"

// MARK: - Matching a name
//
// Exact first, then without regard to case, then the nearest catalog name by edit distance. The
// distance is taken with the recogniser's commonest lookalikes made one (O, U and 0; I, l and
// 1), so "Uros" is one edit from "Orbs", not two. A name is taken only when it is within three
// tenths of the catalog name's length (at least one edit) and no other catalog name is nearly
// as close: the next nearest must be twice as far. That margin is what keeps two real rows
// apart: "Cells Earned" and "Coins Earned" are two edits from each other, so a misreading midway
// between them goes to neither.

enum StatsNames {
    static let sections = statsCatalog.map { $0.section }
    private static let rowsBySection = Dictionary(uniqueKeysWithValues: statsCatalog.map { ($0.section, $0.rows) })
    private static let remembered = Mutex<[String: String?]>([:])

    static func rows(of section: String) -> [String] { rowsBySection[section] ?? [] }

    /// The catalog's name for a heading as read, if it is one.
    static func section(_ read: String) -> String? { nearest(read, among: sections, memo: "") }

    /// The catalog's name for a row as read, among one section's rows. Several names repeat
    /// across sections ("Orbs", "Death Wave"), so a row is only ever matched within a section.
    static func row(_ read: String, in section: String) -> String? {
        guard let rows = rowsBySection[section] else { return nil }
        return nearest(read, among: rows, memo: section)
    }

    /// Every section that has a row of this name, in list order, with the row's real name.
    static func places(of read: String) -> [(section: String, row: String)] {
        statsCatalog.compactMap { entry in row(read, in: entry.section).map { (entry.section, $0) } }
    }

    /// The section just above this one in the list.
    static func before(_ section: String) -> String? {
        guard let at = sections.firstIndex(of: section), at > 0 else { return nil }
        return sections[at - 1]
    }

    /// A name as it is compared: lower case, one space between words, lookalikes made one.
    static func likeness(_ text: String) -> [Character] {
        let words = text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return words.map { c in "u0".contains(c) ? "o" : "i1|".contains(c) ? "l" : c }
    }

    /// The edits a catalog name of this length may be away.
    static func allowance(_ length: Int) -> Int { max(1, length * 3 / 10) }

    static func nearest(_ read: String, among names: [String], memo: String? = nil) -> String? {
        let text = read.trimmingCharacters(in: .whitespaces)
        if names.contains(text) { return text }
        if let key = memo.map({ $0 + "\u{1}" + text }) {
            if let known = remembered.withLock({ $0[key] }) { return known }
            let found = search(text, among: names)
            remembered.withLock { $0[key] = found }
            return found
        }
        return search(text, among: names)
    }

    private static func search(_ text: String, among names: [String]) -> String? {
        if let same = names.first(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) { return same }
        if let near = closest(likeness(text), among: names) { return near }
        // A stray mark the recogniser put beside the name ("ej Orbs"): tried only when the name
        // as a whole is near nothing.
        var words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let whole = words.count
        while words.count > 1, let first = words.first, first.count <= 2 { words.removeFirst() }
        while words.count > 1, let last = words.last, last.count <= 2 { words.removeLast() }
        guard words.count < whole else { return nil }
        return closest(likeness(words.joined(separator: " ")), among: names)
    }

    private static func closest(_ text: [Character], among names: [String]) -> String? {
        guard text.count >= 3 else { return nil }
        var best: (name: String, distance: Int)? = nil
        var second = Int.max
        for name in names {
            let distance = editDistance(text, likeness(name))
            if let held = best, distance >= held.distance { second = min(second, distance); continue }
            if let held = best { second = held.distance }
            best = (name, distance)
        }
        guard let found = best, found.distance <= allowance(found.name.count), second > found.distance, second >= 2 * found.distance else { return nil }
        return found.name
    }

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }
}

// MARK: - Folding a reading's rows
//
// Rows are folded where they are written, by their "Section/Row" key:
// - a heading is matched against the sixteen. One too garbled for that ("NIttea vItn cттect
//   active") is known by its rows, when at least three are one section's and no other section
//   has as many of them;
// - a row is matched within its section. A row that is none of its section's but is a row of
//   exactly one other section stands under the wrong heading (a heading was missed) and is moved;
// - a row whose heading was off the screenshot ("?/Orbs") is given a section only when the
//   evidence names one: the section that stands just above the first heading on the screenshot
//   has a row of that name, or the figure carries a share ("[17.8%]", which only Killed With
//   Effect Active writes), or one section alone has such a row. Evidence that points two ways
//   leaves the "?".
// - when a misread name folds onto a name the reading also has, the figure under the real name
//   is kept and the other dropped; if the two figures differ the misread one is set aside (in
//   `aside`, under the name as read) and the key is flagged;
// - a name that is no row of the catalog, under a heading whose every row was read, is a row of
//   a neighbouring section cut at the screenshot's edge ("opotlight 886 [8.4%]" under Total
//   Enemies): it is set aside too.
// Figures are never changed. What was read is kept: `renamed` maps each key that was changed to
// the key it became, and `aside` holds what was set apart from the rows. (Until 2026-12-04 a
// misread copy stayed among the rows: a four-hour run's sweeps carried 91 of them, "Chain
// Liohtnino 170K" beside "Chain Lightning 1.70K", "critical coin u" under Cash.)

struct FoldedNames: Equatable, Sendable {
    /// The rows under their catalog keys; a row that matched nothing, under its key as read.
    var rows: [String: String] = [:]
    /// Key as read to catalog key, for every key that was changed (and for one dropped as a
    /// duplicate of the same figure).
    var renamed: [String: String] = [:]
    /// Keys as read that fold onto a key holding a different figure. Set aside, as read.
    var flagged: [String] = []
    /// Keys whose name is no row of the catalog. Kept as read: among the rows, or set aside when
    /// their section's every row was read.
    var unmatched: [String] = []
    /// What was read and is not among the rows, by its key as read: the flagged copies, and the
    /// unmatched names of a section read whole.
    var aside: [String: String] = [:]
    /// Keys whose row is known but whose section is not ("?/…").
    var unplaced: [String] = []
    /// Keys whose heading or row was misspelt (not merely a "?" given its section) and folded.
    var misread: [String] = []
    /// Those of them whose figure is no form the list writes ("T.<9D"). Reported, not mended.
    var badFigures: [String] = []
}

/// Splits "Section/Row" at its first stroke: no heading has one, and "Coins / Kill" does.
func statsKeyParts(_ key: String) -> (section: String, label: String) {
    guard let stroke = key.firstIndex(of: "/") else { return ("?", key) }
    return (String(key[..<stroke]), String(key[key.index(after: stroke)...]))
}

private func isShare(_ figure: String) -> Bool { firstMatch(#"\[\s*\d+(?:[.,]\d+)?\s*%\s*\]"#, in: figure) != nil }
private func sameFigure(_ a: String, _ b: String) -> Bool { FigureFormat.compact(a) == FigureFormat.compact(b) }

/// Folds rows keyed "Section/Row" onto the catalog. `counted` is the checked Total Enemies rows
/// read from the same screenshot, by row name: they show that section was on it, and a misread
/// copy of one of them is held against it.
func foldStatsNames(_ read: [String: String], counted: [String: String] = [:]) -> FoldedNames {
    var folded = FoldedNames()
    let entries = read.keys.sorted().map { key in (key: key, parts: statsKeyParts(key), value: read[key] ?? "") }
    // Nothing misread, which is nearly every wave: the lookup and no more.
    if entries.allSatisfy({ StatsNames.rows(of: $0.parts.section).contains($0.parts.label) }) {
        folded.rows = read
        return folded
    }

    // The headings.
    var headings: [String: String] = [:]
    for name in Set(entries.map { $0.parts.section }) where name != "?" {
        if let known = StatsNames.section(name) { headings[name] = known; continue }
        let labels = entries.filter { $0.parts.section == name }.map { $0.parts.label }
        let counts = StatsNames.sections.map { section in (section, labels.filter { StatsNames.row($0, in: section) != nil }.count) }.sorted { $0.1 > $1.1 }
        if let most = counts.first, most.1 >= 3, most.1 * 5 >= labels.count * 4, counts.count < 2 || counts[1].1 < most.1 { headings[name] = most.0 }
    }
    // What was on the screenshot, and so what stood just above it.
    var onScreen = Set(headings.values)
    if !counted.isEmpty { onScreen.insert("Total Enemies") }
    let above = StatsNames.sections.first(where: onScreen.contains).flatMap(StatsNames.before)

    // Each row's catalog key, where it has one.
    var targets: [String: String] = [:]
    var astray: [(key: String, from: String, places: [(section: String, row: String)])] = []
    var movedTo: [String: Set<String>] = [:]
    for entry in entries {
        let (name, label) = entry.parts
        if name == "?" {
            let places = StatsNames.places(of: label)
            guard !places.isEmpty else { folded.unmatched.append(entry.key); continue }
            var evidence = Set<String>()
            if isShare(entry.value) { evidence.insert(shareSection) }
            if let above = above, places.contains(where: { $0.section == above }) { evidence.insert(above) }
            if places.count == 1 { evidence.insert(places[0].section) }
            if evidence.count == 1, let place = places.first(where: { $0.section == evidence.first }) {
                targets[entry.key] = "\(place.section)/\(place.row)"
            } else {
                folded.unplaced.append(entry.key)
                // The row's name can still be put right when every section spells it the same.
                if Set(places.map { $0.row }).count == 1 { targets[entry.key] = "?/\(places[0].row)" }
            }
        } else if let section = headings[name] {
            if let row = StatsNames.row(label, in: section) { targets[entry.key] = "\(section)/\(row)"; continue }
            let places = StatsNames.places(of: label)
            if places.count == 1 {
                targets[entry.key] = "\(places[0].section)/\(places[0].row)"
                movedTo[name, default: []].insert(places[0].section)
            } else if places.isEmpty {
                folded.unmatched.append(entry.key)
            } else {
                astray.append((entry.key, name, places))
            }
        } else {
            folded.unmatched.append(entry.key)
        }
    }
    // A row astray that could be of several sections goes where its neighbours went, if they
    // all went one way.
    for row in astray {
        if let went = movedTo[row.from], went.count == 1, let place = row.places.first(where: { $0.section == went.first }) {
            targets[row.key] = "\(place.section)/\(place.row)"
        } else {
            folded.unmatched.append(row.key)
        }
    }

    // The rows under their keys: the ones read right first, then the misread ones onto them.
    for entry in entries where targets[entry.key] == nil || targets[entry.key] == entry.key { folded.rows[entry.key] = entry.value }
    for entry in entries {
        guard let target = targets[entry.key], target != entry.key else { continue }
        let (section, row) = statsKeyParts(target)
        if entry.parts.label != row || (entry.parts.section != "?" && entry.parts.section != section) {
            folded.misread.append(entry.key)
            if FigureFormat.of(FigureFormat.compact(cleanFigure(entry.value))) == nil { folded.badFigures.append(entry.key) }
        }
        let held = folded.rows[target] ?? (section == "Total Enemies" ? counted[row] : nil)
        if let held = held {
            if sameFigure(held, entry.value) {
                folded.renamed[entry.key] = target
            } else {
                folded.aside[entry.key] = entry.value
                folded.flagged.append(entry.key)
            }
        } else {
            folded.rows[target] = entry.value
            folded.renamed[entry.key] = target
        }
    }
    // A name that is none of the catalog's, under a heading whose every row is there already.
    for key in folded.unmatched {
        let name = statsKeyParts(key).section
        guard let section = headings[name], let value = folded.rows[key] else { continue }
        let rows = StatsNames.rows(of: section)
        guard !rows.isEmpty, rows.allSatisfy({ folded.rows["\(section)/\($0)"] != nil }) else { continue }
        folded.rows[key] = nil
        folded.aside[key] = value
    }
    folded.unmatched.sort()
    return folded
}

/// The same for a sweep's sections, each a heading over its rows.
func foldStatsSections(_ sections: [String: [String: String]]) -> (sections: [String: [String: String]], names: FoldedNames) {
    var flat: [String: String] = [:]
    for (name, rows) in sections { for (label, value) in rows { flat["\(name)/\(label)"] = value } }
    let folded = foldStatsNames(flat)
    var back: [String: [String: String]] = [:]
    for (key, value) in folded.rows {
        let (section, label) = statsKeyParts(key)
        back[section, default: [:]][label] = value
    }
    return (back, folded)
}

extension StatsReading {
    /// The rows beside the counts, under the catalog's names.
    var foldedMore: FoldedNames { foldStatsNames(more, counted: texts) }
}

// MARK: - The count a capture closes with

struct NameTally: Sendable {
    var folded = 0
    var unmatched = 0
    var unplaced = 0
    var flagged = 0
    var aside = 0
    var misread = 0
    var badFigures = 0
    /// "as read → catalog" and how often; names left as read, and how often.
    var renames: [String: Int] = [:]
    var leftAsRead: [String: Int] = [:]

    mutating func add(_ names: FoldedNames) {
        folded += names.renamed.count
        unmatched += names.unmatched.count
        unplaced += names.unplaced.count
        flagged += names.flagged.count
        aside += names.aside.count
        misread += names.misread.count
        badFigures += names.badFigures.count
        for (from, to) in names.renamed { renames["\(from) → \(to)", default: 0] += 1 }
        for key in names.flagged { renames["\(key) → (set aside: its figure differs from the real row's)", default: 0] += 1 }
        for key in names.unmatched { leftAsRead[key, default: 0] += 1 }
        for key in names.unplaced { leftAsRead[key, default: 0] += 1 }
    }

    mutating func add(_ other: NameTally) {
        folded += other.folded; unmatched += other.unmatched; unplaced += other.unplaced; flagged += other.flagged; aside += other.aside; misread += other.misread; badFigures += other.badFigures
        renames.merge(other.renames, uniquingKeysWith: +)
        leftAsRead.merge(other.leftAsRead, uniquingKeysWith: +)
    }

    /// One line, or none when every name was the game's own.
    var line: String? {
        guard folded + unmatched + unplaced + flagged > 0 else { return nil }
        return "STATS names folded onto the game's own: \(folded). Left as read: \(unmatched) unmatched, \(unplaced) with no section"
            + (flagged > 0 ? ", \(flagged) misread copies of a row read right (figures differ)" : "")
            + (aside > 0 ? ". Set apart from the rows, as read: \(aside)." : ".")
    }
}

/// What was folded in the rows and sweeps this run wrote.
let namesTally = Mutex(NameTally())

/// The fields a line carries beside its rows when any name was changed, flagged or set aside.
func nameFields(_ names: FoldedNames, raw: String, flagged: String, aside: String) -> [String: Any] {
    var fields: [String: Any] = [:]
    if !names.renamed.isEmpty { fields[raw] = names.renamed }
    if !names.flagged.isEmpty { fields[flagged] = names.flagged.sorted() }
    if !names.aside.isEmpty { fields[aside] = names.aside }
    return fields
}

// MARK: - Mending a finished run
//
// --fold-names <dir> reads a run's readings.jsonl and stats-sections.jsonl and writes them
// again with the names folded, as readings.folded.jsonl and stats-sections.folded.jsonl beside
// them. The originals are never written to. A line with nothing to change is copied as it is.

/// One line of readings.jsonl with its `statsMore` folded; nil when it needs no change.
func foldReadingLine(_ line: String, tally: inout NameTally) -> String? {
    guard line.contains("\"statsMore\""), let data = line.data(using: .utf8),
          var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let more = object["statsMore"] as? [String: String] else { return nil }
    let names = foldStatsNames(more, counted: object["stats"] as? [String: String] ?? [:])
    tally.add(names)
    guard names.rows != more || !names.flagged.isEmpty || !names.aside.isEmpty else { return nil }
    object["statsMore"] = names.rows
    // A line folded before keeps what it already says was read.
    let earlier = object["statsMoreRaw"] as? [String: String] ?? [:]
    for (name, value) in nameFields(names, raw: "statsMoreRaw", flagged: "statsMoreFlagged", aside: "statsMoreAside") { object[name] = value }
    if !earlier.isEmpty { object["statsMoreRaw"] = earlier.merging(names.renamed) { first, _ in first } }
    return jsonText(object)
}

/// One line of stats-sections.jsonl with its sections folded; nil when it needs no change.
func foldSweepLine(_ line: String, tally: inout NameTally) -> String? {
    guard let data = line.data(using: .utf8), var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let sections = object["sections"] as? [String: [String: String]] else { return nil }
    let (back, names) = foldStatsSections(sections)
    tally.add(names)
    guard back != sections || !names.flagged.isEmpty || !names.aside.isEmpty else { return nil }
    object["sections"] = back
    let earlier = object["sectionsRaw"] as? [String: String] ?? [:]
    for (name, value) in nameFields(names, raw: "sectionsRaw", flagged: "sectionsFlagged", aside: "sectionsAside") { object[name] = value }
    if !earlier.isEmpty { object["sectionsRaw"] = earlier.merging(names.renamed) { first, _ in first } }
    return jsonText(object)
}

private func jsonText(_ object: [String: Any]) -> String? {
    (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
}

/// Folds one run folder's two files. Returns what it did, or nil when the folder has neither.
func foldRun(_ folder: String, dryRun: Bool) -> (tally: NameTally, lines: Int, changed: Int, written: [String])? {
    var tally = NameTally()
    var lines = 0, changed = 0
    var written: [String] = []
    var any = false
    let files: [(name: String, fold: (String, inout NameTally) -> String?)] = [("readings", foldReadingLine), ("stats-sections", foldSweepLine)]
    for file in files {
        guard let text = try? String(contentsOfFile: "\(folder)/\(file.name).jsonl", encoding: .utf8) else { continue }
        any = true
        var out: [String] = []
        var changedHere = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            lines += 1
            if let mended = file.fold(String(line), &tally) { out.append(mended); changedHere += 1 } else { out.append(String(line)) }
        }
        changed += changedHere
        guard changedHere > 0, !dryRun else { continue }
        let path = "\(folder)/\(file.name).folded.jsonl"
        do {
            try (out.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            written.append(path)
        } catch {
            print(warning("could not write \(path): \(error.localizedDescription)"))
        }
    }
    return any ? (tally, lines, changed, written) : nil
}

/// --fold-names: a run's folder, or a folder of runs.
func foldNamesCommand(_ path: String, dryRun: Bool) {
    let manager = FileManager.default
    var folders = [path]
    if !manager.fileExists(atPath: "\(path)/readings.jsonl"), !manager.fileExists(atPath: "\(path)/stats-sections.jsonl") {
        folders = ((try? manager.contentsOfDirectory(atPath: path)) ?? []).sorted().map { "\(path)/\($0)" }
    }
    var all = NameTally()
    var runs = 0, runsChanged = 0, lines = 0, changed = 0
    for folder in folders {
        guard let run = foldRun(folder, dryRun: dryRun) else { continue }
        runs += 1
        lines += run.lines
        changed += run.changed
        all.add(run.tally)
        guard run.changed > 0 else { continue }
        runsChanged += 1
        print("\((folder as NSString).lastPathComponent)  \(run.changed) line\(run.changed == 1 ? "" : "s") changed: \(run.tally.folded) names folded, "
            + "\(run.tally.flagged) misread copies, \(run.tally.unmatched) unmatched, \(run.tally.unplaced) with no section, \(run.tally.aside) set aside"
            + (dryRun ? "" : run.written.isEmpty ? "" : "  → " + run.written.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")))
    }
    guard runs > 0 else { fail("no readings.jsonl or stats-sections.jsonl in \(path), or in the folders under it.") }
    print("")
    print(paint("Names folded", .bold))
    for (name, count) in all.renames.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) { print(String(format: "%7d  ", count) + name) }
    if !all.leftAsRead.isEmpty {
        print(paint("Left as read", .bold))
        for (name, count) in all.leftAsRead.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) { print(String(format: "%7d  ", count) + name) }
    }
    print("")
    print("\(runs) run\(runs == 1 ? "" : "s"), \(lines) lines: \(changed) lines in \(runsChanged) run\(runsChanged == 1 ? "" : "s") \(dryRun ? "would change" : "changed").")
    print("Names folded: \(all.folded). Misread copies of a row read right, figures differing: \(all.flagged). Unmatched: \(all.unmatched). With no section: \(all.unplaced). Set apart from the rows: \(all.aside).")
    print("Misread names whose figure is no form the list writes (reported, not mended): \(all.badFigures) of \(all.misread) misread names.")
    print(dryRun ? "A dry run: nothing was written." : "Written beside the originals as readings.folded.jsonl and stats-sections.folded.jsonl. The originals are as they were.")
}
