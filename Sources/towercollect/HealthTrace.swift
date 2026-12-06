// The tower's health bar read on every frame for a few waves (--health-trace), an experiment.
//
// One look a wave says where the health stood as the wave began; it cannot show what happens in
// between: regeneration through the cooldown between waves, a Vampire's drain (2% of max health a
// second, the wiki says), a Ray's shot every thirty seconds, a recovery package's heal, what a rise
// in max health does to the current. TheTowerSDK's survival model assumes each of those. So for a
// window of K waves every M (`--health-trace K,M`) the modal is kept closed and the bar read on
// every frame the stream hands over, as the Demon Mode watch reads it, and every change goes to
// health-trace.csv with the wave the perk bar says it is. STATS, WAVE INFO, Utility, the sweeps,
// gems and perks wait meanwhile, so those waves have no rows; on the way back they are counted as
// unseen. Off unless asked for.

import CoreGraphics
import Foundation

/// When the windows begin and end, and what they have written.
struct HealthTraceWatch: Sendable {
    /// The window under way: the wave it began at (as the title said), the trip, when, and the
    /// wave the perk bar last said.
    var active: (startWave: Int?, startTrip: Int, startedAt: Date, barWave: Int?, lines: Int)? = nil
    /// The wave the last window began at, this battle.
    var lastStart: Int? = nil
    var windows = 0, lines = 0, secondsInAll = 0.0

    /// Whether a window begins now: at a wave's start (its trip under a second and a half old,
    /// after the set-up's first waves), the first of the battle at once and then every `every` waves.
    static func begins(wave: Int?, lastStart: Int?, every: Int, tripAge: Double, tripsBegun: Int) -> Bool {
        guard let wave = wave, every > 0, tripAge < 1.5, tripsBegun >= 3 else { return false }
        guard let last = lastStart else { return true }
        return wave < last || wave - last >= every
    }

    /// Whether the window under way is over: `waves` waves gone by the perk bar's count, or, with no
    /// bar to go by (a tournament's bar is the heat's), by the clock at the game's speed.
    static func ends(startWave: Int?, barWave: Int?, waves: Int, elapsed: Double, speed: Double) -> Bool {
        if let start = startWave, let now = barWave, now >= start { return now - start >= waves }
        return elapsed >= Double(waves) * StallWatch.waveSeconds / max(speed, 0.25)
    }
}

var healthTraceCsvPath: String { "\(outDir)/health-trace.csv" }
let healthTraceCsvHeader = "capturedAt,wave,current,max,currentValue,maxValue,reader"

/// One change of the bar as a line of health-trace.csv. `wave` is the perk bar's, when it said.
func healthTraceLine(_ health: HealthRead, at: String, wave: Int?) -> String {
    [at, wave.map(String.init) ?? "", health.current, health.max, healthAmount(health.current)?.stringValue ?? "",
     healthAmount(health.max)?.stringValue ?? "", health.reader].map(csvField).joined(separator: ",")
}

/// Whether the loop should hand this turn to the trace: a window is under way, or begins now.
func healthTraceDue() -> Bool {
    guard options.stats, let trace = options.healthTrace, !healthTemplates.isEmpty, driver.demon.armedAt == nil else { return false }
    if driver.healthTrace.active != nil { return true }
    return HealthTraceWatch.begins(wave: driver.wave, lastStart: driver.healthTrace.lastStart, every: trace.every,
                                   tripAge: driver.tripSeconds(), tripsBegun: driver.tripsBegun)
}

/// A turn of the trace: a second of frames, every change of the bar written. The window begins
/// with the modal closed and ends with STATS open again; the loop has its own work between turns
/// (the export, a stop, a pause asked for).
func traceHealth() {
    let clock = TimedScope("health trace"); defer { clock.end() }
    guard let trace = options.healthTrace, !stopRequested else { return }
    if driver.healthTrace.active == nil {
        _ = closeModalQuick()
        // The Utility visit's return is judged by the STATS lane's next reading of the list at rest,
        // which will not come while the modal is closed: it is not waited for.
        (utilityState.returnedAt, utilityState.returnCheck) = (nil, nil)
        driver.healthTrace.active = (driver.wave, currentTrip, Date(), nil, 0)
        driver.healthTrace.lastStart = driver.wave
        driver.healthTrace.windows += 1
        var fields: [String: Any] = ["waves": trace.waves, "every": trace.every, "edge": "start"]
        if let wave = driver.wave { fields["wave"] = wave }
        recordEvent("healthTrace", fields)
        print(timePrefix(stamp()) + paint("❤ health trace: the bar is read on every frame for \(trace.waves) wave\(trace.waves == 1 ? "" : "s")", .magenta)
            + paint(" (STATS waits meanwhile)", .dim))
    }
    guard let window = findWindow(owner: options.app) else { return }
    clickWindow = window
    let began = Date()
    var frame: Int? = nil, written: String? = nil, barReadAt = Date.distantPast, notBattleSince: Date? = nil
    while !stopRequested, Date().timeIntervalSince(began) < 1 {
        pollStop()
        guard var active = driver.healthTrace.active else { return }
        // Each frame is read once, and its number is asked before its picture is copied out of the
        // stream (ten megabytes), not after.
        let number = camera.frameNumber
        if camera.lastWay == "memory", number == frame { _ = camera.waitForFrame(after: number, timeout: 0.1); continue }
        guard let image = picture(of: window) else { pause(0.02); continue }
        if camera.lastWay == "memory" { frame = number }
        let now = Date()
        // The wave, by the perk bar, about once a second: a small read of its line.
        if now.timeIntervalSince(barReadAt) >= 1 {
            barReadAt = now
            if let bar = perkBar(in: perkBarWords(in: image)), !driver.tournament.isTournament { active.barWave = bar.wave }
        }
        if let health = readHealth(image, words: [], mayVote: false) {
            notBattleSince = nil
            let text = "\(health.current)/\(health.max)"
            if text != written {
                written = text
                if !FileManager.default.fileExists(atPath: healthTraceCsvPath) { append(healthTraceCsvHeader, to: healthTraceCsvPath) }
                append(healthTraceLine(health, at: captureStamp().name, wave: active.barWave), to: healthTraceCsvPath)
                active.lines += 1
            }
        } else {
            // No bar for two seconds: the battle has ended, or something is over it. The loop's own looks decide.
            let since = notBattleSince ?? now
            notBattleSince = since
            if now.timeIntervalSince(since) >= 2 { driver.healthTrace.active = active; endHealthTrace(why: "the bar went out of sight"); return }
        }
        driver.healthTrace.active = active
        if HealthTraceWatch.ends(startWave: active.startWave, barWave: active.barWave, waves: trace.waves,
                                 elapsed: now.timeIntervalSince(active.startedAt), speed: options.gameSpeed) {
            endHealthTrace(why: "done")
            return
        }
        if camera.lastWay == "memory", let number = frame { _ = camera.waitForFrame(after: number, timeout: 0.1) }
    }
}

/// The window is over: recorded, and STATS opened again.
func endHealthTrace(why: String) {
    guard let active = driver.healthTrace.active else { return }
    driver.healthTrace.active = nil
    let seconds = Date().timeIntervalSince(active.startedAt)
    driver.healthTrace.lines += active.lines
    driver.healthTrace.secondsInAll += seconds
    var fields: [String: Any] = ["edge": "end", "lines": active.lines, "seconds": (seconds * 100).rounded() / 100, "why": why]
    if let wave = active.startWave { fields["startWave"] = wave }
    if let wave = active.barWave { fields["wave"] = wave }
    recordEvent("healthTrace", fields)
    if !stopRequested { backToStats() }
}

/// The closing line, when windows were traced.
func healthTraceAccount() -> String? {
    let trace = driver.healthTrace
    guard trace.windows > 0 else { return nil }
    return "Health trace: \(trace.windows) window\(trace.windows == 1 ? "" : "s"), \(trace.lines) change\(trace.lines == 1 ? "" : "s") of the bar in \(healthTraceCsvPath), "
        + String(format: "%.0fs with STATS unread.", trace.secondsInAll)
}
