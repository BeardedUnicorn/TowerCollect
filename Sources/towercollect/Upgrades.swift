// --upgrades: the in-run upgrades. Each stat's level (from the game's own export), what a preset
// wants bought, and what the cash on hand buys of it now. Nothing here clicks: the clicking is in
// UpgradePanel.swift.

import Foundation

// MARK: - The upgrades and their prices, from the SDK
//
// The capture tool reads no TypeScript, so the SDK writes what it needs into in-run-upgrades.json
// (in-run-upgrades.ts, run by ./capture): each upgrade's name, tab, place in the save's level
// arrays, highest level, and the cash price of each level gained in a run.
//
// A price goes by the levels a stat has GAINED in the run, free or bought, not by its level: the
// first in-run level of Damage at Workshop 805 costs the table's row 0. That was read off the
// game's own buttons on 2026-12-02 (wave 1: Damage x12 for $375 = rows 0 to 11; Critical Factor
// x11 for $355 = rows 0 to 10; at wave 691, Damage x743 for $129.70M = rows 109 to 851).

enum UpgradeTab: String, CaseIterable, Sendable, Comparable {
    case attack, defense, utility
    static func < (a: UpgradeTab, b: UpgradeTab) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
    /// The heading the battle screen's panel shows on this tab.
    var heading: String { "\(rawValue.uppercased()) UPGRADES" }
    /// The export's arrays for this tab: the run's levels, the workshop's, and which stats free
    /// upgrades are kept off (the Free Upgrades card's mastery).
    var levelsField: String { ["attack": "UpgradeLevel", "defense": "UpgradeDefenseLevel", "utility": "UpgradeUtilityLevel"][rawValue]! }
    var workshopField: String { ["attack": "UpgradeWorkshopLevel", "defense": "UpgradeWorkshopDefenseLevel", "utility": "UpgradeWorkshopUtilityLevel"][rawValue]! }
    var lockedFromFreeField: String { ["attack": "UpgradesLockedFreeUpgrades", "defense": "UpgradesDefenseLockedFreeUpgrades", "utility": "UpgradesUtilityLockedFreeUpgrades"][rawValue]! }
    var freeThisRoundField: String { "Free\(rawValue.prefix(1).uppercased() + rawValue.dropFirst())UpgradesThisRound" }
}

/// An upgrade by its place: its tab, and its index in that tab's arrays (which is also its place
/// among the tab's cards, two to a row).
struct UpgradeKey: Hashable, Sendable, Comparable, CustomStringConvertible {
    var tab: UpgradeTab
    var index: Int
    static func < (a: UpgradeKey, b: UpgradeKey) -> Bool { (a.tab, a.index) < (b.tab, b.index) }
    var description: String { "\(tab.rawValue) \(index)" }
}

struct UpgradeInfo: Sendable {
    let key: UpgradeKey
    /// The name the game's Workshop gives it ("Attack Range"), and the workshop table's ("Range").
    let name: String
    let stat: String
    let maxLevel: Int
    /// `prices[g]`: the cash for the level after `g` gained this run.
    let prices: [Double]
    /// `totals[g]`: the cash for the first `g` levels gained this run.
    let totals: [Double]

    init(key: UpgradeKey, name: String, stat: String, maxLevel: Int, prices: [Double]) {
        self.key = key
        self.name = name
        self.stat = stat
        self.maxLevel = maxLevel
        self.prices = prices
        var sum = 0.0
        totals = [0] + prices.map { sum += $0; return sum }
    }

    /// The cash for `levels` more, with `gained` already gained this run. Nil past the table.
    func cost(gained: Int, levels: Int) -> Double? {
        guard gained >= 0, levels >= 0, gained + levels < totals.count else { return nil }
        return totals[gained + levels] - totals[gained]
    }

    /// The most levels, up to `limit`, that `cash` pays for with `gained` already gained.
    func affordable(gained: Int, cash: Double, limit: Int) -> Int {
        guard gained >= 0, gained < totals.count, cash >= 0 else { return 0 }
        var low = 0, high = min(limit, totals.count - 1 - gained)
        while low < high {
            let middle = (low + high + 1) / 2
            if totals[gained + middle] - totals[gained] <= cash { low = middle } else { high = middle - 1 }
        }
        return max(0, low)
    }
}

/// A name as the game, the catalog and a preset may each write it, made comparable: case, spaces
/// and slashes are dropped ("Damage / Meter", "damage/meter").
func upgradeNameKey(_ text: String) -> String {
    String(text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "%" })
}

struct UpgradeTable: Sendable {
    let upgrades: [UpgradeInfo]
    let source: String
    private let byKey: [UpgradeKey: UpgradeInfo]
    private let byName: [String: UpgradeInfo]

    init(upgrades: [UpgradeInfo], source: String = "") {
        self.upgrades = upgrades.sorted { $0.key < $1.key }
        self.source = source
        byKey = Dictionary(upgrades.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var names: [String: UpgradeInfo] = [:]
        for info in upgrades {
            names[upgradeNameKey(info.stat)] = names[upgradeNameKey(info.stat)] ?? info
            names[upgradeNameKey(info.name)] = info
        }
        byName = names
    }

    subscript(key: UpgradeKey) -> UpgradeInfo? { byKey[key] }
    /// By the catalog's name or the workshop table's.
    func named(_ text: String) -> UpgradeInfo? { byName[upgradeNameKey(text)] }
    func tab(_ tab: UpgradeTab) -> [UpgradeInfo] { upgrades.filter { $0.key.tab == tab } }
}

struct UpgradeError: Error, Equatable, CustomStringConvertible {
    var message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

var upgradeTablePath: String { "\(packageFolder?.path ?? ".")/in-run-upgrades.json" }

func parseUpgradeTable(_ data: Data) throws -> UpgradeTable {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = root["upgrades"] as? [[String: Any]] else {
        throw UpgradeError("the upgrade table is not the JSON in-run-upgrades.ts writes")
    }
    var upgrades: [UpgradeInfo] = []
    for row in rows {
        guard let tabName = row["tab"] as? String, let tab = UpgradeTab(rawValue: tabName), let index = row["index"] as? Int,
              let name = row["name"] as? String, let stat = row["stat"] as? String, let maxLevel = row["maxLevel"] as? Int,
              let prices = row["prices"] as? [NSNumber] else {
            throw UpgradeError("the upgrade table has a row it cannot read: \(row["name"] ?? "?")")
        }
        upgrades.append(UpgradeInfo(key: UpgradeKey(tab: tab, index: index), name: name, stat: stat, maxLevel: maxLevel, prices: prices.map(\.doubleValue)))
    }
    return UpgradeTable(upgrades: upgrades, source: root["source"] as? String ?? "")
}

func loadUpgradeTable(_ path: String = upgradeTablePath) throws -> UpgradeTable {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw UpgradeError("\(path) is missing. ./capture writes it from TheTowerSDK (it needs node and this folder's packages: pnpm install).")
    }
    return try parseUpgradeTable(data)
}

// MARK: - How the game writes cash

/// A cash figure as the game shows it, as a number: whole dollars below a thousand, and above
/// that two decimals CUT, not rounded, with a suffix ($129,706,688 shows as "$129.70M").
func shownCash(_ value: Double) -> Double {
    guard value >= 1000 else { return value.rounded(.down) }
    let step = min(11.0, (log10(value) / 3).rounded(.down))
    let unit = pow(1000, step)
    // A hair added before cutting, so a figure that lands on a hundredth is not cut below it.
    // (Multiplied before divided, so a figure such as 129.70M comes out exact.)
    return ((value / unit) * 100 + 1e-7).rounded(.down) * unit / 100
}

/// The cash a word of the screen shows: "$ 129.90M", "$375", "$1.05B".
func cashShown(_ text: String) -> Double? {
    let bare = text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")
    guard !bare.isEmpty else { return nil }
    return panelAmount(repairNumber(bare))
}

/// The levels gained that make a stat's next level cost what its card shows at x1, looked for from
/// `expected` up (levels only rise: free upgrades land between looks). Nil when no row within
/// `within` of it is written that way. Where neighbouring rows are written alike, the first is
/// taken, and the next export settles it.
func gainedShowing(_ price: Double, _ info: UpgradeInfo, from expected: Int, within: Int = 400) -> Int? {
    let start = max(0, expected)
    guard start < info.prices.count else { return nil }
    for gained in start..<min(info.prices.count, start + within) where abs(shownCash(info.prices[gained]) - price) <= price * 1e-9 {
        return gained
    }
    return nil
}

// MARK: - The game's export
//
// On a Mac the game rewrites tool_export.json in its container every five minutes of real time,
// in a battle too (seen 2026-12-02: 13:31:53, 13:36:53, 13:46:53, 13:51:53). It holds every stat's
// in-run level, the workshop levels, the cash, the wave, and which card preset is in use. The tool
// only reads it. Where it is looked for is the SDK's rule (findToolExport): TOWER_TOOL_EXPORT, or
// the container whose metadata names the game.

struct GameExport: Sendable {
    var path: String
    var writtenAt: Date
    var wave: Int? = nil
    var tier: Int? = nil
    var roundActive: Bool? = nil
    var cash: Double? = nil
    var levels: [UpgradeTab: [Int]] = [:]
    var workshop: [UpgradeTab: [Int]] = [:]
    var freeThisRound: [UpgradeTab: Int] = [:]
    var lockedFromFree: [UpgradeTab: [Bool]] = [:]
    /// The name of the card preset in use ("Farm").
    var cardPreset: String? = nil

    func workshopLevel(_ key: UpgradeKey) -> Int {
        workshop[key.tab].flatMap { key.index < $0.count ? $0[key.index] : nil } ?? 0
    }
    func runLevel(_ key: UpgradeKey) -> Int? {
        levels[key.tab].flatMap { key.index < $0.count ? $0[key.index] : nil }
    }
}

/// A field by its name as the export writes it ("UpgradeLevel"), or as the SDK reads it ("upgradeLevel").
private func field(_ root: [String: Any], _ name: String) -> Any? {
    root[name] ?? root[name.prefix(1).lowercased() + name.dropFirst()]
}
private func number(_ value: Any?) -> Double? {
    if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
    if let s = value as? String { return Double(s) }
    return nil
}
private func flag(_ value: Any?) -> Bool? {
    if let b = value as? Bool { return b }
    if let s = value as? String { return ["true": true, "false": false][s.lowercased()] }
    return nil
}

func parseGameExport(_ root: [String: Any], path: String, writtenAt: Date) -> GameExport {
    var export = GameExport(path: path, writtenAt: writtenAt)
    export.wave = number(field(root, "CurrentWave")).map { Int($0) }
    export.tier = number(field(root, "CurrentTier")).map { Int($0) }
    export.roundActive = flag(field(root, "RoundActiveBool"))
    export.cash = number(field(root, "Cash"))
    for tab in UpgradeTab.allCases {
        if let levels = field(root, tab.levelsField) as? [Any] { export.levels[tab] = levels.map { number($0).map { Int($0) } ?? 0 } }
        if let levels = field(root, tab.workshopField) as? [Any] { export.workshop[tab] = levels.map { number($0).map { Int($0) } ?? 0 } }
        if let locked = field(root, tab.lockedFromFreeField) as? [Any] { export.lockedFromFree[tab] = locked.map { flag($0) ?? false } }
        if let free = number(field(root, tab.freeThisRoundField)) { export.freeThisRound[tab] = Int(free) }
    }
    if let names = field(root, "PresetName") as? [Any], let current = number(field(root, "CurrentPreset")).map({ Int($0) }),
       current >= 0, current < names.count {
        export.cardPreset = names[current] as? String
    }
    return export
}

/// When the file was last written, or nil when it is not there.
func modifiedAt(_ path: String) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
}

func readGameExport(_ path: String) -> GameExport? {
    guard let at = modifiedAt(path), let data = FileManager.default.contents(atPath: path),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    return parseGameExport(root, path: path, writtenAt: at)
}

/// Where the game writes its export: TOWER_TOOL_EXPORT, else under ~/Library/Containers, the
/// container whose metadata names the game first and the most recently written next.
func findGameExport(environment: [String: String] = ProcessInfo.processInfo.environment,
                    home: String = NSHomeDirectory()) -> String? {
    if let named = environment["TOWER_TOOL_EXPORT"]?.trimmingCharacters(in: .whitespaces), !named.isEmpty {
        return modifiedAt(named) == nil ? nil : named
    }
    let containers = "\(home)/Library/Containers"
    let names = (try? FileManager.default.contentsOfDirectory(atPath: containers)) ?? []
    let found = names.compactMap { name -> (path: String, at: Date, isGame: Bool)? in
        let path = "\(containers)/\(name)/Data/Documents/tool_export.json"
        guard let at = modifiedAt(path) else { return nil }
        // The plist is binary, and the bundle id sits in it as plain ASCII.
        let metadata = FileManager.default.contents(atPath: "\(containers)/\(name)/.com.apple.containermanagerd.metadata.plist")
        let isGame = metadata.map { $0.range(of: Data("com.TechTreeGames.TheTower".utf8)) != nil } ?? false
        return (path, at, isGame)
    }
    return found.sorted { ($0.isGame ? 1 : 0, $0.at) > ($1.isGame ? 1 : 0, $1.at) }.first?.path
}

// MARK: - The levels during a battle

/// Levels the tool bought, and when.
struct Purchase: Sendable, Equatable {
    var key: UpgradeKey
    var levels: Int
    var at: Date
}

/// Every stat's level in the battle under way.
///
/// The newest export of this battle gives them exactly, as of when it was written. To that are
/// added the levels the tool has bought since, and any a card has shown since (free upgrades land
/// every wave). A battle with no export of its own yet starts from the workshop levels.
struct RunLevels: Sendable {
    /// The export the levels come from, once one of this battle has been read.
    private(set) var export: GameExport? = nil
    private(set) var workshop: [UpgradeKey: Int] = [:]
    /// The levels as of `baseAt`.
    private(set) var base: [UpgradeKey: Int] = [:]
    private(set) var baseAt: Date
    /// What the tool bought this battle.
    private(set) var purchases: [Purchase] = []
    /// Levels a card showed beyond the count, since `baseAt`.
    private(set) var seen: [UpgradeKey: Int] = [:]

    /// A battle beginning at `at`, from the workshop levels of the newest export there is.
    init(table: UpgradeTable, workshopFrom export: GameExport?, at: Date) {
        baseAt = at
        for info in table.upgrades {
            let level = export?.workshopLevel(info.key) ?? 0
            workshop[info.key] = level
            base[info.key] = level
        }
    }

    /// Takes the levels from an export written during this battle.
    mutating func adopt(_ export: GameExport, table: UpgradeTable) {
        for info in table.upgrades {
            workshop[info.key] = export.workshopLevel(info.key)
            base[info.key] = export.runLevel(info.key) ?? export.workshopLevel(info.key)
        }
        self.export = export
        baseAt = export.writtenAt
        seen = [:]
    }

    mutating func bought(_ key: UpgradeKey, levels: Int, at: Date) {
        guard levels > 0 else { return }
        purchases.append(Purchase(key: key, levels: levels, at: at))
    }

    /// A card showed `gained` levels gained, more than counted: free upgrades since the export.
    mutating func saw(_ key: UpgradeKey, gained shown: Int) {
        let extra = shown - gained(key)
        if extra > 0 { seen[key, default: 0] += extra }
    }

    func boughtSince(_ key: UpgradeKey, _ date: Date) -> Int {
        purchases.filter { $0.key == key && $0.at > date }.reduce(0) { $0 + $1.levels }
    }
    func boughtBefore(_ key: UpgradeKey, _ date: Date) -> Int {
        purchases.filter { $0.key == key && $0.at <= date }.reduce(0) { $0 + $1.levels }
    }

    func level(_ key: UpgradeKey) -> Int { (base[key] ?? 0) + boughtSince(key, baseAt) + (seen[key] ?? 0) }
    func workshopLevel(_ key: UpgradeKey) -> Int { workshop[key] ?? 0 }
    /// Levels gained this battle, free or bought: what a price goes by.
    func gained(_ key: UpgradeKey) -> Int { max(0, level(key) - workshopLevel(key)) }

    /// Free levels this stat has had this battle, by the export: its gain less what the tool bought
    /// before the export was written.
    func freeSoFar(_ key: UpgradeKey) -> Int? {
        guard let export = export, let run = export.runLevel(key) else { return nil }
        return max(0, run - workshopLevel(key) - boughtBefore(key, export.writtenAt))
    }

    /// Free levels a wave, as this battle has gone so far. Nil before an export from wave 10 on:
    /// fewer waves say little.
    func freeRate(_ key: UpgradeKey) -> Double? {
        guard let wave = export?.wave, wave >= 10, let free = freeSoFar(key) else { return nil }
        return Double(free) / Double(wave)
    }
}

/// Whether an export was written during the battle under way: a round was on, on this tier, at a
/// wave not past the one the driver has seen, and after the battle began (when that is known).
func exportBelongs(_ export: GameExport, battleBegan: Date?, tier: Int?, wave: Int?) -> Bool {
    guard export.roundActive == true else { return false }
    if let began = battleBegan, export.writtenAt < began { return false }
    if let tier = tier, let theirs = export.tier, theirs != tier { return false }
    if let wave = wave, let theirs = export.wave, theirs > wave + 1 { return false }
    return true
}

// MARK: - Presets
//
// upgrade-presets.json beside Package.swift (a player's own, kept out of git): one preset per card
// preset, by its name. upgrade-presets.example.json shows the form.

struct PresetEntry: Sendable, Equatable {
    var key: UpgradeKey
    var name: String
    /// The in-run level to reach; nil is the upgrade's highest.
    var to: Int?
    /// Not before this wave.
    var fromWave: Int?
}

struct UpgradePreset: Sendable, Equatable {
    var name: String
    /// How far ahead free upgrades are counted on: levels a stat is expected to get free within
    /// this many waves are not bought.
    var freeHorizonWaves: Int = 0
    /// Cash never spent (Project Funding goes by the cash held).
    var keepCash: Double = 0
    var buy: [PresetEntry] = []
}

var upgradePresetsPath: String { "\(packageFolder?.path ?? ".")/upgrade-presets.json" }

func parsePresets(_ data: Data, table: UpgradeTable) throws -> [String: UpgradePreset] {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw UpgradeError("the presets are not a JSON object of presets by name")
    }
    var presets: [String: UpgradePreset] = [:]
    for (name, value) in root where !name.hasPrefix("$") && !name.hasPrefix("_") {
        guard let body = value as? [String: Any] else { throw UpgradeError("preset \(name) is not an object") }
        var preset = UpgradePreset(name: name)
        if let horizon = body["freeHorizonWaves"] {
            guard let waves = number(horizon), waves >= 0, waves == waves.rounded() else { throw UpgradeError("preset \(name): freeHorizonWaves is a whole number of waves") }
            preset.freeHorizonWaves = Int(waves)
        }
        if let keep = body["keepCash"] {
            guard let cash = number(keep) ?? (keep as? String).flatMap(cashShown), cash >= 0 else { throw UpgradeError("preset \(name): keepCash is an amount of cash") }
            preset.keepCash = cash
        }
        guard let entries = body["buy"] as? [[String: Any]] else { throw UpgradeError("preset \(name) has no \"buy\" list") }
        for (place, entry) in entries.enumerated() {
            let at = "preset \(name), buy entry \(place + 1)"
            guard let stat = entry["stat"] as? String else { throw UpgradeError("\(at) has no \"stat\"") }
            guard let info = table.named(stat) else { throw UpgradeError("\(at): no upgrade is called \"\(stat)\"") }
            var to: Int? = nil
            if let text = entry["to"] as? String {
                guard text.lowercased() == "max" else { throw UpgradeError("\(at): \"to\" is a level or \"max\"") }
            } else if let level = number(entry["to"]) {
                guard level >= 0, level == level.rounded() else { throw UpgradeError("\(at): \"to\" is a whole level") }
                guard Int(level) <= info.maxLevel else { throw UpgradeError("\(at): \(info.name) goes no higher than \(info.maxLevel)") }
                to = Int(level)
            } else {
                throw UpgradeError("\(at) has no \"to\" (a level, or \"max\")")
            }
            var fromWave: Int? = nil
            if let wave = entry["fromWave"] {
                guard let w = number(wave), w >= 0, w == w.rounded() else { throw UpgradeError("\(at): fromWave is a wave number") }
                fromWave = Int(w)
            }
            preset.buy.append(PresetEntry(key: info.key, name: info.name, to: to, fromWave: fromWave))
        }
        presets[name] = preset
    }
    return presets
}

func loadPresets(_ path: String = upgradePresetsPath, table: UpgradeTable) throws -> [String: UpgradePreset] {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw UpgradeError("\(path) is missing. upgrade-presets.example.json beside it shows the form.")
    }
    return try parsePresets(data, table: table)
}

/// The preset `asked` names, or with "auto" the one named like the card preset in use. Nil with
/// the reason when there is none.
func choosePreset(_ asked: String, from presets: [String: UpgradePreset], cardPreset: String?) -> (preset: UpgradePreset?, why: String) {
    let wanted = asked.lowercased() == "auto" ? cardPreset : asked
    guard let name = wanted else { return (nil, "the export does not say which card preset is in use") }
    if let preset = presets.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value {
        return (preset, asked.lowercased() == "auto" ? "the card preset in use is \(name)" : "asked for")
    }
    return (nil, "there is no preset called \(name) (there are: \(presets.keys.sorted().joined(separator: ", ")))")
}

// MARK: - What to buy now

struct PlannedBuy: Sendable, Equatable {
    var key: UpgradeKey
    var name: String
    var levels: Int
    var cost: Double
    /// The stat's level and levels gained before the purchase.
    var fromLevel: Int
    var fromGained: Int
}

struct UpgradePlan: Sendable {
    var buys: [PlannedBuy] = []
    var cash: Double = 0
    var spent: Double = 0
    /// The entry the plan stopped at for want of cash, and what it still needs.
    var waitingFor: (name: String, levels: Int, cost: Double?)? = nil
    /// Entries passed over, and why: met, left to free upgrades, not yet their wave.
    var notes: [String] = []
}

/// What `cash` buys of `preset` now, in its order. An entry is bought as far as it wants; the
/// first that cash does not cover is bought as far as cash goes, and the plan stops there: what is
/// after it waits until it is met (a priority list saves up for its next entry).
///
/// An entry wants its target less the level, less the free levels the stat is expected to get
/// within the preset's horizon, at the rate this battle has given it so far.
func planPurchases(_ preset: UpgradePreset, table: UpgradeTable, levels: RunLevels, wave: Int, cash: Double,
                   unavailable: Set<UpgradeKey> = []) -> UpgradePlan {
    var plan = UpgradePlan(cash: cash)
    var left = max(0, cash - preset.keepCash)
    var planned: [UpgradeKey: Int] = [:]
    for entry in preset.buy {
        guard let info = table[entry.key] else { continue }
        if let from = entry.fromWave, wave < from { plan.notes.append("\(info.name): from wave \(from)"); continue }
        if unavailable.contains(entry.key) { plan.notes.append("\(info.name): not on the panel"); continue }
        let level = levels.level(entry.key) + (planned[entry.key] ?? 0)
        let target = min(entry.to ?? info.maxLevel, info.maxLevel)
        let need = target - level
        guard need > 0 else { continue }
        let free = levels.freeRate(entry.key).map { Int(($0 * Double(preset.freeHorizonWaves)).rounded(.down)) } ?? 0
        let want = need - free
        guard want > 0 else { plan.notes.append("\(info.name): \(need) to go, left to free upgrades (\(free) expected)"); continue }
        let gained = levels.gained(entry.key) + (planned[entry.key] ?? 0)
        let buy = info.affordable(gained: gained, cash: left, limit: want)
        if buy > 0, let cost = info.cost(gained: gained, levels: buy) {
            plan.buys.append(PlannedBuy(key: entry.key, name: info.name, levels: buy, cost: cost, fromLevel: level, fromGained: gained))
            planned[entry.key, default: 0] += buy
            left -= cost
            plan.spent += cost
        }
        if buy < want {
            plan.waitingFor = (info.name, want - buy, info.cost(gained: gained + buy, levels: want - buy))
            break
        }
    }
    return plan
}
