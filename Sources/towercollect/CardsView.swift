// The Cards and Perks views: the cards the battle is played with, each at its level with what it
// does there (Cards), and the perks the battle has picked, in the order it picked them (Perks).
//
// Both come from the game's export, as copied into the run's folder in the battle being shown
// (ExportCopies.swift): `CardActive` and `CardLevel` for the cards, `PerksPicked` for the perks.
// What a card does at a level is TheTowerSDK's (cards.json, written by names.ts), and so is each
// perk's name (perks.json, by perks.ts). Nothing here is read off the screen.

import Foundation

/// The perk catalog for the dashboard, loaded once (the capture's own is the game driver's).
/// Nil when perks.json is missing: perks are then named by their number.
let dashPerkCatalog: PerkCatalog? = try? loadPerkCatalog()

/// Where the figures come from, said after each view's heading.
private func exportSays(_ export: GameExport) -> String {
    export.wave.map { " · the game's export at wave \($0)" } ?? ""
}

/// What the game's export has not been read for.
private let noExport = DashBlock.line("the game's export has not been read in this battle: the cards and perks come from it (tool_export.json)")

/// The Cards view: the cards equipped, a tile to each at its level, from the newest copy of the
/// game's export made in the battle.
func cardsBlocks(_ export: GameExport?, cards: CardCatalog?) -> [DashBlock] {
    guard let export = export else { return [noExport] }
    let equipped = export.cardsActive.indices.filter { export.cardsActive[$0] }
    var out: [DashBlock] = [.line("\(equipped.count) card\(equipped.count == 1 ? "" : "s") equipped" + (export.cardPreset.map { ", preset \($0)" } ?? "")
                                  + exportSays(export), "accent")]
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
    return out
}

/// A perk's type as the game groups them, and the colour it is written in.
private func perkType(_ pool: String?) -> (word: String, colour: String?) {
    switch pool {
    case "ultimate_weapon": return ("Ultimate weapon", "accent")
    case "trade_off": return ("Trade-off", "warn")
    case "standard": return ("Standard", nil)
    default: return ("", nil)
    }
}

/// The Perks view: every perk the battle has picked, in the order picked. Each row says which
/// time of the perk it was out of the most times a battle can pick it ("2 of 5"), and its type.
/// `tournament` is whether the battle is one (it has no perks).
func perksBlocks(_ export: GameExport?, tournament: Bool, perks: PerkCatalog?) -> [DashBlock] {
    guard !tournament else { return [.line("a tournament battle has no perks")] }
    guard let export = export else { return [noExport] }
    let picks = export.perksPicked
    let different = Set(picks.map(\.perk)).count
    let heading = picks.isEmpty ? "no perk picked yet"
        : "\(picks.count) perk\(picks.count == 1 ? "" : "s") picked, \(different) different"
    var out: [DashBlock] = [.line(heading + exportSays(export), "accent")]
    guard !picks.isEmpty else { return out }
    var times: [Int: Int] = [:]
    let rows = picks.enumerated().map { number, pick -> DashRow in
        times[pick.perk, default: 0] += 1
        let perk = perks?.perk(index: pick.perk)
        let type = perkType(perk?.pool)
        let picked = perk.map { "\(times[pick.perk]!) of \($0.maxLevel)" } ?? ""
        return DashRow(cells: [span(String(number + 1), "muted"), span(pick.wave.map { "W\($0)" } ?? "", "muted"),
                               span(picked, "muted"), span(type.word, type.colour)],
                       tail: [span(perk?.name ?? "perk \(pick.perk)", type.colour)])
    }
    out.append(DashBlock(k: "table", table: DashTable(cols: [DashColumn(title: "#", w: 4, right: true), DashColumn(title: "wave", w: 8),
                                                              DashColumn(title: "picked", w: 8, right: true), DashColumn(title: "type", w: 17)],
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

    func cardsBlocks() -> [DashBlock] { towercollect.cardsBlocks(shownExport(), cards: cardNames) }

    func perksBlocks() -> [DashBlock] {
        let tournament = shownBattle?.tournament == true || waves.contains { $0.tournament }
        return towercollect.perksBlocks(shownExport(), tournament: tournament, perks: perkNames)
    }
}
