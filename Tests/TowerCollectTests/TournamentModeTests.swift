// Tournaments for a phone and the Mac app: the account's from the game's export, a battle's league,
// heat and rank, its end box's OK, and a start of one. None of it reads a picture (the kept
// pictures of the tournament's screens are read in TournamentTests).

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.03, y: 1 - $0.2 - 0.01, width: 0.06, height: 0.02)) }
}

@Suite struct TournamentModeTests {
    /// The export's tournaments: the league by its id, the tournament now, the last results.
    @Test func theExportSaysTheAccountsTournaments() throws {
        let root: [String: Any] = [
            "LeagueID": 2, "HighestLeague": 2, "TournamentNumber": 0, "TournamentJoined": false,
            "TournamentRecords": [
                ["TournamentNumber": 323, "Date": "2026-12-05T00:00:00.000Z", "LeagueID": 2, "Wave": 771, "Rank": 7],
                ["TournamentNumber": 324, "Date": "2026-12-09T00:00:00.000Z", "LeagueID": 2, "Wave": 702, "Rank": 9],
                ["TournamentNumber": 325, "Date": "2026-12-12T00:00:00.000Z", "LeagueID": 1, "Wave": 1, "Rank": 0],
            ],
        ]
        let said = try #require(tournamentsOf(root))
        #expect(said.league == "Gold" && said.highestLeague == "Gold" && said.number == nil && said.joined == false)
        #expect(said.results.map(\.number) == [323, 324, 325] && said.results.first?.wave == 771 && said.results.last?.league == "Silver")
        #expect(tournamentsOf(["Coins": 1]) == nil)
        #expect(leagueName(6) == "Mythic" && leagueName(7) == nil && leagueName(nil) == nil)
    }

    /// A battle's events tell a phone it is a tournament's, its heat's next step and conditions, and its
    /// rank; the next battle forgets them.
    @Test func aTournamentBattlesEventsAreTold() {
        var facts = RemoteFacts()
        tellTournament("tournament", ["tier": "5+"], into: &facts)
        tellTournament("heatBar", ["next": 800, "shows": 751], into: &facts)
        tellTournament("tournamentHeat", ["heat": [["name": "Knockback Resistance", "level": 55], ["name": "Tank's Ultimate", "level": 80]],
                                          "changed": [["name": "Knockback Resistance", "level": 55, "was": 50]]], into: &facts)
        tellTournament("battleEnded", ["wave": 801, "league": "Gold", "rankShown": false], into: &facts)
        #expect(facts.tournament && facts.heatNextWave == 800 && facts.heatConditions == 2 && facts.league == "Gold" && facts.rank == nil)
        #expect(facts.heatChange == "Knockback Resistance 55 (was 50)")
        tellTournament("tournamentRank", ["rank": 7], into: &facts)
        #expect(facts.rank == 7)
        tellTournament("battleStarted", ["by": "BATTLE"], into: &facts)
        #expect(!facts.tournament && facts.heatNextWave == nil && facts.rank == nil)
    }

    /// The phone's line for a tournament's end names its league and its rank.
    @Test func itsEndIsSaidWithItsLeagueAndRank() {
        let ended = remoteEvent("battleEnded", ["wave": 771, "killedBy": "Boss", "league": "Gold", "rank": 7], title: "Tier5-Wave771")
        #expect(ended?.title == "The Gold League battle ended at wave 771, killed by Boss: rank 7")
        #expect(remoteEvent("tournamentRank", ["rank": 6], title: nil)?.title == "The tournament rank is 6")
        #expect(remoteEvent("battleEnded", ["wave": 3000, "killedBy": "Tank"], title: nil)?.title == "The battle ended at wave 3000, killed by Tank")
    }

    /// A tournament's end box goes on by its OK, and a battle's has none.
    @Test func theTournamentBoxHasItsOK() {
        let box = words([("TOURNAMENT STATS", 0.5, 0.2), ("Gold League", 0.5, 0.27), ("Wave 771", 0.5, 0.33), ("MORE STATS", 0.5, 0.7), ("OK", 0.5, 0.82)])
        #expect(tournamentBoxOK(in: box)?.text == "OK")
        let game = words([("GAME STATS", 0.5, 0.2), ("RETRY", 0.3, 0.82), ("HOME", 0.7, 0.82), ("OK", 0.5, 0.9)])
        #expect(tournamentBoxOK(in: game) == nil)
    }

    /// A battle's summary says it was a tournament's, its league and its rank; and the phone's history too.
    @Test func theHistorySaysATournamentsBattles() {
        var battle = BattleSummary(id: 1, tier: 5, firstWave: 1, lastWave: 771, began: Date(), lastAt: Date())
        battle.take(EventFacts(kind: "tournament", fields: ["tier": "5+"]))
        battle.take(EventFacts(kind: "battleEnded", fields: ["wave": 771, "killedBy": "Boss", "league": "Gold", "rankShown": false]))
        battle.take(EventFacts(kind: "tournamentRank", fields: ["rank": 7]))
        #expect(battle.tournament && battle.league == "Gold" && battle.rank == 7)
        let told = RemoteBattle(battle)
        #expect(told.tournament == true && told.league == "Gold" && told.rank == 7)
        #expect(RemoteBattle(BattleSummary(id: 2, tier: 7, firstWave: 1, lastWave: 9, began: Date(), lastAt: Date())).tournament == nil)
    }

    /// The command line's tournament: from the main menu, with the free ticket or a capped price.
    @Test func theCommandLineAsksForATournament() throws {
        let asked = try parseOptions(["--auto-start", "--tournament", "--ticket-gems", "20"])
        #expect(asked.tournament && asked.ticketGems == 20)
        func refused(_ arguments: String...) -> String? {
            do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
        }
        #expect(refused("--tournament") == "--tournament goes with --auto-start: the tournament is entered from the main menu")
        #expect(refused("--auto-start", "--tournament", "--tier", "5") != nil)
        #expect(refused("--auto-start", "--tier", "5", "--ticket-gems", "10") == "--ticket-gems goes with --tournament")
    }

    /// The words of the tournament's screens as the game showed them on 2026-12-12 (middle x,
    /// middle y from the bottom, as the recogniser gives them).
    private func said(_ given: [(String, Double, Double)]) -> [Word] {
        given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) }
    }

    @Test func theMainMenuSaysWhetherATournamentIsOpen() {
        let menu = said([("292", 0.433, 0.940), ("BATTLE", 0.097, 0.900), ("OPEN", 0.087, 0.769), ("Highest Wave: 4351", 0.502, 0.373),
                          ("RESUME BATTLE", 0.502, 0.183), ("Dissonant Run", 0.501, 0.115)])
        #expect(classify(menu) == .mainMenu)
        #expect(tournamentOpenWord(in: menu)?.text == "OPEN" && battleInHand(menu) && menuGems(in: menu) == 292)
        let free = said([("BATTLE", 0.097, 0.900), ("Highest Wave: 4351", 0.502, 0.373), ("BATTLE", 0.502, 0.183)])
        #expect(tournamentOpenWord(in: free) == nil && !battleInHand(free))
        #expect(tournamentEntryKnown && RemoteCatalog().tournamentEntry)
    }

    @Test func theTournamentScreenAndItsTicketBoxAreRead() {
        let screen = said([("292", 0.433, 0.940), ("TOURNAMENT", 0.156, 0.900), ("Gold League", 0.499, 0.769), ("BATTLE", 0.520, 0.189),
                            ("Time left to join: 13m 20s", 0.499, 0.124), ("Tap To Return To Game", 0.500, 0.048)])
        #expect(isTournamentScreen(screen) && classify(screen) != .mainMenu)
        #expect(tournamentBattleButton(in: screen)?.box.midY ?? 0 < 0.2)
        #expect(tournamentTimeLeft(in: screen) == "13m 20s" && tournamentScreenLeague(in: screen) == "Gold" && menuGems(in: screen) == 292)
        #expect(tournamentReturnButton(in: screen) != nil)
        let box = said([("Buy Ticket", 0.501, 0.635), ("Get another ticket to try again and", 0.499, 0.482), ("20", 0.633, 0.360), ("Cancel", 0.362, 0.359)])
        let read = ticketBox(in: box)
        #expect(read?.price == 20 && read?.buy.text == "20" && read?.cancel.text == "Cancel")
        #expect(ticketBox(in: screen) == nil && !isTournamentScreen(box))
        // A gem count that is not a plain number is not taken for one.
        #expect(menuGems(in: said([("1.2K", 0.433, 0.940)])) == nil)
    }

}

extension SharedStateTests {
    /// A tournament asked for from the phone with a farm in hand is queued for the farm's end, with
    /// the farm kept to go back to; waiting for a battle, it is the battle started.
    @Suite struct TournamentStartTests {
        @Test func aTournamentStartIsQueuedForTheFarmsEnd() {
            let (optionsBefore, nextBefore, tournamentBefore, farmBefore) = (options, driver.nextTier, driver.nextTournament, driver.farmAfterTournament)
            defer { (options, driver.nextTier, driver.nextTournament, driver.farmAfterTournament) = (optionsBefore, nextBefore, tournamentBefore, farmBefore) }
            // (Plugged in, whatever the Mac the tests run on has: a tournament is not entered on a low battery.)
            let powerBefore = powerInATest
            defer { powerInATest = powerBefore }
            powerInATest = PowerState(charge: nil, onBattery: false)
            options = Options()
            options.stats = true
            driver.nextTournament = nil
            _ = takeDriverCommands()
            queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "tournament", when: "next", ticketGems: 30)))
            doDriverCommands(at: .battle)
            #expect(driver.nextTournament == 30 && driver.farmAfterTournament != nil && !options.tournament)
            driver.nextTournament = nil
            queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "tournament", ticketGems: 20)))
            doDriverCommands(at: .waitingForBattle)
            #expect(options.autoStart && options.tournament && options.ticketGems == 20 && driver.nextTournament == nil)
        }

        /// What these tests move, put back after each.
        private func putBackAfter(_ body: () -> Void) {
            let (optionsBefore, nextBefore, gemsBefore) = (options, driver.nextTier, driver.nextTournament)
            let (farmBefore, endBefore, watchBefore) = (driver.farmAfterTournament, driver.endForStart, driver.tournament)
            let (kindBefore, speedBefore, battleKindBefore) = (driver.nextKind, driver.nextSpeed, driver.battleKind)
            let (presetBefore, askedBefore) = (driver.nextPreset, driver.presetAsked)
            defer {
                (driver.nextPreset, driver.presetAsked) = (presetBefore, askedBefore)
                (driver.nextKind, driver.nextSpeed, driver.battleKind) = (kindBefore, speedBefore, battleKindBefore)
                (options, driver.nextTier, driver.nextTournament) = (optionsBefore, nextBefore, gemsBefore)
                (driver.farmAfterTournament, driver.endForStart, driver.tournament) = (farmBefore, endBefore, watchBefore)
            }
            options = Options()
            options.stats = true
            (driver.nextTier, driver.nextTournament, driver.farmAfterTournament, driver.endForStart) = (nil, nil, nil, false)
            (driver.nextKind, driver.nextSpeed) = (nil, nil)
            (driver.nextPreset, driver.presetAsked) = (nil, nil)
            // (Plugged in, whatever the Mac the tests run on has.)
            let powerBefore = powerInATest
            defer { powerInATest = powerBefore }
            powerInATest = PowerState(charge: nil, onBattery: false)
            body()
        }

        /// --tournament with a battle in hand: it waits for that battle's end, or ends it first.
        @Test func aTournamentAskedForAtTheStartWaitsForTheBattleFoundInHand() {
            putBackAfter {
                options.autoStart = true
                options.tournament = true
                options.ticketGems = 20
                queueAskedBattle(found: true)
                #expect(driver.nextTournament == 20 && !options.tournament && !driver.endForStart && driver.nextTier == nil)
                options.tournament = true
                options.ticketGems = 0
                options.startWhen = "now"
                queueAskedBattle(found: true)
                #expect(driver.nextTournament == 0 && driver.endForStart)
            }
        }

        /// With auto-restart off, a tournament asked for still comes after the battle in hand.
        @Test func aTournamentAskedForComesWithAutoRestartOff() {
            putBackAfter {
                #expect(!nextBattleComes(autoRestart: false) && nextBattleComes(autoRestart: true))
                driver.nextTournament = 0
                #expect(nextBattleComes(autoRestart: false))
            }
        }

        /// A tournament held back on battery is played with what was asked for with it, when it is entered.
        @Test func thePresetsOfATournamentHeldBackWaitWithIt() {
            let (cards, workshop) = (driver.nextCards, driver.nextWorkshop)
            defer { (driver.nextCards, driver.nextWorkshop) = (cards, workshop) }
            (driver.nextCards, driver.nextWorkshop) = ("Push", nil)
            #expect(presetsForNextBattle(tournamentHeld: false) && !presetsForNextBattle(tournamentHeld: true))
            (driver.nextCards, driver.nextWorkshop) = (nil, "Dissonant")
            #expect(presetsForNextBattle(tournamentHeld: false) && !presetsForNextBattle(tournamentHeld: true))
            (driver.nextCards, driver.nextWorkshop) = (nil, nil)
            #expect(!presetsForNextBattle(tournamentHeld: false))
        }

        /// After a tournament: the farm it broke into, whatever auto-restart is; with none broken
        /// into, a farm only while auto-restart is on.
        @Test func aTournamentEnteredFromTheMenuIsFollowedByAFarmOnlyWithAutoRestart() {
            let brokenInto = Driver.Farm(tier: 7, dissonant: nil), fromTheMenu = Driver.Farm(tier: 7, dissonant: nil, onlyWithRestart: true)
            #expect(farmGoesOn(brokenInto, autoRestart: false) && farmGoesOn(brokenInto, autoRestart: true))
            #expect(!farmGoesOn(fromTheMenu, autoRestart: false) && farmGoesOn(fromTheMenu, autoRestart: true))
            #expect(!farmGoesOn(Driver.Farm(tier: nil, dissonant: nil), autoRestart: false))
        }

        /// The battle asked for last is the one that comes: not the tournament asked for before it,
        /// nor, behind a tournament's battle, the farm it would have gone back to.
        @Test func aBattleAskedForAfterATournamentTakesItsPlace() {
            putBackAfter {
                driver.tournament = TournamentWatch()
                driver.nextTournament = 20
                _ = takeDriverCommands()
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(tier: 9, kind: "battle", when: "next")))
                doDriverCommands(at: .battle)
                #expect(driver.nextTier == 9 && driver.nextTournament == nil && driver.farmAfterTournament == nil)
                driver.tournament.tier = "5+"
                driver.farmAfterTournament = Driver.Farm(tier: 7, dissonant: nil)
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(tier: 10, kind: "battle", when: "next")))
                doDriverCommands(at: .battle)
                #expect(driver.farmAfterTournament == Driver.Farm(tier: 10, dissonant: nil))
            }
        }

        /// The upgrade preset a start names is the battle's it asks for: kept until that battle is started, and the
        /// battle in hand is bought by its own until then. (Until 2026-12-27 a start named none, and the agent sent it
        /// apart: at once from Start, so the farm in hand was bought by the next battle's list; from the queue only
        /// once the battle had begun, by when its perks had been set from the preset before.)
        @Test func theUpgradePresetOfABattleAskedForNextWaitsForThatBattle() throws {
            guard (try? loadUpgradeTable()) != nil else { return }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json")
            try Data(#"{ "Farm": { "buy": [] }, "Push": { "buy": [] } }"#.utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            putBackAfter {
                let upgradesBefore = driver.upgrades
                defer { driver.upgrades = upgradesBefore }
                driver.upgrades = nil
                (options.upgradePresets, options.upgrades) = (file.path, "auto")
                (driver.tournament, driver.battleKind) = (TournamentWatch(), .usual)
                _ = takeDriverCommands()
                var next = RemoteArgs(tier: 12, kind: "battle", when: "next")
                next.upgrades = "Push"
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: next))
                doDriverCommands(at: .battle)
                #expect(driver.nextTier == 12 && driver.nextPreset == "Push" && driver.presetAsked == nil && options.upgrades == "auto")
                #expect(perksAskedBy() == "auto")
                // As the battle is started it is taken, before its perks are looked at.
                takePresetNext()
                #expect(driver.nextPreset == nil && driver.presetAsked == "Push" && perksAskedBy() == "Push")
                // The battle in hand, asked for alone, lets a preset that waited go.
                driver.nextPreset = "Farm"
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "inHand")))
                doDriverCommands(at: .battle)
                #expect(driver.nextPreset == nil)
                // Waiting for a battle, the one asked for is the next thing: its preset is taken at once.
                var first = RemoteArgs(tier: 7, kind: "battle")
                first.upgrades = "Farm"
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: first))
                doDriverCommands(at: .waitingForBattle)
                #expect(driver.nextPreset == nil && driver.presetAsked == "Farm")
            }
        }

        /// --auto-start --tier 12 --dissonant utility over a usual battle in hand, and then a tournament asked for
        /// from the apps: the farm to go back to after it is the usual one in hand, not the run that was queued.
        @Test func aDissonantRunAskedForAtTheStartWaitsWithItsTierAndIsNotTheFarmInHand() {
            putBackAfter {
                (driver.tournament, driver.battleKind) = (TournamentWatch(), .usual)
                (options.autoStart, options.tier, options.dissonant) = (true, 12, "utility")
                queueAskedBattle(found: true)
                #expect(driver.nextTier == 12 && driver.nextKind == .dissonant("utility") && options.dissonant == nil)
                #expect(farmInHand()?.dissonant == nil)
                // As the battle asked for comes, its kind is the main menu's.
                takeKindNext()
                #expect(options.dissonant == "utility" && driver.nextKind == nil)
            }
        }

        /// So it is while a battle is waited for: the tournament asked for first had its gems spent.
        @Test func waitingForABattleTheOneAskedForLastIsStartedToo() {
            for args in [RemoteArgs(tier: 9, kind: "battle"), RemoteArgs(tier: 9, dissonant: "attack", kind: "dissonant"), RemoteArgs(kind: "inHand")] {
                putBackAfter {
                    (options.autoStart, options.tournament, options.ticketGems) = (true, true, 100)
                    _ = takeDriverCommands()
                    queueDriverCommand(DriverCommand(id: nil, name: "start", args: args))
                    doDriverCommands(at: .waitingForBattle)
                    #expect(!options.tournament && options.ticketGems == 0)
                }
            }
            putBackAfter {
                driver.farmAfterTournament = Driver.Farm(tier: 7, dissonant: nil)
                _ = takeDriverCommands()
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "inHand")))
                doDriverCommands(at: .battle)
                #expect(driver.farmAfterTournament == nil)
            }
        }

        /// Two starts in a row behind a usual battle: the second is what comes, and nothing of the first is left.
        @Test func aDissonantRunAskedForNextAndThenATournamentLeavesTheUsualFarmToGoBackTo() {
            putBackAfter {
                (driver.tournament, driver.battleKind) = (TournamentWatch(), .usual)
                _ = takeDriverCommands()
                var run = RemoteArgs(kind: "dissonant", when: "next")
                (run.tier, run.dissonant, run.speed) = (12, "utility", 4)
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: run))
                doDriverCommands(at: .battle)
                // The kind waits with the tier: what the farm in hand is, is not written over.
                #expect(driver.nextTier == 12 && driver.nextKind == .dissonant("utility") && options.dissonant == nil)
                #expect(farmInHand()?.dissonant == nil)
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "tournament", when: "next")))
                doDriverCommands(at: .battle)
                #expect(driver.nextTournament == 0 && driver.nextTier == nil && driver.nextKind == nil && driver.nextSpeed == nil)
                #expect(driver.farmAfterTournament?.dissonant == nil)
            }
        }

        @Test func theKindAskedForIsTheMainMenusOnceItsBattleIsTheOneThatComes() {
            putBackAfter {
                driver.tournament = TournamentWatch()
                _ = takeDriverCommands()
                var run = RemoteArgs(kind: "dissonant", when: "next")
                (run.tier, run.dissonant) = (12, "attack")
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: run))
                doDriverCommands(at: .battle)
                takeKindNext()
                #expect(options.dissonant == "attack" && driver.nextKind == nil)
                // A usual battle asked for behind a Dissonant run lets its kind go as it is started, not before.
                options.dissonant = "attack"
                var usual = RemoteArgs(kind: "battle", when: "next")
                usual.tier = 9
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: usual))
                doDriverCommands(at: .battle)
                #expect(options.dissonant == "attack" && driver.nextKind == .usual)
                takeKindNext()
                #expect(options.dissonant == nil)
            }
        }

        /// Asked as the battle fell: taken before RETRY, so that it is the battle that comes, and not one after it.
        @Test func whatSaysWhichBattleComesIsTakenBetweenABattlesEndAndTheNext() {
            putBackAfter {
                driver.tournament = TournamentWatch()
                (options.stats, options.autoRestart, driver.nextTier) = (true, true, nil)
                _ = takeDriverCommands()
                var start = RemoteArgs(kind: "battle", when: "now")
                (start.tier, start.speed) = (12, 4)
                var off = RemoteArgs()
                off.on = false
                var speed = RemoteArgs()
                speed.speed = 3
                queueDriverCommand(DriverCommand(id: nil, name: "setSpeed", args: speed))
                queueDriverCommand(DriverCommand(id: nil, name: "start", args: start))
                queueDriverCommand(DriverCommand(id: nil, name: "setAutoRestart", args: off))
                doDriverCommands(at: .battleOver)
                // Nothing is ended for it (there is no battle), and it comes by the main menu with its speed.
                #expect(driver.nextTier == 12 && driver.nextSpeed == 4 && !options.autoRestart)
                #expect(nextBattleComes(autoRestart: options.autoRestart))
                // What taps the game waits for a battle to tap in.
                #expect(takeDriverCommands().map(\.name) == ["setSpeed"])
            }
        }

        /// A start's speed is the battle's it asks for: the one in hand goes on at its own.
        @Test func aSpeedAskedForWithABattleToComeWaitsForIt() {
            let (chosen, phone) = (chosenGameSpeed, speedChosenByPhone)
            defer { (chosenGameSpeed, speedChosenByPhone) = (chosen, phone) }
            for kind in ["battle", "tournament"] {
                putBackAfter {
                    driver.tournament = TournamentWatch()
                    options.gameSpeed = 5
                    chosenGameSpeed = nil
                    var args = RemoteArgs(kind: kind, when: "next")
                    (args.tier, args.speed) = (9, 3)
                    _ = takeDriverCommands()
                    queueDriverCommand(DriverCommand(id: nil, name: "start", args: args))
                    doDriverCommands(at: .battle)
                    // Nothing of the battle in hand goes by it: the speed perk's raise is by what is chosen (`speedRaiseDue`).
                    #expect(options.gameSpeed == 5 && chosenGameSpeed == nil && driver.nextSpeed == 3, "\(kind)")
                    // As the battle asked for is started it is the one chosen, for its set-up to begin at.
                    takeSpeedNext()
                    #expect(chosenGameSpeed == 3 && driver.nextSpeed == nil, "\(kind)")
                    queueDriverCommand(DriverCommand(id: nil, name: "start", args: args))
                    doDriverCommands(at: .waitingForBattle)
                    #expect(options.gameSpeed == 3, "\(kind)")
                }
            }
        }
    }
}
