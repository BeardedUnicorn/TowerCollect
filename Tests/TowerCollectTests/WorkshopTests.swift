// --workshop-survey: the Workshop page and its pop-ups read, and what the survey may tap there. None
// of it needs the game: the words are as the recogniser read the pictures of 2026-12-07 19:32 to
// 19:36 (out/workshop-pictures/watch on the machine they were taken on), five of which are with the
// tests (Tests/Fixtures/workshop-*.png).

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words as the recogniser gave them: text, the middle across and down, width, height.
private func words(_ list: [(String, Double, Double, Double, Double)]) -> [Word] {
    list.map { Word(text: $0.0, box: CGRect(x: $0.1 - $0.3 / 2, y: 1 - $0.2 - $0.4 / 2, width: $0.3, height: $0.4)) }
}

// 19-33-49: the Attack tab at its top, at x1. Bounce Shot's two cards are cut by the tab icons.
private let attackTop = words([
    ("The Tower", 0.183, 0.018, 0.105, 0.011), ("· 3893", 0.423, 0.060, 0.145, 0.024), ("3.37B", 0.120, 0.061, 0.104, 0.024),
    ("% 473", 0.671, 0.063, 0.117, 0.025), ("WORKSHOP", 0.134, 0.100, 0.222, 0.022), ("Respec", 0.895, 0.101, 0.095, 0.019),
    ("Dissonant", 0.749, 0.154, 0.118, 0.018), ("Farm", 0.250, 0.155, 0.061, 0.017), ("x1", 0.822, 0.231, 0.031, 0.016),
    ("ATTACK UPGRADES", 0.301, 0.232, 0.337, 0.021), ("27.87", 0.789, 0.300, 0.076, 0.019), ("4.10M", 0.403, 0.300, 0.086, 0.020),
    ("Attack", 0.576, 0.301, 0.096, 0.017), ("Damage", 0.202, 0.314, 0.114, 0.016), ("Speed", 0.571, 0.327, 0.088, 0.021),
    ("49.60M (", 0.398, 0.340, 0.102, 0.015), ("Max C", 0.814, 0.340, 0.081, 0.016), ("91.00%", 0.405, 0.405, 0.104, 0.022),
    ("Critical", 0.196, 0.405, 0.102, 0.017), ("x32.96", 0.788, 0.405, 0.099, 0.020), ("Critical", 0.581, 0.406, 0.104, 0.018),
    ("Chance", 0.196, 0.430, 0.102, 0.016), ("Factor", 0.576, 0.430, 0.092, 0.017), ("Max", 0.412, 0.444, 0.051, 0.014),
    ("1.01B €", 0.810, 0.447, 0.104, 0.022), ("x1.0877 / m", 0.789, 0.510, 0.143, 0.017), ("69.50m", 0.403, 0.511, 0.103, 0.019),
    ("Attack", 0.190, 0.512, 0.096, 0.018), ("Damage /", 0.598, 0.513, 0.138, 0.020), ("Meter", 0.574, 0.535, 0.084, 0.016),
    ("Range", 0.188, 0.537, 0.090, 0.019), ("Max", 0.416, 0.551, 0.057, 0.013), ("2.79M (", 0.792, 0.551, 0.084, 0.015),
    ("10", 0.789, 0.615, 0.033, 0.017), ("49.50%", 0.404, 0.616, 0.108, 0.020), ("Multishot", 0.215, 0.616, 0.137, 0.017),
    ("Multishot", 0.600, 0.619, 0.150, 0.022), ("Chance", 0.196, 0.640, 0.102, 0.016), ("Targets", 0.583, 0.643, 0.113, 0.020),
    ("Max '", 0.416, 0.655, 0.057, 0.014), ("Max", 0.799, 0.656, 0.056, 0.013), ("5.55 sec", 0.790, 0.720, 0.112, 0.019),
    ("34.00%", 0.403, 0.721, 0.109, 0.020), ("Rapid Fire", 0.602, 0.723, 0.154, 0.023), ("Rapid Fire", 0.214, 0.724, 0.141, 0.022),
    ("Chance", 0.196, 0.745, 0.102, 0.015), ("Duration", 0.592, 0.746, 0.122, 0.017), ("Max", 0.416, 0.760, 0.057, 0.014),
    ("Max", 0.802, 0.760, 0.057, 0.014), ("Bounce", 0.197, 0.814, 0.103, 0.017), ("Bounce", 0.582, 0.814, 0.104, 0.017),
    ("9", 0.789, 0.824, 0.019, 0.016), ("68.00%", 0.404, 0.826, 0.109, 0.022), ("Shot", 0.562, 0.838, 0.070, 0.017),
    ("Shot", 0.177, 0.839, 0.070, 0.016),
])

// 19-34-51: the Defense tab at its end, a locked group's button under the last cards. The top two
// cards are cut by the heading.
private let defenseEnd = words([
    ("The Tower", 0.184, 0.018, 0.106, 0.011), ("· 3893", 0.423, 0.060, 0.145, 0.024), ("% 473", 0.674, 0.060, 0.115, 0.024),
    ("3.37B", 0.121, 0.061, 0.105, 0.025), ("WORKSHOP", 0.134, 0.100, 0.222, 0.022), ("Respec", 0.895, 0.101, 0.095, 0.019),
    ("Dissonant", 0.749, 0.154, 0.118, 0.018), ("Farm", 0.250, 0.155, 0.061, 0.017), ("x1", 0.822, 0.231, 0.031, 0.017),
    ("DEFENSE UPGRADES", 0.312, 0.231, 0.356, 0.023), ("Chance", 0.196, 0.270, 0.102, 0.016), ("Force", 0.569, 0.270, 0.080, 0.015),
    ("c", 0.842, 0.286, 0.022, 0.014), ("Max", 0.416, 0.286, 0.057, 0.013), ("Max (", 0.803, 0.286, 0.063, 0.013),
    ("4", 0.788, 0.350, 0.023, 0.017), ("9.56", 0.404, 0.351, 0.062, 0.018), ("Orbs", 0.563, 0.364, 0.069, 0.017),
    ("Orb Speed", 0.215, 0.365, 0.143, 0.021), ("Max", 0.800, 0.390, 0.057, 0.015), ("Max", 0.416, 0.391, 0.055, 0.013),
    ("c)", 0.846, 0.391, 0.025, 0.013), ("2.45", 0.404, 0.457, 0.064, 0.019), ("14.00s", 0.788, 0.457, 0.096, 0.019),
    ("Shockwave", 0.225, 0.457, 0.161, 0.016), ("Shockwave", 0.608, 0.458, 0.162, 0.020), ("Size", 0.174, 0.481, 0.061, 0.017),
    ("Frequency", 0.604, 0.484, 0.148, 0.018), ("Max", 0.416, 0.497, 0.059, 0.013), ("Max (", 0.803, 0.497, 0.063, 0.013),
    ("x8.2", 0.788, 0.562, 0.064, 0.019), ("30.00%", 0.404, 0.562, 0.111, 0.020), ("Land Mine", 0.217, 0.562, 0.144, 0.017),
    ("Land Mine", 0.603, 0.562, 0.148, 0.016), ("Chance", 0.196, 0.586, 0.102, 0.015), ("Damage", 0.587, 0.588, 0.114, 0.017),
    ("Max", 0.414, 0.602, 0.056, 0.014), ("3.42M", 0.784, 0.602, 0.071, 0.015), ("1.30", 0.403, 0.667, 0.060, 0.019),
    ("31.50%", 0.789, 0.667, 0.103, 0.021), ("Land Mine", 0.217, 0.668, 0.146, 0.020), ("Death Defy", 0.608, 0.682, 0.167, 0.026),
    ("Radius", 0.193, 0.692, 0.098, 0.018), ("Max", 0.800, 0.706, 0.057, 0.014), ("86.61M", 0.393, 0.707, 0.083, 0.015),
    ("Unlock The Wall", 0.500, 0.769, 0.227, 0.017), ("500.00M", 0.457, 0.802, 0.132, 0.020),
])

// 19-33-35: the multiplier's choices open over the Attack tab's heading, x100 in use (at the right).
private let choicesOpen = words([
    ("3893", 0.446, 0.060, 0.096, 0.020), ("• 473", 0.671, 0.060, 0.117, 0.025), ("3.37B", 0.120, 0.061, 0.104, 0.024),
    ("WORKSHOP", 0.134, 0.100, 0.222, 0.022), ("Respec", 0.895, 0.101, 0.095, 0.017), ("x1", 0.715, 0.231, 0.029, 0.014),
    ("x100", 0.821, 0.231, 0.064, 0.016), ("x10", 0.506, 0.231, 0.044, 0.014), ("Max", 0.299, 0.231, 0.055, 0.017),
    ("x5", 0.611, 0.231, 0.033, 0.015), ("x100", 0.403, 0.231, 0.061, 0.015), ("x100", 0.459, 0.277, 0.042, 0.012),
    ("27.87", 0.789, 0.300, 0.076, 0.019), ("4.10M", 0.403, 0.300, 0.086, 0.020), ("Attack", 0.576, 0.301, 0.096, 0.017),
    ("Damage", 0.201, 0.314, 0.116, 0.018), ("Speed", 0.571, 0.327, 0.088, 0.021), ("Max (", 0.805, 0.339, 0.062, 0.014),
    ("5.33B", 0.406, 0.340, 0.073, 0.016),
])

// 19-35-40: the Ultimate tab at its top. Inner Land Mines' boxes are under the tab icons.
private let ultimateTop = words([
    ("· 3893", 0.424, 0.060, 0.144, 0.024), ("a 473", 0.674, 0.060, 0.118, 0.026), ("3.37B", 0.121, 0.060, 0.106, 0.025),
    ("WORKSHOP", 0.134, 0.100, 0.222, 0.022), ("ULTIMATE UPGRADES", 0.322, 0.232, 0.376, 0.021),
    ("New Ultimate Weapon", 0.499, 0.296, 0.313, 0.024), ("1750", 0.466, 0.328, 0.068, 0.017),
    ("Chain Lightning", 0.499, 0.389, 0.217, 0.021), ("Chance", 0.788, 0.419, 0.073, 0.016), ("Damage", 0.400, 0.420, 0.081, 0.013),
    ("Quantity", 0.595, 0.420, 0.086, 0.014), ("2", 0.594, 0.443, 0.019, 0.015), ("x2", 0.400, 0.443, 0.036, 0.016),
    ("5.00%", 0.788, 0.444, 0.099, 0.025), ("8", 0.818, 0.475, 0.019, 0.014), ("5", 0.430, 0.475, 0.017, 0.013),
    ("30", 0.617, 0.475, 0.033, 0.013), ("Smart Missiles", 0.500, 0.522, 0.209, 0.016), ("Cooldown", 0.789, 0.554, 0.099, 0.013),
    ("Quantity", 0.595, 0.555, 0.086, 0.015), ("Damage", 0.401, 0.555, 0.082, 0.013), ("5", 0.592, 0.578, 0.019, 0.015),
    ("3m Os", 0.786, 0.578, 0.086, 0.016), ("x10", 0.398, 0.579, 0.051, 0.017), ("4", 0.624, 0.610, 0.019, 0.014),
    ("8", 0.818, 0.610, 0.019, 0.014), ("5", 0.430, 0.611, 0.017, 0.013), ("Death Wave", 0.500, 0.658, 0.169, 0.018),
    ("Cooldown", 0.789, 0.689, 0.097, 0.013), ("Quantity", 0.595, 0.690, 0.086, 0.015), ("Damage", 0.400, 0.690, 0.081, 0.013),
    ("5m Os", 0.786, 0.714, 0.085, 0.016), ("1", 0.591, 0.714, 0.013, 0.014), ("x2", 0.397, 0.715, 0.038, 0.017),
    ("8", 0.818, 0.746, 0.019, 0.014), ("5", 0.430, 0.746, 0.017, 0.013), ("200", 0.610, 0.746, 0.048, 0.013),
    ("o", 0.656, 0.749, 0.015, 0.009), ("Inner Land Mines", 0.500, 0.793, 0.238, 0.016), ("Cooldown", 0.789, 0.825, 0.099, 0.013),
    ("Quantity", 0.595, 0.826, 0.086, 0.015), ("Damage", 0.400, 0.826, 0.081, 0.013), ("3m 20s", 0.786, 0.849, 0.104, 0.017),
    ("x10", 0.398, 0.849, 0.051, 0.015),
])

// 19-36-07: Chain Lightning's info, opened from its name on the Ultimate tab.
private let chainLightningInfo = words([
    ("The Tower", 0.183, 0.018, 0.105, 0.011), ("Chain Lightning", 0.500, 0.217, 0.320, 0.027),
    ("On Hit: 5.00% chance to cast 1 Chain Lightnings", 0.499, 0.340, 0.606, 0.020),
    ("dealing 2x Tower Damage (scales with all Crit).", 0.501, 0.363, 0.609, 0.020),
    ("x2", 0.707, 0.408, 0.031, 0.015), ("Damage", 0.325, 0.409, 0.092, 0.015), ("1", 0.715, 0.430, 0.012, 0.011),
    ("Quantity", 0.328, 0.431, 0.097, 0.016), ("Chance", 0.319, 0.451, 0.083, 0.014), ("5.00%", 0.685, 0.452, 0.077, 0.017),
    ("Enhancements", 0.501, 0.514, 0.225, 0.017), ("Chain Lightning Hit: Chance to Shock (Increase Damage).", 0.491, 0.550, 0.576, 0.016),
    ("6.00%", 0.763, 0.574, 0.071, 0.018), ("Chance for Chain Lightning to apply Shock.", 0.422, 0.575, 0.436, 0.016),
    ("1.58x", 0.769, 0.598, 0.055, 0.014), ("Bonus Damage taken by Shocked Enemies.", 0.422, 0.599, 0.435, 0.016),
    ("Chain Lightning - Damage Module Effect", 0.410, 0.774, 0.413, 0.016),
])

// 19-34-11: Damage's info over the Attack tab, the page dimmed under it and partly read.
private let damageInfo = words([
    ("Damage", 0.501, 0.238, 0.150, 0.020), ("1.87", 0.804, 0.300, 0.044, 0.017), ("Dama", 0.184, 0.312, 0.078, 0.016),
    ("Max Є", 0.818, 0.341, 0.077, 0.019), ("Damage each Projectile deals", 0.501, 0.342, 0.442, 0.020),
    ("to enemies.", 0.502, 0.364, 0.178, 0.019), ("Current Level", 0.437, 0.473, 0.160, 0.016), ("1505", 0.628, 0.474, 0.058, 0.014),
    ("Max Level", 0.416, 0.508, 0.118, 0.016), ("6000", 0.624, 0.508, 0.062, 0.014),
])

@Suite struct WorkshopPageTests {
    @Test func pricesAreReadWithTheCoinAfterThem() {
        #expect(workshopPrice("49.60M (") == 49_600_000)
        #expect(workshopPrice("1.01B €") == 1_010_000_000)
        #expect(workshopPrice("500.00M (C") == 500_000_000)
        #expect(workshopPrice("2.79M ©") == 2_790_000)
        #expect(workshopPrice("26") == 26)
        // A B read as an 8 where a price can only have its suffix.
        #expect(workshopPrice("13.818") == 13_810_000_000)
        // The battle's prices, and what is no price.
        #expect(workshopPrice("$49.60M") == nil)
        #expect(workshopPrice("Max C") == nil)
        #expect(workshopPrice("4.10M 3") == nil)
    }

    @Test func maxIsToldHoweverItIsRead() {
        for text in ["Max", "Mа›", "Ma)", "Ma", "ма,", "Max C", "Max '", "Max (", "Маx"] { #expect(isWorkshopMax(text), "\(text)") }
        for text in ["4.10M", "Max Recovery", "Damage", "x1"] { #expect(!isWorkshopMax(text), "\(text)") }
    }

    @Test func theAttackTabsCardsAreReadAndPaired() throws {
        let page = readWorkshopPage(attackTop)
        #expect(page.isWorkshop && page.tab == .attack && page.multiplier == "x1" && page.choices == nil)
        #expect(page.topBar == WorkshopTopBar(coins: "3.37B", coinsValue: 3_370_000_000, gems: 3893, stones: 473))
        let damage = try #require(page.cards.first { $0.name == "Damage" })
        #expect(damage.value == "4.10M" && damage.priceCoins == 49_600_000 && !damage.maxed && damage.whole)
        let speed = try #require(page.cards.first { $0.name == "Attack Speed" })
        #expect(speed.value == "27.87" && speed.maxed && speed.priceCoins == nil && speed.whole)
        #expect(page.cards.first { $0.name == "Critical Factor" }?.priceCoins == 1_010_000_000)
        #expect(page.cards.first { $0.name == "Damage / Meter" }?.value == "x1.0877 / m")
        // The value is never taken for the price, nor a card's price for the next card's value.
        #expect(page.cards.filter(\.whole).map(\.name) == ["Damage", "Attack Speed", "Critical Chance", "Critical Factor", "Attack Range", "Damage / Meter",
                                                           "Multishot Chance", "Multishot Targets", "Rapid Fire Chance", "Rapid Fire Duration"])
        // Cut by the tab icons: no price read, not whole.
        #expect(page.cards.filter { $0.name == "Bounce Shot" }.allSatisfy { !$0.whole })
        // A name is tapped on a word of it.
        #expect(abs(speed.nameAcross - 0.571) < 1e-9 && abs(speed.nameDown - 0.327) < 1e-9)
    }

    @Test func aLockedGroupsButtonIsNoCard() throws {
        let page = readWorkshopPage(defenseEnd)
        #expect(page.tab == .defense && page.unlocks.map(\.text) == ["Unlock The Wall"])
        #expect(!page.cards.contains { $0.name.contains("Unlock") || $0.price == "500.00M" })
        #expect(page.cards.first { $0.name == "Orbs" }.map { $0.value == "4" && $0.maxed && $0.whole } == true)
        #expect(page.cards.first { $0.name == "Land Mine Damage" }?.priceCoins == 3_420_000)
        #expect(page.cards.first { $0.name == "Land Mine Radius" }?.priceCoins == 86_610_000)
        // The two cut by the heading.
        #expect(page.cards.filter { ["Chance", "Force"].contains($0.name) }.allSatisfy { !$0.whole })
    }

    @Test func theMultipliersChoicesAreRead() throws {
        let page = readWorkshopPage(choicesOpen)
        #expect(page.isWorkshop && page.tab == nil)
        let choices = try #require(page.choices)
        #expect(Set(choices.keys) == ["Max", "x100", "x10", "x5", "x1"])
        #expect(page.multiplier == "x100" && page.multiplierAt?.across == 0.821)
        #expect(choices["x1"] == 0.715 && page.choicesDown.map { abs($0 - 0.231) < 0.001 } == true)
    }

    @Test func theScreenIsTold() {
        // The Workshop's "x32.96" is where the battle's speed is written: the battle's own
        // classifier took it for a battle until it knew the tabs by their headings (2026-12-14).
        #expect(classify(attackTop) == .home(.tab(.workshop)))
        #expect(workshopScreen(attackTop) == .workshop)
        #expect(workshopScreen(choicesOpen) == .workshop)
        #expect(workshopScreen(damageInfo) == .popUp)
        #expect(workshopScreen(chainLightningInfo) == .popUp)
        #expect(workshopScreen(ultimateTop) == .workshop)
        let menu = words([("BATTLE", 0.095, 0.100, 0.14, 0.02), ("3.37B", 0.120, 0.060, 0.1, 0.024), ("Total Coin Bonus", 0.5, 0.44, 0.33, 0.025),
                          ("x194.87", 0.52, 0.475, 0.11, 0.02), ("Tier 7", 0.5, 0.58, 0.09, 0.02), ("Highest Wave: 3621", 0.5, 0.625, 0.31, 0.022)])
        #expect(workshopScreen(menu) == .mainMenu)
        let battle = words([("$ 125", 0.073, 0.066, 0.08, 0.025), ("14.23B", 0.12, 0.105, 0.1, 0.024)] + [("ATTACK UPGRADES", 0.3, 0.64, 0.33, 0.02)])
        #expect(workshopScreen(battle) == .battle("its cash at the top left"))
        #expect(workshopScreen(words([("Tier 7 - Wave 1519", 0.5, 0.2, 0.3, 0.02)])) == .battle("the Tier / Wave modal"))
    }
}

@Suite struct WorkshopUltimateTests {
    @Test func theWeaponsAreNamedInTheSavesOrder() {
        #expect(ultimateWeaponNames == ["Chain Lightning", "Smart Missiles", "Death Wave", "Chrono Field", "Inner Land Mines",
                                        "Golden Tower", "Poison Swamp", "Black Hole", "Spotlight", "The Dome"])
        #expect(ultimateWeaponSlot("Chain Lightnlng") == 0)
        #expect(ultimateWeaponSlot("Spotlight") == 8)
        #expect(ultimateWeaponSlot("The Dome") == 9)
        #expect(ultimateWeaponSlot("Lightning") == nil)
        #expect(ultimateWeaponSlot("Damage") == nil)
    }

    @Test func theTabsWeaponsAreRead() throws {
        let page = readWorkshopPage(ultimateTop)
        #expect(page.tab == .ultimate && page.multiplier == nil && page.cards.isEmpty)
        let tab = try #require(page.ultimate)
        #expect(tab.newWeaponStones == 1750 && tab.newWeaponDown.map { abs($0 - 0.296) < 1e-9 } == true)
        #expect(tab.weapons.map(\.name) == ["Chain Lightning", "Smart Missiles", "Death Wave", "Inner Land Mines"])
        #expect(tab.weapons.map(\.whole) == [true, true, true, false])
        let chain = tab.weapons[0]
        #expect(chain.stats.map(\.label) == ["Damage", "Quantity", "Chance"])
        #expect(chain.stats.map(\.value) == ["x2", "2", "5.00%"])
        #expect(chain.stats.map(\.costStones) == [5, 30, 8])
        // The stone after a cost read as a word of its own.
        #expect(tab.weapons[2].stats[1].costStones == 200)
        #expect(UltimateInfoRead(ultimateTop) == nil)
    }

    @Test func aWeaponsInfoIsRead() throws {
        let read = try #require(UltimateInfoRead(chainLightningInfo))
        #expect(read.title == "Chain Lightning" && read.slot == 0)
        #expect(read.description == "On Hit: 5.00% chance to cast 1 Chain Lightnings dealing 2x Tower Damage (scales with all Crit).")
        #expect(read.stats == [.init(label: "Damage", value: "x2"), .init(label: "Quantity", value: "1"), .init(label: "Chance", value: "5.00%")])
        #expect(read.enhancements.first == .init(label: "Chain Lightning Hit: Chance to Shock (Increase Damage).", value: nil))
        #expect(read.enhancements.contains(.init(label: "Chance for Chain Lightning to apply Shock.", value: "6.00%")))
        #expect(read.enhancements.last == .init(label: "Chain Lightning - Damage Module Effect", value: nil))
    }

    @Test func aCardsInfoOverTheWorkshopIsRead() throws {
        let read = try #require(UpgradeInfoRead(damageInfo))
        #expect(read.title == "Damage" && read.level == 1505 && read.maxLevel == 6000)
        #expect(read.description == "Damage each Projectile deals to enemies.")
    }
}

@Suite struct WorkshopGuardTests {
    private func verdict(_ purpose: WorkshopTapPurpose, _ across: Double, _ down: Double, on given: [Word], _ context: WorkshopTapContext = .workshop) -> Bool {
        let page = readWorkshopPage(given)
        return workshopTapVerdict(purpose, at: (across, down), context: context, page: page, zones: workshopForbiddenZones(given, page: page)).allowed
    }

    @Test func aCardsNameIsTappedAndNothingNearItsButton() {
        #expect(verdict(.cardName("Damage"), 0.202, 0.314, on: attackTop))
        #expect(verdict(.cardName("Attack Speed"), 0.571, 0.327, on: attackTop))
        // Its price, its value, and between the name and the button.
        #expect(!verdict(.cardName("Damage"), 0.398, 0.340, on: attackTop))
        #expect(!verdict(.cardName("Damage"), 0.403, 0.300, on: attackTop))
        #expect(!verdict(.cardName("Damage"), 0.33, 0.314, on: attackTop))
        // A card cut by the tab icons; a name not on the page; a name on another tab's look.
        #expect(!verdict(.cardName("Bounce Shot"), 0.197, 0.814, on: attackTop))
        #expect(!verdict(.cardName("Health"), 0.202, 0.314, on: attackTop))
        #expect(!verdict(.cardName("Damage"), 0.202, 0.314, on: attackTop, .popUp))
        // "Max" in a name is the name's.
        let maxRecovery = words([("WORKSHOP", 0.134, 0.100, 0.222, 0.022), ("x1", 0.82, 0.233, 0.03, 0.016), ("UTILITY UPGRADES", 0.3, 0.233, 0.33, 0.02),
                                 ("Recovery", 0.21, 0.582, 0.13, 0.018), ("Amount", 0.199, 0.604, 0.11, 0.018), ("58.32%", 0.405, 0.578, 0.1, 0.02),
                                 ("181.81M (C", 0.409, 0.621, 0.12, 0.016), ("Max", 0.561, 0.580, 0.05, 0.018), ("Recovery", 0.595, 0.605, 0.13, 0.018),
                                 ("x4.38", 0.789, 0.578, 0.08, 0.02), ("144.16M C", 0.79, 0.619, 0.12, 0.016)])
        let card = readWorkshopPage(maxRecovery).cards.first { $0.name == "Max Recovery" }
        #expect(card.map { verdict(.cardName("Max Recovery"), $0.nameAcross, $0.nameDown, on: maxRecovery) } == true)
    }

    @Test func eachOtherTapOnlyWhereItBelongs() {
        #expect(verdict(.tab(.defense), WorkshopTab.defense.iconAcross, WorkshopLayout.tabIconsDown, on: attackTop))
        #expect(!verdict(.tab(.attack), WorkshopTab.attack.iconAcross, WorkshopLayout.tabIconsDown, on: attackTop))
        #expect(!verdict(.tab(.defense), WorkshopTab.defense.iconAcross, WorkshopLayout.tabIconsDown + 0.05, on: attackTop))
        #expect(verdict(.multiplierButton, 0.822, 0.231, on: attackTop))
        #expect(!verdict(.multiplierButton, 0.822, 0.30, on: attackTop))
        #expect(verdict(.multiplierChoice("x1"), 0.715, 0.231, on: choicesOpen))
        #expect(!verdict(.multiplierChoice("x1"), 0.715, 0.231, on: attackTop))
        #expect(verdict(.drag, WorkshopLayout.dragAcross, WorkshopLayout.dragFrom, on: attackTop))
        #expect(!verdict(.drag, 0.2, WorkshopLayout.dragFrom, on: attackTop))
        #expect(verdict(.closePopUp, WorkshopLayout.closeMargin.across, WorkshopLayout.closeMargin.down, on: damageInfo, .popUp))
        #expect(!verdict(.closePopUp, WorkshopLayout.closeMargin.across, WorkshopLayout.closeMargin.down, on: attackTop))
        #expect(!verdict(.closePopUp, 0.3, 0.5, on: damageInfo, .popUp))
        #expect(verdict(.navHome, WorkshopLayout.navHomeAcross, WorkshopLayout.navDown, on: attackTop))
        #expect(!verdict(.navWorkshop, WorkshopLayout.navWorkshopAcross, WorkshopLayout.navDown, on: attackTop))
        #expect(verdict(.navWorkshop, WorkshopLayout.navWorkshopAcross, WorkshopLayout.navDown, on: [], .mainMenu))
        // The shop's icon, at the bottom bar's right, for anything.
        #expect(!verdict(.navHome, 0.923, WorkshopLayout.navDown, on: attackTop))
    }

    // A weapon's info opens from its drawing, left of its boxes (a tap on its name opened nothing,
    // on the survey of 2026-12-07 20:35).
    @Test func aWeaponsDrawingIsTappedAndNeverItsBoxes() {
        let chain = readWorkshopPage(ultimateTop).ultimate!.weapons[0]
        #expect(abs(chain.iconAcross - 0.21) < 1e-9 && abs(chain.iconDown - 0.45) < 1e-9)
        #expect(verdict(.weaponIcon("Chain Lightning"), chain.iconAcross, chain.iconDown, on: ultimateTop))
        // Its name, its first box, and a drawing whose boxes are under the tab icons.
        #expect(!verdict(.weaponIcon("Chain Lightning"), 0.499, 0.389, on: ultimateTop))
        #expect(!verdict(.weaponIcon("Chain Lightning"), 0.400, 0.443, on: ultimateTop))
        #expect(!verdict(.weaponIcon("Chain Lightning"), 0.30, chain.iconDown, on: ultimateTop))
        #expect(!verdict(.weaponIcon("Inner Land Mines"), 0.21, 0.854, on: ultimateTop))
        #expect(!verdict(.cardName("Chain Lightning"), 0.499, 0.389, on: ultimateTop))
        #expect(verdict(.drag, WorkshopLayout.dragAcross, WorkshopLayout.dragFrom, on: ultimateTop))
        #expect(verdict(.tab(.attack), WorkshopTab.attack.iconAcross, WorkshopLayout.tabIconsDown, on: ultimateTop))
    }

    @Test func nothingThatBuysCanBeTapped() {
        for (name, given) in [("attack", attackTop), ("defense", defenseEnd), ("choices", choicesOpen), ("ultimate", ultimateTop)] {
            #expect(workshopTapLeaks(given, context: .workshop, page: readWorkshopPage(given)).isEmpty, "\(name)")
        }
        // The locked group's button and New Ultimate Weapon, across their whole width.
        for across in stride(from: 0.1, through: 0.9, by: 0.02) {
            #expect(!verdict(.cardName("Death Defy"), across, 0.78, on: defenseEnd))
            #expect(!verdict(.weaponIcon("Chain Lightning"), across, 0.30, on: ultimateTop))
        }
    }

    @Test func noTapIsAimedFromALookOlderThanTheLastTap() {
        var clock = WorkshopTapClock()
        let now = Date()
        #expect(clock.mayTap(lookTakenAt: now))
        clock.tapped(at: now)
        #expect(!clock.mayTap(lookTakenAt: now.addingTimeInterval(-0.5)))
        #expect(clock.mayTap(lookTakenAt: now.addingTimeInterval(0.1)))
    }

    @Test func aFigureNotReadIsNoChange() {
        let before = WorkshopTopBar(coins: "5.54B", coinsValue: 5_540_000_000, gems: 3917, stones: 473)
        #expect(topBarChanges(before, WorkshopTopBar(coins: "5.54B", coinsValue: 5_540_000_000, gems: 3917)).isEmpty)
        #expect(topBarChanges(before, WorkshopTopBar(coinsValue: 5_540_000_000, gems: 3917, stones: 468)) == ["stones 473 → 468"])
    }

    @Test func aBuyWouldShowInTheSnapshot() {
        let before = WorkshopSnapshot(page: readWorkshopPage(attackTop), card: "Damage")
        #expect(before.figures == ["value": "4.10M", "price": "4.96e+07"])
        #expect(snapshotChanges(before, before).isEmpty)
        var bought = before
        bought.figures["price"] = "5.01e+07"
        bought.coins = 3_320_000_000
        #expect(snapshotChanges(before, bought) == ["coins 3.37B → 3.32B", "price 4.96e+07 → 5.01e+07"])
        // What one look did not read is not compared.
        var unread = before
        unread.stones = nil
        unread.figures["value"] = nil
        #expect(snapshotChanges(before, unread).isEmpty)
    }

    @Test func theExportSaysWhatWasSpent() {
        let before = ExportSpend(["TotalWorkshopUpgradesBought": 26784, "TotalCoinsSpentWorkshop": 136_801_850_926.98, "TotalStonesSpent": 3447])
        #expect(exportSpendRises(before, before).isEmpty)
        let after = ExportSpend(["TotalWorkshopUpgradesBought": 26785, "TotalCoinsSpentWorkshop": 136_851_450_926.98, "TotalStonesSpent": 3447])
        #expect(exportSpendRises(before, after).count == 2)
    }

    @Test func picturesAreNamedByTheUpgrade() {
        #expect(slug("Damage / Meter") == "damage-meter")
        #expect(slug("Defense %") == "defense")
        #expect(slug("Chain Lightning") == "chain-lightning")
    }
}

@Suite struct WorkshopOptionTests {
    private func refused(_ arguments: String...) -> String? {
        do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
    }

    @Test func theSurveyIsAOneOff() throws {
        let survey = try parseOptions(["--workshop-survey"])
        #expect(survey.workshopSurvey && !survey.stats && survey.upgrades == nil && !survey.gems)
        #expect(try parseOptions(["--workshop-survey", "--foreground-clicks"]).foregroundClicks)
        #expect(refused("--workshop-survey", "--upgrades", "auto") == "--upgrades does not go with --workshop-survey")
        #expect(try parseOptions(["--workshop-read", "a.png"]).workshopRead == "a.png")
        #expect(refused("--workshop-read") == "--workshop-read needs a value")
        #expect(refused("--workshop-read", "a.png", "--foreground-clicks") == "--foreground-clicks does not go with --workshop-read")
    }
}

/// The kept pictures, through the recogniser in use (which other tests replace).
extension SharedStateTests {
@Suite struct SavedWorkshopTests {
    private func kept(_ name: String) throws -> [Word] {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
        return workshopWords(try #require(loadImage(path)))
    }

    @Test func theAttackTabIsReadWhole() throws {
        let seen = try kept("workshop-attack.png")
        let page = readWorkshopPage(seen)
        #expect(workshopScreen(seen) == .workshop && page.tab == .attack && page.multiplier == "x1")
        #expect(page.cards.filter(\.whole).count == 10)
        #expect(page.cards.first { $0.name == "Damage" }?.priceCoins == 49_600_000)
        #expect(page.cards.first { $0.name == "Attack Speed" }?.maxed == true)
        #expect(workshopTapLeaks(seen, context: .workshop, page: page).isEmpty)
    }

    // The Orbs card's lone "4" is lost to a read of the whole window, and found by the list's two reads.
    @Test func theDefenseTabsEndIsReadWhole() throws {
        let seen = try kept("workshop-defense-end.png")
        let page = readWorkshopPage(seen)
        #expect(page.unlocks.map(\.text) == ["Unlock The Wall"])
        #expect(page.cards.first { $0.name == "Orbs" }?.value == "4")
        #expect(page.cards.first { $0.name == "Shockwave Frequency" }?.value == "14.00s")
        #expect(page.cards.filter(\.whole).allSatisfy { $0.value != nil && ($0.maxed || $0.priceCoins != nil) })
        #expect(workshopTapLeaks(seen, context: .workshop, page: page).isEmpty)
    }

    @Test func theUltimateTabIsRead() throws {
        let seen = try kept("workshop-ultimate.png")
        let page = readWorkshopPage(seen)
        let tab = try #require(page.ultimate)
        #expect(tab.newWeaponStones == 1750)
        let chain = try #require(tab.weapons.first { $0.slot == 0 })
        #expect(chain.stats.map(\.value) == ["x2", "2", "5.00%"] && chain.stats.map(\.costStones) == [5, 30, 8])
        #expect(workshopTapLeaks(seen, context: .workshop, page: page).isEmpty)
    }

    @Test func onlyALoneZeroIsARing() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures").path
        // The figure right of Current Level: "0" in one, "1505" in the other.
        let cell = CGRect(x: 0.53, y: 1 - 0.488, width: 0.21, height: 0.03)
        let zeroPicture = try #require(loadImage("\(path)/workshop-info-level-zero.png"))
        let damagePicture = try #require(loadImage("\(path)/workshop-info-damage.png"))
        let zero = try #require(cropped(zeroPicture, to: cell))
        let damage = try #require(cropped(damagePicture, to: cell))
        #expect(loneRing(zero))
        #expect(!loneRing(damage))
    }

    @Test func theInfosAreRead() throws {
        let damage = try kept("workshop-info-damage.png")
        #expect(workshopScreen(damage) == .popUp)
        let read = try #require(UpgradeInfoRead(damage))
        #expect(read.title == "Damage" && read.level == 1505 && read.maxLevel == 6000)
        // Enemy Health Level Skip at level 0: the recogniser never reads its lone "0"; it is a ring.
        let zero = try #require(UpgradeInfoRead(try kept("workshop-info-level-zero.png")))
        #expect(zero.title == "Enemy Health Level Skip" && zero.level == 0 && zero.maxLevel == 699)
        let chain = try #require(UltimateInfoRead(try kept("workshop-info-chain-lightning.png")))
        #expect(chain.title == "Chain Lightning" && chain.stats.map(\.label) == ["Damage", "Quantity", "Chance"])
        #expect(chain.stats.map(\.value) == ["x2", "1", "5.00%"])
    }
}
}
