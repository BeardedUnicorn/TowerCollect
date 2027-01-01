// The parts of the readers that need no screenshot: repairing what the recogniser returns, the
// checks a reading must pass, and the vote.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Tier 1, wave 3, as the panel showed it (a reading the tool recorded as complete).
func waveThree() -> Reading {
    var reading = Reading()
    reading.tier = 1
    reading.panelWave = 3
    reading.enemies = [
        "Basic": ["93%", "4.41", "1.63", "1.00", "1.05"],
        "Fast": ["5%", "4.41", "1.63", "2.10", "1.05"],
        "Tank": ["2%", "22.09", "1.63", "0.60", "5.10"],
        "Ranged": ["0%", "4.41", "1.63", "1.20", "1.05"],
        "Boss": ["0%", "88.38", "1.63", "0.40", "13.00"],
        "Protector": ["0%", "2.65", "1.63", "0.40", "2.10"],
        "Vampire": ["0%", "8.83", "1.63", "0.40", "200.00"],
        "Scatter": ["0%", "8.83", "0.81", "0.60", "200.00"],
        "Ray": ["0%", "4.41", "1.63", "0.40", "500.00"],
        "Saboteur": ["0%", "88.38", "0.00", "2.10", "1000.00"],
        "Commander": ["0%", "88.38", "0.00", "0.20", "1000.00"],
        "Overcharge": ["0%", "88.38", "1.17", "0.20", "1000.00"],
    ]
    reading.activeEnemies = 4
    reading.spawnRate = 11
    reading.attackSkips = 0
    reading.healthSkips = 0
    return reading
}

/// Tier 7, wave 1521, as the panel showed it on game build 1320 (v30), where Ray's attack is
/// twice Basic's (out/2026-12-07T19-21-38/2026-12-07T19-24-34-700.png).
func waveFifteenTwentyOne() -> Reading {
    var reading = Reading()
    reading.tier = 7
    reading.panelWave = 1521
    reading.enemies = [
        "Basic": ["52%", "6.36T", "1.87B", "2.13", "1.05"],
        "Fast": ["15%", "6.36T", "1.87B", "8.28", "1.05"],
        "Tank": ["16%", "31.80T", "1.87B", "1.28", "5.10"],
        "Ranged": ["13%", "6.36T", "1.87B", "2.55", "1.05"],
        "Boss": ["0%", "127.20T", "1.87B", "0.85", "13.00"],
        "Protector": ["4%", "3.81T", "1.87B", "0.85", "2.10"],
        "Vampire": ["5%", "12.72T", "1.87B", "0.85", "200.00"],
        "Scatter": ["5%", "12.72T", "938.08M", "1.28", "200.00"],
        "Ray": ["5%", "6.36T", "3.75B", "0.85", "500.00"],
        "Saboteur": ["0%", "127.20T", "0.00", "4.46", "1000.00"],
        "Commander": ["0%", "127.20T", "0.00", "0.43", "1000.00"],
        "Overcharge": ["0%", "127.20T", "1.03K", "0.43", "1000.00"],
    ]
    reading.activeEnemies = 33
    reading.spawnRate = 39
    reading.attackSkips = 155
    reading.healthSkips = 151
    return reading
}

@Suite struct RepairTests {
    @Test func lookalikeCharactersBecomeDigits() {
        #expect(repairNumber("O") == "0")
        #expect(repairNumber("1O.5O") == "10.50")
        #expect(repairNumber("919.10g") == "919.10q")
        #expect(repairNumber("Boss") == "Boss")
    }

    @Test func aLostPointOrSuffixIsPutBack() {
        #expect(repairNumber("133%") == "1.33%")
        #expect(repairNumber("1.415") == "1.41s")
        #expect(repairNumber("2.449") == "2.44q")
        #expect(repairNumber("1.100") == "1.10O")
        #expect(repairNumber("8%") == "8%")
    }

    @Test func mergedCellsAreSplit() {
        #expect(splitMergedCells("484.08M5.47") == ["484.08M", "5.47"])
        #expect(splitMergedCells("28.39M") == ["28.39M"])
    }

    @Test func lookalikeSpellingsExchangeOneOrTwoDigits() {
        #expect(lookalikeSpellings("6572").contains("6672"))
        #expect(lookalikeSpellings("15.00").contains("13.00"))
        #expect(lookalikeSpellings("2.51").contains("2.61"))
        #expect(!lookalikeSpellings("2.44").contains("2.44"))
    }

    @Test func panelAmountsCarryTheirSuffix() {
        #expect(panelAmount("28.39M") == 28_390_000)
        #expect(panelAmount("0.00") == 0)
        // The larger units are held to a part in a million: the product is not exact.
        func near(_ text: String, _ value: Double) -> Bool { panelAmount(text).map { abs($0 / value - 1) < 1e-6 } ?? false }
        #expect(near("1.06Q", 1.06e18))
        #expect(near("1.12s", 1.12e21))
        #expect(near("4.14S", 4.14e24))
        #expect(near("1.10O", 1.10e27))
        #expect(panelAmount("Boss") == nil)
    }

    /// The suffixes are told apart by case (q and Q, s and S), so a letter in the wrong case is
    /// not a suffix: it was once passed, and the amount left unscaled.
    @Test func aSuffixInTheWrongCaseIsNotAnAmount() {
        #expect(panelAmount("6.04K") == 6040)
        #expect(panelAmount("6.04k") == nil)
        #expect(panelAmount("28.39m") == nil)
        #expect(panelAmount("1.06q") != panelAmount("1.06Q"))
        #expect(!rowIsWellFormed(["8%", "6.04k", "1.00", "0.00", "1000.00"]))
        #expect(rowIsWellFormed(["8%", "6.04K", "1.00q", "0.00s", "1000.00"]))
    }

    @Test func aRowIsFiveCellsAsThePanelWritesThem() {
        #expect(rowIsWellFormed(["8%", "28.39M", "1.00", "0.00", "1000.00"]))
        #expect(rowIsWellFormed(["1.33%", "4.41", "1.63", "1.00", "1.05"]))
        #expect(!rowIsWellFormed(["8%", "2839M", "1.00", "0.00", "1000.00"]))
        #expect(!rowIsWellFormed(["8", "28.39M", "1.00", "0.00", "1000.00"]))
        #expect(!rowIsWellFormed(["8%", "28.39M", "1.00", "0.00"]))
    }

    @Test func aCapturedAtBecomesAClock() {
        #expect(clock("2026-11-28T07-03-42") == "07:03:42")
        #expect(clock("2026-11-28T07-03-42-754") == "07:03:42.754")
    }

    @Test func activeEnemiesAndSpawnRateAreReadTogether() {
        #expect(activeAndSpawnRate(in: "56 (34)")?.rate == 34)
        #expect(activeAndSpawnRate(in: "4 (11)")?.active == 4)
        #expect(activeAndSpawnRate(in: "56") == nil)
    }
}

@Suite struct ReadingCheckTests {
    @Test func aGoodReadingIsComplete() {
        let reading = waveThree()
        #expect(reading.ordinaryChancesTotal == 100)
        #expect(reading.cellsAgree)
        #expect(reading.complete)
    }

    /// Chances with two decimals that total 100 do not always do so as doubles.
    @Test func chancesWithDecimalsThatTotalAHundredAreSeenTo() {
        var reading = waveThree()
        for (name, chance) in [("Basic", "51.46%"), ("Fast", "10.34%"), ("Tank", "11.68%"), ("Ranged", "19.78%"), ("Protector", "6.74%")] {
            reading.enemies[name]![0] = chance
        }
        #expect(reading.ordinaryChancesTotal == 100)
        reading.enemies["Basic"]![0] = "51.47%"
        #expect(reading.ordinaryChancesTotal != 100)
    }

    @Test func chancesThatDoNotTotalAHundredAreIncomplete() {
        var reading = waveThree()
        reading.enemies["Basic"]![0] = "95%"
        #expect(!reading.complete)
    }

    /// The panel rounds each chance: in the tournament of 2026-12-11 it wrote totals of 99 and
    /// 101. Those stand only when the chances were read the same way twice (`chancesRoundOff`).
    @Test func aTotalOffByRoundingStandsOnlyWhenReadTwice() {
        var reading = waveThree()
        reading.enemies["Basic"]![0] = "94%"
        #expect(reading.ordinaryChancesTotal == 101)
        #expect(!reading.complete)
        #expect(!reading.tableStands)
        reading.chancesRoundOff = true
        #expect(reading.complete)
        #expect(reading.tableStands)
        reading.enemies["Basic"]![0] = "92%"
        #expect(reading.complete)
    }

    /// Rounding moves five whole percents by 2 at most: a total further off is a misread, however
    /// many times it was read.
    @Test func aTotalBeyondRoundingIsIncompleteAnyway() {
        var reading = waveThree()
        reading.chancesRoundOff = true
        reading.enemies["Basic"]![0] = "96%"
        #expect(reading.ordinaryChancesTotal == 103)
        #expect(!reading.complete)
        reading.enemies["Basic"]![0] = "90%"
        #expect(!reading.complete)
    }

    @Test func aCellThatDisagreesWithItsRepeatsIsIncomplete() {
        var reading = waveThree()
        reading.enemies["Fast"]![1] = "4.47"
        #expect(!reading.cellsAgree)
        #expect(!reading.complete)
    }

    @Test func oneLookalikeDigitIsOutvotedByTheCellsThatRepeatIt() {
        var reading = waveThree()
        reading.enemies["Fast"]![1] = "4.47"
        reading.settleRepeatedCells()
        #expect(reading.enemies["Fast"]![1] == "4.41")
        #expect(reading.complete)
    }

    @Test func aCellFurtherOffIsLeftAlone() {
        var reading = waveThree()
        reading.enemies["Fast"]![1] = "9.99"
        reading.settleRepeatedCells()
        #expect(reading.enemies["Fast"]![1] == "9.99")
        #expect(!reading.complete)
    }

    @Test func aRayWhoseAttackIsTwiceBasicsIsComplete() {
        let reading = waveFifteenTwentyOne()
        #expect(reading.cellsAgree)
        #expect(reading.complete)
        // Every pair the run of 2026-12-07 19:21 recorded: the panel cuts both to two decimals.
        for (basic, ray) in [("1.82B", "3.65B"), ("1.83B", "3.67B"), ("1.84B", "3.68B"), ("1.84B", "3.69B"), ("1.85B", "3.71B"),
                             ("1.86B", "3.72B"), ("1.86B", "3.73B"), ("1.87B", "3.74B")] {
            var other = waveFifteenTwentyOne()
            for name in ["Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampire"] { other.enemies[name]![2] = basic }
            other.enemies["Ray"]![2] = ray
            #expect(other.cellsAgree, "\(basic) and \(ray)")
        }
    }

    /// Tier 7, wave 3715 of 2026-12-11, with "Boss health -71.0%, but boss speed +50%" taken at
    /// wave 3690: the Boss is 46.30 times Basic, which only the perk's own figure lets by.
    @Test func aBossUnderTheBossHealthPerkAgreesByThePerksOwnFigure() {
        var reading = Reading()
        reading.tier = 7
        reading.panelWave = 3715
        reading.enemies = [
            "Basic": ["40%", "256.79q", "50.33B", "3.96", "1.05"], "Fast": ["20%", "256.79q", "50.33B", "15.44", "1.05"],
            "Tank": ["19%", "1.28Q", "50.33B", "2.38", "5.10"], "Ranged": ["17%", "256.79q", "151.00B", "4.75", "1.05"],
            "Boss": ["0%", "11.89Q", "50.33B", "2.38", "13.00"], "Protector": ["4%", "154.07q", "50.33B", "1.58", "2.10"],
            "Vampire": ["21%", "513.59q", "50.33B", "1.58", "200.00"], "Scatter": ["21%", "513.59q", "25.16B", "2.38", "200.00"],
            "Ray": ["21%", "256.79q", "100.67B", "1.58", "500.00"], "Saboteur": ["0%", "5.13Q", "0.00", "8.32", "1000.00"],
            "Commander": ["0%", "5.13Q", "0.00", "0.79", "1000.00"], "Overcharge": ["0%", "5.13Q", "500.92", "0.79", "1000.00"],
        ]
        #expect(!reading.cellsAgree(bossHealthKept: nil))
        let kept = bossHealthKept(in: ["x1.60 Cash Bonus", "Boss health -71.0%, but boss speed +50%"])
        #expect(kept.map { abs($0 - 0.29) < 1e-9 } == true)
        #expect(reading.cellsAgree(bossHealthKept: kept))
        // A Boss misread by a digit is still not let by.
        reading.enemies["Boss"]![1] = "11.39Q"
        #expect(!reading.cellsAgree(bossHealthKept: kept))
        // No such perk listed, or a figure the perk cannot have.
        #expect(bossHealthKept(in: ["x1.60 Damage", "Bounce Shot +2"]) == nil)
        #expect(bossHealthKept(in: ["Boss health -7.10%, but boss speed +50%"]) == nil)
        #expect(bossHealthKept(in: ["Boss health 70.3%, but boss speed +50%"]).map { abs($0 - 0.297) < 1e-9 } == true)
    }

    /// Wave 2493 of 2026-12-20 11:59, under "Boss health -72.4%": Basic is written "1.00Q", which is
    /// anything up to 1.01Q, and 160 x 0.276 of 1.00Q is a percent and more off the Boss's own figure.
    @Test func aBossUnderThePerkIsHeldToWhatTheWrittenFiguresCanStandFor() {
        var reading = Reading()
        reading.tier = 7
        reading.panelWave = 2493
        reading.enemies = [
            "Basic": ["40%", "1.00Q", "50.33B", "3.96", "1.05"], "Fast": ["20%", "1.00Q", "50.33B", "15.44", "1.05"],
            "Tank": ["19%", "5.04Q", "50.33B", "2.38", "5.10"], "Ranged": ["17%", "1.00Q", "151.00B", "4.75", "1.05"],
            "Boss": ["0%", "44.53Q", "50.33B", "2.38", "13.00"], "Protector": ["4%", "605.02q", "50.33B", "1.58", "2.10"],
            "Vampire": ["21%", "2.01Q", "50.33B", "1.58", "200.00"], "Scatter": ["21%", "2.01Q", "25.16B", "2.38", "200.00"],
            "Ray": ["21%", "1.00Q", "100.67B", "1.58", "500.00"], "Saboteur": ["0%", "20.16Q", "0.00", "8.32", "1000.00"],
            "Commander": ["0%", "20.16Q", "0.00", "0.79", "1000.00"], "Overcharge": ["0%", "20.16Q", "500.92", "0.79", "1000.00"],
        ]
        #expect(reading.cellsAgree(bossHealthKept: 1 - 0.724))
        reading.enemies["Boss"]![1] = "45.53Q"
        #expect(!reading.cellsAgree(bossHealthKept: 1 - 0.724))
    }

    /// Wave 4753 of 2026-12-25 05:07, eight seconds after the Improve Trade-off Perks lab went from
    /// level 8 to 9: the list had said "Boss health -72.8%" and the Boss was now 42.97 times Basic,
    /// which is 160 x 0.2685. The panel is right, and the Boss alone does not fit.
    @Test func aBossThatNoLongerFitsItsPerkIsTheReadingsOnlyMisfit() {
        var reading = Reading()
        reading.tier = 7
        reading.panelWave = 4753
        (reading.activeEnemies, reading.spawnRate, reading.attackSkips, reading.healthSkips) = (28, 49, 1313, 1305)
        reading.enemies = [
            "Basic": ["36%", "12.35Q", "174.68B", "5.15", "1.84"], "Fast": ["21%", "12.35Q", "174.68B", "20.08", "1.84"],
            "Tank": ["20%", "61.76Q", "174.68B", "3.09", "8.94"], "Ranged": ["19%", "12.35Q", "524.06B", "6.18", "1.84"],
            "Boss": ["0%", "530.64Q", "174.68B", "3.09", "22.79"], "Protector": ["4%", "7.41Q", "174.68B", "2.06", "3.68"],
            "Vampire": ["33%", "24.70Q", "174.68B", "2.06", "350.60"], "Scatter": ["33%", "24.70Q", "87.34B", "3.09", "350.60"],
            "Ray": ["33%", "12.35Q", "349.37B", "2.06", "876.50"], "Saboteur": ["0%", "247.04Q", "0.00", "10.82", "1753.00"],
            "Commander": ["0%", "247.04Q", "0.00", "1.03", "1753.00"], "Overcharge": ["0%", "247.04Q", "469.93", "1.03", "1753.00"],
        ]
        let before = bossHealthKept(in: ["Boss health - 72.8%, but boss speed +50%"]), after = bossHealthKept(in: ["Boss health - 73.1%, but boss speed +50%"])
        #expect(!reading.complete(bossHealthKept: before))
        #expect(reading.bossAloneMisfits(bossHealthKept: before))
        // By the figure the list gave six minutes later, it is complete and no misfit.
        #expect(reading.complete(bossHealthKept: after))
        #expect(!reading.bossAloneMisfits(bossHealthKept: after))
        // A reading wrong somewhere else as well is not the Boss's alone.
        reading.enemies["Tank"]![1] = "61.26Q"
        #expect(!reading.bossAloneMisfits(bossHealthKept: before))
    }

    /// Waves 2650 (battle 3) and 441 (battle 4) of the run of 2026-12-31 11:50, the first after the
    /// Boss health perk in each: 5.3 times Basic, by -73.5%.
    @Test func aBossUnderThePerkOfAnotherBattlesListAgrees() {
        let figure = bossHealthKept(in: ["Boss health - 73.5%, but boss speed +50%"])
        for (basic, tank, boss, part, twice, twenty) in [("3.10q", "15.50q", "16.44q", "1.86q", "6.20q", "62.03q"), ("2.80B", "14.00B", "14.84B", "1.68B", "5.60B", "56.01B")] {
            var reading = waveUnderTheBossPerk4744()
            for name in ["Basic", "Fast", "Ranged", "Ray"] { reading.enemies[name]![1] = basic }
            for name in ["Vampire", "Scatter"] { reading.enemies[name]![1] = twice }
            for name in ["Saboteur", "Commander", "Overcharge"] { reading.enemies[name]![1] = twenty }
            (reading.enemies["Tank"]![1], reading.enemies["Boss"]![1], reading.enemies["Protector"]![1]) = (tank, boss, part)
            #expect(!reading.complete(bossHealthKept: nil))
            #expect(reading.complete(bossHealthKept: figure), "\(boss)")
            // A digit misread in the Boss's cell is still seen.
            reading.enemies["Boss"]![1] = boss.replacingOccurrences(of: "4.84", with: "4.34").replacingOccurrences(of: "6.44", with: "5.44")
            #expect(!reading.complete(bossHealthKept: figure))
        }
    }

    /// In 14 rows of 2026-12-14 to 2026-12-20 the bar read 777 at wave 414 and 8862 at wave 2911.
    @Test func aBarWaveFarFromThePanelsIsNotTaken() {
        var reading = waveThree()
        reading.panelWave = 414
        reading.headerWave = 777
        reading.dropFarBar()
        #expect(reading.headerWave == nil && !reading.stale)
        // The battle a wave or three on, behind the panel, is what the bar is read for.
        reading.headerWave = 417
        reading.dropFarBar()
        #expect(reading.headerWave == 417)
    }

    @Test func aRayWhoseAttackIsNeitherBasicsNorTwiceItIsIncomplete() {
        var reading = waveFifteenTwentyOne()
        reading.enemies["Ray"]![2] = "3.15B"
        #expect(!reading.cellsAgree)
        reading.enemies["Ray"]![2] = "3.75M"
        #expect(!reading.cellsAgree)
        reading.enemies["Ray"]![2] = "1.87B"
        #expect(reading.cellsAgree)
        var early = waveThree()
        early.enemies["Ray"]![2] = "1.68"
        #expect(!early.cellsAgree)
    }

    @Test func aSlipInAnotherRowsAttackIsOutvotedBesideARayAtTwice() {
        var reading = waveFifteenTwentyOne()
        // A 7 read as a 1.
        reading.enemies["Tank"]![2] = "1.81B"
        #expect(!reading.cellsAgree)
        reading.settleRepeatedCells()
        #expect(reading.enemies["Tank"]![2] == "1.87B")
        #expect(reading.enemies["Ray"]![2] == "3.75B")
        #expect(reading.complete)
    }

    @Test func massIsPinnedBySaboteurMass() {
        var reading = waveThree()
        reading.enemies["Boss"]![4] = "15.00"
        reading.settleRepeatedCells()
        #expect(reading.enemies["Boss"]![4] == "13.00")
    }

    @Test func aMissingCounterIsIncomplete() {
        var reading = waveThree()
        reading.healthSkips = nil
        #expect(!reading.complete)
    }

    @Test func theSignatureLeavesTheBossOut() {
        var boss = waveThree()
        boss.enemies["Boss"]![0] = "100%"
        #expect(boss.signature == waveThree().signature)
        var rate = waveThree()
        rate.spawnRate = 12
        #expect(rate.signature != waveThree().signature)
    }
}

@Suite struct VoteTests {
    @Test func threeReadingsThatAgreeSettleEverything() {
        let result = voted([waveThree(), waveThree(), waveThree()], firstPass: true)
        #expect(result.unsettled.isEmpty)
        #expect(result.complete)
    }

    @Test func onTheFirstPassOneDissentLeavesTheCellUnsettled() {
        var odd = waveThree()
        odd.enemies["Tank"]![1] = "22.69"
        let result = voted([waveThree(), odd, waveThree()], firstPass: true)
        #expect(result.unsettled == ["Tank health"])
        #expect(result.enemies["Tank"]![1] == "22.09")
    }

    @Test func afterwardsThreeOfFiveSettleIt() {
        var odd = waveThree()
        odd.enemies["Tank"]![1] = "22.69"
        let result = voted([waveThree(), odd, waveThree(), odd, waveThree()], firstPass: false)
        #expect(result.unsettled.isEmpty)
        #expect(result.enemies["Tank"]![1] == "22.09")
    }

    @Test func moreVotesSettleACellOnWhatMostOfThemSay() {
        // The first reading has three votes, and is not what most say.
        #expect(agreedCell(["22.69", "22.69", "22.69", "22.09", "22.09", "22.09", "22.09", "22.09"]) == "22.09")
        #expect(agreedCell(["22.09", "22.09", "22.09", "22.69"]) == "22.09")
        #expect(agreedCell(["22.09", "22.69", "22.09", "22.69", "22.09", "22.69"]) == nil)
        #expect(agreedCell(["22.09", "22.09", "22.69"]) == nil)
        #expect(agreedCell([]) == nil)
    }

    @Test func aRowNoReadingGotWholeKeepsTheFirstAttempt() {
        var broken = waveThree()
        broken.enemies["Ray"] = ["0%", "441", "1.63", "0.40", "500.00"]
        let result = voted([broken, broken, broken], firstPass: true)
        #expect(result.enemies["Ray"]! == ["0%", "441", "1.63", "0.40", "500.00"])
        #expect(!result.complete)
    }
}

@Suite struct StatsCheckTests {
    func stats(total: String, basic: String, scatters: String = "0") -> StatsReading {
        var reading = StatsReading()
        reading.tier = 1
        reading.wave = 10
        for name in statNames { reading.texts[name] = "0" }
        reading.texts["Total Enemies"] = total
        reading.texts["Basic"] = basic
        reading.texts["Scatters"] = scatters
        return reading
    }

    @Test func theTypeRowsAndTheTotalGiveTheUntypedEnemies() {
        #expect(stats(total: "33", basic: "33").untyped == 0)
        #expect(stats(total: "61", basic: "32", scatters: "1").untyped == 28)
    }

    @Test func anAbbreviatedRowHasNoExactGap() {
        var reading = stats(total: "33", basic: "33")
        reading.texts["Summoned Enemies"] = "1.12K"
        #expect(reading.untyped == 0)
        reading.texts["Basic"] = "1.31M"
        #expect(reading.untyped == nil)
    }

    /// Rows the game abbreviates are held to their last digit, not to a hundredth of the total.
    @Test func abbreviatedRowsAreHeldToTheirLastDigit() {
        #expect(lastDigit(of: "4329") == 0)
        #expect(lastDigit(of: "1.31M") == 10_000)
        #expect(lastDigit(of: "1.5K") == 100)
        #expect(lastDigit(of: "12K") == 1000)
        #expect(stats(total: "1.31M", basic: "1.31M").complete)
        #expect(stats(total: "1.31M", basic: "1.30M").complete)
        // Out by a hundredth of the total, which is a hundred of its last digit.
        #expect(!stats(total: "131.00M", basic: "130.00M").complete)
        #expect(!stats(total: "1.31M", basic: "1.28M").complete)
        // One abbreviated row among whole numbers: its last digit is all the slack there is.
        #expect(stats(total: "1.31M", basic: "1305000").complete)
        #expect(!stats(total: "1.31M", basic: "1290000").complete)
    }

    @Test func aMissingRowIsIncomplete() {
        var reading = stats(total: "33", basic: "33")
        reading.texts["Rays"] = nil
        #expect(!reading.complete)
    }

    /// The untyped enemies move during a battle, and a reading is asked whether it is complete
    /// after they have: the answer is the one it had when it was read.
    @Test func aReadingStaysCompleteWhenTheUntypedEnemiesMoveAfterwards() {
        // The reading carries the figure it was judged against, and answers from that alone.
        let plain = stats(total: "33", basic: "33")
        var gapped = stats(total: "61", basic: "32", scatters: "1")
        #expect(plain.complete)
        #expect(!gapped.complete)
        gapped.untypedAllowed = 28
        #expect(gapped.complete)
        var moved = plain
        moved.untypedAllowed = 28
        #expect(!moved.complete)
    }

    /// The STATS lane as far as the untyped enemies go: each look is judged against the gap
    /// allowed, and one that adds up becomes the last accepted reading.
    final class Lane {
        var gap = UntypedGap()
        var last: StatsReading? = nil
        var looks = 0

        /// A look at `wave`: the type rows add up to `rows`, of which `scatters` are Scatters, and
        /// the total stands `untyped` above them. Whether the reading was complete.
        func look(wave: Int, rows: Int, scatters: Int, untyped: Int, tier: Int = 1) -> Bool {
            var reading = StatsReading()
            reading.tier = tier
            reading.wave = wave
            for name in statNames { reading.texts[name] = "0" }
            reading.texts["Basic"] = String(rows - scatters)
            reading.texts["Scatters"] = String(scatters)
            reading.texts["Total Enemies"] = String(rows + untyped)
            looks += 1
            reading.untypedAllowed = gap.allowance(for: reading, after: last, look: looks)
            guard reading.complete else { return false }
            gap.accepted(reading, after: last)
            last = reading
            return true
        }
    }

    /// A lane some way into a battle: two Scatters destroyed, 56 untyped enemies.
    func laneWithTwoScatters() -> Lane {
        let lane = Lane()
        #expect(lane.look(wave: 800, rows: 1000, scatters: 0, untyped: 0))
        #expect(!lane.look(wave: 824, rows: 1100, scatters: 1, untyped: 26))
        #expect(lane.look(wave: 824, rows: 1101, scatters: 1, untyped: 26))
        #expect(!lane.look(wave: 862, rows: 1200, scatters: 2, untyped: 56))
        #expect(lane.look(wave: 862, rows: 1201, scatters: 2, untyped: 56))
        #expect(lane.gap.allowed == 56)
        return lane
    }

    /// The gap rises in the reading where the Scatters row rose, once a second look agrees.
    @Test func theUntypedEnemiesRiseWithTheScattersRow() {
        let lane = Lane()
        #expect(lane.look(wave: 10, rows: 100, scatters: 0, untyped: 0))
        // One look is not enough, and the same screenshot looked at twice is one look.
        #expect(!lane.look(wave: 11, rows: 140, scatters: 1, untyped: 28))
        #expect(lane.gap.allowed == 0)
        #expect(lane.look(wave: 11, rows: 143, scatters: 1, untyped: 28))
        #expect(lane.gap.allowed == 28)
        #expect(lane.look(wave: 12, rows: 180, scatters: 1, untyped: 28))
    }

    /// A Scatter does not always add 28: 26 and 30 have been measured.
    @Test(arguments: [26, 28, 30])
    func aScatterAddsAboutThirtyUntypedEnemies(_ added: Int) {
        let lane = laneWithTwoScatters()
        #expect(!lane.look(wave: 900, rows: 1300, scatters: 3, untyped: 56 + added))
        #expect(lane.look(wave: 900, rows: 1302, scatters: 3, untyped: 56 + added))
        #expect(lane.gap.allowed == Double(56 + added))
    }

    /// The run of 2026-12-01: the Scatters row went 2 to 3 at wave 1003 with the gap still 56,
    /// and the gap went to 86 at wave 1004.
    @Test func theUntypedEnemiesRiseAWaveAfterTheScattersRow() {
        let lane = laneWithTwoScatters()
        #expect(lane.look(wave: 1002, rows: 126_356, scatters: 2, untyped: 56))
        #expect(lane.look(wave: 1003, rows: 126_441, scatters: 3, untyped: 56))
        #expect(!lane.look(wave: 1004, rows: 126_656, scatters: 3, untyped: 86))
        #expect(lane.look(wave: 1004, rows: 126_660, scatters: 3, untyped: 86))
        #expect(lane.gap.allowed == 86)
        for wave in 1005...1022 { #expect(lane.look(wave: wave, rows: 126_660 + (wave - 1004) * 150, scatters: 3, untyped: 86)) }
    }

    /// A late rise that takes many looks to confirm is still taken, and so is one that comes
    /// many waves after its Scatter: a split may be destroyed long after the Scatter was.
    @Test func aLateRiseIsTakenHoweverLongItTakes() {
        let lane = laneWithTwoScatters()
        #expect(lane.look(wave: 1003, rows: 126_441, scatters: 3, untyped: 56))
        // A wave's only look each time, and every other one misread: no two in a row agree.
        for wave in 1004...1012 { #expect(!lane.look(wave: wave, rows: 126_656 + wave, scatters: 3, untyped: wave % 2 == 0 ? 80 : 88)) }
        #expect(lane.look(wave: 1013, rows: 128_000, scatters: 3, untyped: 80))
        #expect(lane.look(wave: 1014, rows: 128_150, scatters: 3, untyped: 80))
        for wave in 1015...1040 { #expect(lane.look(wave: wave, rows: 128_150 + wave, scatters: 3, untyped: 80)) }
        // The splits still about are destroyed in steps, long afterwards.
        #expect(!lane.look(wave: 1041, rows: 140_000, scatters: 3, untyped: 84))
        #expect(lane.look(wave: 1041, rows: 140_004, scatters: 3, untyped: 84))
        #expect(!lane.look(wave: 1042, rows: 140_100, scatters: 3, untyped: 86))
        #expect(lane.look(wave: 1043, rows: 140_200, scatters: 3, untyped: 86))
        #expect(lane.gap.allowed == 86)
    }

    /// A gap above what the Scatters row allows is a misread digit, however many looks show it;
    /// and the readings after it are judged as before.
    @Test func aGapThatMovesWithNoScatterToAccountForItIsRefused() {
        // No Scatter at all: no gap.
        let fresh = Lane()
        #expect(fresh.look(wave: 10, rows: 100, scatters: 0, untyped: 0))
        for wave in 11...15 { #expect(!fresh.look(wave: wave, rows: 100 + wave, scatters: 0, untyped: 28)) }
        #expect(fresh.gap.allowed == 0)
        #expect(fresh.look(wave: 16, rows: 200, scatters: 0, untyped: 0))
        // Two Scatters leave sixty splits at most: 86 needs a third.
        let lane = laneWithTwoScatters()
        for wave in 863...870 { #expect(lane.look(wave: wave, rows: 1201 + wave, scatters: 2, untyped: 56)) }
        for wave in 871...875 { #expect(!lane.look(wave: wave, rows: 3000 + wave, scatters: 2, untyped: 86)) }
        #expect(lane.gap.allowed == 56)
        #expect(lane.look(wave: 876, rows: 4000, scatters: 2, untyped: 56))
    }

    /// A Scatter splits four times, into two each time.
    @Test func aScatterLeavesThirtySplits() {
        #expect(UntypedGap.splitsPerScatter == 30)
        let lane = Lane()
        #expect(lane.look(wave: 10, rows: 100, scatters: 0, untyped: 0))
        #expect(!lane.look(wave: 11, rows: 140, scatters: 1, untyped: 31))
        #expect(!lane.look(wave: 11, rows: 141, scatters: 1, untyped: 31))
        #expect(lane.gap.allowed == 0)
    }

    /// The gap never falls within a battle, and does not rise by more than Scatters could add.
    @Test func theGapNeitherFallsNorJumps() {
        let lane = laneWithTwoScatters()
        #expect(!lane.look(wave: 900, rows: 1300, scatters: 3, untyped: 26))
        #expect(!lane.look(wave: 900, rows: 1301, scatters: 3, untyped: 26))
        #expect(lane.gap.allowed == 56)
        // A hundred more for one Scatter is a misread hundreds digit.
        #expect(!lane.look(wave: 901, rows: 1400, scatters: 3, untyped: 156))
        #expect(!lane.look(wave: 901, rows: 1402, scatters: 3, untyped: 156))
        #expect(lane.gap.allowed == 56)
        // Two Scatters between looks add twice as much.
        #expect(!lane.look(wave: 902, rows: 1500, scatters: 4, untyped: 114))
        #expect(lane.look(wave: 902, rows: 1503, scatters: 4, untyped: 114))
    }

    /// What is learned from a reading with one row missing waits until a Scatter's splits are gone.
    @Test func aScatterDestroyedLatelyIsRemembered() {
        let lane = laneWithTwoScatters()
        func next(_ wave: Int, scatters: String = "2") -> StatsReading {
            var reading = StatsReading()
            reading.tier = 1
            reading.wave = wave
            reading.texts["Scatters"] = scatters
            return reading
        }
        #expect(lane.gap.scatterLately(in: next(863), after: lane.last))
        for wave in 863...866 { #expect(lane.look(wave: wave, rows: 1201 + wave, scatters: 2, untyped: 56)) }
        #expect(!lane.gap.scatterLately(in: next(867), after: lane.last))
        #expect(lane.gap.scatterLately(in: next(867, scatters: "3"), after: lane.last))
    }

    /// A new battle starts the untyped enemies again.
    @Test func aNewBattleStartsTheUntypedEnemiesAgain() {
        let lane = laneWithTwoScatters()
        #expect(lane.look(wave: 1, rows: 12, scatters: 0, untyped: 0))
        #expect(lane.gap.allowed == 0)
        #expect(!lane.look(wave: 2, rows: 30, scatters: 0, untyped: 56))
    }

    /// And takes a gap as any does, with no complete count of it yet: its first count may have a Scatter in it.
    @Test func aNewBattlesFirstCountMayHaveAGap() {
        for tier in [1, 9] {
            let lane = laneWithTwoScatters()
            #expect(!lane.look(wave: 100, rows: 900, scatters: 1, untyped: 30, tier: tier))
            #expect(lane.look(wave: 100, rows: 902, scatters: 1, untyped: 30, tier: tier))
            #expect(lane.gap.allowed == 30)
            // Nor does the last battle's gap come into it.
            let low = laneWithTwoScatters()
            #expect(!low.look(wave: 100, rows: 900, scatters: 2, untyped: 56, tier: tier))
        }
    }


    @Test func ofTwoFailedAttemptsTheOneWithATitleOrMoreRowsGoesBack() {
        func attempt(rows: Int, wave: Int? = nil) -> StatsReading {
            var reading = StatsReading()
            reading.wave = wave
            for name in statNames.prefix(rows) { reading.texts[name] = "0" }
            return reading
        }
        // No title read by either: more rows wins, whichever came first.
        #expect(betterAttempt(attempt(rows: 9), than: attempt(rows: 3)))
        #expect(!betterAttempt(attempt(rows: 3), than: attempt(rows: 9)))
        #expect(!betterAttempt(attempt(rows: 3), than: attempt(rows: 3)))
        #expect(betterAttempt(attempt(rows: 3, wave: 10), than: attempt(rows: 9)))
        #expect(!betterAttempt(attempt(rows: 9), than: attempt(rows: 3, wave: 10)))
    }

    @Test func aDrawingWithTiedLabelsIsNotKept() {
        #expect(settledLabel(["8": 1, "B": 1], least: 1) == nil)
        #expect(settledLabel(["8": 3, "B": 1], least: 2) == "8")
        #expect(settledLabel(["8": 1], least: 2) == nil)
        #expect(settledLabel(["8": 1], least: 1) == "8")
        #expect(settledLabel([:], least: 1) == nil)
    }

    /// The recogniser reads the STATS title once and took a 3 for a 5: wave 183's count went to
    /// wave 185, inside the two waves allowed, and wave 183 had none.
    @Test func theTitleSpelledFromItsDrawingsIsTakenOverTheRecognisers() {
        let title = statsTitle(byGlyph: (1, 183), read: (1, 185), expecting: (1, 183))
        #expect(title?.tier == 1 && title?.wave == 183)
        // With no drawing-by-drawing title, the recogniser's stands as before.
        #expect(statsTitle(byGlyph: nil, read: (1, 184), expecting: (1, 183))?.wave == 184)
        #expect(statsTitle(byGlyph: nil, read: (1, 184), expecting: nil)?.wave == 184)
        #expect(statsTitle(byGlyph: nil, read: nil, expecting: (1, 183)) == nil)
    }

    @Test func aTitleThatIsNotTheWaveExpectedOrTheTwoAfterIsMisread() {
        #expect(statsTitle(byGlyph: nil, read: (1, 186), expecting: (1, 183)) == nil)
        #expect(statsTitle(byGlyph: nil, read: (1, 182), expecting: (1, 183)) == nil)
        #expect(statsTitle(byGlyph: nil, read: (2, 183), expecting: (1, 183)) == nil)
        // The spelled title is held to the same waves, and the recogniser's is not put in its place.
        #expect(statsTitle(byGlyph: (1, 188), read: (1, 183), expecting: (1, 183)) == nil)
        #expect(statsTitle(byGlyph: (1, 185), read: (1, 183), expecting: (1, 183))?.wave == 185)
    }

    @Test func countsAreRepaired() {
        #expect(repairCount("1,O24") == "1024")
        #expect(repairCount("l7") == "17")
        #expect(repairCount("1.00K") == "1.00K")
    }
}

/// What the run of 2026-11-30T09-32-00 met: the recogniser failing for every request from wave
/// 147 on, which the tool took for the STATS list having been scrolled away.
extension SharedStateTests {
@Suite struct RecogniserFailureTests {
    struct Down: Error {}
    static let blank: CGImage = {
        let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }()
    static let word = Word(text: "Basic", box: CGRect(x: 0.1, y: 0.5, width: 0.1, height: 0.02))

    @Test func aFailedRequestIsNotAnEmptyScreen() {
        let failing = Recogniser { _, _, _, _ in throw Down() }
        #expect(failing.words(Self.blank, region: nil, level: .accurate) == nil)
        #expect(failing.failure != nil)
        let empty = Recogniser { _, _, _, _ in [] }
        #expect(empty.words(Self.blank, region: nil, level: .accurate)?.isEmpty == true)
        #expect(empty.failure == nil)
    }

    @Test func aFailureIsForgottenWhenARequestWorksAgain() {
        let one = Recogniser { _, _, _, _ in throw Down() }
        _ = one.words(Self.blank, region: nil, level: .accurate)
        #expect(one.failure != nil)
        one.replace { _, _, _, _ in [Self.word] }
        #expect(one.words(Self.blank, region: nil, level: .accurate)?.count == 1)
        #expect(one.failure == nil)
    }

    @Test func aFailingRecogniserLeavesTheReadingToTheLayout() throws {
        let words = Self.sectionWords()
        statsLayout = try #require(StatsLayout(width: 64, height: 64, title: Array(words.prefix(5)), words: words))
        recogniser.replace { _, _, _, _ in throw Down() }
        defer { recogniser.replace(); statsLayout = nil }
        let reading = readStats(Self.blank)
        #expect(reading.fromLayout)
        // A blank picture has no counts: unread.
        #expect(reading.unread && !reading.complete)
        // A layout from a screenshot of another size is not used.
        statsLayout = StatsLayout(width: 1284, height: 1902, title: Array(words.prefix(5)), words: words)
        #expect(!readStats(Self.blank).fromLayout)
    }

    /// A count whose point the recogniser lost ("2675K" for "26.75K") is no form the tab writes:
    /// not taken. Taken, it stood as the last count and every later one seemed to have fallen.
    @Test func aCountInNoFormTheTabWritesIsNotTaken() {
        var words = [Word(text: "Tier 7 - Wave 3077", box: CGRect(x: 0.3, y: 0.83, width: 0.4, height: 0.03))]
        for (index, name) in statNames.enumerated() {
            let y = 0.7 - Double(index) * 0.03
            words.append(Word(text: name, box: CGRect(x: 0.18, y: y, width: 0.2, height: 0.02)))
            words.append(Word(text: name == "Summoned Enemies" ? "2675K" : "1", box: CGRect(x: 0.75, y: y, width: 0.08, height: 0.02)))
        }
        let shown = words
        recogniser.replace { _, _, _, _ in shown }
        statsLayout = nil
        defer { recogniser.replace() }
        let reading = readStats(Self.blank)
        #expect(reading.texts["Basic"] == "1")
        #expect(reading.texts["Summoned Enemies"] != "2675K")
        #expect(!reading.complete)
    }

    @Test func anOutageIsTimedFromItsFirstFailure() {
        let one = Recogniser { _, _, _, _ in throw Down() }
        #expect(one.failingSince == nil)
        _ = one.words(Self.blank, region: nil, level: .accurate)
        let since = one.failingSince
        #expect(since != nil)
        _ = one.words(Self.blank, region: nil, level: .accurate)
        #expect(one.failingSince == since)
        one.replace { _, _, _, _ in [Self.word] }
        _ = one.words(Self.blank, region: nil, level: .accurate)
        #expect(one.failingSince == nil)
    }

    /// Words for the Total Enemies section: the title, and each row's label down the left.
    static func sectionWords(title: [String] = ["Tier", "7", "-", "Wave", "312"]) -> [Word] {
        let titleWords = title.enumerated().map { Word(text: $0.element, box: CGRect(x: 0.35 + Double($0.offset) * 0.06, y: 0.83, width: 0.05, height: 0.025)) }
        let labels = statNames.enumerated().map { Word(text: $0.element, box: CGRect(x: 0.18, y: 0.66 - Double($0.offset) * 0.028, width: 0.15, height: 0.017)) }
        // The section's heading, centred above the rows: the row is the "Total Enemies" further left.
        return titleWords + labels + [Word(text: "Total Enemies", box: CGRect(x: 0.4, y: 0.7, width: 0.2, height: 0.02))]
    }

    @Test func aLayoutIsTheTitleAndEveryRowsLabelAndNoText() throws {
        let words = Self.sectionWords()
        let layout = try #require(StatsLayout(width: 64, height: 64, title: Array(words.prefix(5)), words: words))
        #expect(layout.labels.map { $0.text } == statNames)
        #expect(layout.labels.first?.box.minX == 0.18)
        // Without a title, or with a row's label missing, there is nothing to read the rows by.
        #expect(StatsLayout(width: 64, height: 64, title: [], words: words) == nil)
        #expect(StatsLayout(width: 64, height: 64, title: Array(words.prefix(5)), words: words.filter { $0.text != "Saboteur" }) == nil)
    }

}
}

@Suite struct GlyphShapeTests {
    @Test func aShapeSurvivesItsEncoding() throws {
        let json = #"{"ink":"a5c","rows":3,"width":4}"#
        let shape = try JSONDecoder().decode(GlyphShape.self, from: Data(json.utf8))
        #expect(shape.ink == [1, 0, 1, 0, 0, 1, 0, 1, 1, 1, 0, 0])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(data: try encoder.encode(shape), encoding: .utf8) == json)
    }

    @Test func theNearestTemplateIsTheOneWithTheSamePixels() throws {
        let one = try JSONDecoder().decode(GlyphShape.self, from: Data(#"{"ink":"f00f","rows":4,"width":4}"#.utf8))
        let other = try JSONDecoder().decode(GlyphShape.self, from: Data(#"{"ink":"0ff0","rows":4,"width":4}"#.utf8))
        let index = indexed([GlyphTemplate(character: "a", shape: one, samples: 1), GlyphTemplate(character: "b", shape: other, samples: 1)])
        let match = nearest(one, in: index)
        #expect(match.character == "a")
        #expect(match.distance == 0)
        #expect(match.margin > glyphMinMargin)
    }
}

@Suite struct DisplayTests {
    @Test func bucketsKeepTheirFirstWaveAndTheMean() {
        let series = (1...10).map { (wave: $0, value: Double($0)) }
        let two = buckets(series, into: 2)
        #expect(two.map { $0.wave } == [1, 6])
        #expect(two.map { $0.value } == [3, 8])
        #expect(buckets(series, into: 20).count == 10)
    }

    @Test func figuresAreWrittenShort() {
        #expect(percent(12) == "12")
        #expect(percent(0.5) == "0.5")
        #expect(grouped(22479) == "22,479")
        #expect(grouped(999) == "999")
        #expect(grouped(1_000_000) == "1,000,000")
    }

    @Test func aChanceKeepsBothItsDecimals() {
        // The panel writes "1.33%": a step to 1.34 must not read "1.3→1.3".
        #expect(percent(1.33) == "1.33")
        #expect(percent(1.34) == "1.34")
        #expect(percent(1.5) == "1.5")
        #expect(percent(100) == "100")
        #expect(percent(.infinity) == "?")
    }

    @Test func aFigureBelowNoughtIsGroupedAfterItsSign() {
        #expect(grouped(-123) == "-123")
        #expect(grouped(-1234) == "-1,234")
        #expect(grouped(-123456) == "-123,456")
        #expect(grouped(0) == "0")
        #expect(grouped(.nan) == "?")
        #expect(grouped(1e30) == "?")
    }

    @Test func logLinesAreToldApart() {
        #expect(LogLine.kind(of: "04:19:28  T1 W    3 │ B 93 F  5") == .wave)
        #expect(LogLine.kind(of: "          · W2 STATS read by vote: Basic, Fast") == .vote)
        #expect(LogLine.kind(of: "          + the matcher learned 1 new STATS drawing: 2") == .learned)
        #expect(LogLine.kind(of: "01:59:43  ! no window owned by \"The Tower\" is on screen") == .warning)
        #expect(LogLine.kind(of: "          ✗ STATS incomplete read  enemies ?") == .problem)
        #expect(LogLine.kind(of: "Getting ready…") == .note)
    }

    @Test func colourIsStripped() {
        #expect(stripColor("\u{1B}[1;36mT1\u{1B}[0m W3") == "T1 W3")
    }
}

/// The STATS reader with the recogniser failing, against kept screenshots: when
/// TOWER_FIXTURES_ROOT names the folder of runs (they are a player's own game and are not in the
/// repository). Read in a compiled build, as GlyphAccuracyTests are:
///
///   TOWER_FIXTURES_ROOT=$PWD/out swift test -c release -Xswiftc -enable-testing --filter SavedStatsLayoutTests
extension SharedStateTests {
@Suite struct SavedStatsLayoutTests {
    struct Down: Error {}
    static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

    /// A run's kept STATS screenshots in the order they were taken, each with its stats.csv row.
    static func kept(_ run: String) -> [(path: String, row: [String: String])] {
        guard let root = root, let csv = try? String(contentsOfFile: "\(root)/\(run)/stats.csv", encoding: .utf8) else { return [] }
        let lines = csv.split(whereSeparator: \.isNewline).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        guard let header = lines.first else { return [] }
        return lines.dropFirst().compactMap { cells in
            let row = Dictionary(zip(header, cells), uniquingKeysWith: { first, _ in first })
            guard let file = row["file"], FileManager.default.fileExists(atPath: "\(root)/\(run)/\(file)") else { return nil }
            return ("\(root)/\(run)/\(file)", row)
        }
    }

    /// The reader as a run starts it: nothing remembered, the recogniser working.
    static func fresh() {
        lastStats = nil
        statsGap = UntypedGap()
        statsLayout = nil
        recogniser.replace()
    }

    /// Reads `path` as the STATS lane does, keeping a complete reading as the last one. A run
    /// looks about eight times a wave, and takes a new figure for the battle's untyped enemies (a
    /// Scatter's splits) once two looks agree on it: a reading that falls short is looked at again.
    static func read(_ path: String) -> StatsReading? {
        guard let image = loadImage(path) else { return nil }
        var reading = readStats(image)
        if !reading.complete { reading = readStats(image) }
        if reading.complete { lastStats = reading }
        return reading
    }

    @Test(.enabled(if: root != nil)) func countsReadByLayoutAreTheCountsTheRecogniserRead() throws {
        // Tier 1 to wave 1004: the title gains a digit at 1000 and is still found where it was.
        let shots = Self.kept("2026-12-01T12-22-53").filter { $0.row["complete"] == "yes" }
        guard shots.count > 30 else { return }
        Self.fresh()
        defer { Self.fresh() }
        let start = shots.count - 26
        let first = try #require(Self.read(shots[start].path))
        #expect(first.complete && !first.fromLayout && statsLayout != nil)
        recogniser.replace { _, _, _, _ in throw Down() }
        var crossed = false
        for shot in shots[(start + 1)...] {
            let reading = try #require(Self.read(shot.path))
            #expect(reading.fromLayout && reading.complete, "\(shot.path)")
            #expect(reading.wave == shot.row["wave"].flatMap { Int($0) }, "\(shot.path)")
            for name in statNames {
                #expect(reading.texts[name] == shot.row[name.replacingOccurrences(of: " ", with: "")], "\(name) in \(shot.path)")
            }
            if (first.wave ?? 0) < 1000, (reading.wave ?? 0) >= 1000 { crossed = true }
        }
        #expect(crossed)
    }

    /// A screenshot taken with the list where the last complete reading left it (the same trip,
    /// no drag since) is read with no request to the recogniser, and says what the recogniser's
    /// reading said, the other sections' rows too. After a drag the recogniser is asked again.
    @Test(.enabled(if: root != nil)) func aScreenshotOfTheSameMomentIsReadWithoutTheRecogniser() throws {
        final class Asked: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            func one() { lock.lock(); count += 1; lock.unlock() }
            var times: Int { lock.lock(); defer { lock.unlock() }; return count }
        }
        let shots = Self.kept("2026-12-04T04-41-49").filter { $0.row["complete"] == "yes" }
        guard shots.count > 20 else { return }
        Self.fresh()
        defer { Self.fresh() }
        let moment = StatsMoment(trip: 1, moves: 0)
        func read(_ image: CGImage, at moment: StatsMoment) -> StatsReading {
            var reading = readStats(image, moment: moment)
            if !reading.complete { reading = readStats(image, moment: moment) }
            if reading.complete { lastStats = reading }
            return reading
        }
        // The first screenshot whose counts the glyphs settle by themselves.
        var found: (image: CGImage, reading: StatsReading, index: Int)? = nil
        for (index, shot) in shots.prefix(12).enumerated() {
            Self.fresh()
            guard let image = loadImage(shot.path) else { continue }
            let reading = read(image, at: moment)
            if reading.complete, reading.voteRows.isEmpty { found = (image, reading, index); break }
        }
        let first = try #require(found)
        #expect(statsLayout?.moment == moment)
        let asked = Asked()
        recogniser.replace { image, region, level, onCPU in
            asked.one()
            return try visionWords(image, region: region, level: level, onCPU: onCPU)
        }
        let again = readStats(first.image, moment: moment)
        #expect(asked.times == 0)
        #expect(again.complete && again.texts == first.reading.texts && again.wave == first.reading.wave && again.more == first.reading.more)
        // The driver has dragged since: where the rows are is no longer known.
        let moved = read(first.image, at: StatsMoment(trip: 1, moves: 1))
        #expect(asked.times > 0 && moved.complete && moved.texts == first.reading.texts)
        // The waves that follow, each read as of the moment of the last: by glyph alone or not,
        // the counts are the ones the run wrote.
        for shot in shots[(first.index + 1)...].prefix(12) {
            let image = try #require(loadImage(shot.path))
            let reading = read(image, at: StatsMoment(trip: 1, moves: 1))
            #expect(reading.complete && reading.wave == shot.row["wave"].flatMap { Int($0) }, "\(shot.path)")
            for name in statNames {
                #expect(reading.texts[name] == shot.row[name.replacingOccurrences(of: " ", with: "")], "\(name) in \(shot.path)")
            }
        }
    }

    /// The runs whose recogniser stopped: the STATS screenshots it could not read are kept, with
    /// no wave in stats.csv. Read by layout, from the last screenshot the recogniser did read (or,
    /// when the run kept none, from the first of them read with the recogniser working now), every
    /// one is complete, and the counts and waves rise.
    @Test(.enabled(if: root != nil), arguments: ["2026-11-30T16-38-40", "2026-12-01T17-31-07", "2026-12-02T13-34-27"])
    func theWavesAnOutageLostAreReadByLayout(run: String) throws {
        let shots = Self.kept(run)
        let good = shots.lastIndex { $0.row["complete"] == "yes" }
        let lost = shots[((good ?? -1) + 1)...].filter { ($0.row["wave"] ?? "").isEmpty }
        guard lost.count > 5 else { return }
        Self.fresh()
        defer { Self.fresh() }
        let base = good.map { shots[$0].path } ?? lost.first!.path
        #expect(try #require(Self.read(base)).complete)
        recogniser.replace { _, _, _, _ in throw Down() }
        var byLayout: [(path: String, reading: StatsReading)] = []
        for shot in (good == nil ? lost.dropFirst() : lost[...]) {
            let before = lastStats
            let reading = try #require(Self.read(shot.path))
            #expect(reading.fromLayout && reading.complete, "\(shot.path)")
            if let before = before, reading.complete {
                #expect((reading.wave ?? 0) >= (before.wave ?? 0), "\(shot.path)")
                #expect((reading.value("Total Enemies") ?? 0) >= (before.value("Total Enemies") ?? 0), "\(shot.path)")
            }
            byLayout.append((shot.path, reading))
        }
        // And what the layout read is what the recogniser, working, finds (every fourth one).
        Self.fresh()
        for (index, item) in byLayout.enumerated() where index % 4 == 0 {
            guard let again = Self.read(item.path) else { continue }
            if again.complete {
                #expect(again.texts == item.reading.texts && again.wave == item.reading.wave, "\(item.path)")
            }
        }
    }
}
}

extension SharedStateTests {
@Suite struct BattleMemoryTests {
    /// What a battle's first WAVE INFO says: tier 7, wave 1, no level skipped yet.
    private func firstWave() -> Reading {
        var reading = Reading()
        reading.tier = 7
        reading.panelWave = 1
        reading.attackSkips = 0
        reading.healthSkips = 0
        return reading
    }

    @Test func aNewBattlesFirstWaveIsNotTakenForAMisreadOfTheLastBattlesWave() {
        defer { readerMemory.forget() }
        readerMemory.forget()
        let battle = readerMemory.battle
        lastSeen = (tier: 7, wave: 6, attackSkips: 0, healthSkips: 0)
        // In the same battle, a 1 after a 6 can only be a misread 7.
        var same = firstWave()
        same.settleBySequence()
        #expect(same.panelWave == 7)
        // The same battle again changes nothing.
        readerMemory.enter(battle: battle)
        #expect(lastSeen != nil)
        // The next battle's screenshots carry on from nothing the last one left.
        readerMemory.enter(battle: battle + 1)
        #expect(lastSeen == nil && lastBasicHealth == nil)
        var next = firstWave()
        next.settleBySequence()
        #expect(next.panelWave == 1)
    }
}
}
