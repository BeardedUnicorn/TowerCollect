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
    var clickProbe = false
    var scrollProbe = false
    var foregroundClicks = false
    var noSetup = false
    var gameSpeed = 5.0
    var plain = false
    var replay: String? = nil
    var render: (width: Int, height: Int)? = nil
    var noMotion = false
    var captureCheck = false
    var gems = false
    var demonOnSecondWind = false
    var battleWatch = false
    var statsSurvey = false
    /// Under --stats the whole STATS list is swept every so many waves: 10 unless said, 0 never.
    var statsSweep = 10
    /// Under --stats the Utility section is visited every so many waves: 1 is every wave, 0 never.
    var utilityEvery = 1
    /// On a Utility visit, the survival sections above it are read too, every so many waves: 1 is
    /// every visit, 0 never (Survival.swift).
    var survivalEvery = 1
    /// --health-trace K,M: the health bar read on every frame for K waves every M (HealthTrace.swift).
    var healthTrace: (waves: Int, every: Int)? = nil
    var findGem: String? = nil
    var findDemon: String? = nil
    var learnSurvey: String? = nil
    /// --fold-names: a run folder (or a folder of them) whose STATS names are folded into new files.
    var foldNames: String? = nil
    var dryRun = false
    var autoStart = false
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
    /// many waves shown apart at the least (a preset's `everyWaves` when it asks for more).
    /// 0: none, only when the export is written.
    var upgradeEvery = 3
    var upgradesProbe = false
    /// --info-survey: every in-run upgrade's info pop-up read once (UpgradeInfoPopUp.swift).
    var infoSurvey = false
    var upgradesPlan: String? = nil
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
    /// --no-health-looks: the modal is not closed as each wave begins to read the health bar.
    var noHealthLooks = false
    /// --upgrades was not asked for: it is on by default, and a run without the presets or the
    /// in-run table carries on without it.
    var upgradesByDefault = false
    /// --no-health-trace: at home the bar is still read on every frame, and written once a wave.
    var noHealthTrace = false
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
        if writePNG(image, to: "\(outDir)/\(file)") { message += " (The game's window as it was is kept as \(file).)" }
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
        return try parseOptions(Array(CommandLine.arguments.dropFirst()))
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
        // Another option is not a value: "--out --stats" is an --out with none.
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
        case "--render":
            guard let parts = numbers(try value(flag).lowercased(), by: "x", { Int($0) }), parts.count == 2, parts[0] >= 60, parts[1] >= 20 else { throw OptionError("--render needs a size such as 120x34 (60x20 or more)") }
            options.render = (parts[0], parts[1])
        case "--ocr-file": options.ocrFile = try value(flag)
        case "--where": options.whereMode = true
        case "--reread": options.reread = try value(flag)
        case "--stats":
            options.stats = true
            options.everyWave = true
        case "--no-stats", "--no-perk-list", "--no-upgrades", "--no-gems", "--no-demon": break
        case "--no-health-trace": options.noHealthTrace = true
        case "--stats-probe": options.statsProbe = true
        case "--click-probe": options.clickProbe = true
        case "--scroll-probe": options.scrollProbe = true
        case "--foreground-clicks": options.foregroundClicks = true
        case "--no-setup": options.noSetup = true
        case "--gems": options.gems = true
        case "--demon-on-second-wind": options.demonOnSecondWind = true
        case "--auto-start": options.autoStart = true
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
        case "--upgrades-plan":
            // The preset is optional: "auto" (the card preset's) when none is named.
            if let next = args.first, !next.hasPrefix("--") { options.upgradesPlan = args.removeFirst() } else { options.upgradesPlan = "auto" }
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
        case "--no-health-looks": options.noHealthLooks = true
        case "--battle-watch": options.battleWatch = true
        case "--find-gem": options.findGem = try value(flag)
        case "--find-demon": options.findDemon = try value(flag)
        case "--learn-survey": options.learnSurvey = try value(flag)
        case "--fold-names": options.foldNames = try value(flag)
        case "--dry-run": options.dryRun = true
        case "--stats-survey": options.statsSurvey = true
        case "--stats-sweep":
            guard let v = Int(try value(flag)), v >= 0 else { throw OptionError("--stats-sweep needs a number of waves (0 for none)") }
            options.statsSweep = v
        case "--utility-every":
            guard let v = Int(try value(flag)), v >= 0, v <= 1000 else { throw OptionError("--utility-every needs a whole number of waves: 1 for every wave, 0 for never") }
            options.utilityEvery = v
        case "--health-trace":
            let parts = try value(flag).split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 2, let waves = parts[0], let every = parts[1], waves > 0, every > waves else {
                throw OptionError("--health-trace needs two whole numbers of waves, K,M: K waves traced every M, with M above K (such as 3,50)")
            }
            options.healthTrace = (waves, every)
        case "--survival-every":
            guard let v = Int(try value(flag)), v >= 0, v <= 1000 else { throw OptionError("--survival-every needs a whole number of waves: 1 for every visit, 0 for never") }
            options.survivalEvery = v
        case "--speed":
            // (No game speed is anywhere near a hundred; "inf" is a number to Double.)
            guard let v = Double(try value(flag)), v.isFinite, v > 0, v <= 100 else { throw OptionError("--speed needs a game speed above 0, such as 5.0") }
            options.gameSpeed = v
        case "--reopen":
            guard let parts = numbers(try value(flag), by: ",", { Double($0) }), parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 1 }) else {
                throw OptionError("--reopen needs four fractions between 0 and 1: closeX,closeY,openX,openY")
            }
            options.reopen = parts
        default: throw OptionError("unknown option: \(flag)")
        }
    }
    // Everything is collected unless told otherwise (2026-12-05): a run with none of the one-off
    // modes below is a --stats run with the perk list read, upgrades bought by the preset (auto),
    // gems taken and Demon Mode tapped after Second Wind. Each has its --no- switch; --no-stats
    // leaves the WAVE INFO-only run of before.
    let oneOff: Set<String> = ["--once", "--replay", "--render", "--ocr-file", "--where", "--reread", "--stats-probe", "--click-probe", "--scroll-probe",
                               "--build-templates", "--build-stats-templates", "--gather-templates", "--capture-check", "--stats-survey", "--upgrades-probe",
                               "--info-survey", "--upgrades-plan", "--upgrades-read", "--perks-probe", "--perks-read", "--heat-read", "--round-stats-read",
                               "--health-read", "--cash-read", "--coin-bonuses-read", "--health-learn", "--battle-watch", "--find-gem", "--find-demon",
                               "--learn-survey", "--fold-names", "--dry-run"]
    if !given.contains("--no-stats"), given.isDisjoint(with: oneOff) {
        if !options.stats { (options.stats, options.everyWave) = (true, true) }
        if !given.contains("--no-perk-list") { options.perkList = true }
        if options.upgrades == nil, !given.contains("--no-upgrades") { (options.upgrades, options.upgradesByDefault) = ("auto", true) }
        if !given.contains("--no-gems") { options.gems = true }
        if !given.contains("--no-demon") { options.demonOnSecondWind = true }
    }
    // What the battle screen as home has replaced (Home.swift); TOWER_HOME=stats keeps the old way.
    if homeMode {
        let gone = ["--utility-every": "Utility is read on every wave's film of STATS", "--survival-every": "the survival sections are read on every wave's film of STATS",
                    "--health-trace": "the health bar is read on every frame at home, and every change goes to health.csv (--no-health-trace: once a wave)"]
        for (flag, instead) in gone.sorted(by: { $0.key < $1.key }) where given.contains(flag) {
            throw OptionError("\(flag) is no more: \(instead). (TOWER_HOME=stats keeps the modal open on STATS, as before.)")
        }
    }
    // Looking every two seconds catches every wave at the game's fastest speed. Under --stats a
    // look is a screenshot of STATS, and the sooner a new wave is seen the sooner its WAVE INFO
    // is screenshotted, so it looks twice a second.
    // An option that would do nothing as the command line stands is refused, not passed over.
    if options.stats, options.once {
        throw OptionError("--once does not go with --stats: a --stats run goes on until it is stopped, or for --hours")
    }
    for flag in ["--no-setup", "--speed", "--gems", "--stats-sweep", "--utility-every", "--survival-every", "--health-trace", "--no-tower-stats-pass", "--auto-start", "--auto-restart", "--upgrades", "--perk-list", "--demon-on-second-wind"] where given.contains(flag) && !options.stats {
        throw OptionError("\(flag) goes with --stats")
    }
    // Starting a battle is followed by the set-up: it is what pauses the new battle and finds STATS.
    for flag in ["--auto-start", "--auto-restart"] where given.contains(flag) && options.noSetup {
        throw OptionError("\(flag) does not go with --no-setup: a battle the script starts has to be set up")
    }
    for flag in ["--upgrade-presets"] where given.contains(flag) && options.upgrades == nil && options.upgradesPlan == nil {
        throw OptionError("\(flag) goes with --upgrades or --upgrades-plan")
    }
    if given.contains("--upgrade-taps"), options.upgrades == nil { throw OptionError("--upgrade-taps goes with --upgrades") }
    if given.contains("--upgrade-every"), options.upgrades == nil { throw OptionError("--upgrade-every goes with --upgrades") }
    if given.contains("--foreground-clicks"), !options.stats, !options.statsSurvey, !options.upgradesProbe, !options.perksProbe, !options.infoSurvey { throw OptionError("--foreground-clicks goes with --stats") }
    // The tier is picked on the main menu, which only --auto-start works.
    if options.tier != nil, !options.autoStart { throw OptionError("--tier goes with --auto-start: the tier is picked on the main menu before BATTLE is clicked") }
    if options.render != nil, options.replay == nil { throw OptionError("--render goes with --replay") }
    // Under --stats a wave's count is the last look before the wave turned, so it is short of the
    // wave's end by up to one look: at half a second that is 3% of an eight-second wave on
    // average, where a second was 6%. A look is the stream's newest frame and costs little.
    if options.everyWave, !options.intervalGiven { options.interval = options.stats ? 0.5 : 2 }
    return options
}
