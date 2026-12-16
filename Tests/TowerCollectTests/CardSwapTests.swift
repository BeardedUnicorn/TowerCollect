// A card swapped in the middle of a battle (CardSwap.swift): whether a boss is alive, read off kept
// pictures, and the way to the Cards screen and back, worked against a made-up game.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func blank() -> CGImage {
    CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

/// Words by their text and where their middle is (across, and UP from the bottom).
private func look(_ given: [(String, Double, Double)]) -> Look {
    Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: blank(),
         words: given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) })
}

private let battle = [("x0.0", 0.70, 0.495), ("Tier 5+", 0.58, 0.45), ("Wave 881", 0.582, 0.432), ("29.09B / 29.09B", 0.30, 0.417)]
private let menu = battle + [("EXIT BATTLE", 0.912, 0.564)]
private let cards = [("CARDS", 0.088, 0.9), ("BUY NEW", 0.184, 0.841), ("ACTIVE", 0.499, 0.706), ("17/17", 0.5, 0.683), ("INVENTORY", 0.5, 0.469)]

@Suite struct BossBarTests {
    private func shown(_ name: String) throws -> Bool {
        let image = try #require(loadImage("\(testFixtures)/\(name).png"))
        return bossBarShown(try #require(Pixels(image)))
    }

    /// A tournament's boss wave (2026-12-11, wave 872), and a farm's wave 2,831, where the boss of
    /// 2,830 was still alive.
    @Test(arguments: ["boss-bar/boss-tournament-872", "boss-bar/boss-past-its-wave-2831"])
    func theBossBarIsSeenWhileABossIsAliveItsOwnWaveOrAfter(name: String) throws {
        #expect(try shown(name))
    }

    @Test func underAPopUpTheBarIsDimmedAndNotSeen() throws {
        // A tournament's wave 30 with an upgrade's info over it, and a boss alive: the battle behind a
        // pop-up is dimmed. So no bar says nothing but on the battle screen with nothing over it.
        #expect(try !shown("upgrade-info-critical-chance"))
    }

    @Test(arguments: ["battle-panel-folded", "game-menu-end-round", "game-menu-end-round-tournament", "upgrade-panel-attack", "main-menu-no-battle",
                      "boss-bar/none-436", "boss-bar/none-most-cover"])
    func whereThereIsNoBossBarNoneIsSeen(name: String) throws {
        #expect(try !shown(name))
    }
}

extension SharedStateTests {
@Suite struct BattleCardsTests {
    @Test func theCardsScreenIsOpenedByTheColumnsIconOnce() {
        let run = withScriptedGame([look(menu), look(cards)], answering: true) { openBattleCards(from: look(menu)) }
        #expect(run.result.map { cardsHeading(in: $0.words) != nil } == true)
        #expect(run.taps.count == 1 && run.taps[0].purpose == .menu)
        #expect(abs((run.taps[0].across ?? 0) - MenuPlace.cards.fx) < 0.002 && abs((run.taps[0].down ?? 0) - MenuPlace.cards.fy) < 0.002)
    }

    @Test func nothingIsTappedWhereTheMenusColumnIsNotSeen() {
        let run = withScriptedGame([look(battle)]) { openBattleCards(from: look(battle)) }
        #expect(run.result == nil && run.taps.isEmpty)
    }

    @Test func theCardsScreenIsLeftByItsStripWhereItHasOne() {
        let strip = cards + [("Tap To Return To Game", 0.5, 0.048)]
        let run = withScriptedGame([look(strip), look(menu)], answering: true) { leaveBattleCards() }
        #expect(run.result.gone && run.result.by == .strip)
        #expect(run.taps.count == 1 && run.taps[0].down == 0.952)
    }

    @Test func aCardsScreenThatWillNotCloseIsGivenUpAndNoCardIsTapped() {
        let run = withScriptedGame([look(cards)]) { leaveBattleCards() }
        #expect(!run.result.gone)
        // The corner twice, in the bar along the top; nothing in the list.
        #expect(run.taps.count == 2 && run.taps.allSatisfy { ($0.down ?? 1) < 0.1 && $0.purpose == .close })
    }
}
}
