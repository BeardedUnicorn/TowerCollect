// The letter of a total that only grows, settled by the total before it (RunningTotals.swift), on
// figures the runs of 2026-12-11 to 2026-12-22 really recorded.

import Testing
@testable import towercollect

@Suite struct RunningTotalsTests {
    func damage(_ text: String) -> [String: [String: String]] { ["Damage": ["Damage Dealt": text]] }

    // 2026-12-19 13:18: 880 figures of Damage had the "s" of 10^21 as a 5, and more as an "S".
    @Test func aLetterReadAsADigitIsTheOneTheTotalBeforeAllows() {
        var totals = RunningTotals()
        _ = totals.settle(damage("987.19Q"), battle: 1)
        let first = totals.settle(damage("1.005"), battle: 1)
        #expect(first.sections == damage("1.00s") && first.mended == ["Damage/Damage Dealt": "1.005"] && first.misread.isEmpty)
        #expect(totals.settle(damage("14.075"), battle: 1).sections == damage("14.07s"))
        #expect(totals.settle(damage("17.30S"), battle: 1).sections == damage("17.30s"))
        #expect(totals.settle(damage("21.14s"), battle: 1).mended.isEmpty)
    }

    @Test func aZeroIsWhicheverLetterFits() {
        var totals = RunningTotals()
        _ = totals.settle(damage("1.98q"), battle: 1)
        #expect(totals.settle(damage("2.470"), battle: 1).sections == damage("2.47q"))
        _ = totals.settle(damage("450.11Q"), battle: 1)
        #expect(totals.settle(damage("450.810"), battle: 1).sections == damage("450.81Q"))
    }

    @Test func aLetterNothingSettlesIsLeftUnread() {
        var totals = RunningTotals()
        // The first film of a battle met part way: nothing before it.
        let first = totals.settle(damage("62.895"), battle: 1)
        #expect(first.sections == damage("") && first.misread == ["Damage/Damage Dealt": "62.895"])
        // An "S" the recogniser gave may be either, and one spelled by glyph is what it is.
        #expect(totals.settle(damage("62.89S"), battle: 1).misread == ["Damage/Damage Dealt": "62.89S"])
        #expect(totals.settle(damage("62.89S"), battle: 1, sure: ["Damage/Damage Dealt"]).sections == damage("62.89S"))
        // No letter fits a total that would have fallen.
        _ = totals.settle(damage("5.00T"), battle: 2, sure: ["Damage/Damage Dealt"])
        #expect(totals.settle(damage("4.018"), battle: 2).sections == damage(""))
    }

    @Test func aNewBattleBeginsItsTotalsAgain() {
        var totals = RunningTotals()
        _ = totals.settle(damage("17.30s"), battle: 1)
        let next = totals.settle(damage("4.12K"), battle: 2)
        #expect(next.sections == damage("4.12K") && next.mended.isEmpty)
    }

    @Test func aRateIsNoTotalAndALongStepIsNotAMisreading() {
        var totals = RunningTotals()
        _ = totals.settle(["Battle Report": ["Coins Per Hour": "9.00q"], "Damage": ["Orbs": "2.15Q"]], battle: 1)
        // A rate falls; and Orbs may grow four hundredfold between two films fifty waves apart.
        let next = totals.settle(["Battle Report": ["Coins Per Hour": "8.00q"], "Damage": ["Orbs": "860.00Q"]], battle: 1)
        #expect(next.mended.isEmpty && next.misread.isEmpty)
    }

    // MARK: A finished run's, with both sides to hold a figure to

    @Test func aFinishedRunsTotalsAreSettledFromBothSides() {
        #expect(settledSeries(["14.075", "17.30S", "21.145", "26.02s"]).map(\.now) == ["14.07s", "17.30s", "21.14s", "26.02s"])
        #expect(settledSeries(["987.19Q", "1.005", "1.22S", "1.50s"]).map(\.now) == ["987.19Q", "1.00s", "1.22s", "1.50s"])
        // Right as they are.
        #expect(settledSeries(["2.15Q", "860.00Q", "1.02s"]).allSatisfy { $0.now == $0.was })
    }

    @Test func aFinishedRunsLetterNothingSettlesIsUnread() {
        // Alone, "2.470" may be q, Q or O.
        #expect(settledSeries(["2.470"]).map(\.now) == [nil])
        #expect(settledSeries(["2.470", "2.470"]).map(\.now) == [nil, nil])
        // A figure of another form is not this rule's to judge.
        #expect(settledSeries(["TM", "4.12K"]).map(\.now) == ["TM", "4.12K"])
    }
}
