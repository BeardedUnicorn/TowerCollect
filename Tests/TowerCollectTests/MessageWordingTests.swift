// What the Mac app and the phone are sent is written for them (docs/development.md, "How a message is
// worded", since 2026-12-24): nothing of the command line or the disk, and a sentence as it is shown.
//
// Until then a reply, an event and a line of the log were written for a terminal ("--tier 14: the main
// menu stays on Tier 13", "(q to give up.)", "exports/b3-….json"), and the apps took out what they
// could. Held here for what can be made without a game: every event a phone is told, every event the
// dashboard says, and the replies that are worked out from what was found.

import Foundation
import Testing
@testable import towercollect

@Suite struct MessageWordingTests {
    /// What rule 2 keeps out: a flag, a key of the terminal, a file, the script, a process id.
    private static let forbidden = [#"--[a-z]"#, #"Ctrl-"#, #"\.json"#, #"\./capture"#, #"process \d"#]

    /// Why a message is not as an app shows it, or nil for one that is.
    private func fault(_ text: String) -> String? {
        for pattern in Self.forbidden where text.range(of: pattern, options: .regularExpression) != nil { return "has \(pattern)" }
        // After its mark (◆ ✦ 💨 …): the first letter is a capital. A figure may lead ("3 upgrade levels bought", "+5 gems").
        guard let first = text.unicodeScalars.first(where: { $0.isASCII && (CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)) }) else { return "has no word" }
        if CharacterSet.lowercaseLetters.contains(first) { return "begins with a small letter" }
        if text.hasSuffix(".") && !text.dropLast().contains(".") { return "is one sentence with a full stop" }
        return nil
    }

    private func faults(_ texts: [String]) -> [String] {
        texts.compactMap { text in fault(text).map { "\"\(text)\" \($0)" } }
    }

    /// Each kind a phone is told of, with fields as the capture records them.
    private var remoteEvents: [(kind: String, fields: [String: Any])] {
        let check = startCheck(freeGB: 34, recognition: nil, window: (800, 1185), gameVersion: 1326, lastGameVersion: 1320)
        return [
            ("battleStarted", ["by": "RETRY", "battle": 2]), ("battleStarted", ["by": "BATTLE"]), ("battleStarted", ["by": "seen", "wave": 14]),
            ("battleStarted", ["by": "Tournament"]), ("battleStarted", ["by": "Dissonant Run", "disabled": "Utility disabled"]), ("battleStarted", [:]),
            ("battleEnded", ["wave": 4321, "killedBy": "Boss", "by": "GAME STATS"]),
            ("battleEnded", ["wave": 771, "killedBy": "Tank", "by": "TOURNAMENT STATS", "league": "Gold", "rank": 6]), ("battleEnded", ["by": "main menu"]),
            ("tierPicked", ["tier": 14]), ("tierPicked", [:]),
            ("upgradePreset", ["to": "Farm"]), ("upgradePreset", ["to": ""]),
            ("relaunched", ["count": 1, "reason": "recognition"]), ("relaunched", ["count": 2, "reason": "stalled"]), ("relaunched", ["count": 3, "reason": "crash"]),
            ("playerPause", ["paused": true, "seconds": 12.5]),
            ("tournament", ["tier": "5+", "by": "tile"]), ("tournamentRank", ["rank": 6]), ("tournamentRank", [:]),
            ("cardPreset", ["to": "Farm", "by": "remote"]), ("workshopPreset", ["to": "Dissonant", "by": "remote"]),
            ("startCheck", ["warnings": check.warnings, "refusals": check.refusals]),
            ("batteryLow", ["charge": 14, "level": 15]), ("tournamentHeld", ["charge": 14, "least": 25]),
            ("slept", ["seconds": 1800.0]),
            ("presetNotSet", ["what": "Workshop", "preset": "Dissonant", "why": workshopSwitchSaid(.refused, "Dissonant").message ?? ""]),
            ("presetNotSet", ["what": "card", "preset": "Push", "why": ""]),
            ("tierNotAsAsked", ["asked": 9, "tier": 8]),
            ("waitingForBattle", [:]),
            ("battleEnded", ["wave": 5001, "killedBy": "Boss", "by": "GAME STATS", "endWave": 5000]), ("endWaveNotDone", ["endWave": 5000, "tries": 3, "why": "The game's menu did not open"]),
            ("battleNotStarted", ["why": "the Workshop tab is showing, and there is no known way from it to the Battle tab"]),
        ]
    }

    @Test func everyEventAPhoneIsToldNamesNoFlagFileOrKeyAndBeginsWithACapital() {
        let said = remoteEvents.map { ($0.kind, remoteEvent($0.kind, $0.fields, title: "Tier7-Wave743")?.title) }
        // Every kind there is has been asked for, and each is said in words of its own (not by its kind).
        #expect(Set(said.map(\.0)) == remoteEventKinds)
        #expect(said.allSatisfy { $0.1 != nil && $0.1 != $0.0 })
        #expect(faults(said.compactMap(\.1)) == [])
    }

    @Test func whatStartedABattleIsAFieldAndTheTitleOnlySaysIt() {
        #expect(remoteEvent("battleStarted", ["by": "RETRY"], title: nil)?.by == "RETRY")
        #expect(remoteEvent("battleStarted", ["by": "RETRY"], title: nil)?.title == "A battle was started by RETRY")
        #expect(remoteEvent("battleStarted", ["by": "seen"], title: nil)?.by == "seen")
        #expect(remoteEvent("battleStarted", ["by": "Dissonant Run"], title: nil)?.title == "A Dissonant run was started")
        // Only a battle's start says who started it.
        #expect(remoteEvent("cardPreset", ["to": "Farm", "by": "remote"], title: nil)?.by == nil)
    }

    @Test func everyEventTheDashboardSaysNamesNoFlagFileOrKeyAndBeginsWithACapital() {
        let events: [(String, [String: Any])] = [
            ("battleEnded", ["wave": 4321, "killedBy": "Boss", "by": "GAME STATS"]), ("battleEnded", ["by": "main menu"]),
            ("battleEnded", ["wave": 771, "killedBy": "Tank", "by": "TOURNAMENT STATS", "league": "Gold", "rank": 6]),
            ("tournamentRank", ["rank": 6]),
            ("upgradeInfo", ["stat": "Health", "level": 5, "maxLevel": 6000, "details": [["label": "Bonus", "value": "x2"]]]), ("upgradeInfo", [:]),
            ("adGems", ["claimed": 1, "gemsBefore": 697, "gemsAfter": 703]), ("adGems", ["claimed": 2]),
            ("floatingGem", ["gemsBefore": 10, "gemsAfter": 12]), ("floatingGem", [:]),
            ("statsSweep", ["rows": 120, "seconds": 9.0]),
            ("stallCheck", ["screen": "main menu"]),
            ("upgradeVisit", ["levels": 3, "cost": 1200.0]),
            ("roundStats", ["rows": 80, "sections": ["Battle Report": ["Coins Earned": "1.2M", "Real Time": "1h 2m 3s"]], "misread": ["Damage/Thorns": "12O"]]),
            ("perkBar", ["wave": 2417, "next": 2453, "taken": 0, "fromStart": false, "start": true]),
            ("perkBar", ["wave": 794, "next": 858, "taken": 7, "fromStart": true]), ("perkBar", ["wave": 1320, "next": 1403, "taken": 1, "fromStart": false]),
            ("perkWaiting", ["wave": 197]),
            ("perkChoice", ["picked": 2, "waited": 41.0]), ("perkChoice", ["picked": 0, "waited": 300.0]),
            ("perks", ["distinct": 3, "new": [["perk": "x1.15 All Coin Bonuses", "raw": "x1.74 all coins bonuses"]], "autoPick": true]),
            ("tournament", ["tier": "5+"]),
            ("heatBar", ["wave": 60, "next": 90]),
            ("tournamentHeat", ["opened": false]), ("tournamentHeat", [:]),
            ("tournamentHeat", ["heat": [["name": "Enemy Health", "level": 3]], "changed": [["name": "Enemy Health", "was": 2, "level": 3]], "overheat": [["name": "Knockback Resist", "wave": 400]]]),
            ("tournamentHeat", ["heat": [[String: Any]](), "closed": false]),
            ("secondWind", ["count": 1]), ("secondWind", ["count": 2, "beforeWatching": true]),
            ("demonMode", ["count": 1, "byTool": true]), ("demonMode", ["count": 1, "beforeWatching": true]),
            ("demonModeTap", ["tapped": true, "buttonAfter": "active"]), ("demonModeTap", ["tapped": false]),
            ("demonModeTap", ["tapped": true, "buttonAfter": "none", "reason": "boss due at wave 32"]),
            ("nukeTap", ["buttonAfter": "none", "reason": "health 41% (7.17B / 17.08B)"]), ("nukeTap", ["buttonAfter": "ready"]), ("shieldHold", ["tap": "Nuke"]),
            ("demonModeWaiting", [:]), ("demonModeOff", ["missing": ["Second Wind", "Demon Mode"]]), ("demonModeUnconfirmed", [:]),
            ("barrageTap", ["buttonAfter": "none", "reason": "a boss is alive, and one hit of it would end the tower (24.30B / 6.95B, a hit at wave 16 is 2.95e+10)"]),
            ("barrageTap", ["buttonAfter": "ready"]), ("barrageOff", ["lab": 0]),
            ("deathDefy", ["count": 3]), ("energyShieldHit", ["count": 1]), ("nuke", ["count": 1, "byTool": true]), ("nuke", ["count": 1, "beforeWatching": true]),
            ("lifeSaves", ["order": ["Second Wind", "Energy Shield", "Death Defy"], "orderIsDefault": false, "automations": ["Smart Nuke Automation"]]),
            ("relaunched", ["reason": "recognition", "count": 2]), ("relaunched", ["reason": "stalled"]), ("relaunched", ["reason": "crash"]),
            ("presetNotSet", ["what": "card", "preset": "Push", "why": cardSwitchSaid(.unknown(["Farm", "Dissonant"]), "Push").message ?? ""]),
            ("recogniserRestart", [:]),
        ]
        let said = events.map { gameEvent($0.0, $0.1)?.text }
        #expect(!said.contains(nil))
        #expect(faults(said.compactMap { $0 }) == [])
        // The marks the apps style an event by are where they were.
        #expect(gameEvent("secondWind", ["count": 1])?.text.hasPrefix("💨 ") == true)
        #expect(gameEvent("demonMode", ["count": 1])?.text.hasPrefix("😈 ") == true)
        #expect(gameEvent("floatingGem", [:])?.text.hasPrefix("◆ ") == true)
        #expect(gameEvent("heatBar", ["next": 90])?.text.hasPrefix("🔥 ") == true)
        #expect(gameEvent("perkWaiting", [:])?.text.hasPrefix("✦ ") == true)
    }

    /// Until 2026-12-26 a tap of Demon Mode said nothing of why, and Nuke's and a tap held for the shield were not said.
    @Test func aTapOfDemonModeOrNukeSaysWhyAndATapHeldForTheShieldSaysThatItWaits() {
        let tap = { (reason: String, after: String) in gameEvent("demonModeTap", ["tapped": true, "buttonAfter": after, "reason": reason, "wave": 31]) }
        #expect(tap("boss due at wave 32", "none")?.text == "😈 Demon Mode tapped: boss due at wave 32")
        #expect(tap("boss due at wave 32", "none")?.wave == 31)
        // The figures behind it are in the run's log.
        #expect(tap("one hit would end it (33.12B / 16.61B, a hit at wave 33 is 6.64e+10)", "none")?.text == "😈 Demon Mode tapped: one hit would end it")
        #expect(tap("health 36% (23.65B / 64.15B)", "enabled")?.text == "😈 Demon Mode tapped: health 36%. Its button still shows")
        // A run recorded before the reason was kept.
        #expect(gameEvent("demonModeTap", ["tapped": true, "buttonAfter": "active"])?.text == "😈 Demon Mode tapped")
        #expect(gameEvent("nukeTap", ["buttonAfter": "none", "reason": "one hit would end it (105.49B / 17.63B, a hit at wave 43 is 1.17e+11)", "title": "Tier15-Wave43"])?.text == "☢️ Nuke tapped: one hit would end it")
        #expect(gameEvent("nukeTap", ["buttonAfter": "ready", "reason": "health 41% (7.17B / 17.08B)"])?.text == "☢️ Nuke tapped: health 41%. Its button still shows")
        #expect(gameEvent("shieldHold", ["tap": "Nuke", "wave": 43])?.text == "🛡️ Nuke waits: the Energy Shield is ready to take the next hit")
        #expect(gameEvent("shieldHold", ["tap": demonModeName])?.text == "🛡️ Demon Mode waits: the Energy Shield is ready to take the next hit")
    }

    @Test func theRepliesWorkedOutFromWhatWasFoundAreSentencesForAToast() {
        var replies: [String] = [onlyWatchingText]
        let cards: [CardSwitch] = [.switched, .already, .refused, .unknown(["Farm", "Push"]), .unknown([]), .unread]
        replies += cards.compactMap { cardSwitchSaid($0, "Farm").message }
        let workshop: [WorkshopSwitch] = [.switched, .already, .refused, .unknown(["Farm"]), .unread, .battleInHand, .unsure(["Farm", "Push"]), .guarded("not on the name of the Workshop preset Farm")]
        replies += workshop.compactMap { workshopSwitchSaid($0, "Farm").message }
        // A ticket that is not bought says that nothing was spent, each way it can be refused.
        let verdicts = [ticketVerdict(price: 50, again: 500, allowed: 100, held: 900, opened: true), ticketVerdict(price: 50, again: nil, allowed: 100, held: 900, opened: true),
                        ticketVerdict(price: 50, again: 50, allowed: 100, held: 900, opened: false), ticketVerdict(price: 0, again: 0, allowed: 100, held: 900, opened: true),
                        ticketVerdict(price: 90, again: 90, allowed: 50, held: 900, opened: true), ticketVerdict(price: 90, again: 90, allowed: 0, held: 900, opened: true),
                        ticketVerdict(price: 90, again: 90, allowed: 100, held: 40, opened: true)]
        let refusals = verdicts.compactMap { verdict -> String? in if case .refuse(let why) = verdict { return why } else { return nil } }
        #expect(refusals.count == verdicts.count && refusals.allSatisfy { $0.hasSuffix("Nothing was spent") })
        replies += refusals
        if let held = PowerState(charge: 4, onBattery: true).tournamentRefusal { replies.append(held) }
        // Why a capture is not begun, and what it says of the game as it starts.
        let full = startCheck(freeGB: 3.4, recognition: "no answer", window: (800, 1185), gameVersion: 1326, lastGameVersion: 1320)
        replies += full.refusals + full.warnings
        // How much of a battle is filmed, which is the Every wave switch's answer.
        let t7 = CoverageKey(tier: 7, tournament: false, build: 1320)
        replies += [collectMode(asked: "full", key: t7, coverage: nil, enough: 3, every: 50).1, collectMode(asked: "lean", key: t7, coverage: nil, enough: 3, every: 50).1,
                    collectMode(asked: "auto", key: nil, coverage: nil, enough: 3, every: 50).1, collectMode(asked: "auto", key: t7, coverage: [t7: 2], enough: 3, every: 50).1,
                    collectMode(asked: "auto", key: t7, coverage: [t7: 9], enough: 3, every: 50).1]
        if case .refused(let reply) = readRemoteLine(Data(#"{"type":"cmd","id":"7","name":"setSpeed","args":{"speed":"fast"}}"#.utf8)), let message = reply.message { replies.append(message) }
        replies.append(exportRefusedText)
        #expect(replies.count >= 30)
        #expect(faults(replies) == [])
    }

    @Test func aLineOfEveryWaveIsRoutineAsItWasWrittenBeforeAndAsItIsNow() {
        let routine = [
            // The export kept, every five minutes: as a run before 2026-12-24 wrote it, and since.
            "02:10:11  ⇩ export kept (rewrite, battle 3): exports/b3-2026-12-20T02-10-11-104-rewrite.json, written 2s ago, card preset Farm, 380 kB",
            "02:10:11  ⇩ Game export saved (battle 3)",
            "02:10:12  ♥ max health 1.20M → 1.31M (x1.09), now 1.31M / 1.31M", "02:10:12  ♥ Max health 1.20M → 1.31M (x1.09), now 1.31M / 1.31M",
            "02:10:13  ▲ Damage +3 → 57 for $1.20K", "02:10:13  ! Health +2 of 5 → 40 (stopped at +2 of 5)",
            "02:10:14  ⓘ Health at wave 40: level 12 of 6000",
            "round stats: left unread, its letter read as a digit and not spelled by the drawings: Damage/Thorns (read as 12O)",
            "Round stats: left unread, its letter read as a digit and not spelled by the drawings: Damage/Thorns (read as 12O)",
            "the film of STATS did not cover the list (the last frame is not at the list's end): the next wave's is made as usual.",
            "02:10:15  ! The film of STATS did not cover the list (the last frame is not at the list's end): the next wave's is made as usual.",
            "the sweep of STATS lacks 2 of the list's 120 rows: Thorns, Orbs.", "The sweep of STATS lacks 2 of the list's 120 rows: Thorns, Orbs.",
            "the game's window came forward past 2 others (place 3 → 0 from the top) after a click, 0.20 s after the last click.",
            "The game's window came forward past 2 others (place 3 → 0 from the top) after a click, 0.20 s after the last click.",
            "02:10:16  STATS swept: 118 rows in 9 sections, 110 read by glyph, in 9s.", "STATS incomplete read",
            "            next: Health, 3 more for $2.10K",
        ]
        #expect(routine.filter { !LogLine.routine(of: $0) } == [])
        let news = [
            "02:11:00  ! The Mac is on battery at 14%. Text recognition has stopped at about 11% and less: plug it in.",
            "02:11:01  The battle has ended: the game shows GAME STATS, at wave 4321, killed by Boss. Stopping.",
            "02:11:02  ◆ Ad gem claimed (+5 gems): the gem counter went 697 → 702. 1.2s away from STATS.",
            "02:11:03  Waiting for a battle to start. Start one now; it will be paused at once.",
            "02:11:04  The game is at x5.0",
        ]
        #expect(news.filter { LogLine.routine(of: $0) } == [])
    }

    @Test func whichKeyStopsTheRunIsForTheTerminalAlone() {
        let terminal = [
            "  q or Ctrl-C to stop", "  Ctrl-C to stop", "  to stop    Ctrl-C here, or hold Escape for a second in any app", "  to stop    hold Escape for a second in any app",
            "(q to give up.)", "(Ctrl-C to give up.)", "(u to carry on.)",
            // Where the run writes is said in the terminal as it starts, and to the apps once, as it stops.
            "  writing to /Users/someone/TowerCollect/out/2026-12-24T02-10-11",
            // A run recorded before 2026-12-24 had the key on the line with the news: it stays out, as it was.
            "Waiting for a battle to start. Start one now; it will be paused at once. (q to give up.)",
        ]
        #expect(terminal.filter { !LogLine.terminalOnly($0) } == [])
        let forTheApps = [
            "Waiting for a battle to start. Start one now; it will be paused at once.",
            "02:11:05  ! Paused: the game is at x0.0 and the capture is not looking or tapping.",
            "02:11:05  ! paused: the game is at x0.0 and the script is not looking or clicking. Press u to carry on.",
            "02:11:06  Carrying on: the game is at x5.0", "Stopped. The run is in /Users/someone/TowerCollect/out/2026-12-24T02-10-11",
            "02:11:07  ! The upgrade panel was not found, or its multiplier would not go to x1: nothing bought.",
        ]
        #expect(forTheApps.filter { LogLine.terminalOnly($0) } == [])
    }

    @Test func aLinesKindIsToldFromItsMarkWhateverItsFirstLetter() {
        #expect(LogLine.kind(of: "01:59:43  ! no window owned by \"The Tower\" is on screen") == .warning)
        #expect(LogLine.kind(of: "01:59:43  ! The game's window is not on screen") == .warning)
        #expect(LogLine.kind(of: "01:59:44  ✗ text recognition is failing: no answer") == .problem)
        #expect(LogLine.kind(of: "01:59:44  ✗ Text recognition is failing: no answer") == .problem)
        #expect(LogLine.kind(of: "01:59:45  ⇩ Game export saved (battle 3)") == .note)
        #expect(LogLine.kind(of: "04:19:28  T1 W    3 │ B 93 F  5") == .wave)
    }
}
