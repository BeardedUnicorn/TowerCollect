// The coin multiplier beside the Tier / Wave tile, and the All Coins Bonuses pop-up it opens.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// A word as the recogniser gives it: its middle `across` and `down` from the top left, in fractions.
private func word(_ text: String, across: Double, down: Double, width: Double = 0.08, height: Double = 0.016) -> Word {
    Word(text: text, box: CGRect(x: across - width / 2, y: 1 - down - height / 2, width: width, height: height))
}

@Suite struct CoinMultiplierTests {
    @Test func theMultiplierBesideTheTileIsRead() throws {
        let read = try #require(coinMultiplierIn([word("x194.25", across: 0.45, down: 0.548), word("Wave 5", across: 0.582, down: 0.568)]))
        #expect(read.text == "x194.25")
        #expect(read.value == 194.25)
        // The coin drawn before it, read into the word; a Cyrillic х; a comma for the point.
        #expect(coinMultiplierIn([word("@ x194.25", across: 0.44, down: 0.548)])?.value == 194.25)
        #expect(coinMultiplierIn([word("х223.91", across: 0.45, down: 0.55)])?.text == "x223.91")
        #expect(coinMultiplierIn([word("x74,92", across: 0.45, down: 0.55)])?.value == 74.92)
    }

    @Test func theMultiplierReadIntoOneWordWithTheRegenerationIsPlacedByItsOwnPart() throws {
        // As two kept pictures were read on 2026-12-15 (macOS 27.3): the word is 0.280 to 0.482 across and its
        // middle is the coin's side of the regeneration, not the multiplier's.
        for text in ["3.49K/s (C) x194.11", "2.45K/s (C) ×194.11"] {
            let read = try #require(coinMultiplierIn([word(text, across: 0.381, down: 0.549, width: 0.202)]))
            #expect(read.text == "x194.11" && read.value == 194.11)
            // What is tapped to open All Coins Bonuses is the multiplier: its ink is 0.415 to 0.482.
            #expect(abs(read.word.box.midX - 0.4485) < 0.01 && read.word.box.minX > 0.40)
        }
        // A figure of its form in a long word is still not it when its own part stands elsewhere.
        #expect(coinMultiplierIn([word("x194.11 3.49K/s (C)", across: 0.45, down: 0.549, width: 0.30)]) == nil)
    }

    @Test func theOtherFiguresWrittenLikeItAreNot() {
        // The speed, a card's figure, the panel's x1, the main menu's total, an info pop-up's row.
        #expect(coinMultiplierIn([word("x5.0", across: 0.70, down: 0.505)]) == nil)
        #expect(coinMultiplierIn([word("x34.35", across: 0.78, down: 0.80)]) == nil)
        #expect(coinMultiplierIn([word("x1", across: 0.83, down: 0.637)]) == nil)
        #expect(coinMultiplierIn([word("x180.80", across: 0.52, down: 0.475)]) == nil)
        #expect(coinMultiplierIn([word("×1.96", across: 0.705, down: 0.653)]) == nil)
        // The speed's form in the multiplier's place is not the multiplier.
        #expect(coinMultiplierIn([word("x5.0", across: 0.45, down: 0.548)]) == nil)
    }

    @Test func aChangeIsBelievedOnTheSecondReading() {
        var watch = CoinMultiplierWatch()
        #expect(watch.take("x194.25", 194.25) == nil)
        #expect(watch.value == 194.25)
        #expect(watch.take("x194.25", 194.25) == nil)
        // A misreading once is not a change.
        #expect(watch.take("x194.26", 194.26) == nil)
        #expect(watch.take("x194.25", 194.25) == nil)
        #expect(watch.value == 194.25)
        #expect(watch.take("x242.81", 242.81) == nil)
        let change = watch.take("x242.81", 242.81)
        #expect(change?.from == "x194.25")
        #expect(change?.to == "x242.81")
        #expect(watch.value == 242.81)
        watch.newBattle()
        #expect(watch.value == nil)
    }
}

@Suite struct CoinBonusesReadTests {
    // The pop-up as the recogniser gave it on the run whose set-up opened it by mistake (2026-12-03):
    // rows of multipliers under the title, the total at the foot.
    private let popUp = [word("All Coins Bonuses", across: 0.5, down: 0.34, width: 0.3), word("Disable ads", across: 0.36, down: 0.405, width: 0.16),
                         word("x1.50", across: 0.685, down: 0.405), word("Starter pack", across: 0.365, down: 0.443, width: 0.17),
                         word("x2.00", across: 0.682, down: 0.443), word("Epic pack", across: 0.35, down: 0.481, width: 0.13),
                         word("Inactive", across: 0.68, down: 0.481, width: 0.11), word("Total bonus", across: 0.36, down: 0.782, width: 0.16),
                         word("x190.91", across: 0.67, down: 0.782)]

    @Test func eachRowIsItsLabelAndItsFigureTopToBottom() throws {
        let read = try #require(CoinBonusesRead(popUp))
        #expect(read.rows == [.init(label: "Disable ads", value: "x1.50"), .init(label: "Starter pack", value: "x2.00"),
                              .init(label: "Epic pack", value: "Inactive")])
        #expect(read.total == "x190.91")
        #expect(read.rows[0].multiplier == 1.5)
        #expect(read.rows[2].multiplier == nil)
        #expect(read.text == "Disable ads x1.50, Starter pack x2.00, Epic pack Inactive = x190.91")
    }

    @Test func withoutItsTitleItIsNotThePopUp() {
        #expect(CoinBonusesRead(Array(popUp.dropFirst())) == nil)
    }

    @Test func whatIsRecordedIsTheRowsAsWrittenAndTheTotal() throws {
        let fields = try #require(CoinBonusesRead(popUp)).fields
        #expect((fields["rows"] as? [[String: String]])?.first == ["label": "Disable ads", "value": "x1.50"])
        #expect(fields["total"] as? String == "x190.91")
    }
}

/// The kept picture, through the recogniser in use (which other tests replace).
extension SharedStateTests {
@Suite struct SavedCoinMultiplierTests {
    // The battle screen behind the upgrade panel, paused at Tier 7 wave 1283 on the run of
    // 2026-12-05 06:47 (Tests/Fixtures/upgrade-panel-greyed-health.png).
    @Test func theKeptBattleScreensMultiplierIsRead() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/upgrade-panel-greyed-health.png").path
        let image = try #require(loadImage(path))
        #expect(coinMultiplierIn(recognise(image))?.text == "x194.11")
    }
}
}
