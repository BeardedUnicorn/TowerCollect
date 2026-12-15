// The one door between the tool and the game (GameIO.swift): a loop that works the game, run
// against a run of screens a test gives, and held to what it taps. No game, and no waiting.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words by their text and where their middle is (across, and UP from the bottom, as the
/// recogniser gives them).
private func words(_ given: [(String, Double, Double)]) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - 0.05, y: $0.2 - 0.01, width: 0.1, height: 0.02)) }
}

private func look(_ given: [(String, Double, Double)]) -> Look {
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: context.makeImage()!, words: words(given))
}

// The screens a tournament is entered through, as they were read (TournamentModeTests).
private let menu = [("292", 0.433, 0.940), ("BATTLE", 0.097, 0.900), ("OPEN", 0.087, 0.769), ("Highest Wave: 4351", 0.502, 0.373), ("BATTLE", 0.502, 0.183)]
private let menuInBattle = [("292", 0.433, 0.940), ("BATTLE", 0.097, 0.900), ("OPEN", 0.087, 0.769), ("Highest Wave: 4351", 0.502, 0.373), ("RESUME BATTLE", 0.502, 0.183)]
private let tournament = [("292", 0.433, 0.940), ("TOURNAMENT", 0.156, 0.900), ("Gold League", 0.499, 0.769), ("BATTLE", 0.520, 0.189),
                          ("Time left to join: 13m 20s", 0.499, 0.124), ("Tap To Return To Game", 0.500, 0.048)]
private func ticket(_ price: String) -> [(String, Double, Double)] {
    [("Buy Ticket", 0.501, 0.635), ("Get another ticket to try again and", 0.499, 0.482), (price, 0.633, 0.360), ("Cancel", 0.362, 0.359)]
}
// The battle screen: the tile with its tier over it, the speed in its strip, the health bar.
private let battle = [("242", 0.11, 0.858), ("x5.0", 0.70, 0.495), ("Tier 5+", 0.58, 0.45), ("Wave 1", 0.582, 0.432), ("29.09B / 29.09B", 0.30, 0.417)]

extension SharedStateTests {
@Suite struct GameIOTests {
    private func purposes(_ taps: [TapRecord]) -> [TapPurpose] { taps.map(\.purpose) }

    @Test func aTournamentIsEnteredWithATicketInHandByTheTrophyAndItsBattle() {
        let run = withScriptedGame([look(menu), look(tournament), look(battle)]) { enterTournament(ticketGems: 0) }
        #expect(run.result.done && run.result.message?.hasPrefix("entered with a ticket in hand") == true)
        // The trophy, then the tournament's BATTLE: two steps, and nothing that spends.
        #expect(purposes(run.taps) == [.step, .step])
        #expect(run.taps.allSatisfy { $0.kind == "tap" && !$0.sent })
    }

    @Test func aTicketIsBoughtOnlyWhenItsPriceReadsTheSameTwice() {
        // The box says 20, and 20 again: bought, and the battle is seen to start.
        let bought = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(ticket("20")), look(battle)]) { enterTournament(ticketGems: 50) }
        #expect(bought.result.done && bought.result.message?.contains("bought for 20 gems") == true)
        #expect(purposes(bought.taps) == [.step, .step, .ticket])
        // The price tapped is the box's own, where the second look found it.
        #expect(bought.taps.last?.across == 0.633)
        // 20, and then 200 (a digit dropped on the first look): cancelled, nothing spent.
        let misread = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(ticket("200")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!misread.result.done && misread.result.message?.contains("read as 20 gems and then as 200") == true)
        #expect(!purposes(misread.taps).contains(.ticket))
        // The Cancel is what is tapped in its place.
        #expect(misread.taps.contains { $0.across == 0.362 })
    }

    @Test func noTicketIsBoughtBeyondWhatIsAllowedOrFromABoxTheToolDidNotOpen() {
        let dear = withScriptedGame([look(menu), look(tournament), look(ticket("90")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!dear.result.done && dear.result.message?.contains("more than the 50 allowed") == true && !purposes(dear.taps).contains(.ticket))
        let none = withScriptedGame([look(menu), look(tournament), look(ticket("20")), look(tournament), look(menu)]) { enterTournament(ticketGems: 0) }
        #expect(!none.result.done && none.result.message?.contains("none was allowed") == true && !purposes(none.taps).contains(.ticket))
        // A box that was open before the tool pressed anything is cancelled, whatever it costs.
        let found = withScriptedGame([look(ticket("20")), look(tournament), look(menu)]) { enterTournament(ticketGems: 50) }
        #expect(!found.result.done && found.result.message?.contains("did not open") == true && !purposes(found.taps).contains(.ticket))
        // Never with a battle in hand: nothing at all is tapped.
        let inHand = withScriptedGame([look(menuInBattle)]) { enterTournament(ticketGems: 50) }
        #expect(!inHand.result.done && inHand.taps.isEmpty)
    }

    @Test func aTapIsWrittenDownWithWhatItWasForAndWhereItWent() {
        let record = TapRecord(kind: "burst", purpose: .upgrade, across: 0.25, down: 0.75, count: 6, sent: false)
        let line = tapLine(record, at: "2026-12-14T10-00-00-000", title: "Tier7-Wave12")
        #expect(line == #"{"across":0.25,"at":"2026-12-14T10-00-00-000","count":6,"down":0.75,"kind":"burst","purpose":"upgrade","sent":false,"title":"Tier7-Wave12"}"#)
        #expect(tapLine(TapRecord(kind: "tap", purpose: .step), at: "t", title: nil) == #"{"at":"t","kind":"tap","purpose":"step","sent":true}"#)
        // Nothing is sent to a test's game, nor under --observe; with neither, it is.
        #expect(sendsToGame)
        #expect(withScriptedGame([]) { sendsToGame }.result == false)
        observeOnly = true
        #expect(!sendsToGame)
        observeOnly = false
        #expect(throws: OptionError.self) { _ = try parseOptions(["--no-stats", "--observe"]) }
        #expect((try? parseOptions(["--observe"]))?.observe == true)
    }
}
}
