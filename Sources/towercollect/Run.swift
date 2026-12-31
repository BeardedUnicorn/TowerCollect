// The modes, the capture loops, and the program's entry.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Vision

// Ctrl-C asks the loop to finish its current look and stop, so the last held reading is written
// and the closing totals are printed. A second Ctrl-C quits at once. (Under the dashboard the
// terminal hands Ctrl-C over as a key, and the dashboard sets the same flag.)
private let stopFlag = Atomic<Bool>(false)
/// Whether a stop has been asked for. Read on every thread.
var stopRequested: Bool { stopFlag.load(ordering: .relaxed) }
func requestStop() { stopFlag.store(true, ordering: .relaxed) }

private let pauseFlag = Atomic<Bool>(false)
/// Whether the capture is paused (the dashboard's p): no looking, no clicking, until u.
var pauseRequested: Bool { pauseFlag.load(ordering: .relaxed) }
func requestPause() { pauseFlag.store(true, ordering: .relaxed) }
func requestResume() { pauseFlag.store(false, ordering: .relaxed) }

/// Waits while the capture is paused. Where the tool drives the game it is paused too, as for an upgrade
/// visit (`pauseForWork`): the modal closed, a gem in sight taken, the speed set to x0.0; and on
/// carrying on it is set going again at its speed, and the loop goes on from the battle screen.
/// Under --no-stats the tool never sets the speed (WAVE INFO covers the control), so only the
/// script stands. A stop asked for meanwhile leaves the game as it is, paused.
func waitWhilePaused() {
    guard pauseRequested, !stopRequested else { return }
    let window = options.stats && findWindow(owner: options.app) != nil
    let held = window ? pauseForWork("your pause") : nil
    let said: String
    if !options.stats {
        said = "Paused: the capture is not looking or tapping. The game runs on: this capture only watches it, and does not set its speed."
    } else if !window {
        said = "Paused: the capture is not looking or tapping. The game's window is not on screen, so the game was not paused."
    } else if held?.paused == true {
        said = "Paused: the game is at x0.0 and the capture is not looking or tapping."
    } else if held?.pause == .battleOver {
        said = "Paused: the capture is not looking or tapping (the battle has ended)."
    } else {
        said = "Paused: the capture is not looking or tapping, but the game's speed could not be read: it may still be running."
    }
    // (The key on a line of its own since 2026-12-24: the apps have a Continue button, `LogLine.terminalOnly`.)
    if !stopRequested {
        print(timePrefix(stamp()) + warning(said))
        print(paint("(u to carry on.)", .dim))
    }
    onMain { dashboardModel.pauseTaken = true }
    let endedBefore = driver.endedByTool
    var ended = false
    while pauseRequested, !stopRequested {
        pollStop()
        // The phone's commands are taken while standing too: a speed asked for now is the one
        // the game is set going at.
        doDriverCommands(at: .playerPause)
        // A command has ended the battle: there is nothing left to stand paused for, and what comes
        // after it is the loop's to do. (Until 2026-12-16 the tool stood on the end box until Resume.)
        if driver.endedByTool, !endedBefore {
            ended = true
            requestResume()
            onMain { if dashboardModel.status == .paused { dashboardModel.status = .capturing } }
            break
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    var carrying = "Carrying on"
    if let held = held {
        if stopRequested {
            if held.paused { carrying = "Stopping with the game paused at x0.0: it is left that way." }
        } else if ended {
            // No speed to set again: the battle is over.
            if held.paused { driver.stoodForPlayer(held.since.seconds()) }
        } else {
            let resumed = resumeAfterWork(held, what: "while the capture was paused", toolsOwn: false)
            // The wave stood still for the pause: its length leaves it out.
            if held.paused { driver.stoodForPlayer(resumed.pausedSeconds) }
            if let back = resumed.back, back.isAt(speedToSet()) { carrying += ": the game is at x\(speedToSet())" }
            // As for a sweep or a visit: `pausedSeconds` is the part of `seconds` the game stood still.
            let seconds = (resumed.pausedSeconds * 100).rounded() / 100
            var fields: [String: Any] = ["paused": held.paused, "seconds": seconds]
            if held.paused { fields["pausedSeconds"] = seconds }
            if let back = resumed.back { fields["speedSet"] = back.isAt(speedToSet()) }
            recordEvent("playerPause", fields)
        }
    }
    driver.pauseEnded()
    onMain { dashboardModel.pauseTaken = false }
    if !stopRequested || held?.paused == true { print(timePrefix(stamp()) + carrying) }
}

/// A replay's controls: paused, and asked to jump to its end.
let replayPaused = Atomic<Bool>(false)
let replayToEnd = Atomic<Bool>(false)

func watchForInterrupt() {
    // The flag is made before the handler can run: a handler must not be the one to create it.
    _ = stopRequested
    signal(SIGINT) { _ in
        if stopFlag.exchange(true, ordering: .relaxed) { _exit(130) }
    }
    // A `kill`, and the terminal closing, stop the run the same way: what has been screenshotted
    // is read and written first. (They once ended the tool where it stood, with rows still
    // waiting, and `./capture` took the hang-up for a crash and started the tool again.)
    signal(SIGTERM) { _ in
        if stopFlag.exchange(true, ordering: .relaxed) { _exit(143) }
    }
    signal(SIGHUP) { _ in
        if stopFlag.exchange(true, ordering: .relaxed) { _exit(129) }
    }
}

/// Which TheTowerSDK wrote the catalogs beside the tool ("@beardedunicorn/thetowersdk 3.9.0"):
/// each says it as `source`. The small ones are tried first; nil when none is there.
func sdkSource() -> String? {
    for name in ["cards.json", "battle-conditions.json", "perks.json", "in-run-upgrades.json"] {
        let path = "\(packageFolder?.path ?? ".")/\(name)"
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let source = root["source"] as? String, !source.isEmpty else { continue }
        return source
    }
    return nil
}

/// What the run was made with, written once as `run.json` beside its readings: whoever reads
/// the files later has the options, the speed, the window's size and the tool's version and commit there.
/// `schema` goes up when a field of readings.jsonl or events.jsonl changes its meaning.
/// 3: `wavesSkippedBefore` no longer holds the wave numbers that went by while the tool was away
/// from the title (`wavesUnseenBefore`); readings.jsonl may hold `lateStats` lines; the CSVs end
/// in a `battle` column and every event says its battle.
/// 4: a row with `wavesPassedOver` covers the waves after its own the tool let by (`WavePass`): its
/// count, its `cash` and its `waveSeconds` are theirs too.
func writeRunFile() {
    let path = "\(outDir)/run.json"
    guard !FileManager.default.fileExists(atPath: path) else { return }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    iso.timeZone = .current
    var object: [String: Any] = [
        "schema": 4,
        "tool": "towercollect",
        "startedAt": iso.string(from: Date()),
        "timeZone": TimeZone.current.identifier,
        "arguments": Array(CommandLine.arguments.dropFirst()),
        "reader": readerKind,
        "lookSeconds": options.interval,
        "everyWave": options.everyWave,
        "stats": options.stats,
        "app": options.app,
    ]
    if options.stats {
        object["gameSpeed"] = options.gameSpeed
        // How much it films: auto, full or lean, as asked (each battle's choice is a `collectMode` event).
        object["collect"] = options.collect
    }
    // `./capture` started the tool again after a crash: this folder carries on the run the
    // folder before it was of, and says so, so the two are read as one run (RunLibrary.swift).
    if let again = environment["TOWER_CAPTURE_RELAUNCH"].flatMap({ Int($0) }), again > 0 {
        object["relaunch"] = ["count": again, "reason": environment["TOWER_CAPTURE_RELAUNCH_REASON"] ?? "crash"]
        if let before = folderCarriedOn(by: outDir) { object["continues"] = before }
    }
    if let version = toolBuild.version { object["version"] = version }
    if let commit = toolBuild.commit { object["commit"] = commit }
    // The TheTowerSDK the catalogs it names things by were written from.
    if let source = sdkSource() { object["sdkVersion"] = source }
    // The game's build, by its own export (written every five minutes while it runs).
    if let export = findGameExport().flatMap(readGameExport) {
        if let version = export.gameVersion { object["gameVersion"] = version }
        if let version = export.dataVersion { object["gameDataVersion"] = version }
    }
    if let window = findWindow(owner: options.app) {
        object["window"] = ["width": Int(window.bounds.width), "height": Int(window.bounds.height)]
    }
    // The card preset in use when the run began, by the game's export, and how old that export was.
    if let export = findGameExport().flatMap(readGameExport) {
        var said: [String: Any] = ["exportedAt": export.exportedAt ?? isoTime(export.writtenAt),
                                   "ageSeconds": max(0, Int(Date().timeIntervalSince(export.writtenAt).rounded()))]
        if let preset = export.cardPreset { said["cardPreset"] = preset }
        object["export"] = said
    }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted]),
          let text = String(data: data, encoding: .utf8) else { return }
    append(text, to: path)
}

/// Which build of the tool this is: the version tools/version.sh works out from git, the same for the
/// Mac app, the phone's and the agent when all are built from one checkout; and the commit, with
/// "-dirty" where changes were not committed.
struct ToolBuild: Sendable, Equatable {
    var version: String?
    var commit: String?

    /// "0.2.7 (a5ced3c)", as --version prints it.
    var words: String { (version ?? "of no version known") + (commit.map { " (\($0))" } ?? "") }
}

/// Read once, as the program starts (`runMain`): the tool may be built again while it runs.
let toolBuild = buildOf(program: Bundle.main.executableURL?.resolvingSymlinksInPath(), checkout: packageFolder)

/// What was stamped beside the program when it was built ("0.2.7 a5ced3c"): the checkout may have gone
/// on since, and a viewer the agent starts is not built for it. A stamp older than the program is of the
/// build before, by hand since then; with none that is good, the checkout is asked as it stands.
func buildOf(program: URL?, checkout: URL?) -> ToolBuild {
    func changed(_ path: String) -> Date? { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }
    if let program = program?.path, let built = changed(program), let stamped = changed(program + ".version"), stamped >= built,
       let text = try? String(contentsOfFile: program + ".version", encoding: .utf8) {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if let version = parts.first { return ToolBuild(version: version, commit: parts.dropFirst().first) }
    }
    guard let script = checkout?.appendingPathComponent("tools/version.sh") else { return ToolBuild() }
    func said(_ asked: [String]) -> String? {
        let run = Process()
        run.executableURL = script
        run.arguments = asked
        let out = Pipe()
        run.standardOutput = out
        run.standardError = FileHandle.nullDevice
        guard (try? run.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        run.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return run.terminationStatus == 0 && !text.isEmpty ? text : nil
    }
    return ToolBuild(version: said([]), commit: said(["--commit"]))
}

private let stampFormatter: DateFormatter = {
    let formatter = DateFormatter()
    // A fixed format wants the POSIX locale: under another calendar (Buddhist, Japanese) or a
    // 12-hour setting the user's own locale writes, and reads, another year or hour.
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    return formatter
}()
func stamp(_ date: Date = Date()) -> String { stampFormatter.string(from: date) }
func stampDate(_ capturedAt: String) -> Date? { stampFormatter.date(from: String(capturedAt.prefix(19))) }
/// When a screenshot was taken, from its name ("2026-11-30T04-19-28-409.png"), to the millisecond.
func shotDate(_ name: String) -> Date? {
    guard name.count >= 23, let second = stampDate(name), let millis = Int(name.dropFirst(20).prefix(3)) else { return nil }
    return second.addingTimeInterval(Double(millis) / 1000)
}

/// The time for a reading and the name its screenshot is kept under, from one reading of the
/// clock. The name carries milliseconds: two captures can fall in one second.
func captureStamp() -> (capturedAt: String, name: String) {
    let now = Date()
    let capturedAt = stamp(now)
    return (capturedAt, "\(capturedAt)-\(String(format: "%03d", Int(now.timeIntervalSince1970 * 1000) % 1000))")
}

var csvPath: String { "\(outDir)/readings.csv" }
var jsonPath: String { "\(outDir)/readings.jsonl" }

/// How the run looks at the game, in a few words: at the start, and on the dashboard.
var lookNote: String {
    options.stats ? "one reading per wave, the battle screen watched on every frame"
        : options.everyWave ? "one reading per wave, looking every \(options.interval)s" : "capturing every \(Int(options.interval))s"
}

var modeNote: String {
    lookNote
    + ", read by " + ["vote": "text recognition (five-way vote)", "match": "the glyph matcher",
                       "auto": "the glyph matcher, with the vote for anything it cannot read"][readerKind]!
}

/// Says what this run is.
func announce() {
    print(paint("TowerCollect", .bold, .cyan))
    print("  " + paint("writing to", .dim) + " " + paint(outDir, .bold))
    print("  " + paint("mode", .dim) + "       " + lookNote)
    print("  " + paint("reader", .dim) + "     " + ["vote": "text recognition, five-way vote", "match": "glyph matcher",
                                                       "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!
        + (readerKind == "auto" && learningEnabled ? paint(" (and it learns from the vote)", .dim) : ""))
    if options.cropKept {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, cut down to the panel (about 0.7 MB each)")
    } else if options.keepAll {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, whole (about 1.3 MB each)")
    }
    if options.reopen != nil { print("  " + warning("The panel is opened again by a click in the game's window before every capture.")) }
    print("  " + paint(outputView == .dashboard ? "q or Ctrl-C to stop" : "Ctrl-C to stop", .dim))
    print("")
}

// Getting ready. The first use of each reader is slow (the templates are a few megabytes, and the
// text recogniser loads its models on its first request), so both are done once here, and then one
// look at the game says whether there is anything to read. Nothing from this look is recorded.
func getReady() {
    guard !options.once else { return }
    print(paint("Getting ready…", .dim))
    fflush(stdout)
    let began = Date()
    if readerKind == "match" || (readerKind == "auto" && matcherAvailable) {
        let templates = glyphTemplates()
        print("  " + paint("✓", .green) + " glyph templates loaded (\(templates.values.values.reduce(0) { $0 + $1.count } + templates.title.values.reduce(0) { $0 + $1.count }) drawings)")
    }
    if readerKind != "match" {
        if let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let blank = context.makeImage() {
            _ = recognise(blank)
        }
        if recogniser.failure == nil { print("  " + paint("✓", .green) + " text recognition loaded") }
    }
    var state = warning("The game's window is not on screen yet. Waiting for it.")
    if let window = findWindow(owner: options.app) {
        if options.reopen == nil, let image = picture(of: window) {
            let reading = readPanel(image)
            readerCounts = (0, 0)
            if reading.panelOpen {
                state = "the Wave Info panel is showing: " + paint("Tier \(reading.tier!), wave \(reading.panelWave!)", .bold)
            } else {
                state = options.stats ? "the game window is found; the set-up will open the Wave Info panel"
                    : warning("The game window is found, but the Wave Info panel is not showing. Open it in the game.")
            }
        } else if options.reopen != nil {
            state = "the game window is found"
        } else {
            state = paint("✗ The game window is found but could not be captured. Check Screen Recording permission.", .bold, .red)
        }
    }
    print("  " + state)
    print(paint("● Ready", .bold, .green) + paint(String(format: " after %.1fs.", Date().timeIntervalSince(began)), .dim)
        + (options.everyWave ? " Each wave is written below as it is read." : " Each capture is written below."))
    print("")
    fflush(stdout)
}

func sayStanding(_ text: String) {
    if let standing = standingProblem, standing.text == text, Date().timeIntervalSince(standing.saidAt) < 60 { return }
    standingProblem = (text, Date())
    print(timePrefix(stamp()) + text)
}
/// How long the game's window may be gone before a run that drives it ends.
enum WindowGone {
    static let patience: TimeInterval = 600
    static func ends(since: Date, now: Date = Date()) -> Bool { now.timeIntervalSince(since) >= patience }
}

func noWindowText() -> String { warning("The game's window is not on screen") }
let captureFailedText = paint("✗ The game's window could not be captured. Check the Screen Recording permission of the app the capture was started from.", .bold, .red)

func runStats() -> Never {
    guard AXIsProcessTrusted() else {
        fail("The capture taps in the game, which needs the Accessibility permission for the app it was started from (System Settings > Privacy & Security > Accessibility)")
    }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil {
        fail("The capture cannot tap in the background on this Mac (a function it relies on is missing)")
    }
    if clickMode == .background {
        print("  " + paint("clicks", .dim) + "     in the background: the mouse is left alone and the game can sit behind other windows (not minimised)")
        print("  " + paint("to stop", .dim) + "    Ctrl-C here, or hold Escape for a second in any app")
    } else {
        print("  " + paint("clicks", .dim) + "     with the real mouse: keep the game window in front and uncovered")
        print("  " + paint("to stop", .dim) + "    hold Escape for a second in any app")
        print("             Moving the mouse makes the capture hold off until it has been still for three seconds.")
    }
    print("")
    // How much each battle is filmed (Collection.swift): the battles recorded so far are counted
    // off the driver, for auto; until they are, it films every wave.
    collection.asked = options.collect
    if options.collect == "auto", !outDir.isEmpty {
        countCoverage(root: (outDir as NSString).deletingLastPathComponent, live: (outDir as NSString).lastPathComponent)
    }
    print("  " + paint("collect", .dim) + "    " + (options.collect == "full" ? "every wave filmed (Every wave is on)"
        : options.collect == "lean" ? "lean: a full film every \(options.sampleEvery) waves, and what the capture decides by on the battle screen"
        : "auto: every wave while this tier on this build has under \(options.coverageBattles) battles recorded in full (always for a tournament), lean after: a film every \(options.sampleEvery) waves"))
    // `./capture` started the tool again, after it crashed or its text recognition stopped
    // working (`RecogniserOutage`): the run's history says so.
    if let again = environment["TOWER_CAPTURE_RELAUNCH"].flatMap({ Int($0) }), again > 0 {
        let reason = environment["TOWER_CAPTURE_RELAUNCH_REASON"] ?? "crash"
        let what = reason == "recognition" ? "Text recognition stopped working and the capture was started again"
            : reason == "stalled" ? "The capture had stopped answering, and was stopped and started again" : "The capture crashed and was started again"
        print(timePrefix(stamp()) + warning("\(what) (\(again) so far). It carries on from the screen the game is on."))
        recordEvent("relaunched", ["count": again, "reason": reason])
    }
    if let asked = options.upgrades { driver.upgrades = startUpgrades(asked) }
    // (Switched off from the phone while the battle was waited for, it stays off.)
    remoteFacts.withLock { $0.buying = buyingUpgrades != nil }
    // --observe: the run goes through every step, and sends the game nothing (GameIO.swift, `takeOptions`).
    if observeOnly {
        print(timePrefix(stamp()) + paint("Observing: nothing is sent to the game. Each tap the capture would make is written down as not sent; the game does not answer them, so what is seen is what the capture would do first on each screen.", .bold, .cyan))
    }
    // What was looked at before anything was tapped (`runAll`), in the run's record.
    recordStartCheck()
    // (In a pool of its own, as each look of the loop below is: this thread never ends, and what
    // the set-up's looks autoreleased was held for the whole run.)
    if !options.noSetup { autoreleasepool { setUpForStats() } }
    // The account the battle is played with: the game's export, copied as it stands.
    keepExport(.start)
    // From here this thread only drives. It stays on the battle screen, and when the wave turns
    // films STATS and screenshots WAVE INFO (Home.swift). Reading is the lanes' work (Pipeline.swift).
    var lost = 0
    var ended = false
    /// When the game's window was first found gone, until it is back (`WindowGone`).
    var windowGoneSince: Date? = nil
    driver.extraLooks = 0
    driver.waveSeenAt = Date()
    var outageSaid = false
    var sleepWatch = SleepWatch()
    var batteryWatch = BatteryWatch()
    if PowerState.now.onBattery {
        say(warning("The Mac is on battery: it sleeps when the battery runs low, and the game stands still until it wakes. Plug it in for a long run."))
    }
    if options.autoRestart { print("  " + paint("restart", .dim) + "    when a battle ends, RETRY is tapped and the new battle is set up and recorded") }
    print("  " + paint("screen", .dim) + "     the battle screen, with the modal closed: as each wave begins the modal is opened, STATS filmed and WAVE INFO screenshotted")
    print("  " + paint("health", .dim) + "     the tower's health bar is read on every frame on the battle screen"
        + (options.noHealthTrace ? " and written once a wave" : ", and every change written"))
    if options.gems { print("  " + paint("gems", .dim) + "       the ad gem and floating gems are taken from the battle screen as they show") }
    print("  " + paint("counts", .dim) + "     Second Wind and Demon Mode are read on each wave's film of STATS, and each time either fires is recorded with its wave"
        + (options.demonOnSecondWind ? "; when Second Wind fires Demon Mode's button is watched from the battle screen, and tapped once the tower is under half its health, or, on Tier 14 and up, at the wave before the next boss" : "")
        + (options.barrageOnBoss ? "; Missile Barrage's button is tapped at the first boss alive whose hit would end the tower" : ""))
    print("  " + paint("perks", .dim) + "      the bar is read each wave: a perk taken is recorded with its wave"
        + (options.perkList ? "; the game's list of perks is filmed after each" : " (which ones is not read: the perk list is off)")
        + ". In a tournament the bar is the heat's: each step is recorded" + (options.perkList ? ", and the heat modal read" : ""))
    if driver.upgrades != nil { print("  " + paint("upgrades", .dim) + "   when the cash buys a level of the preset (\(options.upgradeEvery) waves apart at least), the game is paused and they are bought at x1") }
    /// A new wave's trip begins; the trip that ended is finished once the film has its count.
    func newWave(_ key: String, away: Double) {
        let before = driver.wave, beforeTier = titleTierWave(lastPanelKey).tier
        // A lower wave is a new battle: the last one's tower stats are written while the title is
        // still its own (`startNextTrip` moves it to the new battle's).
        if let before = before, let wave = titleWave(key), wave < before { writeTowerStats(why: "battle end") }
        // The waves let by since the last film: one, passed over at a high speed (`WavePass`), or many,
        // in a lean battle (Collection.swift).
        driver.startNextTrip(key, away: away, passed: home.passed == nil ? 0 : max(1, driver.passedSinceTrip))
        // A lower wave than the last is a new battle: one the tool did not start (RETRY clicked by
        // hand, or by the game), else `restartBattle` counts it. It is counted as one, and its export
        // kept, as for one the tool started (on 2026-12-06 one went on as the battle before it).
        if let before = before, let wave = driver.wave, wave < before {
            driver.battles += 1
            // (Far into a battle it may be a title misread lower: the wave it is to end at is kept for the next title
            // to settle. Let go at once, a run would have gone on past it for one bad reading.)
            let endWave = wave > 10 ? driver.endWave : nil
            battleCounted()
            driver.endWaveBefore = endWave.map { EndWaveBefore(wave: $0, tier: beforeTier, reached: before, key: lastPanelKey) }
            // Before the new battle's export is read: it says the new battle's cards (as in
            // `restartBattle`). Reset after it, the cards it said were lost until the next rewrite.
            // (Slowed for the last battle's watch, the game still goes at x1: set from home.)
            if driver.demon.slowedFrom != nil { driver.speedOwed = true }
            driver.demon.newBattle()
            driver.nuke.newBattle()
            driver.barrage.newBattle()
            driver.cardSwap = CardSwapWatch()
            pipeline.battleBegins()
            driver.coinMultiplier.newBattle()
            driver.towerStats.newBattle()
            driver.upgradeMaps = [:]
            driver.healthInfoWave = nil
            print(timePrefix(stamp()) + paint("↻ A new battle, seen at wave \(wave): battle \(driver.battles) of this run.", .bold, .cyan))
            recordEvent("battleStarted", ["by": "seen", "battle": driver.battles, "wave": wave])
            keepExport(.start)
            driver.gems.newBattle()
            // Seen from near its start, a battle is bought for from the workshop's levels. Met
            // further in (or a title misread lower), it waits for an export of its own: bought by
            // the workshop's levels it would be bought again for levels it has.
            driver.battleKind = .unknown
            // (Before the upgrades choose their preset again: a farm after a tournament is not one.)
            driver.tournament.newBattle()
            if wave <= 10 { driver.upgrades?.newBattle() } else { driver.upgrades?.metPartWay() }
            driver.perks.newBattle()
            startAtChosenSpeed()
        }
    }
    /// Neither the modal nor the battle screen as it should be: the way back is looked for, and a
    /// battle that has ended is restarted or ends the run. True when the run ends.
    /// The next battle was not started, and the run stops: why, as `restartBattle` kept it, in the log and as an
    /// event the apps are told (since 2026-12-24; until then "The GAME STATS box did not close", whatever it was).
    func sayNotStarted(or other: String) {
        guard !stopRequested else { return }
        let why = driver.restartFailure ?? other
        driver.restartFailure = nil
        print(timePrefix(stamp()) + paint("The next battle was not started: \(why). Stopping.", .bold, .yellow))
        recordEvent("battleNotStarted", ["why": why, "screen": driver.screenSeen?.name ?? ""])
    }
    func lostTheScreen() -> Bool {
        if lost == 5 {
            sayStanding(warning("The battle screen is not showing. Waiting for it."))
        }
        guard let why = findTheWayBack() else { return false }
        sayCardSwapAtTheEnd()
        // What was asked as the battle fell is taken before what comes next is decided (`DriverMoment.battleOver`).
        // Not after a tournament's battle, whose farm is put back by what was kept of it, nor one that was left.
        if !(driver.screenSeen == .battleEnded && driver.tournament.isTournament), driver.battleLeftSince == nil {
            doDriverCommands(at: .battleOver)
        }
        if driver.screenSeen == .battleEnded, driver.tournament.isTournament {
            // A tournament the tool entered from a farm: its box is closed by OK (its rank recorded
            // first), and the farm started again; so is one entered from the main menu, with
            // auto-restart on. Otherwise the run ends, and the box is left for the player: another
            // tournament battle takes a ticket, which is theirs to spend.
            // (A start by `./capture` during a tournament the run had entered has no farm kept: the one that follows
            // with auto-restart on, on the tier the menu has. Until 2026-12-27 such a run stopped at the box.)
            if let farm = driver.farmAfterTournament ?? farmAfterATournamentCarriedOn(), farmGoesOn(farm, autoRestart: options.autoRestart) {
                driver.farmAfterTournament = nil
                print(timePrefix(stamp()) + paint("The tournament battle has ended: \(why). Back to the farm" + (farm.tier.map { " on Tier \($0)" } ?? "") + ".", .bold, .cyan))
                driver.nextTier = farm.tier
                options.ask(dissonant: farm.dissonant, endWave: farm.endWave)
                // (Its tier not known, BATTLE is tapped on the tier the main menu is on.)
                options.autoStart = true
                if closeTournamentBox(), restartBattle() {
                    lost = 0
                    return false
                }
                sayNotStarted(or: "the TOURNAMENT STATS box did not close for the main menu")
                return true
            }
            // A card swapped in the battle is put back at once (the player's choice of 2026-12-16): the one
            // thing the box is closed for here.
            if cardsSwapped() != nil {
                print(timePrefix(stamp()) + paint("The tournament battle has ended: \(why). Its box is closed, to put the swapped card back. Another tournament battle takes a ticket, so none is started.", .bold, .yellow))
                putBackAfterTournament()
                return true
            }
            print(timePrefix(stamp()) + paint("The tournament battle has ended: \(why). Another takes a ticket, so nothing is tapped. Stopping.", .bold, .yellow))
            return true
        } else if driver.battleLeftSince != nil {
            print(timePrefix(stamp()) + paint("\(why). Stopping.", .bold, .yellow))
            return true
        } else if goesOn(after: driver.screenSeen, autoRestart: options.autoRestart) {
            print(timePrefix(stamp()) + paint("The battle has ended: \(why).", .bold, .yellow))
            if restartBattle() {
                lost = 0
                return false
            }
            sayNotStarted(or: "the GAME STATS box did not close")
            return true
        }
        print(timePrefix(stamp()) + paint("The battle has ended: \(why). Stopping.", .bold, .yellow))
        // The game is not left on the box: HOME, and a card preset that was waiting is taken.
        if let left = leaveForHome() { print(timePrefix(stamp()) + paint(left, .dim)) }
        return true
    }
    while !stopRequested, deadline.map({ Date() < $0 }) ?? true {
        stampAlive()
        let playerPaused = pauseRequested
        waitWhilePaused()
        // What the phone asked for since the last look (RemoteCommands.swift).
        if !stopRequested { autoreleasepool { doDriverCommands(at: .battle) } }
        // A start that asked for the battle found in hand to be ended (--start-when now).
        if !stopRequested { autoreleasepool { endForStartIfAsked(at: .battle) } }
        // A Mac that slept since the last look: the game is where it was left, paused or not.
        // (After a pause of the player's own the game is theirs: the clocks are only read.)
        let slept = sleepWatch.slept()
        // Time asleep, or stood paused for the player, is none a window or a battle was waited for: one
        // gone before it is given its ten minutes again. And what the Mac slept of a pause is none of the
        // wave's: the pause is measured awake (`AwakeClock`).
        if playerPaused || slept != nil {
            windowGoneSince = nil
            driver.battleLeftSince = nil
        }
        if playerPaused, let asleep = slept { driver.stoodForPlayer(asleep) }
        if let asleep = slept, !playerPaused, !stopRequested, recogniser.failure == nil, findWindow(owner: options.app) != nil {
            autoreleasepool { afterWake(slept: asleep) }
        }
        let started = Date()
        tellDashboardWhatIsNext(now: started)
        tellStartNext()
        keepExportIfRewritten()
        // The run's summary.json, every ten minutes, off the driver (Summary.swift).
        summaryClock.tick(outDir)
        // Sweeps whose frames have been read since the last look (StatsSections.swift).
        if options.stats { autoreleasepool { takeFinishedSweeps() } }
        // Second Wind and Demon Mode, as the STATS lane and the sweeps have read them.
        if options.stats { takeCounts() }
        reportCamera()
        // The battery said when it is low (Power.swift), and what went wrong with the recogniser
        // written down (RecogniserTrouble.swift) before an outage ends the run.
        watchBattery(&batteryWatch)
        recordRecogniserTroubles()
        let failingSince = recogniser.failingSince
        if RecogniserOutage.restartDue(failingSince: failingSince, now: started, underScript: RecogniserOutage.underScript, stuck: recognitionGate.stuck,
                                       failingsBegun: recogniser.failingsBegun) {
            restartForRecognition()
        } else if let since = failingSince, started.timeIntervalSince(since) >= RecogniserOutage.patience, !outageSaid {
            outageSaid = true
            print(timePrefix(stamp()) + warning("Text recognition has failed for a minute and does not come back by itself. "
                + "STATS is read by glyph meanwhile; gems, upgrades, sweeps and the end of a battle wait for it. Stop the capture and start it again."))
        }
        // One look, and whatever it leads to. This thread runs for the whole capture, so what
        // the system autoreleases along the way is let go at the end of each look.
        autoreleasepool {
        if findWindow(owner: options.app) == nil {
            sayStanding(noWindowText())
            // The game is not there to look at: it is looked for twice a second (this turn of the
            // loop had nothing else to wait on, and ran a core flat out), and a window gone for
            // ten minutes ends the run, so that whoever watches it is told.
            let since = windowGoneSince ?? Date()
            windowGoneSince = since
            if WindowGone.ends(since: since) {
                print(timePrefix(stamp()) + paint("✗ The game's window has been gone for \(Int(WindowGone.patience / 60)) minutes. The capture ends here.", .bold, .red))
                recordEvent("windowGone", ["seconds": Int(Date().timeIntervalSince(since))])
                ended = true
            } else {
                pause(0.5)
            }
        } else {
            windowGoneSince = nil
            // At home on the battle screen until the wave turns (Home.swift).
            standingProblem = nil
            switch watchHome(for: 1.0) {
            case .turned:
                lost = 0
                waveTurned { key, away in newWave(key, away: away) }
                endAtWaveIfReached()
            case .turn:
                lost = 0
                if !endAtWaveIfReached() { homeDuties() }
            case .lost:
                lost += 1
                if lostTheScreen() { ended = true }
            }
        }
        }
        if ended { break }
    }
    stopNow()
}

func runLoop() {
  if !options.once { keepExport(.start) }
  while !stopRequested, deadline.map({ Date() < $0 }) ?? true {
    waitWhilePaused()
    let started = Date()
    if !options.once { keepExportIfRewritten() }
    reportCamera()
    // As in the driving loop: what one look autoreleases is let go when the look is over.
    autoreleasepool {
    if let window = findWindow(owner: options.app) {
        if let r = options.reopen {
            click(at: pointIn(window, fx: r[0], fy: r[1]))
            Thread.sleep(forTimeInterval: 0.6)
            click(at: pointIn(window, fx: r[2], fy: r[3]))
            Thread.sleep(forTimeInterval: 0.8)
        }
        let (capturedAt, shot) = captureStamp()
        let path = "\(outDir)/\(shot).png"
        if let image = picture(of: window) {
            standingProblem = nil
            let reading = readPanel(image)
            rememberReading(reading)
            if options.everyWave {
                recordOncePerWave(reading, capturedAt: capturedAt, path: path, image: image)
            } else {
                record(reading, capturedAt: capturedAt, path: path, image: image)
            }
            missing = reading.panelOpen ? 0 : missing + 1
            if missing == (options.everyWave ? 10 : 3) { print(timePrefix(capturedAt) + warning("The Wave Info panel is not showing. Open it in the game.")) }
        } else {
            sayStanding(captureFailedText)
        }
    } else {
        sayStanding(noWindowText())
    }
    }
    if options.once { break }
    // Wait out the interval in short steps, so Ctrl-C is answered straight away.
    while !stopRequested, Date().timeIntervalSince(started) < options.interval { Thread.sleep(forTimeInterval: 0.1) }
}
  beginClosing()
  if stopRequested { print("") }
  flushHeld()
  writeReadyRows(force: true)
  sayClosingSummary()
}

/// When this process began: `launched`, set first thing in `runMain`. (It was a global of its
/// own, `Date()` when first asked for: which was at the closing summary, so the run was taken to
/// have lasted no time and the line saying how long the game stood paused was never printed.)
var runBegan: Date { launched }

/// What the dashboard was last told is coming, and when the folder and the disk were last
/// measured. They belong to the capture thread.
nonisolated(unsafe) private var nextTold = NextDue()
nonisolated(unsafe) private var diskMeasuredAt: Date? = nil

/// Whether this start of the tool made its run's folder (and so may take it away again).
nonisolated(unsafe) var runFolderMadeHere = false

/// Takes a run's folder away when nothing was written into it but the readings table's header:
/// no row, no event, no picture, no log.
func removeRunFolderIfEmpty(_ folder: String) {
    guard !folder.isEmpty, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
    let kept = names.filter { $0 != ".DS_Store" }
    guard kept.allSatisfy({ $0 == "readings.csv" }) else { return }
    if kept.contains("readings.csv") {
        guard let text = try? String(contentsOfFile: "\(folder)/readings.csv", encoding: .utf8),
              text.split(separator: "\n", omittingEmptySubsequences: true).count <= 1 else { return }
    }
    try? FileManager.default.removeItem(atPath: folder)
}

/// Megabytes a folder's files hold (not those of folders inside it).
func folderMegabytes(_ path: String) -> Double? {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
    var bytes = 0.0
    for name in names {
        if let size = (try? FileManager.default.attributesOfItem(atPath: "\(path)/\(name)"))?[.size] as? NSNumber { bytes += size.doubleValue }
    }
    return bytes / 1_000_000
}

/// Gigabytes free for this user on the disk a folder is on.
func freeGigabytes(_ path: String) -> Double? {
    let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values?.volumeAvailableCapacityForImportantUsage.map { Double($0) / 1_000_000_000 }
}

/// Tells the dashboard when the next sweep, gem look and export fall due, the cash the export
/// gave, and (once a minute) the folder's size and the disk's room. Only what has changed is
/// handed over. A disk nearly full is also said in the log, once, while there is time to act.
func tellDashboardWhatIsNext(now: Date = Date()) {
    var next = nextTold
    // Every wave's STATS is filmed: no sweep is waited for.
    next.sweepWave = nil
    // An ad gem seen at home is taken at once: it is due now.
    next.adGemAt = options.gems ? (driver.gems.sighted?.ad == true ? now : driver.gems.adGemNext(after: now)) : nil
    if let state = driver.upgrades {
        // The game rewrites its export every five minutes.
        next.exportAt = (state.exportReadAt ?? state.presetExportAt).map { $0.addingTimeInterval(300) }
        next.exportCash = state.levels.export?.cash
        next.exportWrittenAt = state.levels.export?.writtenAt
    }
    next.recogniserFailing = recogniser.failingSince != nil
    next.relaunches = environment["TOWER_CAPTURE_RELAUNCH"].flatMap { Int($0) } ?? 0
    if diskMeasuredAt.map({ now.timeIntervalSince($0) >= 60 }) ?? true {
        diskMeasuredAt = now
        let before = next.freeGB
        next.folderMB = folderMegabytes(outDir).map { ($0 * 10).rounded() / 10 }
        next.freeGB = freeGigabytes(outDir).map { ($0 * 10).rounded() / 10 }
        // Under the floor the run stops while it can still write what it has read: on a full
        // disk the readings themselves are lost, and nothing says so.
        if let free = next.freeGB, free < stopDiskGigabytes, !stopRequested {
            print(timePrefix(stamp()) + paint(String(format: "✗ The disk has %.1f GB free: the capture stops here, while what it has read can still be written. Make room on the Mac's disk.", free), .bold, .red))
            recordEvent("diskFull", ["freeGB": free])
            requestStop()
        }
        if let free = next.freeGB, free < lowDiskGigabytes, (before ?? .infinity) >= lowDiskGigabytes {
            print(timePrefix(stamp()) + warning("The disk has \(String(format: "%.1f", free)) GB free. Screenshots that are kept take about 0.7 MB a wave; when the disk is full, readings are lost."))
        }
    }
    guard next != nextTold else { return }
    nextTold = next
    guard outputView == .dashboard else { return }
    onMain { dashboardModel.next = next }
}

/// The disk's free room under which a capture says so, and under which it stops (a run is not
/// begun with under `startFreeGigabytes`, 5).
let lowDiskGigabytes = 4.0
let stopDiskGigabytes = 2.0

/// What became of the run's waves, in a line or two: how many were written, how many wave
/// numbers the game never showed (its Wave Skip card), how many the tool passed over, how many the
/// game showed that have no row, and how long the tool held the game paused.
func waveAccount(rows: Int, shown: Int, notShown: Int, unseen: Int = 0, passedOver: Int = 0, held: Double, ran: Double, stats: Bool) -> [String] {
    guard stats, shown > 0 || rows > 0 else { return [] }
    var lines: [String] = []
    var text = "\(rows) wave\(rows == 1 ? "" : "s") written."
    if notShown > 0 { text += " \(notShown) wave number\(notShown == 1 ? "" : "s") the game never showed (the Wave Skip card)." }
    if unseen > 0 { text += " \(unseen) more went by while the capture was away from the title (skipped, or played unseen)." }
    if passedOver > 0 { text += " \(passedOver) passed over, to keep the game at its speed or for a perk to be read." }
    let lost = max(0, shown - rows - passedOver)
    if lost > 0 { text += " " + warning("\(lost) wave\(lost == 1 ? "" : "s") the game showed \(lost == 1 ? "has" : "have") no row.") }
    lines.append(text)
    if held >= 1, ran > 0 {
        lines.append("The game stood paused for the capture \(ageText(held)) of \(ageText(ran)) (\(String(format: "%.0f", 100 * held / ran))%): sweeps of STATS and visits to the upgrade panel.")
    }
    return lines
}

/// Where the readings went and how they were read: the last thing a capture says.
func sayClosingSummary() {
    if options.stats { writeTowerStats(why: "stop") }
    // (The folder, once: no other line of a capture names a file or a path, since 2026-12-24.)
    print(paint("Stopped.", .bold, .green) + " The run is in \(outDir)")
    for line in waveAccount(rows: rowsWritten, shown: driver.tripsBegun, notShown: driver.wavesNotShown, unseen: driver.wavesUnseen, passedOver: driver.wavesPassedOver, held: driver.heldInAll,
                            ran: Date().timeIntervalSince(runBegan), stats: options.stats) { print(line) }
    for line in utilityAccount() { print(line) }
    if let line = survivalAccount() { print(line) }
    if options.stats, healthWritten > 0 {
        print("Tower health: \(healthWritten) reading\(healthWritten == 1 ? "" : "s") of the bar written ("
            + (options.noHealthTrace ? "once a wave" : "every change on the battle screen, and once each wave") + ").")
    }
    if let line = namesTally.withLock({ $0.line }) { print(line) }
    if let line = countRisesLine() { print(line) }
    // Every run keeps its timings; the summary prints them when asked (TOWER_TIMING).
    if !outDir.isEmpty, !timings.all.isEmpty, !timings.write(to: timingsPath) { print(warning("The run's timings could not be written.")) }
    // The battles in the figures a coach decides by, as the run's files now stand (Summary.swift).
    if !outDir.isEmpty, !summaryClock.finish(outDir) { print(warning("The run's summary could not be written.")) }
    if timings.shown { for line in timings.lines { print(line) } }
    if readerKind == "auto", matcherAvailable {
        print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote)."
            + (learnedCount > 0 ? " New drawings learned: \(learnedCount)." : ""))
        if let waiting = waitingSummary {
            print("Drawings still waiting for a second sighting (kept for the next run): \(waiting).")
        }
    }
}

/// The whole run, start to finish. Under the dashboard this is what the capture thread does.
func runAll() {
    // This thread works the game: its reads go to the recogniser before the lanes' (`RecognitionGate`).
    RecognitionPriority.mark(.driver)
    // Before anything is tapped: room on the disk, a recogniser that answers, and the game as the tool last
    // saw it (StartCheck.swift). (Until 2026-12-16 it came after the pause at once, which had by then
    // paused the battle in hand, or started one, for a run that was then refused.)
    if options.stats { checkBeforeDriving() }
    // Then, before anything slow: a driven run pauses the game the moment it can.
    if options.stats, !options.noSetup {
        pauseAtOnce(app: options.app, folder: outDir, foreground: options.foregroundClicks)
        // Asked to stop while it was still waiting for a battle.
        if stopRequested { stopNow() }
    }
    announce()
    autoreleasepool { getReady() }
    if options.stats { runStats() }
    // --reopen clicks with the real mouse, and without the permission the clicks go nowhere
    // and nothing says so.
    if options.reopen != nil, !AXIsProcessTrusted() {
        fail("--reopen clicks in the game, which needs Accessibility permission for the app this runs from (System Settings > Privacy & Security > Accessibility).")
    }
    runLoop()
}

/// --capture-check: takes the window's picture both ways, in memory and by the screenshot command,
/// and says whether they are the same picture, how long each takes, and what each reads as.
/// Clicks nothing.
func checkCapture() {
    guard let window = findWindow(owner: options.app) else { fail("no window owned by \"\(options.app)\" is on screen") }
    func timed<Value>(_ work: () -> Value) -> (Value, Double) {
        let began = Date()
        let value = work()
        return (value, Date().timeIntervalSince(began))
    }
    let file = NSTemporaryDirectory() + "tower-capture-check-\(getpid()).png"
    defer { try? FileManager.default.removeItem(atPath: file) }
    _ = picture(of: window) // the first one finds the window, which takes longer
    var quickTimes: [Double] = [], slowTimes: [Double] = []
    var quick: CGImage? = nil, slow: CGImage? = nil
    for _ in 0..<5 {
        let (image, seconds) = timed { picture(of: window) }
        quick = image
        quickTimes.append(seconds)
    }
    print("in memory:          \(quick.map { "\($0.width) x \($0.height)" } ?? "failed")  taken by \(camera.lastWay)  "
        + String(format: "%.0f ms each", 1000 * quickTimes.sorted()[quickTimes.count / 2]))
    for _ in 0..<3 {
        let (image, seconds) = timed { capture(window, to: file) ? loadImage(file) : nil }
        slow = image
        slowTimes.append(seconds)
    }
    print("screenshot command: \(slow.map { "\($0.width) x \($0.height)" } ?? "failed")  "
        + String(format: "%.0f ms each (before the file is read)", 1000 * slowTimes.sorted()[slowTimes.count / 2]))
    guard let quick = quick, let slow = slow else { return }
    if let a = Pixels(quick), let b = Pixels(slow), a.width == b.width, a.height == b.height {
        var differ = 0, far = 0
        for index in stride(from: 0, to: a.data.count, by: 4) {
            let distance = max(abs(Int(a.data[index]) - Int(b.data[index])), abs(Int(a.data[index + 1]) - Int(b.data[index + 1])), abs(Int(a.data[index + 2]) - Int(b.data[index + 2])))
            if distance > 0 { differ += 1 }
            if distance > 8 { far += 1 }
        }
        // The top of the modal (its title and tabs) does not move between the two pictures.
        var still = 0, stillDiffer = 0, stillFar = 0, worst = 0
        for y in (a.height * 3 / 100)..<(a.height * 12 / 100) {
            for x in (a.width / 5)..<(a.width * 4 / 5) {
                let index = (y * a.width + x) * 4
                let distance = max(abs(Int(a.data[index]) - Int(b.data[index])), abs(Int(a.data[index + 1]) - Int(b.data[index + 1])), abs(Int(a.data[index + 2]) - Int(b.data[index + 2])))
                still += 1
                if distance > 0 { stillDiffer += 1 }
                if distance > 2 { stillFar += 1 }
                worst = max(worst, distance)
            }
        }
        print(String(format: "in the title and tabs, which hardly move: %.2f%% of pixels differ, %.2f%% by more than 2, by %d at most", 100 * Double(stillDiffer) / Double(max(1, still)), 100 * Double(stillFar) / Double(max(1, still)), worst)
            + "  (in memory: \(quick.colorSpace?.name as String? ?? "no colour space"); command: \(slow.colorSpace?.name as String? ?? "unnamed colour space"))")
        let all = a.width * a.height
        print(String(format: "pixels that differ: %.2f%%; by more than 8 in a channel: %.2f%% (the game draws between the two, so some do)", 100 * Double(differ) / Double(all), 100 * Double(far) / Double(all)))
    } else {
        print(paint("the two pictures are different sizes: the glyph templates would not fit the in-memory one", .bold, .red))
    }
    for (name, image) in [("in memory", quick), ("screenshot command", slow)] {
        let matched = matchPanel(image)
        let shown: String
        switch showing(image) {
        case .waveInfo(let key): shown = "WAVE INFO, \(key)"
        case .stats(let key): shown = "STATS, \(key)"
        case .neither: shown = "neither tab"
        }
        print("\(name): the driver sees \(shown); the matcher reads " + (matched.panelOpen ? "Tier \(matched.tier!) wave \(matched.panelWave!), \(matched.complete ? "complete" : "incomplete: unsure of \(matched.unsettled.prefix(5))")" : "no panel"))
    }
}

/// The options are the program's from here on. --observe is taken with them, before anything can send the
/// game a click: it was taken as the loop began, and the pause at once before that (`pauseAtOnce`) paused
/// the live game, and with --auto-start would have started a battle in it.
func takeOptions(_ asked: Options) {
    options = asked
    observeOnly = asked.observe
}

/// The program, start to finish: the option decides the mode.
func runMain() -> Never {
    launched = Date()
    // `./capture` runs the tool in the background, and a shell starts such a program with Ctrl-C ignored:
    // until a run sets its own handler (`watchForInterrupt`) it ends the program, as it does any other. (A
    // --prune, a --mend or a --reread could not be stopped from the keyboard until 2026-12-16.)
    signal(SIGINT, SIG_DFL)
    // The reading process of a capture (RecogniserWorker.swift): it answers requests, and nothing else.
    if CommandLine.arguments.dropFirst().first == "--recogniser-worker" { runRecogniserWorker() }
    // However the program ends, the learned drawings and kept pictures still being written are
    // written first (a probe ends with exit(0) straight after keeping its pictures).
    atexit {
        finishSavingLearned()
        pictureWriter.drain()
        recogniserWorker?.stop()
    }
    takeOptions(parseOptions())
    // (Read now: the agent may build the tool again while this one runs.)
    _ = toolBuild

    if let folder = options.buildTemplates {
        buildTemplates(from: folder)
        exit(0)
    }

    if let folder = options.buildStatsTemplates {
        buildStatsTemplates(from: folder)
        exit(0)
    }

    if let folder = options.learnSurvey {
        learnSurvey(folder)
        exit(0)
    }

    if let folder = options.foldNames {
        foldNamesCommand(folder, dryRun: options.dryRun)
        exit(0)
    }

    // --prune: the pictures of complete readings taken out of finished runs (Prune.swift).
    if let folder = options.prune {
        prune(folder, olderThan: options.pruneOlderThan, dryRun: options.dryRun)
        exit(0)
    }
    if let folder = options.mend {
        mendCommand(folder, dryRun: options.dryRun)
        exit(0)
    }
    if let folder = options.repair {
        repairCommand(folder, dryRun: options.dryRun)
        exit(0)
    }

    if let path = options.findDemon {
        findDemonIn(path)
        exit(0)
    }

    if let path = options.findGem {
        findGemIn(path)
        exit(0)
    }

    if let folder = options.gatherTemplates {
        gatherTemplates(from: folder)
        exit(0)
    }

    if let path = options.upgradesRead {
        readUpgradePicture(path)
        exit(0)
    }

    if let path = options.workshopRead {
        readWorkshopPictures(path)
        exit(0)
    }

    if let path = options.roundStatsRead {
        readRoundStatsPicture(path)
        exit(0)
    }

    if let path = options.heatRead {
        readHeatPicture(path)
        exit(0)
    }

    if let path = options.perksRead {
        readPerkPicture(path)
        exit(0)
    }

    if let path = options.cashRead {
        readCashPicture(path)
        exit(0)
    }

    if let path = options.coinBonusesRead {
        readCoinBonusesPicture(path)
        exit(0)
    }

    if let path = options.healthRead {
        readHealthPicture(path)
        exit(0)
    }

    if let folder = options.healthLearn {
        learnHealthGlyphs(from: folder)
        exit(0)
    }

    if let asked = options.upgradesPlan {
        showUpgradePlan(asked)
        exit(0)
    }

    if let folder = options.upgradesReplay {
        showUpgradeReplay(folder: folder, asked: options.upgradesReplayPreset)
        exit(0)
    }

    if let file = options.ocrFile {
        guard let image = loadImage(file) else { fail("could not read \(file)") }
        let reading = readPanel(image)
        rememberReading(reading)
        if environment["TOWER_PANEL_DUMP"] != nil {
            for row in groupIntoRows(recognise(image)) { print(row.map { $0.text }.joined(separator: " ¦ ")) }
        }
        if let copy = environment["TOWER_CROP_TO"] {
            try? FileManager.default.removeItem(atPath: copy)
            try? FileManager.default.copyItem(atPath: file, toPath: copy)
            cropToPanel(copy, reading)
        }
        print(describe(reading))
        print(csvHeader)
        print(csvLine(reading, capturedAt: "-", file: file))
        print(jsonLine(reading, capturedAt: "-", file: file))
        exit(reading.complete ? 0 : 2)
    }

    if let dir = options.reread {
        let pictures = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".png") && $0 != "look.png"
            && !["peek-", "unknown-", "survey-", "debug-", "battle-ended"].contains(where: $0.hasPrefix) }.sorted()
        // A Wave Info screenshot is named by its stamp alone. The run's other pictures (its STATS
        // crops, and the perk lists, pop-ups and end screens named for what they are) were once all
        // read as Wave Info panels here, and counted as incomplete.
        let files = pictures.filter { rereadKind($0) == .panel }
        let statsFiles = pictures.filter { rereadKind($0) == .stats }
        let listFiles = pictures.filter { rereadKind($0) == .utility || rereadKind($0) == .survival }
        guard !pictures.isEmpty else { fail("no .png files in \(dir)") }
        if !listFiles.isEmpty {
            // The Utility and survival screenshots a run kept (the ones it could not read whole),
            // each by its own reader.
            let json = "\(dir)/reread-lists.jsonl"
            try? FileManager.default.removeItem(atPath: json)
            var incomplete = 0
            for file in listFiles { autoreleasepool {
                guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); return }
                var object: [String: Any] = ["file": file]
                if rereadKind(file) == .utility {
                    let read = readUtility(image)
                    object.merge(["kind": "utility", "texts": read.texts, "suspect": read.suspect, "complete": read.complete, "reader": read.voteRows.isEmpty ? "glyph" : "vote"]) { $1 }
                    if let wave = read.wave { object["wave"] = wave }
                    if !read.complete { incomplete += 1 }
                } else {
                    let read = readSurvival(image)
                    object.merge(["kind": "survival", "texts": read.texts, "suspect": read.suspect, "complete": read.complete, "reader": read.reader]) { $1 }
                    if let wave = read.wave { object["wave"] = wave }
                    if !read.complete { incomplete += 1 }
                }
                if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) { append(text, to: json) }
            } }
            print(paint("Read \(listFiles.count) Utility and survival screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(json).")
        }
        if !statsFiles.isEmpty {
            // Screenshots of the STATS tab, kept by a driven run.
            let csv = "\(dir)/reread-stats.csv"
            try? FileManager.default.removeItem(atPath: csv)
            append(statsCsvHeader, to: csv)
            var incomplete = 0
            // Each screenshot is let go before the next is loaded: a run keeps thousands.
            for file in statsFiles { autoreleasepool {
                guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); return }
                var stats = readStats(image)
                // A run kept one picture of a wave, where it had three frames, 40 ms apart, of the
                // list held still: a gap that moved is taken on a second look (`UntypedGap`), so the
                // picture is looked at again for it.
                if !stats.complete, stats.whyKind == "gap unconfirmed" { stats = readStats(image) }
                if stats.complete { lastStats = stats } else { incomplete += 1 }
                append(statsCsvLine(stats, capturedAt: (file as NSString).deletingPathExtension, file: file), to: csv)
                print(paint("W" + padLeft(stats.wave.map(String.init) ?? "?", 5), .bold) + describe(stats).dropFirst(9))
            } }
            print(paint("Read \(statsFiles.count) STATS screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(csv).")
        }
        if files.isEmpty { exit(0) }
        let csv = "\(dir)/reread.csv", json = "\(dir)/reread.jsonl"
        try? FileManager.default.removeItem(atPath: csv)
        try? FileManager.default.removeItem(atPath: json)
        append(csvHeader, to: csv)
        var incomplete = 0
        // The battle each screenshot was taken in, as the run wrote it: under --auto-restart a
        // folder holds several, and a battle does not carry on from the one before it.
        var battleOf: [String: Int] = [:]
        if let text = textOfFile("\(dir)/readings.jsonl") {
            for line in text.split(whereSeparator: \.isNewline) {
                guard let row = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                      let file = row["file"] as? String, let battle = row["battle"] as? Int else { continue }
                battleOf[(file as NSString).lastPathComponent] = battle
            }
        }
        for file in files { autoreleasepool {
            guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); return }
            if let battle = battleOf[file] { readerMemory.enter(battle: battle) }
            let reading = readPanel(image)
            rememberReading(reading)
            let capturedAt = (file as NSString).deletingPathExtension
            append(csvLine(reading, capturedAt: capturedAt, file: file), to: csv)
            append(jsonLine(reading, capturedAt: capturedAt, file: file), to: json)
            if reading.panelOpen, !reading.complete { incomplete += 1 }
            print(timePrefix(capturedAt) + describe(reading))
        } }
        print(paint("Read \(files.count) screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(csv).")
        if readerKind == "auto", matcherAvailable {
            print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote). New drawings learned: \(learnedCount) (not saved: this was a re-read).")
        }
        exit(0)
    }

    if options.whereMode {
        print("Move the mouse over a point in the game window. Ctrl-C to stop.")
        while true {
            guard let window = findWindow(owner: options.app) else {
                print("no window owned by \"\(options.app)\" is on screen")
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            let mouse = CGEvent(source: nil)?.location ?? .zero
            let fx = (mouse.x - window.bounds.minX) / window.bounds.width
            let fy = (mouse.y - window.bounds.minY) / window.bounds.height
            print(String(format: "%.3f,%.3f%@", fx, fy, (0...1).contains(fx) && (0...1).contains(fy) ? "" : "   (outside the window)"))
            Thread.sleep(forTimeInterval: 1)
        }
    }

    // --card-preset: the game's card preset switched from its main menu, with no capture.
    if let name = options.cardPresetOnce { cardPresetOnce(name) }
    if let name = options.workshopPresetOnce { workshopPresetOnce(name) }
    if let tab = options.dissonantCardsOnce { dissonantCardsOnce(tab) }
    if let name = options.cardsSetOnce { cardsSetOnce(name) }
    if let name = options.perksSetOnce { perksSetOnce(name) }
    if let wanted = options.cardsProbe { probeBattleCards(wanted) }
    if let order = options.cardSwapOnce { cardSwapOnce(order) }

    // --summary-json: a finished run's summary.json (or every run's under a folder of them), without the game.
    if let folder = options.summaryJson {
        for line in summaryJSONCommand((folder as NSString).expandingTildeInPath) { print(line) }
        exit(0)
    }

    // --catalog-json: the card presets and tournaments, from the game's latest export.
    if options.catalogJson {
        FileHandle.standardOutput.write(catalogJSON())
        exit(0)
    }

    // --history-json: every run there is, as the agent reads them for the phone.
    if options.historyJson {
        let root = options.historyDir ?? "\(packageFolder?.path ?? ".")/out"
        FileHandle.standardOutput.write(MainActor.assumeIsolated { historyJSON(under: root) })
        exit(0)
    }

    // --browse and --replay: finished runs read back for the Mac agent's viewers (or, a replay in
    // a terminal, printed as its log). Nothing is captured and nothing is written.
    if options.browse {
        // The runs there are, with no capture: the newest (or the one named) is read whole,
        // and the keys go to the others.
        let outFolder = "\(packageFolder?.path ?? ".")/out"
        let opened = MainActor.assumeIsolated { openForBrowsing(options.browseDir, outFolder: outFolder) }
        guard let run = opened else { fail("There is no recorded run to show yet") }
        // The runs are shown by whoever the agent tells of them (the Mac app, a phone at the
        // graphs): with no agent to tell there is nobody to show them to.
        guard options.remote != nil else {
            fail("--browse shows the runs beside \(run.id) to the Mac agent, and no agent is listening (\(defaultRemoteSocket)): open the Mac app, or start the agent (pnpm agent)")
        }
        outputView = .dashboard
        let browse: @Sendable () -> Void = {
            while !stopRequested { Thread.sleep(forTimeInterval: 0.1) }
            beginClosing()
            print(paint("Stopped.", .bold, .green) + " Browsed the runs beside \(run.id); nothing was captured or written there.")
        }
        runWithLink(browse)
    }

    if let folder = options.replay {
        let run = replaySteps(folder)
        MainActor.assumeIsolated {
            dashboardModel.folder = folder
            dashboardModel.replaying = true
            dashboardModel.logLimit = 100_000
            // The run's own log, when it kept one, so its votes and training can be read back.
            if let log = textOfFile("\(folder)/capture.log") {
                for line in log.split(whereSeparator: \.isNewline) { dashboardModel.log(String(line)) }
            }
            if let first = run.first { dashboardModel.startedAt = first.wave.at }
            openRunLibrary(beside: folder, live: false)
        }
        // With no agent to tell it to (or --plain), the run is printed as its log would have been.
        if options.plain || options.remote == nil {
            for step in run { emit(wave: step.wave, stats: step.stats, capturedAt: stamp(step.wave.at), stale: nil, learned: 0, waiting: 0) }
            exit(0)
        }
        outputView = .dashboard
        let replay: @Sendable () -> Void = {
            print("Replaying \(folder)")
            print(paint("✓", .green) + " \(run.count) waves loaded")
            Thread.sleep(forTimeInterval: 0.8)
            // A hundred and fifty steps, fifteen a second, so a run of any length plays through in
            // about ten seconds. (A large dashboard takes a few hundredths of a second to draw:
            // more steps than that and the drawing falls behind.) It stops the way a capture does:
            // the flag is seen, the closing line is said, and the screen is left.
            var shown = 0
            let stride = max(1, run.count / 150)
            while shown < run.count, !stopRequested {
                if replayPaused.load(ordering: .relaxed), !replayToEnd.load(ordering: .relaxed) {
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
                let batch = Array(run[shown..<min(run.count, shown + (replayToEnd.load(ordering: .relaxed) ? run.count : stride))])
                onMain {
                    for step in batch {
                        dashboardModel.replay(step)
                    }
                }
                shown += batch.count
                Thread.sleep(forTimeInterval: 0.066)
            }
            while !stopRequested { Thread.sleep(forTimeInterval: 0.1) }
            beginClosing()
            print(paint("Stopped.", .bold, .green) + " Replayed \(shown) of \(run.count) waves from \(folder).")
        }
        runWithLink(replay)
    }

    watchForInterrupt()

    // Beside the package, where .gitignore keeps a player's screenshots out of the repository.
    // (A Workshop survey's folder says so: it holds no battle.)
    outDir = options.outDir ?? "\(packageFolder?.path ?? ".")/out/\(options.workshopSurvey ? "workshop-" : "")\(stamp())"
    learningPersists = true
    capturing = true
    // A folder this start makes and writes nothing into (a probe, a start that finds no window, a
    // run stopped before its first reading) is taken away again as the program ends: 55 of the 142
    // folders of 2026-12-08 to -14 held a table's header and nothing else.
    runFolderMadeHere = !FileManager.default.fileExists(atPath: outDir)
    do { try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) } catch { fail("The run's folder could not be made on the Mac: \(error.localizedDescription)") }
    if runFolderMadeHere { atexit { removeRunFolderIfEmpty(outDir) } }
    if !options.workshopSurvey, !FileManager.default.fileExists(atPath: csvPath) { append(csvHeader, to: csvPath) }
    // `./capture` started the tool again: what the first start's options asked for once is not
    // done a second time (Options.swift).
    if let again = environment["TOWER_CAPTURE_RELAUNCH"].flatMap({ Int($0) }), again > 0 {
        let asked = options
        let done = doneBefore(outDir)
        options = optionsOnRelaunch(asked, done: done)
        // (Whether the battle found is the one it was set for, its first title says: `settleEndWave`.)
        driver.endWaveBefore = done?.endWave
        if asked.tournament, !options.tournament {
            print(warning("The capture was started again: no tournament is entered and no ticket is bought a second time. The battle the game is in is recorded."))
        }
        if asked.startWhen == "now" {
            print(warning("The capture was started again: the current battle is not ended, which was asked of the first start alone."))
        }
    }
    // What the agent set in the game for this start, a moment before it (WorkshopPresets.swift).
    takePresetsSetBefore(environment["TOWER_PRESETS_SET"])
    // --hours is of the run, not of this start of it: counted from the first folder of those this one carries on.
    // (From each start until 2026-12-27: --hours 6 with an outage at the fifth hour ended at the eleventh.)
    deadline = options.hours.map { (environment["TOWER_CAPTURE_RELAUNCH"] != nil ? runBegan(outDir) : Date()).addingTimeInterval($0 * 3600) }

    if options.captureCheck {
        checkCapture()
        exit(0)
    }

    if options.lookTo != nil || options.tapAt != nil {
        probeLook()
        exit(0)
    }

    if options.statsProbe {
        probeForStats()
        exit(0)
    }

    if options.battleWatch {
        watchBattle()
        exit(0)
    }

    if options.statsSurvey {
        surveyStats()
        exit(0)
    }

    if options.clickProbe {
        probeClicks()
        exit(0)
    }

    if options.scrollProbe {
        probeScrolling()
        exit(0)
    }

    if options.upgradesProbe {
        probeUpgrades()
        exit(0)
    }

    if options.infoSurvey {
        surveyInfo()
        exit(0)
    }

    if options.workshopSurvey {
        surveyWorkshop()
        exit(0)
    }

    if options.perksProbe {
        probePerks()
        exit(0)
    }

    // From here this process watches the game, maybe for hours: its recogniser's model is kept
    // apart from any other process's (see `liveProcessName`).
    takeLiveProcessName()
    writeRunFile()

    // --remote tells the run to the Mac agent: the model is kept, and the link sends from it. In
    // a terminal the run is the log, a coloured line a wave.
    let useRemote = options.remote != nil && !options.once
    remoteFacts.withLock {
        $0.autoRestart = options.autoRestart
        $0.driving = options.stats
        $0.gems = options.gems
        $0.demon = options.demonOnSecondWind
        $0.buying = options.upgrades != nil
    }
    if useRemote {
        outputView = .dashboard
        openLog(in: outDir)
        MainActor.assumeIsolated {
            dashboardModel.folder = outDir
            dashboardModel.modeNote = modeNote
            dashboardModel.gameSpeed = options.stats ? options.gameSpeed : nil
            // The runs beside this one, for the strip at the top and for looking at them again.
            openRunLibrary(beside: outDir, live: true)
        }
        runWithLink(runAll)
    }
    openLog(in: outDir)
    runAll()
    exit(0)
}

/// What a kept picture is, by its name, for `--reread`.
enum RereadKind: Equatable {
    /// A Wave Info screenshot: "2026-12-06T15-46-05-666.png", its stamp and nothing else.
    case panel
    /// The STATS tab at Total Enemies, at Utility, and at the survival sections.
    case stats, utility, survival
    /// Anything else a run keeps (perk lists, pop-ups, ROUND STATS, peeks): each has its own
    /// one-picture reader (--perks-read, --round-stats-read, --health-read, --cash-read, ...).
    case other
}

func rereadKind(_ file: String) -> RereadKind {
    let name = (file as NSString).deletingPathExtension
    if name.hasSuffix("-stats") { return .stats }
    if name.hasSuffix("-utility") { return .utility }
    if name.hasSuffix("-survival") { return .survival }
    return firstMatch(#"^\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}(-\d{1,3})?$"#, in: name) != nil ? .panel : .other
}
