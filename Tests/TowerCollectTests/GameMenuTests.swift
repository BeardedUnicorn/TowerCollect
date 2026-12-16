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
        // Nor with the menu's own button beside it: the title is in the middle.
        XCTAssertNil(surrenderButton(in: words([("Surrender", 0.361, 0.424), ("END ROUND", 0.912, 0.564)])))
    }

    func testTheButtonIsFoundUnderItsOtherNameAndWhereverTheColumnEnds() throws {
        // A battle's first waves, as kept by the two ends that failed: 2026-12-13 at wave 1, and
        // 2026-12-15 with a tournament open, whose trophy puts the button a row lower.
        for (name, down) in [("game-menu-end-round", 0.381), ("game-menu-end-round-tournament", 0.434)] {
            let image = try XCTUnwrap(loadImage("\(testFixtures)/\(name).png"))
            let read = recognise(image)
            let button = try XCTUnwrap(exitBattleButton(in: read), name)
            XCTAssertTrue(saysEndRound(button), name)
            XCTAssertEqual(1 - button.box.midY, down, accuracy: 0.01, name)
            XCTAssertNil(surrenderButton(in: read), name)
            XCTAssertNil(exitBoxClose(in: read), name)
        }
    }

    func testABoxUnderEitherNameHasItsSurrender() {
        // (END ROUND's own box asks otherwise, below; one with a Surrender would be taken too.)
        let box = words([("Surrender", 0.361, 0.424), ("What would you like to do?", 0.502, 0.522), ("END ROUND", 0.500, 0.571)])
        XCTAssertNil(exitBattleButton(in: box))
        XCTAssertEqual(surrenderButton(in: box)?.text, "Surrender")
        XCTAssertNotNil(exitBoxClose(in: box))
        XCTAssertFalse(saysEndRound(words([("EXIT BATTLE", 0.912, 0.564)])[0]))
    }

    func testEndRoundsBoxIsAnsweredOnlyWhenItAsksToEndTheRound() throws {
        // The box as it was kept on 2026-12-16 06:58, at wave 1, when nothing on it was known.
        let read = recognise(try XCTUnwrap(loadImage("\(testFixtures)/game-menu-end-round-box.png")))
        let box = try XCTUnwrap(endRoundBox(in: read))
        XCTAssertEqual(box.yes.box.midX, 0.639, accuracy: 0.02)
        XCTAssertEqual(box.no.box.midX, 0.360, accuracy: 0.02)
        XCTAssertEqual(1 - box.yes.box.midY, 0.588, accuracy: 0.02)
        XCTAssertTrue(exitBoxOpen(read))
        XCTAssertNil(surrenderButton(in: read))
        // Without its title, with another question, or with an answer missing, it is not that box.
        let said = [("END ROUND", 0.5, 0.585), ("Are you sure you want to end the", 0.5, 0.538), ("round?", 0.5, 0.512), ("No", 0.36, 0.412), ("Yes", 0.639, 0.412)]
        XCTAssertNotNil(endRoundBox(in: words(said)))
        for gone in [0, 1, 3, 4] {
            var less = said
            less.remove(at: gone)
            XCTAssertNil(endRoundBox(in: words(less)), said[gone].0)
        }
        XCTAssertNil(endRoundBox(in: words([("END ROUND", 0.5, 0.585), ("Are you sure you want to spend 50 gems?", 0.5, 0.538), ("No", 0.36, 0.412), ("Yes", 0.639, 0.412)])))
        XCTAssertNil(endRoundBox(in: words([("EXIT BATTLE", 0.5, 0.585)] + said.dropFirst())))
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

    func testTheDissonantBoxIsReadByItsBoost() {
        let menu = words([("Dissonant Run", 0.501, 0.115), ("BATTLE", 0.502, 0.183), ("Dissonant boosts", 0.501, 0.288), ("Tier 7", 0.502, 0.421)])
        XCTAssertEqual(dissonantButton(in: menu)?.text, "Dissonant Run")
        XCTAssertNil(dissonantBoostLine(in: menu))
        XCTAssertNil(dissonantBattleButton(in: menu))
        func box(_ boost: String) -> [Word] {
            words([("BATTLE", 0.500, 0.211), (boost, 0.500, 0.285), ("Dissonant Boost", 0.501, 0.310), ("Weapons", 0.611, 0.358), ("Utility", 0.389, 0.366),
                   ("Ultimate", 0.612, 0.379), ("Attack", 0.388, 0.472), ("Defense", 0.611, 0.472), ("Choose an upgrade tab to be disabled.", 0.500, 0.642),
                   ("Dissonant Run", 0.500, 0.689)])
        }
        XCTAssertNil(dissonantButton(in: box("Coins")))
        XCTAssertEqual(dissonantChoice(in: box("Coins")), .utility)
        XCTAssertEqual(dissonantChoice(in: box("Damage")), .attack)
        XCTAssertEqual(dissonantChoice(in: box("Health")), .defense)
        XCTAssertEqual(dissonantChoice(in: box("Ultimate Weapon Damage")), .weapons)
        XCTAssertEqual(dissonantBattleButton(in: box("Coins"))?.box.midY ?? 0, 0.211, accuracy: 0.001)
        XCTAssertNotNil(box("Coins").first { firstMatch(DissonantTab.weapons.word, in: $0.text) != nil })
    }

    func testTheExportSaysWhichTabADissonantRunGoesWithout() {
        func read(_ fields: [String: Any]) -> GameExport { parseGameExport(fields, path: "", writtenAt: Date()) }
        XCTAssertEqual(read(["DissonanceActive": true, "DissonanceSelected": 3]).dissonant, .utility)
        XCTAssertEqual(read(["DissonanceActive": true, "DissonanceSelected": 1]).dissonant, .attack)
        XCTAssertEqual(read(["DissonanceActive": true, "DissonanceSelected": 2]).dissonant, .defense)
        XCTAssertEqual(read(["DissonanceActive": true, "DissonanceSelected": 4]).dissonant, .weapons)
        // Not active: the tab last chosen is still written, and is not this battle's.
        let usual = read(["DissonanceActive": false, "DissonanceSelected": 3])
        XCTAssertNil(usual.dissonant)
        XCTAssertTrue(usual.saysDissonance)
        // The enum's zero is "none", not Attack; an export that does not say, says nothing.
        XCTAssertNil(read(["DissonanceActive": true, "DissonanceSelected": 0]).dissonant)
        XCTAssertFalse(read([:]).saysDissonance)
        XCTAssertEqual(DissonantTab.weapons.name, "Ultimate Weapons")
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
