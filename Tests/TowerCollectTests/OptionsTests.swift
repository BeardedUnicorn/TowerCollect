// The command line: what is taken, and what is refused with a message instead of being passed
// as something else.

import Foundation
import Testing
@testable import towercollect

@Suite struct OptionsTests {
    private func refused(_ arguments: String...) -> String? {
        do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
    }

    /// A run by hand links to the agent when the agent's socket is there: a socket, not a file of the name.
    @Test func aRunByHandLinksToTheAgentWhenItsSocketIsThere() throws {
        let folder = NSTemporaryDirectory() + "tc-link-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let path = folder + "/remote.sock"
        #expect(!linkToTheAgent(path))
        FileManager.default.createFile(atPath: path, contents: Data())
        #expect(!linkToTheAgent(path))
        try FileManager.default.removeItem(atPath: path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(listener) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            for (index, byte) in path.utf8.prefix(bytes.count - 1).enumerated() { bytes[index] = byte }
        }
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        #expect(bound == 0)
        #expect(linkToTheAgent(path))
    }

    /// Everything is collected unless told otherwise: a bare command line is the whole run, each
    /// part has its --no- switch, and a one-off mode is left as it was.
    @Test func everythingIsOnByDefault() throws {
        let bare = try parseOptions([])
        #expect(bare.stats && bare.everyWave && bare.perkList && bare.upgrades == "auto" && bare.gems && bare.demonOnSecondWind)
        #expect(try !parseOptions(["--no-perk-list"]).perkList)
        #expect(try parseOptions(["--no-upgrades"]).upgrades == nil)
        #expect(try !parseOptions(["--no-gems"]).gems)
        #expect(try !parseOptions(["--no-demon"]).demonOnSecondWind)
        let passive = try parseOptions(["--no-stats"])
        #expect(!passive.stats && !passive.perkList && passive.upgrades == nil && !passive.gems)
        let replay = try parseOptions(["--replay", "runs/one"])
        #expect(!replay.stats && !replay.gems && replay.upgrades == nil)
        #expect(try parseOptions(["--once"]).once)
        // --stats is the default, so the switch is gone and says so; --no-stats stays.
        #expect(refused("--stats")?.hasPrefix("--stats is no more") == true)
    }

    /// What the battle screen as home replaced is refused, saying what took its place.
    @Test func aDissonantRunIsStartedFromTheMainMenu() throws {
        #expect(try parseOptions(["--auto-start", "--dissonant"]).dissonant == "keep")
        #expect(try parseOptions(["--auto-start", "--dissonant", "utility", "--tier", "7"]).dissonant == "utility")
        #expect(try parseOptions(["--auto-start", "--dissonant", "--tier", "7"]).tier == 7)
        #expect(refused("--dissonant") != nil)
        #expect(refused("--auto-start", "--dissonant", "labs") != nil)
        #expect(try parseOptions(["--auto-start", "--dissonant", "none"]).dissonant == "keep")
        #expect(try parseOptions(["--auto-start", "--dissonant", "Keep"]).dissonant == "keep")
        #expect(try parseOptions(["--keep-speed"]).keepSpeed)
        #expect(try !parseOptions([]).keepSpeed)
    }

    @Test func theOptionsOfStayingOnStatsAreRefused() throws {
        for flag in [["--utility-every", "4"], ["--survival-every", "4"], ["--health-trace", "3,50"], ["--stats-sweep", "5"], ["--no-health-looks"]] {
            let message: String? = { do { _ = try parseOptions(flag); return nil } catch { return (error as? OptionError)?.message } }()
            #expect(message?.hasPrefix("\(flag[0]) is no more") == true, "\(flag[0])")
        }
        #expect(try parseOptions(["--no-health-trace"]).noHealthTrace)
        #expect(try !parseOptions([]).noHealthTrace)
        #expect(try parseOptions(["--no-tower-stats-pass"]).noTowerStatsPass)
        #expect(try parseOptions(["--info-survey"]).infoSurvey)
        #expect(try parseOptions(["--coin-bonuses-read", "a.png"]).coinBonusesRead == "a.png")
    }

    @Test func anOrdinaryCommandLineIsTaken() throws {
        let options = try parseOptions(["--out", "runs/one", "--hours", "1.5", "--speed", "5.0", "--keep-every", "10"])
        #expect(options.stats && options.everyWave)
        #expect(options.outDir == "runs/one")
        #expect(options.hours == 1.5)
        #expect(options.gameSpeed == 5)
        #expect(options.keepEvery == 10)
        // Where the game is driven a look is every half second unless another interval is given.
        #expect(options.interval == 0.5)
        #expect(try parseOptions(["--interval", "3"]).interval == 3)
    }

    @Test func aSizeOrAListIsTakenWhole() throws {
        #expect(try parseOptions(["--reopen", "0.9,0.1,0.5,0.6"]).reopen == [0.9, 0.1, 0.5, 0.6])
    }

    /// A field that is not a number was once dropped, and the rest passed as the list: real
    /// clicks then went somewhere else.
    @Test func aListWithAFieldThatIsNotANumberIsRefused() {
        #expect(refused("--reopen", "0.9,0.1,O.5,0.6,0.8") != nil)
        #expect(refused("--reopen", "0.9,0.1,0.5") != nil)
        #expect(refused("--reopen", "0.9,0.1,,0.5,0.6") != nil)
        #expect(refused("--reopen", "0.9,0.1,0.5,1.6") != nil)
    }

    /// "inf" is a number to Double. As a speed it crashed the driver; as a time it never ended.
    @Test func aNumberWithoutEndIsRefused() {
        #expect(refused("--speed", "inf") != nil)
        #expect(refused("--speed", "1e20") != nil)
        #expect(refused("--speed", "nan") != nil)
        #expect(refused("--interval", "inf") != nil)
        #expect(refused("--hours", "inf") != nil)
        #expect(refused("--speed", "0") != nil)
    }

    @Test func anOptionWithNoValueSaysSo() {
        #expect(refused("--out") == "--out needs a value")
        // The next option is not its value.
        #expect(refused("--out", "--gems") == "--out needs a value")
        #expect(refused("--no-such-option") == "unknown option: --no-such-option")
    }

    /// These were once taken and did nothing: --once with the game driven ran until it was stopped.
    /// A refusal names what stopped the driving: --no-stats, or the one-off mode given.
    @Test func anOptionThatWouldDoNothingIsRefused() throws {
        #expect(try !parseOptions(["--once"]).stats)
        #expect(refused("--no-stats", "--speed", "5.0") == "--speed does not go with --no-stats")
        #expect(refused("--no-stats", "--no-setup") == "--no-setup does not go with --no-stats")
        #expect(refused("--no-stats", "--foreground-clicks") == "--foreground-clicks does not go with --no-stats")
        #expect(refused("--no-stats", "--demon-on-second-wind") == "--demon-on-second-wind does not go with --no-stats")
        #expect(try parseOptions(["--demon-on-second-wind"]).demonOnSecondWind)
        #expect(refused("--replay", "runs/one", "--gems") == "--gems does not go with --replay")
        // The views drawn as text went with the terminal dashboard's program.
        #expect(refused("--replay", "runs/one", "--render", "120x34")?.hasPrefix("--render is no more") == true)
        // --browse opens the dashboard on the runs there are: its folder is optional.
        let browse = try parseOptions(["--browse"])
        #expect(browse.browse && browse.browseDir == nil && !browse.stats)
        #expect(try parseOptions(["--browse", "out/2026-12-05T12-13-20"]).browseDir == "out/2026-12-05T12-13-20")
        #expect(try parseOptions(["--browse", "--plain"]).browseDir == nil)
        #expect(refused("--browse", "--replay", "runs/one") != nil)
        // --remote tells a capture, a replay or a browse to the Mac agent: its socket is optional.
        let remote = try parseOptions(["--remote"])
        #expect(remote.remote == defaultRemoteSocket && remote.stats)
        #expect(try parseOptions(["--remote", "/tmp/agent.sock", "--auto-start"]).remote == "/tmp/agent.sock")
        #expect(try parseOptions(["--browse", "--remote"]).remote == defaultRemoteSocket)
        #expect(try parseOptions(["--replay", "runs/one", "--remote", "/tmp/agent.sock"]).remote == "/tmp/agent.sock")
        #expect(refused("--once", "--remote") == "--remote does not go with --once")
        #expect(refused("--remote", "--no-remote") == "--no-remote does not go with --remote")
        #expect(try parseOptions(["--auto-start", "--tier", "7", "--start-when", "now"]).startWhen == "now")
        #expect(try parseOptions(["--auto-start", "--tier", "7"]).startWhen == "next")
        #expect(refused("--start-when", "now") == "--start-when goes with --auto-start: it says when the battle asked for is started")
        #expect(refused("--auto-start", "--start-when", "later") != nil)
        #expect(try parseOptions(["--no-remote"]).remote == nil)
        // --history-json prints the runs and exits: it drives nothing, and its folder is optional.
        let history = try parseOptions(["--history-json"])
        #expect(history.historyJson && history.historyDir == nil && !history.stats)
        #expect(try parseOptions(["--history-json", "out"]).historyDir == "out")
        #expect(refused("--history-json", "--remote") == "--remote does not go with --history-json")
        // --card-preset switches the cards from the main menu and exits: no run, no remote.
        let cards = try parseOptions(["--card-preset", "Farm"])
        #expect(cards.cardPresetOnce == "Farm" && !cards.stats && !cards.gems)
        let dissonant = try parseOptions(["--dissonant-cards", "Attack"])
        #expect(dissonant.dissonantCardsOnce == "attack" && !dissonant.stats && !dissonant.gems)
        let deck = try parseOptions(["--cards-set", "Push", "--upgrade-presets", "other.json"])
        #expect(deck.cardsSetOnce == "Push" && deck.upgradePresets == "other.json" && !deck.stats && !deck.gems)
        let perks = try parseOptions(["--perks-set", "Dissonant Utility"])
        #expect(perks.perksSetOnce == "Dissonant Utility" && !perks.stats && !perks.gems)
        #expect(refused("--dissonant-cards", "orbs") == "--dissonant-cards takes the tab the run goes without: attack, defense, utility or weapons")
        // --cards-probe looks at the Cards screen of a battle and exits; what it waits for is optional.
        #expect(try parseOptions(["--cards-probe"]).cardsProbe == .any)
        let probe = try parseOptions(["--cards-probe", "boss"])
        #expect(probe.cardsProbe == .boss && !probe.stats && !probe.gems)
        #expect(try parseOptions(["--card-swap", "Cash, Land Mine Stun"]).cardSwapOnce == CardSwapOrder(out: "Cash", put: "Land Mine Stun"))
        #expect(refused("--card-swap", "Cash")?.hasPrefix("--card-swap takes two cards") == true)
        #expect(refused("--cards-probe", "elite") == "--cards-probe takes boss or clear, or nothing")
        #expect(refused("--card-preset", "Farm", "--remote") == "--remote does not go with --card-preset")
        #expect(refused("--card-preset", "Farm", "--auto-start") == "--auto-start does not go with --card-preset")
        #expect(refused("--browse", "--gems") == "--gems does not go with --browse")
        // Each is taken where it does something.
        #expect(try parseOptions(["--once"]).once)
        let options = try parseOptions(["--no-setup", "--foreground-clicks", "--speed", "1.5"])
        #expect(options.noSetup && options.foregroundClicks && options.gameSpeed == 1.5)
    }

    /// An option and the switch that leaves it out are refused together, and --dry-run by itself.
    @Test func anOptionAndItsOppositeAreRefused() throws {
        #expect(refused("--gems", "--no-gems") == "--gems does not go with --no-gems")
        #expect(refused("--upgrades", "auto", "--no-upgrades") == "--upgrades does not go with --no-upgrades")
        #expect(refused("--perk-list", "--no-perk-list") == "--perk-list does not go with --no-perk-list")
        #expect(refused("--demon-on-second-wind", "--no-demon") == "--demon-on-second-wind does not go with --no-demon")
        #expect(refused("--speed", "5", "--keep-speed") == "--speed does not go with --keep-speed")
        #expect(refused("--no-gems", "--no-upgrades", "--no-demon", "--no-perk-list") == nil)
        #expect(refused("--dry-run")?.hasPrefix("--dry-run goes with --mend, --repair, --fold-names or --prune") == true)
        #expect(refused("--mend", "out", "--dry-run") == nil)
        #expect(refused("--repair", "out", "--dry-run") == nil)
        #expect(refused("--help") == nil)
        #expect(refused("--version") == nil)
    }

    /// The tool says the version it was built from, which is not always the one its checkout is at now.
    @Test func theToolSaysTheVersionItWasBuiltFrom() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tools"), withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("towercollect"), stamp = folder.appendingPathComponent("towercollect.version")
        let script = folder.appendingPathComponent("tools/version.sh")
        try "#!/bin/sh\n[ -z \"$1\" ] && echo 0.2.9 || echo b0b0b0b\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try "".write(to: program, atomically: true, encoding: .utf8)
        // Built by hand: no stamp, and the checkout is asked.
        #expect(buildOf(program: program, checkout: folder) == ToolBuild(version: "0.2.9", commit: "b0b0b0b"))
        // Stamped as it was built: that is what it is, wherever the checkout is by now.
        try "0.2.7 a5ced3c\n".write(to: stamp, atomically: true, encoding: .utf8)
        #expect(buildOf(program: program, checkout: folder) == ToolBuild(version: "0.2.7", commit: "a5ced3c"))
        #expect(buildOf(program: program, checkout: folder).words == "0.2.7 (a5ced3c)")
        // Built again by hand since: the stamp is of the build before.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: stamp.path)
        #expect(buildOf(program: program, checkout: folder).version == "0.2.9")
        // With neither, it says that it does not know.
        #expect(buildOf(program: nil, checkout: nil) == ToolBuild())
        #expect(ToolBuild().words == "of no version known")
    }

    /// The list --help prints names every option the parser takes: the parser's own source is
    /// read for them, so an option added there and not to the list fails here.
    @Test func theOptionListNamesEveryOptionTheParserTakes() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/towercollect/Options.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        // The parser's cases, from where it begins to take the flags up to where it has done.
        let cases = text.components(separatedBy: "while !args.isEmpty {").dropFirst().first?.components(separatedBy: "default: throw OptionError(\"unknown option").first ?? ""
        let taken = Set(cases.split(separator: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case \"--") }
            .flatMap { line in line.components(separatedBy: "\"").filter { $0.hasPrefix("--") } })
        #expect(taken.count > 60)
        // (An option that is no more is refused with what took its place: it is not in the list.)
        let missing = taken.filter { flag in !usageText.contains("  \(flag)") && refused(flag)?.contains("is no more") != true }
        #expect(missing.isEmpty, "not in the option list (Usage.swift): \(missing.sorted())")
    }

    /// A start by ./capture after a crash does not do again what the first start's options asked for once.
    @Test func whatWasAskedForOnceIsNotDoneAgainOnAStartAfterACrash() throws {
        // --start-when now: the battle in hand may be the one that was asked for. It is not ended.
        let ended = try parseOptions(["--auto-start", "--tier", "8", "--start-when", "now", "--auto-restart"])
        let again = optionsOnRelaunch(ended, done: DoneBefore(battleStarted: true))
        #expect(again.startWhen == "next" && again.askedBattleDone && again.autoStart && again.tier == 8 && again.autoRestart)
        // The run had not started the battle asked for yet: it is still queued after the one in hand.
        #expect(!optionsOnRelaunch(ended, done: DoneBefore()).askedBattleDone)
        #expect(optionsOnRelaunch(ended, done: DoneBefore()).startWhen == "next")
        // A tournament entered is not entered again, no gems are spent, and no battle of another kind is started for it.
        let tournament = try parseOptions(["--auto-start", "--tournament", "--ticket-gems", "50"])
        let entered = optionsOnRelaunch(tournament, done: DoneBefore(battleStarted: true, tournamentEntered: true))
        #expect(!entered.tournament && entered.ticketGems == 0 && !entered.autoStart)
        // Its battle may be the one found, and the farm that was to follow it was the first process's to know:
        // a farm follows with auto-restart on, as after one entered from the main menu. (Until 2026-12-27 a run
        // started again during a tournament stopped at its box, whatever --auto-restart said.)
        #expect(entered.tournamentEnteredBefore && !optionsOnRelaunch(tournament, done: DoneBefore()).tournamentEnteredBefore)
        let optionsWas = options
        defer { options = optionsWas }
        options = entered
        #expect(farmAfterATournamentCarriedOn() == Driver.Farm(tier: nil, dissonant: nil, onlyWithRestart: true))
        #expect(farmGoesOn(farmAfterATournamentCarriedOn()!, autoRestart: true) && !farmGoesOn(farmAfterATournamentCarriedOn()!, autoRestart: false))
        options = optionsOnRelaunch(tournament, done: DoneBefore())
        #expect(farmAfterATournamentCarriedOn() == nil)
        // Not known what the run had done: as if it had been entered.
        let unknown = optionsOnRelaunch(tournament, done: nil)
        #expect(!unknown.tournament && unknown.ticketGems == 0 && !unknown.autoStart && !unknown.askedBattleDone)
        // The crash came before the tournament was entered: it is entered as asked.
        let before = optionsOnRelaunch(tournament, done: DoneBefore())
        #expect(before.tournament && before.ticketGems == 50 && before.autoStart)
        // A Dissonant run started is not made again: usual battles on its tier come after it.
        let dissonant = try parseOptions(["--auto-start", "--tier", "7", "--dissonant", "defense", "--auto-restart"])
        let made = optionsOnRelaunch(dissonant, done: DoneBefore(battleStarted: true, dissonantStarted: true))
        #expect(made.dissonant == nil && made.tier == 7 && made.autoStart && made.autoRestart && made.askedBattleDone)
        // Not started yet, or not known: it is still the one asked for.
        #expect(optionsOnRelaunch(dissonant, done: DoneBefore(battleStarted: true)).dissonant == "defense")
        #expect(optionsOnRelaunch(dissonant, done: nil).dissonant == "defense")
        // The wave it was to end at goes with it, and is refused for any other battle.
        let toEnd = try parseOptions(["--auto-start", "--tier", "7", "--dissonant", "defense", "--end-at-wave", "5000"])
        #expect(toEnd.endWave == 5000 && optionsOnRelaunch(toEnd, done: DoneBefore()).endWave == 5000)
        #expect(optionsOnRelaunch(toEnd, done: DoneBefore(battleStarted: true, dissonantStarted: true)).endWave == nil)
        #expect(throws: OptionError.self) { try parseOptions(["--auto-start", "--tier", "7", "--end-at-wave", "5000"]) }
        for wave in ["1", "100000", "soon"] { #expect(throws: OptionError.self) { try parseOptions(["--auto-start", "--dissonant", "--end-at-wave", wave]) } }
        // A run that asked for nothing of the kind is as it was.
        let plain = try parseOptions(["--auto-restart", "--keep-speed"])
        #expect(optionsOnRelaunch(plain, done: nil).autoRestart && optionsOnRelaunch(plain, done: nil).keepSpeed)
    }

    /// Before a run drives the game: no room, or no text read, stops it; a window of another size
    /// or another build of the game is said, and it goes on.
    @Test func whatIsLookedAtBeforeARunBegins() {
        let fine = startCheck(freeGB: 34.2, recognition: nil, window: (642, 951), gameVersion: 1320, lastGameVersion: 1320)
        #expect(fine == StartCheck())
        // What could not be asked is not held against the run.
        #expect(startCheck(freeGB: nil, recognition: nil, window: nil, gameVersion: nil, lastGameVersion: 1320) == StartCheck())
        #expect(startCheck(freeGB: 5, recognition: nil, window: (643, 950), gameVersion: 1326, lastGameVersion: nil) == StartCheck())
        let full = startCheck(freeGB: 3.4, recognition: nil, window: (642, 951), gameVersion: 1320, lastGameVersion: 1320)
        #expect(full.refusals.count == 1 && full.refusals[0].hasPrefix("Only 3.4 GB are free") && full.warnings.isEmpty)
        let blind = startCheck(freeGB: 34, recognition: "no answer", window: (642, 951), gameVersion: 1320, lastGameVersion: 1320)
        #expect(blind.refusals == ["Text recognition does not answer (no answer): nothing would be read"])
        let other = startCheck(freeGB: 34, recognition: nil, window: (800, 1185), gameVersion: 1326, lastGameVersion: 1320)
        #expect(other.refusals.isEmpty && other.warnings.count == 2)
        #expect(other.warnings[0].hasPrefix("The game's window is 800 × 1185") && other.warnings[1].hasPrefix("The game is on build 1326, and the last run recorded was on build 1320"))
        // Only a check that found something is news to the phone.
        #expect(remoteEvent("startCheck", ["warnings": [String](), "refusals": [String]()], title: nil) == nil)
        #expect(remoteEvent("startCheck", ["warnings": other.warnings], title: nil)?.title == "The game's window is 800 × 1185, and the readers' drawings were made at 642 × 951")
    }

    /// The game's build of the newest run before this one that recorded it.
    @Test func theLastRunsGameBuildIsFoundBesideThisOne() throws {
        let root = NSTemporaryDirectory() + "tc-builds-\(UUID().uuidString.prefix(8))"
        defer { try? FileManager.default.removeItem(atPath: root) }
        func run(_ name: String, _ said: [String: Any]?) throws {
            try FileManager.default.createDirectory(atPath: "\(root)/\(name)", withIntermediateDirectories: true)
            if let said = said { try JSONSerialization.data(withJSONObject: said).write(to: URL(fileURLWithPath: "\(root)/\(name)/run.json")) }
        }
        try run("2026-12-12T08-00-00", ["gameVersion": 1320])
        try run("2026-12-13T08-00-00", ["gameVersion": 1326])
        try run("2026-12-13T20-00-00", ["schema": 4])
        try run("2026-12-14T07-00-00", nil)
        try run("2026-12-15T08-00-00", ["gameVersion": 1400])
        #expect(lastGameVersion(before: "\(root)/2026-12-14T08-00-00") == 1326)
        #expect(lastGameVersion(before: "\(root)/2026-12-12T08-00-00") == nil)
    }
}
