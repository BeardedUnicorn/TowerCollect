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

    @Test func theBossBarIsSeenWhenItShowsFiguresInPlaceOfItsName() throws {
        // 2026-12-16 14:04, Tier 7 wave 10: "162.12K / 352.44K", the game paused and its menu open.
        #expect(try shown("boss-bar/boss-figures-menu-open"))
    }

    @Test func underAPopUpTheBarIsDimmedAndNotSeen() throws {
        // A tournament's wave 30 with an upgrade's info over it, and a boss alive: the battle behind a
        // pop-up is dimmed. So no bar says nothing but on the battle screen with nothing over it.
        #expect(try !shown("upgrade-info-critical-chance"))
    }

    @Test(arguments: ["battle-panel-folded", "game-menu-end-round", "game-menu-end-round-tournament", "upgrade-panel-attack", "main-menu-no-battle", "screens/cards-in-battle",
                      "boss-bar/none-436", "boss-bar/none-most-cover"])
    func whereThereIsNoBossBarNoneIsSeen(name: String) throws {
        #expect(try !shown(name))
    }
}

extension SharedStateTests {
@Suite struct BattleCardsTests {
    @Test func theCardsScreenIsOpenedByTheColumnsIconOnce() {
        let run = withScriptedGame([look(menu), look(cards)], answering: true) { towercollect.look().flatMap { openBattleCards(from: $0) } }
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

    @Test func theKeptCardsScreenOfABattleIsReadAsTheMainMenusIs() throws {
        let text = try String(contentsOfFile: "\(testFixtures)/screens/cards-in-battle.words.txt", encoding: .utf8)
        let words = text.split(separator: "\n").compactMap { line -> Word? in
            guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)), let x = Double(m[1]), let y = Double(m[2]), let w = Double(m[3]) else { return nil }
            return Word(text: m[4], box: CGRect(x: x - w / 2, y: y - 0.008, width: w, height: 0.016))
        }
        let image = try #require(loadImage("\(testFixtures)/screens/cards-in-battle.png"))
        let screen = try #require(readCardsScreen(words, image, catalog: cards32))
        #expect(screen.preset == "Tournament" && screen.slots?.taken == 17 && screen.slots?.of == 17)
        #expect(screen.cards.map(\.name) == ["Nuke"] && screen.cards[0].inUse == false)
        #expect(returnStrip(words) != nil)
    }
}
}

// MARK: - When

private let order = CardSwapOrder(out: "Cash", put: "Land Mine Stun")
private let late = CardSwapOrder(out: "Cash", put: "Land Mine Stun", fromWave: 3000)

@Suite struct CardSwapStepTests {
    /// One moment, with everything as it is when the swap may be made.
    private func step(_ watch: inout CardSwapWatch, _ asked: CardSwapOrder? = order, fired: Bool = true, waiting: Bool = false, wave: Int? = 986, boss: Bool = false,
                      standing: CardsSwapped? = nil) -> CardSwapStep {
        watch.step(asked, fired: fired, waiting: waiting, wave: wave, boss: boss, standing: standing)
    }
    private func export(active: [String], owned: [String] = ["Cash", "Land Mine Stun", "Demon Mode"]) -> GameExport {
        var export = GameExport(path: "", writtenAt: Date())
        export.cardsActive = (0..<40).map { index in active.contains { cards32.index(of: $0) == index } }
        export.cardsOwned = (0..<40).map { index in owned.contains { cards32.index(of: $0) == index } }
        return export
    }

    @Test func nothingIsDoneWithoutAPresetThatAsks() {
        var watch = CardSwapWatch()
        #expect(step(&watch, nil) == .hold && watch.firedAt == nil)
    }

    @Test func afterTheToolsTapItBuysWaitsItsWavesBuysAgainAndSwaps() {
        var watch = CardSwapWatch()
        watch.tapWave = 981
        // The tap alone is not enough: the STATS count has to say that it fired.
        #expect(step(&watch, fired: false, wave: 982) == .hold && watch.firedAt == nil)
        #expect(step(&watch, wave: 983) == .buy && watch.firedAt == 981)
        watch.bought = 1
        #expect(step(&watch, wave: 985) == .hold)
        #expect(step(&watch, wave: 986) == .buy)
        watch.bought = 2
        #expect(step(&watch, wave: 986) == .swap)
    }

    @Test func thePlayersOwnTapIsCountedFromTheWaveItIsSeenAt() {
        var watch = CardSwapWatch()
        #expect(step(&watch, wave: 1500) == .buy && watch.firedAt == 1500)
        watch.bought = 1
        #expect(step(&watch, wave: 1504) == .hold && step(&watch, wave: 1505) == .buy)
    }

    @Test func nothingTakesTheScreenWhileDemonModeIsStillWaitedFor() {
        var watch = CardSwapWatch()
        #expect(step(&watch, waiting: true) == .hold && watch.firedAt == nil)
        watch.bought = 2
        #expect(step(&watch, waiting: true, wave: 2000) == .hold)
    }

    @Test func aBossAliveHoldsItAndItIsMadeWhenTheBossIsGone() {
        var watch = CardSwapWatch()
        (watch.tapWave, watch.bought) = (970, 2)
        #expect(step(&watch, wave: 976, boss: true) == .hold)
        // Long past Demon Mode's own waves it is made all the same.
        #expect(step(&watch, wave: 999, boss: true) == .hold)
        #expect(step(&watch, wave: 1000) == .swap)
    }

    @Test func aTryThatDidNotTakeWaitsForAnotherWaveAndThereAreThree() {
        var watch = CardSwapWatch()
        (watch.tapWave, watch.bought) = (970, 2)
        for wave in [980, 981, 982] {
            #expect(step(&watch, wave: wave) == .swap)
            (watch.tries, watch.triedAt) = (watch.tries + 1, wave)
            #expect(step(&watch, wave: wave) == (watch.tries < 3 ? .hold : .off("it was tried 3 times")))
        }
        #expect(step(&watch, wave: 983) == .hold)
    }

    @Test func onceABattle() {
        var watch = CardSwapWatch()
        (watch.tapWave, watch.bought, watch.done) = (970, 2, true)
        #expect(step(&watch, wave: 1200) == .hold && watch.leftUndone(order) == nil)
        // And a start of the tool after a crash, in the same battle, finds it made by the file.
        var again = CardSwapWatch()
        let made = CardsSwapped(preset: "Tournament", out: "Cash", put: "Land Mine Stun", whole: true, wave: 986)
        #expect(step(&again, wave: 990, standing: made) == .off("the cards are swapped already"))
        #expect(step(&again, wave: 991, standing: made) == .hold)
        // One broken off with the slot empty is finished at the first moment with no boss.
        var half = CardSwapWatch(), broken = made
        broken.whole = false
        #expect(step(&half, fired: false, wave: 987, boss: true, standing: broken) == .hold)
        #expect(step(&half, fired: false, wave: 987, standing: broken) == .swap)
    }

    @Test(arguments: [
        (["Cash", "Second Wind"], ["Cash", "Land Mine Stun", "Demon Mode"], "Demon Mode is not among the cards in use"),
        (["Demon Mode", "Coins"], ["Cash", "Land Mine Stun", "Demon Mode"], "Cash is not among the cards in use"),
        (["Demon Mode", "Cash", "Land Mine Stun"], ["Cash", "Land Mine Stun", "Demon Mode"], "Land Mine Stun is in use already"),
        (["Demon Mode", "Cash"], ["Cash", "Demon Mode"], "Land Mine Stun is not owned"),
    ]) func cardsThatRuleItOutAreSaidOnce(active: [String], owned: [String], why: String) {
        var watch = CardSwapWatch()
        watch.note(export(active: active, owned: owned), catalog: cards32)
        #expect(step(&watch, fired: false) == .off(why))
        #expect(step(&watch) == .hold && step(&watch, wave: 1500) == .hold)
        #expect(watch.leftUndone(order) == nil)
    }

    // A farm's cards have no Demon Mode: the wave alone says when.
    @Test func aLateSwapIsMadeFromItsWaveOnWithNoDemonModeAmongTheCards() {
        var watch = CardSwapWatch()
        watch.note(export(active: ["Cash", "Coins"]), catalog: cards32)
        #expect(step(&watch, late, fired: false, wave: nil) == .hold && step(&watch, late, fired: false, wave: 2999) == .hold && watch.firedAt == nil)
        // Demon Mode firing earlier is nothing to it.
        #expect(step(&watch, late, wave: 1500) == .hold)
        #expect(step(&watch, late, fired: false, wave: 3000) == .buy && watch.firedAt == 3000)
        watch.bought = 1
        #expect(step(&watch, late, fired: false, wave: 3000, boss: true) == .hold)
        #expect(step(&watch, late, fired: false, wave: 3001) == .swap)
        watch.done = true
        #expect(step(&watch, late, fired: false, wave: 3002) == .hold && watch.leftUndone(late) == nil)
    }

    @Test func aLateSwapLeftHalfMadeIsFinishedByTheToolStartedAgain() {
        var watch = CardSwapWatch()
        let half = CardsSwapped(preset: "Farm", out: "Cash", put: "Land Mine Stun", whole: false, wave: 3001)
        #expect(step(&watch, late, fired: false, wave: 3002, standing: half) == .swap)
        // And one that is whole is not made a second time.
        var whole = half, again = CardSwapWatch()
        whole.whole = true
        #expect(step(&again, late, fired: false, wave: 3002, standing: whole) == .off("the cards are swapped already"))
    }

    @Test func aFarmThatEndsBeforeTheWaveOfItsSwapSaysSo() {
        var watch = CardSwapWatch()
        #expect(step(&watch, late, fired: false, wave: 2400) == .hold)
        #expect(watch.leftUndone(late) == "the battle did not get to wave 3000")
        #expect(step(&watch, late, fired: false, wave: 3010) == .buy)
        #expect(watch.leftUndone(late) == "no moment came with no boss alive")
    }

    @Test func aBattleWhereDemonModeNeverFiredSaysSoAtItsEnd() {
        var watch = CardSwapWatch()
        watch.note(export(active: ["Demon Mode", "Cash"]), catalog: cards32)
        #expect(step(&watch, fired: false) == .hold)
        #expect(watch.leftUndone(order) == "Demon Mode was not seen to fire" && watch.leftUndone(nil) == nil)
        (watch.tapWave, watch.bought) = (970, 2)
        #expect(step(&watch, wave: 980, boss: true) == .hold)
        #expect(watch.leftUndone(order) == "no moment came with no boss alive")
    }
}

// MARK: - Making it, and putting it back

private let cards32 = try! parseCardCatalog(Data(contentsOf: URL(fileURLWithPath: "\(testFixtures)/cards/card-catalog.json")))
private let allCards = cards32.cards.map(\.name)

/// A battle whose Cards screen is a made-up one: the menu's button, its Cards icon, the strip back.
private final class FakeBattle {
    enum Place { case battle, menu, cards, tournamentEnd, ranking, gameStats, mainMenu }
    let cards: FakeCards
    var place = Place.battle
    var speed = 5.0
    var boss = false
    /// What happens once, after the next tap on a card: the Cards screen is gone, and the battle shows.
    var losesTheScreen = false
    /// A tournament's OK leads to a page of its own, not to the main menu.
    var ranks = false
    /// The strip does nothing.
    var stuck = false
    init(_ inUse: Set<String>, slots: Int) {
        cards = FakeCards(["Push": ["Damage"], "Farm": inUse, "DISSONANT": []], preset: "Farm", slots: slots)
        cards.atCards = true
        // As the game leaves the list: at its end.
        cards.moved = 0.8
    }
    var inUse: Set<String> { cards.presets["Farm"]! }

    func answer(_ tap: TapRecord?) -> Look {
        if let tap = tap { take(tap) }
        func words(_ given: [(String, Double, Double)]) -> [Word] { given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) } }
        let window = GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1)
        let shown = [("x\(speed)", 0.70, 0.495), ("Tier 5+", 0.58, 0.45), ("Wave 986", 0.582, 0.432), ("29.09B / 29.09B", 0.30, 0.417)]
        switch place {
        case .battle: return Look(window: window, image: picture(), words: words(shown))
        case .menu: return Look(window: window, image: picture(), words: words(shown + [("EXIT BATTLE", 0.912, 0.564)]))
        case .tournamentEnd: return Look(window: window, image: picture(), words: words([("TOURNAMENT STATS", 0.5, 0.8), ("Wave 986", 0.5, 0.7), ("MORE STATS", 0.5, 0.4), ("OK", 0.5, 0.3)]))
        case .ranking: return Look(window: window, image: picture(), words: words([("RANKING", 0.15, 0.9), ("1", 0.1, 0.7), ("BeardedUnicorn", 0.4, 0.7), ("936", 0.8, 0.7), ("Tap To Return To Game", 0.5, 0.048)]))
        case .gameStats: return Look(window: window, image: picture(), words: words([("GAME STATS", 0.5, 0.8), ("Wave 986", 0.5, 0.7), ("RETRY", 0.35, 0.3), ("HOME", 0.65, 0.3)]))
        case .mainMenu: return cards.answer(nil)
        case .cards:
            let seen = cards.answer(nil)
            return Look(window: window, image: seen.image, words: seen.words + words([("Tap To Return To Game", 0.5, 0.048)]))
        }
    }

    private func picture() -> CGImage {
        let (w, h) = (642, 951)
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if boss {
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            for down in [0.087, 0.112] { context.fill(CGRect(x: 0.357 * Double(w), y: (1 - down) * Double(h) - 1, width: 0.302 * Double(w), height: 3)) }
        }
        return context.makeImage()!
    }

    private func take(_ tap: TapRecord) {
        guard let x = tap.across, let down = tap.down else { return }
        func at(_ fx: Double, _ fy: Double) -> Bool { abs(x - fx) < 0.02 && abs(down - fy) < 0.02 }
        switch place {
        case .battle, .menu:
            if at(0.625, 0.505) { speed = max(0, speed - Double(tap.count)); return }
            if at(0.775, 0.505) { speed = min(5, speed + Double(tap.count)); return }
            if at(MenuPlace.button.fx, MenuPlace.button.fy) { place = place == .battle ? .menu : .battle; return }
            if place == .menu, at(MenuPlace.cards.fx, MenuPlace.cards.fy) { place = .cards; return }
            Issue.record("a tap on nothing known in the battle, at \(x), \(down)")
        case .cards:
            if tap.kind == "tap", abs(down - 0.952) < 0.01 { if !stuck { place = .battle }; return }
            // The game lets no card be changed while a boss is alive.
            let locked = cards.locked
            if boss { cards.locked = Set(allCards) }
            _ = cards.answer(tap)
            cards.locked = locked
            if losesTheScreen, tap.purpose == .card { losesTheScreen = false; place = .battle }
        case .tournamentEnd: if at(0.5, 0.7) { if ranks { place = .ranking } else { toTheMainMenu() } }
        case .ranking: if at(0.5, 0.952) { toTheMainMenu() } else { Issue.record("a tap on the ranking, at \(x), \(down)") }
        case .gameStats: if at(0.65, 0.7) { toTheMainMenu() } else { Issue.record("RETRY, or nothing, tapped at \(x), \(down)") }
        case .mainMenu: _ = cards.answer(tap)
        }
    }
    private func toTheMainMenu() { place = .mainMenu; cards.atCards = false; cards.moved = 0 }
}

extension SharedStateTests {
@Suite struct CardSwapTests {
    private let had: Set<String> = ["Cash", "Health", "Second Wind", "Demon Mode"]
    private let swapped: Set<String> = ["Land Mine Stun", "Health", "Second Wind", "Demon Mode"]

    /// A place for the swap to be kept, and the run's own state put back after.
    private func withFile<T>(_ body: () throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cardsSwappedInATest = folder.appendingPathComponent("cards-swapped.json").path
        cardCatalogInATest = cards32
        let (asked, step, upgrades, swap, demon, buying, seen, ended) = (options, speedStep, driver.upgrades, driver.cardSwap, driver.demon, driver.buying, driver.screenSeen, driver.tournament)
        defer {
            (cardsSwappedInATest, cardCatalogInATest) = (nil, nil)
            (options, speedStep, driver.upgrades, driver.cardSwap, driver.demon, driver.buying, driver.screenSeen, driver.tournament) = (asked, step, upgrades, swap, demon, buying, seen, ended)
            try? FileManager.default.removeItem(at: folder)
        }
        return try body()
    }
    private func swap(_ game: FakeBattle, expected: String? = "Farm") -> (result: CardSwapResult, taps: [TapRecord], looks: Int) {
        withScriptedGame(ScriptedGame(rule: game.answer)) { swapCardsPaused(order, expected: expected, wave: 986, catalog: cards32, keep: { keepCardsSwapped($0) }) }
    }
    private func cardTaps(_ taps: [TapRecord]) -> Int { taps.filter { $0.purpose == .card }.count }

    @Test func oneCardGoesOutAndTheOtherInByATapEach() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            let run = swap(game)
            #expect(run.result == CardSwapResult(end: .swapped, preset: "Farm"))
            #expect(game.inUse == swapped && cardTaps(run.taps) == 2 && game.place == .battle)
            #expect(cardsSwapped() == CardsSwapped(preset: "Farm", out: "Cash", put: "Land Mine Stun", whole: true, wave: 986))
            // Nothing but the menu, the list, the two cards and the way out; every card tap inside the list.
            #expect(run.taps.allSatisfy { [.menu, .list, .card, .close].contains($0.purpose) })
            #expect(run.taps.filter { $0.purpose == .card }.allSatisfy { (0.55...CardPlace.barTop).contains($0.down ?? 0) })
        }
    }

    @Test func withABossAliveTheMenuIsNotOpened() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            game.boss = true
            let run = swap(game)
            #expect(run.result.end == .boss && run.taps.isEmpty && game.inUse == had && cardsSwapped() == nil)
            game.boss = false
            #expect(swap(game).result.end == .swapped)
        }
    }

    @Test func aCardTheGameWillNotLetGoIsTappedOnceAndNothingHasChanged() throws {
        try withFile {
            // As with a boss or a fleet enemy alive that no bar told of.
            let game = FakeBattle(had, slots: 4)
            game.cards.locked = Set(allCards)
            let run = swap(game)
            #expect(run.result.end == .unchanged && run.result.why == "the game did not let Cash go")
            #expect(cardTaps(run.taps) == 1 && game.inUse == had && game.place == .battle && cardsSwapped() == nil)
        }
    }

    @Test func whereTheNewCardWillNotGoInTheOldOneIsPutBack() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            game.cards.locked = ["Land Mine Stun"]
            let run = swap(game)
            #expect(run.result.end == .putBack && game.inUse == had && game.place == .battle && cardsSwapped() == nil)
            #expect(cardTaps(run.taps) == 3)
        }
    }

    @Test func aScreenLostWithTheSlotEmptyIsOpenedAgainAndTheSlotFilled() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            game.losesTheScreen = true
            let run = swap(game)
            #expect(run.result.end == .swapped && game.inUse == swapped && game.place == .battle)
            #expect(cardTaps(run.taps) == 2 && cardsSwapped()?.whole == true)
        }
    }

    @Test func aSlotThatCannotBeFilledIsSaidToBeEmptyAndKeptSo() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            // Cash comes out, and from then on the game takes no card.
            let rule: (TapRecord?) -> Look = { tap in
                let seen = game.answer(tap)
                if !game.inUse.contains("Cash") { game.cards.locked = Set(allCards) }
                return seen
            }
            let run = withScriptedGame(ScriptedGame(rule: rule)) { swapCardsPaused(order, expected: "Farm", wave: 986, catalog: cards32, keep: { keepCardsSwapped($0) }) }
            #expect(run.result.end == .empty && game.place == .battle)
            #expect(cardsSwapped() == CardsSwapped(preset: "Farm", out: "Cash", put: "Land Mine Stun", whole: false, wave: 986))
            // The next try fills it.
            game.cards.locked = []
            #expect(swap(game).result.end == .swapped && game.inUse == swapped)
        }
    }

    @Test func noCardIsTappedInAnotherPresetThanTheOneExpected() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            let run = swap(game, expected: "Tournament")
            #expect(run.result.end == .unchanged && run.result.why == "the card preset in use is Farm, not Tournament")
            #expect(cardTaps(run.taps) == 0 && game.place == .battle)
        }
    }

    @Test func cardsThatAreNotAsTheyShouldBeAreNotTapped() throws {
        try withFile {
            let both = FakeBattle(had.union(["Land Mine Stun"]), slots: 5)
            #expect(cardTaps(swap(both).taps) == 0)
            let notOwned = FakeBattle(had, slots: 4)
            notOwned.cards.owned = allCards.filter { $0 != "Land Mine Stun" }
            let run = swap(notOwned)
            #expect(run.result.end == .unchanged && cardTaps(run.taps) == 0 && notOwned.inUse == had && notOwned.place == .battle)
        }
    }

    @Test func aSlotIsFilledOnlyForASwapThatWasBegun() throws {
        try withFile {
            // Cash was never in this preset, and the export had not said so: nothing is put in its place.
            let without = FakeBattle(had.subtracting(["Cash"]), slots: 4)
            let run = swap(without)
            #expect(run.result.end == .unchanged && run.result.why == "Cash is not among the cards in use")
            #expect(cardTaps(run.taps) == 0 && cardsSwapped() == nil && without.place == .battle)
            // Another swap's slot is not this one's.
            keepCardsSwapped(CardsSwapped(preset: "Farm", out: "Health", put: "Land Mine Stun", whole: false, wave: 900))
            #expect(cardTaps(swap(without).taps) == 0)
        }
    }


    @Test func aSwapThatCannotBeWrittenDownIsNotMade() throws {
        let game = FakeBattle(had, slots: 4)
        let run = withScriptedGame(ScriptedGame(rule: game.answer)) { swapCardsPaused(order, expected: nil, wave: 986, catalog: cards32, keep: { _ in false }) }
        #expect(run.result.end == .unchanged && cardTaps(run.taps) == 0 && game.inUse == had)
    }

    @Test func aCardsScreenThatWillNotCloseIsSaidToBeStuck() throws {
        try withFile {
            let game = FakeBattle(had, slots: 4)
            game.stuck = true
            #expect(swap(game).result.stuck)
        }
    }

    @Test func fromHomeTheGameIsPausedTheCardsSwappedAndItsSpeedSetAgain() throws {
        try withFile {
            options = Options()
            (options.stats, options.gameSpeed, options.gems, speedStep) = (true, 5, false, nil)
            let state = UpgradeState(table: UpgradeTable(upgrades: []), presets: [:], asked: "auto", exportPath: nil)
            state.preset = UpgradePreset(name: "Tournament", afterDemonMode: CardSwapOrder(out: "Cash", put: "Land Mine Stun", waves: 0))
            state.cardPreset = "Farm"
            (driver.upgrades, driver.buying, driver.cardSwap, driver.demon) = (state, false, CardSwapWatch(), DemonWatch())
            let key = lastPanelKey
            lastPanelKey = "Tier5-Wave986"
            defer { lastPanelKey = key }
            let game = FakeBattle(had, slots: 4)
            func duty() -> (result: Bool, taps: [TapRecord], looks: Int) { withScriptedGame(ScriptedGame(rule: game.answer)) { cardSwapDuty() } }
            // Demon Mode has not fired: nothing, however often it is asked.
            _ = driver.demon.saw(CountsSighting(secondWind: 1, demonMode: 0, tier: 5, wave: 985))
            for _ in 0..<3 { let run = duty(); #expect(!run.result && run.taps.isEmpty) }
            // It fires. The two visits to the panel come first (upgrades are not bought here: none taps).
            _ = driver.demon.saw(CountsSighting(secondWind: 1, demonMode: 1, tier: 5, wave: 986))
            for _ in 0..<2 { let run = duty(); #expect(!run.result && run.taps.isEmpty) }
            #expect(driver.cardSwap.bought == 2)
            // A boss on the battle screen: not even the pause.
            game.boss = true
            for _ in 0..<2 { let run = duty(); #expect(!run.result && run.taps.isEmpty) }
            game.boss = false
            let run = duty()
            #expect(run.result && game.inUse == swapped && game.speed == 5 && game.place == .battle)
            #expect(driver.cardSwap.done && driver.cardSwap.tries == 1 && cardsSwapped()?.whole == true)
            #expect(run.taps.first?.purpose == .speed && run.taps.last?.purpose == .speed)
            // Once a battle.
            let again = duty()
            #expect(!again.result && again.taps.isEmpty)
        }
    }

    @Test func aFarmsLateSwapIsMadeAtItsWaveAndPutBackBeforeTheNextFarm() throws {
        try withFile {
            options = Options()
            (options.stats, options.gameSpeed, options.gems, speedStep) = (true, 5, false, nil)
            let state = UpgradeState(table: UpgradeTable(upgrades: []), presets: [:], asked: "auto", exportPath: nil)
            state.preset = UpgradePreset(name: "Farm", lateSwap: late)
            state.cardPreset = "Farm"
            (driver.upgrades, driver.buying, driver.cardSwap, driver.demon) = (state, false, CardSwapWatch(), DemonWatch())
            let key = lastPanelKey
            defer { lastPanelKey = key }
            let game = FakeBattle(had, slots: 4)
            func duty(at wave: Int) -> (result: Bool, taps: [TapRecord], looks: Int) {
                lastPanelKey = "Tier7-Wave\(wave)"
                return withScriptedGame(ScriptedGame(rule: game.answer)) { cardSwapDuty() }
            }
            let early = duty(at: 2999)
            #expect(!early.result && early.taps.isEmpty && driver.cardSwap.bought == 0)
            // The visit to the panel first (upgrades are not bought here), then the swap, once the boss is gone.
            game.boss = true
            for _ in 0..<2 { let run = duty(at: 3000); #expect(!run.result && run.taps.isEmpty) }
            #expect(driver.cardSwap.bought == 1)
            game.boss = false
            #expect(duty(at: 3001).result && game.inUse == swapped && game.speed == 5 && game.place == .battle)
            #expect(cardsSwapped() == CardsSwapped(preset: "Farm", out: "Cash", put: "Land Mine Stun", whole: true, wave: 3001))
            let again = duty(at: 3002)
            #expect(!again.result && again.taps.isEmpty)
            (game.place, game.cards.atCards) = (.mainMenu, false)
            let next = withScriptedGame(ScriptedGame(rule: game.answer)) { prepareCards(dissonant: nil) }
            #expect(next.result && game.inUse == had && cardsSwapped() == nil)
        }
    }

    // 2026-12-16 16:25: due at wave 1,006, with no second over at home until 1,011.
    @Test func atTheTurnOfTheWaveItIsDueAtTheSwapIsMadeBeforeTheWaveIsFilmed() throws {
        try withFile {
            options = Options()
            (options.stats, options.gameSpeed, options.gems, speedStep) = (true, 5, false, nil)
            let state = UpgradeState(table: UpgradeTable(upgrades: []), presets: [:], asked: "auto", exportPath: nil)
            state.preset = UpgradePreset(name: "Tournament", afterDemonMode: order)
            state.cardPreset = "Farm"
            (driver.upgrades, driver.buying, driver.cardSwap, driver.demon) = (state, false, CardSwapWatch(), DemonWatch())
            let (key, tile, titleAt) = (lastPanelKey, home.tileWave, driver.titleSeenAt)
            defer { (lastPanelKey, home.tileWave, driver.titleSeenAt) = (key, tile, titleAt) }
            _ = driver.demon.saw(CountsSighting(secondWind: 1, demonMode: 0, tier: 5, wave: 1000))
            _ = driver.demon.saw(CountsSighting(secondWind: 1, demonMode: 1, tier: 5, wave: 1002))
            (driver.cardSwap.tapWave, driver.cardSwap.bought) = (1001, 2)
            let game = FakeBattle(had, slots: 4)
            func turn(from wave: Int, to tile: Int) {
                (lastPanelKey, home.tileWave) = ("Tier5-Wave\(wave)", tile)
                _ = withScriptedGame(ScriptedGame(rule: game.answer)) { cardSwapAtTheTurn() }
            }
            turn(from: 1004, to: 1005)
            // A tile misread far off is not gone by.
            turn(from: 1004, to: 1905)
            #expect(game.inUse == had && driver.cardSwap.tries == 0)
            turn(from: 1005, to: 1006)
            #expect(game.inUse == swapped && cardsSwapped()?.wave == 1006 && game.speed == 5 && game.place == .battle)
        }
    }

    @Test func aBossThatShowsOnlyOnceTheGameIsPausedCostsNoTry() throws {
        try withFile {
            options = Options()
            (options.stats, options.gameSpeed, options.gems, speedStep) = (true, 5, false, nil)
            (driver.upgrades, driver.cardSwap) = (nil, CardSwapWatch())
            let game = FakeBattle(had, slots: 4)
            game.boss = true
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { makeCardSwap(order, catalog: cards32, wave: 986) }
            #expect(driver.cardSwap.tries == 0 && driver.cardSwap.triedAt == 986 && !driver.cardSwap.done)
            #expect(game.inUse == had && game.speed == 5 && game.place == .battle)
        }
    }

    // MARK: Put back

    private func kept(whole: Bool = true) { keepCardsSwapped(CardsSwapped(preset: "Farm", out: "Cash", put: "Land Mine Stun", whole: whole, wave: 986)) }

    @Test func afterATournamentItsBoxIsClosedAndTheCardPutBack() throws {
        try withFile {
            kept()
            let game = FakeBattle(swapped, slots: 4)
            game.place = .tournamentEnd
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { putBackAfterTournament() }
            #expect(game.inUse == had && cardsSwapped() == nil)
            #expect(game.place == .mainMenu && !game.cards.atCards && cardTaps(run.taps) == 2)
        }
    }

    // 2026-12-16 15:22: OK led to the tournament's ranking, the game was left there, and Cash stayed out.
    @Test func aTournamentsBoxThatLeadsToItsRankingIsLeftForTheMainMenuAndTheCardPutBack() throws {
        try withFile {
            kept()
            let game = FakeBattle(swapped, slots: 4)
            (game.place, game.ranks) = (.tournamentEnd, true)
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { putBackAfterTournament() }
            #expect(game.inUse == had && cardsSwapped() == nil && game.place == .mainMenu && !game.cards.atCards)
        }
    }

    @Test func afterAFarmThatStopsTheCardIsPutBackOnTheWayHome() throws {
        try withFile {
            kept()
            options = Options()
            options.stats = true
            (driver.screenSeen, driver.tournament) = (.battleEnded, TournamentWatch())
            let game = FakeBattle(swapped, slots: 4)
            game.place = .gameStats
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { leaveForHome() }
            #expect(game.inUse == had && cardsSwapped() == nil && !game.cards.atCards)
        }
    }

    @Test func beforeTheNextBattleTheCardIsPutBackAndThePresetInUseTakenAgain() throws {
        // As after a run stopped in the battle, with the player on another preset since.
        try withFile {
            kept()
            let game = FakeBattle(swapped, slots: 4)
            (game.place, game.cards.atCards, game.cards.preset) = (.mainMenu, false, "Push")
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { prepareCards(dissonant: nil) }
            #expect(run.result && game.inUse == had && game.cards.preset == "Push" && cardsSwapped() == nil)
            let next = withScriptedGame(ScriptedGame(rule: game.answer)) { prepareCards(dissonant: nil) }
            #expect(!next.result && next.taps.isEmpty)
        }
    }

    @Test func aSlotLeftEmptyIsFilledWithTheCardItHad() throws {
        try withFile {
            kept(whole: false)
            let game = FakeBattle(had.subtracting(["Cash"]), slots: 4)
            (game.place, game.cards.atCards) = (.mainMenu, false)
            let run = withScriptedGame(ScriptedGame(rule: game.answer)) { undoCardSwap() }
            #expect(game.inUse == had && cardTaps(run.taps) == 1 && cardsSwapped() == nil)
        }
    }

    @Test func cardsThePlayerHasChangedSinceStand() throws {
        try withFile {
            for now: Set<String> in [had, ["Coins", "Health", "Second Wind", "Demon Mode"]] {
                kept()
                let game = FakeBattle(now, slots: 4)
                (game.place, game.cards.atCards) = (.mainMenu, false)
                let run = withScriptedGame(ScriptedGame(rule: game.answer)) { undoCardSwap() }
                #expect(game.inUse == now && cardTaps(run.taps) == 0 && cardsSwapped() == nil)
            }
        }
    }

    @Test func whatCouldNotBePutBackIsKeptForTheNextTime() throws {
        try withFile {
            kept()
            let game = FakeBattle(swapped, slots: 4)
            (game.place, game.cards.atCards) = (.mainMenu, false)
            game.cards.locked = ["Land Mine Stun"]
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { undoCardSwap() }
            #expect(game.inUse == swapped && cardsSwapped() != nil && !game.cards.atCards)
            game.cards.locked = []
            _ = withScriptedGame(ScriptedGame(rule: game.answer)) { undoCardSwap() }
            #expect(game.inUse == had && cardsSwapped() == nil)
        }
    }
}
}

// MARK: - Asking for it

@Suite struct CardSwapOrderTests {
    private let table = UpgradeTable(upgrades: [])
    private func preset(_ after: String) throws -> CardSwapOrder? {
        try parsePresets(Data(#"{ "Tournament": { "afterDemonMode": \#(after), "buy": [] } }"#.utf8), table: table, cards: cards32)["Tournament"]?.afterDemonMode
    }
    private func refused(_ after: String) -> String {
        do { _ = try preset(after); return "" } catch { return "\(error)" }
    }

    @Test func aPresetSaysWhichCardGoesOutWhichComesInAndWhen() throws {
        #expect(try preset(#"{ "out": "Cash", "in": "Land Mine Stun" }"#) == CardSwapOrder(out: "Cash", put: "Land Mine Stun", waves: 5))
        #expect(try preset(#"{ "out": "cash", "in": "land mine stun", "waves": 3, "why": "a try" }"#) == CardSwapOrder(out: "Cash", put: "Land Mine Stun", waves: 3))
        #expect(try parsePresets(Data(#"{ "Farm": { "buy": [] } }"#.utf8), table: table, cards: cards32)["Farm"]?.afterDemonMode == nil)
    }

    @Test func aLateSwapSaysItsWaveAndStandsAlone() throws {
        func farm(_ body: String) throws -> UpgradePreset? { try parsePresets(Data("{ \"Farm\": { \(body), \"buy\": [] } }".utf8), table: table, cards: cards32)["Farm"] }
        func said(_ body: String) -> String { do { _ = try farm(body); return "" } catch { return "\(error)" } }
        let cards = #""out": "cash", "in": "Land Mine Stun""#
        #expect(try farm("\"lateSwap\": { \(cards), \"wave\": 3000 }")?.lateSwap == late)
        for wrong in ["", ", \"wave\": 0", ", \"wave\": 10.5"] { #expect(said("\"lateSwap\": { \(cards)\(wrong) }").contains("lateSwap's \"wave\" is the wave")) }
        #expect(said("\"lateSwap\": { \(cards), \"waves\": 5 }").contains("lateSwap has the card to take out"))
        #expect(said(#""lateSwap": { "out": "Cash", "in": "Nuke", "wave": 3000 }"#).contains("lateSwap: Nuke is a locked card"))
        #expect(said("\"lateSwap\": { \(cards), \"wave\": 3000 }, \"afterDemonMode\": { \(cards) }").contains("only one of them may be there"))
    }

    @Test func whatTheGameWouldNotDoIsRefusedWhenTheFileIsRead() {
        #expect(refused(#"{ "out": "Second Wind", "in": "Land Mine Stun" }"#).contains("Second Wind is a locked card"))
        #expect(refused(#"{ "out": "Cash", "in": "Nuke" }"#).contains("Nuke is a locked card"))
        #expect(refused(#"{ "out": "Cash", "in": "Cash" }"#).contains("asked to go out and to come in"))
        #expect(refused(#"{ "out": "Cash", "in": "Land Mines" }"#).contains("no card is called"))
        #expect(refused(#"{ "out": "Cash" }"#).contains("afterDemonMode has the card to take out"))
        #expect(refused(#"{ "out": "Cash", "in": "Land Mine Stun", "waves": -1 }"#).contains("whole number of waves"))
        #expect(refused(#"{ "out": "Cash", "in": "Land Mine Stun", "wave": 5 }"#).contains("afterDemonMode has"))
    }

    @Test func everyLockedCardIsOneOfTheGames() {
        #expect(lockedCards.count == 10 && lockedCards.allSatisfy { cards32.index(of: $0) != nil })
    }
}
