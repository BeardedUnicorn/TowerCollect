// The cash and the coins at the top left: read from words, held to what came before, and put on
// the wave's row.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// A word as the recogniser gives it: its middle `across` and `down` from the top left, in fractions.
private func word(_ text: String, across: Double, down: Double, width: Double = 0.12, height: Double = 0.02) -> Word {
    Word(text: text, box: CGRect(x: across - width / 2, y: 1 - down - height / 2, width: width, height: height))
}

@Suite struct CashReadingTests {
    @Test func theCashAndTheCoinsAreReadFromTheirLines() {
        let words = [word("$ 1.17M", across: 0.11, down: 0.066), word("10.26B", across: 0.13, down: 0.105), word("22", across: 0.09, down: 0.142),
                     word("151 / 200", across: 0.5, down: 0.064)]
        #expect(cashIn(words)?.text == "$1.17M")
        #expect(cashIn(words)?.value == 1_170_000)
        #expect(coinsIn(words)?.text == "10.26B")
        #expect(coinsIn(words)?.value == 10_260_000_000)
    }

    @Test func strayMarksAroundAFigureAreLeftOut() {
        #expect(cashIn([word("•$ 5.09M", across: 0.1, down: 0.066)])?.value == 5_090_000)
        #expect(cashIn([word(">$ Z.32M", across: 0.1, down: 0.066)])?.value == 2_320_000)
        #expect(cashIn([word("$ 2.18M ®", across: 0.1, down: 0.066)])?.value == 2_180_000)
        #expect(cashIn([word("• $,18", across: 0.1, down: 0.066)])?.value == 18)
        // The coin's drawing read as a letter of its own, and a B read as ฿.
        #expect(coinsIn([word("@ 10.26B", across: 0.12, down: 0.105)])?.value == 10_260_000_000)
        #expect(coinsIn([word("6.01฿", across: 0.12, down: 0.105)])?.value == 6_010_000_000)
    }

    @Test func aFigureMisreadWhereADigitOrItsSuffixShouldBeIsSetAside() {
        // A first digit read as a letter, or lost before the point: not mended into another figure.
        #expect(cashIn([word("$S.09M", across: 0.1, down: 0.066)]) == nil)
        #expect(cashIn([word("$l.17M", across: 0.1, down: 0.066)]) == nil)
        #expect(cashIn([word("$.09M", across: 0.1, down: 0.066)]) == nil)
        // A suffix the game does not write, and decimals with no suffix. (A lowercase k is a K
        // read small, dimmed under the modal: "$ 646.60k" on the live run of 2026-12-05.)
        #expect(cashIn([word("$6.04x", across: 0.1, down: 0.066)]) == nil)
        #expect(cashIn([word("$ 646.60k", across: 0.1, down: 0.066)])?.value == 646_600)
        #expect(cashIn([word("$6.04", across: 0.1, down: 0.066)]) == nil)
        // A third decimal is not taken for a suffix here.
        #expect(cashIn([word("$2.449", across: 0.1, down: 0.066)]) == nil)
        #expect(coinsIn([word("10.26b", across: 0.12, down: 0.105)]) == nil)
        #expect(hudFigure("$ 375") == "375")
        #expect(hudFigure("$129.70M") == "129.70M")
    }

    @Test func theCoinDrawnBeforeTheCoinsIsNotPartOfThem() {
        // Read into the figure, the coin made 7.22B into 17.22B on the live run of 2026-12-05:
        // the word began where the coin is drawn.
        #expect(coinsIn([word("17.22B", across: 0.10, down: 0.105, width: 0.15)])?.value == 7_220_000_000)
        #expect(coinsIn([word("©7.24B", across: 0.10, down: 0.105, width: 0.15)])?.value == 7_240_000_000)
        // A figure that begins after the coin is the coins as read.
        #expect(coinsIn([word("17.22B", across: 0.13, down: 0.105)])?.value == 17_220_000_000)
    }

    @Test func aDollarSignOnItsOwnTakesTheFigureBesideIt() {
        let words = [word("$", across: 0.035, down: 0.066, width: 0.02), word("13.64K", across: 0.12, down: 0.066)]
        #expect(cashIn(words)?.value == 13_640)
    }

    @Test func theInterestThatFloatsUpOverTheCashIsNotTheCash() {
        let words = [word("+$5.00K", across: 0.16, down: 0.062), word("$ 348.33K", across: 0.11, down: 0.066)]
        #expect(cashIn(words)?.value == 348_330)
        #expect(cashIn([word("+$5.00K", across: 0.16, down: 0.062)]) == nil)
    }

    @Test func theInterestPaidUnderTheCashIsNotTheCash() {
        // Seen live on 2026-12-05: "Interest: $5.00K" under "$ 75.72M", on the cash's line.
        let words = [word("$ 75.72M", across: 0.11, down: 0.066), word("Interest: $5.00K", across: 0.13, down: 0.079)]
        #expect(cashIn(words)?.value == 75_720_000)
        #expect(cashIn([word("Interest: $5.00K", across: 0.13, down: 0.079)]) == nil)
        #expect(coinsIn(words + [word("7.18B", across: 0.12, down: 0.105)])?.value == 7_180_000_000)
        // Read as two words, or with "Interest:" lost, and the cash not read in that picture: the
        // crop lane took "$5.00K" for the cash three times on the run of 2026-12-05 06:47.
        #expect(cashIn([word("Interest:", across: 0.075, down: 0.079, width: 0.09), word("$5.00K", across: 0.18, down: 0.079, width: 0.07)]) == nil)
        #expect(cashIn([word("$5.00K", across: 0.18, down: 0.079, width: 0.07)]) == nil)
        // The upgrade panel's cash is read the same way: its own reader took any "$" word in the
        // top tenth of the window, and visits plan their buys from it.
        let panel = readUpgradePanel([word("Interest:", across: 0.075, down: 0.079, width: 0.09), word("$5.00K", across: 0.18, down: 0.079, width: 0.07)])
        #expect(panel.cash == nil)
        #expect(readUpgradePanel(words).cash == 75_720_000)
        #expect(cashIn([word("$ 75.72M", across: 0.11, down: 0.066), word("Interest:", across: 0.075, down: 0.079, width: 0.09),
                        word("$5.00K", across: 0.18, down: 0.079, width: 0.07)])?.value == 75_720_000)
        // The interest's figure read on its own, a little low: the coins are the leftmost figure
        // on the line under the cash.
        let low = [word("$ 75.72M", across: 0.11, down: 0.066), word("5.00K", across: 0.19, down: 0.092), word("7.18B", across: 0.12, down: 0.105)]
        #expect(coinsIn(low)?.value == 7_180_000_000)
    }

    @Test func aFigureElsewhereIsNotTheCash() {
        // An upgrade card's price, and the perk bar.
        #expect(cashIn([word("$ 92.67K", across: 0.78, down: 0.86), word("27 / 192", across: 0.5, down: 0.064)]) == nil)
        #expect(coinsIn([word("x194.11", across: 0.45, down: 0.55)]) == nil)
    }
}

@Suite struct CashTrackTests {
    @Test func theFirstReadingWaitsForASecond() {
        var track = FigureTrack(rises: false)
        #expect(track.take(("$1.17M", 1_170_000)) != nil)
        #expect(track.accepted == nil)
        #expect(track.take(("$1.17M", 1_170_000)) == nil)
        #expect(track.accepted?.value == 1_170_000)
    }

    @Test func aReadingNearTheLastCountsAtOnceAndOneFarOffWaits() {
        var track = FigureTrack(rises: false)
        _ = track.take(("$1.17M", 1_170_000))
        _ = track.take(("$1.17M", 1_170_000))
        // Interest and kills: a little more.
        #expect(track.take(("$1.25M", 1_250_000)) == nil)
        // A suffix misread: a thousand times more, once.
        #expect(track.take(("$1.25B", 1_250_000_000)) != nil)
        #expect(track.accepted?.value == 1_250_000)
        #expect(track.take(("$1.26M", 1_260_000)) == nil)
        // A purchase that spends most of it: lower, read twice, counts.
        #expect(track.take(("$120.00K", 120_000)) != nil)
        #expect(track.take(("$120.00K", 120_000)) == nil)
        #expect(track.accepted?.value == 120_000)
    }

    @Test func cashThatMovesAfterABuyCountsOnTwoReadingsThatAgree() {
        // 2026-12-05: $818.32K, then a buy, then $106.33K, $112.92K, $119.55K: no two the same.
        var track = FigureTrack(rises: false)
        _ = track.take(("$818.32K", 818_320))
        _ = track.take(("$818.32K", 818_320))
        #expect(track.take(("$106.33K", 106_330)) != nil)
        #expect(track.take(("$112.92K", 112_920)) == nil)
        #expect(track.accepted?.value == 112_920)
        // A misreading far off, then the true figure: the misreading never counts.
        #expect(track.take(("$112.92B", 112_920_000_000)) != nil)
        #expect(track.take(("$119.55K", 119_550)) == nil)
    }

    @Test func coinsThatFallOrJumpWaitForThreeReadingsRunning() {
        var track = FigureTrack(rises: true)
        _ = track.take(("10.26B", 10_260_000_000))
        _ = track.take(("10.26B", 10_260_000_000))
        #expect(track.take(("10.20B", 10_200_000_000)) != nil)
        #expect(track.accepted?.value == 10_260_000_000)
        #expect(track.take(("10.27B", 10_270_000_000)) == nil)
        // 7.22B read as 17.22B: more than a tenth up, so it waits; a misreading now and then
        // between true readings never counts.
        var coins = FigureTrack(rises: true)
        _ = coins.take(("7.22B", 7_220_000_000))
        _ = coins.take(("7.22B", 7_220_000_000))
        #expect(coins.take(("17.22B", 17_220_000_000)) != nil)
        #expect(coins.take(("7.22B", 7_220_000_000)) == nil)
        #expect(coins.take(("17.22B", 17_220_000_000)) != nil)
        #expect(coins.take(("17.22B", 17_220_000_000)) != nil)
        #expect(coins.accepted?.value == 7_220_000_000)
        // Three running: it counts.
        #expect(coins.take(("17.22B", 17_220_000_000)) == nil)
    }

    /// Wave 3058 of 2026-12-25 03:58, a reading a second: the coins drawn over for six seconds.
    @Test func coinsReadClippedThreeTimesRunningDoNotCount() {
        var coins = FigureTrack(rises: true)
        _ = coins.take(("74.06B", 74_060_000_000))
        _ = coins.take(("74.06B", 74_060_000_000))
        for clipped in [("4.07B", 4_070_000_000.0), ("74", 74), ("74", 74), ("74", 74), ("4.07B", 4_070_000_000)] {
            #expect(coins.take(clipped) != nil, "\(clipped.0)")
            #expect(coins.accepted?.value == 74_060_000_000)
        }
        // And the coins as they are again count at once: nothing has to be read three times to come back.
        #expect(coins.take(("74.07B", 74_070_000_000)) == nil)
        // 20.03B read as "0.03B", 2026-12-20 00:47.
        var others = FigureTrack(rises: true)
        _ = others.take(("20.03B", 20_030_000_000))
        _ = others.take(("20.03B", 20_030_000_000))
        for _ in 1...5 { #expect(others.take(("0.03B", 30_000_000)) != nil) }
        #expect(others.accepted?.value == 20_030_000_000)
    }

    /// Coins spent from the game's menus while a battle runs: they stay fallen, and count in the end.
    @Test func coinsThatStayASliverOfWhatTheyWereCountAfterTwentyReadings() {
        var coins = FigureTrack(rises: true)
        _ = coins.take(("74.06B", 74_060_000_000))
        _ = coins.take(("74.06B", 74_060_000_000))
        for reading in 1..<FigureTrack.sliverReadings { #expect(coins.take(("1.20B", 1_200_000_000)) != nil, "reading \(reading)") }
        #expect(coins.take(("1.20B", 1_200_000_000)) == nil)
        #expect(coins.accepted?.value == 1_200_000_000)
    }

    @Test func aNewBattleStartsTheFiguresAgain() {
        var track = CashTrack()
        let reading = HudReading(cash: ("$18", 18), coins: ("9.48B", 9_480_000_000), at: "t", reader: "crop")
        _ = track.take(reading)
        _ = track.take(reading)
        #expect(track.coins.accepted?.value == 9_480_000_000)
        track.newBattle()
        #expect(track.coins.accepted == nil && track.cash.accepted == nil)
    }
}

@Suite struct CashLogTests {
    @Test func aRowHasItsWavesLastFiguresAndTheCoinsGainedSinceTheRowBefore() {
        let log = CashLog()
        log.note(trip: 1, battle: 1, cash: ("$1.00M", 1_000_000), coins: ("10.00B", 10_000_000_000), at: "a", setAside: false)
        log.note(trip: 2, battle: 1, cash: ("$1.10M", 1_100_000), coins: ("10.10B", 10_100_000_000), at: "b", setAside: false)
        log.note(trip: 2, battle: 1, cash: ("$1.20M", 1_200_000), coins: ("10.20B", 10_200_000_000), at: "c", setAside: true)
        let first = log.take(1)
        #expect(first?["coinsGained"] == nil)
        let second = log.take(2)
        #expect(second?["cash"] as? String == "$1.20M")
        #expect(second?["looks"] as? Int == 2)
        #expect(second?["setAside"] as? Int == 1)
        #expect(second?["capturedAt"] as? String == "c")
        #expect(abs((second?["coinsGained"] as? Double ?? 0) - 200_000_000) < 1)
        // Coins put right after a misreading far below them: no gain is made of it.
        log.note(trip: 4, battle: 1, cash: nil, coins: ("10.20", 10.2), at: "e", setAside: false)
        _ = log.take(4)
        log.note(trip: 5, battle: 1, cash: nil, coins: ("10.30B", 10_300_000_000), at: "f", setAside: false)
        #expect(log.take(5)?["coinsGained"] == nil)
        // Another battle: no gain carried over from the last.
        log.note(trip: 3, battle: 2, cash: ("$18", 18), coins: ("10.21B", 10_210_000_000), at: "d", setAside: false)
        #expect(log.take(3)?["coinsGained"] == nil)
    }

    @Test func theRowsCashGoesIntoTheWaveTheDashboardIsGiven() {
        var wave = WaveRecord(tier: 5, wave: 160)
        takeCash(["cash": "$1.17M", "cashValue": 1_170_000.0, "coins": "10.26B", "coinsValue": 10_260_000_000.0], into: &wave)
        #expect(wave.cashText == "$1.17M" && wave.cash == 1_170_000)
        #expect(wave.coinsText == "10.26B" && wave.coins == 10_260_000_000)
    }
}

@MainActor @Suite struct CashDashboardTests {
    @Test func theThisWaveLineShowsTheCashAndCoinsWithoutUpgrades() {
        let model = CaptureModel()
        play(model, waves: 1...3)
        model.hud = LiveHud(cash: 1_170_000, cashText: "$1.17M", coins: 10_260_000_000, coinsText: "10.26B", cashAt: Date(), wave: 3)
        let panels = String(decoding: dashboardLine(model.dashPanels()), as: UTF8.self)
        #expect(panels.contains("$1.17M"))
        #expect(panels.contains("10.26B"))
    }
}
