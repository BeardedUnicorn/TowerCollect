// The tower's stats as the upgrade cards show them.
//
// Each in-run upgrade card writes the stat's value above its price ("Damage 759.65K", "Critical
// Factor x32.96", "Attack Range 69.50m", "Health Regen 3.49K/sec"): the stat as the game has
// composed it from the workshop, the labs, the cards, the modules, the relics, the perks and the
// battle's levels. TheTowerSDK builds the same figures from those parts, and nothing held the
// game's own to them. So every look at the panel the tool makes anyway (a visit's, a gem taken)
// is taken into a log of the battle's stats, written as one `towerStats` line at the end of
// each visit, when a rewrite of the game's export is taken in, and when the run stops. Once a
// battle, at its set-up, where the game is paused already, the three tabs are read through from
// top to bottom (`towerStatsPass`), so that the stats no visit reaches are on record too.

import CoreGraphics
import Foundation

/// A card's value as the panel writes it: the figure, and what it is in. Nil when it is no form a
/// card writes. Not `panelAmount`: a card writes metres ("69.50m") and seconds ("/sec") where the
/// Wave Info panel writes suffixes, and a third decimal is the game's ("x1.0877 / m").
struct CardValue: Equatable, Sendable {
    var number: Double
    /// "", "%", "x", "m", "/sec", "x/m" (a multiplier a metre), "s" (seconds).
    var unit: String
}

/// A figure off an upgrade card or its info pop-up with the recogniser's lookalikes put right: a
/// comma for the point, the Cyrillic б for 6 and З for 3, the baht sign for B, Z for 2, and an O
/// where the figure begins for 0 (a lone "O" is the "0" of Damage absorbed; anywhere else an O is
/// the suffix, 1e27). Whether it is then a figure is `cardValue`'s to say: "69. .50m", a figure
/// the recogniser split at its point, is left as it is (mended by dropping the space it would be
/// 6950 m).
func mendCardFigure(_ text: String) -> String {
    // (The small Cyrillic letters are the suffixes read small: "403.80м", "153.30м" on 2026-12-06.)
    let swaps: [Character: Character] = [",": ".", "б": "6", "Б": "6", "З": "3", "з": "3", "฿": "B", "Z": "2", "м": "M", "к": "K", "в": "B", "т": "T"]
    var mended = String(latin(text).trimmingCharacters(in: .whitespaces).map { swaps[$0] ?? $0 })
    if let first = mended.firstIndex(where: { $0 != "x" && $0 != "X" }), "Oo".contains(mended[first]) {
        mended.replaceSubrange(first...first, with: "0")
    }
    return mended
}

func cardValue(_ text: String) -> CardValue? {
    var text = mendCardFigure(text)
    var unit = ""
    if let first = text.first, "xX".contains(first) {
        unit = "x"
        text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
    }
    let suffixes = suffixUnits
    // A multiplier a metre: "x1.0877 / m".
    if unit == "x", let m = firstMatch(#"^(\d+(?:\.\d+)?)\s*/\s*m$"#, in: text, caseSensitive: true), let number = Double(m[1]) {
        return CardValue(number: number, unit: "x/m")
    }
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?)([KMBTqQsSOND]?)\s*(%|m|/sec|/s|sec|s)?$"#, in: text, caseSensitive: true),
          let number = Double(m[1]), let scale = suffixes[m[2]] else { return nil }
    let after = m[3]
    // A lone "s" after the figure is the seconds, as it always was read ("5.55s"); followed by
    // more ("1.23s/sec", "1.23s%") it can only be the s suffix (10^21), which was not taken at all.
    if m[2] == "s", after.isEmpty, unit.isEmpty { return CardValue(number: number, unit: "s") }
    if unit == "x" { return after.isEmpty ? CardValue(number: number * scale, unit: "x") : nil }
    switch after {
    case "%": return CardValue(number: number * scale, unit: "%")
    case "m": return m[2].isEmpty ? CardValue(number: number, unit: "m") : nil
    case "/sec", "/s": return CardValue(number: number * scale, unit: "/sec")
    // Seconds: "5.55 sec" (Rapid Fire Duration).
    case "s", "sec": return m[2].isEmpty ? CardValue(number: number, unit: "s") : nil
    default: return CardValue(number: number * scale, unit: "")
    }
}

/// One stat as a card last showed it this battle.
///
/// A card shows no level. `level` is one the screen gave with the value (`levelBy`): "max" (the
/// card shows Max), "price" (its price at x1, which the levels gained this battle make), "info" (the
/// info pop-up opened from the card, in the same pause). `counted` is the tool's own count of the
/// stat's levels where it is not that (`RunLevels`: the export's or the workshop's, with the levels
/// bought and seen since). It was once written as the level: it lags the free levels, starts a battle
/// at the workshop's, and an export is minutes old (2026-12-06: Enemy Attack Level Skip at L4 while
/// its value went from 0.40% to 0.55%, levels 7 to 10; Super Crit Chance at the workshop's L34 with
/// level 35's 7.20%).
struct TowerStat: Sendable {
    var stat: String
    var tab: UpgradeTab
    var raw: String
    var value: CardValue?
    var maxed: Bool
    var level: Int?
    var levelBy: String? = nil
    var counted: Int? = nil
    var wave: Int?
    var at: String

    var fields: [String: Any] {
        var fields: [String: Any] = ["tab": tab.rawValue, "value": raw]
        if let value = value { fields["number"] = value.number; fields["unit"] = value.unit }
        if maxed { fields["maxed"] = true }
        if let level = level { fields["level"] = level }
        if let by = levelBy { fields["levelBy"] = by }
        if let counted = counted { fields["counted"] = counted }
        if let wave = wave { fields["wave"] = wave }
        fields["at"] = at
        return fields
    }
}

/// The battle's stats as the cards have shown them, and those shown since the last line written.
struct TowerStatsLog: Sendable {
    var latest: [String: TowerStat] = [:]
    var fresh: Set<String> = []
    /// While a pass reads the tabs through, every card read is written, changed or not.
    var passing = false

    /// A card read: kept when its value is new or changed, or the screen now gives its level (or a
    /// pass is reading). A look that gives no level of a value known with one keeps that one, and
    /// the tool's count alone moving is no change.
    mutating func take(_ stat: TowerStat) {
        if let known = latest[stat.stat], known.raw == stat.raw, known.maxed == stat.maxed, stat.level == nil || known.level == stat.level {
            if passing { fresh.insert(stat.stat) }
            return
        }
        latest[stat.stat] = stat
        fresh.insert(stat.stat)
    }

    /// The stats shown since the last line, and the log ready for the next.
    mutating func drain() -> [String: TowerStat] {
        defer { fresh.removeAll() }
        return latest.filter { fresh.contains($0.key) }
    }

    mutating func newBattle() { self = TowerStatsLog() }
}

/// The upgrade table the cards are named by: the one `--upgrades` loaded, or the file read once.
nonisolated(unsafe) private var towerStatsTableRead: UpgradeTable?? = nil

func towerStatsTable() -> UpgradeTable? {
    if let table = driver.upgrades?.table { return table }
    if let read = towerStatsTableRead { return read }
    let table = try? loadUpgradeTable()
    towerStatsTableRead = .some(table)
    return table
}

/// A look at the panel: each card whose name is an upgrade of the tab shown goes into the log.
func noteTowerStats(_ panel: UpgradePanelView) {
    guard options.stats, let tab = panel.tab, let table = towerStatsTable() else { return }
    let at = captureStamp().name
    for card in panel.cards {
        // A value that is no figure a card writes ("69. .50m", split at its point) is not taken: the
        // next look reads it again. (It once replaced the good one in the log, and was written.)
        guard let raw = card.value, let value = cardValue(raw), let info = cardUpgrade(card, tab: tab, table: table) else { continue }
        let shown = cardLevel(card, info, multiplier: panel.multiplier, levels: driver.upgrades?.levels)
        driver.towerStats.take(TowerStat(stat: info.name, tab: tab, raw: mendCardFigure(raw), value: value, maxed: card.maxed, level: shown?.level,
                                         levelBy: shown?.by, counted: countedLevel(info, besides: shown?.level), wave: driver.waveRead, at: at))
    }
}

/// The stat's level as its card shows it: Max, or by its price at x1 (a price is what the levels
/// gained this battle make it, from the workshop's level: Upgrades.swift). Nil when the card does
/// not say: on another multiplier a price is several levels', a price is looked for from the
/// levels counted up (levels only rise), and far into a battle neighbouring levels write the same
/// price ("$1.31M" for Damage's 1,360th and 1,361st), so a price one of its neighbours writes too
/// says no level.
func cardLevel(_ card: UpgradeCard, _ info: UpgradeInfo, multiplier: String?, levels: RunLevels?) -> (level: Int, by: String)? {
    if card.maxed { return (info.maxLevel, "max") }
    guard multiplier == "x1", card.count == nil, let price = card.price, let levels = levels,
          let gained = gainedShowing(price, info, from: levels.gained(info.key)) else { return nil }
    let written = { (gained: Int) in info.prices.indices.contains(gained) ? shownCash(info.prices[gained]) : nil }
    guard written(gained - 1) != price, written(gained + 1) != price else { return nil }
    return (levels.workshopLevel(info.key) + gained, "price")
}

/// The tool's count of the stat's levels, where it is not the level the screen gave: only once
/// the battle's levels are known (seen from its start, or an export of it read). Met part way, the
/// count is the workshop's until then (Defense Absolute at L0 with 3.76K, 2026-12-05 23:51).
func countedLevel(_ info: UpgradeInfo, besides level: Int?) -> Int? {
    guard let state = driver.upgrades, state.levelsKnown else { return nil }
    let counted = state.levels.level(info.key)
    return counted == level ? nil : counted
}

/// The level an info pop-up said, with the value of the card it was opened from: both of one
/// pause. (The pop-up's level was taken into the count after the card was noted, and the line
/// written with the count before it: 537 records of the run of 2026-12-05 23:51 had a lower level
/// than a pop-up read between the card and the line.)
func noteInfoLevel(_ card: UpgradeCard, _ info: UpgradeInfo, level: Int?, tab: UpgradeTab?) {
    guard options.stats, let level = level, let tab = tab, let raw = card.value, let value = cardValue(raw) else { return }
    driver.towerStats.take(TowerStat(stat: info.name, tab: tab, raw: mendCardFigure(raw), value: value, maxed: card.maxed, level: level,
                                     levelBy: "info", counted: countedLevel(info, besides: level), wave: driver.waveRead, at: captureStamp().name))
}

/// Writes the stats shown since the last line as one `towerStats` line. `why` says when: "visit",
/// "export", "set-up", "stop". Nothing is written when none was shown.
func writeTowerStats(why: String, extra: [String: Any] = [:]) {
    let stats = driver.towerStats.drain()
    guard !stats.isEmpty else { return }
    var fields: [String: Any] = ["why": why, "count": stats.count, "stats": stats.mapValues { $0.fields }]
    if let wave = driver.waveRead { fields["wave"] = wave }
    fields.merge(extra) { _, new in new }
    recordEvent("towerStats", fields)
}

/// Once a battle, at the set-up, with the game paused and the modal closed: each tab is shown and
/// its list read from top to bottom, every card going into the log, and one `towerStats` line is
/// written. The list is left where the pass ends: a visit finds its cards from wherever it is.
func towerStatsPass() {
    guard options.stats, !options.noTowerStatsPass, towerStatsTable() != nil else { return }
    let clock = TimedScope("tower stats pass"); defer { clock.end() }
    let began = Date()
    driver.towerStats.passing = true
    defer { driver.towerStats.passing = false }
    for tab in UpgradeTab.allCases where !stopRequested {
        guard var now = showUpgradeTab(tab) else { continue }
        // The tab a Dissonant run goes without: its stats do nothing, and no card of it can be read.
        if now.panel.disabled { continue }
        // Filmed from its top to its end (UpgradeFilm.swift), which also maps where each card
        // stands for the visits; read a fifth of the window at a time when it cannot be.
        if upgradeFinding != .search, let table = towerStatsTable(), filmUpgradeTab(tab, from: now, table: table) != nil { continue }
        // The list from where it stands to its top, then down to its end: the names stop changing
        // at an end. (The first look of a tab can be part way down it.)
        for down in [false, true] {
            var lastNames = now.panel.cards.map(\.name).joined(separator: "|")
            for _ in 0..<12 where !stopRequested {
                scrollUpgradeList(now.look.window, down: down, by: 0.2)
                guard let again = panelLook() else { break }
                now = again
                let names = now.panel.cards.map(\.name).joined(separator: "|")
                if names == lastNames { break }
                lastNames = names
            }
        }
    }
    let read = driver.towerStats.fresh.count
    writeTowerStats(why: "set-up", extra: ["seconds": (Date().timeIntervalSince(began) * 100).rounded() / 100])
    say(paint("✓", .green) + " tower stats read from the cards: \(read) of \(towerStatsTable()?.upgrades.count ?? 0)")
}
