// The tower's stats as the upgrade cards show them.
//
// Each in-run upgrade card writes the stat's value above its price ("Damage 759.65K", "Critical
// Factor x32.96", "Attack Range 69.50m", "Health Regen 3.49K/sec"): the stat as the game has
// composed it from the workshop, the labs, the cards, the modules, the relics, the perks and the
// battle's levels. TheTowerSDK builds the same figures from those parts, and nothing held the
// game's own to them. So every look at the panel the tool makes anyway (a visit's, a peek for a
// gem) is taken into a log of the battle's stats, written as one `towerStats` line at the end of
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

func cardValue(_ text: String) -> CardValue? {
    var text = latin(text).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    var unit = ""
    if let first = text.first, "xX".contains(first) {
        unit = "x"
        text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
    }
    let suffixes: [String: Double] = ["": 1, "K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12, "q": 1e15, "Q": 1e18, "s": 1e21, "S": 1e24,
                                      "O": 1e27, "N": 1e30, "D": 1e33]
    // A multiplier a metre: "x1.0877 / m".
    if unit == "x", let m = firstMatch(#"^(\d+(?:\.\d+)?)\s*/\s*m$"#, in: text, caseSensitive: true), let number = Double(m[1]) {
        return CardValue(number: number, unit: "x/m")
    }
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?)([KMBTqQSOND]?)\s*(%|m|/sec|/s|s)?$"#, in: text, caseSensitive: true),
          let number = Double(m[1]), let scale = suffixes[m[2]] else { return nil }
    let after = m[3]
    if unit == "x" { return after.isEmpty ? CardValue(number: number * scale, unit: "x") : nil }
    switch after {
    case "%": return CardValue(number: number * scale, unit: "%")
    case "m": return m[2].isEmpty ? CardValue(number: number, unit: "m") : nil
    case "/sec", "/s": return CardValue(number: number * scale, unit: "/sec")
    case "s": return m[2].isEmpty ? CardValue(number: number, unit: "s") : nil
    default: return CardValue(number: number * scale, unit: "")
    }
}

/// One stat as a card last showed it this battle.
struct TowerStat: Sendable {
    var stat: String
    var tab: UpgradeTab
    var raw: String
    var value: CardValue?
    var maxed: Bool
    var level: Int?
    var wave: Int?
    var at: String

    var fields: [String: Any] {
        var fields: [String: Any] = ["tab": tab.rawValue, "value": raw]
        if let value = value { fields["number"] = value.number; fields["unit"] = value.unit }
        if maxed { fields["maxed"] = true }
        if let level = level { fields["level"] = level }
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

    /// A card read: kept when its value is new or changed (or a pass is reading).
    mutating func take(_ stat: TowerStat) {
        if let known = latest[stat.stat], known.raw == stat.raw, known.maxed == stat.maxed, known.level == stat.level {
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
        guard let raw = card.value, let info = cardUpgrade(card, tab: tab, table: table) else { continue }
        let level = card.maxed ? info.maxLevel : driver.upgrades.map { $0.levels.level(info.key) }
        driver.towerStats.take(TowerStat(stat: info.name, tab: tab, raw: raw, value: cardValue(raw), maxed: card.maxed, level: level, wave: driver.wave, at: at))
    }
}

/// Writes the stats shown since the last line as one `towerStats` line. `why` says when: "visit",
/// "export", "set-up", "stop". Nothing is written when none was shown.
func writeTowerStats(why: String, extra: [String: Any] = [:]) {
    let stats = driver.towerStats.drain()
    guard !stats.isEmpty else { return }
    var fields: [String: Any] = ["why": why, "count": stats.count, "stats": stats.mapValues { $0.fields }]
    if let wave = driver.wave { fields["wave"] = wave }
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
