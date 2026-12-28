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
    /// Every Workshop preset's levels, flat: preset p's stat s at p times the workshop list's length
    /// plus s (the SDK's `normalizePresetLevelMatrix`; 100 entries to a 20-long list on 2026-12-17).
    var presetWorkshopField: String { "Preset" + workshopField }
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
    /// What a wave's interest comes to (`InterestTable`). Nil from a table written before it was
    /// added: then no cash is held for it.
    let interest: InterestTable?
    private let byKey: [UpgradeKey: UpgradeInfo]
    private let byName: [String: UpgradeInfo]

    init(upgrades: [UpgradeInfo], source: String = "", interest: InterestTable? = nil) {
        self.upgrades = upgrades.sorted { $0.key < $1.key }
        self.source = source
        self.interest = interest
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
    /// A tab's upgrades by their places; none for no tab.
    func keys(on tab: UpgradeTab?) -> Set<UpgradeKey> { Set(upgrades.lazy.map(\.key).filter { $0.tab == tab }) }
}

struct UpgradeError: Error, Equatable, CustomStringConvertible {
    var message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

var upgradeTablePath: String { "\(packageFolder?.path ?? ".")/in-run-upgrades.json" }

func parseUpgradeTable(_ data: Data) throws -> UpgradeTable {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = root["upgrades"] as? [[String: Any]] else {
        throw UpgradeError("the table of the game's upgrades is not in the form the capture knows")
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
    return UpgradeTable(upgrades: upgrades, source: root["source"] as? String ?? "", interest: (root["interest"] as? [String: Any]).flatMap(InterestTable.init))
}

// MARK: - Interest
//
// A wave pays interest on the cash held at its end, up to a cap: `rate` × the cash, and never more
// than `max`. The rate is the Interest / Wave table's value at the stat's level times the Interest
// lab's multiplier; the cap is the Max Interest lab's ($50 with none, $5,000 at level 11, $15,000
// at 15). in-run-upgrades.ts writes both from TheTowerSDK and the wiki (it says why the cap is not
// the SDK's), and the labs' levels are the export's `ResearchLevel`.
//
// The cash that earns the cap is max ÷ rate: $72.6K with Interest / Wave at 99, the Interest lab at
// 8 and Max Interest at 11. Buying never takes the cash under it. The wave's own Cash / Wave lands
// before interest is paid, which is left out, so a little more than needed is held. Interest perks,
// module effects and vault upgrades raise the rate, and are left out too: they only lower what is
// needed. The Cash enhancement raises the cap and is not counted (the account this was made on has
// none; the wiki's pages disagree on how much it adds).

struct InterestTable: Sendable, Equatable {
    /// The upgrade the rate goes by ("Interest / Wave").
    var upgrade: String
    /// `rates[level]`: the table's rate at that level, as a fraction (0.0594 at 99).
    var rates: [Double]
    /// The Interest lab: its research index, and what each level adds to the multiplier.
    var labIndex: Int
    var labStep: Double
    /// The Max Interest lab: its research index, and the cap at each of its levels from 0.
    var maxLabIndex: Int
    var maxByLab: [Double]

    init(upgrade: String, rates: [Double], labIndex: Int, labStep: Double, maxLabIndex: Int, maxByLab: [Double]) {
        self.upgrade = upgrade
        self.rates = rates
        self.labIndex = labIndex
        self.labStep = labStep
        self.maxLabIndex = maxLabIndex
        self.maxByLab = maxByLab
    }

    /// The table's `interest` object, as in-run-upgrades.ts writes it.
    init?(_ object: [String: Any]) {
        guard let upgrade = object["upgrade"] as? String, let rates = object["rates"] as? [NSNumber], !rates.isEmpty,
              let lab = object["lab"] as? [String: Any], let labIndex = lab["index"] as? Int, let labStep = (lab["step"] as? NSNumber)?.doubleValue,
              let maxLab = object["maxLab"] as? [String: Any], let maxLabIndex = maxLab["index"] as? Int,
              let values = maxLab["values"] as? [NSNumber], !values.isEmpty else { return nil }
        self.init(upgrade: upgrade, rates: rates.map(\.doubleValue), labIndex: labIndex, labStep: labStep,
                  maxLabIndex: maxLabIndex, maxByLab: values.map(\.doubleValue))
    }

    /// The cash that earns a wave's most interest, with the upgrade at `level` and the labs at
    /// `labs` (the export's `ResearchLevel`; a lab it does not give counts as level 0).
    func reserve(level: Int, labs: [Int]) -> InterestReserve {
        func lab(_ index: Int) -> Int { index >= 0 && index < labs.count ? max(0, labs[index]) : 0 }
        let rate = rates[min(max(0, level), rates.count - 1)] * (1 + labStep * Double(lab(labIndex)))
        let most = maxByLab[min(lab(maxLabIndex), maxByLab.count - 1)]
        return InterestReserve(cash: rate > 0 ? most / rate : 0, maxInterest: most, rate: rate)
    }
}

/// The cash held so a wave pays its most interest, and the two figures it comes from.
struct InterestReserve: Sendable, Equatable {
    var cash: Double
    var maxInterest: Double
    var rate: Double

    /// "$72.6K held for max interest ($5.00K at 6.89%/wave)".
    var text: String {
        "$\(abbreviated(cash)) held for max interest ($\(abbreviated(maxInterest)) at \(String(format: "%.2f", rate * 100))%/wave)"
    }
}

func loadUpgradeTable(_ path: String = upgradeTablePath) throws -> UpgradeTable {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw UpgradeError("the table of the game's upgrades is missing on the Mac (it is written from TheTowerSDK when a capture is started)")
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

/// The price a card's button shows: "$ 129.90M", "$375", "$1.05B". Only the forms the game writes
/// are taken: whole dollars under 1,000, or three figures at most with two decimals and a suffix.
/// A comma is the recogniser's point. "$131.03" is no price. "$131" with the ".03K" beside it lost
/// is a form the game writes, so `readUpgradePanel` joins the words of the button's line, and
/// `buyLevels` holds a price read after a buy to the one before (on 2026-12-05 and -06 seven buys
/// recorded $131 to $912 for $131.03K to $912.xxK: Vision had split the figure at its point).
func cashShown(_ text: String) -> Double? {
    let bare = text.replacingOccurrences(of: "$", with: "").filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
    guard !bare.isEmpty else { return nil }
    let repaired = repairNumber(bare)
    guard firstMatch(#"^(0|[1-9]\d{0,2})(\.\d{2}[KMBTqQsSOND])?$"#, in: repaired, caseSensitive: true) != nil else { return nil }
    return panelAmount(repaired)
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

/// How many levels a burst of taps bought, by the cash it took: the count whose price is nearest
/// what the cash fell by, when that is within half a level's price. Zero when the cash says
/// nothing (it did not fall, or one level costs less than the cash's last written digit).
///
/// A card's price is written to two decimals of its unit, so far into a battle one more level
/// does not move it: Damage's 1,360th level and its 1,361st are both "$1.31M". Read by the price
/// alone, a first tap there bought nothing, and the visit was given up with the cash unspent
/// (2026-12-02: four visits of ten, each with $38M to $108M in hand, each having bought two
/// levels it did not count). The cash is written the same way but falls by the whole price.
///
/// `step`: the levels one tap buys (`buyStep`). Only whole taps are counted, so at x100 it is the
/// price of a hundred levels that is held against the cash's last digit, and not one level's.
func levelsPaidFor(_ info: UpgradeInfo, gained: Int, cashBefore: Double, cashAfter: Double, atMost: Int, step: Int = 1) -> Int {
    let spent = cashBefore - cashAfter
    guard spent > 0, step > 0, atMost >= step, let one = info.cost(gained: gained, levels: step), one > 0 else { return 0 }
    // The cash's last written digit: a hundredth of its unit.
    let digit = pow(1000, floor(log10(max(cashBefore, 1)) / 3)) / 100
    guard one >= 2 * digit else { return 0 }
    var best = 0, miss = Double.infinity
    for levels in stride(from: step, through: atMost, by: step) {
        guard let cost = info.cost(gained: gained, levels: levels) else { break }
        if abs(cost - spent) < miss {
            best = levels
            miss = abs(cost - spent)
        }
    }
    return miss < one / 2 ? best : 0
}

// MARK: - Ten and a hundred levels a tap
//
// The panel's multiplier makes a tap buy 10 or 100 levels at the price of those levels together: there
// is no discount (the wiki's "Buy multiplier"). It saves time only, and the game stands paused for all
// of a buy: at x1 a level took about a tenth of a second (2,624 visits of 2026-12-20 to 12-26), 13 of the
// 28 minutes paused in the farm of 2026-12-25 23:05, and the multiplier takes some time to change and to
// change back. The game's "Max" is not used: it spends all the cash there is, the held cash with it.

/// How many levels a tap should buy with `levels` still to buy: 100, 10 or 1. It is asked with levels that
/// are wanted, that the cash pays for and that the stat has left, so a tap never buys past any of them.
/// (Set by the taps saved against an estimated 0.6 s for each change of the multiplier.)
func buyStep(_ levels: Int) -> Int { levels >= 200 ? 100 : levels >= 30 ? 10 : 1 }

/// The taps a buy of `levels` takes, and the changes of the multiplier, there and back; at x1
/// throughout when `steps` is false.
func tapsToBuy(_ levels: Int, steps: Bool) -> (taps: Int, changes: Int) {
    var left = max(0, levels), taps = 0, changes = 0
    while steps, buyStep(left) > 1 {
        let step = buyStep(left)
        taps += left / step
        left %= step
        changes += 1
    }
    return (taps + left, changes > 0 ? changes + 1 : 0)
}

/// Whether a card's price is what `step` levels cost with `gained` gained, as the game writes it.
func showsPrice(_ price: Double, _ info: UpgradeInfo, gained: Int, step: Int) -> Bool {
    guard let cost = info.cost(gained: gained, levels: step) else { return false }
    return abs(shownCash(cost) - price) <= price * 1e-9
}

/// How many of `sent` taps at `step` levels each bought, by the price the card shows after them: only
/// whole taps are looked for. Nil when it is the price after no such count of them.
func tapsShowing(_ price: Double, _ info: UpgradeInfo, from gained: Int, step: Int, sent: Int) -> Int? {
    (0...max(0, sent)).first { showsPrice(price, info, gained: gained + $0 * step, step: step) }
}

/// The levels gained that a card's price at `step` says, where its price at x1 (`single`) is written the
/// same for a level or two: `gained` as counted, or a neighbour after it. Nil when it is neither's price.
func gainedAtStep(_ price: Double, _ info: UpgradeInfo, counted gained: Int, single: Double, step: Int) -> Int? {
    (gained..<gained + 10).first { row in
        (row == gained || (info.prices.indices.contains(row) && shownCash(info.prices[row]) == single)) && showsPrice(price, info, gained: row, step: step)
    }
}

/// What a buy of one upgrade has counted: the levels it began at, the taps sent, and the levels
/// those taps are known to have bought.
///
/// The count goes by where the stat stands against where it began, with every tap of the buy
/// as the most it can be. It once went burst by burst: a burst whose look failed was never
/// counted, though its taps had bought (2026-12-03: Max Recovery +61 of 63, +21 of 24 and +11
/// of 15, where the cash had paid for all 63, 24 and 15), and levels a look showed late could
/// not be made up, being more than the burst they came after.
struct BuyCount: Sendable {
    let info: UpgradeInfo
    /// Levels gained this battle when the buy began.
    let start: Int
    /// The cash on the panel when it began.
    let cashAtStart: Double?
    private(set) var taps = 0
    /// The levels those taps were for: one each at x1, and ten or a hundred each at x10 and x100.
    private(set) var sent = 0
    private(set) var levels = 0
    /// Whether the cash, and not the card's price, gave the last levels counted.
    private(set) var byCash = false

    init(_ info: UpgradeInfo, start: Int, cash: Double?) {
        self.info = info
        self.start = start
        cashAtStart = cash
    }

    mutating func tapped(_ count: Int, step: Int = 1) {
        taps += max(0, count)
        sent += max(0, count) * step
    }

    /// A look after taps. `gained` is what the card says the stat has gained now (its price's
    /// row, or its last level when it shows Max), nil when the card could not be read; `cash`
    /// is the panel's. Gives the levels newly counted.
    ///
    /// The cash is asked where the card says less than the taps sent: a price far into a battle
    /// does not move for a level or two (see `levelsPaidFor`), and a card may not be read at all.
    /// `step`: the levels each tap of the buy so far was for, at the least.
    mutating func saw(gained: Int?, cash: Double?, step: Int = 1) -> Int {
        var total = levels
        if let gained = gained { total = max(total, min(sent, gained - start)) }
        if total < sent, let had = cashAtStart, let has = cash {
            let paid = levelsPaidFor(info, gained: start, cashBefore: had, cashAfter: has, atMost: sent, step: step)
            if paid > total {
                total = paid
                byCash = true
            }
        }
        let new = total - levels
        levels = total
        return new
    }

    /// What the levels counted cost, by the table.
    var cost: Double { info.cost(gained: start, levels: levels) ?? 0 }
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
    /// The upgrade tab a Dissonant run goes without, or nil for a usual battle (and for an
    /// export that does not say).
    var dissonant: DissonantTab? = nil
    /// Whether the export says at all (DissonanceActive is there): an older game's does not.
    var saysDissonance = false
    /// Whether it says the run is a Dissonant one, whichever tab it goes without.
    var dissonanceOn = false
    /// The Workshop presets' names in the game's order ("Farm", "Dissonant", "Preset 3", …), the one
    /// in use, and each preset's levels by tab (`WorkshopPresetName`, `CurrentWorkshopPreset`, the
    /// `PresetUpgradeWorkshop…` arrays). Since v29 a preset is switched on the Workshop page, for coins.
    var workshopPresetNames: [String] = []
    var workshopPreset: String? = nil
    var workshopPresetLevels: [[UpgradeTab: [Int]]] = []
    /// The name of the card preset in use ("Farm").
    var cardPreset: String? = nil
    /// Every card preset's name, in the game's order.
    var cardPresetNames: [String] = []
    /// The cards in use, by their index in the save's card arrays (`CardActive`).
    var cardsActive: [Bool] = []
    /// Each card's level, 1 to 7 (0 for one not owned), by the same index (`CardLevel`).
    var cardLevels: [Int] = []
    /// Whether the player has each card, by the same index (`CardUnlocked`).
    var cardsOwned: [Bool] = []
    /// Whether each card's mastery is unlocked, by the same index (`CardMasteryUnlocked`).
    var cardsMastery: [Bool] = []
    /// The order the life saves are taken in, by the game's ids (`LifeSavingOrder`, since game v29;
    /// LifeSaves.swift). Nil from an export that does not say.
    var lifeSavingOrder: [Int]? = nil
    /// The Vault's Energy Shield Restriction (`EnergyShieldRestrictionToggle`): a charge goes only
    /// on a hit that would be fatal.
    var shieldOnlyFatal: Bool? = nil
    /// The Vault's upgrades bought, level by id (`Vault.UpgradesLevel`).
    var vaultLevels: [Int: Int] = [:]
    /// When the export says it was written ("2026-12-04T01:30:20.821Z").
    var exportedAt: String? = nil
    /// The perks picked this battle, in the order they were picked, each with its wave.
    var perksPicked: [PerkPick] = []
    /// The game's own count of them.
    var perksPickedCount: Int? = nil
    /// The game's own count of the waves its Wave Skip card has skipped this battle.
    var wavesSkipped: Int? = nil
    /// Seconds of this battle by the clock, and by the game's (which runs at its speed).
    var realTime: Double? = nil
    var gameplayTime: Double? = nil
    /// All the cash this battle has made so far (`CashEarnedThisRound`): with `realTime`, what the
    /// battle makes a minute.
    var cashEarned: Double? = nil
    /// The game's build ("VersionNumber") and the version of its save data.
    var gameVersion: Int? = nil
    var dataVersion: Int? = nil
    /// Every lab's level, by its research index (`ResearchLevel`): the Interest and Max Interest
    /// labs are among them.
    var researchLevels: [Int] = []
    /// The perks banned and the Auto Pick ranking, as they stand for the next battle. Nil from an
    /// export that does not say.
    var perkChoices: PerkChoices? = nil
    /// The utility tab's workshop enhancements (`EnhancementUtilityLevel`). The Cash one raises max
    /// interest, which the interest reserve does not count.
    var utilityEnhancements: [Int] = []
    /// The account's tournaments (`LeagueID`, `HighestLeague`, `TournamentNumber`,
    /// `TournamentJoined`, `TournamentRecords`): nil from an export that does not say.
    var tournaments: RemoteTournament? = nil

    /// What an export says of the battle under way, as the `gameExport` event records it: the
    /// record of what the game itself counted, to set beside what the tool read off the screen.
    var eventFields: [String: Any] {
        var fields: [String: Any] = ["writtenAt": captureStampName(writtenAt), "perksPicked": perksPicked.map(\.fields)]
        if let count = perksPickedCount { fields["perksPickedCount"] = count }
        if let wave = wave { fields["wave"] = wave }
        if let tier = tier { fields["tier"] = tier }
        if let cash = cash { fields["cash"] = cash }
        if let preset = cardPreset { fields["cardPreset"] = preset }
        if let skipped = wavesSkipped { fields["wavesSkipped"] = skipped }
        if let seconds = realTime { fields["realTime"] = (seconds * 10).rounded() / 10 }
        if let seconds = gameplayTime { fields["gameplayTime"] = (seconds * 10).rounded() / 10 }
        if let earned = cashEarned { fields["cashEarned"] = earned.rounded() }
        if let version = gameVersion { fields["gameVersion"] = version }
        for tab in UpgradeTab.allCases {
            if let run = levels[tab] { fields["\(tab.rawValue)Levels"] = run }
            if let free = freeThisRound[tab] { fields["\(tab.rawValue)Free"] = free }
        }
        return fields
    }

    func workshopLevel(_ key: UpgradeKey) -> Int {
        workshop[key.tab].flatMap { key.index < $0.count ? $0[key.index] : nil } ?? 0
    }

    /// The Workshop presets the apps offer: those with levels kept. The game names five slots
    /// whether or not they are unlocked ("Preset 3" to "Preset 5" on 2026-12-17, with only Farm and
    /// Dissonant on the page), and a slot never saved keeps nothing but zeros, as the SDK's
    /// `presetHasStoredSnapshot` judges. The page's own buttons have the last word at a switch.
    var workshopPresetsSaved: [String] {
        workshopPresetNames.enumerated().compactMap { index, name in
            guard index < workshopPresetLevels.count else { return nil }
            return workshopPresetLevels[index].values.contains { $0.contains { $0 > 0 } } ? name : nil
        }
    }

    /// A Workshop preset's levels by name, as the export keeps them; nil for a name it does not have.
    func workshopLevels(ofPreset name: String) -> [UpgradeTab: [Int]]? {
        guard let index = workshopPresetNames.firstIndex(where: { presetNameKey($0) == presetNameKey(name) }),
              index < workshopPresetLevels.count, !workshopPresetLevels[index].isEmpty else { return nil }
        return workshopPresetLevels[index]
    }
    func runLevel(_ key: UpgradeKey) -> Int? {
        levels[key.tab].flatMap { key.index < $0.count ? $0[key.index] : nil }
    }
}

/// A perk the game took, as its export lists it: `{"Wave": 1350, "Perk": 10}`. One wave may have
/// several: on the run of 2026-12-04 the game took twelve at wave 1350, when a third Perk Wave
/// Requirement brought the waves a perk needs below what had already gone by.
struct PerkPick: Sendable, Equatable {
    /// The wave it was taken at, when the export says.
    var wave: Int?
    /// The perk, as the game numbers it (the index of TheTowerSDK's perk catalog).
    var perk: Int

    init(wave: Int?, perk: Int) {
        self.wave = wave
        self.perk = perk
    }

    /// An entry of the export's list. (A bare number, the perk alone, is taken too.)
    init?(_ value: Any) {
        if let entry = value as? [String: Any] {
            guard let perk = number(field(entry, "Perk")) else { return nil }
            self.init(wave: number(field(entry, "Wave")).map { Int($0) }, perk: Int(perk))
        } else if let perk = number(value) {
            self.init(wave: nil, perk: Int(perk))
        } else {
            return nil
        }
    }

    var fields: [String: Any] {
        var fields: [String: Any] = ["perk": perk]
        if let wave = wave { fields["wave"] = wave }
        return fields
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
    // The game's DissonanceType: None 0, Attack 1, Defense 2, Utility 3, UltimateWeapon 4 (the SDK's
    // DISSONANCE_TYPE_ENUM; a run with Utility disabled wrote 3 on 2026-12-09).
    if let active = flag(field(root, "DissonanceActive")) {
        export.saysDissonance = true
        export.dissonanceOn = active
        let kinds: [Int: DissonantTab] = [1: .attack, 2: .defense, 3: .utility, 4: .weapons]
        export.dissonant = active ? number(field(root, "DissonanceSelected")).flatMap { kinds[Int($0)] } : nil
    }
    export.cash = number(field(root, "Cash"))
    export.exportedAt = field(root, "ExportedAt") as? String
    for tab in UpgradeTab.allCases {
        if let levels = field(root, tab.levelsField) as? [Any] { export.levels[tab] = levels.map { number($0).map { Int($0) } ?? 0 } }
        if let levels = field(root, tab.workshopField) as? [Any] { export.workshop[tab] = levels.map { number($0).map { Int($0) } ?? 0 } }
        if let locked = field(root, tab.lockedFromFreeField) as? [Any] { export.lockedFromFree[tab] = locked.map { flag($0) ?? false } }
        if let free = number(field(root, tab.freeThisRoundField)) { export.freeThisRound[tab] = Int(free) }
    }
    if let picked = field(root, "PerksPicked") as? [Any] { export.perksPicked = picked.compactMap(PerkPick.init) }
    export.perksPickedCount = number(field(root, "PerksPickedCount")).map { Int($0) }
    export.wavesSkipped = number(field(root, "WavesSkippedThisRound")).map { Int($0) }
    export.realTime = number(field(root, "RealTimeThisRound"))
    export.gameplayTime = number(field(root, "GameplayTimeThisRound"))
    export.cashEarned = number(field(root, "CashEarnedThisRound"))
    export.gameVersion = number(field(root, "VersionNumber")).map { Int($0) }
    export.tournaments = tournamentsOf(root)
    export.dataVersion = number(field(root, "DataVersion")).map { Int($0) }
    if let active = field(root, "CardActive") as? [Any] { export.cardsActive = active.map { flag($0) ?? false } }
    if let owned = field(root, "CardUnlocked") as? [Any] { export.cardsOwned = owned.map { flag($0) ?? false } }
    if let levels = field(root, "CardLevel") as? [Any] { export.cardLevels = levels.map { number($0).map { Int($0) } ?? 0 } }
    if let mastery = field(root, "CardMasteryUnlocked") as? [Any] { export.cardsMastery = mastery.map { flag($0) ?? false } }
    if let labs = field(root, "ResearchLevel") as? [Any] { export.researchLevels = labs.map { number($0).map { Int($0) } ?? 0 } }
    if let order = field(root, "LifeSavingOrder") as? [Any] { export.lifeSavingOrder = order.compactMap { number($0).map { Int($0) } } }
    export.shieldOnlyFatal = flag(field(root, "EnergyShieldRestrictionToggle"))
    if let vault = field(root, "Vault") as? [String: Any] { export.vaultLevels = vaultLevels(vault) }
    export.perkChoices = perkChoicesOf(root, labs: export.researchLevels)
    if let levels = field(root, "EnhancementUtilityLevel") as? [Any] { export.utilityEnhancements = levels.map { number($0).map { Int($0) } ?? 0 } }
    if let names = field(root, "WorkshopPresetName") as? [Any] {
        export.workshopPresetNames = names.map { ($0 as? String ?? "").trimmingCharacters(in: .whitespaces) }
        if let current = number(field(root, "CurrentWorkshopPreset")).map({ Int($0) }), current >= 0, current < names.count {
            export.workshopPreset = export.workshopPresetNames[current]
        }
        var presets = Array(repeating: [UpgradeTab: [Int]](), count: names.count)
        for tab in UpgradeTab.allCases {
            guard let width = export.workshop[tab]?.count, width > 0,
                  let flat = field(root, tab.presetWorkshopField) as? [Any], flat.count % width == 0 else { continue }
            let levels = flat.map { number($0).map { Int($0) } ?? 0 }
            for preset in 0..<min(names.count, levels.count / width) {
                presets[preset][tab] = Array(levels[(preset * width)..<((preset + 1) * width)])
            }
        }
        export.workshopPresetLevels = presets
    }
    if let names = field(root, "PresetName") as? [Any] {
        export.cardPresetNames = names.compactMap { $0 as? String }
        if let current = number(field(root, "CurrentPreset")).map({ Int($0) }), current >= 0, current < names.count {
            export.cardPreset = names[current] as? String
        }
    }
    return export
}

/// A moment as the run's files write one ("2026-12-03T16-00-32-821").
func captureStampName(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss-SSS"
    return formatter.string(from: date)
}

/// When the file was last written, or nil when it is not there.
func modifiedAt(_ path: String) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
}

/// The account's tournaments as an export says them, the last five results the newest last.
func tournamentsOf(_ root: [String: Any]) -> RemoteTournament? {
    guard root["LeagueID"] != nil || root["TournamentRecords"] != nil else { return nil }
    let int = { (value: Any?) -> Int? in (value as? NSNumber)?.intValue }
    var said = RemoteTournament()
    said.league = leagueName(int(root["LeagueID"]))
    said.highestLeague = leagueName(int(root["HighestLeague"]))
    said.number = int(root["TournamentNumber"]).flatMap { $0 > 0 ? $0 : nil }
    said.joined = root["TournamentJoined"] as? Bool
    let records = (root["TournamentRecords"] as? [[String: Any]] ?? []).compactMap { record -> RemoteTournament.Result? in
        guard let number = int(record["TournamentNumber"]), let date = record["Date"] as? String,
              let wave = int(record["Wave"]), let rank = int(record["Rank"]) else { return nil }
        return RemoteTournament.Result(number: number, date: date, league: leagueName(int(record["LeagueID"])), wave: wave, rank: rank)
    }
    said.results = Array(records.suffix(5))
    return said
}

/// Whether macOS refuses this process the export's contents, though the file is there: the game's
/// container is another app's data, and the app responsible for the tool (the terminal, or the Mac
/// app that started it) needs leave to read it (Privacy & Security). The file's date is still
/// given, so it is found; only reading it fails, with EPERM (2026-12-12, the Mac app's first runs).
func exportReadRefused(_ path: String) -> Bool {
    let handle = open(path, O_RDONLY)
    if handle >= 0 { close(handle); return false }
    return errno == EPERM || errno == EACCES
}

/// What is said when it is.
let exportRefusedText = "The game's export cannot be read: macOS keeps another app's data from the capture. In System Settings, "
    + "Privacy & Security, give the app that started the capture (TowerCollect, or the terminal) App Data or Full Disk Access, and start it again"

extension GameExport {
    /// What the export says of the kind of the battle it was written in: the tab a Dissonant run
    /// goes without ("Utility"), "" for a usual battle, nil where it does not say (an older game's
    /// export, or one written with no battle on, whose word is of the battle before).
    var battleKindSaid: String? {
        guard saysDissonance, roundActive != false else { return nil }
        return dissonant?.name ?? ""
    }

    /// The same, as the choice of upgrades goes by it. Nil where the export does not say. Whether
    /// the battle is the one in hand is for the caller to know (`exportBelongs`).
    var battleKind: BattleKind? {
        guard saysDissonance, roundActive != false else { return nil }
        return dissonanceOn ? .dissonant(dissonant) : .usual
    }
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
    /// What the export before this one said of the battle's cash and clock, when both are of this
    /// battle: the cash a minute goes by the two.
    private(set) var earlier: CashClock? = nil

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
        // The export before, kept for the cash a minute, when this one is later in the same battle.
        if let before = self.export.flatMap(CashClock.init), let now = CashClock(export), now.seconds > before.seconds, now.earned >= before.earned {
            earlier = before
        }
        self.export = export
        baseAt = export.writtenAt
        seen = [:]
    }

    /// The cash this battle makes in a minute of the clock, by the game's own count of the cash
    /// earned: over the time between the last two exports (the game writes one every five minutes),
    /// or over the whole battle so far when there is one export only. Nil before any export of the
    /// battle, and from an export that does not say.
    func cashPerMinute() -> Double? {
        guard let now = export.flatMap(CashClock.init), now.seconds > 0 else { return nil }
        if let before = earlier, now.seconds - before.seconds >= CashClock.leastSeconds {
            return (now.earned - before.earned) / (now.seconds - before.seconds) * 60
        }
        return now.earned / now.seconds * 60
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

    /// The upgrade's own info pop-up said its level ("Current Level 2009"): that is the level from
    /// here on, whatever was counted, above it or below. A level the stat cannot have, below its
    /// workshop level or above its most (`maxLevel`), is a misread and is not taken: taken, it
    /// steered what was bought until the next export. False when it was not taken.
    @discardableResult
    mutating func shown(_ key: UpgradeKey, level: Int, maxLevel: Int? = nil) -> Bool {
        guard level >= workshopLevel(key), maxLevel.map({ level <= $0 }) ?? true else { return false }
        seen[key] = level - (base[key] ?? 0) - boughtSince(key, baseAt)
        return true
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
    /// before the export was written, and no more than its share of what the game counts for its tab.
    ///
    /// The tool knows only what this process bought. A start by `./capture` after a crash, or a capture begun
    /// over a battle in hand, has bought nothing yet: every level gained before it read as free, a stat's rate
    /// was several times its own, and its rungs were passed over as "left to free upgrades" for the rest of the
    /// battle (seen in the code on 2026-12-27). The game counts the free levels of each tab itself
    /// (`Free…UpgradesThisRound`: 127 a tab at wave 190, 631 at 900 and 1,738 at 3,124 on the farm of that day,
    /// some 0.7 a wave), so where the stats of a tab seem to have had more than that between them, each is
    /// brought down by the same part. Which stat the levels bought before were of is not known: by the part,
    /// the tab's sum is right, and a stat bought much of is still said to have had too many.
    func freeSoFar(_ key: UpgradeKey) -> Int? {
        guard let export = export, let own = notBought(key, in: export) else { return nil }
        guard let counted = export.freeThisRound[key.tab] else { return own }
        // (Every stat the export lists for the tab, whether or not the table has it.)
        let all = (0..<(export.levels[key.tab]?.count ?? 0)).reduce(0) { $0 + (notBought(UpgradeKey(tab: key.tab, index: $1), in: export) ?? 0) }
        guard all > counted, all > 0 else { return own }
        return Int((Double(own) * Double(max(0, counted)) / Double(all)).rounded(.down))
    }

    /// A stat's gain in an export, less what this process had bought of it by then.
    private func notBought(_ key: UpgradeKey, in export: GameExport) -> Int? {
        guard let run = export.runLevel(key) else { return nil }
        return max(0, run - (workshop[key] ?? export.workshopLevel(key)) - boughtBefore(key, export.writtenAt))
    }

    /// Free levels a wave, as this battle has gone so far. Nil before an export from wave 10 on:
    /// fewer waves say little.
    func freeRate(_ key: UpgradeKey) -> Double? {
        guard let wave = export?.wave, wave >= 10, let free = freeSoFar(key) else { return nil }
        return Double(free) / Double(wave)
    }
}

/// The cash a battle had earned at a moment of its clock, as an export says both.
struct CashClock: Sendable, Equatable {
    var earned: Double
    var seconds: Double
    /// Two exports nearer than this are not a rate: a few seconds' cash says little.
    static let leastSeconds = 30.0

    init(earned: Double, seconds: Double) {
        self.earned = earned
        self.seconds = seconds
    }
    init?(_ export: GameExport) {
        guard let earned = export.cashEarned, let seconds = export.realTime else { return nil }
        self.init(earned: earned, seconds: seconds)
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
// preset, by its name. A preset may name other card presets it also serves ("cardPresets").
// A preset for a Dissonant run says which tab the run goes without ("dissonant"), and answers to
// that and to no card preset: the cards in use do not say what kind of run it is. It may also say
// which cards such a run is played with ("cards", CardLoadout.swift). Since 2026-12-24 a preset for
// usual battles may say its cards too: those are set only when asked (--cards-set), never before a
// battle, and are there so that the deck a list was written for is written down beside it.
// upgrade-presets.example.json shows the form.

struct PresetEntry: Sendable, Equatable {
    var key: UpgradeKey
    var name: String
    /// The in-run level to reach; nil is the upgrade's highest (or what `gain` says).
    var to: Int?
    /// Not before this wave.
    var fromWave: Int?
    /// Levels gained this battle to reach, in place of `to`: the workshop's level and this many
    /// more. Cash prices go by the levels gained, so a rung written this way costs the same
    /// whatever the workshop's level, and stays where it is when the workshop's is raised.
    var gain: Int? = nil
    /// How many of the preset's brackets a turn of this stat is, under `bracketMinutes`.
    var brackets: Int = 1

    /// The in-run level the entry is after, for a stat whose workshop level is `workshop`.
    func target(workshop: Int, maxLevel: Int) -> Int {
        min(gain.map { workshop + $0 } ?? to ?? maxLevel, maxLevel)
    }
}

/// The cards a preset's battles are played with: the game's card preset they are put in, and the cards
/// in the order they are wanted. As many as there are slots are put in; any after those stand in
/// for a card that cannot be (one not owned, or not found on the screen).
struct CardSet: Sendable, Equatable {
    var preset: String
    var equip: [String]
}

struct UpgradePreset: Sendable, Equatable {
    var name: String
    /// The tab the Dissonant runs it is for go without. Nil: a preset for usual battles.
    var dissonant: DissonantTab? = nil
    /// The cards those runs are played with, when it says.
    var cards: CardSet? = nil
    /// It is also the preset every tournament is bought for by, whatever card preset is in use
    /// ("tournament": true, since 2026-12-24). It still answers to card presets as any other does.
    var tournament = false
    /// The card swapped in its battles once Demon Mode has fired, when it says (CardSwap.swift).
    var afterDemonMode: CardSwapOrder? = nil
    /// The card swapped in its battles from a wave on, when it says: one of the two, never both.
    var lateSwap: CardSwapOrder? = nil
    /// The perks never offered in its battles and the order the game picks them in, when it says
    /// (PerkLoadout.swift).
    var perks: PerkSet? = nil
    /// Other card presets this one is also bought by under "auto", beside the one of its own name.
    var cardPresets: [String] = []
    /// How far ahead free upgrades are counted on: levels a stat is expected to get free within
    /// this many waves are not bought.
    var freeHorizonWaves: Int = 0
    /// Cash never spent (Project Funding goes by the cash held).
    var keepCash: Double = 0
    /// A visit every this many waves, beside the one each export of the battle brings. The game
    /// writes its export every five minutes, and a battle on a high tier can be over in less: the
    /// T14 pushes of 2026-12-04 lasted 3m56s and 5m18s, and were bought for at wave 28 once, and
    /// not at all. Nil: only when the export is written.
    var everyWaves: Int? = nil
    /// Stats take turns, each spending this many minutes of the battle's cash (`cashPerMinute`)
    /// before the next has its turn. Nil: the list is a strict order, each entry finished before
    /// the next is begun.
    var bracketMinutes: Double? = nil
    var buy: [PresetEntry] = []
}

/// Whether a visit is due by a preset's `everyWaves`: that many waves since the last visit this
/// battle (or since its start), and the battle's levels known: it was seen from its start, or an
/// export of it has been read. A battle met part way, with no export of its own yet, is not bought
/// for: the workshop levels are not its levels.
func waveVisitDue(every: Int?, wave: Int, lastVisitWave: Int?, levelsKnown: Bool) -> Bool {
    guard let every = every, every > 0, levelsKnown else { return false }
    return wave >= (lastVisitWave ?? 0) + every
}

var upgradePresetsPath: String { "\(packageFolder?.path ?? ".")/upgrade-presets.json" }

/// A preset's name or a card preset's, made comparable: case and the spaces around it do not count.
func presetNameKey(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

/// The keys a preset and one of its buy entries may have. Any other is refused: a key misspelt
/// ("fromwave") would otherwise be passed over, and the entry bought from wave 0.
private let presetKeys: Set<String> = ["freeHorizonWaves", "keepCash", "everyWaves", "bracketMinutes", "buy", "cardPresets", "dissonant", "tournament", "cards", "afterDemonMode", "lateSwap", "perks", "notes", "why"]
private let presetEntryKeys: Set<String> = ["stat", "to", "gain", "brackets", "fromWave", "notes", "why"]
private func unknownKeys(_ object: [String: Any], known: Set<String>) -> [String] {
    object.keys.filter { !known.contains($0) && !$0.hasPrefix("_") && !$0.hasPrefix("$") }.sorted()
}

/// `cards` is the game's cards by name and `perks` its perks, to refuse one that is not there; nil
/// (cards.json or perks.json is missing), they are taken as written.
func parsePresets(_ data: Data, table: UpgradeTable, cards: CardCatalog? = nil, perks: PerkCatalog? = nil) throws -> [String: UpgradePreset] {
    let parsed: Any
    do {
        parsed = try JSONSerialization.jsonObject(with: data)
    } catch {
        // The parser's own words say where: "Unexpected character } around line 12, column 3."
        let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription
        throw UpgradeError("the upgrade presets could not be read: \(detail)")
    }
    guard let root = parsed as? [String: Any] else {
        throw UpgradeError("the upgrade presets are not a list of presets by name")
    }
    var presets: [String: UpgradePreset] = [:]
    // Which preset answers to each card preset's name, to refuse two that claim the same one.
    var claimed: [String: String] = [:]
    // And which answers to each kind of Dissonant run.
    var dissonant: [DissonantTab: String] = [:]
    var tournaments: String? = nil
    for name in root.keys.sorted() where !name.hasPrefix("$") && !name.hasPrefix("_") {
        guard let body = root[name] as? [String: Any] else { throw UpgradeError("preset \(name) is not an object") }
        let unknown = unknownKeys(body, known: presetKeys)
        guard unknown.isEmpty else {
            throw UpgradeError("preset \(name) has \(unknown.count == 1 ? "a key that means" : "keys that mean") nothing: \(unknown.joined(separator: ", ")) (a preset has: \(presetKeys.sorted().joined(separator: ", ")))")
        }
        var preset = UpgradePreset(name: name)
        if let horizon = body["freeHorizonWaves"] {
            guard let waves = number(horizon), waves >= 0, waves == waves.rounded() else { throw UpgradeError("preset \(name): freeHorizonWaves is a whole number of waves") }
            preset.freeHorizonWaves = Int(waves)
        }
        if let keep = body["keepCash"] {
            guard let cash = number(keep) ?? (keep as? String).flatMap(cashShown), cash >= 0 else { throw UpgradeError("preset \(name): keepCash is an amount of cash") }
            preset.keepCash = cash
        }
        if let every = body["everyWaves"] {
            guard let waves = number(every), waves >= 1, waves == waves.rounded() else { throw UpgradeError("preset \(name): everyWaves is a whole number of waves, 1 or more") }
            preset.everyWaves = Int(waves)
        }
        if let bracket = body["bracketMinutes"] {
            guard let minutes = number(bracket), minutes > 0 else { throw UpgradeError("preset \(name): bracketMinutes is a number of minutes, more than 0") }
            preset.bracketMinutes = minutes
        }
        if let others = body["cardPresets"] {
            guard let names = others as? [String] else { throw UpgradeError("preset \(name): cardPresets is a list of card preset names") }
            preset.cardPresets = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let without = body["dissonant"] {
            guard let tab = (without as? String).flatMap({ DissonantTab(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) }) else {
                throw UpgradeError("preset \(name): dissonant is the tab the run goes without: attack, defense, utility or weapons")
            }
            if let other = dissonant[tab] { throw UpgradeError("presets \(other) and \(name) are both for a Dissonant run without \(tab.name): only one may be") }
            guard preset.cardPresets.isEmpty else { throw UpgradeError("preset \(name) is for a Dissonant run, which is not told by its cards: it has no cardPresets") }
            dissonant[tab] = name
            preset.dissonant = tab
        }
        if let said = body["tournament"] {
            guard let yes = said as? Bool else { throw UpgradeError("preset \(name): tournament is true or false") }
            if yes {
                guard preset.dissonant == nil else { throw UpgradeError("preset \(name) is for a Dissonant run: it cannot be the tournaments' too") }
                if let other = tournaments { throw UpgradeError("presets \(other) and \(name) are both for tournaments: only one may be") }
                tournaments = name
                preset.tournament = true
            }
        }
        if let set = body["cards"] {
            preset.cards = try parseCardSet(set, preset: name, catalog: cards)
        }
        if let swap = body["afterDemonMode"] { preset.afterDemonMode = try parseCardSwap(swap, preset: name, catalog: cards) }
        if let swap = body["lateSwap"] {
            preset.lateSwap = try parseCardSwap(swap, preset: name, catalog: cards, late: true)
            // (One swap a battle is what is kept, and put back.)
            if preset.afterDemonMode != nil { throw UpgradeError("preset \(name) has both afterDemonMode and lateSwap: one card is swapped in a battle, so only one of them may be there") }
        }
        if let set = body["perks"] { preset.perks = try parsePerkSet(set, preset: name, catalog: perks) }
        for answering in preset.dissonant == nil ? [name] + preset.cardPresets : [] {
            let key = presetNameKey(answering)
            if let other = claimed[key], other != name {
                throw UpgradeError("presets \(other) and \(name) both answer to the card preset \(answering.trimmingCharacters(in: .whitespacesAndNewlines)): only one may")
            }
            claimed[key] = name
        }
        guard let entries = body["buy"] as? [[String: Any]] else { throw UpgradeError("preset \(name) has no \"buy\" list") }
        for (place, entry) in entries.enumerated() {
            let at = "preset \(name), buy entry \(place + 1)"
            let unknown = unknownKeys(entry, known: presetEntryKeys)
            guard unknown.isEmpty else {
                throw UpgradeError("\(at) has \(unknown.count == 1 ? "a key that means" : "keys that mean") nothing: \(unknown.joined(separator: ", ")) (an entry has: \(presetEntryKeys.sorted().joined(separator: ", ")))")
            }
            guard let stat = entry["stat"] as? String else { throw UpgradeError("\(at) has no \"stat\"") }
            guard let info = table.named(stat) else { throw UpgradeError("\(at): no upgrade is called \"\(stat)\"") }
            var to: Int? = nil
            var gain: Int? = nil
            if entry["to"] != nil, entry["gain"] != nil {
                throw UpgradeError("\(at) has both \"to\" and \"gain\": an entry has one")
            }
            if let levels = entry["gain"] {
                guard let more = number(levels), more >= 1, more == more.rounded() else { throw UpgradeError("\(at): \"gain\" is a whole number of levels, 1 or more") }
                guard Int(more) <= info.maxLevel else { throw UpgradeError("\(at): \(info.name) goes no higher than \(info.maxLevel)") }
                gain = Int(more)
            } else if let text = entry["to"] as? String {
                guard text.lowercased() == "max" else { throw UpgradeError("\(at): \"to\" is a level or \"max\"") }
            } else if let level = number(entry["to"]) {
                guard level >= 0, level == level.rounded() else { throw UpgradeError("\(at): \"to\" is a whole level") }
                guard Int(level) <= info.maxLevel else { throw UpgradeError("\(at): \(info.name) goes no higher than \(info.maxLevel)") }
                to = Int(level)
            } else {
                throw UpgradeError("\(at) has no \"to\" (a level, or \"max\") and no \"gain\" (levels gained this battle)")
            }
            var brackets = 1
            if let weight = entry["brackets"] {
                guard let count = number(weight), count >= 1, count == count.rounded() else { throw UpgradeError("\(at): \"brackets\" is a whole number, 1 or more") }
                brackets = Int(count)
            }
            var fromWave: Int? = nil
            if let wave = entry["fromWave"] {
                guard let w = number(wave), w >= 0, w == w.rounded() else { throw UpgradeError("\(at): fromWave is a wave number") }
                fromWave = Int(w)
            }
            preset.buy.append(PresetEntry(key: info.key, name: info.name, to: to, fromWave: fromWave, gain: gain, brackets: brackets))
        }
        presets[name] = preset
    }
    return presets
}

/// A preset's "cards": { "preset": "DISSONANT", "equip": ["Health", ...] }.
private func parseCardSet(_ value: Any, preset name: String, catalog: CardCatalog?) throws -> CardSet {
    guard let body = value as? [String: Any], unknownKeys(body, known: ["preset", "equip", "notes", "why"]).isEmpty,
          let into = (body["preset"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !into.isEmpty,
          let equip = body["equip"] as? [String], !equip.isEmpty else {
        throw UpgradeError("preset \(name): cards has the game's card preset they go in (\"preset\") and the cards (\"equip\", a list of names)")
    }
    var cards: [String] = []
    for said in equip {
        let asked = said.trimmingCharacters(in: .whitespacesAndNewlines)
        var card = asked
        if let catalog = catalog {
            guard let known = catalog.index(of: asked).flatMap(catalog.name(of:)) else { throw UpgradeError("preset \(name): no card is called \"\(asked)\"") }
            card = known
        }
        guard !cards.contains(where: { presetNameKey($0) == presetNameKey(card) }) else { throw UpgradeError("preset \(name): the card \(card) is there twice") }
        cards.append(card)
    }
    return CardSet(preset: into, equip: cards)
}

/// A preset's "perks": { "ban": ["x1.80 Coins, but Tower Max Health -70%", ...], "rank": [...] }.
/// A perk is named as the catalog has it; the game's own figures ("x1.82 coins") do as well.
private func parsePerkSet(_ value: Any, preset name: String, catalog: PerkCatalog?) throws -> PerkSet {
    guard let body = value as? [String: Any], unknownKeys(body, known: ["ban", "rank", "notes", "why"]).isEmpty,
          body["ban"] == nil || body["ban"] is [String], body["rank"] == nil || body["rank"] is [String] else {
        throw UpgradeError("preset \(name): perks has the perks never offered (\"ban\") and the order they are picked in (\"rank\"), each a list of names")
    }
    var seen: [String: String] = [:]
    func read(_ key: String) throws -> [String] {
        try (body[key] as? [String] ?? []).map { said in
            var perk = said.trimmingCharacters(in: .whitespacesAndNewlines)
            if let catalog = catalog {
                guard let known = catalog.match(perk).perk else { throw UpgradeError("preset \(name): no perk is called \"\(perk)\"") }
                perk = known.name
            }
            if let other = seen[presetNameKey(perk)] {
                throw UpgradeError("preset \(name): the perk \(perk) is " + (other == key ? "there twice" : "both banned and ranked"))
            }
            seen[presetNameKey(perk)] = key
            return perk
        }
    }
    let set = PerkSet(ban: try read("ban"), rank: try read("rank"))
    guard !set.ban.isEmpty || !set.rank.isEmpty else { throw UpgradeError("preset \(name): perks names no perk: leave it out to leave the game's as they are") }
    return set
}

/// "afterDemonMode": the card taken out, the card put in, and how many waves after Demon Mode. `late`: "lateSwap",
/// the two cards and the wave it is made from, which it has to say.
private func parseCardSwap(_ value: Any, preset name: String, catalog: CardCatalog?, late: Bool = false) throws -> CardSwapOrder {
    let key = late ? "lateSwap" : "afterDemonMode"
    guard let body = value as? [String: Any], unknownKeys(body, known: ["out", "in", late ? "wave" : "waves", "notes", "why"]).isEmpty,
          let out = (body["out"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !out.isEmpty,
          let put = (body["in"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !put.isEmpty else {
        throw UpgradeError("preset \(name): \(key) has the card to take out (\"out\"), the card to put in (\"in\") and" + (late ? " the wave it is made from (\"wave\")" : ", if wanted, how many waves after (\"waves\")"))
    }
    var order = CardSwapOrder(out: out, put: put)
    if late {
        guard let from = number(body["wave"]), from >= 1, from == from.rounded() else { throw UpgradeError("preset \(name): lateSwap's \"wave\" is the wave the swap is made from, a whole number of 1 or more") }
        order.fromWave = Int(from)
    }
    if let waves = body["waves"] {
        guard let count = number(waves), count >= 0, count == count.rounded() else { throw UpgradeError("preset \(name): afterDemonMode's \"waves\" is a whole number of waves, 0 or more") }
        order.waves = Int(count)
    }
    if let why = order.refusal(catalog) { throw UpgradeError("preset \(name): \(key): \(why)") }
    if let catalog = catalog {
        order.out = catalog.index(of: out).flatMap(catalog.name(of:)) ?? out
        order.put = catalog.index(of: put).flatMap(catalog.name(of:)) ?? put
    }
    return order
}

func loadPresets(_ path: String = upgradePresetsPath, table: UpgradeTable) throws -> [String: UpgradePreset] {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw UpgradeError("there is no file of upgrade presets on the Mac yet")
    }
    return try parsePresets(data, table: table, cards: cardCatalog, perks: try? loadPerkCatalog())
}

/// Whether `--upgrades` left the choice to the card preset in use.
func upgradesAskedAuto(_ asked: String) -> Bool { presetNameKey(asked) == "auto" }

/// The preset a battle is bought for by, and why; nil with the reason when there is none.
///
/// A Dissonant run is bought for by the preset for its kind ("dissonant"), whatever was asked for:
/// Farm, chosen by name once and left so, bought for the Attack-off run of 2026-12-15, and every
/// visit of its first waves looked for Damage on a tab that reads DISABLED, the game paused for up
/// to two minutes. A preset for a Dissonant run that is asked for by name is taken as asked.
///
/// A tournament, under "auto", is bought for by the preset that says "tournament", whatever card
/// preset is in use (since 2026-12-24): the Tournament card preset held Push's seventeen cards, and
/// was kept only so that a tournament's list could be told from a climb's.
///
/// Any other battle: the preset `asked` names, or with "auto" the one that answers to the card
/// preset in use: the one of its name, or one that lists it under "cardPresets", and never one
/// for a Dissonant run. So too a Dissonant run with no preset for its kind. Names are compared
/// without their case or the spaces around them.
func choosePreset(_ asked: String, from presets: [String: UpgradePreset], cardPreset: String?, kind: BattleKind = .unknown,
                  tournament: Bool = false) -> (preset: UpgradePreset?, why: String) {
    let auto = upgradesAskedAuto(asked)
    let ordered = presets.keys.sorted().compactMap { presets[$0] }
    let there = "there are: \(presets.keys.sorted().joined(separator: ", "))"
    let named = auto ? nil : ordered.first { presetNameKey($0.name) == presetNameKey(asked) }
    if let named = named, named.dissonant != nil { return (named, "asked for") }
    // Said after the reason, when the run's own preset is missing.
    var missing = ""
    if case .dissonant(let without) = kind, let tab = without {
        if let own = ordered.first(where: { $0.dissonant == tab }) { return (own, "a Dissonant run without \(tab.name)") }
        missing = "; no preset is for a Dissonant run without \(tab.name)"
    }
    guard auto else {
        return named.map { ($0, "asked for" + missing) } ?? (nil, "there is no preset called \(asked.trimmingCharacters(in: .whitespacesAndNewlines)) (\(there))")
    }
    if tournament, let own = ordered.first(where: { $0.tournament }) { return (own, "a tournament") }
    guard let name = cardPreset?.trimmingCharacters(in: .whitespacesAndNewlines) else {
        return (nil, "the export does not say which card preset is in use" + missing)
    }
    let key = presetNameKey(name), usual = ordered.filter { $0.dissonant == nil }
    if let preset = usual.first(where: { presetNameKey($0.name) == key }) { return (preset, "the card preset in use is \(name)" + missing) }
    if let preset = usual.first(where: { $0.cardPresets.contains { presetNameKey($0) == key } }) {
        return (preset, "the card preset in use is \(name), which \(preset.name) also serves" + missing)
    }
    return (nil, "the card preset in use is \(name), and no preset is named for it (\(there))" + missing)
}

/// How long ago, in the words a line of the log has room for: "40s", "3m 10s", "2h 5m".
func ageText(_ seconds: TimeInterval) -> String {
    let whole = max(0, Int(seconds.rounded()))
    if whole < 60 { return "\(whole)s" }
    if whole < 3600 { return "\(whole / 60)m \(whole % 60)s" }
    return "\(whole / 3600)h \(whole % 3600 / 60)m"
}

/// The game rewrites its export every five minutes while it runs. One older than this was not
/// written by a game that is running now, and what it says of the card preset may be long out of date.
let exportStaleAfter: TimeInterval = 360

// MARK: - What to buy now

struct PlannedBuy: Sendable, Equatable {
    var key: UpgradeKey
    var name: String
    var levels: Int
    var cost: Double
    /// The stat's level and levels gained before the purchase.
    var fromLevel: Int
    var fromGained: Int
    /// The level the entry aims at: its target, less the free levels the stat is expected to get
    /// within the preset's horizon. A buy is never taken past it, whatever level the stat turns
    /// out to be at when its card is read.
    var aim: Int
}

/// How many of a planned buy's levels are still wanted once the card has said the stat's level:
/// none past the entry's aim, and no more than were planned (the cash was planned for those).
///
/// The plan is made from the levels the tool believes, and a card can say otherwise: levels
/// bought by hand, or by an earlier run of the tool, since the export the levels came from, and
/// free ones. Each rung of a ladder is held to its own aim, so a stat named several times in a
/// preset ("Health to 1850", then "to 1950") is not bought again for rungs it has passed.
func levelsStillWanted(_ buy: PlannedBuy, levelNow: Int) -> Int { max(0, min(buy.levels, buy.aim - levelNow)) }

/// How many of `wanted` levels can be tapped, with `gained` already gained, without taking the
/// cash under what the plan holds (`held`: the interest reserve or the preset's `keepCash`) and
/// without spending more than the plan gave the buy (`allowance`).
///
/// The plan holds that cash back once, by the levels it believed. A card can say a higher level
/// (free levels since), whose prices are higher, and taps can buy levels the count misses: the
/// planned count was tapped all the same, and what it cost over the plan came out of the held cash
/// (112 of 4,525 buying visits to 2026-12-08 ended under the $72,565 held; 2026-12-07 wave 130:
/// one level planned, its card at $408,160 with $456,520 on hand, and $48,350 left). So every
/// burst is sized by the cash the panel shows then. `cash` is as the panel writes it: the game
/// cuts, so there is at least that much, and the table's prices are whole. Nil when it was not
/// read: the allowance alone decides.
func levelsWithinReserve(_ info: UpgradeInfo, gained: Int, wanted: Int, cash: Double?, held: Double, allowance: Double) -> Int {
    guard wanted > 0 else { return 0 }
    // A hair over, so levels priced from the plan's own sums are not cut by a rounding.
    var budget = allowance * (1 + 1e-9)
    if let cash = cash { budget = min(budget, cash - held) }
    return info.affordable(gained: gained, cash: budget, limit: wanted)
}

/// The cash a planned buy may spend once its card has said the stat's levels gained (`gained`)
/// and how many of its levels are still wanted (`wanted`).
///
/// The plan priced the buy from the levels the tool had counted. Free levels land between
/// visits, so the card is often ahead, and the same levels cost a little more there: held to the
/// plan's cost, the visit paused the game and bought nothing (the T7 farm of 2026-12-08: 221 of
/// 1,716 buys, each of one level, 217 of them with the cash to pay the card's price and keep
/// what is held). So a buy whose card is ahead is given what its wanted levels cost at the
/// card's level, when that is more. Only where the cash was read (`cashRead`): there
/// `levelsWithinReserve` still keeps the held cash, and without it the plan's cost is the only
/// guard there is.
func allowanceAtCard(_ buy: PlannedBuy, _ info: UpgradeInfo, gained: Int, wanted: Int, cashRead: Bool) -> Double {
    guard cashRead, wanted > 0, gained > buy.fromGained, let cost = info.cost(gained: gained, levels: wanted) else { return buy.cost }
    return max(buy.cost, cost)
}

/// How far under the held cash a buy left the cash, when it did: the buy took cash (`cashAfter`
/// is less than `cashBefore`) and what is left is less than `held`. Nil otherwise, and where
/// either was not read. `levelsWithinReserve` is there so that this never happens; when it does
/// all the same (a cash misread, taps that bought more than one level each), the log says so.
func overspend(cashBefore: Double?, cashAfter: Double?, held: Double) -> Double? {
    guard held > 0, let before = cashBefore, let after = cashAfter, after < before, after < held else { return nil }
    return held - after
}

/// Whose turn it is to be bought, under a preset's `bracketMinutes`: stats take turns in the
/// order of the list, and a turn is over once its bracket of cash has gone on the stat.
struct BracketTurns: Sendable, Equatable {
    /// The stats that have had their turn in the round of turns under way.
    var served: Set<UpgradeKey> = []
    /// The stat on turn, and the cash that has gone on it this turn.
    var onTurn: UpgradeKey? = nil
    var spent: Double = 0
}

struct UpgradePlan: Sendable {
    var buys: [PlannedBuy] = []
    var cash: Double = 0
    var spent: Double = 0
    /// Cash the plan does not spend: the preset's `keepCash` or the interest reserve, whichever is more.
    var held: Double = 0
    /// What a wave's most interest needs held, when the table says.
    var interest: InterestReserve? = nil
    /// The entry the plan stopped at for want of cash, and what it still needs.
    var waitingFor: (name: String, levels: Int, cost: Double?)? = nil
    /// Entries passed over, and why: met, left to free upgrades, not yet their wave.
    var notes: [String] = []
    /// The cash a turn is, when the preset's stats take turns (`bracketMinutes`) and the battle's
    /// cash a minute is known. Nil: the list was bought as a strict order.
    var bracket: Double? = nil
    /// Whose turn it is once the plan's buys are made.
    var turns = BracketTurns()
}

/// What one entry of a preset wants now: its stat's level and levels gained (with what the plan
/// has already put on the stat), the level it aims at, and how many levels that is.
private struct EntryWant {
    var entry: PresetEntry
    var info: UpgradeInfo
    var level: Int
    var gained: Int
    /// The entry's target less the free levels expected within the preset's horizon.
    var aim: Int
    var levels: Int
}

/// What `entry` wants, or why it wants nothing now (nil with no reason: its level is reached).
private func entryWant(_ entry: PresetEntry, preset: UpgradePreset, table: UpgradeTable, levels: RunLevels, wave: Int,
                       unavailable: Set<UpgradeKey>, planned: [UpgradeKey: Int]) -> (want: EntryWant?, note: String?) {
    guard let info = table[entry.key] else { return (nil, nil) }
    if let from = entry.fromWave, wave < from { return (nil, "\(info.name): from wave \(from)") }
    if unavailable.contains(entry.key) { return (nil, "\(info.name): not on the panel") }
    let level = levels.level(entry.key) + (planned[entry.key] ?? 0)
    let target = entry.target(workshop: levels.workshopLevel(entry.key), maxLevel: info.maxLevel)
    let need = target - level
    guard need > 0 else { return (nil, nil) }
    let free = levels.freeRate(entry.key).map { Int(($0 * Double(preset.freeHorizonWaves)).rounded(.down)) } ?? 0
    let want = need - free
    guard want > 0 else { return (nil, "\(info.name): \(need) to go, left to free upgrades (\(free) expected)") }
    let gained = levels.gained(entry.key) + (planned[entry.key] ?? 0)
    return (EntryWant(entry: entry, info: info, level: level, gained: gained, aim: target - free, levels: want), nil)
}

/// What `cash` buys of `preset` now, in its order. An entry is bought as far as it wants; the
/// first that cash does not cover is bought as far as cash goes, and the plan stops there: what is
/// after it waits until it is met (a priority list saves up for its next entry).
///
/// An entry wants its target less the level, less the free levels the stat is expected to get
/// within the preset's horizon, at the rate this battle has given it so far. Its target is the
/// level it names (`to`), or the workshop's level and the levels it names more (`gain`).
///
/// The cash a wave's most interest needs (`interest`) is never spent, nor the preset's `keepCash`:
/// whichever is more is held, which serves both.
///
/// A preset with `bracketMinutes` is bought by turns instead (`planByTurns`), once the battle's
/// cash a minute is known; until then it too is a strict order.
func planPurchases(_ preset: UpgradePreset, table: UpgradeTable, levels: RunLevels, wave: Int, cash: Double,
                   unavailable: Set<UpgradeKey> = [], interest: InterestReserve? = nil, turns: BracketTurns = BracketTurns()) -> UpgradePlan {
    var plan = UpgradePlan(cash: cash)
    plan.interest = interest
    plan.held = max(preset.keepCash, interest?.cash ?? 0)
    plan.turns = turns
    if let minutes = preset.bracketMinutes, let rate = levels.cashPerMinute(), rate > 0 {
        plan.bracket = minutes * rate
        planByTurns(&plan, preset: preset, table: table, levels: levels, wave: wave, unavailable: unavailable, bracket: minutes * rate)
        return plan
    }
    var left = max(0, cash - plan.held)
    var planned: [UpgradeKey: Int] = [:]
    for entry in preset.buy {
        let (wanted, note) = entryWant(entry, preset: preset, table: table, levels: levels, wave: wave, unavailable: unavailable, planned: planned)
        if let note = note { plan.notes.append(note) }
        guard let want = wanted else { continue }
        let buy = want.info.affordable(gained: want.gained, cash: left, limit: want.levels)
        if buy > 0, let cost = want.info.cost(gained: want.gained, levels: buy) {
            plan.buys.append(PlannedBuy(key: entry.key, name: want.info.name, levels: buy, cost: cost, fromLevel: want.level, fromGained: want.gained, aim: want.aim))
            planned[entry.key, default: 0] += buy
            left -= cost
            plan.spent += cost
        }
        if buy < want.levels {
            plan.waitingFor = (want.info.name, want.levels - buy, want.info.cost(gained: want.gained + buy, levels: want.levels - buy))
            break
        }
    }
    return plan
}

/// The plan of a preset whose stats take turns (`bracketMinutes`).
///
/// A stat's place is that of its first entry that still wants levels, and the turns go round the
/// stats in the list's order. A turn buys the stat's levels until `bracket` of cash (times the
/// entry's `brackets`) has gone on it, and always one level at the least, so a level that costs
/// more than a bracket is still bought; it is over sooner when the entry is met. The turn that
/// cash does not cover is bought as far as cash goes and the plan stops there: the stat keeps its
/// turn, and what it has spent of it (`BracketTurns`), until the next plan.
private func planByTurns(_ plan: inout UpgradePlan, preset: UpgradePreset, table: UpgradeTable, levels: RunLevels, wave: Int,
                         unavailable: Set<UpgradeKey>, bracket: Double) {
    var left = max(0, plan.cash - plan.held)
    var planned: [UpgradeKey: Int] = [:]
    var noted: Set<String> = []
    // Every pass buys a level or ends the plan, but for the passes that only begin a round of turns.
    for _ in 0..<100_000 {
        var active: [EntryWant] = []
        for entry in preset.buy where !active.contains(where: { $0.entry.key == entry.key }) {
            let (wanted, note) = entryWant(entry, preset: preset, table: table, levels: levels, wave: wave, unavailable: unavailable, planned: planned)
            if let note = note, noted.insert(note).inserted { plan.notes.append(note) }
            if let want = wanted { active.append(want) }
        }
        guard !active.isEmpty else { return }
        let waiting = active.filter { !plan.turns.served.contains($0.entry.key) }
        guard let want = waiting.first(where: { $0.entry.key == plan.turns.onTurn }) ?? waiting.first else {
            plan.turns = BracketTurns()
            continue
        }
        if plan.turns.onTurn != want.entry.key {
            plan.turns.onTurn = want.entry.key
            plan.turns.spent = 0
        }
        func endTurn() {
            plan.turns.served.insert(want.entry.key)
            plan.turns.onTurn = nil
            plan.turns.spent = 0
        }
        let allowance = bracket * Double(want.entry.brackets) - plan.turns.spent
        var turn = want.info.affordable(gained: want.gained, cash: max(0, allowance), limit: want.levels)
        if turn == 0 {
            // Its bracket is spent, to within a level. A turn that has bought nothing buys one level.
            guard plan.turns.spent == 0 else { endTurn(); continue }
            turn = 1
        }
        let buy = want.info.affordable(gained: want.gained, cash: left, limit: turn)
        if buy > 0, let cost = want.info.cost(gained: want.gained, levels: buy) {
            // One buy a stat and aim, however many turns it has had in this plan.
            if let place = plan.buys.firstIndex(where: { $0.key == want.entry.key && $0.aim == want.aim }) {
                plan.buys[place].levels += buy
                plan.buys[place].cost += cost
            } else {
                plan.buys.append(PlannedBuy(key: want.entry.key, name: want.info.name, levels: buy, cost: cost, fromLevel: want.level, fromGained: want.gained, aim: want.aim))
            }
            planned[want.entry.key, default: 0] += buy
            left -= cost
            plan.spent += cost
            plan.turns.spent += cost
        }
        if buy < turn {
            plan.waitingFor = (want.info.name, turn - buy, want.info.cost(gained: want.gained + buy, levels: turn - buy))
            return
        }
        endTurn()
    }
}
