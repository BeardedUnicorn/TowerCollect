import CoreGraphics
import XCTest
@testable import towercollect

/// The words of the screens as the game showed them on 2026-12-09 (middle x, middle y from the
/// bottom, as the recogniser gives them).
final class GameMenuTests: XCTestCase {
    private func words(_ said: [(String, Double, Double)]) -> [Word] {
        said.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) }
    }

    func testTheMenusExitButtonIsNotTheBoxsTitle() {
        let menu = words([("Wave 1386", 0.610, 0.432), ("×5.0", 0.699, 0.493), ("EXIT BATTLE", 0.912, 0.564), ("CLAIM", 0.205, 0.568)])
        XCTAssertEqual(exitBattleButton(in: menu)?.text, "EXIT BATTLE")
        XCTAssertNil(surrenderButton(in: menu))
        let box = words([("Surrender", 0.361, 0.424), ("Go Home", 0.640, 0.424), ("What would you like to do?", 0.502, 0.522), ("EXIT BATTLE", 0.500, 0.571), ("×", 0.773, 0.585)])
        XCTAssertNil(exitBattleButton(in: box))
        XCTAssertEqual(surrenderButton(in: box)?.text, "Surrender")
        XCTAssertNotNil(exitBoxClose(in: box))
    }

    func testSurrenderElsewhereIsNotTheBoxs() {
        XCTAssertNil(surrenderButton(in: words([("Surrender", 0.361, 0.424)])))
    }

    func testHomeIsOnlyTheEndedBoxs() {
        let ended = words([("HOME", 0.674, 0.251), ("RETRY", 0.326, 0.251), ("Wave 1391", 0.500, 0.685), ("GAME STATS", 0.500, 0.735)])
        XCTAssertEqual(homeButton(in: ended)?.text, "HOME")
        XCTAssertNil(homeButton(in: words([("HOME", 0.674, 0.251)])))
    }

    func testThePresetsAreTheRowAboveActive() {
        let cards = words([("INVENTORY", 0.500, 0.470), ("Berserker", 0.457, 0.649), ("17/17", 0.499, 0.683), ("ACTIVE", 0.499, 0.706),
                           ("Tournament", 0.500, 0.751), ("DISSONANT", 0.814, 0.751), ("DATA", 0.657, 0.751), ("Push", 0.185, 0.751), ("Farm", 0.342, 0.751),
                           ("CARD", 0.155, 0.813), ("x1", 0.426, 0.828), ("BUY NEW", 0.184, 0.841), ("CARDS", 0.088, 0.900)])
        XCTAssertEqual(cardPresetButtons(in: cards).map(\.text), ["Push", "Farm", "Tournament", "DATA", "DISSONANT"])
        XCTAssertEqual(cardPresetButton("dissonant", in: cards)?.text, "DISSONANT")
        XCTAssertNil(cardPresetButton("Milestones", in: cards))
        // Not the Cards screen: a list with ACTIVE in it and nothing else of the screen's.
        XCTAssertTrue(cardPresetButtons(in: words([("ACTIVE", 0.499, 0.706), ("Farm", 0.342, 0.751)])).isEmpty)
    }

    func testThePresetInUseHasAGreenEdge() throws {
        // Two buttons drawn as the game draws them: a blue edge, and the green of the one in use.
        let width = 400, height = 600
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.08, green: 0.07, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setLineWidth(4)
        context.setStrokeColor(CGColor(red: 0.6, green: 0.85, blue: 1, alpha: 1))
        context.stroke(CGRect(x: 20, y: 437, width: 160, height: 27))
        context.setStrokeColor(CGColor(red: 0.6, green: 0.9, blue: 0.2, alpha: 1))
        context.stroke(CGRect(x: 220, y: 437, width: 160, height: 27))
        let image = try XCTUnwrap(context.makeImage())
        let all = words([("Farm", 0.25, 0.751), ("DATA", 0.75, 0.751)])
        XCTAssertFalse(cardPresetChosen(all[0], in: image))
        XCTAssertTrue(cardPresetChosen(all[1], in: image))
    }
}
