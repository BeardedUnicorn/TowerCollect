// The modes, the capture loops, and the program's entry.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import IOKit.ps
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
/// Whether the capture is paused: no looking, no clicking, until it is asked again.
var pauseRequested: Bool { pauseFlag.load(ordering: .relaxed) }
@discardableResult func togglePause() -> Bool { pauseFlag.logicalXor(true, ordering: .relaxed).newValue }

/// Waits while the capture is paused, so the player can use the game. The game is left as it
/// is: on resuming, the loop finds the modal again as it would after anything else.
func waitWhilePaused() {
    guard pauseRequested, !stopRequested else { return }
    print(timePrefix(stamp()) + warning("paused: the script is not looking or clicking. Press p to carry on."))
    while pauseRequested, !stopRequested {
        pollStop()
        Thread.sleep(forTimeInterval: 0.1)
    }
    driver.pauseEnded()
    if !stopRequested { print(timePrefix(stamp()) + "carrying on") }
}

/// A replay's controls: paused, and asked to jump to its end.
let replayPaused = Atomic<Bool>(false)
let replayToEnd = Atomic<Bool>(false)

/// Said when the dashboard's program has not been built.
let noDashboardProgram = "the dashboard's program (towercollect-dash) was not found: ./capture builds it, and needs Go for that (brew install go)"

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

/// Whether the Mac is running from its battery.
func onBattery() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
    return (source as String) == "Battery Power"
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
/// the files later has the options, the speed, the window's size and the tool's commit there.
/// `schema` goes up when a field of readings.jsonl or events.jsonl changes its meaning.
/// 3: `wavesSkippedBefore` no longer holds the wave numbers that went by while the tool was away
/// from the title (`wavesUnseenBefore`); readings.jsonl may hold `lateStats` lines; the CSVs end
/// in a `battle` column and every event says its battle.
func writeRunFile() {
    let path = "\(outDir)/run.json"
    guard !FileManager.default.fileExists(atPath: path) else { return }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    iso.timeZone = .current
    var object: [String: Any] = [
        "schema": 3,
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
    if options.stats { object["gameSpeed"] = options.gameSpeed }
    if let commit = toolCommit() { object["commit"] = commit }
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

/// The commit the tool's sources are at, when they are a git checkout and git is there.
func toolCommit() -> String? {
    guard let folder = packageFolder?.path, FileManager.default.fileExists(atPath: "\(folder)/.git") else { return nil }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["-C", folder, "describe", "--always", "--dirty"]
    let out = Pipe()
    git.standardOutput = out
    git.standardError = FileHandle.nullDevice
    guard (try? git.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    git.waitUntilExit()
    guard git.terminationStatus == 0 else { return nil }
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
}

private let stampFormatter: DateFormatter = {
    let formatter = DateFormatter()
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

var modeNote: String {
    (options.everyWave ? "one reading per wave, looking every \(options.interval)s" : "capturing every \(Int(options.interval))s")
    + ", read by the " + ["vote": "text recogniser (five-way vote)", "match": "glyph matcher",
                          "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!
}

/// Says what this run is.
func announce() {
    print(paint("TowerCollect", .bold, .cyan))
    print("  " + paint("writing to", .dim) + " " + paint(outDir, .bold))
    print("  " + paint("mode", .dim) + "       " + (options.everyWave
        ? "one reading per wave, looking every \(options.interval)s"
        : "capturing every \(Int(options.interval))s"))
    print("  " + paint("reader", .dim) + "     " + ["vote": "text recogniser, five-way vote", "match": "glyph matcher",
                                                       "auto": "glyph matcher, with the vote for anything it cannot read"][readerKind]!
        + (readerKind == "auto" && learningEnabled ? paint(" (and it learns from the vote)", .dim) : ""))
    if options.cropKept {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, cut down to the panel (about 0.7 MB each)")
    } else if options.keepAll {
        print("  " + paint("keeping", .dim) + "    every reading's screenshot, whole (about 1.3 MB each)")
    }
    if options.reopen != nil { print("  " + warning("--reopen is on: this will click in the game window before every capture.")) }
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
        if recogniser.failure == nil { print("  " + paint("✓", .green) + " text recogniser loaded") }
    }
    var state = warning("no window owned by \"\(options.app)\" is on screen yet. Waiting for it.")
    if let window = findWindow(owner: options.app) {
        if options.reopen == nil, let image = picture(of: window) {
            let reading = readPanel(image)
            readerCounts = (0, 0)
            if reading.panelOpen {
                state = "the Wave Info panel is showing: " + paint("Tier \(reading.tier!), wave \(reading.panelWave!)", .bold)
            } else {
                state = options.stats ? "the game window is found; the set-up will open the Wave Info panel"
                    : warning("the game window is found, but the Wave Info panel is not showing. Open it in the game.")
            }
        } else if options.reopen != nil {
            state = "the game window is found"
        } else {
            state = paint("✗ the game window is found but could not be captured. Check Screen Recording permission.", .bold, .red)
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
func noWindowText() -> String { warning("no window owned by \"\(options.app)\" is on screen") }
let captureFailedText = paint("✗ capture failed. Check Screen Recording permission for the app running this script.", .bold, .red)

func runStats() -> Never {
    guard AXIsProcessTrusted() else {
        fail("--stats clicks in the game, which needs Accessibility permission for the app this runs from (System Settings > Privacy & Security > Accessibility).")
    }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil {
        fail("--stats cannot click in the background on this system (a function it relies on is missing). Run it with --foreground-clicks instead.")
    }
    if clickMode == .background {
        print("  " + paint("clicks", .dim) + "     in the background: the mouse is left alone and the game can sit behind other windows (not minimised)")
        print("  " + paint("to stop", .dim) + "    Ctrl-C here, or hold Escape for a second in any app")
    } else {
        print("  " + paint("clicks", .dim) + "     with the real mouse: keep the game window in front and uncovered")
        print("  " + paint("to stop", .dim) + "    hold Escape for a second in any app")
        print("             Moving the mouse makes the script hold off until it has been still for three seconds.")
    }
    print("")
    // `./capture` started the tool again, after it crashed or its text recognition stopped
    // working (`RecogniserOutage`): the run's history says so.
    if let again = environment["TOWER_CAPTURE_RELAUNCH"].flatMap({ Int($0) }), again > 0 {
        let reason = environment["TOWER_CAPTURE_RELAUNCH_REASON"] ?? "crash"
        let what = reason == "recognition" ? "its text recognition stopped working and it was started again" : "the tool crashed and was started again"
        print(timePrefix(stamp()) + warning("\(what) (\(again) so far). It carries on from the screen the game is on."))
        recordEvent("relaunched", ["count": again, "reason": reason])
    }
    if let asked = options.upgrades { driver.upgrades = startUpgrades(asked) }
    if !options.noSetup { setUpForStats() }
    // The account the battle is played with: the game's export, copied as it stands.
    keepExport(.start)
    // From here this thread only drives. It stays on STATS and screenshots it on every look;
    // when the title shows a new wave it visits WAVE INFO for one screenshot and comes back.
    // Reading is the lanes' work (Pipeline.swift).
    var lost = 0
    var ended = false
    driver.extraLooks = 0
    driver.lastSweepWave = nil
    driver.lastSweepTrip = nil
    driver.waveSeenAt = Date()
    var outageSaid = false
    var sleepWatch = SleepWatch()
    if onBattery() {
        say(warning("the Mac is on battery: it sleeps when the battery runs low, and the game stands still until it wakes. Plug it in for a long run."))
    }
    if options.autoRestart { print("  " + paint("restart", .dim) + "    when a battle ends, RETRY is clicked and the new battle is set up and recorded") }
    if !options.noHealthLooks { print("  " + paint("health", .dim) + "     the modal is closed for a moment as each wave begins, to read the tower's health bar behind it (--no-health-looks: not)") }
    if options.gems { print("  " + paint("gems", .dim) + "       the modal is closed for a moment when an ad gem or a floating gem is due, to take it") }
    print("  " + paint("counts", .dim) + "     Second Wind and Demon Mode are read with Utility each wave, and each time either fires is recorded with its wave"
        + (options.demonOnSecondWind ? "; when Second Wind fires the modal is closed, the tower's health read on every frame, and Demon Mode tapped once it is under half" : ""))
    print("  " + paint("perks", .dim) + "      the bar above the modal is read each wave: a perk taken is recorded with its wave"
        + (options.perkList ? "; the game's list of perks is opened and read after each" : " (--perk-list also reads which)")
        + ". In a tournament the bar is the heat's: each step is recorded" + (options.perkList ? ", and the heat modal read" : ""))
    if driver.upgrades != nil { print("  " + paint("upgrades", .dim) + "   when the game's export is written (every five minutes), the game is paused and the preset's upgrades bought at x1") }
    func newWave(_ key: String, away: Double, finish: Bool = true) {
        if finish { pipeline.finishTrip(currentTrip, seconds: driver.tripSeconds()) }
        let before = driver.wave
        driver.startNextTrip(key, away: away)
        // A lower wave than the last is a new battle.
        if let before = before, let wave = driver.wave, wave < before {
            driver.gems.newBattle()
            // Seen from near its start, a battle is bought for from the workshop's levels. Met
            // further in (or a title misread lower), it waits for an export of its own: bought by
            // the workshop's levels it would be bought again for levels it has.
            if wave <= 10 { driver.upgrades?.newBattle() } else { driver.upgrades?.metPartWay() }
            driver.perks.newBattle()
            driver.tournament.newBattle()
            driver.demon.newBattle()
        }
    }
    /// Neither the modal nor the battle screen as it should be: the way back is looked for, and a
    /// battle that has ended is restarted or ends the run. True when the run ends.
    func lostTheScreen() -> Bool {
        if lost == 5 {
            sayStanding(warning(homeMode ? "the battle screen is not showing. Waiting for it." : "the modal is not showing. Waiting for it, and clicking only when the modal or its tile is found."))
        }
        guard let why = findTheWayBack() else { return false }
        if options.autoRestart, driver.screenSeen == .battleEnded, driver.tournament.isTournament {
            // Another tournament battle takes a ticket: that is the player's to spend.
            print(timePrefix(stamp()) + paint("The tournament battle has ended: \(why). Another takes a ticket, so RETRY is not clicked. Stopping.", .bold, .yellow))
            return true
        } else if options.autoRestart, driver.screenSeen == .battleEnded {
            print(timePrefix(stamp()) + paint("The battle has ended: \(why).", .bold, .yellow))
            if restartBattle() {
                lost = 0
                return false
            }
            print(timePrefix(stamp()) + paint("The GAME STATS box did not go when RETRY was clicked. Stopping.", .bold, .yellow))
            return true
        }
        print(timePrefix(stamp()) + paint("The battle has ended: \(why). Stopping. (The screen is kept as battle-ended.png.)", .bold, .yellow))
        return true
    }
    while !stopRequested, deadline.map({ Date() < $0 }) ?? true {
        let playerPaused = pauseRequested
        waitWhilePaused()
        // A Mac that slept since the last look: the game is where it was left, paused or not.
        // (After a pause of the player's own the game is theirs: the clocks are only read.)
        if let asleep = sleepWatch.slept(), !playerPaused, !stopRequested, recogniser.failure == nil, findWindow(owner: options.app) != nil {
            autoreleasepool { afterWake(slept: asleep) }
        }
        let started = Date()
        tellDashboardWhatIsNext(now: started)
        keepExportIfRewritten()
        // Sweeps whose frames have been read since the last look (StatsSections.swift).
        if options.stats { takeFinishedSweeps() }
        // Second Wind and Demon Mode, as the STATS lane and the sweeps have read them.
        if options.stats { takeCounts() }
        reportCamera()
        let failingSince = recogniser.failingSince
        if RecogniserOutage.restartDue(failingSince: failingSince, now: started, underScript: RecogniserOutage.underScript, stuck: recognitionGate.stuck) {
            restartForRecognition()
        } else if let since = failingSince, started.timeIntervalSince(since) >= RecogniserOutage.patience, !outageSaid {
            outageSaid = true
            print(timePrefix(stamp()) + warning("text recognition has failed for a minute and does not come back in the same process. "
                + "STATS is read by glyph meanwhile; gems, upgrades, sweeps and the end of a battle wait for it. Stop and start the run again (./capture does that by itself)."))
        }
        // One look, and whatever it leads to. This thread runs for the whole capture, so what
        // the system autoreleases along the way is let go at the end of each look.
        autoreleasepool {
        if findWindow(owner: options.app) == nil {
            sayStanding(noWindowText())
        } else if homeMode {
            // At home on the battle screen until the wave turns (Home.swift).
            standingProblem = nil
            switch watchHome(for: 1.0) {
            case .turned:
                lost = 0
                waveCycle { key, away in newWave(key, away: away, finish: false) }
            case .turn:
                lost = 0
                homeDuties()
            case .lost:
                lost += 1
                if lostTheScreen() { ended = true }
            }
        } else if options.demonOnSecondWind, driver.demon.watchDue(at: started) {
            // Second Wind has fired: the modal stays closed and the health bar is watched until
            // Demon Mode is tapped, a turn at a time (DemonMode.swift).
            standingProblem = nil
            watchForDemonMode()
        } else if healthTraceDue() {
            // A window of the health trace: the bar read on every frame (HealthTrace.swift).
            standingProblem = nil
            traceHealth()
        } else if let shot = takeShot() {
            standingProblem = nil
            switch showing(shot.image) {
            case .stats(let key):
                lost = 0
                nothingKnownSince = nil
                sawScreen(.battle(modal: .stats, popUp: nil))
                // How long the title went unseen before this look (a visit, a sweep, a gem).
                let away = started.timeIntervalSince(driver.titleSeenAt)
                driver.titleSeenAt = started
                if key != lastPanelKey {
                    // A new wave. This screenshot is its first count; its table is on WAVE INFO.
                    newWave(key, away: away)
                    sendStats(shot)
                    // The cash and coins stand above the modal: read on every look (Cash.swift).
                    hudReader.read(shot.image, hudPlace(at: shot.name))
                    // The bar above the modal says the wave the next perk comes at: one small read a wave.
                    watchPerkBar(in: shot.image)
                    visitWaveInfo()
                    // The wave's first count and its table are in hand: the health bar, behind the modal.
                    glimpseHealth()
                } else {
                    sendStats(shot)
                    hudReader.read(shot.image, hudPlace(at: shot.name))
                    // A new number on the bar is believed once it has been read twice.
                    if driver.perks.bar.wantsAnotherRead || driver.tournament.heat.wantsAnotherRead { watchPerkBar(in: shot.image) }
                    if statsLost.load(ordering: .relaxed) {
                        // The reader found the list scrolled away from Total Enemies: find it again.
                        // (Not on every look when the search has just failed: see `switchTo`.)
                        if statsSearchFailedAt.map({ Date().timeIntervalSince($0) >= 30 }) ?? true {
                            if showStats() != nil {
                                statsLost.store(false, ordering: .relaxed)
                                statsSearchFailedAt = nil
                            } else {
                                statsSearchFailedAt = Date()
                            }
                        }
                    } else if driver.extraLooks < 2, pipeline.wantsAnotherFrame(of: currentTrip) {
                        // The reader could not read this wave's WAVE INFO screenshot completely.
                        driver.extraLooks += 1
                        visitWaveInfo()
                    } else if StallWatch.due(since: driver.waveSeenAt, now: Date(), speed: options.gameSpeed, checks: driver.stallChecks) {
                        // One wave for too long: the battle may be over behind the modal.
                        lookBehindModal(under: shot.image)
                    } else if utilityReturnLost() {
                        // The last visit to Utility left the list off Total Enemies: it has been found
                        // again. (A return that came to rest a row or more off is dragged back in it,
                        // before the nudge below, and the next visit's drag back learns by how much.)
                    } else if statsNudged() {
                        // The list had come to rest a row or so off Total Enemies: it has been dragged back.
                    } else if utilityVisitDue() {
                        // The wave's table is in hand and the wave is young: the list is dragged to
                        // the Utility section for one screenshot, and back (Utility.swift).
                        visitUtility()
                    } else if failingSince != nil {
                        // Gems, upgrades and sweeps are found and read by the recogniser: they wait for it.
                    } else if options.gems, driver.gems.peekDue(at: Date(), wave: driver.wave) {
                        // A gem is due by the timer, or the health look saw one. The wave's table and
                        // a count are in hand: the modal can be left for a moment.
                        peekForGems()
                    } else if perkChoiceDue() {
                        // The bar says New Perk (Auto Pick Perks is off): the game is paused and the
                        // choice opened for the player, who cannot get at it past the modal.
                        offerPerkChoice()
                    } else if perkListDue() || heatReadDue() {
                        // A perk was taken since the list was last read (--perk-list); in a
                        // tournament, the heat has stepped up since it was last read.
                        readPerksDuringRun()
                    } else if let state = driver.upgrades, upgradesDue(state) {
                        // The export has just been written with this battle's levels, and its cash buys something.
                        // A sweep of STATS due within a fifth of its waves is made under the same pause.
                        buyDuringRun(state, why: "export", thenSweep: sweepIsDue(ahead: max(1, options.statsSweep / 5)))
                    } else if let state = driver.upgrades, upgradesDueByCash(state) {
                        // The cash the top left shows buys some level of the preset (Cash.swift),
                        // and --upgrade-every waves or more have been shown since the last visit.
                        buyDuringRun(state, why: "cash", thenSweep: sweepIsDue(ahead: max(1, options.statsSweep / 5)))
                    } else if let state = driver.upgrades, liveCash(within: 10) == nil, upgradesDueByWaves(state) {
                        // The preset asks for a visit every so many waves (`everyWaves`) and the cash
                        // has not been read lately: it is looked at first, with the modal closed, and
                        // the game paused only when it buys something.
                        buyDuringRun(state, why: "waves", ifAffordable: true, thenSweep: sweepIsDue(ahead: max(1, options.statsSweep / 5)))
                    } else if sweepIsDue() {
                        sweepDuringRun()
                    }
                }
            case .waveInfo(let key):
                // Not where the driver stays (a run started with --no-setup, or just found again):
                // take what it shows if it is new, and go to STATS.
                lost = 0
                nothingKnownSince = nil
                sawScreen(.battle(modal: .waveInfo, popUp: nil))
                let away = started.timeIntervalSince(driver.titleSeenAt)
                driver.titleSeenAt = started
                if key != lastPanelKey { newWave(key, away: away) }
                if driver.wantsTable(showing: key) {
                    pipeline.read(WaveJob(path: shot.path, capturedAt: shot.capturedAt, trip: currentTrip, image: shot.image, title: key, skippedBefore: driver.tripSkippedBefore, unseenBefore: driver.tripUnseenBefore, battle: driver.battles, context: driver.rowContext))
                    driver.tableTaken = true
                }
                if let (back, backKey) = switchTo(stats: true), backKey == lastPanelKey { sendStats(back) }
            case .neither:
                // The modal was closed, or something is in front of it.
                lost += 1
                if lostTheScreen() { ended = true }
            }
        } else {
            sayStanding(captureFailedText)
        }
        }
        if ended { break }
        while !stopRequested, Date().timeIntervalSince(started) < options.interval { pause(0.1) }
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
    // As in the --stats loop: what one look autoreleases is let go when the look is over.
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
    next.sweepWave = options.statsSweep > 0 ? driver.lastSweepWave.map { $0 + options.statsSweep } : nil
    // An ad gem the health look saw is taken on the loop's next look.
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
        if let free = next.freeGB, free < lowDiskGigabytes, (before ?? .infinity) >= lowDiskGigabytes {
            print(timePrefix(stamp()) + warning("the disk has \(String(format: "%.1f", free)) GB free. Screenshots that are kept (--save-all, --keep-all) take about 0.7 MB a wave; when the disk is full, readings are lost."))
        }
    }
    guard next != nextTold else { return }
    nextTold = next
    guard outputView == .dashboard else { return }
    onMain { dashboardModel.next = next }
}

/// The disk's free room under which a capture says so.
let lowDiskGigabytes = 2.0

/// What became of the run's waves, in a line or two: how many were written, how many wave
/// numbers the game never showed (its Wave Skip card), how many it showed that have no row, and
/// how long the tool held the game paused.
func waveAccount(rows: Int, shown: Int, notShown: Int, unseen: Int = 0, held: Double, ran: Double, stats: Bool) -> [String] {
    guard stats, shown > 0 || rows > 0 else { return [] }
    var lines: [String] = []
    var text = "\(rows) wave\(rows == 1 ? "" : "s") written."
    if notShown > 0 { text += " \(notShown) wave number\(notShown == 1 ? "" : "s") the game never showed (the Wave Skip card)." }
    if unseen > 0 { text += " \(unseen) more went by while the tool was away from the title (skipped, or played unseen)." }
    let lost = max(0, shown - rows)
    if lost > 0 { text += " " + warning("\(lost) wave\(lost == 1 ? "" : "s") the game showed \(lost == 1 ? "has" : "have") no row.") }
    lines.append(text)
    if held >= 1, ran > 0 {
        lines.append("The game stood paused for the tool \(ageText(held)) of \(ageText(ran)) (\(String(format: "%.0f", 100 * held / ran))%): sweeps of STATS and visits to the upgrade panel.")
    }
    return lines
}

/// Where the readings went and how they were read: the last thing a capture says.
func sayClosingSummary() {
    if options.stats { writeTowerStats(why: "stop") }
    print(paint("Stopped.", .bold, .green) + " Readings are in \(csvPath)" + (options.stats ? ", enemy totals in \(statsCsvPath)." : "."))
    for line in waveAccount(rows: rowsWritten, shown: driver.tripsBegun, notShown: driver.wavesNotShown, unseen: driver.wavesUnseen, held: driver.heldInAll,
                            ran: Date().timeIntervalSince(runBegan), stats: options.stats) { print(line) }
    for line in utilityAccount(ran: Date().timeIntervalSince(launched)) { print(line) }
    if let line = survivalAccount() { print(line) }
    if driver.healthTrace.active != nil { endHealthTrace(why: "stop") }
    if let line = healthTraceAccount() { print(line) }
    if options.stats, healthLooks.read + healthLooks.unread > 0 {
        print("Tower health: read on \(healthLooks.read) looks with the modal closed" + (healthLooks.unread > 0 ? ", unread on \(healthLooks.unread)" : "")
            + ". In \(healthCsvPath)."
            + (healthLookWatch.made > 0 ? String(format: " Looks made for it as waves began: \(healthLookWatch.made), %.2fs each off STATS\(healthLookWatch.off ? ", then ended (see the log)" : "").", healthLookWatch.seconds / Double(healthLookWatch.made)) : ""))
    }
    if let line = namesTally.withLock({ $0.line }) { print(line) }
    if let line = countRisesLine() { print(line) }
    // Every run keeps its timings; the summary prints them when asked (TOWER_TIMING).
    if !outDir.isEmpty, !timings.all.isEmpty, !timings.write(to: timingsPath) { print(warning("the timings could not be written to \(timingsPath).")) }
    if timings.shown { for line in timings.lines { print(line) } }
    if readerKind == "auto", matcherAvailable {
        print("Read by the matcher: \(readerCounts.match). Passed to the vote: \(readerCounts.vote)."
            + (learnedCount > 0 ? " New drawings learned: \(learnedCount), saved in \(learnedPath)." : ""))
        if let waiting = waitingSummary {
            print("Drawings still waiting for a second sighting (kept for the next run): \(waiting).")
        }
    }
}

/// The whole run, start to finish. Under the dashboard this is what the capture thread does.
func runAll() {
    // This thread works the game: its reads go to the recogniser before the lanes' (`RecognitionGate`).
    RecognitionPriority.mark(.driver)
    // First, before anything slow: a --stats run pauses the game the moment it can.
    if options.stats, !options.noSetup {
        pauseAtOnce(app: options.app, folder: outDir, foreground: options.foregroundClicks)
        // Asked to stop while it was still waiting for a battle.
        if stopRequested { stopNow() }
    }
    announce()
    getReady()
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

/// The program, start to finish: the option decides the mode.
func runMain() -> Never {
    launched = Date()
    // However the program ends, the learned drawings and kept pictures still being written are
    // written first (a probe ends with exit(0) straight after keeping its pictures).
    atexit {
        finishSavingLearned()
        pictureWriter.drain()
    }
    options = parseOptions()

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
        let files = pictures.filter { !$0.hasSuffix("-stats.png") && !$0.hasSuffix("-utility.png") }
        let statsFiles = pictures.filter { $0.hasSuffix("-stats.png") }
        guard !pictures.isEmpty else { fail("no .png files in \(dir)") }
        if !statsFiles.isEmpty {
            // Screenshots of the STATS tab, kept by --stats.
            let csv = "\(dir)/reread-stats.csv"
            try? FileManager.default.removeItem(atPath: csv)
            append(statsCsvHeader, to: csv)
            var incomplete = 0
            // Each screenshot is let go before the next is loaded: a run keeps thousands.
            for file in statsFiles { autoreleasepool {
                guard let image = loadImage("\(dir)/\(file)") else { print(warning("\(file)  could not be read")); return }
                let stats = readStats(image)
                if stats.complete { lastStats = stats } else { incomplete += 1 }
                append(statsCsvLine(stats, capturedAt: (file as NSString).deletingPathExtension, file: file), to: csv)
                print(paint("W" + padLeft(stats.wave.map(String.init) ?? "?", 5), .bold) + describe(stats).dropFirst(9))
            } }
            print(paint("Read \(statsFiles.count) STATS screenshots, \(incomplete) incomplete.", .bold, incomplete == 0 ? .green : .yellow) + " Wrote \(csv).")
            if files.isEmpty { exit(0) }
        }
        let csv = "\(dir)/reread.csv", json = "\(dir)/reread.jsonl"
        try? FileManager.default.removeItem(atPath: csv)
        try? FileManager.default.removeItem(atPath: json)
        append(csvHeader, to: csv)
        var incomplete = 0
        // The battle each screenshot was taken in, as the run wrote it: under --auto-restart a
        // folder holds several, and a battle does not carry on from the one before it.
        var battleOf: [String: Int] = [:]
        if let text = try? String(contentsOfFile: "\(dir)/readings.jsonl", encoding: .utf8) {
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

    // --replay: a finished run's readings, shown in the dashboard (or, with --render, drawn once as
    // text). Nothing is captured and nothing is written.
    if let folder = options.replay {
        let run = replaySteps(folder)
        MainActor.assumeIsolated {
            dashboardModel.folder = folder
            dashboardModel.replaying = true
            dashboardModel.logLimit = 100_000
            // The run's own log, when it kept one, so its votes and training can be read back.
            if let log = try? String(contentsOfFile: "\(folder)/capture.log", encoding: .utf8) {
                for line in log.split(whereSeparator: \.isNewline) { dashboardModel.log(String(line)) }
            }
            if let first = run.first { dashboardModel.startedAt = first.wave.at }
        }
        if let size = options.render {
            MainActor.assumeIsolated {
                for step in run {
                    dashboardModel.replay(step)
                }
                guard let binary = dashboardBinary() else { fail(noDashboardProgram) }
                exit(renderWithDashboardProgram(binary, width: size.width, height: size.height) ? 0 : 1)
            }
        }
        if options.plain {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
            for step in run { emit(wave: step.wave, stats: step.stats, capturedAt: formatter.string(from: step.wave.at), stale: nil, learned: 0, waiting: 0) }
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
        guard let binary = dashboardBinary() else { fail(noDashboardProgram) }
        // A replay only reads the run's folder: the dashboard's own complaints go elsewhere.
        runUnderDashboardProgram(binary, errorLog: NSTemporaryDirectory() + "towercollect-dash.log", replay)
    }

    watchForInterrupt()

    // Beside the package, where .gitignore keeps a player's screenshots out of the repository.
    outDir = options.outDir ?? "\(packageFolder?.path ?? ".")/out/\(stamp())"
    learningPersists = true
    capturing = true
    do { try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) } catch { fail("cannot create \(outDir): \(error)") }
    if !FileManager.default.fileExists(atPath: csvPath) { append(csvHeader, to: csvPath) }
    deadline = options.hours.map { Date().addingTimeInterval($0 * 3600) }

    if options.captureCheck {
        checkCapture()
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

    if options.perksProbe {
        probePerks()
        exit(0)
    }

    // From here this process watches the game, maybe for hours: its recogniser's model is kept
    // apart from any other process's (see `liveProcessName`).
    takeLiveProcessName()
    writeRunFile()

    // The dashboard is the view in a terminal; --plain, a pipe or a dumb terminal get the log.
    let useDashboard = !options.plain && !options.once && isatty(STDOUT_FILENO) != 0 && isatty(STDIN_FILENO) != 0
        && environment["TERM"] != "dumb"
    if useDashboard {
        outputView = .dashboard
        openLog(in: outDir)
        MainActor.assumeIsolated {
            dashboardModel.folder = outDir
            dashboardModel.modeNote = modeNote
            dashboardModel.gameSpeed = options.stats ? options.gameSpeed : nil
        }
        if let binary = dashboardBinary() {
            runUnderDashboardProgram(binary, errorLog: "\(outDir)/capture.log", runAll)
        }
        outputView = .plain
        print("! " + noDashboardProgram + ": the run is shown as the plain log")
    }
    openLog(in: outDir)
    runAll()
    exit(0)
}
