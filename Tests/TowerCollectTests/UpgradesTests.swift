// The in-run upgrades without the game: prices against the SDK's own table and the figures the
// game's buttons showed, the export, the levels across exports, presets, the plan, and the panel
// as the recogniser read it off a kept picture.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// TheTowerSDK's workshop table, as in-run-upgrades.ts reads it, for the stats these tests use.
/// It comes with the SDK's package: `pnpm install` before `swift test`.
private let sdkTable: UpgradeTable = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../node_modules/@beardedunicorn/thetowersdk/dist/data/workshop/table.json")
    let root = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: [String: [String: Any]]] ?? [:]
    func info(_ tab: UpgradeTab, _ index: Int, _ name: String, _ stat: String, _ maxLevel: Int) -> UpgradeInfo {
        let rows = root[stat] ?? [:]
        let prices = (0..<maxLevel).compactMap { (rows[String($0)]?["cash"] as? NSNumber)?.doubleValue }
        return UpgradeInfo(key: UpgradeKey(tab: tab, index: index), name: name, stat: stat, maxLevel: maxLevel, prices: prices)
    }
    return UpgradeTable(upgrades: [
        info(.attack, 0, "Damage", "Damage", 6000),
        info(.attack, 1, "Attack Speed", "Attack Speed", 99),
        info(.attack, 3, "Critical Factor", "Critical Factor", 150),
        info(.attack, 4, "Attack Range", "Range", 79),
        info(.attack, 5, "Damage / Meter", "Damage / Meter", 200),
        info(.defense, 0, "Health", "Health", 6000),
        info(.defense, 9, "Orbs", "Orbs", 4),
        info(.utility, 0, "Cash Bonus", "Cash Bonus", 149),
        info(.utility, 9, "Max Recovery", "Max Recovery", 500),
    ])
}()
private func key(_ name: String) -> UpgradeKey { sdkTable.named(name)!.key }

@Suite struct UpgradePriceTests {
    @Test func theGameWritesCashCutToTwoDecimals() {
        #expect(shownCash(375) == 375)
        #expect(shownCash(129_706_688) == 129.70e6)
        #expect(shownCash(1_999) == 1990)
        #expect(cashShown("$ 129.90M") == 129.90e6)
        #expect(cashShown("$375") == 375)
        #expect(cashShown("$ 1.05B") == 1.05e9)
        #expect(cashShown("Max") == nil)
    }

    // A price is whole dollars under 1,000, or three figures at most with two decimals and a suffix.
    @Test func onlyTheFormsTheGameWritesAreAPrice() {
        #expect(cashShown("$131.03K") == 131_030)
        #expect(cashShown("$131") == 131)
        #expect(cashShown("$1,31M") == 1.31e6)
        #expect(cashShown("$131.03") == nil)
        #expect(cashShown("$131K") == nil)
        #expect(cashShown("$1310") == nil)
        #expect(cashShown("$6.04k") == nil)
    }

    @Test func pricesGoByTheLevelsGainedInTheRun() throws {
        // Wave 1 of the 2026-12-02 run, on the Max multiplier: Damage at Workshop 805 bought x12 for
        // $375, Critical Factor x11 for $355, Damage / Meter x8 for $335. All from row 0.
        #expect(sdkTable.named("Damage")!.cost(gained: 0, levels: 12) == 375)
        #expect(sdkTable.named("Critical Factor")!.cost(gained: 0, levels: 11) == 355)
        #expect(sdkTable.named("Damage / Meter")!.cost(gained: 0, levels: 8) == 335)
        // Wave 691, nothing bought: x743 for $129.70M is rows 109 to 851, 109 levels gained free.
        let damage = try #require(sdkTable.named("Damage"))
        #expect(shownCash(try #require(damage.cost(gained: 109, levels: 743))) == 129.70e6)
        #expect(damage.cost(gained: 5999, levels: 2) == nil)
    }

    @Test func whatCashAffords() {
        let damage = sdkTable.named("Damage")!
        #expect(damage.affordable(gained: 0, cash: 450, limit: 100) == 12)
        #expect(damage.affordable(gained: 0, cash: 375, limit: 100) == 12)
        #expect(damage.affordable(gained: 0, cash: 374, limit: 100) == 11)
        #expect(damage.affordable(gained: 0, cash: 1e30, limit: 5) == 5)
        #expect(damage.affordable(gained: 0, cash: 9, limit: 5) == 0)
    }

    @Test func aPriceOnTheCardSaysTheLevelsGained() {
        let damage = sdkTable.named("Damage")!
        #expect(gainedShowing(shownCash(damage.prices[120]), damage, from: 109) == 120)
        #expect(gainedShowing(shownCash(damage.prices[109]), damage, from: 109) == 109)
        // Levels only rise: a price below the count's is not looked for.
        #expect(gainedShowing(shownCash(damage.prices[100]), damage, from: 109) == nil)
    }

    @Test func namesAreFoundTheWaysTheyAreWritten() {
        #expect(sdkTable.named("Damage / Meter")?.key == UpgradeKey(tab: .attack, index: 5))
        #expect(sdkTable.named("damage/meter")?.key == UpgradeKey(tab: .attack, index: 5))
        #expect(sdkTable.named("Range")?.name == "Attack Range")
        #expect(sdkTable.named("Attack Range")?.stat == "Range")
        #expect(sdkTable.named("Nothing") == nil)
    }
}

/// An export as the game writes it in a battle: Damage 805 → 847, Health 1500 → 1563.
private func export(wave: Int = 334, at: Date = Date(timeIntervalSince1970: 1_000_000), round: Bool = true, tier: Int = 7) -> GameExport {
    parseGameExport([
        "CurrentWave": wave, "CurrentTier": tier, "RoundActiveBool": round, "Cash": 29_190_000.5,
        "UpgradeLevel": [847, 99, 79, 133, 79, 120], "UpgradeWorkshopLevel": [805, 99, 79, 130, 79, 118],
        "UpgradeDefenseLevel": [1563, 6], "UpgradeWorkshopDefenseLevel": [1500, 0],
        "UpgradeUtilityLevel": [149], "UpgradeWorkshopUtilityLevel": [149],
        "FreeAttackUpgradesThisRound": 49, "UpgradesLockedFreeUpgrades": [false, true],
        "PresetName": ["Push", "Farm", "Tournament"], "CurrentPreset": 1,
        "PerksPicked": [["Wave": 193, "Perk": 10], ["Wave": 300, "Perk": 3], ["Wave": 300, "Perk": 27]], "PerksPickedCount": 3, "WavesSkippedThisRound": 74, "RealTimeThisRound": 2610.44, "GameplayTimeThisRound": 13_052.21,
        "VersionNumber": 1301, "DataVersion": 35,
    ], path: "tool_export.json", writtenAt: at)
}

@Suite struct GameExportTests {
    // The run of 2026-12-03 said nothing of the perks, and the tool's count of skipped waves
    // could only be set against the game's at a sweep. The export has both, every five minutes.
    @Test func theExportSaysWhatTheGameCountedOfTheBattle() {
        let read = export()
        #expect(read.perksPicked == [PerkPick(wave: 193, perk: 10), PerkPick(wave: 300, perk: 3), PerkPick(wave: 300, perk: 27)])
        #expect(read.perksPickedCount == 3)
        #expect(read.wavesSkipped == 74)
        #expect(read.gameVersion == 1301 && read.dataVersion == 35)
        let fields = read.eventFields
        let picks = fields["perksPicked"] as? [[String: Any]]
        #expect(picks?.compactMap { $0["perk"] as? Int } == [10, 3, 27])
        #expect(picks?.compactMap { $0["wave"] as? Int } == [193, 300, 300])
        #expect(fields["perksPickedCount"] as? Int == 3)
        #expect(fields["wavesSkipped"] as? Int == 74)
        #expect(fields["wave"] as? Int == 334 && fields["tier"] as? Int == 7)
        #expect(fields["cardPreset"] as? String == "Farm")
        #expect(fields["attackLevels"] as? [Int] == [847, 99, 79, 133, 79, 120])
        #expect(fields["attackFree"] as? Int == 49)
        #expect(fields["realTime"] as? Double == 2610.4)
        #expect(fields["gameVersion"] as? Int == 1301)
        #expect((fields["writtenAt"] as? String)?.count == 23)
    }

    @Test func theExportIsReadAsTheGameWritesIt() {
        let read = export()
        #expect(read.wave == 334)
        #expect(read.tier == 7)
        #expect(read.roundActive == true)
        #expect(read.cash == 29_190_000.5)
        #expect(read.cardPreset == "Farm")
        #expect(read.freeThisRound[.attack] == 49)
        #expect(read.lockedFromFree[.attack] == [false, true])
        #expect(read.runLevel(key("Damage")) == 847)
        #expect(read.workshopLevel(key("Health")) == 1500)
        // A stat past the end of the arrays is at 0.
        #expect(read.workshopLevel(UpgradeKey(tab: .defense, index: 9)) == 0)
    }

    // The run of 2026-12-04 recorded `perksPicked: []` in all 48 of its exports: the game writes
    // each pick as {Wave, Perk}, and only bare numbers were read.
    @Test func eachPickIsReadWithItsWave() {
        let read = parseGameExport(["PerksPicked": [["Wave": 1350, "Perk": 10], ["Wave": 1350, "Perk": 0], ["wave": 1404, "perk": 24], 7, "x"]],
                                   path: "", writtenAt: Date())
        #expect(read.perksPicked == [PerkPick(wave: 1350, perk: 10), PerkPick(wave: 1350, perk: 0), PerkPick(wave: 1404, perk: 24), PerkPick(wave: nil, perk: 7)])
    }

    @Test func theSDKsSpellingIsReadToo() {
        let read = parseGameExport(["currentWave": 12, "upgradeLevel": [3]], path: "", writtenAt: Date())
        #expect(read.wave == 12)
        #expect(read.levels[.attack] == [3])
    }

    @Test func onlyAnExportOfTheBattleUnderWayIsTaken() {
        let at = Date(timeIntervalSince1970: 1_000_000)
        let written = export(wave: 334, at: at)
        #expect(exportBelongs(written, battleBegan: nil, tier: 7, wave: 334))
        #expect(exportBelongs(written, battleBegan: at.addingTimeInterval(-60), tier: 7, wave: 340))
        // Not in a round, written before this battle began, another tier, a wave not yet reached.
        #expect(!exportBelongs(export(round: false), battleBegan: nil, tier: 7, wave: 334))
        #expect(!exportBelongs(written, battleBegan: at.addingTimeInterval(60), tier: 7, wave: 334))
        #expect(!exportBelongs(written, battleBegan: nil, tier: 8, wave: 334))
        #expect(!exportBelongs(written, battleBegan: nil, tier: 7, wave: 12))
    }
}

// A card shows no level: the level of a towerStats record is one the screen gives with the value.
@Suite struct CardLevelTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)
    private var damage: UpgradeInfo { sdkTable.named("Damage")! }
    private func card(price: Double?, count: Int? = nil, maxed: Bool = false) -> UpgradeCard {
        UpgradeCard(name: "Damage", column: 0, across: 0.4, down: 0.74, value: "1.00M", price: price, count: count, maxed: maxed)
    }
    /// A level gained whose written price neither neighbour writes, from `from` up.
    private func lone(from: Int) -> Int? {
        let written = damage.prices.map(shownCash)
        return (max(from, 1)..<(written.count - 1)).first { written[$0] != written[$0 - 1] && written[$0] != written[$0 + 1] }
    }

    @Test func aPriceAtX1SaysTheLevel() throws {
        let levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        let gained = try #require(lone(from: 40))
        let shown = cardLevel(card(price: shownCash(damage.prices[gained])), damage, multiplier: "x1", levels: levels)
        #expect(shown?.level == 805 + gained && shown?.by == "price")
    }

    @Test func aPriceOnAnotherMultiplierOrWithACountSaysNone() throws {
        let levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        let price = shownCash(damage.prices[try #require(lone(from: 40))])
        #expect(cardLevel(card(price: price), damage, multiplier: "x10", levels: levels) == nil)
        #expect(cardLevel(card(price: price, count: 12), damage, multiplier: "x1", levels: levels) == nil)
        #expect(cardLevel(card(price: price), damage, multiplier: "x1", levels: nil) == nil)
    }

    @Test func aMaxCardIsAtTheHighestLevel() {
        let shown = cardLevel(card(price: nil, maxed: true), damage, multiplier: "Max", levels: nil)
        #expect(shown?.level == 6000 && shown?.by == "max")
    }

    @Test func aPriceANeighbourWritesTooSaysNone() throws {
        let written = damage.prices.map(shownCash)
        let tie = try #require((1..<written.count).first { written[$0] == written[$0 - 1] })
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        levels.saw(key("Damage"), gained: tie - 3)
        #expect(cardLevel(card(price: written[tie]), damage, multiplier: "x1", levels: levels) == nil)
    }
}

@Suite struct RunLevelsTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)

    @Test func aBattleStartsFromTheWorkshop() {
        let levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        #expect(levels.level(key("Damage")) == 805)
        #expect(levels.gained(key("Damage")) == 0)
        #expect(levels.freeRate(key("Damage")) == nil)
    }

    @Test func anExportGivesTheLevelsAndWhatTheToolBoughtIsAddedAfter() {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at.addingTimeInterval(-3000))
        levels.bought(key("Damage"), levels: 10, at: at.addingTimeInterval(-100))
        levels.adopt(export(at: at), table: sdkTable)
        // The export already has the ten bought before it was written.
        #expect(levels.level(key("Damage")) == 847)
        #expect(levels.freeSoFar(key("Damage")) == 32)
        #expect(levels.freeRate(key("Damage")) == 32.0 / 334)
        levels.bought(key("Damage"), levels: 5, at: at.addingTimeInterval(30))
        #expect(levels.level(key("Damage")) == 852)
        #expect(levels.gained(key("Damage")) == 47)
        // A card showing three more gained than counted: free levels since the export.
        levels.saw(key("Damage"), gained: 50)
        #expect(levels.level(key("Damage")) == 855)
        // The next export has them all.
        levels.adopt(export(at: at.addingTimeInterval(300)), table: sdkTable)
        #expect(levels.level(key("Damage")) == 847)
    }

    // A capture begun over a battle in hand, or started again by ./capture, has bought nothing itself: what the
    // battle had gained read as free, all of it, and rungs were passed over as left to free upgrades.
    @Test func aBattleTakenOverCountsNoMoreFreeLevelsThanTheGameDoesForTheTab() {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        levels.adopt(export(at: at), table: sdkTable)
        // Attack has gained 42 + 3 + 2 = 47 and the game counts 49 free: within it, each stat's gain is its own.
        #expect(levels.freeSoFar(key("Damage")) == 42)
        // Defense has gained 63 + 6 and the game counts 23 free there: forty-six were bought, by whom is not known.
        var taken = export(at: at)
        taken.freeThisRound[.defense] = 23
        levels.adopt(taken, table: sdkTable)
        let defense = [UpgradeKey(tab: .defense, index: 0), UpgradeKey(tab: .defense, index: 1)]
        #expect(levels.freeSoFar(defense[0]) == 21 && levels.freeSoFar(defense[1]) == 2)
        #expect(defense.compactMap { levels.freeSoFar($0) }.reduce(0, +) <= 23)
        // What this process bought is taken off first, as before.
        levels.bought(defense[0], levels: 46, at: at.addingTimeInterval(-100))
        #expect(levels.freeSoFar(defense[0]) == 17 && levels.freeSoFar(defense[1]) == 6)
    }

    // After a switch the export still names the card preset before it, for up to five minutes.
    @Test func theCardPresetTheToolSetStandsOverAnExportWrittenBefore() {
        let was = cardPresetKnown.withLock { $0 }
        defer { cardPresetKnown.withLock { $0 = was } }
        let factsWas = remoteFacts.withLock { $0 }
        defer { remoteFacts.withLock { $0 = factsWas } }
        cardPresetKnown.withLock { $0 = nil }
        #expect(export(at: at).withCardsNow().cardPreset == "Farm")
        noteCardPreset("Push", at: at.addingTimeInterval(60))
        #expect(export(at: at).withCardsNow().cardPreset == "Push")
        #expect(remoteFacts.withLock { $0.cardPreset } == "Push")
        // The game's next export is after the switch, and has its own word again.
        #expect(export(at: at.addingTimeInterval(120)).withCardsNow().cardPreset == "Farm")
    }

    @Test func fewWavesGiveNoRate() {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        levels.adopt(export(wave: 9, at: at), table: sdkTable)
        #expect(levels.freeRate(key("Damage")) == nil)
    }
}

@Suite struct CashWitnessTests {
    private let damage = sdkTable.named("Damage")!

    @Test func aLevelThePriceDoesNotShowIsSeenInTheCash() throws {
        // Far into a battle two neighbouring levels are written the same.
        let gained = try #require((1000..<3000).first { shownCash(damage.prices[$0]) == shownCash(damage.prices[$0 + 1]) && damage.prices[$0] > 1e6 })
        #expect(gainedShowing(shownCash(damage.prices[gained + 1]), damage, from: gained) == gained)
        let cash = 38_710_000.0
        for levels in [1, 2, 7] {
            let after = shownCash(cash - damage.cost(gained: gained, levels: levels)!)
            #expect(levelsPaidFor(damage, gained: gained, cashBefore: cash, cashAfter: after, atMost: 10) == levels)
        }
        // No more than were tapped for, and nothing where the cash did not fall.
        #expect(levelsPaidFor(damage, gained: gained, cashBefore: cash, cashAfter: cash, atMost: 10) == 0)
        #expect(levelsPaidFor(damage, gained: gained, cashBefore: cash, cashAfter: cash + 5e6, atMost: 10) == 0)
        let three = shownCash(cash - damage.cost(gained: gained, levels: 3)!)
        #expect(levelsPaidFor(damage, gained: gained, cashBefore: cash, cashAfter: three, atMost: 1) == 0)
    }

    @Test func cashTooCoarseToShowALevelSaysNothing() {
        // Early levels cost a few dollars: with millions in hand the cash's last digit is worth more.
        #expect(levelsPaidFor(damage, gained: 0, cashBefore: 38_710_000, cashAfter: 38_700_000, atMost: 10) == 0)
    }
}

/// Ten and a hundred levels a tap: how many a tap is for, and how what it bought is counted.
@Suite struct BuyStepTests {
    private let damage = sdkTable.named("Damage")!

    @Test func manyLevelsAreBoughtByTheHundredThenTheTenThenTheOne() {
        #expect([0, 1, 29, 30, 199, 200, 5000].map(buyStep) == [1, 1, 1, 10, 10, 100, 100])
        #expect(tapsToBuy(29, steps: true) == (29, 0))
        #expect(tapsToBuy(345, steps: true) == (3 + 4 + 5, 3))
        #expect(tapsToBuy(1000, steps: true) == (10, 2))
        #expect(tapsToBuy(345, steps: false) == (345, 0))
        // Never more levels than are wanted, whatever is left of them.
        for levels in 0...1200 { #expect(buyStep(levels) <= max(1, levels)) }
    }

    @Test func aCardsPriceAtAHundredSaysWhereTheStatStandsAndHowManyTapsBought() throws {
        // Two neighbouring levels x1 writes the same: the price of ten tells them apart.
        let row = try #require((1000..<3000).first { shownCash(damage.prices[$0]) == shownCash(damage.prices[$0 + 1]) && damage.prices[$0] > 1e6 })
        let single = shownCash(damage.prices[row]), ten = shownCash(damage.cost(gained: row + 1, levels: 10)!)
        #expect(gainedAtStep(ten, damage, counted: row, single: single, step: 10) == row + 1)
        #expect(gainedAtStep(shownCash(damage.cost(gained: row, levels: 10)!), damage, counted: row, single: single, step: 10) == row)
        // One level's price is not ten's, and a level x1 writes another way is not looked at.
        #expect(gainedAtStep(single, damage, counted: row, single: single, step: 10) == nil)
        #expect(gainedAtStep(shownCash(damage.cost(gained: row + 8, levels: 10)!), damage, counted: row, single: single, step: 10) == nil)
        for bought in [0, 1, 7] {
            let price = shownCash(damage.cost(gained: 500 + bought * 100, levels: 100)!)
            #expect(tapsShowing(price, damage, from: 500, step: 100, sent: 7) == bought)
        }
        // Past the last whole hundred there is no such price.
        #expect(tapsShowing(shownCash(damage.prices[5950]), damage, from: 5850, step: 100, sent: 1) == nil)
    }

    @Test func tapsForAHundredAreCountedWholeByTheCash() {
        // $36.00B on hand: its last digit is $10M, more than one level's price, and less than a hundred's.
        let cash = 36_000_000_000.0, start = 2000
        var count = BuyCount(damage, start: start, cash: cash)
        count.tapped(3, step: 100)
        #expect(count.taps == 3 && count.sent == 300)
        #expect(count.saw(gained: nil, cash: shownCash(cash - damage.cost(gained: start, levels: 200)!), step: 100) == 200)
        #expect(count.byCash && count.levels == 200)
        #expect(count.saw(gained: start + 300, cash: nil, step: 100) == 100)
        // Never more than the taps were for.
        #expect(count.saw(gained: start + 900, cash: nil, step: 100) == 0)
    }
}

@Suite struct BuyCountTests {
    private let recovery = sdkTable.named("Max Recovery")!
    private let damage = sdkTable.named("Damage")!

    /// A buy as the driver makes it: one tap, then tens, each followed by a look that shows the
    /// card at `gainedSeen` (nil: the card could not be read) and the cash at `cash`.
    private func run(_ info: UpgradeInfo, start: Int, cash: Double, bursts: [(taps: Int, gainedSeen: Int?, cash: Double?)]) -> BuyCount {
        var count = BuyCount(info, start: start, cash: cash)
        for burst in bursts {
            count.tapped(burst.taps)
            _ = count.saw(gained: burst.gainedSeen, cash: burst.cash)
        }
        return count
    }

    // The run of 2026-12-03, battle 2: the last burst's card could not be read and the burst was
    // not counted (+61 of 63, +21 of 24, +11 of 15), though the cash had paid for every level.
    @Test func aBurstWhoseCardCannotBeReadIsCountedByTheCash() {
        for (start, planned, before, after, price) in [(66, 63, 8_320_000.0, 176_940.0, 8_151_939.0), (138, 24, 8_800_000.0, 210_930.0, 8_597_110.0),
                                                       (171, 15, 8_510_000.0, 240_560.0, 8_279_241.0)] {
            var bursts: [(taps: Int, gainedSeen: Int?, cash: Double?)] = []
            var sent = 0
            while sent < planned {
                let size = sent == 0 ? 1 : min(10, planned - sent)
                sent += size
                // Every look but the last shows the card, moved on by the taps sent.
                bursts.append((size, sent < planned ? start + sent : nil, sent < planned ? nil : after))
            }
            let count = run(recovery, start: start, cash: before, bursts: bursts)
            #expect(count.levels == planned)
            #expect(count.taps == planned)
            #expect(count.byCash)
            #expect(abs(count.cost - price) < 1)
        }
    }

    @Test func levelsALookShowedLateAreMadeUpByTheNext() {
        // Ten taps, and the look shows eight of them; the look after the next ten shows all twenty.
        var count = BuyCount(recovery, start: 66, cash: nil)
        count.tapped(10)
        #expect(count.saw(gained: 74, cash: nil) == 8)
        count.tapped(10)
        #expect(count.saw(gained: 86, cash: nil) == 12)
        #expect(count.levels == 20 && !count.byCash)
    }

    @Test func noMoreLevelsThanTapsAndNoneWithoutEither() {
        // A card further on than the taps could take it (free levels): the taps are the most.
        var count = BuyCount(recovery, start: 66, cash: 8_320_000)
        count.tapped(1)
        #expect(count.saw(gained: 70, cash: nil) == 1)
        // A tap that bought nothing: the card and the cash stand.
        count.tapped(1)
        #expect(count.saw(gained: 67, cash: shownCash(8_320_000 - recovery.prices[66])) == 0)
        // Neither the card nor the cash read: nothing is counted.
        var blind = BuyCount(recovery, start: 66, cash: 8_320_000)
        blind.tapped(10)
        #expect(blind.saw(gained: nil, cash: nil) == 0)
        #expect(blind.levels == 0 && blind.cost == 0)
    }

    @Test func aPriceThatDoesNotMoveIsHelpedByTheCashOverTheWholeBuy() throws {
        let gained = try #require((1000..<3000).first { shownCash(damage.prices[$0]) == shownCash(damage.prices[$0 + 1]) && damage.prices[$0] > 1e6 })
        let cash = 38_710_000.0
        var count = BuyCount(damage, start: gained, cash: cash)
        count.tapped(1)
        // The price reads the same row as before; the cash fell by one level's price.
        #expect(count.saw(gained: gained, cash: shownCash(cash - damage.cost(gained: gained, levels: 1)!)) == 1)
        count.tapped(10)
        #expect(count.saw(gained: gained + 1, cash: shownCash(cash - damage.cost(gained: gained, levels: 11)!)) == 10)
        #expect(count.levels == 11 && count.byCash)
    }
}

@Suite struct PresetTests {
    private func parse(_ json: String) throws -> [String: UpgradePreset] {
        try parsePresets(Data(json.utf8), table: sdkTable)
    }

    @Test func aPresetIsRead() throws {
        let presets = try parse(#"""
        { "_about": "ignored",
          "Farm": { "notes": "x", "freeHorizonWaves": 200, "keepCash": "1.00M",
                    "buy": [ { "stat": "Health", "to": 2000, "why": "y" }, { "stat": "Range", "to": "max", "fromWave": 50 } ] } }
        """#)
        let farm = try #require(presets["Farm"])
        #expect(presets.count == 1)
        #expect(farm.freeHorizonWaves == 200)
        #expect(farm.keepCash == 1e6)
        #expect(farm.buy == [PresetEntry(key: key("Health"), name: "Health", to: 2000, fromWave: nil),
                             PresetEntry(key: key("Attack Range"), name: "Attack Range", to: nil, fromWave: 50)])
    }

    @Test func aPresetMayAskForAVisitEverySoManyWaves() throws {
        let presets = try parse(#"{ "Push": { "everyWaves": 5, "buy": [] }, "Farm": { "buy": [] } }"#)
        #expect(presets["Push"]?.everyWaves == 5)
        #expect(presets["Farm"]?.everyWaves == nil)
        for bad in ["0", "2.5", "\"five\""] {
            #expect(throws: UpgradeError("preset Push: everyWaves is a whole number of waves, 1 or more")) {
                try parse(#"{ "Push": { "everyWaves": \#(bad), "buy": [] } }"#)
            }
        }
    }

    @Test func aVisitByWavesIsDueEverySoManyWavesOnceTheLevelsAreKnown() {
        // From the battle's start: wave 5 is the first, then five after each visit or look at the cash.
        #expect(!waveVisitDue(every: 5, wave: 4, lastVisitWave: nil, levelsKnown: true))
        #expect(waveVisitDue(every: 5, wave: 5, lastVisitWave: nil, levelsKnown: true))
        #expect(!waveVisitDue(every: 5, wave: 32, lastVisitWave: 28, levelsKnown: true))
        #expect(waveVisitDue(every: 5, wave: 33, lastVisitWave: 28, levelsKnown: true))
        // A wave skipped past the mark (Wave Skip) still makes it due.
        #expect(waveVisitDue(every: 5, wave: 35, lastVisitWave: 28, levelsKnown: true))
        // A preset without it, and a battle met part way with no export of its own, are not.
        #expect(!waveVisitDue(every: nil, wave: 100, lastVisitWave: nil, levelsKnown: true))
        #expect(!waveVisitDue(every: 5, wave: 100, lastVisitWave: nil, levelsKnown: false))
    }

    @Test func aMistakeIsSaidAtTheStart() {
        #expect(throws: UpgradeError("preset Farm, buy entry 1: no upgrade is called \"Healht\"")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Healht", "to": 5 } ] } }"#)
        }
        #expect(throws: UpgradeError("preset Farm, buy entry 1: Orbs goes no higher than 4")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Orbs", "to": 5 } ] } }"#)
        }
        #expect(throws: UpgradeError("preset Farm, buy entry 1 has no \"to\" (a level, or \"max\") and no \"gain\" (levels gained this battle)")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Orbs" } ] } }"#)
        }
        #expect(throws: UpgradeError("preset Farm has no \"buy\" list")) { try parse(#"{ "Farm": {} }"#) }
    }

    @Test func autoTakesTheCardPresetsName() {
        let presets = ["Farm": UpgradePreset(name: "Farm"), "Push": UpgradePreset(name: "Push")]
        #expect(choosePreset("auto", from: presets, cardPreset: "farm").preset?.name == "Farm")
        #expect(choosePreset("Push", from: presets, cardPreset: "Farm").preset?.name == "Push")
        #expect(choosePreset("auto", from: presets, cardPreset: "DATA").preset == nil)
        #expect(choosePreset("auto", from: presets, cardPreset: nil).preset == nil)
    }

    @Test func aPresetServesTheCardPresetsItLists() throws {
        let presets = try parse(#"""
        { "Farm": { "buy": [] },
          "Data": { "cardPresets": ["DATA2", " Research "], "buy": [] } }
        """#)
        #expect(presets["Data"]?.cardPresets == ["DATA2", "Research"])
        #expect(choosePreset("auto", from: presets, cardPreset: "DATA").preset?.name == "Data")
        #expect(choosePreset("auto", from: presets, cardPreset: "data2").preset?.name == "Data")
        #expect(choosePreset("auto", from: presets, cardPreset: "Research ").preset?.name == "Data")
        #expect(choosePreset("auto", from: presets, cardPreset: "Push").preset == nil)
        // A preset asked for by name is that one: the card presets it lists are not names for it.
        #expect(choosePreset("DATA2", from: presets, cardPreset: "Farm").preset == nil)
        #expect(choosePreset(" farm ", from: presets, cardPreset: "DATA").preset?.name == "Farm")
        #expect(choosePreset("auto", from: presets, cardPreset: "DATA2").why == "the card preset in use is DATA2, which Data also serves")
    }

    @Test func oneCardPresetHasOnePreset() {
        #expect(throws: UpgradeError("presets Farm and farm both answer to the card preset farm: only one may")) {
            try parse(#"{ "Farm": { "buy": [] }, "farm": { "buy": [] } }"#)
        }
        #expect(throws: UpgradeError("presets Farm and Push both answer to the card preset Farm: only one may")) {
            try parse(#"{ "Farm": { "buy": [] }, "Push": { "cardPresets": ["Farm"], "buy": [] } }"#)
        }
    }

    @Test func aKeyThatMeansNothingIsRefused() {
        #expect(throws: UpgradeError("preset Farm, buy entry 1 has a key that means nothing: fromwave (an entry has: brackets, fromWave, gain, notes, stat, to, why)")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Health", "to": 5, "fromwave": 50 } ] } }"#)
        }
        #expect(throws: UpgradeError("preset Farm has a key that means nothing: keepcash (a preset has: afterDemonMode, bracketMinutes, buy, cardPresets, cards, dissonant, everyWaves, freeHorizonWaves, keepCash, lateSwap, notes, perks, tournament, why)")) {
            try parse(#"{ "Farm": { "keepcash": 5, "buy": [] } }"#)
        }
        // A key that starts with _ is a note, here as at the top.
        #expect((try? parse(#"{ "Farm": { "_was": 1, "buy": [ { "stat": "Health", "to": 5, "_old": 9 } ] } }"#))?.count == 1)
    }

    @Test func anEntryMaySayTheLevelsToGainInPlaceOfTheLevel() throws {
        let presets = try parse(#"{ "Farm": { "buy": [ { "stat": "Health", "gain": 300 }, { "stat": "Damage", "to": 1800 } ] } }"#)
        #expect(presets["Farm"]?.buy == [PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 300),
                                         PresetEntry(key: key("Damage"), name: "Damage", to: 1800, fromWave: nil)])
        // The level it is after goes with the workshop's, and no higher than the stat does.
        let entry = PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 300)
        #expect(entry.target(workshop: 2500, maxLevel: 6000) == 2800)
        #expect(entry.target(workshop: 5900, maxLevel: 6000) == 6000)
        #expect(throws: UpgradeError("preset Farm, buy entry 1 has both \"to\" and \"gain\": an entry has one")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Health", "to": 2800, "gain": 300 } ] } }"#)
        }
        for bad in ["0", "2.5", "\"max\""] {
            #expect(throws: UpgradeError("preset Farm, buy entry 1: \"gain\" is a whole number of levels, 1 or more")) {
                try parse(#"{ "Farm": { "buy": [ { "stat": "Health", "gain": \#(bad) } ] } }"#)
            }
        }
        #expect(throws: UpgradeError("preset Farm, buy entry 1: Orbs goes no higher than 4")) {
            try parse(#"{ "Farm": { "buy": [ { "stat": "Orbs", "gain": 5 } ] } }"#)
        }
    }

    @Test func aPresetMayHaveItsStatsTakeTurns() throws {
        let presets = try parse(#"{ "Push": { "bracketMinutes": 0.5, "buy": [ { "stat": "Health", "gain": 50, "brackets": 3 }, { "stat": "Damage", "to": "max" } ] }, "Farm": { "buy": [] } }"#)
        #expect(presets["Push"]?.bracketMinutes == 0.5)
        #expect(presets["Push"]?.buy.map(\.brackets) == [3, 1])
        #expect(presets["Farm"]?.bracketMinutes == nil)
        for bad in ["0", "-1", "\"one\""] {
            #expect(throws: UpgradeError("preset Push: bracketMinutes is a number of minutes, more than 0")) {
                try parse(#"{ "Push": { "bracketMinutes": \#(bad), "buy": [] } }"#)
            }
        }
        for bad in ["0", "1.5"] {
            #expect(throws: UpgradeError("preset Push, buy entry 1: \"brackets\" is a whole number, 1 or more")) {
                try parse(#"{ "Push": { "buy": [ { "stat": "Health", "to": "max", "brackets": \#(bad) } ] } }"#)
            }
        }
    }

    @Test func aFileThatIsNotJSONSaysWhere() {
        do {
            _ = try parse("{ \"Farm\": { \"buy\": [ }")
            Issue.record("it was read")
        } catch {
            #expect("\(error)".hasPrefix("the upgrade presets could not be read: "))
            #expect("\(error)".count > "the upgrade presets could not be read: ".count)
        }
    }

    @Test func theExportsAgeIsSaidInAFewWords() {
        #expect(ageText(40.2) == "40s")
        #expect(ageText(190) == "3m 10s")
        #expect(ageText(7500) == "2h 5m")
        #expect(ageText(-3) == "0s")
    }

    @Test func aTournamentIsBoughtForByThePresetThatSaysSoWhateverTheCards() throws {
        func read(_ json: String) throws -> [String: UpgradePreset] { try parsePresets(Data(json.utf8), table: sdkTable) }
        let presets = try read(#"{ "Push": { "buy": [] }, "Gold": { "tournament": true, "cardPresets": ["Tournament"], "buy": [] }, "No attack": { "dissonant": "attack", "buy": [] } }"#)
        #expect(presets["Gold"]?.tournament == true && presets["Push"]?.tournament == false)
        // On Push's cards a tournament is Gold's, and a climb is Push's.
        #expect(choosePreset("auto", from: presets, cardPreset: "Push", tournament: true).preset?.name == "Gold")
        #expect(choosePreset("auto", from: presets, cardPreset: "Push", tournament: true).why == "a tournament")
        #expect(choosePreset("auto", from: presets, cardPreset: "Push").preset?.name == "Push")
        // With the card preset unread it is still known, and it answers to its card presets as before.
        #expect(choosePreset("auto", from: presets, cardPreset: nil, tournament: true).preset?.name == "Gold")
        #expect(choosePreset("auto", from: presets, cardPreset: "Tournament").preset?.name == "Gold")
        // A preset asked for by name is the one played.
        #expect(choosePreset("Push", from: presets, cardPreset: "Push", tournament: true).preset?.name == "Push")
        // None says so: by the cards, as before 2026-12-24.
        let plain = try read(#"{ "Push": { "buy": [] }, "Tournament": { "tournament": false, "buy": [] } }"#)
        #expect(choosePreset("auto", from: plain, cardPreset: "Push", tournament: true).preset?.name == "Push")
        let wrong = [
            (#"{ "A": { "tournament": "yes", "buy": [] } }"#, "preset A: tournament is true or false"),
            (#"{ "A": { "tournament": true, "buy": [] }, "B": { "tournament": true, "buy": [] } }"#, "presets A and B are both for tournaments: only one may be"),
            (#"{ "A": { "dissonant": "attack", "tournament": true, "buy": [] } }"#, "preset A is for a Dissonant run: it cannot be the tournaments' too"),
        ]
        for (json, why) in wrong { #expect(throws: UpgradeError(why)) { try read(json) } }
    }

    @Test func aDissonantRunHasItsOwnPresetAndItsCards() throws {
        let cards = CardCatalog(cards: [(0, "Damage"), (2, "Health"), (6, "Coins")])
        func read(_ json: String) throws -> [String: UpgradePreset] { try parsePresets(Data(json.utf8), table: sdkTable, cards: cards) }
        let presets = try read(#"""
        { "DISSONANT": { "dissonant": "utility", "buy": [] },
          "No attack": { "dissonant": "attack", "cards": { "preset": "DISSONANT", "equip": ["health", "Coins"], "why": "x" }, "buy": [] } }
        """#)
        #expect(presets["No attack"]?.dissonant == .attack && presets["DISSONANT"]?.dissonant == .utility)
        #expect(presets["No attack"]?.cards == CardSet(preset: "DISSONANT", equip: ["Health", "Coins"]))
        // A preset for usual battles may say its cards as well (since 2026-12-24): --cards-set puts them in.
        #expect(try read(#"{ "Push": { "cards": { "preset": "Push", "equip": ["Health", "damage"] }, "buy": [] } }"#)["Push"]?.cards
                == CardSet(preset: "Push", equip: ["Health", "Damage"]))
        let wrong = [
            (#"{ "A": { "dissonant": "orbs", "buy": [] } }"#, "preset A: dissonant is the tab the run goes without: attack, defense, utility or weapons"),
            (#"{ "A": { "dissonant": "attack", "buy": [] }, "B": { "dissonant": "attack", "buy": [] } }"#, "presets A and B are both for a Dissonant run without Attack: only one may be"),
            (#"{ "A": { "dissonant": "attack", "cardPresets": ["X"], "buy": [] } }"#, "preset A is for a Dissonant run, which is not told by its cards: it has no cardPresets"),
            (#"{ "A": { "dissonant": "attack", "cards": { "preset": "X", "equip": ["Healht"] }, "buy": [] } }"#, "preset A: no card is called \"Healht\""),
            (#"{ "A": { "dissonant": "attack", "cards": { "preset": "X", "equip": ["Health", "health"] }, "buy": [] } }"#, "preset A: the card Health is there twice"),
            (#"{ "A": { "dissonant": "attack", "cards": ["Health"], "buy": [] } }"#, "preset A: cards has the game's card preset they go in (\"preset\") and the cards (\"equip\", a list of names)"),
        ]
        for (json, why) in wrong { #expect(throws: UpgradeError(why)) { try read(json) } }
    }

    @Test func aDissonantRunIsBoughtForByItsOwnPresetWhateverWasAskedFor() {
        var attack = UpgradePreset(name: "Dissonant Attack"), utility = UpgradePreset(name: "DISSONANT")
        (attack.dissonant, utility.dissonant) = (.attack, .utility)
        let presets = ["Farm": UpgradePreset(name: "Farm"), "Dissonant Attack": attack, "DISSONANT": utility]
        for asked in ["auto", "Farm"] {
            #expect(choosePreset(asked, from: presets, cardPreset: "Farm", kind: .dissonant(.attack)).preset?.name == "Dissonant Attack")
            #expect(choosePreset(asked, from: presets, cardPreset: "DISSONANT", kind: .dissonant(.attack)).why == "a Dissonant run without Attack")
            // No preset for the kind: as ever, and it is said.
            let none = choosePreset(asked, from: presets, cardPreset: "Farm", kind: .dissonant(.weapons))
            #expect(none.preset?.name == "Farm" && none.why.hasSuffix("no preset is for a Dissonant run without Ultimate Weapons"))
        }
        // One for a Dissonant run, asked for by name, is the one.
        #expect(choosePreset("dissonant", from: presets, cardPreset: "Farm", kind: .dissonant(.attack)).preset?.name == "DISSONANT")
        // And a usual battle never has one by its cards' name.
        for kind in [BattleKind.unknown, .usual] {
            #expect(choosePreset("auto", from: presets, cardPreset: "DISSONANT", kind: kind).preset == nil)
            #expect(choosePreset("Farm", from: presets, cardPreset: "DISSONANT", kind: kind).preset?.name == "Farm")
        }
    }

    @Test func theExamplesPresetsAreRead() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cards = try parseCardCatalog(Data(contentsOf: root.appendingPathComponent("Tests/Fixtures/cards/card-catalog.json")))
        // (The table above has the few upgrades the tests buy. The example names these besides.)
        let others = [(UpgradeTab.defense, 2, "Defense Absolute"), (.utility, 2, "Coins / Kill Bonus"), (.utility, 11, "Enemy Attack Level Skip")]
            .map { UpgradeInfo(key: UpgradeKey(tab: $0.0, index: $0.1), name: $0.2, stat: $0.2, maxLevel: 6000, prices: []) }
        let table = UpgradeTable(upgrades: sdkTable.upgrades + others)
        let presets = try parsePresets(Data(contentsOf: root.appendingPathComponent("upgrade-presets.example.json")), table: table, cards: cards)
        #expect(presets["No attack"]?.dissonant == .attack && presets["No attack"]?.cards?.equip.first == "Health")
    }

    @Test func theExportNamesEveryCardPreset() {
        let export = parseGameExport(["PresetName": ["Push", "Farm", "DATA"], "CurrentPreset": 1], path: "", writtenAt: Date())
        #expect(export.cardPreset == "Farm")
        #expect(export.cardPresetNames == ["Push", "Farm", "DATA"])
    }
}

@Suite struct PresetChoiceTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)
    private func state(_ asked: String, export: [String: Any]?, writtenAt: Date) throws -> UpgradeState {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("tool_export.json").path
        if let export = export {
            try JSONSerialization.data(withJSONObject: export).write(to: URL(fileURLWithPath: path))
            try FileManager.default.setAttributes([.modificationDate: writtenAt], ofItemAtPath: path)
        }
        let presets = ["Farm": UpgradePreset(name: "Farm"), "Push": UpgradePreset(name: "Push")]
        return UpgradeState(table: sdkTable, presets: presets, asked: asked, exportPath: export == nil ? nil : path)
    }

    @Test func anOldExportsCardPresetIsNotBoughtBy() throws {
        let fresh = try state("auto", export: ["PresetName": ["Push", "Farm"], "CurrentPreset": 1], writtenAt: at)
        #expect(fresh.preset?.name == "Farm")
        #expect(!fresh.presetIsStale(now: at.addingTimeInterval(200)))
        #expect(fresh.presetIsStale(now: at.addingTimeInterval(400)))
        #expect(fresh.presetReason(now: at.addingTimeInterval(190)) == "the card preset in use is Farm, by the export written 3m 10s ago")
    }

    @Test func aPresetAskedForByNameDoesNotGoByTheExport() throws {
        let named = try state("Push", export: ["PresetName": ["Push", "Farm"], "CurrentPreset": 1], writtenAt: at)
        #expect(named.preset?.name == "Push")
        #expect(!named.presetIsStale(now: at.addingTimeInterval(4000)))
        #expect(named.presetReason(now: at) == "asked for")
        let none = try state("auto", export: nil, writtenAt: at)
        #expect(none.preset == nil)
        #expect(none.presetIsStale(now: at))
    }

    @Test func aBattleMetPartWayHasNoLevelsUntilAnExportOfItIsRead() throws {
        let state = try state("auto", export: ["PresetName": ["Push", "Farm"], "CurrentPreset": 1], writtenAt: at)
        state.newBattle(at: at)
        #expect(state.levelsKnown)
        state.metPartWay()
        #expect(!state.levelsKnown && state.battleBegan == nil && state.levels.export == nil)
        #expect(state.preset?.name == "Farm")
    }

    // 2026-12-28: a Tier 15 battle's first visit said "waiting: Health Regen, 228 more for $19.44B", the Tier 7 farm's.
    @Test func whatABattleWaitedToBuyIsNotSaidOfTheNext() throws {
        let state = try state("auto", export: ["PresetName": ["Push", "Farm"], "CurrentPreset": 1], writtenAt: at)
        state.waiting = "Health Regen, 228 more for $19.44B"
        state.newBattle(at: at)
        #expect(state.waiting == nil)
        state.waiting = "Health, 1 more for $312"
        state.metPartWay()
        #expect(state.waiting == nil)
    }

    /// A state with a preset for the Attack-off run beside Farm, its export rewritten as a test asks.
    private func dissonantState(_ asked: String) throws -> (state: UpgradeState, write: ([String: Any], Date) throws -> Void) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("tool_export-\(UUID().uuidString).json").path
        func write(_ export: [String: Any], at: Date) throws {
            try JSONSerialization.data(withJSONObject: export).write(to: URL(fileURLWithPath: path))
            try FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: path)
        }
        try write(usual, at: at)
        var own = UpgradePreset(name: "Dissonant Attack")
        own.dissonant = .attack
        let farm = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Damage"), name: "Damage"), PresetEntry(key: key("Health"), name: "Health")])
        return (UpgradeState(table: sdkTable, presets: ["Farm": farm, "Dissonant Attack": own], asked: asked, exportPath: path), { try write($0, at: $1) })
    }
    private let usual: [String: Any] = ["PresetName": ["Push", "Farm"], "CurrentPreset": 1, "RoundActiveBool": true, "CurrentTier": 7, "CurrentWave": 3000,
                                        "DissonanceActive": false, "DissonanceSelected": 0]
    private func inAttackOff(wave: Int) -> [String: Any] { usual.merging(["DissonanceActive": true, "DissonanceSelected": 1, "CurrentWave": wave]) { $1 } }

    @Test func aRunTheToolStartedIsBoughtForAtOnceHoweverOldTheExport() throws {
        let (state, _) = try dissonantState("Farm")
        #expect(state.preset?.name == "Farm")
        state.newBattle(at: at.addingTimeInterval(4000), kind: .dissonant(.attack))
        #expect(state.preset?.name == "Dissonant Attack" && !state.presetIsStale(now: at.addingTimeInterval(4000)))
        // The battle after it, not known to be one.
        state.newBattle(at: at.addingTimeInterval(9000))
        #expect(state.preset?.name == "Farm")
    }

    @Test func theKindIsTakenFromAnExportOfTheBattleAndNotFromOneBeforeIt() throws {
        let (state, write) = try dissonantState("auto")
        state.newBattle(at: at.addingTimeInterval(100), kind: .dissonant(.attack))
        // Written before the battle began, and of another: the kind stands.
        _ = state.refresh(tier: 7, wave: 3)
        #expect(state.kind == .dissonant(.attack))
        // One of the battle itself, met by hand.
        state.newBattle(at: at.addingTimeInterval(200))
        #expect(state.kind == .unknown && state.preset?.name == "Farm")
        try write(inAttackOff(wave: 20), at.addingTimeInterval(300))
        #expect(state.refresh(tier: 7, wave: 21))
        #expect(state.kind == .dissonant(.attack) && state.preset?.name == "Dissonant Attack")
    }

    // The game writes its export every five minutes. One that was not taken at its first reading was let go until
    // the next: an export a wave or two ahead of where the driver was did not look like this battle's yet.
    @Test func anExportNotTakenAtFirstIsReadAgainAFewTimes() throws {
        let (state, write) = try dissonantState("auto")
        state.newBattle(at: at.addingTimeInterval(200))
        try write(usual.merging(["CurrentWave": 40]) { $1 }, at.addingTimeInterval(300))
        // The driver is at wave 20: the export is far ahead, and is not taken.
        let now = at.addingTimeInterval(301)
        #expect(!state.refresh(tier: 7, wave: 20, now: now))
        // Not again at once, and then again: by when the driver has come to its wave.
        #expect(!state.refresh(tier: 7, wave: 40, now: now.addingTimeInterval(5)))
        #expect(state.refresh(tier: 7, wave: 40, now: now.addingTimeInterval(16)))
        // Taken, it is not read again.
        #expect(!state.refresh(tier: 7, wave: 41, now: now.addingTimeInterval(60)))
        // One that is never this battle's is given up after a few readings.
        try write(usual.merging(["CurrentTier": 9]) { $1 }, at.addingTimeInterval(400))
        var taken = 0
        for step in 0..<10 where state.refresh(tier: 7, wave: 41, now: at.addingTimeInterval(401 + Double(step) * 20)) { taken += 1 }
        #expect(taken == 0 && state.exportNotTaken?.tries == UpgradeState.mostExportTries)
    }

    @Test func aDisabledTabSaysTheKindOnlyWhileNothingElseHas() throws {
        let (state, _) = try dissonantState("auto")
        state.newBattle(at: at)
        state.sawDisabled(.attack)
        #expect(state.kind == .dissonant(.attack) && state.preset?.name == "Dissonant Attack")
        // A usual battle, known to be one: a Saboteur's doing.
        state.newBattle(at: at, kind: .usual)
        state.sawDisabled(.attack)
        #expect(state.kind == .usual && state.preset?.name == "Farm")
    }

    @Test func nothingIsPlannedOnTheTabTheRunGoesWithout() throws {
        let (state, _) = try dissonantState("Farm")
        // Defense disabled, with no preset of its own: Farm's, less the stats that cannot be bought.
        state.newBattle(at: at, kind: .dissonant(.defense))
        #expect(state.preset?.name == "Farm")
        #expect(Set(try #require(state.plan(wave: 5, cash: 1e6)).buys.map(\.name)) == ["Damage"])
        state.newBattle(at: at, kind: .usual)
        #expect(state.plan(wave: 5, cash: 1e15)?.buys.map(\.name) == ["Damage", "Health"])
    }

    @Test func theChoiceFollowsTheCardPreset() throws {
        let state = try state("auto", export: ["PresetName": ["Push", "Farm", "DATA"], "CurrentPreset": 1], writtenAt: at)
        state.choose(from: parseGameExport(["PresetName": ["Push", "Farm", "DATA"], "CurrentPreset": 0], path: "", writtenAt: at), announce: false)
        #expect(state.preset?.name == "Push")
        #expect(state.cardPreset == "Push")
        state.choose(from: parseGameExport(["PresetName": ["Push", "Farm", "DATA"], "CurrentPreset": 2], path: "", writtenAt: at), announce: false)
        #expect(state.preset == nil)
        #expect(state.presetWhy.hasPrefix("the card preset in use is DATA, and no preset is named for it"))
    }
}

@Suite struct PlanTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)
    private var levels: RunLevels {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        levels.adopt(export(at: at), table: sdkTable)
        return levels
    }
    private func entry(_ name: String, _ to: Int?, from wave: Int? = nil) -> PresetEntry {
        PresetEntry(key: key(name), name: name, to: to, fromWave: wave)
    }

    @Test func entriesAreBoughtInOrderAndTheFirstCashDoesNotCoverStopsThePlan() {
        let preset = UpgradePreset(name: "Farm", buy: [entry("Health", 1570), entry("Damage", 850), entry("Critical Factor", nil)])
        let health = sdkTable.named("Health")!, damage = sdkTable.named("Damage")!
        let both = health.cost(gained: 63, levels: 7)! + damage.cost(gained: 42, levels: 3)!
        let plan = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: both + 1)
        #expect(plan.buys.map(\.levels) == [7, 3, 0].filter { $0 > 0 })
        #expect(plan.buys.first?.fromLevel == 1563)
        #expect(plan.waitingFor?.name == "Critical Factor")
        // Short of the second: as much of it as the cash covers, then the plan waits there.
        let short = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: health.cost(gained: 63, levels: 7)! + 1)
        #expect(short.buys.map(\.name) == ["Health"])
        #expect(short.waitingFor?.name == "Damage")
    }

    @Test func freeUpgradesExpectedWithinTheHorizonAreNotBought() {
        // Damage has had 42 free levels in 334 waves: 0.126 a wave, 25 in 200 waves.
        let preset = UpgradePreset(name: "Farm", freeHorizonWaves: 200, buy: [entry("Damage", 860)])
        let plan = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: 1e12)
        #expect(plan.buys.isEmpty)
        #expect(plan.notes.first?.contains("left to free upgrades") == true)
        let further = planPurchases(UpgradePreset(name: "Farm", freeHorizonWaves: 200, buy: [entry("Damage", 900)]), table: sdkTable, levels: levels, wave: 334, cash: 1e12)
        #expect(further.buys.first?.levels == 900 - 847 - 25)
    }

    @Test func keptCashAWaveToWaitForAndAStatAlreadyThere() {
        let damage = sdkTable.named("Damage")!
        let preset = UpgradePreset(name: "Push", keepCash: 1000, buy: [entry("Cash Bonus", nil), entry("Health", 1564, from: 500), entry("Damage", 848)])
        let plan = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: 1000 + damage.prices[42])
        #expect(plan.buys.map(\.name) == ["Damage"])
        #expect(plan.notes == ["Health: from wave 500"])
        #expect(planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: 1000).buys.isEmpty)
    }

    @Test func aStatNamedTwiceIsCountedOnceBought() {
        let preset = UpgradePreset(name: "Farm", buy: [entry("Damage", 850), entry("Damage", 852)])
        let plan = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: 1e12)
        #expect(plan.buys.map(\.levels) == [3, 2])
        #expect(plan.buys.last?.fromGained == 45)
    }

    @Test func eachRungOfALadderCarriesTheLevelItAimsAt() {
        // Damage has had 42 free levels in 334 waves: 0.126 a wave, 12 in 100 waves.
        let preset = UpgradePreset(name: "Farm", freeHorizonWaves: 100, buy: [entry("Damage", 900), entry("Health", 1600), entry("Damage", 1000)])
        let plan = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: 1e12)
        #expect(plan.buys.map(\.name) == ["Damage", "Health", "Damage"])
        #expect(plan.buys[0].aim == 900 - 12 && plan.buys[0].levels == 900 - 12 - 847)
        #expect(plan.buys[2].aim == 1000 - 12 && plan.buys[2].fromLevel == 888 && plan.buys[2].levels == 100)
    }

    @Test func aGainIsCountedFromTheWorkshopsLevel() {
        // Health: workshop 1500, 1563 in the run (63 gained). Gain 70 is level 1570, seven more.
        let gain = PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 70)
        let plan = planPurchases(UpgradePreset(name: "Farm", buy: [gain]), table: sdkTable, levels: levels, wave: 334, cash: 1e12)
        #expect(plan.buys.map(\.levels) == [7])
        #expect(plan.buys.first?.aim == 1570 && plan.buys.first?.fromGained == 63)
        // One already passed is not bought, and one past the stat's highest stops there.
        let passed = PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 60)
        #expect(planPurchases(UpgradePreset(name: "Farm", buy: [passed]), table: sdkTable, levels: levels, wave: 334, cash: 1e12).buys.isEmpty)
        let past = PresetEntry(key: key("Critical Factor"), name: "Critical Factor", to: nil, fromWave: nil, gain: 100)
        #expect(planPurchases(UpgradePreset(name: "Farm", buy: [past]), table: sdkTable, levels: levels, wave: 334, cash: 1e12).buys.first?.aim == 150)
    }

    // The levels of a battle whose last two exports are 300 seconds apart, the cash earned between
    // them $600K: $120K a minute.
    private var levelsWithARate: RunLevels {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        var first = export(at: at), second = export(at: at.addingTimeInterval(300))
        first.cashEarned = 1_000_000; first.realTime = 2310
        second.cashEarned = 1_600_000; second.realTime = 2610
        levels.adopt(first, table: sdkTable)
        levels.adopt(second, table: sdkTable)
        return levels
    }

    @Test func theCashAMinuteIsByTheLastTwoExports() {
        #expect(levelsWithARate.cashPerMinute() == 120_000)
        // One export only: the whole battle so far. None, or one that does not say: not known.
        var one = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        #expect(one.cashPerMinute() == nil)
        var only = export(at: at)
        only.cashEarned = 2_610_440
        one.adopt(only, table: sdkTable)
        #expect(one.cashPerMinute() == 60_000)
        // The same export read again does not make the rate one over no time.
        one.adopt(only, table: sdkTable)
        #expect(one.cashPerMinute() == 60_000)
        #expect(levels.cashPerMinute() == nil)
        #expect(parseGameExport(["CashEarnedThisRound": 1_977_766_871.8], path: "", writtenAt: at).cashEarned == 1_977_766_871.8)
    }

    @Test func statsTakeTurnsOfABracketEach() {
        // $120K a minute and half a minute a turn: $60K each. Health from 63 gained, Damage from 42.
        let health = sdkTable.named("Health")!, damage = sdkTable.named("Damage")!
        let preset = UpgradePreset(name: "Push", bracketMinutes: 0.5, buy: [entry("Health", nil), entry("Damage", nil)])
        let healthTurn = health.affordable(gained: 63, cash: 60_000, limit: 9999), damageTurn = damage.affordable(gained: 42, cash: 60_000, limit: 9999)
        let both = health.cost(gained: 63, levels: healthTurn)! + damage.cost(gained: 42, levels: damageTurn)!
        let plan = planPurchases(preset, table: sdkTable, levels: levelsWithARate, wave: 334, cash: both)
        #expect(plan.bracket == 60_000)
        #expect(plan.buys.map(\.name) == ["Health", "Damage"])
        #expect(plan.buys.map(\.levels) == [healthTurn, damageTurn])
        // Both have had their turn: the next round begins with Health, which the cash no longer covers.
        #expect(plan.waitingFor?.name == "Health")
        #expect(plan.turns.onTurn == key("Health") && plan.turns.served.isEmpty && plan.turns.spent == 0)
        // More cash goes round again, and a stat's turns in one plan are one buy.
        let twice = planPurchases(preset, table: sdkTable, levels: levelsWithARate, wave: 334, cash: both * 3)
        #expect(twice.buys.map(\.name) == ["Health", "Damage"])
        #expect(twice.buys[0].levels > healthTurn && twice.buys[1].levels > damageTurn)
        // Without the cash a minute, the list is the strict order it was.
        let strict = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: both)
        #expect(strict.bracket == nil && strict.buys.map(\.name) == ["Health"])
    }

    @Test func aTurnCashDoesNotCoverIsKeptUntilTheNextPlan() {
        let health = sdkTable.named("Health")!
        let preset = UpgradePreset(name: "Push", bracketMinutes: 0.5, buy: [entry("Health", nil), entry("Damage", nil)])
        let part = health.cost(gained: 63, levels: 3)!
        let first = planPurchases(preset, table: sdkTable, levels: levelsWithARate, wave: 334, cash: part)
        #expect(first.buys.map(\.levels) == [3])
        #expect(first.waitingFor?.name == "Health")
        #expect(first.turns == BracketTurns(served: [], onTurn: key("Health"), spent: part))
        // The next plan goes on with Health's turn where it stopped: what is left of its $60K.
        var levels = levelsWithARate
        levels.bought(key("Health"), levels: 3, at: at.addingTimeInterval(400))
        let rest = health.affordable(gained: 66, cash: 60_000 - part, limit: 9999)
        let next = planPurchases(preset, table: sdkTable, levels: levels, wave: 335, cash: 1e6, turns: first.turns)
        #expect(next.buys.first?.name == "Health")
        #expect(next.buys.map(\.name).prefix(2) == ["Health", "Damage"])
        // Health's first turn ends with its bracket; it is bought again only on the next round.
        let alone = planPurchases(preset, table: sdkTable, levels: levels, wave: 335, cash: health.cost(gained: 66, levels: rest)!, turns: first.turns)
        #expect(alone.buys.map(\.levels) == [rest])
        #expect(alone.turns.served == [key("Health")] && alone.waitingFor?.name == "Damage")
    }

    @Test func aTurnIsOneLevelAtTheLeastAndAsManyBracketsAsTheEntrySays() {
        // Max Recovery's rows soon cost more than a small bracket: a turn still buys one.
        let recovery = sdkTable.named("Max Recovery")!
        var first = export(at: at), second = export(at: at.addingTimeInterval(300))
        first.cashEarned = 0; first.realTime = 2310
        second.cashEarned = 50; second.realTime = 2610
        var slow = RunLevels(table: sdkTable, workshopFrom: export(), at: at)
        slow.adopt(first, table: sdkTable)
        slow.adopt(second, table: sdkTable)
        let preset = UpgradePreset(name: "Push", bracketMinutes: 1, buy: [entry("Max Recovery", nil), entry("Damage", nil)])
        let plan = planPurchases(preset, table: sdkTable, levels: slow, wave: 334, cash: recovery.prices[0])
        #expect(plan.bracket == 10)
        #expect(plan.buys.map(\.levels) == [1])
        #expect(plan.waitingFor?.name == "Damage")
        // Three brackets a turn: three times the cash goes on the stat before the next has its turn.
        let health = sdkTable.named("Health")!
        var heavy = entry("Health", nil)
        heavy.brackets = 3
        let weighted = UpgradePreset(name: "Push", bracketMinutes: 0.5, buy: [heavy, entry("Damage", nil)])
        let turn = health.affordable(gained: 63, cash: 180_000, limit: 9999)
        let buys = planPurchases(weighted, table: sdkTable, levels: levelsWithARate, wave: 334, cash: health.cost(gained: 63, levels: turn)!).buys
        #expect(buys.map(\.levels) == [turn])
    }

    @Test func aTurnEndsWhenItsEntryIsMet() {
        // Health wants two levels only: its turn is over with them, and Damage has the next.
        let preset = UpgradePreset(name: "Push", bracketMinutes: 0.5, buy: [entry("Health", 1565), entry("Damage", nil)])
        let plan = planPurchases(preset, table: sdkTable, levels: levelsWithARate, wave: 334, cash: 30_000)
        #expect(plan.buys.map(\.name) == ["Health", "Damage"])
        #expect(plan.buys.first?.levels == 2)
    }

    // The bug of the mid-run starts: the plan is made from the levels the tool believes (the
    // export's, or the workshop's), and the card says the stat is further on. Each rung is held to
    // its own aim, and a rung already passed is not bought again.
    @Test func whatTheCardSaysOfTheLevelLimitsEveryRung() {
        let low = PlannedBuy(key: key("Health"), name: "Health", levels: 287, cost: 1, fromLevel: 1563, fromGained: 63, aim: 1850)
        let high = PlannedBuy(key: key("Health"), name: "Health", levels: 100, cost: 1, fromLevel: 1850, fromGained: 350, aim: 1950)
        // The tool's count was right.
        #expect(levelsStillWanted(low, levelNow: 1563) == 287)
        // Bought by hand to 1900 since the export: the first rung is passed, the second wants 50.
        #expect(levelsStillWanted(low, levelNow: 1900) == 0)
        #expect(levelsStillWanted(high, levelNow: 1900) == 50)
        // Past both.
        #expect(levelsStillWanted(low, levelNow: 2404) == 0 && levelsStillWanted(high, levelNow: 2404) == 0)
        // Never more than planned: the cash was planned for those.
        #expect(levelsStillWanted(high, levelNow: 1700) == 100)
    }
}

@Suite struct ReplayTests {
    // Ten waves that earn $1,000 each over 100 seconds, with one free attack level a wave.
    private var run: ReplayRun {
        ReplayRun(tier: 7, cardPreset: "Farm", workshop: [.attack: [805, 99, 79, 130, 79, 118], .defense: [1500, 0], .utility: [149]],
                  eligible: [key("Damage")], labs: [],
                  points: [ReplayPoint(wave: 10, earned: 10_000, seconds: 100, free: [.attack: 10, .defense: 0, .utility: 0])])
    }

    @Test func whatTheExportsSayIsSharedOverTheWavesBetween() {
        let middle = run.at(4)
        #expect(middle.earned == 4000 && middle.seconds == 40 && middle.free[.attack] == 4)
        #expect(run.at(10).earned == 10_000 && run.at(12).earned == 10_000)
        #expect(replayCheckpoints(lastWave: 91) == [10, 25, 50, 91])
        #expect(replayCheckpoints(lastWave: 3229) == [50, 100, 200, 300, 500, 1000, 2000, 3000, 3229].suffix(8))
    }

    @Test func aPresetIsBoughtWithTheRunsCashAndFreeLevels() {
        let health = sdkTable.named("Health")!
        let preset = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 500)])
        let result = replayPreset(preset, run: run, table: sdkTable, checkpoints: [10])
        let end = try! #require(result.checkpoints.last)
        // All the cash went on Health, as far as it goes; the free levels all landed on Damage.
        #expect(end.gained[key("Health")] == health.affordable(gained: 0, cash: 10_000, limit: 500))
        #expect(end.spent == health.cost(gained: 0, levels: end.gained[key("Health")]!)!)
        #expect(end.gained[key("Damage")] == 10 && end.free[key("Damage")] == 10)
        #expect(end.cash == 10_000 - end.spent)
        // A rung within reach is met, and the wave it was met at is said.
        let small = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 5)])
        let met = replayPreset(small, run: run, table: sdkTable, checkpoints: [10])
        #expect(met.checkpoints.last?.gained[key("Health")] == 5)
        #expect(met.finished[key("Health")] == 1)
    }

    @Test func freeLevelsMoveTheRowsCashPays() {
        // Damage is bought and gets the free levels too: its ten free levels are rows cash did not pay for.
        let damage = sdkTable.named("Damage")!
        let preset = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Damage"), name: "Damage", to: nil, fromWave: nil, gain: 2000)])
        let end = try! #require(replayPreset(preset, run: run, table: sdkTable, checkpoints: [10]).checkpoints.last)
        let bought = end.gained[key("Damage")]! - 10
        #expect(bought > 0 && bought < damage.affordable(gained: 0, cash: 10_000, limit: 2000))
        #expect(end.spent <= 10_000)
    }

    // The first wave has an export and a visit both: what is bought there is bought after the export.
    @Test func whatIsBoughtOnAnExportsWaveIsCounted() {
        let preset = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Health"), name: "Health", to: nil, fromWave: nil, gain: 5)])
        let result = replayPreset(preset, run: run, table: sdkTable, checkpoints: [10])
        // Met at wave 1, it is asked for no more: one visit, and not one at each that follows.
        #expect(result.finished[key("Health")] == 1 && result.visits == 1)
        // The one visit stood the game still for its four seconds and some for the levels it bought.
        #expect(result.paused > 4 && abs(visitPause(buys: [20, 15]) - 7.9) < 0.1)
        // At x10 and x100 the same levels are far fewer taps: 1,000 levels at a level a tap were near two minutes.
        #expect(visitPause(buys: [1000]) < 8)
    }

}

@Suite struct SetUpBuyingTests {
    @Test func onlyABattleKnownToBeAtItsStartIsBoughtForFromTheWorkshop() {
        #expect(setUpIsFresh(again: true, wave: nil))
        #expect(setUpIsFresh(again: false, wave: 1))
        #expect(setUpIsFresh(again: false, wave: 0))
        // A wave that could not be read was once taken for wave 1.
        #expect(!setUpIsFresh(again: false, wave: nil))
        #expect(!setUpIsFresh(again: false, wave: 752))
    }

    /// With buying switched off as a battle starts, what was so of the last one is still not of it.
    @Test func aBattleThatIsNotBoughtForIsANewOneAllTheSame() {
        let was = driver.buying
        defer { driver.buying = was }
        driver.buying = false
        let state = UpgradeState(table: sdkTable, presets: [:], asked: "auto", exportPath: nil)
        state.levels.bought(key("Damage"), levels: 40, at: Date())
        (state.lastVisitWave, state.unavailable) = (1000, [key("Health")])
        upgradesAtSetUp(state, again: true, seenWave: nil)
        #expect(state.lastVisitWave == nil && state.unavailable.isEmpty && state.levels.gained(key("Damage")) == 0)
        // One met part way keeps what is known of it.
        state.lastVisitWave = 300
        upgradesAtSetUp(state, again: false, seenWave: 310)
        #expect(state.lastVisitWave == 300)
    }
}

/// Words as the recogniser gave them for a kept picture: text, the middle across and down, width, height.
private func words(_ list: [(String, Double, Double, Double, Double)]) -> [Word] {
    list.map { Word(text: $0.0, box: CGRect(x: $0.1 - $0.3 / 2, y: 1 - $0.2 - $0.4 / 2, width: $0.3, height: $0.4)) }
}

@Suite struct UpgradePanelTests {
    // peek-2026-12-02T11-19-20-716.png: wave 1, the Max multiplier, $450. The multiplier's label and
    // two Max buttons came back with Cyrillic letters.
    private let waveOne = words([
        ("$ 450", 0.073, 0.068, 0.103, 0.026), ("11.00B", 0.121, 0.107, 0.121, 0.025),
        ("ATTACK UPGRADES", 0.298, 0.639, 0.368, 0.022), ("Maх", 0.826, 0.639, 0.058, 0.016),
        ("Damage", 0.195, 0.719, 0.115, 0.017), ("x12", 0.458, 0.690, 0.034, 0.013), ("759.65K", 0.397, 0.704, 0.114, 0.020), ("$ 375", 0.397, 0.740, 0.067, 0.018),
        ("Attack", 0.569, 0.706, 0.093, 0.019), ("Speed", 0.560, 0.730, 0.089, 0.020), ("27.87", 0.781, 0.704, 0.078, 0.019), ("Маx", 0.781, 0.741, 0.056, 0.015),
        ("Critical", 0.188, 0.811, 0.101, 0.018), ("Chance", 0.187, 0.836, 0.100, 0.016), ("91.00%", 0.397, 0.810, 0.105, 0.020), ("Mах", 0.396, 0.847, 0.056, 0.013),
        ("Critical", 0.567, 0.812, 0.110, 0.016), ("Factor", 0.562, 0.835, 0.102, 0.018), ("×11", 0.843, 0.797, 0.034, 0.015), ("x32.96", 0.781, 0.809, 0.099, 0.019), ("$ 355", 0.780, 0.845, 0.067, 0.019),
        ("Range", 0.182, 0.930, 0.090, 0.019), ("69.50m", 0.397, 0.916, 0.105, 0.021), ("ME", 0.386, 0.948, 0.032, 0.009),
        ("Damage /", 0.590, 0.918, 0.137, 0.024), ("Meter", 0.559, 0.940, 0.096, 0.016), ("×8", 0.845, 0.900, 0.026, 0.013), ("x1.0877 / m", 0.780, 0.915, 0.161, 0.019),
    ])

    // 2026-12-05/06: seven buys recorded a price after of $131 to $912 for $131.03K to $912.xxK. The
    // recogniser had split the figure at its point, and the "$" word was read alone.
    @Test func aPriceSplitAtItsPointIsReadWhole() {
        var split = waveOne.filter { $0.text != "$ 375" }
        split += words([("$131", 0.381, 0.740, 0.045, 0.018), (".03K", 0.419, 0.740, 0.040, 0.018)])
        let damage = readUpgradePanel(split).cards.first { $0.name == "Damage" }
        #expect(damage?.price == 131_030)
    }

    // upgrade-card-not-found-2026-12-15T00-31-32-058.png: the Attack tab of an Attack-off run. DISABLED
    // is written over each card's name, and the two were read as one word.
    @Test func aTabThatReadsDisabledHasNoCards() {
        let heading: [(String, Double, Double, Double, Double)] = [("ATTACK UPGRADES", 0.298, 0.639, 0.368, 0.022), ("x1", 0.826, 0.639, 0.030, 0.016)]
        let panel = readUpgradePanel(words(heading + [
            ("BOUNDISABLED™ Rang", 0.27, 0.785, 0.27, 0.03), ("$ 84", 0.397, 0.803, 0.05, 0.015),
            ("SUPSDISABLÈD® Mutt", 0.27, 0.888, 0.27, 0.03), ("$ 4.08K", 0.397, 0.908, 0.07, 0.015),
        ]))
        #expect(panel.disabled && panel.cards.isEmpty && panel.tab == .attack && panel.multiplier == "x1")
        #expect(!readUpgradePanel(waveOne).disabled)
        // One such word is not a tab.
        #expect(!readUpgradePanel(words(heading + [("DISABLED", 0.27, 0.785, 0.27, 0.03)])).disabled)
    }

    @Test func theCardsOfAKeptPictureAreRead() {
        let panel = readUpgradePanel(waveOne)
        #expect(panel.tab == .attack)
        #expect(panel.multiplier == "Max")
        #expect(panel.cash == 450)
        #expect(panel.cards.map(\.name) == ["Damage", "Attack Speed", "Critical Chance", "Critical Factor"])
        let damage = panel.cards[0]
        #expect(damage.column == 0 && damage.value == "759.65K" && damage.price == 375 && damage.count == 12 && !damage.maxed)
        // A tap buys at the price's middle.
        #expect(abs(damage.across - 0.397) < 1e-6 && abs(damage.down - 0.740) < 1e-6)
        // And one on the name opens its info: the middle of its name's lines.
        #expect(abs(damage.nameAcross! - 0.195) < 1e-6 && abs(damage.nameDown! - 0.719) < 1e-6)
        #expect(abs(panel.cards[1].nameAcross! - 0.5645) < 1e-6 && abs(panel.cards[1].nameDown! - 0.718) < 1e-6)
        #expect(panel.cards[1].maxed && panel.cards[1].price == nil && panel.cards[1].value == "27.87")
        #expect(panel.cards[3].price == 355 && panel.cards[3].count == 11 && panel.cards[3].value == "x32.96")
        // The third row's buttons are under the tab bar: not cards to tap.
        #expect(!panel.cards.contains { $0.name == "Range" || $0.name.hasPrefix("Damage /") })
    }

    @Test func eachCardIsItsUpgrade() {
        let panel = readUpgradePanel(waveOne)
        #expect(panel.cards.compactMap { cardUpgrade($0, tab: .attack, table: sdkTable)?.key.index } == [0, 1, 3])
        #expect(cardUpgrade(panel.cards[0], tab: .defense, table: sdkTable) == nil)
    }

    @Test func aNameReadALetterWrongIsStillItsUpgrade() {
        func card(_ name: String) -> UpgradeCard { UpgradeCard(name: name, column: 0, across: 0, down: 0, price: nil, count: nil, maxed: true) }
        #expect(cardUpgrade(card("Kange"), tab: .attack, table: sdkTable)?.name == "Attack Range")
        #expect(cardUpgrade(card("Damage / Meler"), tab: .attack, table: sdkTable)?.name == "Damage / Meter")
        // Not on another tab, not a cut name, not one two upgrades are as near.
        #expect(cardUpgrade(card("Kange"), tab: .defense, table: sdkTable) == nil)
        #expect(cardUpgrade(card("Meter"), tab: .attack, table: sdkTable) == nil)
        #expect(editDistance("range", "kange") == 1 && editDistance("", "abc") == 3 && editDistance("abc", "abc") == 0)
    }

    @Test func noHeadingNoPanel() {
        // The "$" read as a word of its own: the figure is the word to its right, on its line.
        let apart = readUpgradePanel(words([("$", 0.035, 0.066, 0.02, 0.026), ("13.64K", 0.105, 0.066, 0.1, 0.026), ("34.21B", 0.127, 0.105, 0.11, 0.026)]))
        #expect(apart.cash == 13_640)
        let panel = readUpgradePanel(words([("$ 450", 0.073, 0.068, 0.103, 0.026), ("Tier 7 - Wave 12", 0.5, 0.2, 0.3, 0.02)]))
        #expect(panel.tab == nil && panel.cards.isEmpty && panel.cash == 450)
    }

    @Test func theMultiplierChoicesOpenOverTheHeading() {
        // The game at 14:20:57 on 2026-12-02, after a tap on the multiplier: its choices hide the
        // heading. "x5" was not read; the one in use stands at the right.
        let panel = readUpgradePanel(words([
            ("$ 42.21M", 0.102, 0.068, 0.15, 0.026),
            ("Max", 0.302, 0.638, 0.06, 0.016), ("x100", 0.404, 0.638, 0.06, 0.016), ("×10", 0.506, 0.638, 0.05, 0.016), ("x1", 0.718, 0.638, 0.04, 0.016), ("Max", 0.825, 0.638, 0.06, 0.016),
            ("Damage", 0.192, 0.720, 0.11, 0.017), ("×543", 0.452, 0.689, 0.04, 0.013), ("860.67K", 0.397, 0.705, 0.1, 0.02), ("$ 42.17M", 0.396, 0.742, 0.12, 0.018),
        ]))
        #expect(panel.tab == nil)
        #expect(panel.choices?.keys.sorted() == ["Max", "x1", "x10", "x100"])
        #expect(abs((panel.choices?["x1"] ?? 0) - 0.718) < 1e-6)
        #expect(panel.multiplier == "Max")
        #expect(panel.cash == 42.21e6)
        #expect(panel.cards.map(\.name) == ["Damage"])
        #expect(panel.cards.first?.price == 42.17e6 && panel.cards.first?.count == 543)
    }

    @Test func aChoiceStillSlidingInIsNotTapped() {
        // The places of 2026-12-26: read there on the way in, and tapped, each picked the choice at its right.
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.555, "Max": 0.453]) == nil)
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.443], before: [["x100": 0.555]]) == nil)
        #expect(multiplierChoicePlace("x10", read: ["x10": 0.660]) == nil)
        #expect(multiplierChoicePlace("x10", read: ["x10": 0.547], before: [["x10": 0.660]]) == nil)
        // Two looks close together on the way are not a row at rest.
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.548], before: [["x100": 0.555]]) == nil)
        // Arrived, it is tapped where it was read.
        #expect(multiplierChoicePlace("x10", read: ["x10": 0.508], before: [["x10": 0.547]]) == 0.508)
    }

    @Test func aChoiceNotReadIsTappedWhereItRestsOnlyWithTheOthersAtTheirPlaces() {
        #expect(multiplierChoicePlace("x5", read: ["Max": 0.302, "x100": 0.404, "x10": 0.506, "x1": 0.718]) == 0.612)
        #expect(multiplierChoicePlace("x5", read: ["Max": 0.341, "x100": 0.443, "x10": 0.545]) == nil)
        #expect(multiplierChoicePlace("x5", read: [:]) == nil && multiplierChoicePlace("x7", read: ["x7": 0.5]) == nil)
    }

    @Test func onAWindowOfAnotherShapeTheRowIsTappedWhereThreeLooksHaveIt() {
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.450], before: [["x100": 0.452]]) == nil)
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.450], before: [["x100": 0.555], ["x100": 0.452], ["x100": 0.450]]) == 0.450)
        #expect(multiplierChoicePlace("x100", read: ["x100": 0.450], before: [["x100": 0.450], ["Max": 0.350]]) == nil)
    }

    @Test func aCardHalfUnderTheHeadingIsNotTaken() {
        // The utility tab at 14:24 on 2026-12-02, its list scrolled: the top row's names are cut by
        // the heading's bar ("kecovery"), and a name of three lines below.
        let panel = readUpgradePanel(words([
            ("UTILITY UPGRADES", 0.301, 0.639, 0.374, 0.022), ("Max", 0.826, 0.639, 0.057, 0.015),
            ("95.040", 0.396, 0.670, 0.108, 0.015), ("kecovery", 0.201, 0.673, 0.127, 0.016), ("Amount", 0.192, 0.693, 0.110, 0.016), ("$ 39.76M", 0.396, 0.704, 0.112, 0.019),
            ("Маx", 0.547, 0.670, 0.071, 0.015), ("Recovery", 0.585, 0.694, 0.126, 0.017), ("Х6.48", 0.780, 0.669, 0.084, 0.017), ("$ 49.42M", 0.780, 0.705, 0.114, 0.018),
            ("Package", 0.195, 0.777, 0.115, 0.017), ("Chance", 0.187, 0.799, 0.100, 0.016), ("60.00%", 0.397, 0.773, 0.110, 0.020), ("Mаx", 0.396, 0.810, 0.056, 0.013),
            ("Enemy", 0.568, 0.765, 0.092, 0.018), ("Attack Level", 0.606, 0.787, 0.168, 0.016), ("Skip", 0.553, 0.810, 0.060, 0.022),
            ("x33", 0.841, 0.758, 0.034, 0.013), ("4.50%", 0.782, 0.773, 0.093, 0.020), ("$ 48.83M", 0.781, 0.809, 0.116, 0.020),
            ("Enemy", 0.184, 0.871, 0.095, 0.019), ("Health Level", 0.222, 0.892, 0.168, 0.016), ("Skip", 0.168, 0.916, 0.060, 0.020),
            ("x35", 0.458, 0.863, 0.034, 0.013), ("4.35%", 0.397, 0.879, 0.092, 0.019), ("$ 48.22M", 0.395, 0.915, 0.114, 0.019),
        ]))
        #expect(panel.tab == .utility)
        #expect(panel.cards.map(\.name) == ["Package Chance", "Enemy Attack Level Skip", "Enemy Health Level Skip"])
        #expect(panel.cards[1].price == 48.83e6 && panel.cards[1].count == 33)
    }

    @Test func aPriceNearTheTabBarIsNotTaken() {
        let panel = readUpgradePanel(words([
            ("ATTACK UPGRADES", 0.298, 0.639, 0.368, 0.022), ("x1", 0.824, 0.639, 0.030, 0.013),
            ("Damage /", 0.589, 0.918, 0.138, 0.022), ("Meter", 0.559, 0.940, 0.096, 0.016), ("x1.1116 / m", 0.780, 0.915, 0.153, 0.022), ("$ 2.41K", 0.780, 0.948, 0.09, 0.012),
        ]))
        #expect(panel.multiplier == "x1")
        #expect(panel.cards.isEmpty)
    }

    @Test func theMultipliersLabel() {
        let panel = readUpgradePanel(words([("UTILITY UPGRADES", 0.3, 0.639, 0.37, 0.022), ("x 1", 0.826, 0.639, 0.04, 0.016)]))
        #expect(panel.tab == .utility)
        #expect(panel.multiplier == "x1")
    }
}

@Suite struct UpgradeOptionsTests {
    @Test func theUpgradeOptions() throws {
        let run = try parseOptions(["--upgrades", "auto", "--upgrade-taps", "50"])
        #expect(run.upgrades == "auto" && run.upgradeTaps == 50)
        #expect(try parseOptions(["--upgrades-plan"]).upgradesPlan == "auto")
        #expect(try parseOptions(["--upgrades-plan", "Farm", "--upgrade-presets", "p.json"]).upgradesPlan == "Farm")
        #expect(throws: OptionError("--upgrades does not go with --no-stats")) { try parseOptions(["--no-stats", "--upgrades", "auto"]) }
        #expect(throws: OptionError("--upgrade-taps goes with --upgrades")) { try parseOptions(["--no-upgrades", "--upgrade-taps", "5"]) }
        #expect(throws: OptionError("--upgrade-presets goes with --upgrades, --upgrades-plan or --upgrades-replay")) { try parseOptions(["--no-upgrades", "--upgrade-presets", "p.json"]) }
        // A replay names its run folder, and may name the preset; it drives nothing.
        let replay = try parseOptions(["--upgrades-replay", "out/run", "Push", "--upgrade-presets", "p.json"])
        #expect(replay.upgradesReplay == "out/run" && replay.upgradesReplayPreset == "Push" && !replay.stats && replay.upgrades == nil)
        #expect(try parseOptions(["--upgrades-replay", "out/run"]).upgradesReplayPreset == "auto")
        // On by default: by the preset the card preset names, and a run without presets goes on.
        let plain = try parseOptions([])
        #expect(plain.upgrades == "auto" && plain.upgradesByDefault)
        #expect(try !parseOptions(["--upgrades", "auto"]).upgradesByDefault)
    }
}

// It reads through the recogniser in use, which other tests replace: it runs with them, one at a time.
extension SharedStateTests {
/// The cash a health look reads off the battle screen, against kept pictures when
/// TOWER_FIXTURES_ROOT names the runs' folder.
@Suite struct SavedCashTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

    @Test(.enabled(if: root != nil)) func theCashAtTheTopLeftIsRead() {
        guard let root = Self.root else { return }
        // The battle screen with the modal closed, as a health look sees it.
        for (file, cash) in [("2026-12-04T22-27-04/peek-2026-12-04T22-27-28-450.png", 107_970.0), ("2026-12-04T08-21-07/peek-2026-12-04T08-24-38-504.png", 294_920),
                             ("2026-12-04T08-21-07/peek-2026-12-04T08-22-31-054.png", 69_710)] {
            if let image = loadImage("\(root)/\(file)") { #expect(cashOnBattleScreen(image) == cash, "\(file)") }
        }
    }
}
}

@Suite struct InterestReserveTests {
    /// The interest block as in-run-upgrades.ts writes it: Interest / Wave's rates from the SDK's
    /// table (a percent there), the Interest lab's +0.02 a level, and the Max Interest lab's caps.
    private let interest: InterestTable = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../node_modules/@beardedunicorn/thetowersdk/dist/data/workshop/table.json")
        let root = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: [String: [String: Any]]] ?? [:]
        let rows = root["Interest / Wave"] ?? [:]
        let rates = (0...99).compactMap { (rows[String($0)]?["value"] as? NSNumber).map { $0.doubleValue / 100 } }
        return InterestTable(upgrade: "Interest / Wave", rates: rates, labIndex: 24, labStep: 0.02, maxLabIndex: 25,
                             maxByLab: [50, 100, 200, 300, 500, 700, 1000, 1500, 2000, 2500, 3500, 5000, 7500, 10000, 12500, 15000])
    }()
    /// Lab levels by research index, as the export's ResearchLevel has them.
    private func labs(interest: Int, max: Int) -> [Int] {
        var labs = [Int](repeating: 0, count: 30)
        labs[24] = interest
        labs[25] = max
        return labs
    }

    // The live account of 2026-12-05: Interest / Wave 99, the Interest lab at 8, Max Interest at 11.
    // Every wave it played paid $5,000, and "Interest: $5.00K" floated under the cash.
    @Test func theCashThatEarnsTheMostInterest() {
        #expect(interest.rates.count == 100)
        let reserve = interest.reserve(level: 99, labs: labs(interest: 8, max: 11))
        #expect(reserve.maxInterest == 5000)
        #expect(abs(reserve.rate - 0.0594 * 1.16) < 1e-6)
        #expect(abs(reserve.cash - 72_565) < 2)
        #expect(reserve.text == "$72,565 held for max interest ($5,000 at 6.89%/wave)")
    }

    @Test func noRateNeedsNoCashAndLabsNotGivenCountAsNone() {
        #expect(interest.reserve(level: 0, labs: labs(interest: 8, max: 11)).cash == 0)
        // No export's labs yet: the $50 the game starts with, at the table's rate.
        let bare = interest.reserve(level: 99, labs: [])
        #expect(bare.maxInterest == 50)
        #expect(abs(bare.cash - 50 / 0.0594) < 0.01)
        // A level past the table's ends is taken at its ends.
        #expect(interest.reserve(level: 500, labs: labs(interest: 0, max: 40)).maxInterest == 15_000)
    }

    @Test func theTableSaysWhatInterestNeedsOrNothing() throws {
        let row: [String: Any] = ["tab": "utility", "index": 7, "name": "Interest / Wave", "stat": "Interest / Wave", "maxLevel": 99, "prices": [15, 21]]
        let block: [String: Any] = ["upgrade": "Interest / Wave", "rates": [0, 0.5, 0.25], "lab": ["index": 24, "step": 0.5],
                                    "maxLab": ["index": 25, "values": [50, 100]]]
        let table = try parseUpgradeTable(JSONSerialization.data(withJSONObject: ["source": "sdk", "upgrades": [row], "interest": block]))
        #expect(table.interest == InterestTable(upgrade: "Interest / Wave", rates: [0, 0.5, 0.25], labIndex: 24, labStep: 0.5, maxLabIndex: 25, maxByLab: [50, 100]))
        // A table written before the block was added holds no cash for interest.
        let old = try parseUpgradeTable(JSONSerialization.data(withJSONObject: ["source": "sdk", "upgrades": [row]]))
        #expect(old.interest == nil)
    }

    @Test func theExportGivesTheLabsAndTheEnhancements() {
        let read = parseGameExport(["ResearchLevel": [40, 52, 37], "EnhancementUtilityLevel": [0, 3]], path: "", writtenAt: Date())
        #expect(read.researchLevels == [40, 52, 37])
        #expect(read.utilityEnhancements == [0, 3])
    }

    @Test func buyingNeverTakesTheCashUnderTheReserve() {
        var levels = RunLevels(table: sdkTable, workshopFrom: export(), at: Date(timeIntervalSince1970: 1_000_000))
        levels.adopt(export(), table: sdkTable)
        let damage = sdkTable.named("Damage")!
        let preset = UpgradePreset(name: "Farm", buy: [PresetEntry(key: key("Damage"), name: "Damage", to: 848, fromWave: nil)])
        let reserve = interest.reserve(level: 99, labs: labs(interest: 8, max: 11))
        let enough = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: reserve.cash + damage.prices[42], interest: reserve)
        #expect(enough.buys.map(\.levels) == [1])
        #expect(enough.held == reserve.cash)
        let short = planPurchases(preset, table: sdkTable, levels: levels, wave: 334, cash: reserve.cash + damage.prices[42] - 1, interest: reserve)
        #expect(short.buys.isEmpty)
        // The preset's keepCash, when it is more, is what is held: one amount serves both.
        let keep = UpgradePreset(name: "Push", keepCash: 100_000, buy: preset.buy)
        let kept = planPurchases(keep, table: sdkTable, levels: levels, wave: 334, cash: 100_000 + damage.prices[42], interest: reserve)
        #expect(kept.held == 100_000)
        #expect(kept.buys.map(\.levels) == [1])
    }

    // 2026-12-07, wave 130: one level of Enemy Health Level Skip planned, by a level lower than
    // the card's. Its card said $408,160 with $456,520 on hand, and the tap left $48,350 of the
    // $72,565 held.
    @Test func aLevelDearerThanPlannedIsNotTappedOutOfTheHeldCash() {
        // Its 77th to 80th levels of the battle, as the table has them.
        let skip = UpgradeInfo(key: UpgradeKey(tab: .utility, index: 12), name: "Enemy Health Level Skip", stat: "Enemy Health Level Skip", maxLevel: 4,
                               prices: [380_076, 393_957, 408_163, 422_696])
        let gained = skip.prices.firstIndex { shownCash($0) == 408_160 }!
        let planned = skip.cost(gained: gained - 1, levels: 1)!
        #expect(levelsWithinReserve(skip, gained: gained, wanted: 1, cash: 456_520, held: 72_565, allowance: planned) == 0)
        // With the cash for it over the held, and the plan's, it is bought.
        #expect(levelsWithinReserve(skip, gained: gained, wanted: 1, cash: 72_565 + skip.prices[gained], held: 72_565, allowance: skip.prices[gained]) == 1)
        #expect(levelsWithinReserve(skip, gained: gained, wanted: 1, cash: 72_565 + skip.prices[gained] - 1, held: 72_565, allowance: skip.prices[gained]) == 0)
    }

    // 2026-12-08, the T7 farm: 221 of 1,716 buys were of one level planned by a count the card
    // was ahead of (free levels since), and bought nothing with the cash to pay for it: wave 1937,
    // Damage at $2.47M against the $2.46M planned, with $5.00M on hand and $72,565 held.
    @Test func aBuyWhoseCardIsAheadIsPricedAtTheCardsLevel() {
        let damage = UpgradeInfo(key: UpgradeKey(tab: .attack, index: 0), name: "Damage", stat: "Damage", maxLevel: 6000,
                                 prices: [2_450_000, 2_460_000, 2_470_000, 2_480_000, 2_490_000])
        let held = 72_565.0
        let buy = PlannedBuy(key: damage.key, name: "Damage", levels: 1, cost: damage.prices[1], fromLevel: 3329, fromGained: 1, aim: 3346)
        // The card is two levels ahead of the plan: its level is paid for at its own price.
        let ahead = allowanceAtCard(buy, damage, gained: 2, wanted: 1, cashRead: true)
        #expect(ahead == damage.prices[2])
        #expect(levelsWithinReserve(damage, gained: 2, wanted: 1, cash: 5_000_000, held: held, allowance: buy.cost) == 0)
        #expect(levelsWithinReserve(damage, gained: 2, wanted: 1, cash: 5_000_000, held: held, allowance: ahead) == 1)
        // Never out of the held cash: the cash on hand still decides.
        #expect(levelsWithinReserve(damage, gained: 2, wanted: 1, cash: held + damage.prices[2] - 1, held: held, allowance: ahead) == 0)
        // No more levels than the plan gave it, at the card's prices.
        let two = PlannedBuy(key: damage.key, name: "Damage", levels: 2, cost: damage.prices[0] + damage.prices[1], fromLevel: 3328, fromGained: 0, aim: 3346)
        let twoAhead = allowanceAtCard(two, damage, gained: 2, wanted: 2, cashRead: true)
        #expect(twoAhead == damage.prices[2] + damage.prices[3])
        #expect(levelsWithinReserve(damage, gained: 2, wanted: 2, cash: 1e9, held: held, allowance: twoAhead) == 2)
        // The cash unread: the plan's cost is the only guard on what is held, and it stands.
        #expect(allowanceAtCard(buy, damage, gained: 2, wanted: 1, cashRead: false) == buy.cost)
        // The card where the plan had it, or with fewer levels still wanted: the plan's cost.
        #expect(allowanceAtCard(buy, damage, gained: 1, wanted: 1, cashRead: true) == buy.cost)
        #expect(allowanceAtCard(two, damage, gained: 1, wanted: 1, cashRead: true) == two.cost)
        // Past the table: the plan's cost.
        #expect(allowanceAtCard(buy, damage, gained: 5, wanted: 1, cashRead: true) == buy.cost)
    }

    @Test func aBuyThatLeavesTheCashUnderTheHeldIsAnOverspend() {
        // 2026-12-07, wave 130: $456,520 before, $48,350 after, $72,565 held.
        #expect(overspend(cashBefore: 456_520, cashAfter: 48_350, held: 72_565) == 24_215)
        // Left at or over the held: none.
        #expect(overspend(cashBefore: 456_520, cashAfter: 72_565, held: 72_565) == nil)
        // Under the held already, and nothing spent: the buy did not do it.
        #expect(overspend(cashBefore: 50_000, cashAfter: 50_000, held: 72_565) == nil)
        // Not read, or nothing held: nothing to say.
        #expect(overspend(cashBefore: nil, cashAfter: 48_350, held: 72_565) == nil)
        #expect(overspend(cashBefore: 456_520, cashAfter: nil, held: 72_565) == nil)
        #expect(overspend(cashBefore: 100, cashAfter: 50, held: 0) == nil)
    }

    @Test func aBurstIsCutToWhatLeavesTheHeldCash() {
        let damage = sdkTable.named("Damage")!
        let held = 72_565.0
        // Cash for five levels over the held, and ten wanted: five, and what they cost leaves the held.
        let cash = held + damage.cost(gained: 42, levels: 5)! + 1
        let fit = levelsWithinReserve(damage, gained: 42, wanted: 10, cash: cash, held: held, allowance: .infinity)
        #expect(fit == 5)
        #expect(cash - damage.cost(gained: 42, levels: fit)! >= held)
        // The plan's cash for the buy is the most it spends, whatever is on hand.
        #expect(levelsWithinReserve(damage, gained: 42, wanted: 10, cash: 1e12, held: held, allowance: damage.cost(gained: 42, levels: 3)!) == 3)
        // The plan's own count fits its own cost, the levels as planned.
        #expect(levelsWithinReserve(damage, gained: 42, wanted: 10, cash: 1e12, held: held, allowance: damage.cost(gained: 42, levels: 10)!) == 10)
        // The cash not read: the plan's cash alone decides.
        #expect(levelsWithinReserve(damage, gained: 42, wanted: 10, cash: nil, held: held, allowance: damage.cost(gained: 42, levels: 4)!) == 4)
        // Under the held already (a cash misread at the plan, or levels the count missed): nothing.
        #expect(levelsWithinReserve(damage, gained: 42, wanted: 10, cash: held - 1, held: held, allowance: .infinity) == 0)
        #expect(levelsWithinReserve(damage, gained: 42, wanted: 0, cash: 1e12, held: held, allowance: .infinity) == 0)
    }
}

extension SharedStateTests {
@Suite struct PresetsReadAgainTests {
    // The Mac app saves the presets during a capture. Read once at the start, they were bought by to its end, while
    // their perks were read from the file before each battle.
    @Test func thePresetsFileSavedDuringARunIsReadAgainAsABattleBegins() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{ "Farm": { "buy": [] } }"#.utf8).write(to: file)
        // (Choosing a preset tells the apps: what they were told is put back.)
        let factsWas = remoteFacts.withLock { $0 }
        defer { remoteFacts.withLock { $0 = factsWas } }
        let state = UpgradeState(table: sdkTable, presets: try loadPresets(file.path, table: sdkTable), asked: "Farm", exportPath: nil)
        state.presetsFile = (file.path, modifiedAt(file.path))
        // Not written since: nothing is read.
        #expect(!state.readPresetsAgain() && state.presets.keys.sorted() == ["Farm"])
        try Data(#"{ "Farm": { "buy": [{ "stat": "Damage", "to": "max" }] }, "Push": { "buy": [] } }"#.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path)
        state.newBattle()
        #expect(state.presets.keys.sorted() == ["Farm", "Push"] && state.presets["Farm"]?.buy.count == 1)
        #expect(state.preset?.buy.count == 1)
        // A file the tool cannot take leaves them as they were.
        try Data("{ not json".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: file.path)
        #expect(!state.readPresetsAgain() && state.presets.keys.sorted() == ["Farm", "Push"])
        // Presets given outright (no file) are never read again.
        let given = UpgradeState(table: sdkTable, presets: [:], asked: "auto", exportPath: nil)
        #expect(!given.readPresetsAgain())
    }
}
}
