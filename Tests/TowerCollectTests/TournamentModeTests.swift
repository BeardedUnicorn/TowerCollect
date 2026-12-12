// Tournaments for a phone and the Mac app: the account's from the game's export, a battle's league,
// heat and rank, its end box's OK, and a start of one, which this build refuses, tapping nothing.
// None of it reads a picture.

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
        #expect(remoteEvent("tournamentRank", ["rank": 6], title: nil)?.title == "The tournament rank: 6")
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

    /// Until the tournament's screens are known, entering one is refused, and nothing is tapped or bought.
    @Test func enteringOneIsRefusedUntilItsScreensAreKnown() {
        #expect(!tournamentEntryKnown)
        let entered = enterTournament(ticketGems: 50)
        #expect(!entered.done && (entered.message ?? "").contains("No ticket was used and nothing was bought"))
        #expect(RemoteCatalog().tournamentEntry == false)
    }
}

extension SharedStateTests {
    /// A tournament asked for from the phone is refused while its screens are not known, and nothing
    /// is changed by it: no battle queued, no start.
    @Suite struct TournamentStartTests {
        @Test func aTournamentStartChangesNothingYet() {
            let (optionsBefore, nextBefore, tournamentBefore) = (options, driver.nextTier, driver.nextTournament)
            defer { (options, driver.nextTier, driver.nextTournament) = (optionsBefore, nextBefore, tournamentBefore) }
            options = Options()
            options.stats = true
            driver.nextTournament = nil
            _ = takeDriverCommands()
            queueDriverCommand(DriverCommand(id: nil, name: "start", args: RemoteArgs(kind: "tournament", when: "next", ticketGems: 30)))
            doDriverCommands(at: .battle)
            #expect(driver.nextTournament == nil && !options.autoStart && !options.tournament)
        }
    }
}
