// The command line: the options, their parsing, and the few switches read from the environment.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision




/// Measurement switches, read from the environment, for scoring the recogniser against screenshots
/// whose values are known. TOWER_OCR_RAW=1 stops after the vote: no second looks, no cross-check
/// repairs, no sequence check. TOWER_OCR_READS=n lets at most n preparations vote (1, 3 or 5).
/// TOWER_CROP_TO=<path>, with --ocr-file, also writes the screenshot as --save-all would keep it.
let environment = ProcessInfo.processInfo.environment
let repairsEnabled = environment["TOWER_OCR_RAW"] == nil
let maxReads = max(1, Int(environment["TOWER_OCR_READS"] ?? "") ?? 5)

// MARK: - Arguments

struct Options: Sendable {
    var interval: Double = 45
    var outDir: String? = nil
    var app = "The Tower"
    var keepEvery = 20
    /// Every nth wave's STATS screenshot is kept, cut down to the list (0 = none): pictures of
    /// readings that passed, for a person to hold the record against (`statsSampleDue`).
    var keepStatsEvery = 50
    var keepAll = false
    var cropKept = false
    var buildTemplates: String? = nil
    var buildStatsTemplates: String? = nil
    var gatherTemplates: String? = nil
    var hours: Double? = nil
    var once = false
    var ocrFile: String? = nil
    var whereMode = false
    var reopen: [Double]? = nil
    var reread: String? = nil
    var everyWave = false
    var intervalGiven = false
    var stats = false
    var statsProbe = false
    /// --look <png>: a picture of the game and the words on it; --tap-at fx,fy clicks there first.
    var lookTo: String? = nil
    var tapAt: (x: Double, y: Double)? = nil
    var clickProbe = false
    var scrollProbe = false
    var foregroundClicks = false
    var noSetup = false
    var gameSpeed = 5.0
    var plain = false
    var replay: String? = nil
    /// --browse: the dashboard on the runs there are, with no capture. `browseDir` is a run's
    /// folder to open on, or the folder the runs are in; none is out/ beside the tool.
    var browse = false
    var browseDir: String? = nil
    /// --remote: the socket of the Mac agent (remote/agent) the run is told to and commanded
    /// from, for the Mac app and the phone's. Nil is no remote. A capture, replay or browse run by
    /// hand links to the agent by itself when its socket is there (`linkToTheAgent`), unless
    /// --no-remote.
    var remote: String? = nil
    var noRemote = false
    /// --card-preset NAME: switch the game's card preset from its main menu, and end.
    var cardPresetOnce: String? = nil
    /// --workshop-preset NAME: switch the game's Workshop preset with no battle in hand, and end.
    var workshopPresetOnce: String? = nil
    /// --dissonant-cards TAB: set the cards of a Dissonant run without that tab, and end.
    var dissonantCardsOnce: String? = nil
    /// --cards-set PRESET: put an upgrade preset's cards into the card preset it names, and end.
    var cardsSetOnce: String? = nil
    /// --perks-set PRESET: set an upgrade preset's bans and Auto Pick ranking, and end.
    var perksSetOnce: String? = nil
    /// --cards-probe [boss|clear]: the Cards screen opened with a battle in hand, kept and closed, and end.
    var cardsProbe: BossWanted? = nil
    /// --card-swap "OUT,IN": one card taken out and another put in, with a battle in hand, and end.
    var cardSwapOnce: CardSwapOrder? = nil
    /// --history-json: every run under out/ (or `historyDir`) printed as one line of JSON.
    var historyJson = false
    var historyDir: String? = nil
    /// --catalog-json: what the game's latest export says of the card presets and tournaments.
    var catalogJson = false
    /// --summary-json <folder>: a run's folder, or a folder of them, each given its summary.json (Summary.swift).
    var summaryJson: String? = nil
    var noMotion = false
    var captureCheck = false
    var gems = false
    var demonOnSecondWind = false
    var barrageOnBoss = false
    var battleWatch = false
    var statsSurvey = false
    var findGem: String? = nil
    var findDemon: String? = nil
    var learnSurvey: String? = nil
    /// --fold-names: a run folder (or a folder of them) whose STATS names are folded into new files.
    var foldNames: String? = nil
    var mend: String? = nil
    var repair: String? = nil
    var dryRun = false
    /// --prune <dir>: take the pictures of complete readings out of finished runs (Prune.swift);
    /// --older-than: how long a run must have been finished (seconds; seven days unless said).
    var prune: String? = nil
    var pruneOlderThan: TimeInterval = 7 * 86_400
    var autoStart = false
    /// --dissonant: battles the tool starts from the main menu are Dissonant runs. "keep" leaves
    /// the disabled tab as the game has it; else the tab to disable (`DissonantTab`).
    var dissonant: String? = nil
    /// --end-at-wave: the wave that Dissonant run is ended at (EndWave.swift). Written only with `dissonant`
    /// (`ask`), so that no other battle is given it.
    var endWave: Int? = nil
    /// The kind of battle to start next: a Dissonant run without this tab, ended at `endWave` where there is one,
    /// or with nil a usual battle.
    mutating func ask(dissonant tab: String?, endWave wave: Int? = nil) {
        dissonant = tab
        endWave = tab == nil ? nil : wave
    }
    /// --keep-speed: the speed the game is found at is the speed the run keeps, not --speed's.
    var keepSpeed = false
    /// --start-when: with --auto-start and a battle already in hand at the start, "next" (the
    /// default) records it and starts the battle asked for when it ends; "now" ends it first.
    var startWhen = "next"
    /// --tournament: with --auto-start, the battle started is a tournament's, entered from the main
    /// menu (`enterTournament`); --ticket-gems N: with no free ticket, one may be bought for at most N gems.
    var tournament = false
    var ticketGems = 0
    /// Set on a start by `./capture` after a crash or an outage (`optionsOnRelaunch`), never by an
    /// option: the battle --tier or --dissonant asks for was started by the run this start
    /// carries on, so a battle found in hand is that one or one after it, and none is queued.
    var askedBattleDone = false
    /// Set with it: the run this start carries on had entered a tournament. Its battle may be the one found, and
    /// the farm it was to be followed by is known to that process alone (`driver.farmAfterTournament`).
    var tournamentEnteredBefore = false
    /// --observe: the run that drives the game sends it nothing. Every tap it would make is
    /// written to taps.jsonl as one not sent (GameIO.swift).
    var observe = false
    /// --collect auto|full|lean (Collection.swift): how much a battle is filmed. --every-wave in a
    /// driven run is full. --sample-every: a lean battle's film every that many waves; --coverage:
    /// the battles recorded in full that auto wants of a kind before it collects lean.
    var collect = "auto"
    var sampleEvery = 50
    var coverageBattles = 3
    var autoRestart = false
    /// The tier --auto-start picks on the main menu before it clicks BATTLE.
    var tier: Int? = nil
    /// --upgrades: the preset to buy in-run upgrades by, or "auto" for the card preset's.
    var upgrades: String? = nil
    /// Another presets file than upgrade-presets.json.
    var upgradePresets: String? = nil
    /// Taps a visit to the upgrade panel may make, so the game is not held paused for long.
    var upgradeTaps = 300
    /// Visits to the upgrade panel by the cash the top left shows (read on every look) are this
    /// many waves shown apart at the least (and a preset's `everyWaves` wave numbers apart).
    /// 0: none, only when the export is written.
    var upgradeEvery = 3
    var upgradesProbe = false
    /// --info-survey: every in-run upgrade's info pop-up read once (UpgradeInfoPopUp.swift).
    var infoSurvey = false
    /// --workshop-survey: the Workshop read through outside a battle (WorkshopSurvey.swift); --workshop-read <picture|folder>.
    var workshopSurvey = false
    var workshopRead: String? = nil
    var upgradesPlan: String? = nil
    /// --upgrades-replay: the run folder to play again, and the preset to buy by ("auto": the run's card preset's).
    var upgradesReplay: String? = nil
    var upgradesReplayPreset = "auto"
    var upgradesRead: String? = nil
    /// --perk-list: also open the game's list of perks and read which they are.
    var perkList = false
    var perksProbe = false
    var perksRead: String? = nil
    var heatRead: String? = nil
    var roundStatsRead: String? = nil
    /// --health-read <picture>, --health-learn <folder of runs>: see HealthBar.swift.
    var healthRead: String? = nil
    var cashRead: String? = nil
    /// --no-tower-stats-pass: the three tabs of upgrade cards are not read through at a battle's set-up.
    var noTowerStatsPass = false
    /// --coin-bonuses-read <picture>: the coin multiplier and All Coins Bonuses rows a picture shows.
    var coinBonusesRead: String? = nil
    var healthLearn: String? = nil
    /// --upgrades was not asked for: it is on by default, and a run without the presets or the
    /// in-run table carries on without it.
    var upgradesByDefault = false
    /// --no-health-trace: at home the bar is still read on every frame, and written once a wave.
    var noHealthTrace = false
}


/// Whether a run started without --remote links to the agent: its socket is there (the agent is
/// running, or was), and the environment does not say otherwise (TOWER_NO_REMOTE=1, for tests).
func linkToTheAgent(_ socket: String) -> Bool {
    guard environment["TOWER_NO_REMOTE"] == nil else { return false }
    var status = stat()
    return lstat(socket, &status) == 0 && (status.st_mode & S_IFMT) == S_IFSOCK
}

func fail(_ message: String) -> Never {
    var message = message
    // The game's window as it was when the run gave up, kept for whoever looks into why: the
    // set-up of 2026-12-05 02:34 could not read the speed, and nothing showed what covered it.
    // (Not from a lane, and only once the run has a folder: an option's error has neither.)
    let lane = (Thread.current.name ?? "").hasSuffix("reader") || Thread.current.name == "writer"
    if !lane, !outDir.isEmpty, FileManager.default.fileExists(atPath: outDir), let window = findWindow(owner: options.app),
       let image = picture(of: window) {
        let file = "failed-\(captureStamp().name).png"
        // (Since 2026-12-24 the file is not named: the message is shown in the apps, and the picture is in the run's folder.)
        if writePNG(image, to: "\(outDir)/\(file)") { message = (message.hasSuffix(".") ? String(message.dropLast()) : message) + ". A picture of the game's window as it was is kept with the run" }
    }
    reportFailure(message)
    // What has been screenshotted is still read and written. (Not from a lane: it cannot wait for itself.)
    if capturing, !(Thread.current.name ?? "").hasSuffix("reader"), !(Thread.current.name ?? "").hasSuffix("writer") {
        capturing = false
        pipeline.drain()
    }
    endProgram(1)
}


// Colour for the terminal log. Only when the output is a terminal: piped or redirected output, a
// terminal that says it is dumb, and a NO_COLOR environment all get plain text.
let useColor = isatty(STDOUT_FILENO) != 0
    && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    && ProcessInfo.processInfo.environment["TERM"] != "dumb"
enum Ink: String {
    case bold = "1", dim = "2", red = "31", green = "32", yellow = "33", magenta = "35", cyan = "36"
}
func paint(_ text: String, _ inks: Ink...) -> String {
    guard useColor, !inks.isEmpty else { return text }
    return "\u{1B}[" + inks.map { $0.rawValue }.joined(separator: ";") + "m" + text + "\u{1B}[0m"
}
func padLeft(_ text: String, _ width: Int) -> String {
    String(repeating: " ", count: max(0, width - text.count)) + text
}
/// "2026-11-28T07-03-42" → "07:03:42", and "…T07-03-42-754" → "07:03:42.754". The date is already
/// in the folder name.
func clock(_ capturedAt: String) -> String {
    guard let time = capturedAt.split(separator: "T").last, capturedAt.contains("T") else { return capturedAt }
    // A reread takes the time from the file name, which also carries milliseconds.
    let parts = time.split(separator: "-").map(String.init)
    return parts.prefix(3).joined(separator: ":") + (parts.count > 3 ? "." + parts[3] : "")
}
/// A log line's leading time, dimmed.
func timePrefix(_ capturedAt: String) -> String { paint(clock(capturedAt), .dim) + "  " }
func warning(_ text: String) -> String { paint("! " + text, .yellow) }

/// What is wrong with the command line, as it is said to the user.
struct OptionError: Error, Equatable {
    var message: String
    init(_ message: String) { self.message = message }
}

/// The program's own command line. A mistake in it is said, and the program ends.
func parseOptions() -> Options {
    do {
        let arguments = Array(CommandLine.arguments.dropFirst())
        // --help, anywhere on the line: the list is printed and nothing else is done.
        if arguments.contains("--help") || arguments.contains("-h") {
            Swift.print(usageText)
            exit(0)
        }
        if arguments.contains("--version") {
            Swift.print("towercollect \(toolBuild.words)")
            exit(0)
        }
        return try parseOptions(arguments)
    } catch {
        fail((error as? OptionError)?.message ?? "\(error)")
    }
}

/// A command line as options. (The switches that are settings of the readers, such as --reader,
/// are set as they are met.)
func parseOptions(_ arguments: [String]) throws -> Options {
    var options = Options()
    var args = arguments
    func value(_ flag: String) throws -> String {
        // Another option is not a value: "--out --gems" is an --out with none.
        guard let next = args.first, !next.hasPrefix("--") else { throw OptionError("\(flag) needs a value") }
        return args.removeFirst()
    }
    /// Every field of a list as a number, or nil if any one is not: a field that is dropped
    /// would let the rest pass as another list ("0.9,0.1,O.5,0.6,0.8" as four fractions).
    func numbers<Number>(_ text: String, by separator: Character, _ read: (Substring) -> Number?) -> [Number]? {
        let fields = text.split(separator: separator, omittingEmptySubsequences: false).map(read)
        return fields.contains { $0 == nil } ? nil : fields.compactMap { $0 }
    }
    var given: Set<String> = []
    // What the battle screen as home replaced (Home.swift, 2026-12-05), refused with what took its place;
    // and --stats, which became the default that day (2026-12-06: the switch is gone, --no-stats stays).
    let gone = ["--utility-every": "Utility is read on every wave's film of STATS", "--survival-every": "the survival sections are read on every wave's film of STATS",
                "--health-trace": "the health bar is read on every frame at home, and every change goes to health.csv (--no-health-trace: once a wave)",
                "--stats-sweep": "the whole STATS list is filmed every wave", "--no-health-looks": "the health bar is read on every frame at home",
                "--stats": "the tool drives the game and reads STATS unless told otherwise; --no-stats turns that off",
                "--render": "it drew the views as text with the terminal dashboard's program, which is gone (2026-12-14): the Mac app shows them, and --replay <dir> --plain prints a run as its log"]
    while !args.isEmpty {
        let flag = args.removeFirst()
        given.insert(flag)
        switch flag {
        case "--interval":
            guard let v = Double(try value(flag)), v.isFinite, v >= 0.5 else { throw OptionError("--interval needs a number of seconds, 0.5 or more") }
            options.interval = v
            options.intervalGiven = true
        case "--out": options.outDir = try value(flag)
        case "--app": options.app = try value(flag)
        case "--keep-every":
            guard let v = Int(try value(flag)), v >= 0 else { throw OptionError("--keep-every needs a whole number") }
            options.keepEvery = v
        case "--keep-stats-every":
            guard let v = Int(try value(flag)), v >= 0 else { throw OptionError("--keep-stats-every needs a whole number") }
            options.keepStatsEvery = v
        case "--keep-all": options.keepAll = true
        case "--save-all":
            options.keepAll = true
            options.cropKept = true
        case "--every-wave": options.everyWave = true
        case "--no-cross-checks": crossChecksEnabled = false
        case "--no-sequence-checks": sequenceChecksEnabled = false
        case "--reader":
            readerKind = try value(flag)
            guard ["vote", "match", "auto"].contains(readerKind) else { throw OptionError("--reader is vote, match or auto") }
        case "--build-templates": options.buildTemplates = try value(flag)
        case "--build-stats-templates": options.buildStatsTemplates = try value(flag)
        case "--gather-templates": options.gatherTemplates = try value(flag)
        case "--no-learning": learningEnabled = false
        case "--hours":
            guard let v = Double(try value(flag)), v.isFinite, v > 0 else { throw OptionError("--hours needs a positive number") }
            options.hours = v
        case "--once": options.once = true
        case "--plain": options.plain = true
        case "--no-motion": options.noMotion = true
        case "--capture-check": options.captureCheck = true
        case "--replay": options.replay = try value(flag)
        case "--browse":
            // The folder is optional: the newest run under out/ when none is named.
            options.browse = true
            if let next = args.first, !next.hasPrefix("--") { options.browseDir = args.removeFirst() }
        case "--remote":
            // The socket is optional: the agent's own place when none is named.
            options.remote = defaultRemoteSocket
            if let next = args.first, !next.hasPrefix("--") { options.remote = args.removeFirst() }
        case "--no-remote": options.noRemote = true
        case "--card-preset":
            let name = try value(flag).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw OptionError("--card-preset needs the name of a card preset") }
            options.cardPresetOnce = name
        case "--workshop-preset":
            let name = try value(flag).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw OptionError("--workshop-preset needs the name of a Workshop preset") }
            options.workshopPresetOnce = name
        case "--dissonant-cards":
            let tab = try value(flag).lowercased()
            guard DissonantTab(rawValue: tab) != nil else { throw OptionError("--dissonant-cards takes the tab the run goes without: attack, defense, utility or weapons") }
            options.dissonantCardsOnce = tab
        case "--cards-set":
            let name = try value(flag).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw OptionError("--cards-set needs the name of an upgrade preset") }
            options.cardsSetOnce = name
        case "--perks-set":
            let name = try value(flag).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw OptionError("--perks-set needs the name of an upgrade preset") }
            options.perksSetOnce = name
        case "--card-swap":
            let names = try value(flag).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard names.count == 2 else { throw OptionError("--card-swap takes two cards: the one to take out and the one to put in (\"Cash,Land Mine Stun\")") }
            options.cardSwapOnce = CardSwapOrder(out: names[0], put: names[1])
        case "--cards-probe":
            // What to wait for is optional: the battle is taken as it stands when it is not said.
            options.cardsProbe = .any
            if let next = args.first, !next.hasPrefix("--") {
                guard let wanted = BossWanted(rawValue: next.lowercased()), wanted != .any else { throw OptionError("--cards-probe takes boss or clear, or nothing") }
                options.cardsProbe = wanted
                args.removeFirst()
            }
        case "--history-json":
            options.historyJson = true
            if let next = args.first, !next.hasPrefix("--") { options.historyDir = args.removeFirst() }
        case "--summary-json": options.summaryJson = try value(flag)
        case "--catalog-json": options.catalogJson = true
        case "--ocr-file": options.ocrFile = try value(flag)
        case "--where": options.whereMode = true
        case "--reread": options.reread = try value(flag)
        case "--no-stats", "--no-perk-list", "--no-upgrades", "--no-gems", "--no-demon": break
        case "--no-health-trace": options.noHealthTrace = true
        case "--stats-probe": options.statsProbe = true
        case "--look": options.lookTo = try value(flag)
        case "--tap-at":
            guard let parts = numbers(try value(flag), by: ",", { Double($0) }), parts.count == 2, parts.allSatisfy({ (0...1).contains($0) }) else { throw OptionError("--tap-at needs two window fractions, such as 0.5,0.9") }
            options.tapAt = (parts[0], parts[1])
        case "--click-probe": options.clickProbe = true
        case "--scroll-probe": options.scrollProbe = true
        case "--foreground-clicks": options.foregroundClicks = true
        case "--no-setup": options.noSetup = true
        case "--gems": options.gems = true
        case "--demon-on-second-wind": options.demonOnSecondWind = true
        case "--barrage-on-boss": options.barrageOnBoss = true
        case "--auto-start": options.autoStart = true
        case "--dissonant":
            options.dissonant = "keep"
            if let next = args.first, !next.hasPrefix("--") {
                let said = next.lowercased()
                // "none" or "keep" is the same as no tab: the game's own choice is left (the error
                // below offered "none", and the phone sends "keep").
                guard said == "none" || said == "keep" || DissonantTab(rawValue: said) != nil else { throw OptionError("--dissonant takes the tab to disable: attack, defense, utility or weapons (or none, to leave it as the game has it)") }
                args.removeFirst()
                options.dissonant = said == "none" ? "keep" : said
            }
        case "--end-at-wave":
            guard let wave = Int(try value(flag)), endWaves.contains(wave) else { throw OptionError("--end-at-wave takes a wave from \(endWaves.lowerBound) to \(endWaves.upperBound)") }
            options.endWave = wave
        case "--keep-speed": options.keepSpeed = true
        case "--tournament": options.tournament = true
        case "--observe": options.observe = true
        case "--collect":
            let said = try value(flag).lowercased()
            guard ["auto", "full", "lean"].contains(said) else { throw OptionError("--collect takes auto, full or lean") }
            options.collect = said
        case "--sample-every":
            guard let every = Int(try value(flag)), every >= 2 else { throw OptionError("--sample-every takes a number of waves, 2 or more") }
            options.sampleEvery = every
        case "--coverage":
            guard let enough = Int(try value(flag)), enough >= 0 else { throw OptionError("--coverage takes a number of battles") }
            options.coverageBattles = enough
        case "--ticket-gems":
            guard let gems = Int(try value(flag)), gems >= 0, gems <= maxTicketGems else { throw OptionError("--ticket-gems takes the most gems a ticket may cost, from 0 (the free ticket only) to \(maxTicketGems)") }
            options.ticketGems = gems
        case "--start-when":
            let said = try value(flag).lowercased()
            guard said == "next" || said == "now" else { throw OptionError("--start-when takes next (after the battle in hand ends) or now (it is ended first)") }
            options.startWhen = said
        case "--auto-restart": options.autoRestart = true
        case "--tier":
            guard let v = Int(try value(flag)), v >= 1, v <= 99 else { throw OptionError("--tier needs a tier number, 1 or more") }
            options.tier = v
        case "--upgrades": options.upgrades = try value(flag)
        case "--upgrade-presets": options.upgradePresets = try value(flag)
        case "--upgrade-every":
            guard let v = Int(try value(flag)), v >= 0 else { throw OptionError("--upgrade-every needs a whole number of waves, 0 or more") }
            options.upgradeEvery = v
        case "--upgrade-taps":
            guard let v = Int(try value(flag)), v >= 1 else { throw OptionError("--upgrade-taps needs a whole number of taps, 1 or more") }
            options.upgradeTaps = v
        case "--upgrades-probe": options.upgradesProbe = true
        case "--info-survey": options.infoSurvey = true
        case "--workshop-survey": options.workshopSurvey = true
        case "--workshop-read": options.workshopRead = try value(flag)
        case "--upgrades-plan":
            // The preset is optional: "auto" (the card preset's) when none is named.
            if let next = args.first, !next.hasPrefix("--") { options.upgradesPlan = args.removeFirst() } else { options.upgradesPlan = "auto" }
        case "--upgrades-replay":
            options.upgradesReplay = try value(flag)
            if let next = args.first, !next.hasPrefix("--") { options.upgradesReplayPreset = args.removeFirst() }
        case "--upgrades-read": options.upgradesRead = try value(flag)
        case "--perk-list": options.perkList = true
        case "--perks-probe": options.perksProbe = true
        case "--perks-read": options.perksRead = try value(flag)
        case "--heat-read": options.heatRead = try value(flag)
        case "--round-stats-read": options.roundStatsRead = try value(flag)
        case "--health-read": options.healthRead = try value(flag)
        case "--cash-read": options.cashRead = try value(flag)
        case "--coin-bonuses-read": options.coinBonusesRead = try value(flag)
        case "--no-tower-stats-pass": options.noTowerStatsPass = true
        case "--health-learn": options.healthLearn = try value(flag)
        case "--battle-watch": options.battleWatch = true
        case "--find-gem": options.findGem = try value(flag)
        case "--find-demon": options.findDemon = try value(flag)
        case "--learn-survey": options.learnSurvey = try value(flag)
        case "--fold-names": options.foldNames = try value(flag)
        case "--mend": options.mend = try value(flag)
        case "--repair": options.repair = try value(flag)
        case "--prune": options.prune = try value(flag)
        case "--older-than":
            guard let age = pruneAge(try value(flag)) else { throw OptionError("--older-than takes a number of days or hours, such as 7d or 36h") }
            options.pruneOlderThan = age
        case "--dry-run": options.dryRun = true
        case "--stats-survey": options.statsSurvey = true
        case "--speed":
            // (No game speed is anywhere near a hundred; "inf" is a number to Double.)
            guard let v = Double(try value(flag)), v.isFinite, v > 0, v <= 100 else { throw OptionError("--speed needs a game speed above 0, such as 5.0") }
            options.gameSpeed = v
        case "--reopen":
            guard let parts = numbers(try value(flag), by: ",", { Double($0) }), parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 1 }) else {
                throw OptionError("--reopen needs four fractions between 0 and 1: closeX,closeY,openX,openY")
            }
            options.reopen = parts
        case "--help", "--version": break
        case let flag where gone[flag] != nil: throw OptionError("\(flag) is no more: \(gone[flag]!).")
        default: throw OptionError("unknown option: \(flag)")
        }
    }
    // Everything is collected unless told otherwise (2026-12-05): a run with none of the one-off
    // modes below drives the game (`stats`), with the perk list read, upgrades bought by the preset
    // (auto), gems taken and Demon Mode tapped after Second Wind. Each has its --no- switch;
    // --no-stats leaves the WAVE INFO-only run, which clicks nothing.
    let oneOff: Set<String> = ["--once", "--replay", "--browse", "--ocr-file", "--where", "--reread", "--stats-probe", "--click-probe", "--scroll-probe",
                               "--build-templates", "--build-stats-templates", "--gather-templates", "--capture-check", "--stats-survey", "--upgrades-probe",
                               "--info-survey", "--workshop-survey", "--workshop-read", "--upgrades-plan", "--upgrades-replay", "--upgrades-read", "--perks-probe", "--perks-read", "--heat-read", "--round-stats-read",
                               "--health-read", "--cash-read", "--coin-bonuses-read", "--health-learn", "--battle-watch", "--find-gem", "--find-demon",
                               "--learn-survey", "--fold-names", "--mend", "--repair", "--prune", "--dry-run", "--history-json", "--summary-json", "--catalog-json", "--card-preset", "--workshop-preset", "--dissonant-cards", "--cards-set", "--perks-set", "--cards-probe", "--card-swap"]
    if !given.contains("--no-stats"), given.isDisjoint(with: oneOff) {
        (options.stats, options.everyWave) = (true, true)
        // "Every wave", said in a run that drives the game: every wave filmed (Collection.swift).
        if given.contains("--every-wave") {
            if given.contains("--collect"), options.collect != "full" { throw OptionError("--every-wave does not go with --collect \(options.collect)") }
            options.collect = "full"
        }
        if !given.contains("--no-perk-list") { options.perkList = true }
        if options.upgrades == nil, !given.contains("--no-upgrades") { (options.upgrades, options.upgradesByDefault) = ("auto", true) }
        if !given.contains("--no-gems") { options.gems = true }
        if !given.contains("--no-demon") { options.demonOnSecondWind = true }
    }
    // An option and the switch that leaves it out say opposite things: neither is taken for the
    // other. (--gems --no-gems took the gems, and --upgrades auto --no-upgrades bought.)
    for (on, off) in [("--gems", "--no-gems"), ("--upgrades", "--no-upgrades"), ("--perk-list", "--no-perk-list"),
                      ("--demon-on-second-wind", "--no-demon"), ("--speed", "--keep-speed")] where given.contains(on) && given.contains(off) {
        throw OptionError("\(on) does not go with \(off)")
    }
    // --dry-run by itself was a run that recorded (it is in the one-off modes, and nothing but
    // --mend and --fold-names asks whether it was given).
    if given.contains("--dry-run"), !given.contains("--mend"), !given.contains("--repair"), !given.contains("--fold-names"), !given.contains("--prune") {
        throw OptionError("--dry-run goes with --mend, --repair, --fold-names or --prune: it says to print what they would do")
    }
    if given.contains("--older-than"), !given.contains("--prune") { throw OptionError("--older-than goes with --prune") }
    if options.observe, !options.stats { throw OptionError("--observe does not go with \(arguments.first { $0 == "--no-stats" || oneOff.contains($0) } ?? "--no-stats"): it is for a run that would drive the game") }
    // An option that would do nothing as the command line stands is refused, not passed over.
    // One that works the game does nothing where the game is not driven, and its refusal names
    // what stopped the driving: --no-stats, or the first one-off mode given.
    let notDriving = arguments.first { $0 == "--no-stats" || oneOff.contains($0) } ?? "--no-stats"
    for flag in ["--no-setup", "--speed", "--gems", "--no-tower-stats-pass", "--auto-start", "--auto-restart", "--upgrades", "--perk-list", "--demon-on-second-wind", "--barrage-on-boss"] where given.contains(flag) && !options.stats {
        throw OptionError("\(flag) does not go with \(notDriving)")
    }
    // Starting a battle is followed by the set-up: it is what pauses the new battle and finds STATS.
    for flag in ["--auto-start", "--auto-restart"] where given.contains(flag) && options.noSetup {
        throw OptionError("\(flag) does not go with --no-setup: a battle the script starts has to be set up")
    }
    for flag in ["--upgrade-presets"] where given.contains(flag) && options.upgrades == nil && options.upgradesPlan == nil && options.upgradesReplay == nil && options.perksSetOnce == nil && options.cardsSetOnce == nil {
        throw OptionError("\(flag) goes with --upgrades, --upgrades-plan or --upgrades-replay")
    }
    if given.contains("--upgrade-taps"), options.upgrades == nil { throw OptionError("--upgrade-taps goes with --upgrades") }
    if given.contains("--upgrade-every"), options.upgrades == nil, options.upgradesReplay == nil { throw OptionError("--upgrade-every goes with --upgrades or --upgrades-replay") }
    if given.contains("--foreground-clicks"), !options.stats, !options.statsSurvey, !options.upgradesProbe, !options.perksProbe, !options.infoSurvey, !options.workshopSurvey, options.cardsProbe == nil, options.cardSwapOnce == nil { throw OptionError("--foreground-clicks does not go with \(notDriving)") }
    // The tier is picked on the main menu, which only --auto-start works.
    if options.dissonant != nil, !options.autoStart { throw OptionError("--dissonant goes with --auto-start: the Dissonant run is started from the main menu") }
    if options.endWave != nil, options.dissonant == nil { throw OptionError("--end-at-wave goes with --dissonant: only a Dissonant run is ended at a wave") }
    if options.tier != nil, !options.autoStart { throw OptionError("--tier goes with --auto-start: the tier is picked on the main menu before BATTLE is clicked") }
    if given.contains("--start-when"), !options.autoStart { throw OptionError("--start-when goes with --auto-start: it says when the battle asked for is started") }
    if options.tournament, !options.autoStart { throw OptionError("--tournament goes with --auto-start: the tournament is entered from the main menu") }
    if options.tournament, options.tier != nil || options.dissonant != nil { throw OptionError("--tournament does not go with --tier or --dissonant: the league is the tournament's tier") }
    if given.contains("--ticket-gems"), !options.tournament { throw OptionError("--ticket-gems goes with --tournament") }
    for flag in ["--collect", "--sample-every", "--coverage"] where given.contains(flag) && !options.stats {
        throw OptionError("\(flag) does not go with \(notDriving): it says how much a driven run films")
    }
    if options.browse, options.replay != nil { throw OptionError("--browse does not go with --replay: --browse opens a run whole, --replay plays one folder through") }
    // The remote tells of a run being captured, replayed or browsed: the other one-off modes have none.
    if options.remote != nil, let mode = arguments.first(where: { oneOff.contains($0) && !["--replay", "--browse"].contains($0) }) {
        throw OptionError("--remote does not go with \(mode)")
    }
    if options.noRemote, options.remote != nil { throw OptionError("--no-remote does not go with --remote") }
    // Run by hand, a capture (or a replay, or a browse) is shown in the Mac app: it links to the
    // agent by itself when the agent's socket is there (a socket nobody answers on is tried now and
    // then, as one the agent left).
    let linkable = !given.contains("--once") && (given.isDisjoint(with: oneOff) || options.replay != nil || options.browse)
    if options.remote == nil, !options.noRemote, linkable, linkToTheAgent(defaultRemoteSocket) { options.remote = defaultRemoteSocket }
    // Under --no-stats, looking every two seconds catches every wave at the game's fastest speed.
    // A driven run watches the battle screen on every frame (Home.swift); its interval, half a
    // second, is only how long the wave may go unread before a jump in it counts as unseen
    // (`WaveJump`).
    if options.everyWave, !options.intervalGiven { options.interval = options.stats ? 0.5 : 2 }
    return options
}

/// The options of a start by `./capture` after a crash or a recognition outage. It is given the
/// options of the run's first start, and what those asked to be done once is not done twice:
///
///   - `--start-when now` ended the battle in hand for the one asked for. The battle in hand now
///     may be the one asked for, so none is ended: it is "next".
///   - `--tournament` entered a tournament, with a ticket bought for up to `--ticket-gems`. Where
///     the run had entered one (or what it had done is not known: `done` is nil), none is entered
///     again and no gems are spent; and no battle of another kind is started in its place, which
///     would be a run of the wrong kind. The tool records the battle it finds, or waits for one.
///   - the battle `--tier` or `--dissonant` asks for, where the run had started a battle itself,
///     is in hand or over (`askedBattleDone`): a battle found in hand has none queued after it.
///     (Not known: it is queued after the battle in hand, as a first start would.)
///   - a Dissonant run is made once (since 2026-12-17). One the run had started is in hand, or over:
///     with auto-restart on, usual battles come after it. The wave it was to end at goes with it: that of
///     the battle in hand is read from the run's events (`doneBefore`).
func optionsOnRelaunch(_ given: Options, done: DoneBefore?) -> Options {
    var options = given
    options.startWhen = "next"
    if options.tournament, done?.tournamentEntered ?? true {
        options.tournament = false
        options.ticketGems = 0
        options.autoStart = false
    }
    options.askedBattleDone = done?.battleStarted ?? false
    options.tournamentEnteredBefore = done?.tournamentEntered ?? false
    if done?.dissonantStarted == true { options.ask(dissonant: nil) }
    return options
}
