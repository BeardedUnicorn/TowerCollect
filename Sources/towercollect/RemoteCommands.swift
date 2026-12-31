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
    /// Whether it is for the battle it was sent in and no other: one that would end it, or say at which wave it ends.
    var isForItsBattle: Bool { endsBattle || name == "setEndWave" }

    /// Whether it has waited too long to be done, and for how long past its time.
    func tooLate(now: Date = Date()) -> TimeInterval? {
        guard let last = notAfter, now > last else { return nil }
        return now.timeIntervalSince(last)
    }
}

/// The commands the capture thread does. (The others are flags, or the viewer's.)
let driverCommandNames: Set<String> = ["setSpeed", "setAutoRestart", "setUpgradePreset", "setCardPreset", "setWorkshopPreset", "setCollect", "setCollection", "endBattle", "setEndWave", "start", "startRun"]

private let waitingCommands = Mutex<[DriverCommand]>([])

func queueDriverCommand(_ command: DriverCommand) {
    waitingCommands.withLock { $0.append(command) }
}

/// The commands waiting, in the order they came, and none left behind. With `only`, those of these names alone:
/// the rest wait for the next moment.
func takeDriverCommands(only names: Set<String>? = nil) -> [DriverCommand] {
    waitingCommands.withLock { waiting in
        guard let names = names else {
            let all = waiting
            waiting = []
            return all
        }
        let taken = waiting.filter { names.contains($0.name) }
        waiting.removeAll { names.contains($0.name) }
        return taken
    }
}

/// What is taken between a battle's end and the start of the next (`DriverMoment.battleOver`): what says which
/// battle comes, and whether one does. Nothing that taps: the box of a battle that is over is on the screen.
let commandsAtBattleOver: Set<String> = ["start", "startRun", "setAutoRestart"]

/// Where the capture thread is when it takes its commands.
enum DriverMoment: Sendable {
    /// At home on the battle screen, between looks.
    case battle
    /// Standing paused for the player, the game at x0.0.
    case playerPause
    /// At the start, with no battle showing yet.
    case waitingForBattle
    /// A battle has just ended, and what comes after it is about to be decided (since 2026-12-24). Until then
    /// nothing was taken from here to after RETRY: a start asked for as the battle fell, or auto-restart turned
    /// off, came a whole battle late.
    case battleOver
}

/// What became of a command: whether it was done, and what to say of it.
struct DriverOutcome: Sendable, Equatable {
    var done: Bool
    var message: String? = nil

    static func did(_ message: String? = nil) -> DriverOutcome { DriverOutcome(done: true, message: message) }
    static func failed(_ why: String) -> DriverOutcome { DriverOutcome(done: false, message: why) }
}

/// The speed a command asked for, as the game counts it (in halves, up to what it could ever
/// offer), or nil for one it could not mean. One over the fastest the game goes by halves (x6.0, with the speed
/// perk) is the control's top, which is no half (x6.1 on 2026-12-27): it is kept, to the tenth the game writes,
/// and the game gives the most it has. (Rounded to a half until 2026-12-27, x6.1 was x6.0.)
func speedAsked(_ value: Double?) -> Double? {
    guard let value = value, value.isFinite, value > 0, value <= 100 else { return nil }
    return value > SpeedPerk.topWithout + SpeedPerk.adds ? (value * 10).rounded() / 10 : (value * 2).rounded() / 2
}

/// The battle asked for (`options.tier`, `options.dissonant`) is to come after the battle in hand:
/// HOME and the main menu once it ends, auto-restart or not (`restartBattle`). With --start-when
/// now it is ended once set up (`endForStart`). `found` is a battle met at the start.
///
/// A tournament (--auto-start --tournament) waits for the battle in hand in the same way, and the
/// farm that battle is goes on after it (`restartBattle`). (Until 2026-12-15 it was not queued: with
/// a battle in hand, a tournament asked for at the start was never entered, and nothing said so.)
func queueAskedBattle(found: Bool) {
    defer { tellStartNext() }
    if options.tournament {
        driver.nextTournament = options.ticketGems
        options.tournament = false
        // (The battle in hand is not ended for a tournament the battery would hold back: Power.swift.)
        let held = found && options.startWhen == "now" ? drivingPower.tournamentRefusal : nil
        if let why = held { print(timePrefix(stamp()) + warning("The current battle is not ended for the tournament. \(why).")) }
        let now = found && options.startWhen == "now" && held == nil
        if now { driver.endForStart = true }
        if found {
            print(timePrefix(stamp()) + paint(now ? "A battle is running: it is ended once it is set up, and the tournament is entered."
                                                  : "A battle is running: it is recorded, and the tournament is entered when it ends.", .bold, .cyan))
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
        print(timePrefix(stamp()) + paint("A battle is running: it is ended once it is set up, and \(kind)\(tier) is started.", .bold, .cyan))
    } else if found {
        print(timePrefix(stamp()) + paint("A battle is running: it is recorded, and \(kind)\(tier) is started when it ends.", .bold, .cyan))
    }
    recordEvent("startQueued", ["kind": options.dissonant == nil ? "battle" : "dissonant", "tier": driver.nextTier.map { $0 as Any } ?? NSNull(), "when": found && options.startWhen == "now" ? "now" : "next"])
    // Its kind waits with its tier, as a start from the apps keeps it since 2026-12-24 (`driver.nextKind`):
    // `options.dissonant` also says what the farm in hand is (`farmInHand`). Left there, a Dissonant run asked for
    // at the start behind a usual battle, and then a tournament asked for from the apps, left a Dissonant farm to go
    // back to after the tournament (until 2026-12-27; seen in the code). A run asked for with no tier has no tier to
    // wait with, and is as it was.
    if driver.nextTier != nil, let tab = options.dissonant {
        driver.nextKind = .dissonant(tab, endWave: options.endWave)
        options.ask(dissonant: nil)
    }
}

/// The battle in hand ended for the battle asked for (--start-when now), once it is set up. A
/// tournament's is never ended: the one asked for then waits for it to end.
func endForStartIfAsked(at moment: DriverMoment) {
    guard driver.endForStart, moment == .battle || moment == .playerPause else { return }
    driver.endForStart = false
    guard !driver.tournament.isTournament else {
        print(timePrefix(stamp()) + paint("The current battle is a tournament's: it is not ended. The next battle is started when it ends.", .bold, .yellow))
        return
    }
    let ended = surrenderBattle(paused: moment == .playerPause)
    print(timePrefix(stamp()) + paint(ended.done ? "The current battle is ended for the next one." : "The current battle could not be ended: the next one is started when it ends. \(ended.message ?? "").", .bold, ended.done ? .cyan : .yellow))
}

/// Whether a battle asked for waits for the battle in hand to end: one on a tier, or a tournament. (Not the farm a
/// tournament's battle goes back to, which is the tool's own to start: `driver.farmAfterTournament`.)
func startWaits() -> Bool { driver.nextTier != nil || driver.nextTournament != nil }

/// Says so to the apps, as it stands now: after each command, as a battle asked for at the start is put behind the
/// battle found, as the capture takes it to start it, and at every look.
///
/// Since 2026-12-28, for the agent's queue. Until then a queue's first battle was handed over in the place of a
/// battle asked for from Start that still waited: in out/2026-12-28T01-03-02 the capture was started for "Tier 7
/// next" with a Tier 7 battle in hand, Tier 15 and Tier 7 were added to the queue, and the queue's Tier 15 took
/// the place of Start's Tier 7, which was never played.
func tellStartNext() {
    let waits = startWaits()
    remoteFacts.withLock { if $0.startNext != waits { $0.startNext = waits } }
}

/// On the capture thread: does the commands that are waiting, and answers each.
func doDriverCommands(at moment: DriverMoment) {
    for command in takeDriverCommands(only: moment == .battleOver ? commandsAtBattleOver : nil) {
        let id = command.id
        if let late = command.tooLate() {
            let why = "The command waited too long for the capture to come to it (\(Int(late.rounded())) s past its time). Nothing was done"
            // (Since 2026-12-24 the log says what the app was told, and not the command's name.)
            print(timePrefix(stamp()) + paint(why, .yellow))
            if let id = id { onMain { remoteLink?.answer(id, state: "failed", message: why) } }
            continue
        }
        if let id = id { onMain { remoteLink?.answer(id, state: "running", message: nil) } }
        // One that ends a battle ends the one it was sent in: pressed twice, or as the battle ended by
        // itself, it must not end the next. (Waiting for a battle there is none to end.)
        let another = command.isForItsBattle && moment != .waitingForBattle && command.battle.map { $0 != driver.battles } ?? false
        let outcome = another ? .failed("The battle it was sent in is over and another has begun. Nothing was done") : perform(command, at: moment)
        // (Before the answer: the agent's queue goes by the status that follows it.)
        tellStartNext()
        print(timePrefix(stamp()) + paint(outcome.message ?? "\(controlName(command.name)) was \(outcome.done ? "done" : "not done")", outcome.done ? .dim : .yellow))
        if let id = id { onMain { remoteLink?.answer(id, state: outcome.done ? "done" : "failed", message: outcome.message) } }
    }
}

/// Keeps the upgrade preset the phone asks for: the run buys by it from its first battle, or from
/// when buying is switched on. `presets` are the names there are.
func keepPresetAsked(_ name: String, presets: [String]) -> DriverOutcome {
    let auto = upgradesAskedAuto(name)
    guard auto || presets.contains(where: { presetNameKey($0) == presetNameKey(name) }) else { return .failed("There is no upgrade preset named \(name)") }
    driver.presetAsked = name
    // (Nil is a run that buys nothing, and goes on so.)
    if options.upgrades != nil { options.upgrades = name }
    let by = auto ? "the card preset's own upgrade preset" : "upgrade preset \(name)"
    return .did(options.upgrades == nil ? "Upgrade buying is off: \(by) is bought by once it is switched on" : "The capture buys by \(by) from its first battle")
}

/// The upgrade preset asked for, taken from here on: bought by at once where a battle's upgrades are read, and the
/// one whose perks the next battle started from the main menu is given (`perksAskedBy`).
func takePreset(_ name: String) -> DriverOutcome {
    guard let upgrades = driver.upgrades else {
        // Nothing read to buy by yet: a battle is waited for, or nothing is bought.
        do {
            return keepPresetAsked(name, presets: Array(try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()).keys))
        } catch {
            return .failed("Upgrades cannot be bought: \(error)")
        }
    }
    // (One that is not among those read may have been saved since: the file is read again before it is refused.)
    if !upgradesAskedAuto(name), !upgrades.presets.keys.contains(where: { presetNameKey($0) == presetNameKey(name) }) { upgrades.readPresetsAgain() }
    let kept = keepPresetAsked(name, presets: Array(upgrades.presets.keys))
    guard kept.done else { return kept }
    upgrades.asked = name
    upgrades.choose(from: upgrades.exportPath.flatMap(readGameExport))
    return .did(upgrades.preset.map { "Buying by upgrade preset \($0.name) (\(upgrades.presetWhy))" } ?? "No upgrade preset to buy by now (\(upgrades.presetWhy))")
}

/// What a capture that only watches says to a command that would work the game (it was started to read
/// WAVE INFO as the player leaves it open, and taps nothing).
let onlyWatchingText = "This capture only watches the game: it taps nothing in it"

/// What a capture started without its set-up says to a start: it goes straight to the battle screen, and a
/// battle it started itself would go unpaused and unread at its first waves.
private let noSetUpText = "This capture was started without its set-up: a battle the capture starts has to be set up"

/// Said after a preset kept for the main menu, with Auto-restart off: when that is.
private let autoRestartOffNote = ". Auto-restart is off, so that is when this battle ends"

/// A command by the name of the control that sends it, for the log's line of one that says nothing more.
private func controlName(_ command: String) -> String {
    switch command {
    case "setSpeed": return "Game speed"
    case "setAutoRestart": return "Auto-restart"
    case "setUpgradePreset": return "The upgrade preset"
    case "setCardPreset": return "The card preset"
    case "setWorkshopPreset": return "The Workshop preset"
    case "setCollect": return "The switch"
    case "setCollection": return "Every wave"
    case "endBattle": return "End battle"
    case "setEndWave": return "End at a wave"
    default: return "Start"
    }
}

private func perform(_ command: DriverCommand, at moment: DriverMoment) -> DriverOutcome {
    guard options.stats else { return .failed(onlyWatchingText) }
    switch command.name {
    case "setSpeed":
        guard let speed = speedAsked(command.args.speed) else { return .failed("That is not a speed the game has") }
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
            return .did("The next battle is set to x\(speed)")
        case .playerPause:
            // The game stands at x0.0 for the player: it is set going at the new speed when carried on.
            return .did("The game goes at x\(speed) when the capture continues")
        case .battleOver:
            // (Not taken at this moment, `commandsAtBattleOver`: said for a caller that hands it one all the same.)
            return .failed("The battle has ended")
        case .battle:
            switch setSpeed(speed, must: false) {
            case .reached:
                recordEvent("speedSet", ["speed": speed, "by": "remote"])
                return .did("The game is at x\(speed)")
            case .notOffered(let nearest):
                // The game's own highest: the run goes on at what it has.
                runAtSpeed(nearest)
                chooseSpeed(nearest)
                if nearest < speed { noteSpeedTop(nearest) }
                recordEvent("speedSet", ["speed": nearest, "asked": speed, "by": "remote"])
                return .did(nearest < speed ? "The game goes no faster than x\(nearest) now: it is at that" : "The game does not offer x\(speed): it is at x\(nearest)")
            case .unread:
                runAtSpeed(before)
                chosenGameSpeed = chosenBefore
                speedChosenByPhone = phoneBefore
                // (And slowed for Demon Mode's watch, if it was: forgotten, the battle went on at x1 to its end.)
                (driver.demon.slowedFrom, driver.demon.slowTries) = slowedBefore
                return .failed("The speed control could not be read: the speed may not be what it was")
            case .battleOver:
                return .failed("The battle has ended")
            }
        }
    case "setAutoRestart":
        guard let on = command.args.on else { return .failed("On or off was not said") }
        if on, options.noSetup { return .failed(noSetUpText) }
        options.autoRestart = on
        remoteFacts.withLock { $0.autoRestart = on }
        return .did(on ? "The next battle is started when this one ends (RETRY, the same tier)" : "The capture stops when this battle ends")
    case "setCollect":
        // What --no-gems, --no-demon and --no-upgrades say at the start, said during the run.
        guard let on = command.args.on else { return .failed("On or off was not said") }
        switch command.args.what {
        case "gems":
            options.gems = on
            remoteFacts.withLock { $0.gems = on }
            return .did(on ? "The ad gem and floating gems are taken" : "No gems are taken")
        case "demon":
            options.demonOnSecondWind = on
            remoteFacts.withLock { $0.demon = on }
            return .did(on ? "Demon Mode is tapped after Second Wind, when the card preset has both cards" : "Demon Mode is left alone")
        case "upgrades":
            if on, driver.upgrades == nil {
                // Started with --no-upgrades: what buying needs is read now.
                do {
                    let state = try loadUpgrades(driver.presetAsked ?? options.upgrades ?? "auto")
                    driver.upgrades = state
                    recordEvent("upgradePreset", ["from": "", "to": state.preset?.name ?? "", "why": state.presetWhy, "cardPreset": state.cardPreset ?? ""])
                    remoteFacts.withLock { $0.upgradePreset = state.preset?.name; $0.upgradePresetWhy = state.presetWhy; $0.upgradePresets = state.presets.keys.sorted(); $0.upgradePresetPerks = remotePerks(of: state.presets) }
                } catch {
                    return .failed("Upgrades cannot be bought: \(error)")
                }
            }
            driver.buying = on
            remoteFacts.withLock { $0.buying = on }
            guard on else { return .did("No upgrades are bought") }
            return .did(driver.upgrades?.preset.map { "Upgrades are bought by upgrade preset \($0.name)" } ?? "Upgrades are bought once there is an upgrade preset to buy by")
        default:
            return .failed("Gems, Demon Mode or upgrades was not said")
        }
    case "setUpgradePreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("No preset was named") }
        return takePreset(name)
    case "start":
        return start(command, at: moment)
    case "setCollection":
        // "Every wave" from the phone or the Mac app (full), lean, or auto again (Collection.swift).
        guard let asked = command.args.name?.lowercased(), ["auto", "full", "lean"].contains(asked) else { return .failed("Auto, Every wave or lean was not said") }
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
        guard moment != .waitingForBattle else { return .failed("There is no current battle to end") }
        guard !driver.tournament.isTournament else { return .failed("The current battle is a tournament's: ending it is yours to do") }
        let ended = surrenderBattle(paused: moment == .playerPause)
        guard ended.done else { return ended }
        // Home, and the run stops, auto-restart or not (the player's choice of 2026-12-16; until then
        // auto-restart started the next battle). What was asked for after this battle still comes.
        let next = driver.nextTournament != nil ? "the tournament" : driver.nextTier.map { "the battle on Tier \($0)" }
        driver.stopAfterBattle = next == nil
        return .did(next.map { "The battle is ended, and \($0) is started next" } ?? "The battle is ended: the game goes to its main menu and the capture stops")
    case "setEndWave":
        return changeEndWave(to: command.args.endWave, at: moment)
    case "setCardPreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("No preset was named") }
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
                return .did("The game is on a screen the capture does not know: \(name) is taken at the main menu before the next battle it starts")
            }
        }
        // The game changes the card preset only with no battle in hand. It is kept, and taken at
        // the main menu before the next battle the tool starts (by HOME, not RETRY: `restartBattle`).
        driver.nextCards = name
        remoteFacts.withLock { $0.cardPresetNext = name }
        return .did("Cards change only between battles: \(name) is taken at the main menu before the next battle the capture starts"
                    + (options.autoRestart ? "" : autoRestartOffNote)
                    + (nextBattleComes(autoRestart: options.autoRestart) ? dissonantCardsNote() ?? "" : ""))
    case "setWorkshopPreset":
        guard let name = command.args.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .failed("No preset was named") }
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
            return .failed("The current battle is a tournament's: its Workshop preset is yours to change")
        }
        driver.nextWorkshop = name
        remoteFacts.withLock { $0.workshopPresetNext = name }
        return .did("The Workshop preset changes only between battles: \(name) is taken at the main menu before the next battle the capture starts"
                    + (options.autoRestart ? "" : autoRestartOffNote))
    default:
        return .failed("This build of the capture does not know the command \(command.name)")
    }
}

/// The wave the Dissonant run in hand is ended at, changed from the apps, or nil for none (EndWave.swift).
private func changeEndWave(to wave: Int?, at moment: DriverMoment) -> DriverOutcome {
    guard moment != .waitingForBattle else { return .failed("There is no current battle to end at a wave") }
    guard moment != .battleOver else { return .failed("The battle has ended") }
    guard inADissonantRun(), !driver.tournament.isTournament else { return .failed("Only a Dissonant run is ended at a wave, and the current battle is not one") }
    guard let wave = wave else {
        setEndWave(nil, by: "remote")
        return .did("This Dissonant run goes on until the tower falls")
    }
    guard endWaves.contains(wave) else { return .failed("A Dissonant run is ended at a wave from \(endWaves.lowerBound) to \(endWaves.upperBound)") }
    // (At once is what End battle is for.)
    if !driver.titleIsLastBattles, let now = driver.waveNow, wave <= now { return .failed("The battle is at wave \(now) already: End battle ends it now") }
    setEndWave(wave, by: "remote")
    return .did("This Dissonant run is ended at wave \(wave)")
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
    if args.on == true, options.noSetup { return .failed(noSetUpText) }
    if kind == "inHand" {
        // Nothing is to be started: the battle in hand, or the next the game shows, is recorded.
        takeAutoRestart(args)
        driver.nextTier = nil
        driver.nextSpeed = nil
        driver.nextKind = nil
        driver.nextPreset = nil
        driver.nextTournament = nil
        driver.farmAfterTournament = nil
        driver.endForStart = false
        options.tier = nil
        options.ask(dissonant: nil)
        (options.tournament, options.ticketGems) = (false, 0)
        remoteFacts.withLock { $0.dissonant = nil }
        guard moment == .waitingForBattle else { return .did("The current battle is recorded, and no other is started") }
        options.autoStart = false
        return .did("Waiting for a battle to record: none is started")
    }
    if kind == "tournament" { return startTournament(args, at: moment) }
    guard kind == "battle" || kind == "dissonant" else { return .failed("This build of the capture does not start \(kind)") }
    guard let tier = args.tier, (1...99).contains(tier) else { return .failed("A battle needs a tier from 1 to 99") }
    let tab = kind == "dissonant" ? args.dissonant ?? "keep" : nil
    if let tab = tab, tab != "keep", DissonantTab(rawValue: tab) == nil { return .failed("A Dissonant run disables Attack, Defense, Utility or Ultimate Weapons") }
    let endWave = tab == nil ? nil : args.endWave
    if let wave = endWave, !endWaves.contains(wave) { return .failed("A Dissonant run is ended at a wave from \(endWaves.lowerBound) to \(endWaves.upperBound)") }
    /// `atOnce`: the battle asked for is the next thing. Behind the battle in hand its speed waits for
    /// it (`startAtChosenSpeed`), as the app says ("Set when the run starts").
    /// So does its kind (`driver.nextKind`): `options.dissonant` is the farm in hand's until then.
    func take(atOnce: Bool) {
        takeAutoRestart(args)
        takeSpeed(args, atOnce: atOnce)
        takePresetAsked(args, atOnce: atOnce)
        guard atOnce else { driver.nextKind = tab.map { .dissonant($0, endWave: endWave) } ?? .usual; return }
        driver.nextKind = nil
        options.ask(dissonant: tab, endWave: endWave)
        if tab == nil { remoteFacts.withLock { $0.dissonant = nil } }
    }
    let what = (kind == "dissonant" ? "Dissonant run" : "battle") + " on Tier \(tier)"
    if moment == .waitingForBattle {
        take(atOnce: true)
        // (Asked for now: not what a start before a crash had asked for and been given.)
        options.askedBattleDone = false
        // What was asked for last is what comes: a tournament asked for before it, and not entered yet,
        // was entered in its place, with the gems it was allowed.
        (options.tournament, options.ticketGems) = (false, 0)
        options.autoStart = true
        options.tier = tier
        return .did("Starting a \(what) from the main menu")
    }
    // (With the battle over there is none to end: the one asked for is what comes, by HOME and the main menu.)
    let over = moment == .battleOver
    let now = args.when == "now" && !over
    if now, driver.tournament.isTournament { return .failed("The current battle is a tournament's: ending it is yours to do. Start the next battle after it instead") }
    guard !options.noSetup else { return .failed(noSetUpText) }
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
    if now { return .did("The battle is ended: starting a \(what) from the main menu") }
    if driver.tournament.isTournament { driver.farmAfterTournament = Driver.Farm(tier: tier, dissonant: tab, endWave: endWave) }
    recordEvent("startQueued", ["kind": kind, "tier": tier, "when": "next"])
    return .did(over ? "The battle has ended: a \(what) is started from the main menu" : "A \(what) is started when the current battle ends")
}

/// The game's speed, as a start asks for it: the run's at once, or the next battle's.
///
/// The next battle's is kept for it (`driver.nextSpeed`; since 2026-12-24). Until then it was chosen at once, and
/// the speed perk's raise goes by what is chosen (`speedRaiseDue`): a battle run at x4.0 on purpose, with one
/// queued at x5.0, was raised to x6.0 as it took the perk, and one at x5.0 with a slower one queued was not raised.
private func takeSpeed(_ args: RemoteArgs, atOnce: Bool) {
    guard let speed = speedAsked(args.speed) else { return }
    guard atOnce else { driver.nextSpeed = speed; return }
    driver.nextSpeed = nil
    runAtSpeed(speed)
    chooseSpeed(speed)
}

/// The upgrade preset, as a start asks for it: the run's at once, or kept for the battle it is for
/// (`driver.nextPreset`; since 2026-12-27).
///
/// Until then a start said none. The agent sent it apart: from the queue only once the battle had begun, by when
/// its perks had been set at the main menu from the preset of the battle before (queue Push after Farm, and
/// Push's battle was played on Farm's bans and ranking); and from Start at once, so that the battle in hand was
/// bought by the next battle's list from there to its end.
private func takePresetAsked(_ args: RemoteArgs, atOnce: Bool) {
    guard let name = args.upgrades?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
    guard atOnce else { driver.nextPreset = name; return }
    driver.nextPreset = nil
    sayPresetNotTaken(name, takePreset(name))
}

/// A preset a start named that there is none of: said, and the battle is started all the same, bought by as before.
private func sayPresetNotTaken(_ name: String, _ outcome: DriverOutcome) {
    guard !outcome.done else { return }
    print(timePrefix(stamp()) + warning("The upgrade preset \(name) asked for with the battle was not taken: \(outcome.message ?? "it could not be")."))
}

/// The upgrade preset kept for the battle that is now being started: before its perks are looked at, and
/// before the main menu sets them (`restartBattle`).
func takePresetNext() {
    guard let name = driver.nextPreset else { return }
    driver.nextPreset = nil
    sayPresetNotTaken(name, takePreset(name))
}

/// The kind kept for the battle that is now being started: from here on it is what the main menu is asked for.
func takeKindNext() {
    guard let kind = driver.nextKind else { return }
    driver.nextKind = nil
    options.ask(dissonant: kind.tab, endWave: kind.endWave)
    if kind == .usual { remoteFacts.withLock { $0.dissonant = nil } }
}

/// The speed kept for the battle that is now being started: chosen, so that its set-up begins at it (`startAtChosenSpeed`).
func takeSpeedNext() {
    guard let speed = driver.nextSpeed else { return }
    driver.nextSpeed = nil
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
    guard (args.ticketGems ?? 0) <= maxTicketGems else { return .failed("No more than \(maxTicketGems) gems may be allowed for a ticket: \(args.ticketGems ?? 0) were asked for. Nothing was done") }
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
        options.ask(dissonant: nil)
        return .did("Entering the tournament from the main menu")
    }
    guard !driver.tournament.isTournament else { return .failed("The current battle is a tournament's already") }
    guard !options.noSetup else { return .failed(noSetUpText) }
    let over = moment == .battleOver
    let now = args.when == "now" && !over
    if now {
        // Nothing is ended for a tournament the battery would hold back. (Asked for after this
        // battle, it is looked at when that ends: the Mac may be plugged in by then.)
        if let why = drivingPower.tournamentRefusal { return .failed("\(why). The current battle was not ended") }
        let ended = surrenderBattle(paused: moment == .playerPause)
        guard ended.done else { return ended }
    }
    takeAutoRestart(args)
    // What was asked for last is what comes: a battle asked for before it, and not started yet, is let go with its
    // kind and its speed, as a battle asked for lets a tournament go. (Until 2026-12-24 its tier stayed, and where
    // the tournament was not entered that battle was started in its place.)
    (driver.nextTier, driver.nextKind, driver.nextSpeed, driver.nextPreset) = (nil, nil, nil, nil)
    takeSpeed(args, atOnce: now)
    // (A Dissonant run ended for the tournament was not played out: it is made again after it.)
    driver.farmAfterTournament = farmInHand(finished: !now)
    driver.nextTournament = gems
    driver.stopAfterBattle = false
    driver.endForStart = false
    if now { return .did("The battle is ended: entering the tournament, and the farm after it") }
    recordEvent("startQueued", ["kind": "tournament", "when": "next", "ticketGems": gems])
    return .did(over ? "The battle has ended: the tournament is entered, and the farm is started again after it" : "The tournament is entered when the current battle ends, and the farm is started again after it")
}
