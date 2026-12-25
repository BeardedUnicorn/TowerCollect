// The Cards and Perks view: what cards.json and the game's export give it, which copy of the
// export is a battle's, and what it sends to draw.

import Foundation
import Testing
@testable import towercollect

/// cards.json as names.ts writes it, for three cards (Damage, Wave Skip, Second Wind).
private let catalogJSON = #"""
{"source":"sdk","cards":[
 {"index":0,"name":"Damage","id":"dmg","rarity":"common","mastery":"Damage+","values":["x1.5","x2","x2.4","x2.8","x3.2","x3.6","x4"],
  "effects":["Increases tower damage by x1.5","Increases tower damage by x2","Increases tower damage by x2.4","Increases tower damage by x2.8","Increases tower damage by x3.2","Increases tower damage by x3.6","Increases tower damage by x4"]},
 {"index":20,"name":"Wave Skip","id":"ws","rarity":"rare","mastery":"Double Wave Skip","values":["9%","10%","11%","13%","15%","17%","19%"],
  "effects":["a","b","c","d","e","Gain a 17% chance of skipping waves","g"]},
 {"index":28,"name":"Second Wind","id":"sw","rarity":"epic","mastery":"Angel Wings","values":["10 sec","15 sec","20 sec","25 sec","30 sec","35 sec","40 sec"],
  "effects":["1","2","3","4","5","6","7"]},
 {"index":29,"name":"Demon Mode"}
]}
"""#

private let perks = PerkCatalog(perks: [
    Perk(index: 1, pool: "standard", name: "x1.15 Damage", maxLevel: 5),
    Perk(index: 10, pool: "standard", name: "Perk Wave Requirement -20.00%", maxLevel: 3),
    Perk(index: 42, pool: "trade_off", name: "x1.80 coins, but Tower Max Health -70%", maxLevel: 1),
])

private func export(active: [Int], levels: [Int: Int], mastery: [Int] = [], picks: [(wave: Int, perk: Int)] = [], roundActive: Bool = true) -> [String: Any] {
    var activeFlags = [Any](repeating: false, count: 40), levelList = [Any](repeating: 0, count: 40), masteryFlags = [Any](repeating: false, count: 40)
    for index in active { activeFlags[index] = true }
    for (index, level) in levels { levelList[index] = level }
    for index in mastery { masteryFlags[index] = true }
    return ["CardActive": activeFlags, "CardLevel": levelList, "CardMasteryUnlocked": masteryFlags, "RoundActiveBool": roundActive,
            "PresetName": ["Push", "Farm"], "CurrentPreset": 1, "CurrentWave": 1350,
            "PerksPicked": picks.map { ["Wave": $0.wave, "Perk": $0.perk] }]
}

@Suite struct CardCatalogTests {
    @Test func theCatalogCarriesEachCardsEffectByLevel() throws {
        let catalog = try parseCardCatalog(Data(catalogJSON.utf8))
        #expect(catalog.index(of: "second wind") == 28 && catalog.name(of: 20) == "Wave Skip")
        let damage = try #require(catalog.info[0])
        #expect(damage.id == "dmg" && damage.rarity == "common" && damage.mastery == "Damage+")
        // Levels count from 1: level 7 is the last value, and there is no level 0 or 8.
        #expect(damage.at(level: 7)?.value == "x4" && damage.at(level: 1)?.effect == "Increases tower damage by x1.5")
        #expect(damage.at(level: 0) == nil && damage.at(level: 8) == nil)
        // A card with no template has its name and nothing more.
        #expect(catalog.info[29] == nil && catalog.index(of: "Demon Mode") == 29)
    }

    @Test func anOlderCatalogStillParses() throws {
        let catalog = try parseCardCatalog(Data(#"{"source":"sdk","cards":[{"index":28,"name":"Second Wind"}]}"#.utf8))
        #expect(catalog.index(of: "Second Wind") == 28 && catalog.info.isEmpty)
    }

    @Test func theExportGivesEachCardsLevelAndMastery() {
        let read = parseGameExport(export(active: [0], levels: [0: 7, 20: 6], mastery: [0]), path: "", writtenAt: Date())
        #expect(read.cardLevels.count == 40 && read.cardLevels[0] == 7 && read.cardLevels[20] == 6 && read.cardLevels[1] == 0)
        #expect(read.cardsMastery[0] && !read.cardsMastery[20])
    }
}

@Suite struct CardsAndPerksBlocksTests {
    private let catalog = try! parseCardCatalog(Data(catalogJSON.utf8))

    @Test func theEquippedCardsAreTilesAtTheirLevels() throws {
        let read = parseGameExport(export(active: [0, 20, 28, 29], levels: [0: 7, 20: 6, 28: 2, 29: 1], mastery: [0]), path: "", writtenAt: Date())
        let blocks = cardsBlocks(read, cards: catalog)
        #expect(blocks.first?.spans?.first?.t == "4 cards equipped, preset Farm · the game's export at wave 1350")
        let cards = try #require(blocks.first { $0.k == "cards" }?.cards)
        #expect(cards.map(\.id) == ["dmg", "ws", "sw", "card-29"])
        #expect(cards[0] == DashCard(id: "dmg", name: "Damage", rarity: "common", level: 7, max: 7, value: "x4",
                                     effect: "Increases tower damage by x4", mastery: "Damage+"))
        #expect(cards[1].value == "17%" && cards[1].effect == "Gain a 17% chance of skipping waves" && cards[1].mastery == nil)
        #expect(cards[2].rarity == "epic" && cards[2].value == "15 sec")
        // A card the SDK has no template for keeps its name, and says why it has no effect.
        #expect(cards[3].name == "Demon Mode" && cards[3].value == "" && cards[3].effect.contains("card catalog"))
    }

    @Test func thePerksAreListedInTheOrderPickedWithWhichTimeOfEach() throws {
        let read = parseGameExport(export(active: [0], levels: [0: 7], picks: [(192, 10), (301, 1), (451, 42), (601, 1), (751, 77)]), path: "", writtenAt: Date())
        let blocks = perksBlocks(read, tournament: false, perks: perks)
        #expect(blocks.first?.spans?.first?.t == "5 perks picked, 4 different · the game's export at wave 1350")
        let table = try #require(blocks.last?.table)
        #expect(table.rows.map { $0.tail?.first?.t } == ["Perk Wave Requirement -20.00%", "x1.15 Damage", "x1.80 coins, but Tower Max Health -70%", "x1.15 Damage", "perk 77"])
        #expect(table.rows.map { $0.cells[1].t } == ["W192", "W301", "W451", "W601", "W751"])
        // Damage the second time is its second pick of the five a battle allows; a perk not in the catalog says nothing.
        #expect(table.rows.map { $0.cells[2].t } == ["1 of 3", "1 of 5", "1 of 1", "2 of 5", ""])
        #expect(table.rows.map { $0.cells[3].t } == ["Standard", "Standard", "Trade-off", "Standard", ""])
        #expect(table.rows[2].tail?.first?.c == "warn" && table.cols.map(\.title) == ["#", "Wave", "Picked", "Type"])
    }

    @Test func eachEmptyCaseSaysWhy() {
        #expect(cardsBlocks(nil, cards: catalog).first?.spans?.first?.t.hasPrefix("the game's export has not been read") == true)
        #expect(perksBlocks(nil, tournament: false, perks: perks).first?.spans?.first?.t.hasPrefix("the game's export has not been read") == true)
        let read = parseGameExport(export(active: [0], levels: [0: 7]), path: "", writtenAt: Date())
        let texts = { (blocks: [DashBlock]) in blocks.compactMap { $0.spans?.first?.t } }
        #expect(texts(perksBlocks(read, tournament: false, perks: perks)) == ["no perk picked yet · the game's export at wave 1350"])
        #expect(texts(perksBlocks(read, tournament: true, perks: perks)) == ["a tournament battle has no perks"])
        #expect(texts(perksBlocks(nil, tournament: true, perks: perks)) == ["a tournament battle has no perks"])
        let none = parseGameExport(export(active: [], levels: [:]), path: "", writtenAt: Date())
        #expect(texts(cardsBlocks(none, cards: catalog)).contains("no card is equipped"))
    }
}

@MainActor @Suite struct CardsViewModelTests {
    private func saved(_ model: CaptureModel, _ why: String, _ file: String, path: String? = nil) {
        var fields: [String: Any] = ["why": why, "battle": 1, "file": file]
        if let path = path { fields["path"] = path }
        model.take(EventFacts(kind: "exportSaved", fields: fields))
    }

    @Test func eachBattleKeepsTheCopiesMadeInIt() {
        let model = CaptureModel()
        model.folder = "/runs/a"
        // The first battle's start copy comes before its first wave.
        saved(model, "start", "exports/b1-start.json")
        play(model, waves: 1...10)
        saved(model, "rewrite", "exports/b1-rewrite.json")
        saved(model, "end", "exports/b1-end.json")
        // The next battle's start copy is not the first battle's, though it comes before its first wave.
        saved(model, "start", "exports/b2-start.json", path: "/runs/b/exports/b2-start.json")
        model.battleBegins()
        play(model, waves: 1...5)
        #expect(model.battles.count == 2)
        #expect(model.battles[0].exports == ["/runs/a/exports/b1-start.json", "/runs/a/exports/b1-rewrite.json", "/runs/a/exports/b1-end.json"])
        #expect(model.battles[1].exports == ["/runs/b/exports/b2-start.json"])
    }

    @Test func aRewriteInTheNextBattlesSetUpAndItsCardsAreTheNextBattles() {
        let model = CaptureModel()
        model.folder = "/runs/a"
        model.take(EventFacts(kind: "upgradePreset", fields: ["to": "Farm", "cardPreset": "Farm"]))
        play(model, waves: 1...10)
        model.take(EventFacts(kind: "battleEnded", fields: ["wave": 11, "killedBy": "Boss"]))
        saved(model, "end", "exports/b1-end.json")
        // The phone switched the cards; the game rewrote its export in the next battle's set-up.
        model.take(EventFacts(kind: "exportSaved", fields: ["why": "rewrite", "battle": 2, "file": "exports/b2-rewrite.json", "cardPreset": "Push"]))
        model.battleBegins()
        play(model, waves: 1...5)
        #expect(model.battles.count == 2)
        #expect(model.battles[0].exports == ["/runs/a/exports/b1-end.json"] && model.battles[1].exports == ["/runs/a/exports/b2-rewrite.json"])
        #expect(model.battles[0].cardPreset == "Farm" && model.battles[1].cardPreset == "Push")
    }

    @Test func aStartCopyOfABattleCarriedOnStaysWithIt() {
        let model = CaptureModel()
        model.folder = "/runs/a"
        play(model, waves: 1...10)
        // The tool started again in the middle of the same battle: no new battle began.
        saved(model, "start", "exports/again.json")
        play(model, waves: 11...12)
        #expect(model.battles.count == 1 && model.battles[0].exports == ["/runs/a/exports/again.json"])
    }

    @Test func theNewestCopyWithTheBattleOnIsRead() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cards-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func write(_ name: String, _ root: [String: Any]) throws -> String {
            let path = "\(folder)/\(name)"
            try JSONSerialization.data(withJSONObject: root).write(to: URL(fileURLWithPath: path))
            return path
        }
        let during = try write("during.json", export(active: [0], levels: [0: 7], picks: [(192, 10)]))
        // At the battle's end the game has closed it: its list of perks is gone.
        let after = try write("after.json", export(active: [0], levels: [0: 7], roundActive: false))
        let model = CaptureModel()
        play(model, waves: 1...10)
        model.battles[0].exports = [during, after]
        #expect(model.shownExport()?.perksPicked.count == 1)
        let view = model.dashView(DashShow(view: DashView.cards.rawValue))
        #expect(view.blocks.contains { $0.k == "cards" })
    }

    @Test func cardsAndPerksIsTheGroupAfterBattle() {
        #expect(DashGroup.allCases.map(\.names.long) == ["Enemies", "Wave Info", "Economy", "Battle", "Cards and Perks", "Capture", "Run"])
        // Two views of their own, as Battle has: the cards, then the perks.
        #expect(DashGroup.cards.key == "5" && DashGroup.cards.views == [.cards, .perks] && DashGroup.capture.key == "6")
        #expect(DashView.cards.names.mid == "Cards" && DashView.perks.names.mid == "Perks")
        #expect(!DashView.cards.needsStats && !DashView.perks.needsStats && DashView.cards.steps == nil && DashView.perks.steps == nil)
    }
}

@MainActor @Suite struct CardsFixtureTests {
    /// The kept frames (play320.ndjson) carry the fixture's cards and perks, which the apps' fixture builds draw.
    @Test func theFixtureBattleShowsItsCardsAndPerks() throws {
        let view = fixtureModel().dashView(DashShow(view: DashView.cards.rawValue))
        let cards = try #require(view.blocks.first { $0.k == "cards" }?.cards)
        #expect(cards.count >= 10 && cards.allSatisfy { !$0.effect.isEmpty && $0.level >= 1 })
        #expect(view.blocks.first?.spans?.first?.t.hasSuffix("the game's export at wave 3109") == true)
        #expect(!view.blocks.contains { $0.table != nil })
        let perks = fixtureModel().dashView(DashShow(view: DashView.perks.rawValue))
        #expect(perks.blocks.first?.spans?.first?.t == "39 perks picked, 23 different · the game's export at wave 3109")
        #expect(perks.blocks.last?.table?.rows.count == 39 && !perks.blocks.contains { $0.k == "cards" })
    }
}
