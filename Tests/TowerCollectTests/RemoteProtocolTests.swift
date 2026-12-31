// What the Mac agent is told for the phone (RemoteProtocol.swift, RemoteLink.swift): the run in
// plain figures, the events that are news, and what a stop, a pause and a resume do.

import Foundation
import Synchronization
import Testing
@testable import towercollect

@MainActor struct RemoteProtocolTests {
    private func object(_ line: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
    }

    /// The apps show a preset's perks under the preset in use: each preset that says any, by its name and in
    /// the preset's own order, and nothing for one that says none.
    @Test func thePerksOfThePresetsThatSayAnyAreToldByThePresetsName() {
        let farm = UpgradePreset(name: "Farm", perks: PerkSet(ban: ["x1.80 Coins, but Tower Max Health -70%"], rank: ["Perk Wave Requirement -20.00%", "x1.15 All Coin Bonuses"]))
        let said = remotePerks(of: ["Push": UpgradePreset(name: "Push"), "Farm": farm, "Attack": UpgradePreset(name: "Attack", perks: PerkSet(rank: ["x1.15 Damage"]))])
        #expect(said == [RemotePerks(preset: "Attack", ban: [], rank: ["x1.15 Damage"]),
                         RemotePerks(preset: "Farm", ban: ["x1.80 Coins, but Tower Max Health -70%"], rank: ["Perk Wave Requirement -20.00%", "x1.15 All Coin Bonuses"])])
        let line = object(dashboardLine(RemoteCatalog(upgradePresets: ["Attack", "Farm", "Push"], upgradePresetPerks: said)))
        #expect((line["upgradePresetPerks"] as? [[String: Any]])?.map { $0["preset"] as? String } == ["Attack", "Farm"])
    }

    /// The run in plain figures: the tier and wave of the newest row, the battle in hand, and
    /// what the capture thread handed over.
    @Test func theStatusIsTheRunInPlainFigures() {
        let model = fixtureModel()
        model.status = .capturing
        let facts = RemoteFacts(cardPreset: "Farm", cardPresets: ["Farm", "Push"], upgradePreset: "Farm", upgradePresets: ["Farm"], autoRestart: true, driving: true)
        let status = model.remoteStatus(facts: facts)
        #expect(status.mode == "capture" && status.state == "capturing")
        #expect(status.tier == model.latest?.tier && status.wave == 320)
        #expect(status.battle == 2)
        #expect(status.gameSpeed == 5 && status.autoRestart && status.driving)
        #expect(status.cardPreset == "Farm" && status.upgradePreset == "Farm")
        #expect(status.startedAt == 1_800_000_000_000)
        // As its line: the fields the app reads by name (remote/protocol/protocol.ts), and
        // nothing said of what is not known.
        let line = object(dashboardLine(RemoteStatusLine(status: status)))
        #expect(line["type"] as? String == "remoteStatus")
        let said = line["status"] as? [String: Any] ?? [:]
        #expect(said["v"] as? Int == remoteProtocolVersion)
        #expect(said["wave"] as? Int == 320 && said["battle"] as? Int == 2)
        #expect(said["cashText"] == nil)
        // Why the preset and how its perks were set are said once the capture thread knows them, and left out before.
        #expect(said["upgradePresetWhy"] == nil && said["perksSet"] == nil)
        var chosen = facts
        chosen.upgradePresetWhy = "the card preset in use is Farm"
        chosen.perksSet = RemotePerksSet(preset: "Farm", done: false, why: "the Auto Pick tab did not open")
        let told = object(dashboardLine(RemoteStatusLine(status: model.remoteStatus(facts: chosen))))["status"] as? [String: Any] ?? [:]
        #expect(told["upgradePresetWhy"] as? String == "the card preset in use is Farm")
        #expect((told["perksSet"] as? [String: Any])?["preset"] as? String == "Farm" && (told["perksSet"] as? [String: Any])?["done"] as? Bool == false)
        #expect((told["perksSet"] as? [String: Any])?["why"] as? String == "the Auto Pick tab did not open")
        // What the run does in the game is said as the capture thread has it, and only of a run that drives.
        #expect(!status.gems && !status.demon && !status.buying)
        var doing = facts
        (doing.gems, doing.demon, doing.buying) = (true, true, true)
        let busy = model.remoteStatus(facts: doing)
        #expect(busy.gems && busy.demon && busy.buying)
        doing.driving = false
        #expect(!model.remoteStatus(facts: doing).gems && !model.remoteStatus(facts: doing).buying)
        // A replay drives nothing and is never quiet, whatever the facts say.
        model.replaying = true
        let replayed = model.remoteStatus(facts: facts)
        #expect(replayed.mode == "replay" && !replayed.driving && replayed.quiet == 0 && replayed.gemsGained == nil)
        model.browsing = true
        #expect(model.remoteStatus(facts: facts).mode == "browse")
    }

    /// Only what is news to a phone is told it, with the tier and wave the driver was on.
    @Test func onlyTheNewsIsTold() {
        #expect(remoteEvent("upgradeBought", ["stat": "Damage"], title: "Tier7-Wave12") == nil)
        #expect(remoteEvent("screen", [:], title: nil) == nil)
        let ended = remoteEvent("battleEnded", ["wave": 743, "killedBy": "Boss", "battle": 2], title: "Tier7-Wave742", at: Date(timeIntervalSince1970: 10))
        #expect(ended == RemoteEvent(at: 10_000, kind: "battleEnded", title: "The battle ended at wave 743, killed by Boss", battle: 2, wave: 743, tier: 7))
        let picked = remoteEvent("tierPicked", ["tier": 9], title: nil)
        #expect(picked?.title == "The main menu was set to Tier 9" && picked?.tier == 9 && picked?.wave == nil)
        #expect(remoteEvent("upgradePreset", ["to": ""], title: "Tier1-Wave5")?.title == "No upgrade preset to buy by")
        #expect(remoteEvent("upgradePreset", ["to": "Farm"], title: "Tier1-Wave5")?.wave == 5)
        // The Mac asleep for five minutes and more, with how long: a doze is none of it.
        let slept = remoteEvent("slept", ["seconds": 3960.4], title: "Tier7-Wave895")
        #expect(slept?.title == "The Mac slept for 1h 6m, and the game stood still. With its lid closed it sleeps" && slept?.seconds == 3960.4 && slept?.wave == 895)
        #expect(remoteEvent("slept", ["seconds": 246.0], title: "Tier7-Wave895") == nil)
    }

    /// A command's line from the agent: the dashboard's own, with the phone's id and arguments.
    @Test func aCommandCarriesItsIdAndArguments() throws {
        let line = Data(#"{"type":"cmd","name":"setSpeed","id":"-Nabc","args":{"speed":3.5}}"#.utf8)
        let request = try JSONDecoder().decode(RemoteRequest.self, from: line)
        #expect(request.type == "cmd" && request.name == "setSpeed" && request.id == "-Nabc" && request.args?.speed == 3.5)
        let shown = try JSONDecoder().decode(RemoteRequest.self, from: Data(#"{"type":"show","show":{"view":9,"capture":2,"infoType":0,"trendSection":0,"detail":-1,"pick":0,"seq":4}}"#.utf8))
        #expect(shown.show?.view == 9 && shown.show?.capture == 2)
        let reply = object(dashboardLine(RemoteReply(id: "-Nabc", state: "failed", message: "why")))
        #expect(reply["type"] as? String == "reply" && reply["id"] as? String == "-Nabc" && reply["state"] as? String == "failed")
    }

    /// The agent's own screen is a viewer of its own: its requests say so, and its frames go
    /// inside a line of their own, each as the dashboard would be sent it.
    @Test func theAgentsScreenIsAViewerOfItsOwn() throws {
        let screen = try JSONDecoder().decode(RemoteRequest.self, from: Data(#"{"type":"show","viewer":"terminal","show":{"view":4,"capture":0,"infoType":0,"trendSection":0,"detail":-1,"pick":0,"seq":2}}"#.utf8))
        #expect(RemoteViewerName(asked: screen.viewer) == .terminal && screen.show?.view == 4)
        let phone = try JSONDecoder().decode(RemoteRequest.self, from: Data(#"{"type":"ready","v":3}"#.utf8))
        #expect(RemoteViewerName(asked: phone.viewer) == .phone)
        let hello = fixtureModel().dashHello(motion: false)
        let line = object(dashboardLine(RemoteTerminalFrame(frame: hello)))
        #expect(line["type"] as? String == "terminal" && line.count == 2)
        #expect((line["frame"] as? NSDictionary) == (object(dashboardLine(hello)) as NSDictionary))
        let log = object(dashboardLine(RemoteTerminalFrame(frame: DashLog(lines: [DashLogLine(id: 1, kind: "note", text: "Waiting for a battle")]))))
        let frame = log["frame"] as? [String: Any] ?? [:]
        #expect(frame["type"] as? String == "log" && (frame["lines"] as? [[String: Any]])?.first?["text"] as? String == "Waiting for a battle")
    }

    /// What the battle in hand has earned, and the card preset waiting for the main menu.
    @Test func theStatusSaysWhatTheBattleHasEarned() {
        let model = CaptureModel()
        #expect(model.remoteStatus(facts: RemoteFacts()).coinsEarned == nil)
        let began = Date(timeIntervalSince1970: 1_800_000_000)
        var battle = BattleSummary(id: 1, tier: 7, firstWave: 1, lastWave: 320, began: began, lastAt: began.addingTimeInterval(60))
        battle.coins = "544.82M"
        battle.cells = "1.21K"
        model.battles = [battle]
        var facts = RemoteFacts()
        facts.cardPresetNext = "Farm"
        let said = model.remoteStatus(facts: facts)
        #expect(said.coinsEarnedText == "544.82M" && said.coinsEarned == 544_820_000 && said.cellsEarned == 1210)
        #expect(said.cardPresetNext == "Farm")
        let line = object(dashboardLine(RemoteStatusLine(status: said)))["status"] as? [String: Any] ?? [:]
        #expect(line["coinsEarnedText"] as? String == "544.82M" && line["cardPresetNext"] as? String == "Farm")
    }

    /// A battle's coins and cells are told as numbers too.
    @Test func aBattleIsToldWithItsCoinsAsANumber() {
        let began = Date(timeIntervalSince1970: 1_800_000_000)
        var battle = BattleSummary(id: 1, tier: 7, firstWave: 1, lastWave: 377, began: began, lastAt: began.addingTimeInterval(60))
        #expect(RemoteBattle(battle).coinsValue == nil && RemoteBattle(battle).cellsValue == nil)
        battle.coins = "19.44B"
        battle.cells = "240"
        let said = RemoteBattle(battle)
        #expect(said.coinsValue == 19_440_000_000 && said.cellsValue == 240)
    }

    /// A run as the app's history has it: the summary's fields, its dates in milliseconds.
    @Test func aRunIsToldWithItsDatesInMilliseconds() {
        let began = Date(timeIntervalSince1970: 1_800_000_000)
        var battle = BattleSummary(id: 1, tier: 7, firstWave: 1, lastWave: 377, began: began, lastAt: began.addingTimeInterval(60))
        battle.coins = "19.44B"
        battle.endedAt = 378
        battle.endedBy = "Boss"
        let run = RunSummary(id: "2026-12-09T00-13-55", folders: ["2026-12-09T00-13-55"], started: began, lastAt: began.addingTimeInterval(60), battles: [battle], restarts: 0)
        let said = RemoteRun(run)
        #expect(said.started == 1_800_000_000_000 && said.lastAt == 1_800_000_060_000 && !said.live)
        #expect(said.battles.first?.began == 1_800_000_000_000 && said.battles.first?.coins == "19.44B" && said.battles.first?.endedBy == "Boss")
        let line = object(dashboardLine(said))
        #expect((line["battles"] as? [[String: Any]])?.first?["tier"] as? Int == 7)
    }
}

/// What of the runs the app's history lists (--history-json).
struct HistoryListTests {
    private let began = Date(timeIntervalSince1970: 1_800_000_000)
    private func battle(_ id: Int, waves: Int, rows: Int, coins: String?) -> BattleSummary {
        var battle = BattleSummary(id: id, tier: 7, firstWave: 1, lastWave: waves, began: began, lastAt: began.addingTimeInterval(Double(rows * 10)))
        battle.rows = rows
        battle.coins = coins
        return battle
    }
    private func run(_ id: String, _ battles: [BattleSummary]) -> RunSummary {
        RunSummary(id: id, folders: [id], started: began, lastAt: began, battles: battles, restarts: 0)
    }

    @Test func aBattleStoppedAsItBeganIsNotListed() {
        let whole = battle(1, waves: 300, rows: 250, coins: "1.20B"), none = battle(2, waves: 1, rows: 1, coins: nil), zero = battle(2, waves: 1, rows: 1, coins: "0")
        let runs = [run("a", [whole, none]), run("b", [none]), run("c", [whole, zero, battle(3, waves: 9, rows: 9, coins: "0")])]
        let listed = runsToList(runs, now: began.addingTimeInterval(86_400))
        // A battle keeps the number the graphs know it by.
        #expect(listed.map { $0.id } == ["a", "c"] && listed.map { $0.battles.map { $0.id } } == [[1], [1, 3]])
        // One wave that earned something was a battle; and one of just now may be one that has just begun.
        #expect(runsToList([run("d", [battle(1, waves: 702, rows: 1, coins: "889.44K")])], now: began.addingTimeInterval(86_400)).count == 1)
        #expect(runsToList([run("b", [none])], now: began.addingTimeInterval(60)).count == 1)
    }

    @Test func theTimeNothingWasRecordedIsToldInMilliseconds() throws {
        var told = battle(1, waves: 300, rows: 250, coins: "1.20B")
        #expect(RemoteBattle(told).gaps == nil)
        told.gaps = [BattleSummary.Gap(from: began, to: began.addingTimeInterval(3600))]
        #expect(RemoteBattle(told).gaps == [[1_800_000_000_000, 1_800_003_600_000]])
        let line = try JSONSerialization.jsonObject(with: dashboardLine(RemoteBattle(told))) as? [String: Any]
        #expect((line?["gaps"] as? [[Double]])?.first?.last == 1_800_003_600_000)
    }
}

/// The phone's commands for the capture thread (RemoteCommands.swift).
struct RemoteCommandTests {
    /// The commands are taken in the order they came, all at once, and none twice.
    @Test func theQueueGivesEachCommandOnceInOrder() {
        _ = takeDriverCommands()
        queueDriverCommand(DriverCommand(id: "a", name: "setSpeed", args: RemoteArgs(speed: 3)))
        queueDriverCommand(DriverCommand(id: "b", name: "setAutoRestart", args: RemoteArgs(on: true)))
        #expect(takeDriverCommands().map(\.id) == ["a", "b"])
        #expect(takeDriverCommands().isEmpty)
    }

    /// A speed is counted in halves; nothing, a negative and a number without end are refused.
    @Test func aSpeedIsCountedInHalves() {
        #expect(speedAsked(5) == 5)
        #expect(speedAsked(3.26) == 3.5)
        #expect(speedAsked(0.5) == 0.5)
        // Over the fastest by halves it is the control's top, no half: x6.1 on 2026-12-27, which was x6.0 here.
        #expect(speedAsked(6) == 6 && speedAsked(6.1) == 6.1 && speedAsked(6.14) == 6.1 && speedAsked(6.5) == 6.5)
        #expect(speedAsked(nil) == nil && speedAsked(0) == nil && speedAsked(-1) == nil && speedAsked(.infinity) == nil && speedAsked(101) == nil)
    }

    /// Every command the capture thread does is one the app can send (remote/protocol/protocol.ts).
    @Test func theDriverCommandsAreTheAppsOwn() {
        #expect(driverCommandNames == ["setSpeed", "setAutoRestart", "setUpgradePreset", "setCardPreset", "setWorkshopPreset", "setCollect", "setCollection", "endBattle", "setEndWave", "start", "startRun"])
    }
}

/// A viewer of past runs that only the agent was shown (`ViewerPatience`).
@Suite struct ViewerPatienceTests {
    private let at = Date(timeIntervalSince1970: 1_000_000)

    /// An agent that ended without a word leaves its viewer behind, trying the socket for ever
    /// (2026-12-09): it gives up after a minute without one.
    @Test func aViewerGivesUpAMinuteAfterItsAgentWent() {
        var patience = ViewerPatience(since: at)
        patience.heard()
        #expect(!patience.givenUp(at: at.addingTimeInterval(600)))
        patience.gone(at: at.addingTimeInterval(600))
        #expect(!patience.givenUp(at: at.addingTimeInterval(659)))
        #expect(patience.givenUp(at: at.addingTimeInterval(660)))
    }

    /// Connecting is not being heard: an agent that will not have it lets it go again at once.
    @Test func beingLetGoAgainAndAgainIsOneAbsence() {
        var patience = ViewerPatience(since: at)
        for second in 1...59 { patience.gone(at: at.addingTimeInterval(Double(second))) }
        #expect(patience.givenUp(at: at.addingTimeInterval(60)))
    }

    /// An agent restarted within the minute has its viewer still.
    @Test func anAgentBackInTimeKeepsIt() {
        var patience = ViewerPatience(since: at)
        patience.gone(at: at)
        patience.heard()
        #expect(!patience.givenUp(at: at.addingTimeInterval(120)))
    }
}

extension SharedStateTests {
/// One start for every kind (RemoteCommands.swift `start`), tried where it taps nothing: waiting for
/// a battle, and asked for after the battle in hand.
@Suite struct StartCommandTests {
    private func started(_ args: RemoteArgs, at moment: DriverMoment, setUp: () -> Void = {}) -> (options: Options, nextTier: Int?, endForStart: Bool) {
        let (optionsBefore, nextBefore, endBefore) = (options, driver.nextTier, driver.endForStart)
        defer { (options, driver.nextTier, driver.endForStart) = (optionsBefore, nextBefore, endBefore) }
        options = Options()
        options.stats = true
        driver.nextTier = nil
        driver.endForStart = false
        setUp()
        _ = takeDriverCommands()
        queueDriverCommand(DriverCommand(id: nil, name: "start", args: args))
        doDriverCommands(at: moment)
        return (options, driver.nextTier, driver.endForStart)
    }

    /// Waiting for a battle, the battle asked for is the one started from the main menu.
    @Test func waitingItIsTheBattleStarted() {
        let battle = started(RemoteArgs(on: true, tier: 9, kind: "battle"), at: .waitingForBattle)
        #expect(battle.options.autoStart && battle.options.tier == 9 && battle.options.autoRestart && battle.options.dissonant == nil)
        let dissonant = started(RemoteArgs(tier: 7, dissonant: "utility", kind: "dissonant"), at: .waitingForBattle)
        #expect(dissonant.options.autoStart && dissonant.options.tier == 7 && dissonant.options.dissonant == "utility")
    }

    /// With a battle in hand, the battle asked for comes after it: by HOME and the main menu.
    @Test func withABattleInHandItComesNext() {
        let next = started(RemoteArgs(tier: 5, kind: "battle", when: "next"), at: .battle)
        #expect(next.nextTier == 5 && !next.options.autoStart && !next.endForStart)
    }

    /// The battle in hand alone: nothing is started, and nothing asked for before is either.
    @Test func theBattleInHandStartsNone() {
        let waiting = started(RemoteArgs(kind: "inHand"), at: .waitingForBattle) { options.autoStart = true; options.tier = 7; driver.nextTier = 3 }
        #expect(!waiting.options.autoStart && waiting.options.tier == nil && waiting.nextTier == nil)
    }

    /// A battle found in hand at the start, with one asked for: recorded, and the one asked for queued;
    /// --start-when now asks for it to be ended once set up.
    @Test func aBattleFoundAtTheStartIsRecordedFirst() {
        let (optionsBefore, nextBefore, endBefore) = (options, driver.nextTier, driver.endForStart)
        defer { (options, driver.nextTier, driver.endForStart) = (optionsBefore, nextBefore, endBefore) }
        options = Options()
        options.autoStart = true
        options.tier = 7
        queueAskedBattle(found: true)
        #expect(driver.nextTier == 7 && options.tier == nil && !driver.endForStart)
        options.tier = 8
        options.startWhen = "now"
        queueAskedBattle(found: true)
        #expect(driver.nextTier == 8 && driver.endForStart)
    }
}

/// The upgrade preset asked for from the phone before the run has read what buying needs.
@Suite struct PresetAskedEarlyTests {
    private func asked(_ name: String, buying: Bool) -> (outcome: DriverOutcome, options: String?, kept: String?) {
        let (optionsBefore, presetBefore) = (options, driver.presetAsked)
        defer { (options, driver.presetAsked) = (optionsBefore, presetBefore) }
        options = Options()
        options.upgrades = buying ? "auto" : nil
        driver.presetAsked = nil
        let outcome = keepPresetAsked(name, presets: ["Farm", "Push"])
        return (outcome, options.upgrades, driver.presetAsked)
    }

    /// While a battle is waited for, the preset is the one the run starts buying by.
    @Test func itIsWhatTheRunBuysByFromItsFirstBattle() {
        let push = asked("push", buying: true)
        #expect(push.outcome.done && push.options == "push" && push.kept == "push")
        let auto = asked("auto", buying: true)
        #expect(auto.outcome.done && auto.options == "auto")
    }

    /// A run started with --no-upgrades goes on buying nothing: the preset is for when it is told to.
    @Test func itDoesNotSwitchBuyingOn() {
        let push = asked("Push", buying: false)
        #expect(push.outcome.done && push.options == nil && push.kept == "Push")
    }

    @Test func oneThereIsNotIsRefused() {
        let gone = asked("Gone", buying: true)
        #expect(!gone.outcome.done && gone.options == "auto" && gone.kept == nil)
    }
}
}

// MARK: - The socket to the agent (RemoteLink.swift)

extension RemoteProtocolTests {
    /// A Unix socket that is listened on and never read: an agent that has hung.
    private func deafListener() -> (path: String, descriptor: Int32) {
        let path = NSTemporaryDirectory() + "tc-deaf-\(getpid()).sock"
        unlink(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in path.utf8.enumerated() { raw[index] = byte }
            raw[path.utf8.count] = 0
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        #expect(bound == 0)
        listen(descriptor, 1)
        return (path, descriptor)
    }

    /// An agent that does not read does not hold a write, and so the tool's end, for ever.
    @Test func aWriteToAnAgentThatDoesNotReadGivesUp() throws {
        let deaf = deafListener()
        defer { close(deaf.descriptor); unlink(deaf.path) }
        let descriptor = try #require(connectUnixSocket(deaf.path, writeSeconds: 1))
        defer { close(descriptor) }
        let ended = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var chunk = [UInt8](repeating: 0, count: 65_536)
            while write(descriptor, &chunk, chunk.count) > 0 {}
            ended.signal()
        }
        let gaveUp = ended.wait(timeout: .now() + 15) == .success
        #expect(gaveUp)
        // (Without a timeout the write would block for ever: it is let go of here.)
        if !gaveUp { shutdown(descriptor, SHUT_RDWR) }
    }

    /// The last lines are waited for at the end, but not for ever.
    @Test func theLastWritesAreWaitedForAWhileOnly() {
        let queue = DispatchQueue(label: "test writes")
        let held = DispatchSemaphore(value: 0)
        queue.async { held.wait() }
        #expect(!waitForWrites(queue, within: 0.2))
        held.signal()
        #expect(waitForWrites(queue, within: 5))
    }

    /// A command whose arguments the tool cannot read is answered, by its id, and not dropped.
    @Test func aCommandWhoseArgumentsCannotBeReadIsAnswered() {
        let unreadable = Data(#"{"type":"cmd","name":"setSpeed","id":"c7","args":{"speed":"6"}}"#.utf8)
        guard case .refused(let reply) = readRemoteLine(unreadable) else {
            Issue.record("the command was not answered")
            return
        }
        #expect(reply.id == "c7" && reply.state == "failed")
        #expect(reply.message?.contains("could not read what the command asked for") == true)
        // One that can be read is the request it says.
        let good = Data(#"{"type":"cmd","name":"setSpeed","id":"c8","args":{"speed":6}}"#.utf8)
        guard case .request(let request) = readRemoteLine(good) else {
            Issue.record("the command was not read")
            return
        }
        #expect(request.id == "c8" && request.args?.speed == 6)
        // A line with no command's id has nobody to answer.
        for line in [#"{"type":"cmd","name":"pause","args":{"tier":7.5}}"#, #"{"type":"show","show":5}"#, "not json"] {
            guard case .unreadable = readRemoteLine(Data(line.utf8)) else {
                Issue.record("\(line) was taken for something")
                continue
            }
        }
    }

    /// A command the capture thread comes to after the agent has given it up is not done.
    @Test func aCommandPastItsTimeIsNotDone() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(DriverCommand(name: "endBattle").tooLate(now: now) == nil)
        #expect(DriverCommand(name: "endBattle", notAfter: now.addingTimeInterval(1)).tooLate(now: now) == nil)
        #expect(DriverCommand(name: "endBattle", notAfter: now.addingTimeInterval(-45)).tooLate(now: now) == 45)
        // The agent's line says the time in milliseconds, by this Mac's clock.
        let request = try JSONDecoder().decode(RemoteRequest.self, from: Data(#"{"type":"cmd","name":"endBattle","id":"c1","notAfter":1800000180000}"#.utf8))
        #expect(request.notAfter == 1_800_000_180_000)
        #expect(try JSONDecoder().decode(RemoteRequest.self, from: Data(#"{"type":"cmd","name":"pause"}"#.utf8)).notAfter == nil)
    }

    /// The heartbeat says how long since the capture thread last showed it was going on.
    @Test func theHeartbeatSaysHowOldTheCaptureThreadsStampIs() throws {
        // (The stamp is the program's own: this reads it and the line, and does not hold it to a time.)
        stampAlive()
        let age = try #require(captureLoopAge())
        #expect(age >= 0 && age < 5)
        let stamped = captureAliveAt.load(ordering: .relaxed)
        #expect(captureLoopAge(now: stamped + 2_500_000_000) == 2.5)
        // A clock read before the stamp was made is no age below nothing.
        #expect(captureLoopAge(now: stamped - 1) == 0)
        #expect(String(decoding: dashboardLine(RemoteBeat(loopAge: 2.5)), as: UTF8.self).contains(#""type":"beat""#))
        #expect(String(decoding: dashboardLine(RemoteBeat(loopAge: 2.5)), as: UTF8.self).contains(#""loopAge":2.5"#))
        // A replay or a viewer of past runs has no capture thread: the age is left out.
        #expect(!String(decoding: dashboardLine(RemoteBeat()), as: UTF8.self).contains("loopAge"))
        // A start in place of a capture that stopped answering says so to the phone.
        #expect(remoteEvent("relaunched", ["count": 1, "reason": "stalled"], title: nil)?.title == "The capture was started again after it stopped answering")
        #expect(remoteEvent("relaunched", ["count": 1, "reason": "stalled"], title: nil)?.reason == "stalled")
    }
}
