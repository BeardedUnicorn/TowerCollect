// A visit to the upgrade panel: when the cash may call one, the order its buys are made in, and
// how far the list is moved for a card.

import Foundation
import Testing
@testable import towercollect

@Suite struct CashVisitTests {
    @Test func visitsByTheCashAreAtLeastThreeWavesShownApart() {
        let every = cashVisitEvery(option: 3)
        #expect(every == 3)
        #expect(cashVisitAllowed(shown: 40, lastVisitTrip: nil, every: 3))
        #expect(!cashVisitAllowed(shown: 42, lastVisitTrip: 40, every: 3))
        #expect(cashVisitAllowed(shown: 43, lastVisitTrip: 40, every: 3))
        // --upgrade-every 0: no visits by the cash, only when the export is written.
        #expect(cashVisitEvery(option: 0) == nil)
    }

    /// A preset's everyWaves counts wave numbers, as the replay does: under Wave Skip a tournament
    /// shows one wave number in ten, and 50 waves shown would be 500 wave numbers.
    @Test func everyWavesCountsWaveNumbersNotWavesShown() {
        // Last visit at wave 100, trip 10; five waves shown since, ten wave numbers apart.
        #expect(cashVisitAllowed(shown: 15, lastVisitTrip: 10, every: 3, wave: 150, lastVisitWave: 100, everyWaves: 50))
        #expect(!cashVisitAllowed(shown: 14, lastVisitTrip: 10, every: 3, wave: 140, lastVisitWave: 100, everyWaves: 50))
        // A smaller everyWaves does not bring visits nearer than --upgrade-every.
        #expect(!cashVisitAllowed(shown: 12, lastVisitTrip: 10, every: 3, wave: 120, lastVisitWave: 100, everyWaves: 1))
        // The first visit of a battle waits for neither.
        #expect(cashVisitAllowed(shown: 1, lastVisitTrip: nil, every: 3, wave: 10, lastVisitWave: nil, everyWaves: 50))
    }
}

@Suite struct VisitOrderTests {
    func buy(_ tab: UpgradeTab, _ index: Int, _ name: String, levels: Int = 10, aim: Int = 100) -> PlannedBuy {
        PlannedBuy(key: UpgradeKey(tab: tab, index: index), name: name, levels: levels, cost: 1, fromLevel: 0, fromGained: 0, aim: aim)
    }

    @Test func theTabOnShowGoesFirstThenTheOthersEachInTheOrderOfItsCards() {
        let plan = [buy(.attack, 4, "Range"), buy(.defense, 0, "Health"), buy(.attack, 0, "Damage"), buy(.utility, 2, "Interest"), buy(.defense, 3, "Defense %")]
        let order = visitOrder(plan, startingOn: .defense, taps: 300).map(\.name)
        #expect(order == ["Health", "Defense %", "Damage", "Range", "Interest"])
    }

    @Test func buysOfOneStatKeepTheirOrder() {
        let plan = [buy(.defense, 0, "Health", aim: 100), buy(.attack, 0, "Damage"), buy(.defense, 0, "Health", aim: 200)]
        let order = visitOrder(plan, startingOn: .attack, taps: 300)
        #expect(order.map(\.name) == ["Damage", "Health", "Health"])
        #expect(order.map(\.aim) == [100, 100, 200])
    }

    @Test func aPlanTheTapsWouldNotCoverKeepsThePresetsOrder() {
        let plan = [buy(.utility, 2, "Interest", levels: 200), buy(.attack, 0, "Damage", levels: 200)]
        #expect(visitOrder(plan, startingOn: .attack, taps: 300).map(\.name) == ["Interest", "Damage"])
    }

    // At x10 and x100 the same two buys are four taps.
    @Test func levelsBoughtByTheHundredAreCountedByTheirTaps() {
        let plan = [buy(.utility, 2, "Interest", levels: 200), buy(.attack, 0, "Damage", levels: 200)]
        #expect(visitOrder(plan, startingOn: .attack, taps: 300, steps: true).map(\.name) == ["Damage", "Interest"])
        #expect(visitOrder(plan, startingOn: .attack, taps: 3, steps: true).map(\.name) == ["Interest", "Damage"])
    }

    @Test func theOrderSpendsWhatThePlanDoes() {
        let plan = [buy(.attack, 4, "Range", levels: 7), buy(.defense, 0, "Health", levels: 11), buy(.attack, 0, "Damage", levels: 13)]
        let order = visitOrder(plan, startingOn: .utility, taps: 300)
        #expect(order.reduce(0) { $0 + $1.levels } == 31)
        #expect(Set(order.map(\.name)) == Set(plan.map(\.name)))
    }
}

@Suite struct UpgradeListTests {
    // On a window 1284 × 1902: Damage and Attack Speed at 0.71 down, Critical Chance and Critical
    // Factor at 0.82, Range and Damage / Meter at 0.92 (rows 0.105 apart).
    let showing: [(index: Int, down: Double)] = [(0, 0.71), (1, 0.71), (2, 0.815), (3, 0.815), (4, 0.92), (5, 0.92)]

    @Test func theListIsMovedByTheRowsBetweenTheCardAndTheMiddleOfThoseShowing() throws {
        // Row 6 (cards 12, 13) is five rows below row 1, the middle of rows 0 to 2.
        let distance = try #require(upgradeListDistance(to: 12, showing: showing))
        #expect(abs(distance - 5 * 0.105) < 0.001)
        let back = try #require(upgradeListDistance(to: 0, showing: [(8, 0.71), (10, 0.815), (12, 0.92)]))
        #expect(back < 0)
    }

    @Test func oneRowShowingSaysNothingOfTheSpacing() {
        #expect(upgradeListDistance(to: 12, showing: [(0, 0.71), (1, 0.71)]) == nil)
    }
}

@Suite struct CashSurelyTests {
    @Test func theCashIsTakenAtTheLeastTheScreenCouldMean() {
        // "$3.85M" is anything from 3.85M to just under 3.86M: a price written the same may be more.
        #expect(abs(cashSurely(3_850_000) - 3_840_000) < 1)
        #expect(abs(cashSurely(129_700_000) - 129_690_000) < 1)
        #expect(cashSurely(375) == 375)
    }
}

@Suite struct CardMissTests {
    /// A stat not unlocked has no card: with the tab's list read to its end and the card never
    /// found this battle, it is not looked for again.
    @Test func aCardNeverFoundOnATabReadToItsEndIsGivenUpAtOnce() {
        #expect(CardMiss.givenUp(listSearched: true, foundBefore: false, misses: 1))
    }

    /// Enemy Health Level Skip was bought at wave 22 and not found at wave 25 (Tier 14,
    /// 2026-12-08 01:03): it was dropped for the battle. A card found before is looked for again.
    @Test func aCardFoundBeforeInTheBattleIsLookedForAgain() {
        #expect(!CardMiss.givenUp(listSearched: true, foundBefore: true, misses: 1))
        #expect(!CardMiss.givenUp(listSearched: true, foundBefore: true, misses: 2))
    }

    /// A search that never read the tab's list says nothing of the card, found before or not.
    @Test func aTabThatWasNotReadSaysNothingOfTheCard() {
        #expect(!CardMiss.givenUp(listSearched: false, foundBefore: false, misses: 1))
        #expect(!CardMiss.givenUp(listSearched: false, foundBefore: true, misses: 2))
    }

    /// Three misses in a row and the stat is given up, however they came: a visit is the game paused.
    @Test func threeMissesInARowGiveTheStatUp() {
        #expect(CardMiss.givenUp(listSearched: false, foundBefore: false, misses: 3))
        #expect(CardMiss.givenUp(listSearched: true, foundBefore: true, misses: 3))
    }
}
