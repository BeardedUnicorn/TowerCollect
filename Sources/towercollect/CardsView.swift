// The Cards and Perks view: the cards the battle is played with, each at its level with what it
// does there, and the perks the battle has taken, in the order it took them.
//
// Both come from the game's export, as copied into the run's folder in the battle being shown
// (ExportCopies.swift): `CardActive` and `CardLevel` for the cards, `PerksPicked` for the perks.
// What a card does at a level is TheTowerSDK's (cards.json, written by names.ts), and so is each
// perk's name (perks.json, by perks.ts). Nothing here is read off the screen.

import Foundation

/// The perk catalog for the dashboard, loaded once (the capture's own is the game driver's).
/// Nil when perks.json is missing: perks are then named by their number.
let dashPerkCatalog: PerkCatalog? = try? loadPerkCatalog()

/// What the view shows of a battle, from the newest copy of the game's export made in it.
/// `tournament` is whether the battle is one (it has no perks).
func cardsAndPerksBlocks(_ export: GameExport?, tournament: Bool, cards: CardCatalog?, perks: PerkCatalog?) -> [DashBlock] {
    guard let export = export else {
        return [.line("the game's export has not been read in this battle: the cards and perks come from it (tool_export.json)")]
    }
    var out: [DashBlock] = []

    // The cards.
    let equipped = export.cardsActive.indices.filter { export.cardsActive[$0] }
    let heading = "Cards: \(equipped.count) equipped" + (export.cardPreset.map { ", preset \($0)" } ?? "")
        + (export.wave.map { " · the game's export at wave \($0)" } ?? "")
    out.append(.line(heading, "accent"))
    if export.cardsActive.isEmpty {
        out.append(.line("the export does not say which cards are equipped"))
    } else if equipped.isEmpty {
        out.append(.line("no card is equipped"))
    } else {
        let tiles = equipped.map { index -> DashCard in
            let level = index < export.cardLevels.count ? export.cardLevels[index] : 0
            let info = cards?.info[index]
            let at = info?.at(level: level)
            let mastered = index < export.cardsMastery.count && export.cardsMastery[index]
            return DashCard(id: info?.id ?? "card-\(index)", name: cards?.name(of: index) ?? "Card \(index)",
                            rarity: info?.rarity ?? "common", level: level, max: 7,
                            value: at?.value ?? "", effect: at?.effect ?? (info == nil ? "not in TheTowerSDK's card catalog (cards.json)" : ""),
                            mastery: mastered ? info?.mastery ?? "mastery" : nil)
        }
        out.append(DashBlock(k: "cards", cards: tiles))
    }

    // The perks.
    guard !tournament else {
        out.append(.line("a tournament battle has no perks", "muted"))
        return out
    }
    let picks = export.perksPicked
    let kinds = Set(picks.map(\.perk)).count
    out.append(.line("Perks: " + (picks.isEmpty ? "none taken yet" : "\(picks.count) taken, \(kinds) kind\(kinds == 1 ? "" : "s")"), "accent"))
    guard !picks.isEmpty else { return out }
    var times: [Int: Int] = [:]
    let rows = picks.enumerated().map { number, pick -> DashRow in
        times[pick.perk, default: 0] += 1
        let perk = perks?.perk(index: pick.perk)
        let pool: (word: String, colour: String?) = {
            switch perk?.pool {
            case "ultimate_weapon": return ("weapon", "accent")
            case "trade_off": return ("trade-off", "warn")
            default: return ("", nil)
            }
        }()
        let taken = perk.map { $0.maxLevel > 1 ? "\(times[pick.perk]!) / \($0.maxLevel)" : "" } ?? ""
        return DashRow(cells: [span(String(number + 1), "muted"), span(pick.wave.map { "W\($0)" } ?? "", "muted"),
                               span(taken, "muted"), span(pool.word, pool.colour)],
                       tail: [span(perk?.name ?? "perk \(pick.perk)", pool.colour)])
    }
    out.append(DashBlock(k: "table", table: DashTable(cols: [DashColumn(title: "#", w: 4, right: true), DashColumn(title: "wave", w: 8),
                                                              DashColumn(title: "taken", w: 7, right: true), DashColumn(title: "kind", w: 10)],
                                                       rows: rows, tailTitle: "perk")))
    return out
}

extension CaptureModel {
    /// The battle being shown, as the run's list of battles has it.
    var shownBattle: BattleSummary? { battles.indices.contains(shownIndex) ? battles[shownIndex] : battles.last }

    /// The newest copy of the game's export made in the battle being shown, while its battle was
    /// on (a copy made at the battle's end, after the game has closed it, lists no perks).
    func shownExport() -> GameExport? {
        let paths = shownBattle?.exports ?? []
        var newest: GameExport? = nil
        for path in paths.reversed() {
            guard let export = cachedExport(path) else { continue }
            if newest == nil { newest = export }
            if export.roundActive != false { return export }
        }
        return newest
    }

    /// An export copy, read once: the copies are not written again.
    private func cachedExport(_ path: String) -> GameExport? {
        if let known = exportCache[path] { return known }
        guard let export = readGameExport(path) else { return nil }
        if exportCache.count >= 8 { exportCache.removeAll() }
        exportCache[path] = export
        return export
    }

    func cardsBlocks() -> [DashBlock] {
        let tournament = shownBattle?.tournament == true || waves.contains { $0.tournament }
        return cardsAndPerksBlocks(shownExport(), tournament: tournament, cards: cardNames, perks: perkNames)
    }
}
