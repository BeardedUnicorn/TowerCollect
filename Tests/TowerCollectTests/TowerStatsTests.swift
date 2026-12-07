// The tower's stats as the upgrade cards show them, and its damage and regeneration on the panel
// beside the tile.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words as the recogniser gave them: text, the middle across and down, width, height.
private func words(_ list: [(String, Double, Double, Double, Double)]) -> [Word] {
    list.map { Word(text: $0.0, box: CGRect(x: $0.1 - $0.3 / 2, y: 1 - $0.2 - $0.4 / 2, width: $0.3, height: $0.4)) }
}

@Suite struct CardValueTests {
    @Test func everyFormACardWritesIsRead() {
        #expect(cardValue("759.65K") == CardValue(number: 759_650, unit: ""))
        #expect(cardValue("83.03M") == CardValue(number: 83_030_000, unit: ""))
        #expect(cardValue("27.87") == CardValue(number: 27.87, unit: ""))
        #expect(cardValue("91.00%") == CardValue(number: 91, unit: "%"))
        #expect(cardValue("101%") == CardValue(number: 101, unit: "%"))
        #expect(cardValue("x32.96") == CardValue(number: 32.96, unit: "x"))
        #expect(cardValue("×37.60") == CardValue(number: 37.60, unit: "x"))
        // A Cyrillic Х comes back as a capital X.
        #expect(cardValue("Х6.48") == CardValue(number: 6.48, unit: "x"))
        // Metres and seconds are not suffixes: "m" is not a million, "s" not 1e21.
        #expect(cardValue("69.50m") == CardValue(number: 69.5, unit: "m"))
        #expect(cardValue("3.49K/sec") == CardValue(number: 3_490, unit: "/sec"))
        #expect(cardValue("x1.0877 / m") == CardValue(number: 1.0877, unit: "x/m"))
        #expect(cardValue("x1.1215/m") == CardValue(number: 1.1215, unit: "x/m"))
    }

    @Test func whatIsNoValueIsNot() {
        #expect(cardValue("Max") == nil)
        #expect(cardValue("") == nil)
        #expect(cardValue("$95.38K") == nil)
        #expect(cardValue("6.04k") == nil)
    }

    // The recogniser's lookalikes in the runs of 2026-12-05 and -06.
    @Test func aLookalikeIsPutRight() {
        #expect(cardValue("78.11฿") == CardValue(number: 78.11 * 1e9, unit: ""))
        #expect(cardValue("4.0ZT") == CardValue(number: 4.02 * 1e12, unit: ""))
        #expect(cardValue("4З.86K/sec") == CardValue(number: 43_860, unit: "/sec"))
        #expect(cardValue("xб.16") == CardValue(number: 6.16, unit: "x"))
        #expect(cardValue("x5,47") == CardValue(number: 5.47, unit: "x"))
        // A lone O is a zero ("Damage absorbed this round" at the battle's start); after a figure, the suffix.
        #expect(cardValue("O") == CardValue(number: 0, unit: ""))
        #expect(cardValue("1.10O") == CardValue(number: 1.10 * 1e27, unit: ""))
        #expect(cardValue("5.55 sec") == CardValue(number: 5.55, unit: "s"))
        #expect(mendCardFigure("78.11฿") == "78.11B")
    }

    // A figure split at its point is not mended: "69 50m" is not 6950 m.
    @Test func aFigureSplitAtItsPointIsNoValue() {
        #expect(cardValue("69 50m") == nil)
        #expect(cardValue("69. .50m") == nil)
        #expect(cardValue("999. .99M") == nil)
    }
}

@Suite struct CardValueOnThePanelTests {
    private func panel(_ value: [(String, Double, Double, Double, Double)]) -> UpgradePanelView {
        readUpgradePanel(words([("ATTACK UPGRADES", 0.298, 0.639, 0.368, 0.022), ("Maх", 0.826, 0.639, 0.058, 0.016),
                                ("Damage /", 0.590, 0.718, 0.137, 0.024), ("Meter", 0.559, 0.740, 0.096, 0.016), ("$ 355", 0.780, 0.745, 0.067, 0.019)] + value))
    }

    @Test func aValueReadAsTwoWordsIsJoined() {
        let card = panel([("x1.0877", 0.760, 0.704, 0.09, 0.019), ("/ m", 0.83, 0.704, 0.05, 0.019)]).cards.first
        #expect(card?.value == "x1.0877 / m")
    }

    @Test func theCountOverTheButtonIsNotTheValue() {
        // On the Max multiplier "x8" stands over the button. With the value word lost, the card has
        // no value: not "x8".
        let card = panel([("x8", 0.845, 0.700, 0.026, 0.013)]).cards.first
        #expect(card?.value == nil)
        #expect(card?.count == 8)
    }
}

@Suite struct TowerStatsLogTests {
    private func stat(_ name: String, _ raw: String, level: Int? = nil) -> TowerStat {
        TowerStat(stat: name, tab: .attack, raw: raw, value: cardValue(raw), maxed: false, level: level, wave: 10, at: "t")
    }

    @Test func aStatIsWrittenWhenItIsNewOrChanged() {
        var log = TowerStatsLog()
        log.take(stat("Damage", "7.63M"))
        log.take(stat("Attack Speed", "27.87"))
        #expect(Set(log.drain().keys) == ["Damage", "Attack Speed"])
        log.take(stat("Damage", "7.63M"))
        #expect(log.drain().isEmpty)
        log.take(stat("Damage", "7.70M"))
        log.take(stat("Attack Speed", "27.87", level: 3))
        #expect(Set(log.drain().keys) == ["Damage", "Attack Speed"])
    }

    @Test func aPassWritesEveryCardItReadsChangedOrNot() {
        var log = TowerStatsLog()
        log.take(stat("Damage", "7.63M"))
        _ = log.drain()
        log.passing = true
        log.take(stat("Damage", "7.63M"))
        #expect(Set(log.drain().keys) == ["Damage"])
    }

    @Test func whatIsRecordedOfAStat() {
        let fields = stat("Range", "69.50m", level: 40).fields
        #expect(fields["value"] as? String == "69.50m")
        #expect(fields["number"] as? Double == 69.5)
        #expect(fields["unit"] as? String == "m")
        #expect(fields["level"] as? Int == 40)
        #expect(fields["tab"] as? String == "attack")
        #expect(fields["levelBy"] == nil && fields["counted"] == nil)
        var priced = stat("Range", "69.50m", level: 40)
        priced.levelBy = "price"
        priced.counted = 38
        #expect(priced.fields["levelBy"] as? String == "price" && priced.fields["counted"] as? Int == 38)
    }

    // 2026-12-05 23:51: Damage's 6.44M written at L1799 and again at L1808, the value the same,
    // when only the tool's count had moved.
    @Test func aLookThatGivesNoLevelKeepsTheOneKnownWithTheValue() {
        var log = TowerStatsLog()
        log.take(stat("Damage", "6.44M", level: 1808))
        _ = log.drain()
        log.take(stat("Damage", "6.44M"))
        #expect(log.drain().isEmpty)
        #expect(log.latest["Damage"]?.level == 1808)
        var counted = stat("Damage", "6.44M", level: 1808)
        counted.counted = 1799
        log.take(counted)
        #expect(log.drain().isEmpty)
        // A level the screen gives that is another is a change.
        log.take(stat("Damage", "6.44M", level: 1809))
        #expect(Set(log.drain().keys) == ["Damage"])
    }
}

@Suite struct TowerStripTests {
    @Test func theDamageAndRegenerationBesideTheTileAreRead() {
        let strip = towerStripIn(words([("7.63M", 0.205, 0.548, 0.07, 0.02), ("920/s", 0.32, 0.548, 0.07, 0.02), ("x194.25", 0.45, 0.548, 0.08, 0.02)]))
        #expect(strip.damage?.text == "7.63M" && strip.damage?.value == 7_630_000)
        #expect(strip.regen?.text == "920/s" && strip.regen?.value == 920)
    }

    @Test func theIconsReadIntoTheFiguresAreLeftOut() {
        // As the recogniser gave them on Tests/Fixtures/upgrade-panel-greyed-health.png.
        let strip = towerStripIn(words([("132.46M'", 0.205, 0.549, 0.08, 0.02), ("3.49K/s C", 0.343, 0.549, 0.09, 0.02)]))
        #expect(strip.damage?.text == "132.46M")
        #expect(strip.regen?.text == "3.49K/s" && strip.regen?.value == 3_490)
    }

    @Test func aThirdDecimalIsTheSuffixAndAFigureTheStripDoesNotWriteIsNotTaken() {
        // "1.168" for 1.16B (wave 2232 of 2026-12-06) and "3.088" for 3.08B.
        #expect(towerStripIn(words([("1.168", 0.205, 0.548, 0.07, 0.02)])).damage?.text == "1.16B")
        #expect(towerStripIn(words([("3.088", 0.205, 0.548, 0.07, 0.02)])).damage?.value == 3_080_000_000)
        #expect(towerStripIn(words([("1.21฿", 0.205, 0.548, 0.07, 0.02)])).damage?.text == "1.21B")
        // A suffix with no decimals, or four digits, is no figure of the strip's.
        #expect(towerStripIn(words([("12B", 0.205, 0.548, 0.07, 0.02), ("1168/s", 0.32, 0.548, 0.07, 0.02)])).damage == nil)
        #expect(towerStripIn(words([("12B", 0.205, 0.548, 0.07, 0.02), ("1168/s", 0.32, 0.548, 0.07, 0.02)])).regen == nil)
        #expect(towerStripIn(words([("0.21/s", 0.32, 0.548, 0.07, 0.02)])).regen?.value == 0.21)
    }

    @Test func aLookalikeOfTheLastFigureWaitsToBeReadAgain() {
        var track = StripTrack()
        /// Whether each reading counted, in turn.
        func taken(_ readings: [(String, Double)], by track: inout StripTrack) -> [Bool] { readings.map { track.take(($0.0, $0.1)) } }
        // "719/s" between two waves of "119/s" (2026-12-06): one digit, its lookalike. A level
        // bought moves the figure a little, and that counts at once.
        #expect(taken([("119/s", 119), ("719/s", 719)], by: &track) == [true, false])
        #expect(track.holding)
        #expect(taken([("119/s", 119), ("121/s", 121)], by: &track) == [true, true])
        #expect(!track.holding && track.accepted?.text == "121/s")
        // Far off (a "1" for 2.66B, or a new battle): on the second reading the same.
        var damage = StripTrack()
        #expect(taken([("2.66B", 2.66e9), ("1", 1), ("2.66B", 2.66e9), ("7.63M", 7.63e6), ("7.63M", 7.63e6)], by: &damage) == [true, false, true, false, true])
        #expect(damage.accepted?.text == "7.63M")
    }

    @Test func theLogKeepsAWaitingFigureOutOfTheWave() {
        let log = StripLog()
        #expect(!log.note(trip: 1, damage: ("1.16B", 1.16e9), regen: ("119/s", 119), at: "a"))
        #expect(log.note(trip: 2, damage: ("1.16B", 1.16e9), regen: ("719/s", 719), at: "b"))
        #expect(!log.note(trip: 2, damage: nil, regen: ("119/s", 119), at: "c"))
        let wave = log.take(2)
        #expect(wave?["regen"] as? String == "119/s" && wave?["damage"] as? String == "1.16B")
    }

    @Test func figuresElsewhereAreNot() {
        // The enemy's attack and health on the tile, and the health bar.
        let strip = towerStripIn(words([("73.06M", 0.78, 0.548, 0.08, 0.02), ("126.08B / 11.54B", 0.30, 0.582, 0.2, 0.02)]))
        #expect(strip.damage == nil && strip.regen == nil)
    }
}

/// The kept pictures, through the recogniser in use (which other tests replace).
extension SharedStateTests {
@Suite struct SavedTowerStatsTests {
    private func kept(_ name: String) throws -> CGImage {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
        return try #require(loadImage(path))
    }

    // The attack tab paused at Tier 7 wave 1161, on the run of 2026-12-05 06:47
    // (Tests/Fixtures/upgrade-panel-attack.png), read as a visit reads the panel.
    @Test func theAttackTabsValuesAreReadAsAVisitReadsThem() throws {
        let image = try kept("upgrade-panel-attack.png")
        let panel = readUpgradePanel(recogniseParts(image, [upgradePanelRegion]) + recogniseParts(image, [hudRegion]))
        #expect(panel.tab == .attack)
        let values = Dictionary(panel.cards.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        #expect(values["Attack Speed"] == "27.87")
        #expect(values["Critical Chance"] == "91.00%")
        #expect(values["Critical Factor"] == "x37.60")
        #expect(values["Attack Speed"].flatMap(cardValue) == CardValue(number: 27.87, unit: ""))
    }

    @Test func theBattlePanelsDamageAndRegenerationAreRead() throws {
        let strip = towerStripIn(recogniseParts(try kept("upgrade-panel-greyed-health.png"), [towerStripRegion]))
        #expect(strip.damage?.text == "132.46M")
        #expect(strip.regen?.text == "3.49K/s")
    }
}
}
