// The life saves: the order the game takes them in, and which of them it presses itself, as the
// game's export says.
//
// A hit that would end the tower is answered by the first of these that can (the wiki's Death Defy
// page, "Activation Priority", 2026-12-26): Death Defy (a chance), the Energy Shield (which takes
// any hit, not only a fatal one), Second Wind, and then Demon Mode and Nuke, but those two only
// with the Vault's Smart Demon Mode Automation and Smart Nuke Automation. Without them they are
// pressed by hand, which is what DemonMode.swift and NukeWatch.swift do. Since game v29 the Vault's
// Life Saving Ordering lets the player put them in another order, and its Energy Shield
// Restriction keeps a charge for a hit that would be fatal.
//
// Until 2026-12-26 the default was taken for granted. It was right: the player's export of that
// day has LifeSavingOrder [0, 1, 2, 3, 4, 5], EnergyShieldRestrictionToggle false, and a Vault with
// nothing bought (UnlockedGroups [100, 2000], UpgradesLevel {}). So nothing here has been seen
// with an upgrade owned: how a filled UpgradesLevel is written is taken from TheTowerSDK's reader
// (`readVaultV29ProgressFromSaveRoot`: pairs of an id and a level, or an object keyed by the id).
//
// What it changes. With a Smart automation owned the game presses that button itself at the
// killing blow, which no tap of the tool's can better: the tool leaves that button alone. The
// plain automations (Demon Mode Automation, Nuke Automation) press as soon as the button is
// charged; the watch then finds it spent, as it would after a tap by hand. The order moves no tap:
// with a shield charge ready some save takes the hit wherever the shield stands in it. It is
// recorded, so a battle's saves can be read against it.

import Foundation

/// What life-saves.json says (written from TheTowerSDK by names.ts): the saves' names by the ids
/// the export's LifeSavingOrder is written in, the Vault's ids of the upgrades that bear on them,
/// and the research indices of the labs asked after here.
struct LifeSaveCatalog: Sendable, Equatable {
    var names: [Int: String]
    var vault: [String: Int]
    var labs: [String: Int]

    /// The order of an account that has changed nothing: by id.
    var defaultOrder: [String] { names.keys.sorted().compactMap { names[$0] } }
}

var lifeSavesPath: String { "\(packageFolder?.path ?? ".")/life-saves.json" }

func parseLifeSaveCatalog(_ data: Data) throws -> LifeSaveCatalog {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let order = root["order"] as? [String: String] else {
        throw PerkError("the list of the game's life saves is not in the form the capture knows")
    }
    var names: [Int: String] = [:]
    for (id, name) in order { if let id = Int(id) { names[id] = name } }
    return LifeSaveCatalog(names: names, vault: root["vault"] as? [String: Int] ?? [:], labs: root["labs"] as? [String: Int] ?? [:])
}

/// The catalog, loaded once. Without it the export's ids cannot be named: the default order is
/// gone by, as before.
let lifeSaveCatalog: LifeSaveCatalog? = {
    guard let data = FileManager.default.contents(atPath: lifeSavesPath) else { return nil }
    return try? parseLifeSaveCatalog(data)
}()

/// What an export says of the life saves.
struct LifeSaves: Sendable, Equatable {
    /// The saves by name in the order the game takes them. An id the catalog does not name is left out.
    var order: [String]
    /// Whether that is the order of an account that has changed nothing.
    var orderIsDefault: Bool
    /// The Vault's Energy Shield Restriction is on: a charge goes only on a hit that would be fatal.
    var shieldOnlyFatal: Bool
    /// The Vault's automations owned: the plain ones press as soon as the button is charged, the
    /// Smart ones at the killing blow.
    var demonAuto = false
    var smartDemon = false
    var nukeAuto = false
    var smartNuke = false

    /// The upgrades owned that press a button for the player, as the game names them.
    var automations: [String] {
        [(smartDemon, "Smart Demon Mode Automation"), (demonAuto && !smartDemon, "Demon Mode Automation"),
         (smartNuke, "Smart Nuke Automation"), (nukeAuto && !smartNuke, "Nuke Automation")].filter { $0.0 }.map { $0.1 }
    }
}

/// What an export says of them, or nil from one that says nothing (a game before v29) or with no
/// catalog to name its ids by.
func lifeSaves(of export: GameExport, catalog: LifeSaveCatalog?) -> LifeSaves? {
    guard let catalog = catalog, let ids = export.lifeSavingOrder else { return nil }
    let order = ids.compactMap { catalog.names[$0] }
    func owned(_ key: String) -> Bool { catalog.vault[key].flatMap { export.vaultLevels[$0] }.map { $0 > 0 } ?? false }
    return LifeSaves(order: order, orderIsDefault: order == catalog.defaultOrder, shieldOnlyFatal: export.shieldOnlyFatal ?? false,
                     demonAuto: owned("demonAuto"), smartDemon: owned("smartDemon"), nukeAuto: owned("nukeAuto"), smartNuke: owned("smartNuke"))
}

/// The Vault's upgrades bought, level by id, from the export's `Vault.UpgradesLevel`: pairs of a
/// key and a value, or an object keyed by the id.
func vaultLevels(_ vault: [String: Any]) -> [Int: Int] {
    func whole(_ value: Any?) -> Int? {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.intValue }
        if let s = value as? String { return Int(s) }
        // An enum written as an object with its value inside.
        if let o = value as? [String: Any] { return whole(o["value__"] ?? o["Value"] ?? o["value"]) }
        return nil
    }
    let raw = vault["UpgradesLevel"] ?? vault["upgradesLevel"]
    var levels: [Int: Int] = [:]
    if let pairs = raw as? [[String: Any]] ?? (raw as? [String: Any]).flatMap({ ($0["KeyValuePairs"] ?? $0["keyValuePairs"]) as? [[String: Any]] }) {
        for pair in pairs { if let id = whole(pair["key"] ?? pair["Key"]), let level = whole(pair["value"] ?? pair["Value"]) { levels[id] = max(0, level) } }
    } else if let byId = raw as? [String: Any] {
        for (key, value) in byId { if let id = Int(key), let level = whole(value) { levels[id] = max(0, level) } }
    }
    return levels
}

// MARK: - In the run

/// What an export says of the life saves: kept for the watches, and said when it is first known
/// and whenever it has changed. Only an export written within the last six minutes is gone by, as
/// for the cards in use (`noteCardsInUse`).
func noteLifeSaves(_ export: GameExport, ageSeconds: Int) {
    guard ageSeconds <= Int(exportStaleAfter), let saves = lifeSaves(of: export, catalog: lifeSaveCatalog), saves != driver.lifeSaves else { return }
    driver.lifeSaves = saves
    driver.demon.leftToGame = saves.smartDemon
    driver.nuke.leftToGame = saves.smartNuke
    var fields: [String: Any] = ["order": saves.order, "orderIsDefault": saves.orderIsDefault, "shieldOnlyFatal": saves.shieldOnlyFatal]
    if !saves.automations.isEmpty { fields["automations"] = saves.automations }
    recordEvent("lifeSaves", fields)
    guard options.demonOnSecondWind else { return }
    // The usual account says nothing: only what is other than the default is a line.
    if !saves.orderIsDefault {
        print(timePrefix(stamp()) + paint("Life saves: the Vault's Life Saving Ordering has them as " + saves.order.joined(separator: ", ") + ".", .dim))
    }
    if saves.shieldOnlyFatal {
        print(timePrefix(stamp()) + paint("Life saves: the Energy Shield's charge is kept for a hit that would end the tower (the Vault's Energy Shield Restriction).", .dim))
    }
    for name in saves.automations {
        let smart = name.hasPrefix("Smart")
        print(timePrefix(stamp()) + paint("Life saves: the Vault's \(name) is owned: the game presses that button itself, "
            + (smart ? "at the killing blow, and the capture leaves it alone." : "as soon as it is charged."), .dim))
    }
}
