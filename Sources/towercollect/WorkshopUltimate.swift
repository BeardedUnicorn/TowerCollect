// --workshop-survey: the Workshop's Ultimate tab and a weapon's info pop-up, as a look shows them.
// Pure. (The page around them is WorkshopPage.swift.)
//
// The tab, on the pictures of 2026-12-07 (1284 × 1902): under the heading, "New Ultimate Weapon"
// (0.297 down) over its price in stones ("1750", 0.328) in a button across the window; then a card
// for each weapon owned, 0.134 apart. A card's name is written across its top in the middle
// ("Chain Lightning", 0.389). Under it three boxes, their middles 0.40, 0.595 and 0.787 across,
// each with a stat's name (0.031 under the weapon's), its value (0.056: "x2", "5.00%", "3m 0s") and
// what a tap on the box costs (0.087: "5" with the stone drawn after it, which the recogniser reads
// as "0", "ø", "%" or "2", so the figure is the word's first part). A tap on a box buys a level.
//
// A tap on the weapon's drawing, at the left of its boxes, opens its info (the user, 2026-12-07: a
// tap on its name, tried first, opened nothing on any of the six). The drawing's middle is 0.21
// across and 0.061 under the name (0.060 to 0.062 on three cards of the pictures), and it spans
// 0.156 to 0.269 across, 0.025 to 0.098 under the name; the boxes begin 0.312 across.
//
// The pop-up the drawing opens: the name at the top (0.217), the weapon's drawing, what it
// does with its numbers filled in ("On Hit: 5.00% chance to cast 1 Chain Lightnings dealing 2x
// Tower Damage (scales with all Crit)."), the three stats with their values at the right (names
// about 0.32 across, values 0.69), then a box headed "Enhancements": a row for each, its words at
// the left and a figure at the right (0.75 to 0.78) for some ("Chance for Chain Lightning to apply
// Shock. 6.00%"), none for others ("Chain Lightning - Damage Module Effect").

import Foundation

/// The weapons in the order of the game's save arrays (`UltimateWeaponUnlocked`, `UltimateWeaponLevel`
/// three to a weapon), as TheTowerSDK's catalog lists them; The Dome, slot 9, came with game v30
/// (build 1320; the SDK's oracle). The export of 2026-12-07 has ten slots, the six on the tab
/// unlocked, and Chrono Field, Poison Swamp, Black Hole and The Dome not.
let ultimateWeaponNames = ["Chain Lightning", "Smart Missiles", "Death Wave", "Chrono Field", "Inner Land Mines",
                           "Golden Tower", "Poison Swamp", "Black Hole", "Spotlight", "The Dome"]

/// The weapon a name is, by its place in `ultimateWeaponNames`: as written, or a letter or two off
/// it with none other as near. Nil when it is no weapon's.
func ultimateWeaponSlot(_ text: String) -> Int? {
    let key = upgradeNameKey(latin(text))
    guard key.count >= 5 else { return nil }
    let keys = ultimateWeaponNames.map(upgradeNameKey)
    if let exact = keys.firstIndex(of: key) { return exact }
    let distances = keys.map { editDistance($0, key) }
    guard let best = distances.min(), best <= 2, distances.filter({ $0 == best }).count == 1 else { return nil }
    return distances.firstIndex(of: best)
}

/// One of a weapon card's three boxes.
struct WeaponStat: Sendable, Equatable {
    /// Which box, left to right.
    var column: Int
    var label: String?
    var value: String?
    /// What a tap costs, as written (the stone's drawing and all), and as stones.
    var cost: String?
    var costStones: Int?
    var maxed = false

    var fields: [String: Any] {
        var fields: [String: Any] = ["order": column, "maxed": maxed]
        if let label = label { fields["label"] = label }
        if let value = value { fields["value"] = value }
        if let cost = cost { fields["cost"] = cost }
        if let stones = costStones { fields["costStones"] = stones }
        return fields
    }
}

/// A weapon's card on the Ultimate tab.
struct WeaponCard: Sendable, Equatable {
    var name: String
    var slot: Int
    /// Where its name is written: a tap there opens its info.
    var nameAcross: Double
    var nameDown: Double
    var nameBox: (left: Double, right: Double, top: Double, bottom: Double)
    var stats: [WeaponStat]
    /// Its name, its drawing and its three boxes show whole.
    var whole: Bool
    /// The middle of its drawing: where a tap opens its info.
    var iconAcross: Double { weaponIconAcross }
    var iconDown: Double { nameDown + weaponIconBelow }

    static func == (a: WeaponCard, b: WeaponCard) -> Bool {
        a.name == b.name && a.slot == b.slot && a.nameAcross == b.nameAcross && a.nameDown == b.nameDown && a.stats == b.stats && a.whole == b.whole
    }
}

/// What a look shows of the Ultimate tab.
struct UltimateTabView: Sendable, Equatable {
    /// The "New Ultimate Weapon" button, its price in stones, and where it is written: never tapped.
    var newWeaponDown: Double? = nil
    var newWeaponStones: Int? = nil
    var weapons: [WeaponCard] = []
}

/// Where a weapon's drawing is: its middle across, how far under the name, and what it spans.
let weaponIconAcross = 0.21
let weaponIconBelow = 0.061
let weaponIconSpan = (across: 0.16...0.265, below: 0.025...0.098)

/// The weapon boxes' columns, across.
let weaponColumns: [Range<Double>] = [0.30..<0.50, 0.50..<0.69, 0.69..<0.92]
/// Each box's lines, by how far under the weapon's name they stand.
let weaponLabelBelow = 0.018..<0.044
let weaponValueBelow = 0.044..<0.071
let weaponCostBelow = 0.071..<0.106

/// A weapon box's cost: its first figure ("5 ø" is 5 stones), or nil.
func weaponCost(_ text: String) -> Int? {
    guard let first = latin(text).split(separator: " ").first else { return nil }
    let digits = first.replacingOccurrences(of: ",", with: "")
    return firstMatch(#"^(\d{1,6})$"#, in: digits).flatMap { Int($0[1]) }
}

func readUltimateTab(_ list: [WorkshopSpot], headingDown: Double) -> UltimateTabView {
    var view = UltimateTabView()
    if let button = list.first(where: { firstMatch(#"^New\s*Ultimate\s*Weapon"#, in: $0.text) != nil }) {
        view.newWeaponDown = button.down
        view.newWeaponStones = list.filter { $0.down > button.down + 0.01 && $0.down < button.down + 0.06 && abs($0.across - 0.5) < 0.15 }
            .compactMap { weaponCost($0.text) }.first
    }
    let titles = list.filter { abs($0.across - 0.5) < 0.1 && ultimateWeaponSlot($0.text) != nil }.sorted { $0.down < $1.down }
    for title in titles {
        var stats: [WeaponStat] = []
        for (column, band) in weaponColumns.enumerated() {
            let box = list.filter { band.contains($0.across) && $0.down > title.down + 0.01 && $0.down < title.down + weaponCostBelow.upperBound }
            func line(_ below: Range<Double>) -> String? {
                let words = box.filter { below.contains($0.down - title.down) }.sorted { $0.across < $1.across }
                return words.isEmpty ? nil : words.map(\.text).joined(separator: " ")
            }
            let cost = line(weaponCostBelow)
            let maxed = cost.map(isWorkshopMax) ?? false
            stats.append(WeaponStat(column: column, label: line(weaponLabelBelow), value: line(weaponValueBelow), cost: cost,
                                    costStones: maxed ? nil : cost.flatMap(weaponCost), maxed: maxed))
        }
        let whole = title.down > headingDown + 0.025 && title.down + weaponCostBelow.upperBound < WorkshopLayout.listBottom
        view.weapons.append(WeaponCard(name: title.text, slot: ultimateWeaponSlot(title.text)!, nameAcross: title.across, nameDown: title.down,
                                       nameBox: (title.left, title.right, Double(1 - title.word.box.maxY), Double(1 - title.word.box.minY)),
                                       stats: stats, whole: whole))
    }
    return view
}

/// What a weapon's info pop-up says.
struct UltimateInfoRead: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        var label: String
        var value: String?
    }
    /// The weapon's name, as written at the top.
    var title: String
    var slot: Int
    /// What it does, its lines joined.
    var description: String?
    /// Its three stats and their values ("Damage", "x2").
    var stats: [Row] = []
    /// The Enhancements box, line by line as written: a row's words at the left, and the figure at
    /// its right when it has one ("6.00%", "T16 W60"). A row of two lines is two here.
    var enhancements: [Row] = []

    /// Nil when the words show no weapon's pop-up: its name at the top in the middle, and the
    /// Enhancements heading under it. (The tab's own cards have the names, with stats under them,
    /// and no such heading.)
    init?(_ words: [Word]) {
        let spots = words.map(WorkshopSpot.init)
        guard let heading = spots.first(where: { firstMatch(#"^Enhancements?$"#, in: $0.text) != nil && abs($0.across - 0.5) < 0.1 }),
              let title = spots.filter({ abs($0.across - 0.5) < 0.1 && $0.down < heading.down - 0.1 && ultimateWeaponSlot($0.text) != nil })
                .min(by: { $0.down < $1.down }) else {
            return nil
        }
        self.title = title.text
        slot = ultimateWeaponSlot(title.text)!
        let end = heading.down
        var description: [String] = []
        for line in spotLines(spots.filter { $0.down > title.down + 0.03 && $0.down < end - 0.01 }) {
            // A line of what it does is written across the middle; a stat's name stands at the left
            // and its value at the right.
            if line.contains(where: { abs($0.across - 0.5) < 0.08 && $0.right - $0.left > 0.3 }) {
                description.append(line.map(\.text).joined(separator: " "))
            } else if let first = line.first, first.across < 0.45 {
                let left = line.filter { $0.across < 0.5 }.map(\.text).joined(separator: " ")
                let right = line.filter { $0.across >= 0.5 }.map(\.text).joined(separator: " ")
                stats.append(Row(label: left, value: right.isEmpty ? nil : right))
            }
        }
        self.description = description.isEmpty ? nil : description.joined(separator: " ")
        for line in spotLines(spots.filter { $0.down > heading.down + 0.015 }, tolerance: 0.008) {
            let label = line.filter { $0.across <= 0.72 }.map(\.text).joined(separator: " ")
            let value = line.filter { $0.across > 0.72 }.map(\.text).joined(separator: " ")
            enhancements.append(Row(label: label, value: value.isEmpty ? nil : value))
        }
    }

    var fields: [String: Any] {
        var fields: [String: Any] = ["title": title]
        if let description = description { fields["description"] = description }
        fields["stats"] = stats.map { row -> [String: Any] in
            var entry: [String: Any] = ["label": row.label]
            if let value = row.value { entry["value"] = value }
            return entry
        }
        fields["enhancements"] = enhancements.map { row -> [String: Any] in
            var entry: [String: Any] = ["text": row.label]
            if let value = row.value { entry["value"] = value }
            return entry
        }
        return fields
    }
}
