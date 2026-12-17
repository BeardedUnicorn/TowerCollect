// An upgrade's info pop-up: told among the screens, read (its name, its levels, its OTHER DETAILS),
// closed by a tap outside it, and its level taken as the stat's. None of it needs the game; the
// kept pictures are with the tests.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words given by their text and where their middle is (across, and down from the top), each as
/// wide as its letters.
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { text, across, down in
        let width = 0.018 * Double(text.count)
        return Word(text: text, box: CGRect(x: across - width / 2, y: 1 - down - 0.01, width: width, height: 0.02))
    }
}
private func look(_ given: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1), image: context.makeImage()!, words: words(given))
}

// Health's, opened by a tap on its card's name with the game paused at wave 250 of a tournament
// (Tests/Fixtures/upgrade-info-health.png), as the recogniser read it. The defense cards show
// through the dim around it.
private let healthInfo = [
    ("$ 2.72M", 0.091, 0.068), ("2205", 0.103, 0.145), ("241 / 250", 0.508, 0.065), ("Game Paused", 0.403, 0.160),
    ("Health", 0.501, 0.237), ("Maximum Tower Health.", 0.502, 0.352), ("Current Level", 0.437, 0.475), ("Max Level", 0.416, 0.510),
    ("2009", 0.624, 0.475), ("6000", 0.624, 0.510), ("·/ 3.94", 0.175, 0.549), ("OTHER DETAILS", 0.500, 0.594), ("DEFEI", 0.170, 0.638),
    ("Bonus from Death Wave", 0.418, 0.653), ("×1.96", 0.705, 0.653), ("Health", 0.184, 0.718), ("neattn", 0.569, 0.709), ("Regen", 0.564, 0.730),
    ("$ 48.12K", 0.397, 0.741), ("X1", 0.824, 0.640), ("Vsec", 0.816, 0.704), ("$ 855", 0.781, 0.741), ("Defense %", 0.212, 0.823),
    ("68.10%", 0.398, 0.809), ("Mах", 0.396, 0.847), ("Defense", 0.578, 0.812), ("Absolute", 0.585, 0.834), ("209", 0.781, 0.809), ("$ 573", 0.781, 0.845),
]

// Critical Chance's, found open over the speed control at wave 30 of a tournament
// (Tests/Fixtures/upgrade-info-critical-chance.png): no OTHER DETAILS, and the free upgrades'
// green names cut off at its right edge.
private let criticalChanceInfo = [
    ("$ 265.75K", 0.108, 0.068), ("21 / 40", 0.506, 0.065), ("Boss Stats", 0.508, 0.100), ("Critical Chance", 0.501, 0.237),
    ("Chance for a Projectile to", 0.501, 0.341), ("deal Crit Damage.", 0.502, 0.365), ("CLAI", 0.191, 0.432), ("evel Skip", 0.841, 0.244),
    ("amage", 0.818, 0.329), ("Mult", 0.805, 0.386), ("nance", 0.814, 0.408), ("Range", 0.819, 0.428), ("Current Level", 0.437, 0.475),
    ("Max Level", 0.416, 0.510), ("79", 0.641, 0.474), ("79", 0.641, 0.509), ("2.23B / 1.03B", 0.300, 0.583), ("ATTACK UPGRADES", 0.297, 0.639),
    ("3.72M", 0.396, 0.700), ("Damage", 0.195, 0.715), ("$20", 0.397, 0.736), ("Wave 30", 0.592, 0.568), ("Attack", 0.569, 0.703), ("Speed", 0.565, 0.726),
]

// Damage's, at wave 550 (Tests/Fixtures/upgrade-info-damage.png): two rows of OTHER DETAILS, each
// label on two lines and its figure level with their middle.
private let damageInfo = [
    ("46.31", 0.195, 0.550), ("ATTAС", 0.170, 0.638), ("Damas", 0.182, 0.716), ("Damage", 0.501, 0.238), ("Damage each Projectile deals", 0.501, 0.342),
    ("to enemies.", 0.501, 0.365), ("Current Level", 0.437, 0.475), ("Max Level", 0.416, 0.510), ("1750", 0.628, 0.475), ("6000", 0.624, 0.510),
    ("1.3ZB", 0.795, 0.549), ("54T", 0.803, 0.571), ("OTHER DETAILS", 0.500, 0.594), ("Damage absorbed this", 0.405, 0.643),
    ("round (Berserker Card)", 0.409, 0.665), ("Bonus damage for", 0.380, 0.714), ("Berserker card (Maxed)", 0.414, 0.736),
    ("14.49B", 0.696, 0.653), ("87", 0.802, 0.700), ("×8.00", 0.701, 0.724),
]

private let table = UpgradeTable(upgrades: [
    UpgradeInfo(key: UpgradeKey(tab: .attack, index: 0), name: "Damage", stat: "Damage", maxLevel: 6000, prices: [10, 20, 30]),
    UpgradeInfo(key: UpgradeKey(tab: .attack, index: 2), name: "Critical Chance", stat: "Critical Chance", maxLevel: 79, prices: [10, 20, 30]),
    UpgradeInfo(key: UpgradeKey(tab: .defense, index: 0), name: "Health", stat: "Health", maxLevel: 6000, prices: [10, 20, 30]),
    UpgradeInfo(key: UpgradeKey(tab: .defense, index: 1), name: "Health Regen", stat: "Health Regen", maxLevel: 6000, prices: [10, 20, 30]),
])

@Suite struct UpgradeInfoTests {
    @Test func theInfoPopUpIsKnownAndClosedOutsideIt() {
        let seen = look(healthInfo)
        #expect(seen.screen == .battle(modal: .none, popUp: upgradeInfoPopUp))
        // A tap above its top left, on the battlefield: 0.296 across, 0.175 down.
        let close = try! #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 600 * 0.296)) < 0.001)
        #expect(abs(close.y - (50 + 900 * 0.175)) < 0.001)
        // Under it the speed control is not read, and its words are not the tile.
        #expect(seen.tile == nil)
        #expect(look(criticalChanceInfo).screen == .battle(modal: .none, popUp: upgradeInfoPopUp))
    }

    @Test func itsNameLevelsAndOtherDetailsAreRead() throws {
        let read = try #require(UpgradeInfoRead(words(healthInfo)))
        #expect(read.title == "Health" && read.description == "Maximum Tower Health.")
        #expect(read.level == 2009 && read.maxLevel == 6000)
        // One row: the cards behind it are no rows of it.
        #expect(read.details == [UpgradeInfoRead.Detail(label: "Bonus from Death Wave", value: "x1.96")])
        #expect(read.text == "level 2009 of 6000 (Bonus from Death Wave x1.96)")
        let fields = read.fields
        #expect(fields["level"] as? Int == 2009 && fields["maxLevel"] as? Int == 6000 && fields["name"] as? String == "Health")
        #expect((fields["details"] as? [[String: String]]) == [["label": "Bonus from Death Wave", "value": "x1.96"]])
    }

    // 2026-12-06: "Bonus from Death Wave" written as "x5,47", "xб.16" and "xб.70".
    @Test func aFigureWithALookalikeIsPutRightAndOneStillNoFigureIsSetApart() throws {
        func detail(_ figure: String) throws -> UpgradeInfoRead {
            try #require(UpgradeInfoRead(words(healthInfo.map { $0.0 == "×1.96" ? (figure, $0.1, $0.2) : $0 })))
        }
        #expect(try detail("x5,47").details == [UpgradeInfoRead.Detail(label: "Bonus from Death Wave", value: "x5.47")])
        #expect(try detail("xб.16").details == [UpgradeInfoRead.Detail(label: "Bonus from Death Wave", value: "x6.16")])
        let split = try detail("x5. .47")
        #expect(split.details.isEmpty && split.misread == [UpgradeInfoRead.Detail(label: "Bonus from Death Wave", value: "x5. .47")])
        #expect((split.fields["detailsMisread"] as? [[String: String]]) == [["label": "Bonus from Death Wave", "value": "x5. .47"]])
    }

    @Test func rowsOfTwoLinesAreEachOneRow() throws {
        let read = try #require(UpgradeInfoRead(words(damageInfo)))
        #expect(read.title == "Damage" && read.level == 1750 && read.maxLevel == 6000)
        #expect(read.details == [UpgradeInfoRead.Detail(label: "Damage absorbed this round (Berserker Card)", value: "14.49B"),
                                 UpgradeInfoRead.Detail(label: "Bonus damage for Berserker card (Maxed)", value: "x8.00")])
    }

    @Test func oneWithNoOtherDetailsHasNone() throws {
        let read = try #require(UpgradeInfoRead(words(criticalChanceInfo)))
        #expect(read.title == "Critical Chance" && read.description == "Chance for a Projectile to deal Crit Damage.")
        #expect(read.level == 79 && read.maxLevel == 79 && read.details.isEmpty)
        #expect(read.text == "level 79 of 79")
        // Not the pop-up: no Current Level.
        #expect(UpgradeInfoRead(words([("Health", 0.5, 0.237), ("Max Level", 0.416, 0.51), ("6000", 0.624, 0.51)])) == nil)
    }

    @Test func itsNameIsTheUpgradeTheTableHas() {
        #expect(upgradeNamed("Health", in: table)?.key == UpgradeKey(tab: .defense, index: 0))
        #expect(upgradeNamed("Critical Chance", in: table)?.key == UpgradeKey(tab: .attack, index: 2))
        #expect(upgradeNamed("Critlcal Chance", in: table)?.key == UpgradeKey(tab: .attack, index: 2))
        #expect(upgradeNamed("Health Regen", in: table)?.key == UpgradeKey(tab: .defense, index: 1))
        #expect(upgradeNamed("Orbs", in: table) == nil)
    }

    @Test func theLevelItSaysIsTheStatsWhateverWasCounted() {
        let key = UpgradeKey(tab: .defense, index: 0)
        var levels = RunLevels(table: table, workshopFrom: nil, at: Date(timeIntervalSince1970: 0))
        levels.bought(key, levels: 40, at: Date(timeIntervalSince1970: 10))
        #expect(levels.level(key) == 40)
        // Above the count (free levels since)...
        levels.shown(key, level: 2009)
        #expect(levels.level(key) == 2009 && levels.gained(key) == 2009)
        // ...and below it.
        levels.shown(key, level: 1990)
        #expect(levels.level(key) == 1990)
        // Bought on from there, the count goes on from it.
        levels.bought(key, levels: 5, at: Date(timeIntervalSince1970: 20))
        #expect(levels.level(key) == 1995)
        // A level the stat cannot have is a misread, and the count stands.
        let taken = levels.shown(key, level: 99_999, maxLevel: 6000)
        #expect(!taken)
        #expect(levels.level(key) == 1995)
    }

    @Test func aLevelThatWasRefusedIsNotBoughtBy() throws {
        let key = UpgradeKey(tab: .defense, index: 0), health = try #require(table.upgrades.first { $0.key == key })
        var levels = RunLevels(table: table, workshopFrom: nil, at: Date(timeIntervalSince1970: 0))
        levels.shown(key, level: 1563)
        var read = try #require(UpgradeInfoRead(words(healthInfo)))
        read.level = 99_999
        let refused = !levels.shown(key, level: 99_999, maxLevel: 6000)
        #expect(refused)
        // The price is left to say it.
        #expect(levelTaken(read, health, levels: levels).level == nil)
        // One that was taken stands, and so does any where no levels are kept.
        read.level = 1570
        let taken = levels.shown(key, level: 1570, maxLevel: 6000)
        #expect(taken && levelTaken(read, health, levels: levels).level == 1570)
        #expect(levelTaken(read, health, levels: nil).level == 1570)
    }


    @Test func theDashboardSaysTheLevelAndTheDetails() {
        #expect(gameEvent("upgradeInfo", ["stat": "Health", "level": 2009, "maxLevel": 6000, "wave": 250,
                                         "details": [["label": "Bonus from Death Wave", "value": "x1.96"]]])?.text
                == "ⓘ Health: level 2009 of 6000 (Bonus from Death Wave x1.96)")
        #expect(gameEvent("upgradeInfo", ["name": "Critical Chance", "level": 79, "maxLevel": 79])?.text == "ⓘ Critical Chance: level 79 of 79")
    }
}

/// The kept pictures, through the recogniser in use (which other tests replace).
extension SharedStateTests {
@Suite struct SavedUpgradeInfoTests {
    private func kept(_ name: String) throws -> Look {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
        let image = try #require(loadImage(path))
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
    }

    // The Health card greyed out by the last tap of a buy ($381.93K on hand, $561.43K the next
    // level), on the run of 2026-12-05 06:47 (Tests/Fixtures/upgrade-panel-greyed-health.png).
    // A visit's read of the panel's part of the window dropped it (three cards, not four); the
    // whole window's read has it, price and all, and that is what the visit falls back to.
    @Test func aGreyedOutCardIsReadFromTheWholeWindow() throws {
        let seen = try kept("upgrade-panel-greyed-health.png")
        let panel = seen.upgradePanel
        #expect(panel.tab == .defense)
        #expect(panel.cash == 381_930)
        let health = try #require(panel.cards.first { $0.name == "Health" })
        #expect(health.price == 561_430)
        #expect(!health.maxed)
    }

    @Test func theKeptHealthInfoIsRead() throws {
        let seen = try kept("upgrade-info-health.png")
        #expect(seen.screen == .battle(modal: .none, popUp: upgradeInfoPopUp))
        let read = try #require(UpgradeInfoRead(seen.words))
        #expect(read.title == "Health" && read.level == 2009 && read.maxLevel == 6000)
        #expect(read.details == [UpgradeInfoRead.Detail(label: "Bonus from Death Wave", value: "x1.96")])
    }

    @Test func theKeptDamageInfoIsRead() throws {
        let read = try #require(UpgradeInfoRead(try kept("upgrade-info-damage.png").words))
        #expect(read.title == "Damage" && read.level == 1750 && read.maxLevel == 6000)
        #expect(read.details == [UpgradeInfoRead.Detail(label: "Damage absorbed this round (Berserker Card)", value: "14.49B"),
                                 UpgradeInfoRead.Detail(label: "Bonus damage for Berserker card (Maxed)", value: "x8.00")])
    }

    @Test func theKeptCriticalChanceInfoIsRead() throws {
        let seen = try kept("upgrade-info-critical-chance.png")
        #expect(seen.screen == .battle(modal: .none, popUp: upgradeInfoPopUp))
        // The speed control is under it: not read as the speed.
        #expect(seen.speed == nil)
        let read = try #require(UpgradeInfoRead(seen.words))
        #expect(read.title == "Critical Chance" && read.level == 79 && read.maxLevel == 79 && read.details.isEmpty)
    }
}
}

@Suite struct ScheduledInfoTests {
    @Test func healthIsReadOnceABattleAndThenEveryFiftyWaves() {
        #expect(healthInfoEveryWaves == 50)
        #expect(healthInfoDue(lastRead: nil, wave: 1))
        #expect(healthInfoDue(lastRead: nil, wave: nil))
        #expect(!healthInfoDue(lastRead: 200, wave: 249))
        #expect(healthInfoDue(lastRead: 200, wave: 250))
        #expect(!healthInfoDue(lastRead: 200, wave: nil))
        // A wave below the last read is another battle's count: read it again.
        #expect(healthInfoDue(lastRead: 900, wave: 12))
    }
}

extension SharedStateTests {
@Suite struct ScheduledInfoEventTests {
    // What opened a pop-up is recorded with it: "survey" for the schedule and --info-survey.
    @Test func aPopUpReadOnTheScheduleSaysSo() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let before = outDir
        outDir = folder
        defer { outDir = before }
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/upgrade-info-health.png").path
        let image = try #require(loadImage(path))
        let seen = Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
        let read = try #require(UpgradeInfoRead(seen.words))
        noteUpgradeInfo(seen, read, why: "survey")
        let lines = try String(contentsOfFile: "\(folder)/events.jsonl", encoding: .utf8).split(separator: "\n")
        let event = try #require(JSONSerialization.jsonObject(with: Data(lines.last!.utf8)) as? [String: Any])
        #expect(event["kind"] as? String == "upgradeInfo")
        #expect(event["why"] as? String == "survey")
        #expect(event["level"] as? Int == 2009)
        #expect((event["details"] as? [[String: String]])?.first?["value"] == "x1.96")
    }
}
}
