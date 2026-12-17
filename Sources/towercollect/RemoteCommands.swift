// The phone's commands that change what the capture thread does.
//
// A stop, a pause and a resume are flags any thread may set (`applyControl`). Everything else
// touches what only the thread that works the game may touch: its options, its upgrades, the
// game itself. Those are queued here by the remote's link (the main thread) and taken by the
// capture thread between its steps: at the top of its loop, while it stands paused for the
// player, and while it waits for a battle at the start. Each is answered: done, or why not.

import Foundation
import Synchronization

/// A command for the capture thread: its name, the id the phone gave it, its arguments.
struct DriverCommand: Sendable, Equatable {
    var id: String? = nil
    var name: String
    var args = RemoteArgs()
    /// When the agent gives it up (`RemoteRequest.notAfter`): the capture thread takes its
    /// commands between its steps, and a step can be long. One it comes to after this is not done:
    /// the phone has been told it failed, and a tap in the game must not follow minutes later.
    var notAfter: Date? = nil
    /// Which battle of the run was in hand when it was sent (`RemoteFacts.battle`).
    var battle: Int? = nil

    /// Whether it would end the battle in hand.
    var endsBattle: Bool { name == "endBattle" || name == "startRun" || (name == "start" && args.when == "now" && args.kind != "inHand") }

    /// Whether it has waited too long to be done, and for how long past its time.
    func tooLate(now: Date = Date()) -> TimeInterval? {
        guard let last = notAfter, now > last else { return nil }
        return now.timeIntervalSince(last)
    }
}

/// The commands the capture thread does. (The others are flags, or the viewer's.)
let driverCommandNames: Set<String> = ["setSpeed", "setAutoRestart", "setUpgradePreset", "setCardPreset", "setWorkshopPreset", "setCollect", "setCollection", "endBattle", "start", "startRun"]

private let waitingCommands = Mutex<[DriverCommand]>([])

func queueDriverCommand(_ command: DriverCommand) {
    waitingCommands.withLock { $0.append(command) }
}

/// The commands waiting, in the order they came, and none left behind.
func takeDriverCommands() -> [DriverCommand] {
    waitingCommands.withLock { waiting in
        let all = waiting
        waiting = []
        return all
    }
}

/// Where the capture thread is when it takes its commands.
enum DriverMoment: Sendable {
    /// At home on the battle screen, between looks.
    case battle
    /// Standing paused for the player, the game at x0.0.
    case playerPause
    /// At the start, with no battle showing yet.
    case waitingForBattle
}

/// What became of a command: whether it was done, and what to say of it.
struct DriverOutcome: Sendable, Equatable {
    var done: Bool
    var message: String? = nil

    static func did(_ message: String? = nil) -> DriverOutcome { DriverOutcome(done: true, message: message) }
    static func failed(_ why: String) -> DriverOutcome { DriverOutcome(done: false, message: why) }
}

/// The speed a command asked for, as the game counts it (in halves, up to what it could ever
/// offer), or nil for one it could not mean.
func speedAsked(_ value: Double?) -> Double? {
    guard let value = value, value.isFinite, value > 0, value <= 100 else { return nil }
    return (value * 2).rounded() / 2
}

/// The battle asked for (`options.tier`, `options.dissonant`) is to come after the battle in hand:
/// HOME and the main menu once it ends, auto-restart or not (`restartBattle`). With --start-when
/// now it is ended once set up (`endForStart`). `found` is a battle met at the start.
///
/// A tournament (--auto-start --tournament) waits for the battle in hand in the same way, and the
/// farm that battle is goes on after it (`restartBattle`). (Until 2026-12-15 it was not queued: with
/// a battle in hand, a tournament asked for at the start was never entered, and nothing said so.)
func queueAskedBattle(found: Bool) {
    if options.tournament {
        driver.nextTournament = options.ticketGems
        options.tournament = false
        // (The battle in hand is not ended for a tournament the battery would hold back: Power.swift.)
        let held = found && options.startWhen == "now" ? drivingPower.tournamentRefusal : nil
        if let why = held { print(timePrefix(stamp()) + warning("the battle in hand is not ended for the tournament: \(why).")) }
        let now = found && options.startWhen == "now" && held == nil
        if now { driver.endForStart = true }
        if found {
            print(timePrefix(stamp()) + paint(now ? "A battle is in hand: it is ended once it is set up, and the tournament is entered."
                                                  : "A battle is in hand: it is recorded, and the tournament is entered when it ends.", .bold, .cyan))
        }
        recordEvent("startQueued", ["kind": "tournament", "when": now ? "now" : "next", "ticketGems": options.ticketGems])
        return
    }
    driver.nextTier = options.tier
    options.tier = nil
    let kind = options.dissonant == nil ? "a battle" : "a Dissonant run"
    let tier = driver.nextTier.map { " on Tier \($0)" } ?? ""
    if found, options.startWhen == "now" {
        driver.endForStart = true
        print(timePrefix(stamp()) + paint("A battle is in hand: it is ended once it is set up, and \(kind)\(tier) is started.", .bold, .cyan))
    } else if found {
        print(timePrefix(stamp()) + paint("A battle is in hand: it is recorded, and \(kind)\(tier) is started when it ends.", .bold, .cyan))
    }
    recordEvent("startQueued", ["kind": options.dissonant == nil ? "battle" : "dissonant", "tier": driver.nextTier.map { $0 as Any } ?? NSNull(), "when": found && options.startWhen == "now" ? "now" : "next"])
}

/// The battle in hand ended for the battle asked for (--start-when now), once it is set up. A
/// tournament's is never ended: the one asked for then waits for it to end.
func endForStartIfAsked(at moment: DriverMoment) {
    guard driver.endForStart, moment == .battle || moment == .playerPause else { return }
    driver.endForStart = false
    guard !driver.tournament.isTournament else {
        print(timePrefix(stamp()) + paint("The battle in hand is a tournament's: it is not ended. The battle asked for is started when it ends.", .bold, .yellow))
        return
    }
    let ended = surrenderBattle(paused: moment == .playerPause)
    print(timePrefix(stamp()) + paint(ended.done ? "The battle in hand is ended for the one asked for." : "The battle in hand could not be ended (\(ended.message ?? "")): the one asked for is started when it ends.", .bold, ended.done ? .cyan : .yellow))
}

/// On the capture thread: does the commands that are waiting, and answers each.
func doDriverCommands(at moment: DriverMoment) {
    for command in takeDriverCommands() {
        let id = command.id
        if let late = command.tooLate() {
            let why = "it waited too long for the tool to come to it (\(Int(late.rounded())) s past its time): nothing was done"
            print(timePrefix(stamp()) + paint("remote: \(command.name) not done: \(why)", .yellow))
            if let id = id { onMain { remoteLink?.answer(id, state: "failed", message: why) } }
            continue
        }
        if let id = id { onMain { remoteLink?.answer(id, state: "running", message: nil) } }
        // One that ends a battle ends the one it was sent in: pressed twice, or as the battle ended by
        // itself, it must not end the next. (Waiting for a battle there is none to end.)
        let another = command.endsBattle && moment != .waitingForBattle && command.battle.map { $0 != driver.battles } ?? false
        let outcome = another ? .failed("the battle it was sent in is over, and another is in hand: nothing was done") : perform(command, at: moment)
        print(timePrefix(stamp()) + paint("remote: \(command.name) " + (outcome.done ? "done" : "not done") + (outcome.message.map { ": \($0)" } ?? ""), outcome.done ? .dim : .yellow))
        if let id = id { onMain { remoteLink?.answer(id, state: outcome.done ? "done" : "failed", message: outcome.message) } }
    }
}

/// Keeps the upgrade preset the phone asks for: the run buys by it from its first battle, or from
/// when buying is switched on. `presets` are the names there are.
func keepPresetAsked(_ name: String, presets: [String]) -> DriverOutcome {
    let auto = upgradesAskedAuto(name)
    guard auto || presets.contains(where: { presetNameKey($0) == presetNameKey(name) }) else { return .failed("there is no upgrade preset named \(name)") }
    driver.presetAsked = name
    // (Nil is a run that buys nothing, and goes on so.)
    if options.upgrades != nil { options.upgrades = name }
    let by = auto ? "the card preset's own preset" : "preset \(name)"
    return .did(options.upgrades == nil ? "upgrade buying is off: \(by) is bought by when it is switched on" : "the run buys by \(by) from its first battle")
}

private func perform(_ command: DriverCommand, at moment: DriverMoment) -> DriverOutcome {
    guard options.stats else { return .failed("the run does not drive the game (--no-stats)") }
    switch command.name {
    case "setSpeed":
        guard let speed = speedAsked(command.args.speed) else { return .failed("not a speed the game has") }
        let before = options.gameSpeed, chosenBefore = chosenGameSpeed, phoneBefore = speedChosenByPhone
        let slowedBefore = (from: driver.demon.slowedFrom, tries: driver.demon.slowTries)
        runAtSpeed(speed)
        chooseSpeed(speed)
        // The player's word, over the slowing for Demon Mode's watch: not slowed again for this one.
        speedOffered = nil
        driver.demon.slowedFrom = nil
        driver.demon.slowTries = 2
        switch moment {
        case .waitingForBattle:
            return .did("the next battle is set to x\(speed)")
        case .playerPause:
            // The game stands at x0.0 for the player: it is set going at the new speed when carried on.
            return .did("the game goes at x\(speed) when it is carried on")
        case .battle:
            switch setSpeed(speed, must: false) {
            case .reached:
                recordEvent("speedSet", ["speed": speed, "by": "remote"])
                return .did("the game is at x\(speed)")
            case .notOffered(let nearest):
                // The game's own highest: the run goes on at what it has.
                runAtSpeed(nearest)
                chooseSpeed(nearest)
                recordEvent("speedSet", ["speed": nearest, "asked": speed, "by": "remote"])
                return .did("the game does not offer x\(speed): it is at x\(nearest)")
            case .unread:
                runAtSpeed(before)
                chosenGameSpeed = chosenBefore
                speedChosenByPhone = phoneBefore
                // (And slowed for Demon Mode's watch, if it was: forgotten, the battle went on at x1 to its end.)
                (driver.demon.slowedFrom, driver.demon.slowTries) = slowedBefore
                return .failed("the speed control could not be read: the speed may not be what it was")
            case .battleOver:
                return .failed("the battle has ended")
            }
        }
    case "setAutoRestart":
        guard let on = command.args.on else { return .failed("on or off was not said") }
        if on, options.noSetup { return .failed("the run was started with --no-setup: a battle the tool starts has to be set up") }
        options.autoRestart = on
        remoteFacts.withLock { $0.autoRestart = on }
        return .did(on ? "the next battle is started when this one ends (RETRY, the same tier)" : "the tool stops when this battle ends")
    case "setCollect":
        // What --no-gems, --no-demon and --no-upgrades say at the start, said during the run.
        guard let on = command.args.on else { return .failed("on or off was not said") }
        switch command.args.what {
        case "gems":
            options.gems = on
            remoteFacts.withLock { $0.gems = on }
            return .did(on ? "the ad gem and floating gems are taken" : "no gems are taken")
        case "demon":
            options.demonOnSecondWind = on
            remoteFacts.withLock { $0.demon = on }
            return .did(on ? "Demon Mode is tapped after Second Wind, when the cards in use have both" : "Demon Mode is left alone")
        case "upgrades":
            if on, driver.upgrades == nil {
                // Started with --no-upgrades: what buying needs is read now.
                do {
                    let state = try loadUpgrades(driver.presetAsked ?? options.upgrades ?? "auto")
                    driver.upgrades = state
                    recordEvent("upgradePreset", ["from": "", "to": state.preset?.name ?? "", "why": state.presetWhy, "cardPreset": state.cardPreset ?? ""])
                    remoteFacts.withLock { $0.upgradePreset = state.preset?.name; $0.upgradePresets = state.presets.keys.sorted() }
                } catch {
                    return .failed("upgrades cannot be bought: \(error)")
                }
            }
            driver.buying = on
            remoteFacts.withLock { $0.buying = on }
            guard on else { return .did("no upgrades are bought") }
            return .did(driver.upgrades?.preset.map { "upgrades are bought by preset \($0.name)" } ?? "upgrades are bought once there is a preset to buy by")
        default:
            return .failed("gems, demon or upgrades was not said")
        }
    case "setUpgradePreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("no preset was named") }
        guard let upgrades = driver.upgrades else {
            // Nothing read to buy by yet: a battle is waited for, or nothing is bought.
            do {
                return keepPresetAsked(name, presets: Array(try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()).keys))
            } catch {
                return .failed("upgrades cannot be bought: \(error)")
            }
        }
        let kept = keepPresetAsked(name, presets: Array(upgrades.presets.keys))
        guard kept.done else { return kept }
        upgrades.asked = name
        upgrades.choose(from: upgrades.exportPath.flatMap(readGameExport))
        return .did(upgrades.preset.map { "buying by preset \($0.name) (\(upgrades.presetWhy))" } ?? "no preset to buy by now (\(upgrades.presetWhy))")
    case "start":
        return start(command, at: moment)
    case "setCollection":
        // "Every wave" from the phone or the Mac app (full), lean, or auto again (Collection.swift).
        guard let asked = command.args.name?.lowercased(), ["auto", "full", "lean"].contains(asked) else { return .failed("auto, full or lean was not said") }
        collection.asked = asked
        if asked == "auto", coverageCounted.withLock({ $0 }) == nil, !outDir.isEmpty {
            countCoverage(root: (outDir as NSString).deletingLastPathComponent, live: (outDir as NSString).lastPathComponent)
        }
        decideCollection(force: true)
        return .did(collection.why)
    case "startRun":
        // The older name of a start that ends the battle in hand. The kind is said each time.
        var asked = command
        asked.args.kind = (command.args.dissonant ?? "").isEmpty ? "battle" : "dissonant"
        asked.args.when = "now"
        return start(asked, at: moment)
    case "endBattle":
        guard moment != .waitingForBattle else { return .failed("no battle is in hand") }
        guard !driver.tournament.isTournament else { return .failed("a tournament battle is in hand: ending it is the player's to do") }
        let ended = surrenderBattle(paused: moment == .playerPause)
        guard ended.done else { return ended }
        // Home, and the run stops, auto-restart or not (the player's choice of 2026-12-16; until then
        // auto-restart started the next battle). What was asked for after this battle still comes.
        let next = driver.nextTournament != nil ? "the tournament" : driver.nextTier.map { "the battle on Tier \($0)" }
        driver.stopAfterBattle = next == nil
        return .did(next.map { "the battle is ended: \($0) asked for after it is started" } ?? "the battle is ended: the game goes to its main menu and the tool stops")
    case "setCardPreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("no preset was named") }
        if moment == .waitingForBattle {
            // Any screen out of a battle that the tool knows its way from (HomeScreens.swift). (The box
            // a battle ended on is left for the run: HOME there would take its RETRY away.)
            switch look()?.screen {
            // (A known pop-up too: the heat boxes over a home screen are told as the battle's. The way
            // home closes it, and refuses a battle under it.)
            case .mainMenu?, .home?, .battle(_, .some)?:
                return switchCardPresetAtHome(name)
            default:
                driver.nextCards = name
                remoteFacts.withLock { $0.cardPresetNext = name }
                return .did("no battle is showing and no screen the tool knows its way from: \(name) is taken at the main menu before the next battle the tool starts")
            }
        }
        // The game changes the card preset only with no battle in hand. It is kept, and taken at
        // the main menu before the next battle the tool starts (by HOME, not RETRY: `restartBattle`).
        driver.nextCards = name
        remoteFacts.withLock { $0.cardPresetNext = name }
        return .did("the game changes cards only between battles: \(name) is taken at the main menu before the next battle the tool starts"
                    + (options.autoRestart ? "" : " (auto-restart is off: it is taken when this battle ends and the tool goes home)")
                    + (nextBattleComes(autoRestart: options.autoRestart) ? dissonantCardsNote() ?? "" : ""))
    case "setWorkshopPreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("no preset was named") }
        // The player's rule (2026-12-17): only with no battle in hand, as the cards. With none showing
        // and the tool on a screen it knows its way from, it is done at once; a main menu that says
        // RESUME BATTLE leaves it for the next battle, as one asked for during a battle is.
        if moment == .waitingForBattle {
            switch look()?.screen {
            case .mainMenu?, .home?, .battle(_, .some)?:
                let tried = switchWorkshopPresetAtHome(name)
                if tried.outcome != .battleInHand { return tried.said }
            default:
                break
            }
        }
        // A tournament's battle is the player's: what comes after it is too (the tool goes home
        // after one only when it farms on, and a switch then would change the farm).
        if remoteFacts.withLock({ $0.tournament }) {
            return .failed("a tournament battle is in hand: its Workshop is yours to change")
        }
        driver.nextWorkshop = name
        remoteFacts.withLock { $0.workshopPresetNext = name }
        return .did("the Workshop preset is changed only between battles: \(name) is taken at the main menu before the next battle the tool starts"
                    + (options.autoRestart ? "" : " (auto-restart is off: it is taken when this battle ends and the tool goes home)"))
    default:
        return .failed("this build of the tool does not know the command \(command.name)")
    }
}

/// A start (the agent's one command for every kind of start): the battle asked for, a battle or a
/// Dissonant run on a tier, or the battle in hand ("inHand"), recorded as it stands. Waiting for a
/// battle, it is the one started from the main menu. With a battle in hand it comes after it ends
/// ("next"), or the battle in hand is ended first ("now"; never a tournament's).
///
/// Nothing of what was asked is taken until it is known to be done: until 2026-12-16 a start whose battle
/// could not be ended left its kind, its speed and its auto-restart behind for the battle in hand.
private func start(_ command: DriverCommand, at moment: DriverMoment) -> DriverOutcome {
    let args = command.args
    let kind = args.kind ?? (args.dissonant != nil ? "dissonant" : "battle")
    if args.on == true, options.noSetup { return .failed("the run was started with --no-setup: a battle the tool starts has to be set up") }
    if kind == "inHand" {
        // Nothing is to be started: the battle in hand, or the next the game shows, is recorded.
        takeAutoRestart(args)
        driver.nextTier = nil
        driver.nextTournament = nil
        driver.farmAfterTournament = nil
        driver.endForStart = false
        options.tier = nil
        options.dissonant = nil
        (options.tournament, options.ticketGems) = (false, 0)
        remoteFacts.withLock { $0.dissonant = nil }
        guard moment == .waitingForBattle else { return .did("the battle in hand is recorded; no other is asked for") }
        options.autoStart = false
        return .did("waiting for a battle to record: none is started")
    }
    if kind == "tournament" { return startTournament(args, at: moment) }
    guard kind == "battle" || kind == "dissonant" else { return .failed("this build of the tool does not start \(kind)") }
    guard let tier = args.tier, (1...99).contains(tier) else { return .failed("a run needs a tier from 1 to 99") }
    let tab = kind == "dissonant" ? args.dissonant ?? "keep" : nil
    if let tab = tab, tab != "keep", DissonantTab(rawValue: tab) == nil { return .failed("a Dissonant run disables attack, defense, utility or weapons") }
    /// `atOnce`: the battle asked for is the next thing. Behind the battle in hand its speed waits for
    /// it (`startAtChosenSpeed`), as the app says ("Set when the run starts").
    func take(atOnce: Bool) {
        takeAutoRestart(args)
        takeSpeed(args, atOnce: atOnce)
        options.dissonant = tab
        if tab == nil { remoteFacts.withLock { $0.dissonant = nil } }
    }
    let what = (kind == "dissonant" ? "a Dissonant run" : "a battle") + " on Tier \(tier)"
    if moment == .waitingForBattle {
        take(atOnce: true)
        // (Asked for now: not what a start before a crash had asked for and been given.)
        options.askedBattleDone = false
        // What was asked for last is what comes: a tournament asked for before it, and not entered yet,
        // was entered in its place, with the gems it was allowed.
        (options.tournament, options.ticketGems) = (false, 0)
        options.autoStart = true
        options.tier = tier
        return .did("starting \(what) from the main menu")
    }
    let now = args.when == "now"
    if now, driver.tournament.isTournament { return .failed("a tournament battle is in hand: ending it is the player's to do (ask for the battle after it instead)") }
    guard !options.noSetup else { return .failed("the run was started with --no-setup: a battle the tool starts has to be set up") }
    if now {
        // The battle in hand is ended, and the loop, finding it ended, goes by HOME to the main
        // menu for the tier (`restartBattle`). Not ended, all that was asked before stands.
        let ended = surrenderBattle(paused: moment == .playerPause)
        guard ended.done else { return ended }
    }
    take(atOnce: now)
    driver.nextTier = tier
    driver.stopAfterBattle = false
    driver.endForStart = false
    // What was asked for last is what comes: in place of a tournament waiting for this battle's
    // end, and, behind a tournament's battle, in place of the farm it would go back to.
    driver.nextTournament = nil
    if now { return .did("the battle is ended: starting \(what) from the main menu") }
    if driver.tournament.isTournament { driver.farmAfterTournament = Driver.Farm(tier: tier, dissonant: options.dissonant) }
    recordEvent("startQueued", ["kind": kind, "tier": tier, "when": "next"])
    return .did("\(what) is started when the battle in hand ends")
}

/// The game's speed, as a start asks for it: the run's at once, or the next battle's.
private func takeSpeed(_ args: RemoteArgs, atOnce: Bool) {
    guard let speed = speedAsked(args.speed) else { return }
    if atOnce { runAtSpeed(speed) }
    chooseSpeed(speed)
}

/// Auto-restart, as a start asks for it. (With --no-setup it was refused before.)
private func takeAutoRestart(_ args: RemoteArgs) {
    guard let on = args.on else { return }
    options.autoRestart = on
    remoteFacts.withLock { $0.autoRestart = on }
}

/// A tournament asked for: entered from the main menu with the free ticket, or one bought for at most
/// `ticketGems` gems. Waiting for a battle, it is the one started; with a farm in hand, it is entered
/// when the farm's battle ends ("next"), or the farm's battle is ended first ("now"), and the farm
/// is started again once the tournament has ended.
private func startTournament(_ args: RemoteArgs, at moment: DriverMoment) -> DriverOutcome {
    // (Whoever asks: the app's stepper stops at the limit, and a client that is not the app may not.)
    guard (args.ticketGems ?? 0) <= maxTicketGems else { return .failed("no more than \(maxTicketGems) gems may be allowed for a ticket: \(args.ticketGems ?? 0) were asked for, and nothing was done") }
    let gems = max(0, args.ticketGems ?? 0)
    guard tournamentEntryKnown else { return enterTournament(ticketGems: gems) }
    if moment == .waitingForBattle {
        if let why = drivingPower.tournamentRefusal { return .failed("\(why). Nothing was started") }
        takeAutoRestart(args)
        takeSpeed(args, atOnce: true)
        options.autoStart = true
        options.tournament = true
        options.ticketGems = gems
        options.tier = nil
        options.dissonant = nil
        return .did("entering the tournament from the main menu")
    }
    guard !driver.tournament.isTournament else { return .failed("a tournament battle is in hand already") }
    guard !options.noSetup else { return .failed("the run was started with --no-setup: a battle the tool starts has to be set up") }
    let now = args.when == "now"
    if now {
        // Nothing is ended for a tournament the battery would hold back. (Asked for after this
        // battle, it is looked at when that ends: the Mac may be plugged in by then.)
        if let why = drivingPower.tournamentRefusal { return .failed("\(why). The battle in hand was not ended") }
        let ended = surrenderBattle(paused: moment == .playerPause)
        guard ended.done else { return ended }
    }
    takeAutoRestart(args)
    takeSpeed(args, atOnce: now)
    // (A Dissonant run ended for the tournament was not played out: it is made again after it.)
    driver.farmAfterTournament = farmInHand(finished: !now)
    driver.nextTournament = gems
    driver.stopAfterBattle = false
    driver.endForStart = false
    if now { return .did("the battle is ended: entering the tournament, and the farm after it") }
    recordEvent("startQueued", ["kind": "tournament", "when": "next", "ticketGems": gems])
    return .did("the tournament is entered when the battle in hand ends, and the farm started again after it")
}
