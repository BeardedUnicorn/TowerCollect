// The battle screen as home (2026-12-05).
//
// The driver used to stay on STATS with the modal open: Total Enemies read twice a second, the
// list dragged to Utility and back as each wave began, the whole list swept every ten waves with
// the game paused, the modal closed for a moment each wave to read the health bar behind it and
// again whenever a gem was due. Now the modal stays closed, and each wave is read once:
//
//   - At home, the battle screen: the health bar read on every frame (every change goes to
//     health.csv, so the bar's trace is always on), Demon Mode's button watched when it is due,
//     the cash and coins once a second, gems taken as they show, and the Tier / Wave tile watched
//     for the wave to turn.
//   - At the turn: the modal opened by the tile, the whole STATS list filmed from its top to its
//     end with the game running (ListFilm.swift), stopping a moment on the survival sections, on
//     Utility and on Total Enemies for a frame of each held still; WAVE INFO's screenshot; the
//     list flung back to its top for the next wave; the modal closed.
//   - Between turns, from home: an upgrade visit, a perk read or choice, a second WAVE INFO look.
//
// The film's stop frames go to the readers each section had (Total Enemies on the STATS lane,
// Utility and the survival sections on theirs): rows, CSVs and the dashboard are as before. The
// count Total Enemies shows just after the turn is the count the wave that ended came to (with
// a second or two of the next), so it is put down as that wave's (`StatsJob.endOfWave`), as the
// last look before the turn was. The whole list goes to stats-sections.jsonl every wave.

import CoreGraphics
import Foundation

/// The STATS list's stops on each wave's film: each heading held at the top of the list's view
/// for a frame of the section under it whole.
let waveFilmStops = [StatsListMap.Item(section: "Damage Taken", row: nil), StatsListMap.Item(section: "Utility", row: nil),
                     StatsListMap.Item(section: "Total Enemies", row: nil)]

/// Swipes that fling the STATS list from its end to its top: three left it short of the top
/// every time (4.7 window heights of list), and the next film flung it again.
let statsFlings = 6

/// What a stretch at home came to.
enum HomeOutcome: Equatable {
    /// The tile shows another wave.
    case turned
    /// Neither the health bar nor the tile for two seconds: not the battle screen.
    case lost
    /// The time given is up.
    case turn
}

/// What home keeps between its stretches.
struct HomeState {
    /// The tile's part of the window as last read, when, and the wave it said.
    var tileSignature: RegionSignature? = nil
    var tileReadAt = Date.distantPast
    var tileWave: Int? = nil
    /// The bar as last written.
    var written: String? = nil
    var hudAt = Date.distantPast, gemsAt = Date.distantPast, barAt = Date.distantPast
    /// A wave the tile was read as and the modal's title then said was not so: passed over.
    var tileMisread: Int? = nil
    /// Since when the battle screen has not been seen (`NotBattleClock`).
    var notBattle = NotBattleClock()
    /// The trip the bar was last written for (--no-health-trace writes it once a trip).
    var healthTrip: Int? = nil
    /// Each wave's work, for the speed governor; and whether the wave under way had work besides
    /// its cycle (a visit, a perk read): such a wave says nothing of whether the cycle fits.
    var work: [WaveWork] = []
    var extraThisWave = false
    var wavesSinceSpeedChange = 0
    /// The tower strip and the perk bar are read once a wave, at home after the turn.
    var stripDue = true, barDue = true
    /// How often the strip has been read again this wave because a figure of it waited for a
    /// second reading (`StripTrack`): twice at most.
    var stripReadAgain = 0
}

nonisolated(unsafe) var home = HomeState()


/// Whether the battle screen has gone from home: the box a battle ends on, or a pop-up, over it.
/// Kept across home's stretches, which are a second each: kept in a stretch alone, the two seconds
/// it waits were never reached, and on the run of 2026-12-05 23:51 two battles' ends went unseen
/// (the box over the bar and the tile; the second was left on its RETRY for three hours).
struct NotBattleClock: Sendable, Equatable {
    private(set) var since: Date? = nil
    /// The last frame taken: a gap of more than 1.5 s since (a wave's cycle, a visit, the modal
    /// opened) starts the clock again, so that what was seen before it is not counted with what
    /// comes after.
    private(set) var last: Date? = nil

    /// One frame at home: the bar read alive, read at no health (`barRead` and not `alive`), or not
    /// read; and whether the tile read on it, when it was read (nil: not looked at). With the bar's
    /// drawings (`barKnown`) the bar says: a second at no health, two without it. Without them, the
    /// tile: two seconds of not reading. True when the battle screen has gone.
    mutating func frame(alive: Bool, barRead: Bool, barKnown: Bool, tileRead: Bool?, at now: Date) -> Bool {
        if let last = last, now.timeIntervalSince(last) > 1.5 { since = nil }
        last = now
        if barKnown {
            if alive {
                since = nil
                return false
            }
        } else {
            guard let tileRead = tileRead else { return since.map { now.timeIntervalSince($0) >= 2 } ?? false }
            if tileRead {
                since = nil
                return false
            }
        }
        let start = since ?? now
        since = start
        return now.timeIntervalSince(start) >= (barKnown && barRead ? 1 : 2)
    }
}

/// The Tier / Wave tile's part of the window, in the recogniser's fractions.
func tileRegion() -> CGRect? {
    guard let tile = healthPlaces.tile else { return nil }
    return CGRect(x: max(0, Double(tile.x) - 0.16), y: max(0, 1 - Double(tile.y) - 0.05), width: 0.32, height: 0.1)
}

/// The wave the tile shows ("Wave 2937"), read from its part of the picture. Nil when it does not read.
func tileWave(_ image: CGImage) -> Int? {
    guard let region = tileRegion() else { return nil }
    let words = recognise(image, region: region)
    return words.lazy.compactMap { firstMatch(#"^Wave\s*(\d+)$"#, in: $0.text.trimmingCharacters(in: .whitespaces)).flatMap { Int($0[1]) } }.first
}

/// A stretch at home, `seconds` at the most: the battle screen watched frame by frame until the
/// wave turns, the screen is lost, or the time is up.
func watchHome(for seconds: Double) -> HomeOutcome {
    let clock = TimedScope("home"); defer { clock.end() }
    guard let window = findWindow(owner: options.app) else { return .turn }
    clickWindow = window
    // A trip that ended on STATS, or the modal opened by hand: closed.
    if let image = picture(of: window), modalShowing(image) { _ = closeModalQuick() }
    if options.demonOnSecondWind, driver.demon.due != nil { armDemonWatch(first: nil) }
    let began = Date()
    var frame: Int? = nil, seen = false
    let barKnown = !healthTemplates.isEmpty
    while !stopRequested, Date().timeIntervalSince(began) < seconds {
        pollStop()
        // Each frame once, its number asked before its picture is copied.
        let number = camera.frameNumber
        if camera.lastWay == "memory", number == frame { _ = camera.waitForFrame(after: number, timeout: 0.1); continue }
        guard let image = picture(of: window) else { pause(0.02); continue }
        if camera.lastWay == "memory" { frame = number }
        let now = Date()
        let health = barKnown ? readHealth(image, words: [], mayVote: false) : nil
        let alive = health.map(tileMayBeClicked(after:)) ?? false
        if let health = health, alive {
            nothingKnownSince = nil
            if !seen {
                seen = true
                sawScreen(.battle(modal: .none, popUp: nil))
            }
            let text = "\(health.current)/\(health.max)"
            // Once each wave whatever it shows (a bar at its top can stand still for a wave: 19 of 46
            // rows went without health on the run of 2026-12-05 22:45), and every change but with
            // --no-health-trace.
            if home.healthTrip != currentTrip || (text != home.written && !options.noHealthTrace) {
                home.written = text
                home.healthTrip = currentTrip
                recordHealth(health)
            }
        }
        // Demon Mode, when it is due: its button on every frame.
        if options.demonOnSecondWind, driver.demon.due != nil, let pixels = Pixels(image),
           demonModeFrame(image, pixels: pixels, health: health, in: window, at: now) {
            return .turn
        }
        // The tile: read when its part of the picture has changed, or half a second on.
        var tileRead: Bool? = nil
        if let region = tileRegion() {
            let signature = regionSignature(image, region: region)
            let changed = signature.flatMap { now in home.tileSignature.map { now.distance(to: $0) ?? 99 } } ?? 99
            if (changed > 3 && now.timeIntervalSince(home.tileReadAt) >= 0.15) || now.timeIntervalSince(home.tileReadAt) >= 1 {
                home.tileSignature = signature
                home.tileReadAt = now
                let wave = timed("home: the tile read", { tileWave(image) })
                tileRead = wave != nil
                if let wave = wave {
                    nothingKnownSince = nil
                    driver.titleSeenAt = now
                    home.tileWave = wave
                    if wave != driver.wave, wave != home.tileMisread { return .turned }
                }
            }
        }
        // The battle screen gone (the box a battle ends on, a pop-up over it): the end, or the way
        // back, is looked for (`findTheWayBack`).
        if home.notBattle.frame(alive: alive, barRead: health != nil, barKnown: barKnown, tileRead: tileRead, at: now) {
            home.notBattle = NotBattleClock()
            if let health = health { recordHealth(health) }
            return .lost
        }
        // Once a wave, after the turn: the tower strip (with the coin multiplier) and the perk bar.
        if home.stripDue, alive {
            // The tower strip and the coin multiplier beside it, one read once a wave: the
            // multiplier was watched only on the whole looks of trips.
            home.stripDue = false
            let words = timed("home: the strip read") { recogniseParts(image, [towerStripAndMultiplierRegion]) }
            let strip = towerStripIn(words)
            if strip.damage != nil || strip.regen != nil {
                let place = hudPlace(at: captureStamp().name)
                // A figure that waits to be read again is read on the next frame: one more small read.
                if stripLog.note(trip: place.trip, damage: strip.damage, regen: strip.regen, at: place.at), home.stripReadAgain < 2 {
                    home.stripReadAgain += 1
                    home.stripDue = true
                }
            }
            noteCoinMultiplier(words: words)
        }
        if home.barDue || driver.perks.bar.wantsAnotherRead || driver.tournament.heat.wantsAnotherRead, alive, now.timeIntervalSince(home.barAt) >= 0.5 {
            home.barDue = false
            home.barAt = now
            watchPerkBar(in: image)
        }
        // The cash and coins, once a second (the lane passes over a picture that has not changed).
        if now.timeIntervalSince(home.hudAt) >= 1 {
            home.hudAt = now
            hudReader.read(image, hudPlace(at: captureStamp().name))
        }
        // Gems: looked for once a second, and taken at once.
        if options.gems, now.timeIntervalSince(home.gemsAt) >= 1 {
            home.gemsAt = now
            noteGemsInSight([image])
            if driver.gems.peekDue(at: now, wave: driver.wave) { _ = takeGemsInSight(picture: image, during: "home") }
        }
        _ = camera.waitForFrame(after: number, timeout: 0.1)
    }
    return .turn
}

/// The wave has turned: the modal opened by the tile (its title says the wave), the STATS list
/// filmed, WAVE INFO screenshotted, the list flung back to its top, and the modal closed.
/// `newWave` starts the trip; the trip that ended is finished once its count has been sent.
func waveCycle(newWave: (String, Double) -> Void) {
    let clock = TimedScope("wave: the cycle"); defer { clock.end() }
    let turnedAt = Date()
    guard let (shot, key) = openModalQuick() ?? openModal().flatMap({ _ in switchTo(stats: true) }) else { return }
    defer {
        if !stopRequested, let window = findWindow(owner: options.app), let image = picture(of: window), modalShowing(image) { _ = closeModalQuick() }
        home.stripDue = true
        home.stripReadAgain = 0
        home.barDue = true
    }
    guard key != lastPanelKey else {
        // The tile was misread: that reading is passed over until the tile says otherwise.
        home.tileMisread = home.tileWave
        timings.add("home: the tile misread", 0)
        return
    }
    home.tileMisread = nil
    // The trip that ended: its count is the film's, so it is finished after the film.
    let ending = driver.tripsBegun > 0 ? (trip: currentTrip, seconds: driver.tripSeconds()) : nil
    newWave(key, turnedAt.timeIntervalSince(driver.titleSeenAt))
    driver.titleSeenAt = turnedAt
    filmStatsAtTurn(from: shot, ending: ending)
    visitWaveInfo(count: false)
    // Back to the list's top for the next wave's film, while the modal is open.
    if !stopRequested, let window = findWindow(owner: options.app) {
        flingList(sweepRecording.kind, in: window, towardsTop: true, count: statsFlings)
        // Whether the cycle fitted the wave: the tile, once the modal is closed, already on another.
        let after = closeModalQuick().flatMap(tileWave)
        home.work = (home.work + [WaveWork(overran: after.map { $0 > (driver.wave ?? $0) } ?? false, extra: home.extraThisWave)]).suffix(6)
        home.extraThisWave = false
        home.wavesSinceSpeedChange += 1
    }
}

/// One wave's work, as the speed governor counts it.
struct WaveWork: Sendable, Equatable {
    /// The next wave had begun before the cycle was done.
    var overran: Bool
    /// The wave had other work besides its cycle (a visit, a perk read).
    var extra: Bool
}

/// When to slow the game so that each wave's cycle fits in it, rather than pausing (the user's
/// choice, 2026-12-05): two of the last three waves with nothing but their cycle overran. One
/// step down at a time, never under `floor`, three waves at least between steps, never up within
/// a battle (the set-up puts back the speed asked for). The new speed, or nil to leave it.
enum SpeedGovernor {
    static func decide(recent: [WaveWork], current: Double, step: Double, floor: Double = 1, sinceChange: Int) -> Double? {
        guard step > 0, sinceChange >= 3, current - step >= floor - 1e-9 else { return nil }
        let plain = recent.filter { !$0.extra }.suffix(3)
        guard plain.count >= 2, plain.filter(\.overran).count >= 2 else { return nil }
        return current - step
    }
}

/// The speed asked for (--speed): put back at each battle's set-up.
nonisolated(unsafe) var chosenGameSpeed: Double? = nil

/// The game slowed a step, from home (the modal closed), for its waves to hold their cycles.
func lowerGameSpeed(to speed: Double) {
    let from = options.gameSpeed
    let outcome = setSpeedQuick(speed)
    guard outcome.isAt(speed) else {
        print(timePrefix(stamp()) + warning(String(format: "the game could not be slowed to x%.1f for each wave's STATS film to fit.", speed)))
        home.wavesSinceSpeedChange = 0
        return
    }
    if chosenGameSpeed == nil { chosenGameSpeed = from }
    options.gameSpeed = speed
    home.wavesSinceSpeedChange = 0
    home.work = []
    recordEvent("gameSpeedLowered", ["from": from, "to": speed, "wave": driver.wave ?? 0, "why": "the wave's STATS film overran two of the last three waves"])
    print(timePrefix(stamp()) + paint(String(format: "⏬ game speed x%.1f → x%.1f: each wave's STATS film did not fit in the wave (two of the last three)", from, speed), .bold, .yellow))
}

/// The STATS list filmed from its top, with the modal open on it: the stop frames sent to their
/// readers, the trip that ended (`ending`) finished after its count, and the whole list read on the
/// sweep lane and written as a line of stats-sections.jsonl.
func filmStatsAtTurn(from shot: Screenshot, ending: (trip: Int, seconds: Double)?, paused: Bool = false) {
    let clock = TimedScope("wave: STATS filmed"); defer { clock.end() }
    defer { if let ending = ending { pipeline.finishTrip(ending.trip, seconds: ending.seconds) } }
    guard let window = findWindow(owner: options.app) else { return }
    var image = shot.image
    var words = filmWords(image, regions: [statsReadRegion, statsTitleRegion])
    if !(StatsListMap.place(words)?.topInView ?? false), let top = flingList(sweepRecording.kind, in: window, towardsTop: true, count: statsFlings) ?? picture(of: window) {
        image = top
        words = filmWords(image, regions: [statsReadRegion, statsTitleRegion])
    }
    let seen = Look(window: window, image: image, words: words)
    let key = lastPanelKey, trip = currentTrip
    let began = AwakeClock()
    let filmedAt = captureStamp().name
    let pass = filmPass(from: seen, pitch: nil, stops: waveFilmStops) { item, frame in
        let (capturedAt, name) = captureStamp()
        switch item.section {
        case "Total Enemies":
            guard let ending = ending else { return }
            pipeline.read(StatsJob(path: "\(outDir)/\(name)-stats.png", capturedAt: capturedAt, name: "\(name)-stats.png", trip: ending.trip, crop: statsCropBox,
                                   image: frame, moves: nil, endOfWave: true))
            // Two more frames, each about 40 ms on, the list still held there: a gap between Total
            // Enemies and the type rows (a Scatter's splits) is taken once two looks show it (11 of
            // 33 counts were left incomplete on one look, on the run of 2026-12-05 21:01). The gap
            // rises about once a second in a long battle: with a second frame 0.12 s on it had moved
            // between the two on 4 waves in 35 (21:33). Close together, two in a row nearly always
            // agree; each is still a picture of its own. The lane reads them only until one is complete.
            var last = camera.frameNumber
            for _ in 0..<2 where !stopRequested {
                let since = Date()
                while Date().timeIntervalSince(since) < 0.04 { _ = camera.waitForFrame(after: last, timeout: 0.04); last = camera.frameNumber }
                guard let again = picture(of: window) else { break }
                let (at, next) = captureStamp()
                pipeline.read(StatsJob(path: "\(outDir)/\(next)-stats.png", capturedAt: at, name: "\(next)-stats.png", trip: ending.trip, crop: statsCropBox,
                                       image: again, moves: nil, endOfWave: true))
            }
        case "Utility":
            pipeline.read(UtilityJob(capturedAt: capturedAt, name: "\(name)-utility.png", trip: trip, title: key, crop: statsCropBox, image: frame))
        default:
            pipeline.read(SurvivalJob(capturedAt: capturedAt, name: "\(name)-survival.png", trip: trip, title: key, crop: statsCropBox, image: frame))
        }
    }
    guard let pass = pass else {
        timings.add("wave: no film of STATS", 0)
        return
    }
    let made = SweepMade(at: filmedAt, title: key, wave: driver.wave, began: began, seconds: began.seconds(), pausedSeconds: nil, paused: paused,
                         backOnTotalEnemies: false, battle: driver.battles, wavesNotShown: driver.wavesNotShownThisBattle, wavesUnseen: driver.wavesUnseenThisBattle)
    sweepFinisher.finish(pass, made)
}

/// What is due from home, one at a time, each starting and ending on the battle screen.
func homeDuties() {
    let trip = currentTrip
    var didDuty = true
    defer { if currentTrip == trip, didDuty { home.extraThisWave = true } }
    if let speed = SpeedGovernor.decide(recent: home.work, current: options.gameSpeed, step: speedStep ?? 1, sinceChange: home.wavesSinceSpeedChange) {
        lowerGameSpeed(to: speed)
    } else if driver.extraLooks < 2, pipeline.wantsAnotherFrame(of: currentTrip) {
        // The wave's WAVE INFO screenshot did not read completely: one more.
        driver.extraLooks += 1
        if openModalQuick() != nil {
            visitWaveInfo(count: false)
            _ = closeModalQuick()
        }
    } else if recogniser.failure != nil {
        // Perks and upgrades are found and read by the recogniser: they wait for it.
    } else if perkChoiceDue() {
        offerPerkChoice(home: true)
    } else if perkListDue() || heatReadDue() {
        readPerksDuringRun(home: true)
    } else if let state = driver.upgrades, upgradesDue(state) {
        buyDuringRun(state, why: "export", returnTo: .home)
    } else if let state = driver.upgrades, upgradesDueByCash(state) {
        buyDuringRun(state, why: "cash", returnTo: .home)
    } else if let state = driver.upgrades, liveCash(within: 10) == nil, upgradesDueByWaves(state) {
        buyDuringRun(state, why: "waves", ifAffordable: true, returnTo: .home)
    } else {
        didDuty = false
    }
}
