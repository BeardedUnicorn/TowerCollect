import Foundation
import Testing
@testable import towercollect

/// The life saves as the game's export says them. The catalog is as names.ts writes it from
/// TheTowerSDK 6.5.0; the first export is the player's of 2026-12-26, the others are made up: no
/// account with a Vault upgrade has been seen.
@Suite struct LifeSavesTests {
    private let catalog = try! parseLifeSaveCatalog(Data(#"""
        {"source":"@beardedunicorn/thetowersdk 6.5.0","order":{"0":"Death Defy","1":"Energy Shield","2":"Second Wind","3":"Demon Mode","4":"Nuke"},
         "vault":{"demonAuto":1220,"smartDemon":1230,"nukeAuto":1240,"smartNuke":1250,"ordering":1280,"shieldRestriction":1290},
         "labs":{"missileBarrage":91,"rechargeMissileBarrage":147}}
        """#.utf8))

    private func export(_ root: [String: Any]) -> GameExport { parseGameExport(root, path: "", writtenAt: Date()) }
    private func saves(_ root: [String: Any]) -> LifeSaves? { lifeSaves(of: export(root), catalog: catalog) }

    @Test func anAccountThatHasChangedNothingHasTheDefaultOrderAndNoAutomation() throws {
        let read = try #require(saves([
            "LifeSavingOrder": [0, 1, 2, 3, 4, 5], "EnergyShieldRestrictionToggle": false,
            "Vault": ["UnlockedGroups": [100, 2000], "UpgradesLevel": [String: Any](), "HasViewedVault": false],
        ]))
        // Id 5 has no name in the game as it is, and is left out.
        #expect(read.order == ["Death Defy", "Energy Shield", "Second Wind", "Demon Mode", "Nuke"])
        #expect(read.orderIsDefault && !read.shieldOnlyFatal && read.automations.isEmpty)
        #expect(!read.smartDemon && !read.smartNuke && !read.demonAuto && !read.nukeAuto)
    }

    @Test func anOrderOfThePlayersOwnIsReadAndSaidNotToBeTheDefault() throws {
        let read = try #require(saves(["LifeSavingOrder": [2, 1, 0, 3, 4, 5], "EnergyShieldRestrictionToggle": true]))
        #expect(read.order == ["Second Wind", "Energy Shield", "Death Defy", "Demon Mode", "Nuke"])
        #expect(!read.orderIsDefault && read.shieldOnlyFatal)
    }

    @Test func theVaultsAutomationsAreReadWhicheverWayTheirLevelsAreWritten() throws {
        // An object keyed by the id, and pairs of a key and a value: the two forms TheTowerSDK's reader takes.
        let byId = try #require(saves(["LifeSavingOrder": [0, 1, 2, 3, 4], "Vault": ["UpgradesLevel": ["1220": 1, "1230": 1, "1280": 1]]]))
        #expect(byId.demonAuto && byId.smartDemon && !byId.nukeAuto && !byId.smartNuke)
        #expect(byId.automations == ["Smart Demon Mode Automation"])
        let pairs = try #require(saves(["LifeSavingOrder": [0, 1, 2, 3, 4],
                                        "Vault": ["UpgradesLevel": ["KeyValuePairs": [["key": 1240, "value": 1], ["key": ["value__": 1250], "value": 1], ["key": 1230, "value": 0]]]]]))
        #expect(pairs.nukeAuto && pairs.smartNuke && !pairs.smartDemon)
        #expect(pairs.automations == ["Smart Nuke Automation"])
        // The plain automation alone is named as itself.
        let plain = try #require(saves(["LifeSavingOrder": [0, 1, 2, 3, 4], "Vault": ["UpgradesLevel": ["1240": 1]]]))
        #expect(plain.automations == ["Nuke Automation"])
    }

    @Test func anExportThatSaysNothingOfThemOrNoCatalogGivesNothing() {
        // A game before v29 writes no order: the default is gone by, as before.
        #expect(saves(["CardActive": [true, false]]) == nil)
        #expect(lifeSaves(of: export(["LifeSavingOrder": [0, 1, 2, 3, 4]]), catalog: nil) == nil)
        #expect(throws: PerkError.self) { _ = try parseLifeSaveCatalog(Data("{}".utf8)) }
    }

    @Test func theLabsTheBarrageAsksAfterAreInTheCatalog() {
        #expect(catalog.labs["missileBarrage"] == 91 && catalog.labs["rechargeMissileBarrage"] == 147)
        #expect(catalog.defaultOrder == ["Death Defy", "Energy Shield", "Second Wind", "Demon Mode", "Nuke"])
    }

    @Test func whatTheDashboardSaysOfThemIsOnlyWhatIsOtherThanUsual() {
        #expect(gameEvent("lifeSaves", ["order": ["Death Defy", "Energy Shield", "Second Wind", "Demon Mode", "Nuke"], "orderIsDefault": true, "shieldOnlyFatal": false]) == nil)
        let owned = gameEvent("lifeSaves", ["order": ["Second Wind", "Energy Shield"], "orderIsDefault": false, "shieldOnlyFatal": false, "automations": ["Smart Demon Mode Automation"]])
        #expect(owned?.text == "Life saves: taken in the order Second Wind, Energy Shield; the game presses for Smart Demon Mode Automation")
        #expect(gameEvent("deathDefy", ["count": 2, "wave": 40])?.text == "🍀 Death Defy turned a hit away (2nd this battle)")
        #expect(gameEvent("energyShieldHit", ["count": 1, "wave": 40])?.text == "🛡️ The Energy Shield took a hit (1st this battle)")
        #expect(gameEvent("nuke", ["count": 1, "wave": 43, "byTool": true])?.text == "☢️ Nuke fired (1st this battle), tapped by the capture")
    }
}
