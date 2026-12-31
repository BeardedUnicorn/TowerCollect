// What the dashboard shows. The capture loop hands it one record per wave and one per STATS
// reading; everything else here (gains, ratios, shares, events) is worked out from those, for
// display only. Nothing in this file is written to the data files.

import Foundation
import Observation

/// The enemy types that share the ordinary spawn draw, in the panel's order.
let ordinaryTypes = ["Basic", "Fast", "Tank", "Ranged", "Protector"]
/// The four of them every battle has from its first wave: the ones with a row and a column of their own.
let mainTypes = ["Basic", "Fast", "Tank", "Ranged"]
/// The elites share one chance and the fleets another, as WAVE INFO names them.
let eliteTypes = ["Vampire", "Scatter", "Ray"]
let fleetTypes = ["Saboteur", "Commander", "Overcharge"]
let chanceGroups: [(label: String, names: [String])] = [("elites", eliteTypes), ("fleets", fleetTypes)]
/// The STATS tab's rows under the four main types, as it names them (its elites are plural).
let rarerStatRows = ["Boss", "Protector", "Vampires", "Rays", "Scatters", "Saboteur", "Commander", "Overcharge"]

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
    /// False where the panel did not show the two skip counters (`Reading.skipsNotShown`).
    var skipsShown = true
    var activeEnemies: Int? = nil
    /// The whole table as written: name to chance, health, attack, speed, mass.
    var table: [String: [String]] = [:]
    var complete = true
    /// "glyph" or "vote".
    var reader = "glyph"
    var at = Date()

    /// The two skip counters as the dashboard writes them: a figure, "?" for one not read, or the
    /// panel not showing them.
    func skipText(_ value: Int?) -> String { skipsShown ? value.map(String.init) ?? "?" : "not shown" }
    // How the capture itself went for this wave. Nil where a run did not record it.
    /// Seconds the driver was away from WAVE INFO on its visit to STATS.
    var visitSeconds: Double? = nil
    /// Seconds from the wave's screenshot to its row being written.
    var readSeconds: Double? = nil
    /// Drawings the matcher had learned in the run by the time this wave was written.
    var learned: Int? = nil
    /// The wave the game's header showed, when the panel was a wave behind it (a stale panel).
    var stale: Int? = nil
    /// Whether the wave is a tournament's.
    var tournament = false
    /// How long the wave lasted, with the game running. Nil where a run did not record it.
    var seconds: Double? = nil
    /// Wave numbers the title jumped over to reach this wave: the game never showed them (its
    /// Wave Skip card). Nil where a run did not record it.
    var skippedBefore: Int? = nil
    /// The battle of the run the row says it is of (`rowBattle`), where a run read back has it: a battle that
    /// began at no lower a wave than the last ended at is told by this alone.
    var battle: Int? = nil
    /// Wave numbers the title was found past when the driver came back to it (from the upgrade
    /// panel, a sweep, a gem): skipped, or played unseen.
    var unseenBefore: Int? = nil
    /// Waves after this one the tool passed over (`WavePass`): its length, its cash and its count
    /// cover them too.
    var passedOver: Int? = nil
    /// The cash and the coins at the wave's last reading of the top left (Cash.swift), as
    /// written and as numbers. Nil where a run did not record them.
    var cashText: String? = nil
    var cash: Double? = nil
    var coinsText: String? = nil
    var coins: Double? = nil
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
    /// Whether the count was read as the wave ended (the tool dwelling on STATS), and so includes
    /// that wave's enemies; false for one read as the wave began.
    var atEnd = false
    /// Waves after `wave` the count covers too: those the tool passed over (`WavePass`).
    var passedOver = 0
    /// The last wave the count covers.
    var lastWave: Int { max(wave + passedOver, passedLast ?? 0) }
    /// The last wave passed over, as the tile said it, where it was kept.
    var passedLast: Int? = nil
    /// The other sections' rows on the same screenshot, by "Section/Label", as written
    /// ("Coins/Coins Earned": "691.84M"). Not checked against anything.
    var more: [String: String] = [:]

    /// A row for showing: as the tab wrote it when it abbreviated ("1.31M", which has no more
    /// digits to give), and with its thousands marked when it is a whole number.
    func shown(_ name: String) -> String? { texts[name] ?? counts[name].map(grouped) }

    /// Takes one row as the tab wrote it. A whole number is a count; so is one the game
    /// abbreviates ("1.31M"), which is also kept as written for the panels that show it so. (An
    /// abbreviated total was once not a count at all, and its complete reading an incomplete one.)
    mutating func take(_ name: String, _ text: String) {
        if let value = panelAmount(text) { counts[name] = value }
        if firstMatch(#"^\d+$"#, in: text) == nil { texts[name] = text }
    }
}

/// A line of the log, as the dashboard keeps it.
struct LogLine: Sendable, Identifiable {
    enum Kind: Sendable { case wave, vote, learned, warning, problem, note }
    var id: Int
    var text: String
    var kind: Kind
    /// Said of every wave or every buy: the apps set it back, so that the news among such lines is seen.
    var routine = false

    /// A line without the time it may lead with ("01:59:43  ! …").
    static func said(_ line: String) -> String {
        line.replacingOccurrences(of: #"^\s*\d\d:\d\d:\d\d(\.\d+)?\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Whether a line, or an event's words, is the capture's routine: what it does with every wave (its films of
    /// STATS, a card's level, what it buys, the export kept) and how well it read. Told from the line, as its
    /// kind is, so that a run recorded before reads the same. (Until 2026-12-24 the apps told it, each by a
    /// pattern of its own: `blocks/plain.ts`.)
    static func routine(of line: String) -> Bool {
        firstMatch(#"^(STATS swept|STATS incomplete|STATS is being|ROUND STATS read|[Rr]ound stats:|ⓘ|▲|♥|⇩|next: )|incomplete read$| \+\d+ of \d+ → |STATS list: retired|film of STATS|filmed sweep|sweep of (the )?STATS|window came forward"#, in: said(line)) != nil
    }

    /// Whether a line is for the terminal alone: which key stops the run, gives a wait up or carries a pause on, and
    /// (since 2026-12-24) where the run writes, said as it starts. It is printed, and kept in capture.log, and the
    /// apps are not sent it: they have a button for each, and the folder is said once as the run stops.
    static func terminalOnly(_ line: String) -> Bool {
        firstMatch(#"Ctrl-C|^(q|to stop|writing to)\b|\((q|u) to (give up|carry on)"#, in: said(line)) != nil
    }

    /// What a line is, from how the tool writes it.
    static func kind(of line: String) -> Kind {
        let text = said(line)
        if text.hasPrefix("+") || text.contains("matcher learned") { return .learned }
        if text.hasPrefix("·") { return .vote }
        if text.hasPrefix("✗") || text.contains("incomplete read") && !text.hasPrefix("T") { return .problem }
        if text.hasPrefix("!") { return .warning }
        if text.range(of: #"^T\d+ W\s*\d+"#, options: .regularExpression) != nil { return .wave }
        return .note
    }
}

struct EventRecord: Sendable, Identifiable {
    /// `game` is something that happened in the game or to the run (a gem claimed, a battle
    /// ended, a film of STATS), as events.jsonl has it.
    enum Kind: Sendable { case change, warning, problem, note, game }
    var id: Int
    var wave: Int?
    var text: String
    var kind: Kind
    var routine = false
}

/// One pass through the whole STATS list: every section's rows as written.
struct SweepRecord: Sendable {
    var wave: Int?
    /// When the pass was made.
    var at: Date? = nil
    var sections: [(name: String, rows: [(label: String, value: String)])]

    /// From a line of stats-sections.jsonl, or the same object as a capture has it. Battle
    /// Report leads; the file keeps no order, so the rest are by name.
    init(wave: Int?, sections: [String: [String: String]]) {
        self.wave = wave
        self.sections = sections.keys.sorted { ($0 == "Battle Report" ? "" : $0) < ($1 == "Battle Report" ? "" : $1) }
            .map { name in (name, sections[name]!.sorted { $0.key.lowercased() < $1.key.lowercased() }.map { ($0.key, $0.value) }) }
    }

    func value(_ section: String, _ label: String) -> String? {
        sections.first { $0.name == section }?.rows.first { $0.label == label }?.value
    }
}

/// A line of events.jsonl, as far as the dashboard shows it.
struct GameEvent: Sendable {
    var text: String
    var wave: Int?
    var kind: EventRecord.Kind = .game
    /// Gems the event added, and the count it left.
    var gems = 0
    var gemsNow: Int? = nil
}

/// The wave in a title as the driver keeps it ("Tier7-Wave743").
func titleWave(_ title: String?) -> Int? {
    title.flatMap { firstMatch(#"Wave\s*(\d+)"#, in: $0) }.flatMap { Int($0[1]) }
}

/// Why Demon Mode or Nuke was tapped, as an event says it: ": boss due at wave 32". The figures the reason
/// was worked out from stand in brackets after it, and are left to the run's log. Nothing where none was kept.
private func tapReasonSaid(_ fields: [String: Any]) -> String {
    guard let reason = (fields["reason"] as? String)?.components(separatedBy: " (").first, !reason.isEmpty else { return "" }
    return ": " + reason
}

/// What the dashboard says of an event, or nil for one it leaves to the files: the screen
/// changing and a look for gems that found none are most of the lines and none of the news.
func gameEvent(_ kind: String, _ fields: [String: Any]) -> GameEvent? {
    let wave = fields["wave"] as? Int ?? titleWave(fields["title"] as? String)
    func gems() -> (gained: Int, now: Int?) {
        let after = fields["gemsAfter"] as? Int
        return (gemsPaid(kind, claimed: fields["claimed"] as? Int, before: fields["gemsBefore"] as? Int, after: after) ?? 0, after)
    }
    switch kind {
    case "battleEnded":
        let by = fields["by"] as? String
        var text = (by == "TOURNAMENT STATS" ? "The tournament battle ended" : "The battle ended") + ((fields["wave"] as? Int).map { " at wave \($0)" } ?? "")
        if let set = fields["endWave"] as? Int { text += " (it was to end at wave \(set))" }
        else if let killer = fields["killedBy"] as? String, !killer.isEmpty { text += ", killed by \(killer)" }
        else if let by = by, by != "GAME STATS", by != "TOURNAMENT STATS" { text += " (\(by))" }
        if let league = fields["league"] as? String { text += " (\(league) League" + ((fields["rank"] as? Int).map { ", rank \($0)" } ?? "") + ")" }
        return GameEvent(text: text, wave: wave)
    case "tournamentRank":
        return (fields["rank"] as? Int).map { GameEvent(text: "The tournament rank is \($0)", wave: wave) }
    case "upgradeInfo":
        let details = (fields["details"] as? [[String: String]] ?? []).compactMap { row in row["label"].map { $0 + (row["value"].map { " \($0)" } ?? "") } }
        return GameEvent(text: "ⓘ " + ((fields["stat"] ?? fields["name"]) as? String ?? "An upgrade") + ": "
                         + ((fields["level"] as? Int).map { "level \($0)" } ?? "level not read") + ((fields["maxLevel"] as? Int).map { " of \($0)" } ?? "")
                         + (details.isEmpty ? "" : " (" + details.joined(separator: ", ") + ")"), wave: wave)
    case "adGems":
        let (gained, now) = gems()
        let claimed = fields["claimed"] as? Int ?? 0
        return GameEvent(text: "◆ " + (gained > 0 ? "+\(gained) gems" : "\(claimed) claimed") + " from the ad gems" + (now.map { " (\($0) now)" } ?? ""),
                         wave: wave, gems: gained, gemsNow: now)
    case "floatingGem":
        guard fields["found"] as? Bool ?? true else { return nil }
        let (gained, now) = gems()
        return GameEvent(text: "◆ A floating gem" + (gained > 0 ? ": +\(gained) gems" : "") + (now.map { " (\($0) now)" } ?? ""), wave: wave, gems: gained, gemsNow: now)
    case "statsSweep":
        let rows = fields["rows"] as? Int, seconds = fields["seconds"] as? Double
        return GameEvent(text: "STATS swept" + (rows.map { ": \($0) rows" } ?? "") + (seconds.map { String(format: " in %.0f s", $0) } ?? ""), wave: wave)
    case "stallCheck":
        return GameEvent(text: "No new wave for a while: checked the screen" + ((fields["screen"] as? String).map { " (\($0))" } ?? ""), wave: wave, kind: .warning)
    case "upgradeVisit":
        guard let levels = fields["levels"] as? Int, levels > 0 else { return nil }
        let cost = fields["cost"] as? Double ?? 0
        return GameEvent(text: "▲ \(levels) upgrade level\(levels == 1 ? "" : "s") bought" + (cost > 0 ? " for $\(abbreviated(cost))" : ""), wave: wave)
    case "roundStats":
        guard let rows = fields["rows"] as? Int, rows > 0 else { return nil }
        let report = (fields["sections"] as? [String: [String: String]])?["Battle Report"] ?? [:]
        let said = ["Coins Earned", "Cells Earned", "Real Time"].compactMap { name in report[name].flatMap { $0.isEmpty ? nil : "\(name.lowercased()) \($0)" } }
        let unread = (fields["misread"] as? [String: String])?.count ?? 0
        return GameEvent(text: "ROUND STATS read: \(rows) rows" + (said.isEmpty ? "" : " (" + said.joined(separator: ", ") + ")")
                         + (unread == 0 ? "" : ", \(unread) figure\(unread == 1 ? "" : "s") left unread"), wave: wave)
    case "perkBar":
        if fields["start"] as? Bool == true {
            return GameEvent(text: "✦ The battle was met part way" + ((fields["next"] as? Int).map { ": the next perk comes at wave \($0)" } ?? ""), wave: wave)
        }
        let taken = fields["taken"] as? Int ?? 0, all = fields["fromStart"] as? Bool ?? false
        return GameEvent(text: "✦ Perk " + (all ? "\(taken)" : "(\(taken) seen)") + " taken" + ((fields["next"] as? Int).map { ": the next comes at wave \($0)" } ?? ""), wave: wave)
    case "perkWaiting":
        return GameEvent(text: "✦ A perk waits to be picked: the bar says New Perk", wave: wave)
    case "perkChoice":
        let picked = fields["picked"] as? Int ?? 0, waited = Int(fields["waited"] as? Double ?? 0)
        return GameEvent(text: picked > 0 ? "✦ \(picked) perk\(picked == 1 ? "" : "s") picked by the player after \(waited) s" : "No perk was picked in \(waited) s", wave: wave, kind: picked > 0 ? .game : .warning)
    case "perks":
        guard let kinds = fields["distinct"] as? Int, kinds > 0 else { return nil }
        let new = (fields["new"] as? [[String: Any]] ?? []).compactMap { $0["raw"] as? String ?? $0["perk"] as? String }
        return GameEvent(text: "✦ Perks: \(kinds) kind\(kinds == 1 ? "" : "s") listed" + (new.isEmpty ? "" : "; new: " + new.joined(separator: "; ") + ((fields["autoPick"] as? Bool).map { $0 ? ", taken by the game" : ", taken by the player" } ?? "")), wave: wave)
    case "tournament":
        return GameEvent(text: "🏆 A tournament battle" + ((fields["tier"] as? String).map { " (Tier \($0))" } ?? "") + ": no perks; the bar is the heat's", wave: wave)
    case "heatBar":
        guard fields["start"] as? Bool != true else { return nil }
        return GameEvent(text: "🔥 The heat stepped up" + ((fields["next"] as? Int).map { ": the next step is at wave \($0)" } ?? ""), wave: wave)
    case "tournamentHeat":
        guard fields["opened"] as? Bool != false else { return GameEvent(text: "The bar did not open the heat", wave: wave, kind: .warning) }
        func rows(_ key: String, _ figure: String) -> [String] {
            (fields[key] as? [[String: Any]] ?? []).map { row in (row["name"] as? String ?? "?") + ((row[figure] as? Int).map { " \($0)" } ?? "") }
        }
        let changed = (fields["changed"] as? [[String: Any]] ?? []).map { row -> String in
            (row["name"] as? String ?? "?") + ((row["was"] as? Int).map { " \($0) →" } ?? "") + ((row["level"] as? Int).map { " \($0)" } ?? "")
        }
        var parts: [String] = []
        if fields["heat"] != nil { parts.append("Heat: " + (changed.isEmpty ? "no change" : changed.joined(separator: "; "))) }
        if fields["overheat"] != nil { parts.append("Overheat: " + rows("overheat", "wave").map { $0.replacingOccurrences(of: #" (\d+)$"#, with: " from wave $1", options: .regularExpression) }.joined(separator: "; ")) }
        return GameEvent(text: "🔥 " + (parts.isEmpty ? "The heat modal: nothing read" : parts.joined(separator: ". ")), wave: wave, kind: fields["closed"] as? Bool == false ? .warning : .game)
    case "deathDefy":
        return GameEvent(text: "🍀 Death Defy turned a hit away (\(ordinal(fields["count"] as? Int ?? 1)) this battle)", wave: wave)
    case "energyShieldHit":
        return GameEvent(text: "🛡️ The Energy Shield took a hit (\(ordinal(fields["count"] as? Int ?? 1)) this battle)", wave: wave)
    case "lifeSaves":
        // The usual account's says nothing: only an order of the player's own, or a button the game presses.
        var parts: [String] = []
        if fields["orderIsDefault"] as? Bool == false, let order = fields["order"] as? [String] { parts.append("taken in the order " + order.joined(separator: ", ")) }
        if let owned = fields["automations"] as? [String], !owned.isEmpty { parts.append("the game presses for " + owned.joined(separator: " and ")) }
        return parts.isEmpty ? nil : GameEvent(text: "Life saves: " + parts.joined(separator: "; "), wave: wave)
    case "secondWind", "demonMode", "nuke":
        let count = fields["count"] as? Int ?? 1
        let name = kind == "secondWind" ? "💨 Second Wind" : kind == "nuke" ? "☢️ Nuke" : "😈 Demon Mode"
        if fields["beforeWatching"] as? Bool == true { return GameEvent(text: "\(name) had fired before the capture was watching (\(count))", wave: wave) }
        return GameEvent(text: "\(name) fired (\(ordinal(count)) this battle)" + (fields["byTool"] as? Bool == true ? ", tapped by the capture" : ""), wave: wave)
    case "demonModeTap":
        guard fields["tapped"] as? Bool == true else { return GameEvent(text: "😈 No Demon Mode button on three looks: given up for this Second Wind", wave: wave, kind: .warning) }
        return GameEvent(text: "😈 Demon Mode tapped" + tapReasonSaid(fields) + (fields["buttonAfter"] as? String == "enabled" ? ". Its button still shows" : ""), wave: wave)
    case "nukeTap":
        return GameEvent(text: "☢️ Nuke tapped" + tapReasonSaid(fields) + (fields["buttonAfter"] as? String == "ready" ? ". Its button still shows" : ""), wave: wave)
    case "barrageTap":
        return GameEvent(text: "🚀 Missile Barrage tapped" + tapReasonSaid(fields) + (fields["buttonAfter"] as? String == "ready" ? ". Its button still shows" : ""), wave: wave)
    case "barrageOff":
        return GameEvent(text: "Missile Barrage at a boss is off: its lab is not researched", wave: wave)
    case "shieldHold":
        guard let what = fields["tap"] as? String else { return nil }
        return GameEvent(text: "🛡️ \(what) waits: the Energy Shield is ready to take the next hit", wave: wave)
    case "demonModeWaiting":
        return GameEvent(text: "😈 Demon Mode is due; its button is disabled, and is tapped once enabled", wave: wave)
    case "demonModeOff":
        let missing = (fields["missing"] as? [String] ?? []).joined(separator: " and no ")
        return GameEvent(text: "Demon Mode after Second Wind is off this battle: the card preset has no \(missing)", wave: wave)
    case "demonModeUnconfirmed":
        return GameEvent(text: "😈 Demon Mode was tapped, and STATS does not count it", wave: wave, kind: .warning)
    case "relaunched":
        let reason = fields["reason"] as? String
        let what = reason == "recognition" ? "Text recognition stopped: the capture was started again"
            : reason == "stalled" ? "The capture stopped answering and was started again" : "The capture crashed and was started again"
        return GameEvent(text: what + ((fields["count"] as? Int).map { " (\($0) so far)" } ?? ""), wave: wave, kind: .warning)
    case "presetNotSet":
        return GameEvent(text: "The \(fields["what"] as? String ?? "card") preset \(fields["preset"] as? String ?? "?") was not set: the one in use stays"
                         + ((fields["why"] as? String).flatMap { $0.isEmpty ? nil : ". \($0)" } ?? ""), wave: wave, kind: .warning)
    case "recogniserRestart":
        return GameEvent(text: "Text recognition failed for a minute: the capture ends, to be started again", wave: wave, kind: .warning)
    default:
        return nil
    }
}

/// A figure of the STATS list as a value, where it is one: "691.84M", "$28.40K", and the count
/// of "9442 [12.3%]". A time or anything else is nil.
func figureAmount(_ text: String) -> Double? {
    var figure = text
    if let bracket = figure.firstIndex(of: "[") { figure = String(figure[..<bracket]) }
    figure = figure.trimmingCharacters(in: .whitespaces)
    if figure.hasPrefix("$") { figure.removeFirst() }
    return panelAmount(figure)
}

/// How many enemies one wave added, from two STATS readings.
struct WaveGain: Sendable {
    var wave: Int
    var total: Double
    var parts: [String: Double]
    var spawnRate: Int?
}

enum RunStatus: Sendable { case starting, capturing, paused, stopping, stopped }

/// What one battle's graphs are drawn from: its waves, their counts, what each wave added, and
/// the passes through the whole STATS list. The model keeps one for every battle of the run, so
/// an earlier battle can be looked at again.
struct BattleSeries {
    var waves: [WaveRecord] = []
    var stats: [StatsRecord] = []
    var gains: [WaveGain] = []
    /// The passes, oldest first. A battle that has ended keeps only the ones its views read
    /// (the first, the one before the last, and the last with its misread names taken out):
    /// a pass is made every wave, and a day of battles kept whole is hundreds of megabytes.
    var sweeps: [SweepRecord] = []
    /// How many passes were let go when the battle ended.
    var sweepsLetGo = 0
    /// Set when the battle has ended and its passes have been thinned.
    var settled = false
}

/// One hundred waves of the run in figures, for the by-hundred-waves view.
struct HundredRow: Sendable {
    /// The first wave of the hundred (1, 101, …).
    var from: Int
    /// How many of its waves have an enemy count.
    var waves: Int
    /// The mean spawn rate over them.
    var rate: Double
    var added: Double
    /// Enemies added per unit of spawn rate.
    var ratio: Double?
    /// By ordinary type: its share of what was added, and the mean chance the panel gave it.
    var mix: [String: (seen: Double, panel: Double)]
}

@MainActor
@Observable
final class CaptureModel {
    /// A lean battle's note for the header (Collection.swift): nil when every wave is filmed.
    var collectNote: String? = nil
    // What the run is.
    var folder = ""
    var modeNote = ""
    var gameSpeed: Double? = nil
    var replaying = false
    /// A run read back whole to be looked at (--browse, or a run opened from the dashboard),
    /// which is not being played through as --replay's is.
    var browsing = false
    var status = RunStatus.starting
    /// Set by the capture thread once it has stood still for a pause (and paused the game, where
    /// it drives it); until then a pause asked for waits for the step under way to end.
    var pauseTaken = false
    var startedAt = Date()
    var now = Date()
    /// Set when the capture loop has ended; the dashboard closes when it sees this.
    var finished = false
    /// When the newest wave was taken, and how many readings in a row have been incomplete.
    var lastWaveAt: Date? = nil
    var incompleteRun = 0

    // What has been read.
    /// Every battle's series, the one in hand last (never empty).
    var series: [BattleSeries] = [BattleSeries()]
    /// The battle the views are of, when that is not the one in hand: its place in `series`.
    /// Set only by `withBattle`, for as long as its body runs; nothing is recorded meanwhile.
    private(set) var lens: Int? = nil
    /// The place in `series` of the battle the figures below are of.
    var shownIndex: Int { lens.map { min(max(0, $0), series.count - 1) } ?? series.count - 1 }
    /// Whether the battle the figures are of is the one in hand.
    var showsBattleInHand: Bool { shownIndex == series.count - 1 }

    /// The waves the views are of, when that is not every wave of the battle being shown: a
    /// slice of it, asked for by the Mac app's graphs. Set only by `withWaves`, for as long as its
    /// body runs; nothing is recorded meanwhile (the setters below are the whole battle's).
    private(set) var window: ClosedRange<Int>? = nil

    /// The waves, counts and gains of the battle being shown (the one in hand, unless
    /// `withBattle` says another; those of its waves in `window`, under `withWaves`), and its
    /// passes through the whole STATS list, oldest first.
    var waves: [WaveRecord] {
        get {
            let all = series[shownIndex].waves
            return window.map { range in all.filter { range.contains($0.wave) } } ?? all
        }
        _modify { yield &series[shownIndex].waves }
    }
    var stats: [StatsRecord] {
        get {
            let all = series[shownIndex].stats
            return window.map { range in all.filter { range.contains($0.wave) } } ?? all
        }
        _modify { yield &series[shownIndex].stats }
    }
    var gains: [WaveGain] {
        get {
            let all = series[shownIndex].gains
            return window.map { range in all.filter { range.contains($0.wave) } } ?? all
        }
        _modify { yield &series[shownIndex].gains }
    }
    var sweeps: [SweepRecord] {
        get { series[shownIndex].sweeps }
        _modify { yield &series[shownIndex].sweeps }
    }
    /// How many passes the battle being shown has had (an ended battle keeps only a few).
    var sweepCount: Int { series[shownIndex].sweeps.count + series[shownIndex].sweepsLetGo }

    /// Runs `body` with every figure of the model being of battle `id` (1 is the run's first)
    /// instead of the one in hand: the same views, of an earlier battle. Nil, or a battle the
    /// run has not had, is the battle in hand.
    func withBattle<T>(_ id: Int?, _ body: () -> T) -> T {
        let before = lens
        lens = id.flatMap { $0 >= 1 && $0 < series.count ? $0 - 1 : nil }
        defer { lens = before }
        return body()
    }

    /// Runs `body` with the model's waves, counts and gains being only those of the waves in
    /// `range`: the same views, of a part of the battle. Nil is all of it.
    func withWaves<T>(_ range: ClosedRange<Int>?, _ body: () -> T) -> T {
        let before = window
        window = range
        defer { window = before }
        return body()
    }

    /// A range of waves asked for (`from` and `to`, either of which may be left out), as it is
    /// drawn: held to the waves the battle being shown has, the right way round, and widened about
    /// its middle to `sliceLeastWaves` where it is narrower. Nil for none asked for, for a battle
    /// with too few waves to slice, for a range with none of the battle's waves in it, and for
    /// one that is the whole battle.
    func waveRange(from: Int?, to: Int?) -> ClosedRange<Int>? {
        guard from != nil || to != nil else { return nil }
        let all = series[shownIndex].waves.map { $0.wave }
        guard let first = all.min(), let last = all.max(), last - first + 1 > sliceLeastWaves else { return nil }
        // A range that has none of the battle's waves in it is of another battle (the one before
        // this, asked for again before the dashboard had let it go): all of this one is drawn.
        let asked = [from ?? first, to ?? last].sorted()
        guard asked[0] <= last, asked[1] >= first else { return nil }
        var low = min(max(asked[0], first), last), high = min(max(asked[1], first), last)
        if low > high { swap(&low, &high) }
        if high - low + 1 < sliceLeastWaves {
            low = max(first, min((low + high) / 2 - sliceLeastWaves / 2, last - sliceLeastWaves + 1))
            high = low + sliceLeastWaves - 1
        }
        return low <= first && high >= last ? nil : low...high
    }

    /// Called once with a capture's first wave, before it is recorded: the run's earlier folders
    /// are played in then, when this start of the tool carries a run on (RunLibrary.swift).
    /// Counts and passes that come before that wave wait for it, so they are recorded after
    /// what came before them.
    var beforeFirstWave: ((WaveRecord) -> Void)? = nil
    private var awaitsFirstWave: Bool { beforeFirstWave != nil && !replaying && battles.isEmpty && waves.isEmpty }
    /// Whether this start of the tool saw a battle begin before its first wave: a battle it met
    /// part way is the last folder's carried on, and one it saw begin is not.
    var sawBattleStart = false

    /// Counts and passes that came after a new battle began and before its first wave: they are
    /// that battle's, and wait here for its series to open. (Kept with the battle in hand they
    /// were its last pass and its last count, of a battle they were not made in.)
    private var held = BattleSeries()
    /// Gems the run has gained (ad gems and floating gems), and the count last seen.
    var gemsGained = 0
    var gemsNow: Int? = nil
    /// Which battle of the run the series above are of, and how many waves the battles before
    /// it had: a run that restarts battles has several.
    var battle: Int { shownIndex + 1 }
    var wavesBefore: Int { series[..<shownIndex].reduce(0) { $0 + $1.waves.count } }
    /// Set by a capture that has started a new battle: the next wave given is its first.
    var newBattleNext = false
    /// When it was set: a pass filmed before that is the battle before's, however late it is read (`record`).
    private var newBattleSince: Date? = nil
    func battleBegins(at: Date = Date()) {
        newBattleNext = true
        newBattleSince = at
    }

    /// Every run there is, as the link last told it (RunLibrary.swift): the strip at the top and
    /// the All runs view are drawn from it. Nil where no library is kept (a test, a plain log).
    var runsKnown: RunsKnown? = nil

    // What the run has done beside reading waves (DashboardData.swift).
    /// Every battle of the run, the one in hand last.
    var battles: [BattleSummary] = []
    /// Copies of the game's export taken before the wave that says which battle they are of.
    var exportsAhead: [String] = []
    /// The card preset said before the next battle's first wave: that battle's, once it has one.
    var cardsAhead: String? = nil
    /// The copies of the export the Cards and Perks view has read, by path (CardsView.swift).
    var exportCache: [String: GameExport] = [:]
    /// The catalogs the view names cards and perks by: cards.json's and perks.json's (a test gives its own).
    var cardNames: CardCatalog? = cardCatalog
    var perkNames: PerkCatalog? = dashPerkCatalog
    /// What the run has bought, gained and paused for, and the same for each battle of it (in
    /// step with `series`). The figures below are the run's, as they have always been, unless an
    /// earlier battle is being shown: then they are that battle's own.
    var runTallies = Tallies()
    var battleTallies: [Tallies] = [Tallies()]
    private var shownTallies: Tallies { showsBattleInHand ? runTallies : battleTallies[min(shownIndex, battleTallies.count - 1)] }
    var upgrades: UpgradeTally {
        get { shownTallies.upgrades }
        set { runTallies.upgrades = newValue }
    }
    var gemLog: GemTally { shownTallies.gemLog }
    var pauses: PauseTally { shownTallies.pauses }
    /// What the driver will do next, as it last said.
    var next = NextDue()
    /// The cash and the coins as the top left of the screen last showed them (Cash.swift). In a
    /// replay, each wave's as its row has them.
    var hud = LiveHud()
    /// The cash and coins of the battle being shown: an earlier battle's are its last row's.
    var shownHud: LiveHud {
        guard !showsBattleInHand, let wave = waves.last else { return hud }
        return LiveHud(cash: wave.cash, cashText: wave.cashText, coins: wave.coins, coinsText: wave.coinsText, cashAt: wave.at, wave: wave.wave)
    }
    var relaunches = 0
    /// The game's own count of the waves its Wave Skip card skipped, as the last sweep read it.
    var gameSkipped: String? { shownTallies.gameSkipped }
    /// The rows the run's sweeps have had ("Section/Label"), and how many sweeps there have been.
    var knownRows: [String: Int] = [:]
    var sweepsInRun = 0
    /// Which enemy type the Wave Info values page is of, and which section the Trends page.
    var infoType = 0
    var trendSection = 0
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
    /// Drawings a vote has named once, waiting for a second sighting before they are learned.
    var waiting = 0
    /// Times a complete vote read a drawing as one character where the matcher, closely, reads another.
    var disputed = 0
    /// Screenshots taken and not yet read (the readers work apart from the capture).
    var readingBehind = 0

    // The log, as written to capture.log.
    var logLines: [LogLine] = []
    /// How many lines are kept. A capture keeps the last thousand; a replay keeps the run's whole log.
    var logLimit = 1000
    private var nextLogLine = 0

    func log(_ line: String) {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty, !LogLine.terminalOnly(line) else { return }
        let entry = LogLine(id: nextLogLine, text: line, kind: LogLine.kind(of: line), routine: LogLine.routine(of: line))
        logLines.append(entry)
        nextLogLine += 1
        if logLines.count > logLimit { logLines.removeFirst(logLines.count - logLimit) }
    }

    /// The view the dashboard opens on, as a `DashView`'s number: the first that has data, which
    /// is enemies per wave when STATS is being read and the spawn chances when it is not.
    var defaultView: Int { stats.isEmpty && !waves.isEmpty ? DashView.chances.rawValue : 0 }

    /// The names whose value changed in the newest wave, so the panel can light them up.
    var changedNow: Set<String> = []
    /// The same, for the panel: nothing has just changed in a battle that is over.
    var litNow: Set<String> { showsBattleInHand ? changedNow : [] }

    private var nextEvent = 0

    var latest: WaveRecord? { waves.last }
    var latestStats: StatsRecord? { stats.last { $0.complete } }

    func addEvent(_ text: String, wave: Int? = nil, kind: EventRecord.Kind) {
        events.append(EventRecord(id: nextEvent, wave: wave, text: text, kind: kind, routine: LogLine.routine(of: text)))
        nextEvent += 1
        if events.count > 400 { events.removeFirst(events.count - 400) }
    }

    /// A line the tool printed. Before the first wave these are the set-up checklist; afterwards
    /// only the ones that need attention are kept, as events.
    func note(_ line: String) {
        // A line may lead with the time it was written ("01:59:43  ! …").
        let text = LogLine.said(line)
        guard !text.isEmpty, !LogLine.terminalOnly(line) else { return }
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

    /// A wave and its count, in the order that suits when the count was read.
    func record(_ wave: WaveRecord, stats: StatsRecord?) {
        // A count read as a new battle's first wave began is that battle's.
        if let stats = stats, !stats.atEnd {
            if beginsBattle(wave) { held.stats.append(stats) } else { record(stats) }
        }
        record(wave)
        // A count read as the wave ended is the wave's own: the wave is recorded first, so its
        // spawn rate is there to set against what it added.
        if let stats = stats, stats.atEnd { record(stats) }
    }

    /// The wave with the tier it is of. A tournament is one battle on one tier: a wave of it read
    /// as another's, no lower than the last (the Tier 5+ of 2026-12-08 ended on a wave read as Tier
    /// 7), is that battle's still.
    private func settled(_ wave: WaveRecord) -> WaveRecord {
        guard let previous = waves.last, previous.tournament, wave.tournament, wave.wave >= previous.wave else { return wave }
        var wave = wave
        wave.tier = previous.tier
        return wave
    }

    /// Whether a wave, recorded now, would open a new battle (as `record(_ wave:)` decides it).
    private func beginsBattle(_ wave: WaveRecord) -> Bool {
        let wave = newBattleNext ? wave : settled(wave)
        guard let previous = waves.last else { return false }
        let fresh = newBattleNext || (replaying && (wave.wave < previous.wave || wave.tier != previous.tier))
        if !fresh, shownAlready(wave) != nil { return false }
        return fresh || wave.wave < previous.wave || wave.tier != previous.tier
    }

    /// The battle in hand has ended: its passes are thinned to the ones its views read.
    private func settleBattleInHand() {
        let index = series.count - 1
        guard !series[index].settled else { return }
        let all = series[index].sweeps, put = latestSweep
        series[index].settled = true
        guard let last = put, all.count > 1 else { return }
        let kept = all.count > 2 ? [all[0], all[all.count - 2], last] : [all[0], last]
        series[index].sweepsLetGo += all.count - kept.count
        series[index].sweeps = kept
    }

    func record(_ wave: WaveRecord) {
        precondition(lens == nil, "nothing is recorded while an earlier battle is being shown")
        if let hook = beforeFirstWave, !replaying {
            beforeFirstWave = nil
            // What waits for this wave is set aside while the earlier folders are played in:
            // it came after them, and is recorded after them.
            let waiting = held
            held = BattleSeries()
            hook(wave)
            held = waiting
        }
        if status == .starting { status = .capturing }
        // A replay has the cash and coins only from the rows; a capture has them as they are read.
        if replaying, wave.cash != nil || wave.coins != nil {
            hud = LiveHud(cash: wave.cash ?? hud.cash, cashText: wave.cashText ?? hud.cashText, coins: wave.coins ?? hud.coins,
                          coinsText: wave.coinsText ?? hud.coinsText, cashAt: wave.at, wave: wave.wave)
        }
        // A wave that is already there, a little way back, is being given again with its count:
        // it takes its place, and is not a new wave.
        // Unless a new battle is known to have begun. Its waves start at 1 again, and after a
        // battle that began at 1 too they were once taken for that battle's waves given again:
        // each took the old wave's place, and the graphs were of two battles in one. A capture
        // says so when it starts a battle (`battleBegins`); a run read back from its file has
        // every wave once, so there a lower wave can only be a new battle.
        let wave = newBattleNext ? wave : settled(wave)
        // (Or a row that says a later battle than the last: the rows' own count, which History goes by too
        // (`digestFolder`). Without it the two battles of 2026-12-16 13:21, the first ended at wave 1 and the next
        // first read at wave 2, were two in History and one in the run opened from it; until 2026-12-27.)
        let later = waves.last.map { last in wave.battle.flatMap { number in last.battle.map { number > $0 } } ?? false } ?? false
        let fresh = newBattleNext || (replaying && ((waves.last.map { wave.wave < $0.wave || wave.tier != $0.tier } ?? false) || later))
        newBattleNext = false
        if !fresh, let index = shownAlready(wave) {
            let old = waves[index]
            if !old.complete { incompleteWaves -= 1 }
            if !wave.complete { incompleteWaves += 1 }
            if old.reader == "glyph" { waveByGlyph -= 1 } else { waveByVote -= 1 }
            if wave.reader == "glyph" { waveByGlyph += 1 } else { waveByVote += 1 }
            if !old.complete, wave.complete { incompleteRun = 0 }
            waves[index] = wave
            noteBattle(wave, fresh: false)
            return
        }
        changedNow = []
        var began = waves.isEmpty
        if let previous = waves.last, fresh || wave.wave < previous.wave || wave.tier != previous.tier {
            began = true
            // The graphs are of one battle, wave by wave: the next battle's waves begin at 1
            // again, and drawn on with the last one's they lay over them, two lines on one axis
            // (seen on the first run that restarted a battle, 2026-12-02). So the battle's own
            // series start afresh. What is counted for the whole run (the waves read, how each
            // was read, the events, the log) carries on.
            // The battle before keeps its series (a few of its passes), to be looked at again.
            settleBattleInHand()
            series.append(BattleSeries())
            battleTallies.append(Tallies())
            addEvent("A new battle: Tier \(wave.tier), wave \(wave.wave)", wave: wave.wave, kind: .note)
        }
        if waves.last.map({ $0.wave != wave.wave || $0.tier != wave.tier }) ?? true { lastWaveAt = wave.at }
        if let previous = waves.last, previous.tier == wave.tier, wave.complete, previous.complete {
            var changes: [String] = []
            func change(_ name: String) -> (before: Double, after: Double)? {
                guard let before = previous.chances[name], let after = wave.chances[name], before != after else { return nil }
                return (before, after)
            }
            for name in ordinaryTypes {
                if let moved = change(name) {
                    changes.append("\(name) \(percent(moved.before))→\(percent(moved.after))")
                    changedNow.insert(name)
                }
            }
            // The three elites share one chance and the three fleets another: one step, said once.
            for (label, names) in chanceGroups {
                let moved = names.compactMap { name in change(name).map { (name: name, step: $0) } }
                for entry in moved { changedNow.insert(entry.name) }
                if moved.count == names.count, Set(moved.map { "\($0.step.before) \($0.step.after)" }).count == 1 {
                    changes.append("\(label) \(percent(moved[0].step.before))→\(percent(moved[0].step.after))")
                } else {
                    for entry in moved { changes.append("\(entry.name) \(percent(entry.step.before))→\(percent(entry.step.after))") }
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
            incompleteRun += 1
            addEvent("WAVE INFO incomplete read", wave: wave.wave, kind: .problem)
        } else {
            incompleteRun = 0
        }
        if wave.reader == "glyph" { waveByGlyph += 1 } else { waveByVote += 1 }
        waves.append(wave)
        noteBattle(wave, fresh: began)
        releaseHeld()
    }

    /// What waited for a battle's first wave is recorded, now that the wave is there.
    private func releaseHeld() {
        guard !held.stats.isEmpty || !held.sweeps.isEmpty else { return }
        let waiting = held
        held = BattleSeries()
        for reading in waiting.stats { record(reading) }
        for sweep in waiting.sweeps { record(sweep) }
    }

    /// Where a wave is, when it has been shown before in the battle in hand. The search goes back
    /// from the newest wave while the waves are that battle's and no lower than the one sought.
    /// (However far back that is: a wave's row can wait a minute and a half for its count, and a
    /// search of only the last few waves took one written late for a new wave and a new battle.)
    func shownAlready(_ wave: WaveRecord) -> Int? {
        var later = Int.max
        for index in waves.indices.reversed() {
            let shown = waves[index]
            guard shown.tier == wave.tier, shown.wave <= later, shown.wave >= wave.wave else { return nil }
            if shown.wave == wave.wave { return index }
            later = shown.wave
        }
        return nil
    }

    func record(_ reading: StatsRecord) {
        precondition(lens == nil, "nothing is recorded while an earlier battle is being shown")
        // A count read once a new battle has begun, before its first wave, is that battle's.
        if newBattleNext || awaitsFirstWave {
            held.stats.append(reading)
            return
        }
        noteBattle(reading)
        if reading.byGlyph { statsByGlyph += 1 } else { statsByVote += 1 }
        guard reading.complete, let total = reading.counts["Total Enemies"] else {
            incompleteStats += 1
            incompleteRun += 1
            addEvent("STATS incomplete read", wave: reading.wave, kind: .problem)
            stats.append(reading)
            return
        }
        // The difference between two readings is what the waves between them added (which waves
        // depends on when the count was read: see below). A count that is lower than the last
        // is a new battle.
        if let previous = latestStats, let before = previous.counts["Total Enemies"], reading.wave > previous.lastWave, total >= before {
            // A count read as a wave begins was added by the waves before it; one read as a wave
            // ends, by the waves up to and including it.
            let numbers = reading.atEnd ? Array((previous.lastWave + 1)...reading.lastWave) : Array(previous.lastWave..<reading.lastWave)
            // Of those, the ones that were played. A number the Wave Skip card jumped was not: it brought no enemies
            // (TheTowerSDK, `waveSkip` and `roundKillVolume`: "a played wave brings…"), and each wave says how many
            // were jumped to reach it (`skippedBefore`). Spread over every number until 2026-12-27, a wave after a
            // skip had half its enemies and the number skipped the other half: with about one number in five skipped,
            // the enemies a wave came out a sixth low, in the chart and in the ratio to the spawn rate.
            let jumped = Set(waves.lazy.filter { $0.wave > numbers[0] && $0.wave <= numbers[numbers.count - 1] + 1 }.flatMap { wave -> [Int] in
                let skipped = wave.skippedBefore ?? 0
                return skipped > 0 ? Array(max(1, wave.wave - skipped)..<wave.wave) : []
            })
            let played = numbers.filter { !jumped.contains($0) }
            let span = Double(max(1, played.count))
            var parts: [String: Double] = [:]
            for (name, count) in reading.counts where name != "Total Enemies" {
                parts[name] = (count - (previous.counts[name] ?? 0)) / span
            }
            for wave in played.isEmpty ? numbers.suffix(1) : played {
                let rate = waves.last { $0.wave == wave }?.spawnRate ?? waves.last { $0.wave <= wave }?.spawnRate
                gains.append(WaveGain(wave: wave, total: (total - before) / span, parts: parts, spawnRate: rate))
            }
        } else if latestStats == nil, reading.atEnd, reading.wave == 1 {
            // The battle began with nothing: the first wave's count is all its own.
            var parts: [String: Double] = [:]
            for (name, count) in reading.counts where name != "Total Enemies" { parts[name] = count }
            gains.append(WaveGain(wave: 1, total: total, parts: parts, spawnRate: waves.last { $0.wave == 1 }?.spawnRate))
        }
        stats.append(reading)
    }

    /// A pass through the whole STATS list.
    func record(_ sweep: SweepRecord) {
        precondition(lens == nil, "nothing is recorded while an earlier battle is being shown")
        var sweep = sweep
        if sweep.at == nil { sweep.at = replaying ? waves.last?.at : Date() }
        // A pass made once a new battle has begun, before its first wave is recorded, is the
        // new battle's: the capture says a battle has begun, and a run read back shows it by a
        // pass at a wave lower than the battle in hand has reached.
        // (Only there: a capture's passes are read from their film a little after they are made,
        // and one read late is at a lower wave than the newest without being another battle's.)
        // Not one filmed before the new battle was said to begin: a battle's last film is read on its own lane, and
        // with the tower fallen a second or two after it the pass came here once the next battle had been told. It
        // was kept for that battle, which then began with the old one's Battle Report and coins, and had its end as
        // its first pass (until 2026-12-27; the files, which go by the time, were right).
        let ofTheBattleBefore = newBattleNext && !awaitsFirstWave && (sweep.at.flatMap { at in newBattleSince.map { at < $0 } } ?? false)
        if !ofTheBattleBefore, newBattleNext || awaitsFirstWave || (replaying && (sweep.wave.flatMap { wave in waves.last.map { wave < $0.wave } } ?? false)) {
            held.sweeps.append(sweep)
            return
        }
        sweeps.append(sweep)
        learnRows(of: sweep)
        noteBattle(sweep)
    }

    /// Something that happened in the game, for the events panel and the gem count.
    func record(_ event: GameEvent) {
        gemsGained += event.gems
        if let now = event.gemsNow { gemsNow = now }
        addEvent(event.text, wave: event.wave ?? latest?.wave, kind: event.kind)
    }

    // MARK: Figures for the panels and graphs

    /// The rows of the other STATS sections that are read with each count, in the order of
    /// their names. No list of them is kept here: a row the game adds shows by itself. A name
    /// in fewer than a fifth of the readings is a misreading of another ("Total Enemies/Kanged",
    /// or a heading read as "total tnemie!" for a few waves) and is left out.
    var moreKeys: [String] {
        var seen: [String: Int] = [:]
        for reading in stats { for key in reading.more.keys { seen[key, default: 0] += 1 } }
        let readings = stats.filter { !$0.more.isEmpty }.count
        let enough = max(min(3, readings), readings / 5)
        // And one the sweeps of the whole list do not know is a misreading that lasted
        // ("Coins/Snotlight" beside Spotlight, through most of a battle).
        return seen.filter { $0.value >= enough && isKnownRow($0.key) }.keys.sorted()
    }

    /// One of those rows wave by wave, where it read as a figure.
    func moreSeries(_ key: String) -> [(wave: Int, value: Double)] {
        stats.compactMap { reading in reading.more[key].flatMap(figureAmount).map { (reading.wave, $0) } }
    }

    /// What a row gained in each wave: the difference from one reading to the next, over the
    /// waves between them. A figure the game abbreviates moves in steps of its last digit, so
    /// a wave's gain is no finer than that. A reading lower than the one before is passed over.
    func moreGains(_ key: String) -> [(wave: Int, value: Double)] {
        let series = moreSeries(key)
        return zip(series, series.dropFirst()).compactMap { before, after -> (wave: Int, value: Double)? in
            guard after.wave > before.wave, after.value >= before.value else { return nil }
            return (after.wave, (after.value - before.value) / Double(after.wave - before.wave))
        }
    }

    /// A row as last written, and what it has gained over the last `span` readings.
    func moreNow(_ key: String, last span: Int = 50) -> (text: String, gained: Double?, over: Int)? {
        guard let text = stats.last(where: { $0.more[key] != nil })?.more[key] else { return nil }
        let series = moreSeries(key).suffix(span + 1)
        guard let first = series.first, let last = series.last, last.wave > first.wave, last.value >= first.value else { return (text, nil, 0) }
        return (text, last.value - first.value, last.wave - first.wave)
    }

    /// The newest sweep with the names the recogniser gave now and then taken out ("Cash
    /// Farned"): a row is kept when most of the battle's sweeps have it. (With one sweep there
    /// is nothing to check against.)
    var latestSweep: SweepRecord? {
        guard var sweep = sweeps.last else { return nil }
        // An ended battle's last pass was put right when it ended.
        if series[shownIndex].settled { return sweep }
        // A battle's first pass is held to the passes of the battles before it, when there were any.
        guard sweeps.count > 1 || sweepsInRun > 2 else { return sweep }
        var seen: [String: Int] = [:]
        if sweeps.count > 1 {
            for each in sweeps { for section in each.sections { for row in section.rows { seen["\(section.name)/\(row.label)", default: 0] += 1 } } }
        } else {
            sweep.sections = sweep.sections.map { section in
                (name: section.name, rows: section.rows.filter { (knownRows["\(section.name)/\($0.label)"] ?? 0) * 2 > sweepsInRun })
            }.filter { !$0.rows.isEmpty }
            return sweep
        }
        var kept: [(name: String, rows: [(label: String, value: String)])] = []
        for section in sweep.sections {
            let rows = section.rows.filter { (seen["\(section.name)/\($0.label)"] ?? 0) * 2 > sweeps.count }
            if !rows.isEmpty { kept.append((section.name, rows)) }
        }
        sweep.sections = kept
        return sweep
    }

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

    /// A wave the game turned to that lean collection let by, with no reading of its own: the battle
    /// goes on, and the quiet clock starts again from it. (Counted from the readings alone, a lean
    /// battle filmed every 50 waves, six minutes apart at x6, was said to have stalled before each
    /// film: 2026-12-12 20:20 to 20:32.) A wave lower than the last reading's is not one: a new
    /// battle starts with its own reading.
    func waveLetBy(_ wave: Int, at: Date = Date()) {
        guard let last = waves.last?.wave, wave > last else { return }
        lastWaveAt = at
    }

    /// How long it is since a new wave was read: level 1 past two minutes, level 2 (stalled) past
    /// five, or past three and ten wave-lengths where waves take longer than that. (The tool's own
    /// work keeps it from the waves: a battle's set-up, a visit to the upgrade panel, the end of a
    /// battle. The longest between two of the 12,000 or so waves of 2026-12-08 to 10 was 81 seconds.
    /// At three wave-lengths, and 15 seconds at the least, it was said whenever the tool was at work.)
    var quiet: (seconds: Double, level: Int) {
        guard !replaying, showsBattleInHand, status == .capturing, let last = lastWaveAt else { return (0, 0) }
        let seconds = now.timeIntervalSince(last), pace = max(recentPace ?? 10, 3)
        return (seconds, seconds > max(10 * pace, 300) ? 2 : seconds > max(3 * pace, 120) ? 1 : 0)
    }

    /// How each wave of the battle was read, squeezed to `cells` cells: 0 by glyph, 1 by vote,
    /// 2 incomplete, 3 no reading at all, 4 skipped: never shown by the game (its Wave Skip card), or
    /// passed over by the tool. A cell that covers several waves takes the worst of them.
    /// The counts are by wave, in the same order.
    func health(cells: Int) -> (waveInfo: [Int], stats: [Int], from: Int, to: Int, per: Int, waveInfoCounts: [Int], statsCounts: [Int]) {
        // (The series are of the battle in hand only: a new battle starts them afresh.)
        let battle = waves
        guard let first = battle.first?.wave, let last = battle.last?.wave, last >= first, cells > 0 else { return ([], [], 0, 0, 1, [], []) }
        let span = last - first + 1
        var info = [Int](repeating: 3, count: span), counted = [Int](repeating: 3, count: span)
        for wave in battle where wave.wave >= first && wave.wave <= last {
            info[wave.wave - first] = !wave.complete ? 2 : wave.reader == "vote" ? 1 : 0
        }
        for reading in stats where reading.wave >= first && reading.wave <= last {
            // A wave read twice keeps its better reading.
            counted[reading.wave - first] = min(counted[reading.wave - first], !reading.complete ? 2 : reading.byGlyph ? 0 : 1)
        }
        let per = max(1, (span + cells - 1) / cells)
        // A wave the title jumped over was never shown by the game (4): no reading was there to
        // be made. Nor was one of a wave the tool passed over. It is the least of a cell's states,
        // so a cell of several waves shows what became of the ones that were shown.
        for wave in battle where wave.wave >= first && wave.wave <= last {
            let before = max(first, wave.wave - (wave.skippedBefore ?? 0))..<wave.wave
            let after = (wave.wave...min(last, wave.wave + (wave.passedOver ?? 0))).dropFirst()
            for number in Array(before) + Array(after) {
                if info[number - first] == 3 { info[number - first] = 4 }
                if counted[number - first] == 3 { counted[number - first] = 4 }
            }
        }
        func rank(_ state: Int) -> Int { state == 4 ? -1 : state }
        func squeeze(_ states: [Int]) -> [Int] {
            stride(from: 0, to: span, by: per).map { states[$0..<min(span, $0 + per)].max { rank($0) < rank($1) } ?? 3 }
        }
        func tally(_ states: [Int]) -> [Int] { (0...4).map { state in states.filter { $0 == state }.count } }
        return (squeeze(info), squeeze(counted), first, last, per, tally(info), tally(counted))
    }

    /// The wave the enemy totals are as of, when that is behind the wave being shown.
    var totalsAsOf: Int? {
        guard let stats = latestStats, let wave = latest, wave.wave - stats.wave > 1 else { return nil }
        return stats.wave
    }

    /// The run by the hundred waves: what was added, per unit of spawn rate, and the mix seen
    /// against the panel's.
    func hundreds() -> [HundredRow] {
        func hundred(_ wave: Int) -> Int { (max(1, wave) - 1) / 100 }
        var groups: [Int: [WaveGain]] = [:]
        for gain in gains { groups[hundred(gain.wave), default: []].append(gain) }
        var chances: [Int: [String: (sum: Double, count: Int)]] = [:]
        for wave in waves where wave.complete {
            for name in ordinaryTypes {
                guard let chance = wave.chances[name] else { continue }
                let so = chances[hundred(wave.wave), default: [:]][name] ?? (0, 0)
                chances[hundred(wave.wave), default: [:]][name] = (so.sum + chance, so.count + 1)
            }
        }
        return groups.keys.sorted().map { key in
            let list = groups[key]!
            let rated = list.filter { ($0.spawnRate ?? 0) > 0 }
            let rate = rated.reduce(0.0) { $0 + Double($1.spawnRate!) }
            var parts: [String: Double] = [:]
            for gain in list { for name in ordinaryTypes { parts[name, default: 0] += gain.parts[name] ?? 0 } }
            let all = parts.values.reduce(0, +)
            var mix: [String: (seen: Double, panel: Double)] = [:]
            for name in ordinaryTypes {
                let panel = chances[key]?[name].map { $0.count > 0 ? $0.sum / Double($0.count) : 0 } ?? 0
                mix[name] = (all > 0 ? 100 * (parts[name] ?? 0) / all : 0, panel)
            }
            return HundredRow(from: key * 100 + 1, waves: list.count, rate: rated.isEmpty ? 0 : rate / Double(rated.count),
                              added: list.reduce(0.0) { $0 + $1.total }, ratio: rate > 0 ? rated.reduce(0.0) { $0 + $1.total } / rate : nil, mix: mix)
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

/// A chance without its sign: 12 → "12", 0.5 → "0.5", 1.33 → "1.33". The panel writes two
/// decimals, so both are kept: with one, a step from 1.33 to 1.34 read "1.3→1.3".
func percent(_ value: Double) -> String {
    guard value.isFinite, abs(value) < 1e15 else { return "?" }
    if value == value.rounded() { return String(Int(value)) }
    var text = String(format: "%.2f", value)
    while text.hasSuffix("0") { text.removeLast() }
    return text
}

/// A large figure the way the game writes one: 1,310,000 → "1.31M". Under a hundred thousand
/// it is written out ("22,479").
func abbreviated(_ value: Double) -> String {
    guard value.isFinite, abs(value) >= 100_000 else { return grouped(value) }
    let suffixes = ["K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D"]
    let step = min(suffixes.count, Int(log10(abs(value)) / 3))
    return String(format: "%.2f", value / pow(1000, Double(step))) + suffixes[step - 1]
}

/// 22479 → "22,479", and -1234 → "-1,234". A figure that is no number, or too large to be a
/// count, is "?".
func grouped(_ value: Double) -> String {
    guard value.isFinite, abs(value) < 1e18 else { return "?" }
    let whole = Int(value.rounded())
    let digits = String(whole.magnitude)
    var out = whole < 0 ? "-" : ""
    for (index, digit) in digits.enumerated() {
        if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
        out.append(digit)
    }
    return out
}

/// The one model the dashboard draws from. The capture hands it records on the main thread
/// (`onMain`, Output.swift).
@MainActor let dashboardModel = CaptureModel()

// MARK: - The views

/// The views under the tab bar, in the order of their keys. Everything that goes through the
/// views (the tabs, the keys, the help, --render, the layout test) goes through this list, so a
/// view added here is in all of them.
enum DashView: Int, CaseIterable {
    case perWave, perRate, byType, mix, hundreds
    case chances, rareChances, waveInfo, skips
    case coins, upgrades, gems
    case battleStats, trends, battles
    case capture
    // The run as a whole (added after the rest, so the numbers the others had stay theirs).
    case runTotals, versus, runs
    // The cards equipped and the perks picked, by the game's export (after the rest, as above).
    case cards, perks

    /// Its name on a wide terminal, a middling one and a narrow one.
    var names: (long: String, mid: String, short: String) {
        switch self {
        case .perWave: return ("Enemies per wave", "Per wave", "Wave")
        case .perRate: return ("Per spawn rate", "Per rate", "Rate")
        case .byType: return ("By type", "By type", "Type")
        case .mix: return ("Mix: panel vs seen", "Mix", "Mix")
        case .hundreds: return ("By the hundred", "By 100", "100s")
        case .chances: return ("Chances", "Chances", "Chance")
        case .rareChances: return ("Elites and fleets", "Elites", "Elite")
        case .waveInfo: return ("Values by type", "Values", "Value")
        case .skips: return ("Skips and active", "Skips", "Skips")
        case .coins: return ("Coins", "Coins", "Coins")
        case .upgrades: return ("Upgrades", "Upgrades", "Buys")
        case .gems: return ("Gems", "Gems", "Gems")
        case .battleStats: return ("Battle stats", "Stats", "Stats")
        case .trends: return ("Between passes", "Passes", "Pass")
        case .battles: return ("Battles of the run", "Battles", "Btls")
        case .capture: return ("Capture", "Capture", "Capt")
        case .runTotals: return ("Run totals", "Totals", "Total")
        case .versus: return ("Battle by battle", "By battle", "Vs")
        case .runs: return ("All runs", "Runs", "Runs")
        case .cards: return ("Cards equipped", "Cards", "Cards")
        case .perks: return ("Perks picked", "Perks", "Perks")
        }
    }

    /// The group of views it is one of: the groups have the keys, and the arrows go through
    /// every view in turn.
    var group: DashGroup {
        switch self {
        case .perWave, .perRate, .byType, .mix, .hundreds: return .enemies
        case .chances, .rareChances, .waveInfo, .skips: return .waveInfo
        case .coins, .upgrades, .gems: return .economy
        case .battleStats, .trends: return .battle
        case .cards, .perks: return .cards
        case .capture: return .capture
        case .runTotals, .battles, .versus, .runs: return .run
        }
    }

    /// Whether it is drawn wave by wave, and so can be drawn of a range of the battle's waves
    /// (`DashShow.from`, `to`). The others are of the battle or the run as a whole: its account,
    /// its passes, its battles, the cards and perks, what was bought.
    var slices: Bool { [.perWave, .perRate, .byType, .mix, .hundreds, .chances, .rareChances, .waveInfo, .skips, .coins, .capture].contains(self) }

    /// Whether it is drawn from what the STATS tab shows, which --no-stats leaves unread.
    var needsStats: Bool { [.perWave, .perRate, .mix, .byType, .hundreds, .coins, .battleStats, .trends].contains(self) }

    /// The key that chooses it: its group's.
    var key: Character { group.key }

    /// How many graphs it has of its own, which the left and right arrows go through.
    var inner: Int { innerNames?.count ?? 1 }
    /// The names of its own graphs, where it has several.
    var innerNames: [String]? { self == .capture ? captureViewNames : self == .versus ? versusViewNames : nil }
    /// What the , and . keys step through in it, when anything: "pick" is a row, which Enter opens.
    var steps: String? {
        switch self {
        case .battleStats: return "page"
        case .waveInfo: return "type"
        case .trends: return "section"
        case .battles, .runs: return "pick"
        default: return nil
        }
    }
}

/// The groups the views are in. A group's key shows its first view, and pressed again its next.
enum DashGroup: Int, CaseIterable {
    case enemies, waveInfo, economy, battle, cards, capture, run

    var names: (long: String, short: String) {
        switch self {
        case .enemies: return ("Enemies", "Enemy")
        case .waveInfo: return ("Wave Info", "Info")
        case .economy: return ("Economy", "Econ")
        case .battle: return ("Battle", "Battle")
        case .cards: return ("Cards and Perks", "Cards")
        case .capture: return ("Capture", "Capt")
        case .run: return ("Run", "Run")
        }
    }

    /// The key that chooses it: 1 to 7.
    var key: Character { Character(String(rawValue + 1)) }

    /// Its views in the order of the tabs: the run's are in an order of their own.
    var views: [DashView] { self == .run ? [.runTotals, .battles, .versus, .runs] : DashView.allCases.filter { $0.group == self } }
}

/// The Battle by battle view's graphs: one figure of each battle of the run.
let versusViewNames = ["coins an hour", "waves reached", "minutes in battle", "enemies"]

/// The Capture view's graphs, about how the reading went.
let captureViewNames = ["how each wave was read", "seconds per wave", "time away at WAVE INFO", "read delay", "learning", "waves, pauses and disk"]
