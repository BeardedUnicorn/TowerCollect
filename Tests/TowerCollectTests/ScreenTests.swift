// What a screen is told to be from its words, when a gem is due, and the STATS list's rows by
// where they sit. None of it needs the game.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words, each given by its text and where its middle is (across, and down from the top, as
/// fractions of the window).
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.03, y: 1 - $0.2 - 0.01, width: 0.06, height: 0.02)) }
}
private func look(_ given: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1), image: context.makeImage()!, words: words(given))
}

// The main menu as it was screenshotted on 2026-11-28 (out/2026-11-28T07-35-03/…09-12-05-631.png).
private let mainMenu = [("2681", 0.44, 0.06), ("217", 0.69, 0.06), ("BATTLE", 0.095, 0.10), ("6", 0.10, 0.165), ("CLAIM", 0.086, 0.187),
                        ("MISSIONS", 0.93, 0.145), ("OPEN", 0.086, 0.31), ("MILESTONES", 0.5, 0.38), ("Total Coin Bonus", 0.5, 0.44),
                        ("x180.80", 0.52, 0.475), ("Tier 11", 0.5, 0.58), ("Highest Wave: 721", 0.5, 0.625), ("BATTLE", 0.5, 0.815)]
// The battle screen: cash, coins and gems at the top left, the tile and the speed at the right.
private let battle = [("$30.30M", 0.11, 0.066), ("4.72B", 0.12, 0.105), ("2533", 0.11, 0.142), ("x190.91", 0.45, 0.548),
                      ("x5.0", 0.70, 0.505), ("Tier 1", 0.58, 0.55), ("Wave 64", 0.582, 0.568)]
private let title = ("Tier 1 - Wave 64", 0.5, 0.17)

@Suite struct ScreenTests {
    @Test func aBattleIsToldWithAndWithoutTheModal() {
        #expect(classify(words(battle)) == .battle(modal: .none, popUp: nil))
        #expect(classify(words([title, ("WAVE INFO", 0.32, 0.22), ("STATS", 0.68, 0.22), ("Chance", 0.39, 0.27)])) == .battle(modal: .waveInfo, popUp: nil))
        #expect(classify(words([title, ("WAVE INFO", 0.32, 0.22), ("STATS", 0.68, 0.22), ("Total Enemies", 0.5, 0.45)])) == .battle(modal: .stats, popUp: nil))
        // The tile covered: the speed control with the health bar under it is still the battle.
        #expect(classify(words([("x5.0", 0.70, 0.505), ("29.09B / 29.09B", 0.30, 0.583)])) == .battle(modal: .none, popUp: nil))
    }

    /// One thing that looks like the battle screen is not enough to tap by: a screen not known
    /// here with a "Wave N" on it, or a figure written like a speed where the speed stands, is
    /// not known, and its word is no tile.
    @Test func oneSignOfABattleIsNotTheBattleScreen() {
        #expect(classify(words([("x5.0", 0.70, 0.505)])) == .unknown(""))
        #expect(classify(words([("Wave 605", 0.5, 0.4), ("Wave 580", 0.5, 0.5)])) == .unknown(""))
        // A list of battles, each with its tier beside its wave and none over it, and no bar.
        #expect(classify(words([("Tier 7", 0.3, 0.4), ("Wave 605", 0.6, 0.4), ("Tier 7", 0.3, 0.5), ("Wave 580", 0.6, 0.5)])) == .unknown(""))
        // The three things, each by itself and two together.
        let tile = [("Tier 7 *", 0.569, 0.549), ("Wave 1541", 0.606, 0.568)], speed = [("×5.0", 0.698, 0.507)], bar = [("1541 / 1556", 0.506, 0.065)]
        #expect(battleWitnesses(words(tile)) == [.tile] && battleWitnesses(words(speed)) == [.speed] && battleWitnesses(words(bar)) == [.bar])
        for one in [tile, speed, bar] { #expect(classify(words(one)) == .unknown("")) }
        for two in [tile + speed, tile + bar, speed + bar] { #expect(classify(words(two)) == .battle(modal: .none, popUp: nil)) }
        // The tile is the wave with its tier over it, whichever "Wave N" is listed first.
        #expect(look([("Wave 605", 0.5, 0.3)] + tile + bar).tile?.text == "Wave 1541")
    }

    @Test func aKnownPopUpIsNamedAndItsCloseIsWhereItWas() {
        let seen = look(battle + [("All Coins Bonuses", 0.5, 0.34), ("Disable ads", 0.36, 0.405)])
        #expect(seen.screen == .battle(modal: .none, popUp: "All Coins Bonuses"))
        // The X was placed 0.279 right of the window's middle and 0.101 above the title.
        let close = try! #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 600 * 0.779)) < 0.001)
        #expect(abs(close.y - (50 + 900 * (0.34 - 0.101))) < 0.001)
        #expect(seen.tile == nil && seen.speed == nil)
    }

    // The box a battle ended on, 2026-12-01 (out/2026-12-01T23-16-49/peek-…23-29-23-992.png).
    private let gameStatsBox = [("$1.54M", 0.10, 0.066), ("646.58M", 0.14, 0.105), ("388", 0.10, 0.142), ("GAME STATS", 0.5, 0.24), ("Wave 80", 0.5, 0.29),
                                ("New Highest Wave!", 0.5, 0.335), ("Tier 13", 0.5, 0.385), ("Highest Wave: 80", 0.5, 0.43), ("Killed By Boss", 0.5, 0.475),
                                ("MORE STATS", 0.365, 0.58), ("PERKS", 0.635, 0.58), ("RETRY", 0.325, 0.772), ("HOME", 0.675, 0.772)]

    @Test func theBoxABattleEndsOnIsNotTheBattleThoughItSaysWave() {
        let seen = look(gameStatsBox)
        #expect(seen.screen == .battleEnded)
        // Its "Wave 80" is not the tile, and its counter is not read to check a claim.
        #expect(seen.tile == nil && seen.gemsShown == nil && seen.claim == nil)
        let said = gameStats(seen.words)
        #expect(said["wave"] as? Int == 80 && said["tier"] as? Int == 13 && said["killedBy"] as? String == "Boss")
    }

    // The box a tournament battle ended on, 2026-12-05 (Tests/Fixtures/tournament-stats.png), as
    // the recogniser read it: the coin after each figure comes as "€" or "©".
    private let tournamentStatsBox = [("$ 1.50M", 0.089, 0.068), ("771 / 800", 0.509, 0.064), ("TOURNAMENT STATS", 0.498, 0.225), ("Gold League", 0.5, 0.287),
                                      ("Wave 771", 0.499, 0.331), ("Killed By Tank", 0.501, 0.377), ("currently at rank: 6", 0.499, 0.435), ("EXIT BATTLE", 0.912, 0.435),
                                      ("More Stats", 0.498, 0.509), ("coins earned", 0.371, 0.634), ("2.98M €", 0.380, 0.671), ("ad coins earned", 0.626, 0.634),
                                      ("1.49M ©", 0.640, 0.672), ("OK", 0.499, 0.780)]

    @Test func aTournamentsEndBoxEndsTheBattleThoughItSaysWave() {
        let seen = look(tournamentStatsBox)
        #expect(endBox(seen.words) == .tournament && endBox(words(gameStatsBox)) == .game)
        #expect(seen.screen == .battleEnded)
        // On 2026-12-05 its "Wave 771" was taken for the tile and tapped for eight minutes.
        #expect(seen.tile == nil)
        // It has no RETRY: another tournament battle takes a ticket.
        #expect(retryButton(in: seen.words) == nil)
        let said = gameStats(seen.words)
        #expect(said["wave"] as? Int == 771 && said["killedBy"] as? String == "Tank")
        #expect(said["league"] as? String == "Gold" && said["rank"] as? Int == 6)
        #expect(said["coinsEarned"] as? String == "2.98M" && said["adCoinsEarned"] as? String == "1.49M")
        // GAME STATS says no league and no rank.
        #expect(gameStats(words(gameStatsBox))["league"] == nil && gameStats(words(gameStatsBox))["rank"] == nil)
        // A rank not come yet ("currently at rank: ...", wave 741 of 2026-12-05) is no rank.
        #expect(gameStats(words(tournamentStatsBox.map { $0.0 == "currently at rank: 6" ? ("currently at rank: ...", $0.1, $0.2) : $0 }))["rank"] == nil)
        // The title alone, with neither OK nor More Stats, is not the box.
        #expect(endBox(words([("TOURNAMENT STATS", 0.5, 0.225), ("Wave 771", 0.5, 0.331)])) == nil)
    }

    // The battle screen with its upgrade panel folded away, 2026-12-07 at wave 515
    // (Tests/Fixtures/battle-panel-folded.png): the speed and the tile low at the right, the coins
    // multiplier low at the left, and a free upgrade's floating "+2 Damage" over the speed.
    private let folded = [("x5.0", 0.70, 0.846), ("Tier 7", 0.553, 0.889), ("Wave 515", 0.598, 0.91), ("x194.87", 0.45, 0.89),
                          ("34.75M", 0.78, 0.889), ("3.80B", 0.79, 0.912), ("+2 Damage", 0.71, 0.808)]
    // The attack tab open, as on 2026-12-05 (Tests/Fixtures/upgrade-panel-attack.png): its cards fill
    // the part of the window the folded speed and tile drop to, and one of their values is written
    // as the speed is.
    private let attackCards = [("ATTACK UPGRADES", 0.30, 0.64), ("Critical Factor", 0.57, 0.81), ("x37.60", 0.78, 0.808), ("Max", 0.78, 0.845),
                               ("Range", 0.18, 0.93), ("69.50m", 0.40, 0.91), ("Damage / Meter", 0.58, 0.92), ("x1.1079 / m", 0.78, 0.91)]

    @Test func theBattleIsToldWithItsUpgradePanelFoldedAway() {
        #expect(panelFolded(words(folded)))
        // It is still the battle, and its tile is still the tile.
        #expect(classify(words(folded)) == .battle(modal: .none, popUp: nil))
        #expect(look(folded).tile?.text == "Wave 515")
        // But the speed is not where its strip is read: every capture waited for a battle that was on.
        #expect(speedWord(in: words(folded)) == nil)
        // The speed alone, or the tile alone, is not enough.
        #expect(!panelFolded(words(folded.filter { $0.0 != "Wave 515" })))
        #expect(!panelFolded(words(folded.filter { $0.0 != "x5.0" })))
        // The coins multiplier is no speed, though it is written as one.
        #expect(!panelFolded(words(folded.filter { $0.0 != "x5.0" } + [("x194.87", 0.45, 0.85)])))
    }

    @Test func anOpenPanelIsNotFoldedThoughItsCardsAreWrittenAsTheSpeedIs() {
        #expect(!panelFolded(words(battle)))
        #expect(!panelFolded(words(battle + attackCards)))
        // A card's value where the folded speed would be, with no heading read, is still no fold: no tile under it.
        #expect(!panelFolded(words(attackCards.filter { $0.0 != "ATTACK UPGRADES" })))
        // A tab's heading in sight says the panel is open, whatever else is read.
        #expect(!panelFolded(words(folded + [("DEFENSE UPGRADES", 0.30, 0.64)])))
        // Nor is the box a battle ends on, whose "Wave 80" is written as the tile's is.
        #expect(!panelFolded(words(gameStatsBox)))
        #expect(!panelFolded(words(gameStatsBox + folded)))
    }

    @Test func theButtonsThatStartABattleAreFoundOnTheirOwnScreensOnly() {
        // The menu's button is the lower BATTLE, not its heading.
        let button = battleButton(in: words(mainMenu))
        #expect(button.map { abs((1 - $0.box.midY) - 0.815) < 0.001 } == true)
        #expect(battleButton(in: words([("BATTLE", 0.095, 0.10)])) == nil)
        #expect(retryButton(in: words(gameStatsBox))?.text == "RETRY")
        // A "RETRY" anywhere else is not clicked.
        #expect(retryButton(in: words(battle + [("RETRY", 0.3, 0.7)])) == nil)
    }

    @Test func theMenusTierIsReadAndTheArrowTowardsAnotherIsChosen() throws {
        let seen = look(mainMenu)
        let shown = try #require(menuTier(in: seen.words))
        #expect(shown.tier == 11)
        // Right of the word for a higher tier, left for a lower, none when it is the one wanted.
        #expect(tierStep(from: 11, to: 13) == tierArrow && tierStep(from: 11, to: 2) == -tierArrow && tierStep(from: 11, to: 11) == nil)
        // The arrows stand at 0.39 and 0.613 of the window's width, level with the word.
        let right = seen.point(shown.word, right: tierArrow), left = seen.point(shown.word, right: -tierArrow)
        #expect(abs(right.x - (100 + 600 * 0.612)) < 0.01 && abs(left.x - (100 + 600 * 0.388)) < 0.01)
        #expect(abs(right.y - (50 + 900 * 0.58)) < 0.01)
        // The battle screen's "Tier 2" beside the tile is not the menu's.
        #expect(menuTier(in: words([("Tier 2", 0.58, 0.55)]))?.tier == 2)
        #expect(menuTier(in: words([("Tier 2", 0.75, 0.55)])) == nil)
    }

    @Test func theMainMenuIsNotABattleThoughItSaysWave() {
        #expect(classify(words(mainMenu)) == .mainMenu)
    }

    @Test func aScreenWithNoKnownWordIsUnknownAndTheSameScreenGivesTheSameSignature() {
        let report = [("DAILY GIFT", 0.5, 0.2), ("Coins Earned", 0.3, 0.4), ("12.5B", 0.7, 0.4), ("COLLECT", 0.5, 0.8)]
        guard case .unknown(let signature) = classify(words(report)) else { Issue.record("not unknown"); return }
        #expect(signature == "COINS EARNED|DAILY GIFT|COLLECT")
        #expect(classify(words(report.reversed())) == .unknown(signature))
        #expect(classify([], recogniserFailed: true) == .unreadable)
        #expect(classify([]) == .unknown(""))
    }
}

@Suite struct AdGemButtonTests {
    @Test func theClaimTileIsFoundWithItsCount() {
        let menu = look(mainMenu)
        #expect(menu.claim?.word.text == "CLAIM")
        #expect(menu.claim?.gems == 6)
        #expect(menu.gemsShown == 2681)
        // Read as one word, as the recogniser sometimes joins a tile's two lines.
        #expect(look(battle + [("6 CLAIM", 0.08, 0.48)]).claim?.gems == 6)
    }

    @Test func aClaimElsewhereIsNotTheAdGem() {
        // A mission's reward, at the right.
        #expect(look(battle + [("CLAIM", 0.9, 0.3)]).claim == nil)
        #expect(look(battle).claim == nil)
    }

    @Test func theGemCounterInABattleIsTheFigureWithNoDollarOrSuffix() {
        #expect(look(battle).gemsShown == 2533)
        // Cash under a thousand is a whole number too, but it has its "$": it is not the gems.
        #expect(look([("$545", 0.10, 0.066), ("577.43M", 0.12, 0.105), ("351", 0.10, 0.142), ("x5.0", 0.70, 0.505), ("Tier 1", 0.58, 0.55), ("Wave 1", 0.582, 0.568)]).gemsShown == 351)
        // With the modal open the counter is covered: nothing is said.
        #expect(look(battle + [title]).gemsShown == nil)
    }

    @Test func aClickTookAGemWhenTheButtonWentOrTheCounterRose() {
        #expect(claimOutcome(buttonAfter: false, gemsBefore: nil, gemsAfter: nil) == .claimed)
        // More were stacked: the button stays and the counter says it was taken.
        #expect(claimOutcome(buttonAfter: true, gemsBefore: 2533, gemsAfter: 2539) == .claimed)
        #expect(claimOutcome(buttonAfter: true, gemsBefore: 2533, gemsAfter: 2533) == .nothing)
        #expect(claimOutcome(buttonAfter: true, gemsBefore: nil, gemsAfter: 2539) == .nothing)
    }
}

@Suite struct GemWatchTests {
    private let start = Date(timeIntervalSince1970: 1_796_083_200) // 2026-12-01 00:00 UTC

    @Test func theFirstLookIsAtOnceAndTheNextTenMinutesAfterAClaim() {
        var watch = GemWatch()
        #expect(watch.adGemDue(at: start))
        watch.looked(at: start, claimed: 1)
        #expect(!watch.adGemDue(at: start.addingTimeInterval(599)))
        #expect(watch.adGemDue(at: start.addingTimeInterval(600)))
    }

    @Test func aLookThatFoundNothingIsMadeAgainLaterAndLaterUpToTenMinutes() {
        var watch = GemWatch()
        var now = start
        for wait in [60.0, 120, 240, 480, 600, 600] {
            watch.looked(at: now, claimed: 0)
            #expect(!watch.adGemDue(at: now.addingTimeInterval(wait - 1)))
            #expect(watch.adGemDue(at: now.addingTimeInterval(wait)))
            now = now.addingTimeInterval(wait)
        }
        // A claim ends the run of misses.
        watch.looked(at: now, claimed: 2)
        #expect(watch.misses == 0 && watch.claimsToday(now) == 2)
    }

    @Test func noLookIsMadeOnceTheDaysSixtyAreClaimedUntilTheUTCDayTurns() {
        var watch = GemWatch()
        watch.looked(at: start, claimed: 60)
        #expect(!watch.adGemDue(at: start.addingTimeInterval(3600)))
        #expect(watch.adGemDue(at: start.addingTimeInterval(86_400)))
        #expect(watch.claimsToday(start.addingTimeInterval(86_400)) == 0)
    }

    @Test func aFloatingGemIsLookedForAtOnceAndThenByTheGamesRules() {
        var watch = GemWatch()
        // Never before wave 10. From there the first look is at once: one may be waiting.
        #expect(!watch.floatingGemDue(at: start, wave: 9))
        #expect(watch.floatingGemDue(at: start, wave: 10))
        // None found: again after a minute, then two.
        watch.floatingLooked(at: start, wave: 10, tapped: false)
        #expect(!watch.floatingGemDue(at: start.addingTimeInterval(59), wave: 12))
        #expect(watch.floatingGemDue(at: start.addingTimeInterval(60), wave: 12))
        watch.floatingLooked(at: start.addingTimeInterval(60), wave: 12, tapped: false)
        #expect(!watch.floatingGemDue(at: start.addingTimeInterval(179), wave: 14))
        #expect(watch.floatingGemDue(at: start.addingTimeInterval(180), wave: 14))
        // Tapped at wave 100: the next needs thirty minutes and four hundred waves, both.
        let tapped = start.addingTimeInterval(1000)
        watch.floatingLooked(at: tapped, wave: 100, tapped: true)
        #expect(!watch.floatingGemDue(at: tapped.addingTimeInterval(1800), wave: 499))
        #expect(!watch.floatingGemDue(at: tapped.addingTimeInterval(1799), wave: 500))
        #expect(watch.floatingGemDue(at: tapped.addingTimeInterval(1800), wave: 500))
        // A new battle's first needs eleven minutes since the last tap, from wave 10.
        watch.newBattle()
        #expect(!watch.floatingGemDue(at: tapped.addingTimeInterval(659), wave: 10))
        #expect(watch.floatingGemDue(at: tapped.addingTimeInterval(660), wave: 10))
        // Ten a run.
        for _ in 0..<10 { watch.floatingLooked(at: tapped, wave: 100, tapped: true) }
        #expect(!watch.floatingGemDue(at: tapped.addingTimeInterval(9000), wave: 5000))
        watch.newBattle()
        #expect(watch.floatingTaken == 0)
    }

    @Test func aGemSeenWhileTheModalWasClosedMakesALookDueWhateverTheTimerSays() {
        var watch = GemWatch()
        watch.looked(at: start, claimed: 1)
        watch.floatingLooked(at: start, wave: 100, tapped: true)
        let now = start.addingTimeInterval(120)
        #expect(!watch.peekDue(at: now, wave: 120))
        watch.sight(ad: true, floating: false, at: now)
        #expect(watch.peekDue(at: now, wave: 120))
        // A sighting does not move the timer: it is the look that takes the gem that does.
        #expect(!watch.adGemDue(at: now) && !watch.floatingGemDue(at: now, wave: 120))
        // What is seen meanwhile is added, and the first sighting's time kept.
        watch.sight(ad: false, floating: true, at: now.addingTimeInterval(7))
        #expect(watch.sighted?.ad == true && watch.sighted?.floating == true && watch.sighted?.at == now)
        watch.clearSighting()
        #expect(!watch.peekDue(at: now, wave: 120))
    }

    @Test func aSightingIsTakenOnceAndANewBattleForgetsIt() {
        var watch = GemWatch()
        watch.looked(at: start, claimed: 1)
        watch.floatingLooked(at: start, wave: 100, tapped: true)
        let now = start.addingTimeInterval(120)
        watch.sight(ad: true, floating: false, at: now)
        #expect(watch.takeSighting()?.ad == true)
        #expect(watch.sighted == nil && !watch.peekDue(at: now, wave: 120))
        #expect(watch.takeSighting() == nil)
        watch.sight(ad: true, floating: false, at: now)
        watch.newBattle()
        #expect(watch.sighted == nil)
    }

    @Test func aFloatingGemSeenAndThenNotFoundIsNotHeardOutForTwoMinutes() {
        var watch = GemWatch()
        watch.floatingSightingMissed(at: start)
        #expect(!watch.floatingSightingsHeard(at: start.addingTimeInterval(119)))
        watch.sight(ad: false, floating: true, at: start.addingTimeInterval(60))
        #expect(watch.sighted == nil)
        // The ad gem's button is read by its word, and is still heard.
        watch.sight(ad: true, floating: true, at: start.addingTimeInterval(60))
        #expect(watch.sighted?.ad == true && watch.sighted?.floating == false)
        #expect(watch.floatingSightingsHeard(at: start.addingTimeInterval(120)))
    }

    @Test func aFloatingGemCanOnlyBeThereFromWaveTenAndTenARun() {
        var watch = GemWatch()
        #expect(!watch.floatingGemPossible(wave: 9))
        #expect(watch.floatingGemPossible(wave: 10))
        // Unlike the timer, no gap in time is asked for: one in sight is taken.
        watch.floatingLooked(at: start, wave: 10, tapped: true)
        #expect(watch.floatingGemPossible(wave: 11))
        for _ in 0..<9 { watch.floatingLooked(at: start, wave: 11, tapped: true) }
        #expect(!watch.floatingGemPossible(wave: 500))
        watch.newBattle()
        #expect(watch.floatingGemPossible(wave: 10))
    }

    @Test func theClaimStripIsReadForTheButtonsWord() {
        func words(_ texts: String...) -> [Word] { texts.map { Word(text: $0, box: CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.1)) } }
        #expect(claimInStrip(words("6", "CLAIM")))
        #expect(claimInStrip(words("◆ 6 CLAIM")))
        #expect(claimInStrip(words(" CLAIM ")))
        #expect(!claimInStrip(words("CLAIMED")))
        #expect(!claimInStrip(words("Claim all")))
        #expect(!claimInStrip(words("$ 912.76K", "1704")))
        #expect(!claimInStrip([]))
    }
}

/// A battle screen 642 wide, drawn with what `draw` adds, as the matcher sees it.
private func battlefield(_ draw: (CGContext) -> Void) -> Pixels {
    let context = CGContext(data: nil, width: 642, height: 951, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setShouldAntialias(false)
    // Drawn from the top, like a screenshot.
    context.translateBy(x: 0, y: 951)
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(red: 0x33 / 255, green: 0x47 / 255, blue: 0x4f / 255, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 642, height: 951))
    draw(context)
    return Pixels(context.makeImage()!)!
}
private let glow = CGColor(red: 0x8c / 255, green: 0x24 / 255, blue: 0x9e / 255, alpha: 1)
private let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

/// The gem's block at a point: a square frame in the glow's purple, turned, a white gem inside.
private func block(_ context: CGContext, at point: CGPoint, turned: CGFloat, side: CGFloat = 31) {
    context.saveGState()
    context.translateBy(x: point.x, y: point.y)
    context.rotate(by: turned)
    context.setStrokeColor(glow)
    // As thin as the real frame's glow: 1.3 to 2.6 pixels in a window 1284 wide (a 4-pixel line
    // here was a Boss's thickness, which the finder now passes over).
    context.setLineWidth(1)
    context.stroke(CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
    context.setFillColor(white)
    context.fill(CGRect(x: -4, y: -4, width: 8, height: 8))
    context.restoreGState()
}

@Suite struct FloatingGemTests {
    // The tower stands at 0.5 across and 0.409 of the width down; the gem circles 0.13 of the width out.
    private let tower = CGPoint(x: 321, y: 262.6)

    @Test func theBlockIsFoundWhereItIsHoweverItIsTurned() throws {
        for (angle, turned) in [(0.0, 0.0), (1.1, 0.5), (2.5, 0.78), (4.0, 1.2)] {
            let at = CGPoint(x: tower.x + 83 * cos(angle), y: tower.y + 83 * sin(angle))
            let found = try #require(findFloatingGem(battlefield { block($0, at: at, turned: turned) }))
            #expect(abs(found.x * 642 - at.x) < 3 && abs(found.y * 951 - at.y) < 3)
        }
    }

    @Test func whatIsNotTheBlockIsNotFound() {
        let onTheCircle = CGPoint(x: tower.x + 83, y: tower.y)
        // Nothing there.
        #expect(findFloatingGem(battlefield { _ in }) == nil)
        // A filled purple square: an enemy, not a frame.
        #expect(findFloatingGem(battlefield { $0.setFillColor(glow); $0.fill(CGRect(x: onTheCircle.x - 16, y: onTheCircle.y - 16, width: 32, height: 32)) }) == nil)
        // A frame with nothing white inside.
        #expect(findFloatingGem(battlefield { $0.setStrokeColor(glow); $0.setLineWidth(4); $0.stroke(CGRect(x: onTheCircle.x - 16, y: onTheCircle.y - 16, width: 31, height: 31)) }) == nil)
        // A small ring of the same purple: a shot.
        #expect(findFloatingGem(battlefield { block($0, at: onTheCircle, turned: 0, side: 10) }) == nil)
        // The block itself, but not on the circle: at the tower, and far out by the edge.
        #expect(findFloatingGem(battlefield { block($0, at: tower, turned: 0.3) }) == nil)
        #expect(findFloatingGem(battlefield { block($0, at: CGPoint(x: 60, y: 600), turned: 0.3) }) == nil)
    }

    /// Against a kept picture of the battle with the gem in it, when TOWER_GEM_PICTURE names one.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_GEM_PICTURE"] != nil)) func theGemIsFoundInAKeptPicture() throws {
        let image = try #require(loadImage(ProcessInfo.processInfo.environment["TOWER_GEM_PICTURE"]!))
        let pixels = try #require(Pixels(image))
        let found = try #require(findFloatingGem(pixels))
        // On the circle: between 0.10 and 0.165 of the width from the tower.
        let out = hypot(found.x - 0.5, found.y * Double(image.height) / Double(image.width) - 0.409)
        #expect((0.10...0.165).contains(out))
    }
}

// The STATS tab as it was screenshotted on 2026-12-01 (…17-32-10-289-stats.png): the end of
// "Killed With Effect Active" above the whole of "Total Enemies".
private let statsTab = [title, ("WAVE INFO", 0.30, 0.22), ("STATS", 0.70, 0.22),
                        ("Killed With Effect Active", 0.5, 0.27), ("Golden Tower", 0.22, 0.31), ("0", 0.83, 0.31),
                        ("Spotlight", 0.20, 0.36), ("1 [4.2%]", 0.80, 0.36), ("Orbs", 0.17, 0.41),
                        ("Total Enemies", 0.5, 0.46), ("Total Enemies", 0.23, 0.50), ("24", 0.83, 0.50), ("Basic", 0.18, 0.54), ("22", 0.83, 0.54)]

@Suite struct StatsSectionTests {
    @Test func rowsAreReadUnderTheirHeadingsAndTheTitleAndTabsAreNeither() {
        let rows = statsRows(words(statsTab))
        #expect(rows == [StatsRow(section: "Killed With Effect Active", label: "Golden Tower", value: "0"),
                         StatsRow(section: "Killed With Effect Active", label: "Spotlight", value: "1 [4.2%]"),
                         // The recogniser dropped this row's lone digit: the row is still there.
                         StatsRow(section: "Killed With Effect Active", label: "Orbs", value: nil),
                         StatsRow(section: "Total Enemies", label: "Total Enemies", value: "24"),
                         StatsRow(section: "Total Enemies", label: "Basic", value: "22")])
    }

    @Test func aReadingKeepsTheOtherSectionsRowsAndLeavesTotalEnemiesToItsOwnReader() {
        #expect(otherStats(statsRows(words(statsTab))) == ["Killed With Effect Active/Golden Tower": "0", "Killed With Effect Active/Spotlight": "1 [4.2%]"])
        // With the heading scrolled off, Total Enemies' rows are still not taken for another section's.
        #expect(otherStats(statsRows(words([("Basic", 0.18, 0.3), ("22", 0.83, 0.3), ("Coins Earned", 0.2, 0.4), ("1.5M", 0.8, 0.4)]))) == ["?/Coins Earned": "1.5M"])
    }

    @Test func aSweepJoinsOverlappingScreenshotsAndFillsAFigureReadLater() {
        var sweep = StatsSweep()
        sweep.add(statsRows(words(statsTab)))
        // The next screenshot begins part-way through Total Enemies, with no heading above its first rows.
        sweep.add(statsRows(words([("Orbs", 0.17, 0.2), ("0", 0.83, 0.2), ("Basic", 0.18, 0.3), ("23", 0.83, 0.3), ("Fast", 0.17, 0.35), ("2", 0.83, 0.35),
                                   ("Damage Dealt", 0.5, 0.45), ("Orbs", 0.17, 0.5), ("9.1M", 0.8, 0.5)])))
        #expect(sweep.sections.map { $0.name } == ["Killed With Effect Active", "Total Enemies", "Damage Dealt"])
        #expect(sweep.sections[0].rows.map { $0.value } == ["0", "1 [4.2%]", "0"])
        #expect(sweep.sections[1].rows.map { $0.label } == ["Total Enemies", "Basic", "Fast"])
        #expect(sweep.sections[1].rows[1].value == "23")
        // The same label under another heading is that section's row.
        #expect(sweep.sections[2].rows.map { $0.label } == ["Orbs"])
        #expect(sweep.rowCount == 7 && sweep.pages == 2)
    }

    @Test func whatIsAboveTheListOrCutByItsEdgeIsNoRow() {
        // The window's title, the modal's title with its X, and a line half under the tabs.
        let rows = statsRows(words([("The Tower", 0.18, 0.019), ("Tier 2 - Wave 3", 0.5, 0.168), ("×", 0.83, 0.155), ("WAVE INFO", 0.32, 0.219), ("STATS", 0.68, 0.219),
                                    ("Ine Tower", 0.2, 0.245), ("Damage", 0.5, 0.29), ("Thorns", 0.2, 0.33), ("O", 0.81, 0.33), ("Fast", 0.2, 0.36), ("З", 0.81, 0.36)]))
        #expect(rows == [StatsRow(section: "Damage", label: "Thorns", value: "0"), StatsRow(section: "Damage", label: "Fast", value: "3")])
        #expect(cleanFigure("20m 43s") == "20m 43s" && cleanFigure("$28.40K") == "$28.40K" && cleanFigure("1 [4.2%]") == "1 [4.2%]" && cleanFigure("OI") == "OI" && cleanFigure("1O") == "10")
    }

    @Test func aRowSeenOnceWithNoFigureIsDroppedWhenTheSweepIsSettled() {
        var sweep = StatsSweep()
        sweep.add([StatsRow(section: "Coins", label: "Coins Earned", value: "5"), StatsRow(section: "Coins", label: "CIILILUE CUITI", value: nil),
                   StatsRow(section: "Coins", label: "Orbs", value: nil)])
        sweep.add([StatsRow(section: "Coins", label: "Orbs", value: nil)])
        sweep.settle()
        #expect(sweep.sections[0].rows.map { $0.label } == ["Coins Earned", "Orbs"])
    }

    /// Tier14-Wave54 of 2026-12-08: Counts' heading read "counts" on one frame, and the end of
    /// Enemies Hit By, its heading gone above the frame, went under Damage Blocked, Damage and "counts".
    @Test func rowsBelowAMisreadHeadingStayInTheirOwnSection() {
        var sweep = StatsSweep()
        sweep.add([StatsRow(section: "Damage", label: "Flame Bot", value: "5.00M"), StatsRow(section: "Damage", label: "Attack Chip", value: "0"),
                   StatsRow(section: "Damage Blocked", label: "Flame Bot", value: "0")])
        sweep.add([StatsRow(section: "Counts", label: "Nuke", value: "1"), StatsRow(section: "Enemies Hit By", label: "Projectiles", value: "90")])
        sweep.add([StatsRow(section: "counts", label: "Nuke", value: "1"), StatsRow(section: "Enemies Hit By", label: "Projectiles", value: "91"),
                   StatsRow(section: "Enemies Hit By", label: "Thunder Bot", value: "4")])
        sweep.add([StatsRow(section: nil, label: "Thunder Bot", value: "4"), StatsRow(section: nil, label: "Flame Bot", value: "127"),
                   StatsRow(section: nil, label: "Attack Chip", value: "12"), StatsRow(section: nil, label: "Orbital Augment", value: "3"),
                   StatsRow(section: "Killed With Effect Active", label: "Golden Tower", value: "0")])
        #expect(sweep.sections.map { $0.name } == ["Damage", "Damage Blocked", "Counts", "Enemies Hit By", "Killed With Effect Active"])
        let object = sweep.object as? [String: [String: String]] ?? [:]
        #expect(object["Enemies Hit By"] == ["Projectiles": "91", "Thunder Bot": "4", "Flame Bot": "127", "Attack Chip": "12", "Orbital Augment": "3"])
        #expect(object["Damage Blocked"] == ["Flame Bot": "0"])
        #expect(object["Damage"] == ["Flame Bot": "5.00M", "Attack Chip": "0"])
        #expect(object["Counts"] == ["Nuke": "1"])
    }

    @Test func theRowsASweepLacksAreNamed() {
        var all = Dictionary(uniqueKeysWithValues: statsCatalog.map { ($0.section, Dictionary(uniqueKeysWithValues: $0.rows.map { ($0, "0") })) })
        #expect(statsRowsMissing(all).isEmpty)
        all["Enemies Destroyed By"]?["Other"] = nil
        all["Enemies Hit By"]?["Flame Bot"] = nil
        #expect(statsRowsMissing(all) == ["Enemies Hit By/Flame Bot", "Enemies Destroyed By/Other"])
    }

    /// The pictures a --stats-survey kept, read again, when TOWER_SURVEY names their folder.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_SURVEY"] != nil)) func aKeptSurveyReadsWithoutStrayRows() {
        let folder = ProcessInfo.processInfo.environment["TOWER_SURVEY"]!
        var sweep = StatsSweep()
        for file in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter({ $0.hasPrefix("survey-") }).sorted() {
            guard let image = loadImage("\(folder)/\(file)") else { continue }
            sweep.add(readFigures(statsRowsPlaced(recognise(image)), shot: Shot(image), pixels: Pixels(image)))
        }
        sweep.settle()
        for section in sweep.sections { print(section.name + " | " + section.rows.map { "\($0.label)=\($0.value ?? "nil")" }.joined(separator: ", ")) }
        #expect(sweep.sections.count >= 15)
        #expect(!sweep.sections.contains { $0.name == "?" })
        #expect(!sweep.sections.flatMap { $0.rows }.contains { $0.label.contains("Tower=") || firstMatch(#"^Tier \d"#, in: $0.label) != nil || $0.value == nil })
    }

    @Test func aStatsCountWithALaterSuffixIsACount() {
        #expect(panelAmount("1.12S") == 1.12e24)
        #expect(statsCsvLine(StatsReading(tier: 1, wave: 2, texts: ["Basic": "1,234"]), capturedAt: "t", file: "f").contains("\"1,234\""))
    }
}

@Suite struct GemOptionTests {

    @Test func theNewOptionsAreTakenAndRefusedWhereTheyWouldDoNothing() throws {
        #expect(try parseOptions(["--gems"]).gems)
        #expect(try parseOptions(["--battle-watch"]).battleWatch)
        #expect(try parseOptions(["--stats-survey", "--foreground-clicks"]).statsSurvey)
        func refused(_ arguments: String...) -> String? {
            do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
        }
        #expect(refused("--no-stats", "--gems") == "--gems does not go with --no-stats")
        let starting = try parseOptions(["--auto-start", "--auto-restart"])
        #expect(starting.autoStart && starting.autoRestart)
        #expect(refused("--no-stats", "--auto-restart") == "--auto-restart does not go with --no-stats")
        #expect(try parseOptions(["--auto-start", "--tier", "13"]).tier == 13)
        #expect(refused("--tier", "13") == "--tier goes with --auto-start: the tier is picked on the main menu before BATTLE is clicked")
        #expect(refused("--auto-start", "--tier", "0") == "--tier needs a tier number, 1 or more")
        #expect(refused("--no-setup", "--auto-start") == "--auto-start does not go with --no-setup: a battle the script starts has to be set up")
        // Every wave's STATS is filmed: --stats-sweep is no more, and says so.
        #expect(refused("--stats-sweep", "5")?.hasPrefix("--stats-sweep is no more") == true)
        #expect(refused("--no-stats", "--foreground-clicks") == "--foreground-clicks does not go with --no-stats")
    }

    @Test func anEventIsOneSortedJSONLine() {
        #expect(eventLine("adGems", ["claimed": 1, "where": "battle"], at: "2026-12-01T10-00-00-000", title: "Tier1-Wave64")
            == #"{"at":"2026-12-01T10-00-00-000","claimed":1,"kind":"adGems","title":"Tier1-Wave64","where":"battle"}"#)
    }
}

/// Against kept screenshots, when TOWER_FIXTURES_ROOT names the folder of runs that has them
/// (they are a player's own game and are not in the repository).
@Suite struct SavedScreenTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]
    private func saved(_ file: String) -> Look? {
        guard let root = Self.root, let image = loadImage("\(root)/\(file)") else { return nil }
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
    }

    @Test(.enabled(if: root != nil)) func theMainMenuIsToldAndItsClaimTileFound() throws {
        guard let seen = saved("2026-11-28T07-35-03/2026-11-28T09-12-05-631.png") else { return }
        #expect(seen.screen == .mainMenu)
        let claim = try #require(seen.claim)
        // The lone "6" above the word is one the recogniser drops: the count is there or it is not.
        #expect(claim.gems == nil || claim.gems == 6)
        #expect(abs(claim.word.box.midX - 0.086) < 0.05 && abs((1 - claim.word.box.midY) - 0.187) < 0.05)
        #expect(seen.gemsShown == 2681)
    }

    @Test(.enabled(if: root != nil)) func theSectionAboveTotalEnemiesIsReadFromAStatsScreenshot() {
        guard let seen = saved("2026-12-01T17-31-07/2026-12-01T17-32-10-289-stats.png") else { return }
        let rows = readFigures(statsRowsPlaced(seen.words), shot: Shot(seen.image), pixels: Pixels(seen.image))
        #expect(rows.count == 22 && rows.allSatisfy { $0.value != nil })
        #expect(rows.contains(StatsRow(section: "Killed With Effect Active", label: "Spotlight", value: "1 [4.2%]")))
        #expect(rows.contains(StatsRow(section: "Killed With Effect Active", label: "Orbs", value: "0")))
        #expect(rows.contains(StatsRow(section: "Total Enemies", label: "Basic", value: "22")))
        #expect(otherStats(rows).count == 8)
        // And through the reader, as a run reads it.
        let reading = readStats(seen.image)
        #expect(reading.more["Killed With Effect Active/Spotlight"] == "1 [4.2%]")
        #expect(reading.more.count == 8 && reading.texts["Total Enemies"] == "24")
    }

    /// The GAME STATS box in a kept picture, when TOWER_END_PICTURE names one.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TOWER_END_PICTURE"] != nil)) func theEndOfABattleIsToldFromAKeptPicture() throws {
        let image = try #require(loadImage(ProcessInfo.processInfo.environment["TOWER_END_PICTURE"]!))
        let seen = Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: image, words: recognise(image))
        #expect(seen.screen == .battleEnded)
        #expect(seen.tile == nil)
        #expect(gameStats(seen.words)["wave"] as? Int == 80)
    }

    @Test(.enabled(if: root != nil)) func theModalOverABattleIsToldAndHasNoClaim() {
        guard let seen = saved("2026-11-28T04-37-48/2026-11-28T05-17-08-631.png") else { return }
        #expect(seen.screen == .battle(modal: .waveInfo, popUp: nil))
        #expect(seen.claim == nil)
    }
}

/// A drawing for a test: a band of ink three rows deep, at a height of its own, so no two are alike.
private func drawing(_ band: Int) -> GlyphShape {
    var ink = [UInt8](repeating: 0, count: 8 * 24)
    for row in (band * 3)..<(band * 3 + 3) { for x in 0..<8 { ink[row * 8 + x] = 1 } }
    return GlyphShape(width: 8, rows: 24, ink: ink)
}
private let drawn: [String: GlyphShape] = ["5": drawing(0), "7": drawing(1), ".": drawing(2), "s": drawing(3), "$": drawing(4), "K": drawing(5), "0": drawing(6)]
private let drawings = indexed(drawn.map { GlyphTemplate(character: $0.key, shape: $0.value, samples: 1) })
private func shapes(_ text: String) -> [GlyphShape] { text.map { drawn[String($0)] ?? drawing(7) } }

@Suite struct FigureFormatTests {
    @Test func theFormsTheListWritesAreToldAndOthersRefused() {
        #expect(FigureFormat.of("98") == .count && FigureFormat.of("0.00") == .decimal && FigureFormat.of("1.12K") == .short)
        #expect(FigureFormat.of("$28.40K") == .cash && FigureFormat.of("$0") == .cash)
        #expect(FigureFormat.of("7s") == .time && FigureFormat.of("20m43s") == .time)
        #expect(FigureFormat.of("10[11.8%]") == .share && FigureFormat.of("1.20K[4.2%]") == .share)
        // What the recogniser made of zeros and threes, and other near misses.
        for text in ["OI", "IU", "O", "1.2.3", "S5", "5S", "1.288", "$", "7x", "1.12k", "[4.2%]", ""] { #expect(FigureFormat.of(text) == nil, "\(text)") }
    }

    @Test func aFigureIsWrittenWithItsSpacesBack() {
        #expect(FigureFormat.spaced("20m43s") == "20m 43s" && FigureFormat.spaced("7s") == "7s")
        #expect(FigureFormat.spaced("10[11.8%]") == "10 [11.8%]")
        #expect(FigureFormat.spaced("$28.40K") == "$28.40K")
        #expect(FigureFormat.compact("10 [11.8%]") == "10[11.8%]")
    }

    @Test func aFigureIsSpelledOnlyWhenEveryGlyphIsKnownAndItIsAFormTheListWrites() {
        #expect(spellFigure(shapes("57"), in: drawings) == "57")
        #expect(spellFigure(shapes("5s"), in: drawings) == "5s")
        #expect(spellFigure(shapes("$7.50K"), in: drawings) == "$7.50K")
        // A glyph with no drawing, glyphs that spell no form, and no glyphs at all.
        #expect(spellFigure(shapes("5x"), in: drawings) == nil)
        #expect(spellFigure(shapes("s5"), in: drawings) == nil)
        #expect(spellFigure([], in: drawings) == nil)
    }

    @Test func aTextTheGlyphsContradictIsToldAndOneTheyDoNotKnowIsNot() {
        #expect(contradicted(shapes("57"), by: ["5", "0"], in: drawings))
        #expect(!contradicted(shapes("57"), by: ["5", "7"], in: drawings))
        // A glyph the matcher has no drawing for says nothing either way: that is what is to be learned.
        #expect(!contradicted(shapes("5x"), by: ["5", "m"], in: drawings))
    }
}

@Suite struct SweepLessonTests {
    private func read(_ label: String, saw: [String], by: FigureReader = .vote, shapes given: String? = nil) -> ReadRow {
        ReadRow(row: StatsRow(section: "Cash", label: label, value: saw.first), by: by, saw: saw, shapes: shapes(given ?? FigureFormat.compact(saw.first ?? "")))
    }
    private func lessons(_ pages: [[ReadRow]], contradicted: Bool = false) -> [StatsSweep.Lesson] {
        var sweep = StatsSweep()
        for page in pages { sweep.add(page) }
        return sweep.lessons { _, _ in contradicted }
    }

    @Test func aFigureTwoReadingsAgreeOnIsTaughtFromEachScreenshotItWasOn() {
        let found = lessons([[read("Cash Earned", saw: ["$7.50K"])], [read("Cash Earned", saw: ["$7.50K"])]])
        #expect(found.count == 2 && found.allSatisfy { $0.cell == "Cash/Cash Earned" && $0.truth == "$7.50K" && $0.shapes.count == 6 })
        // On one screenshot only, but asked twice there (the whole of it, and the cell alone).
        #expect(lessons([[read("Interest", saw: ["57", "57"])]]).count == 1)
        // Spaces are no part of the agreement: "20m 43s" and "20m43s" are one figure.
        #expect(lessons([[read("Time", saw: ["5s", "5 s"])]]).first?.truth == "5s")
    }

    @Test func nothingIsTaughtWithoutAgreementAFormTheRightGlyphsAndNoContradiction() {
        // Asked once.
        #expect(lessons([[read("A", saw: ["57"])]]).isEmpty)
        // Two readings that differ (a digit misread once, or the figure moved).
        #expect(lessons([[read("A", saw: ["57"])], [read("A", saw: ["50"])]]).isEmpty)
        // Agreed on, and no form the list writes.
        #expect(lessons([[read("A", saw: ["OI", "OI"])]]).isEmpty)
        // As many glyphs as characters, or it is not known which is which.
        #expect(lessons([[read("A", saw: ["57", "57"], shapes: "5")]]).isEmpty)
        // A glyph the matcher is sure of says otherwise.
        #expect(lessons([[read("A", saw: ["57", "57"])]], contradicted: true).isEmpty)
        // The matcher spelled it by itself: there is nothing to learn.
        #expect(lessons([[read("A", saw: ["57", "57"], by: .glyph)]]).isEmpty)
    }

    @Test func theSweepCountsHowEachFigureWasRead() {
        var sweep = StatsSweep()
        sweep.add([read("A", saw: ["57"], by: .glyph), read("B", saw: ["5s"], by: .vote), read("C", saw: ["0"], by: .zero)])
        #expect(sweep.readBy == ["glyph": 1, "vote": 1, "zero": 1])
    }
}

@Suite struct RecogniserFallbackTests {
    private var blank: CGImage {
        CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    @Test func aRequestThatFailsIsTriedOnTheCPUAndTheCPUIsKeptTo() {
        final class Calls: @unchecked Sendable { var onCPU: [Bool] = [] }
        let calls = Calls()
        let recogniser = Recogniser { _, _, _, onCPU in
            calls.onCPU.append(onCPU)
            if !onCPU { throw NSError(domain: "TextRecognition.CRImageReaderError", code: 1) }
            return [Word(text: "Total Enemies", box: .zero)]
        }
        #expect(recogniser.words(blank, region: nil, level: .accurate)?.first?.text == "Total Enemies")
        #expect(recogniser.failure == nil)
        // The next request goes straight to the CPU.
        #expect(recogniser.words(blank, region: nil, level: .accurate) != nil)
        #expect(calls.onCPU == [false, true, true])
    }

    @Test func aRequestThatFailsOnTheCPUTooIsAFailure() {
        let recogniser = Recogniser { _, _, _, _ in throw NSError(domain: "TextRecognition.CRImageReaderError", code: 1) }
        #expect(recogniser.words(blank, region: nil, level: .accurate) == nil)
        #expect(recogniser.failure != nil)
    }

    /// A worker that hung was ended, and the next request has another: the same one is not asked again.
    @Test func aWorkerThatHasGoneIsNotAskedAgainOnTheCPU() {
        final class Calls: @unchecked Sendable { var onCPU: [Bool] = [] }
        let calls = Calls()
        let recogniser = Recogniser { _, _, _, onCPU in
            calls.onCPU.append(onCPU)
            if calls.onCPU.count == 1 { throw WorkerFailed(why: "did not answer", gone: true) }
            return []
        }
        #expect(recogniser.words(blank, region: nil, level: .accurate) == nil && recogniser.failure != nil)
        #expect(recogniser.words(blank, region: nil, level: .accurate) != nil && recogniser.failure == nil)
        #expect(calls.onCPU == [false, false])
        // One that answered with the recogniser's own failure is, as before.
        let failing = Recogniser { _, _, _, onCPU in if onCPU { return [] } else { throw WorkerFailed(why: "the model is lost") } }
        #expect(failing.words(blank, region: nil, level: .accurate) != nil)
    }
}

// The recogniser is the program's own: the pictures are read with the others that use it, one at a time.
extension SharedStateTests {
@Suite struct FoldedPanelPictureTests {
    private func kept(_ name: String) throws -> CGImage {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
        return try #require(loadImage(path))
    }

    @Test func theFoldedPanelIsSeenOnThePictureAndTheOpenOneIsNot() throws {
        recogniser.replace()
        let foldedPicture = try kept("battle-panel-folded.png")
        // The bug: the speed's strip has nothing in it.
        #expect(speedInStrip(foldedPicture) == nil)
        #expect(panelFolded(recogniseParts(foldedPicture, [foldedBand])))
        // And from the whole window's words, as the way back reads them: the battle, folded.
        let whole = recognise(foldedPicture)
        #expect(classify(whole) == .battle(modal: .none, popUp: nil))
        #expect(panelFolded(whole))
        let open = try kept("upgrade-panel-attack.png")
        #expect(speedInStrip(open) != nil)
        #expect(!panelFolded(recogniseParts(open, [foldedBand])))
    }
}
}
