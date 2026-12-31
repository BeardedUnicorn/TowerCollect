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
//     list flung back to its top for the next wave; the modal closed. (Faster than x5.0 a turn
//     there is no time for is passed over, and the next one filmed: `WavePass`.)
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

/// The last section each stop's frame is read for, where that is not the stop's own: the survival
/// sections under Damage Taken, and Counts under Utility (Second Wind and Demon Mode). The stop is
/// held with all of it in the middle of the list's view (`StatsListMap.stopPlace`).
let filmStopReach = ["Damage Taken": "Damage Blocked", "Utility": "Counts"]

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
    /// The wave the tile showed when a wave was last passed over (`WavePass`), since the last film.
    /// The tile's word alone: the driver's wave is the modal's title's, and is left where it was.
    var passed: Int? = nil
    /// Whether the last film's cycle ran into the wave after it, and how many films have been made
    /// since there was a second over for what else is due (`homeDuties`).
    var overran = false
    var filmsSinceDuties = 0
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
    // What the Demon Mode watch times (no button, the bar unread) starts again after a time away from home
    // (a wave's film, a visit, a pop-up closed), which was not watched. Not between two stretches at home that
    // follow on: a stretch is a second, and started again with each, the three seconds the watch gives up after
    // with no button, or taps after with the bar unread, never came (until 2026-12-27; it was thirty seconds of
    // `buttonGone` that gave a Second Wind up, at x1).
    if homeWatchedUntil.map({ Date().timeIntervalSince($0) > 1.5 }) ?? true { driver.demon.restartTimers() }
    defer { homeWatchedUntil = Date() }
    if demonWatchOn { armDemonWatch(first: nil) }
    // Demon Mode tapped, or no longer waited for: the game goes on at the speed it had.
    if driver.demon.slowedFrom != nil { settleDemonSpeed() }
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
        // Demon Mode, when it is due, a tournament's guard is on, or a boss would end the tower: its
        // button on every frame.
        var pixels: Pixels? = nil
        func framePixels() -> Pixels? { if pixels == nil { pixels = Pixels(image) }; return pixels }
        // Whether a boss is alive (its bar shows): asked of the picture once a frame at the most,
        // for Demon Mode's watch and Missile Barrage's.
        var bossSeen: Bool? = nil
        func bossAlive() -> Bool {
            if let seen = bossSeen { return seen }
            let seen = framePixels().map(bossBarShown) ?? false
            bossSeen = seen
            return seen
        }
        var threatened = false
        if let health = health, alive {
            threatened = demonBossThreat(health, bossAlive: bossAlive)
            noteDemonHealth(health, at: now)
        }
        if demonWatchOn || threatened, let pixels = framePixels() {
            if demonModeFrame(image, pixels: pixels, health: health, in: window, at: now) { return .turn }
            // Second Wind has fired and this frame asked for no tap: the game slowed, once.
            if alive, driver.demon.wantsSlow, driver.demon.slowedFrom == nil { armDemonWatch(first: nil); settleDemonSpeed() }
        }
        // Nuke, once Second Wind has fired and Demon Mode is spent: its button on every frame (NukeWatch.swift).
        if alive, nukeWatchOn, let pixels = framePixels() { nukeFrame(image, pixels: pixels, health: health, in: window, at: now) }
        // Missile Barrage, at a boss whose hit would end the tower (MissileBarrage.swift). After Demon
        // Mode's own tap for that boss, which is the one that saves the tower.
        if alive, barrageWatchOn { barrageFrame(image, pixels: framePixels, health: health, bossAlive: bossAlive, in: window) }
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
                    home.tileWave = wave
                    if wave != driver.wave, wave != home.tileMisread, wave != home.passed { return .turned }
                    // Only a tile that has not turned says the driver had the title: the read that
                    // turns it is timed from the last that did not (`waveCycle`'s `away`, which
                    // tells waves skipped from waves gone by while the driver was elsewhere).
                    driver.titleSeenAt = now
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
            if driver.gems.peekDue(at: now, wave: driver.waveNow) { _ = takeGemsInSight(picture: image, during: "home") }
        }
        _ = camera.waitForFrame(after: number, timeout: 0.1)
    }
    return .turn
}

/// The wave has turned, by the tile: it is passed over (`WavePass`), or its cycle is done. What the
/// game speed perk waits for is done first, at home: late in a battle a wave's cycle leaves no
/// second over for `homeDuties` (on 2026-12-10 the perk of wave 2,656 was not read off the list
/// until 2,750, and at 2,837 the game was slowed with the speed still not set).
func waveTurned(newWave: (String, Double) -> Void) {
    if let speed = speedRaiseDue() { raiseGameSpeed(to: speed) }
    // So is a card swapped after Demon Mode, with a few waves to be made in (CardSwap.swift).
    cardSwapAtTheTurn()
    let listWaits = recogniser.failure == nil && perkListDue()
    // How much this battle is filmed (Collection.swift): a lean one lets the wave by, but for its samples.
    decideCollection()
    // The wave a Dissonant run is ended at (EndWave.swift): not let by, whatever else is on. The modal's title has to
    // say it too, and the run's last STATS are filmed.
    if endWaveDue(tile: home.tileWave) {
        waveCycle(newWave: newWave)
        return
    }
    // A tournament's guard (DemonMode.swift): the modal stays closed until Demon Mode is tapped.
    if demonGuardLetsBy(tile: home.tileWave), let tile = home.tileWave {
        letLeanWaveBy(tile)
        return
    }
    // A tower in danger before Second Wind, out of a tournament: so does it, while the danger lasts.
    if demonDangerLetsBy(tile: home.tileWave), let tile = home.tileWave {
        letLeanWaveBy(tile)
        return
    }
    if collection.mode == .lean, let tile = home.tileWave, !leanFilmDue(tile: tile) {
        letLeanWaveBy(tile)
        if listWaits {
            home.extraThisWave = true
            readPerksDuringRun(home: true)
        }
        return
    }
    guard WavePass.due(speed: speedNow(), overran: home.overran, filmsSinceDuties: home.filmsSinceDuties, listWaits: listWaits,
                       passed: home.passed, tile: home.tileWave, wave: driver.wave) else {
        waveCycle(newWave: newWave)
        if collection.mode == .lean { collection.nextFilm = (driver.wave ?? home.tileWave ?? 0) + options.sampleEvery }
        return
    }
    home.passed = home.tileWave
    timings.add("home: a wave passed over", 0)
    if listWaits {
        home.extraThisWave = true
        readPerksDuringRun(home: true)
    }
}

/// A wave's cycle: the modal opened by the tile (its title says the wave), the STATS list filmed,
/// WAVE INFO screenshotted, the list flung back to its top, and the modal closed.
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
    // (With no title known the last battle's was finished at this one's set-up, whose WAVE INFO was not read:
    // its trip is not given this battle's count.)
    let ended = driver.tripsBegun > 0 && lastPanelKey != nil ? (trip: currentTrip, seconds: driver.tripSeconds()) : nil
    // The wave that ended, as its title said it: its count is put down as that wave's even when
    // its WAVE INFO did not read completely (the film's title shows the next wave).
    let endedWave: (tier: Int, wave: Int)? = {
        if case let (tier?, wave?) = titleTierWave(lastPanelKey) { return (tier, wave) }
        return nil
    }()
    // A lower wave is a new battle the tool did not start (RETRY by hand): the film shows the new
    // battle's counts, which are not the last wave's. That trip is finished with no count, ahead of
    // the new battle on the lanes (`newWave` tells them of it).
    let newBattle = titleTierWave(key).wave.flatMap { now in driver.wave.map { now < $0 } } ?? false
    if newBattle, let ended = ended { pipeline.finishTrip(ended.trip, seconds: ended.seconds, passedOver: driver.passedSinceTrip, through: driver.spineWave) }
    newWave(key, turnedAt.timeIntervalSince(driver.titleSeenAt))
    home.passed = nil
    driver.titleSeenAt = turnedAt
    // The wave this cycle is for. `visitWaveInfo` moves the trip on when the title has turned
    // again by the time it gets there, and the cycle that lost its wave so is an overrun.
    let filmed = driver.wave
    filmStatsAtTurn(from: shot, ending: newBattle ? nil : ended.map { ($0.trip, $0.seconds, driver.tripPassedBefore, endedWave) })
    visitWaveInfo(count: false)
    // Back to the list's top for the next wave's film, while the modal is open.
    if !stopRequested, let window = findWindow(owner: options.app) {
        flingList(sweepRecording.kind, in: window, towardsTop: true, count: statsFlings)
        // Whether the cycle fitted the wave: the tile, once the modal is closed, already on another.
        let after = closeModalQuick().flatMap(tileWave)
        home.overran = driver.wave != filmed || (after.map { $0 > (filmed ?? $0) } ?? false)
        home.filmsSinceDuties += 1
        if !WavePass.keepsSpeed(at: speedNow()) {
            home.work = (home.work + [WaveWork(overran: home.overran, extra: home.extraThisWave)]).suffix(6)
        }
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

/// The "Increase Max Game Speed" perk: a battle that has it goes faster than --speed's x5.0, which
/// is all the game offers without it. Every pause of the tool's put the speed back to x5.0, so the
/// perk did nothing (the T7 runs of 2026-12-09 and 2026-12-10 took it at waves 1,120 and 1,672).
/// The game seems to go up by itself as the perk is taken, until the next such pause: on 2026-12-10
/// waves went from 8.0 seconds to 6.6 at wave 2,656, with the control last read at x5.0.
enum SpeedPerk {
    /// The perk's number in the game's catalog.
    static let index = 12
    /// The fastest the game goes without the perk: its Game Speed lab at the last level.
    static let topWithout = 5.0
    /// What the perk adds by halves: x1.00. The Standard Perks Bonus lab makes it a part more (x1.14 on
    /// 2026-12-27, x1.25 at the lab's last level), which is less than a half, and which the control gives all
    /// the same as one last click: x6.0, then x6.1. Until 2026-12-27 that was taken for out of reach, and the
    /// tool raised the game to x6.0; asked for x6.5 from the Mac app that day, the game stood at x6.1.
    /// `raiseGameSpeed` goes on from here to the top (`speedToItsTop`), the player's choice of that day.
    static let adds = 1.0
    /// The times a battle's speed is tried: a pop-up over the control costs one.
    static let triesAtMost = 3

    /// The speed to set now, or nil to leave it: once the battle has the perk, in a run asked to go
    /// at the fastest there is without it (`asked`). A run asked to go slower (--speed, the phone) is
    /// left as it is; one the governor has slowed is raised from where it is, for from here on waves
    /// are passed over instead (`WavePass`).
    static func target(taken: Bool, tries: Int, asked: Double, current: Double) -> Double? {
        guard taken, tries < triesAtMost, abs(asked - topWithout) < 0.001, current < topWithout + 0.001 else { return nil }
        return topWithout + adds
    }

    /// The speed the run was asked to go at: --speed's or the phone's, as it stood before the tool
    /// slowed or raised the game (`chosen`, else `current`). A run kept at the speed it was found at
    /// (--keep-speed), with no speed asked from the phone since, was asked for none: it is raised
    /// with the perk from any speed, as a run the governor slowed is. The speed it was found at may
    /// be the tool's own: a capture started again finds the step the governor took before it
    /// stopped, or the x5.0 a set-up left (the user's choice, 2026-12-11, after a T7 battle went on
    /// at x5.0 from wave 2,515 to its end at 4,351 with the perk held).
    static func asked(chosen: Double?, current: Double, keptAsFound: Bool) -> Double {
        keptAsFound ? topWithout : chosen ?? current
    }
}

/// Which waves go by unfilmed (the user's choice, 2026-12-11). Faster than x5.0 a wave's cycle only
/// just fits in the wave: at x6 a wave is six and a half seconds to the cycle's six. So a wave that
/// the cycle before ran into is passed over, and one after each few that left no time for anything
/// else: the tool stays at home, where the bar, the cash and the gems are read as ever and there is
/// a second for what is due, and the wave after it is filmed. The game is not slowed
/// (`SpeedGovernor`). At x5.0 or less a wave is passed over only for a perk's list that found no
/// time between two waves: which perk it was may be the one for the speed.
enum WavePass {
    /// The films made in a row, at the most, without a second over for what else is due.
    static let filmsAtMost = 4
    /// How far past the driver's wave the tile's may be: the waves a cycle and the Wave Skip card
    /// take it past. A wave further off, or a lower one, is a misread tile or a new battle, and the
    /// modal's title is asked.
    static let reach = 5

    /// Whether the game goes faster than its waves' cycles can keep up with.
    static func keepsSpeed(at speed: Double) -> Bool { speed > SpeedPerk.topWithout + 0.001 }

    /// The speed the game goes at: what the run asks for, or less where the control showed less (a
    /// speed asked for that the game does not offer). A control last read at x0.0 was a pause's.
    static func speed(asked: Double, seen: Double?) -> Double {
        guard let seen = seen, seen > 0 else { return asked }
        return min(asked, seen)
    }

    /// Whether the wave the tile has turned to is passed over: `passed` is the one passed over since
    /// the last film, if any (never two running), and `wave` the driver's.
    static func due(speed: Double, overran: Bool, filmsSinceDuties: Int, listWaits: Bool, passed: Int?, tile: Int?, wave: Int?) -> Bool {
        guard passed == nil, let tile = tile, let wave = wave, tile > wave, tile <= wave + reach else { return false }
        return listWaits || keepsSpeed(at: speed) && (overran || filmsSinceDuties >= filmsAtMost)
    }
}

/// When the last stretch at home ended (`watchHome`).
nonisolated(unsafe) var homeWatchedUntil: Date? = nil

/// The speed the game goes at now (`WavePass.speed`).
func speedNow() -> Double { WavePass.speed(asked: options.gameSpeed, seen: driver.speedSeen) }

/// The speed the battle's perk lets it be set to, when it is yet to be. Not while text recognition
/// fails: the perk was read by it, and the speed's control is.
func speedRaiseDue() -> Double? {
    // (Asked at home each wave: where the perk has been taken since the top was found, the apps are told it is not known.)
    tellSpeedTop()
    // Nor while the game is slowed for Demon Mode's watch (`settleDemonSpeed`).
    guard recogniser.failure == nil, driver.demon.slowedFrom == nil else { return nil }
    let asked = SpeedPerk.asked(chosen: chosenGameSpeed, current: options.gameSpeed, keptAsFound: options.keepSpeed && !speedChosenByPhone)
    return SpeedPerk.target(taken: driver.perks.has(SpeedPerk.index), tries: driver.perks.speedTries, asked: asked, current: options.gameSpeed)
}

/// The speed asked for (--speed): put back at each battle's set-up.
nonisolated(unsafe) var chosenGameSpeed: Double? = nil

/// The most the game said it offers in the battle in hand, when asked for more: not asked again until
/// the battle can have more. (The tournament of 2026-12-15 was asked for x6.0 after every pause,
/// and told eighteen times that x5.0 was all: four seconds each with the game running.)
nonisolated(unsafe) var speedOffered: (speed: Double, battle: Int)? = nil

/// The speed to set the game to now: the run's, or the most this battle was found to offer. Only the
/// speed perk raises that, so it holds in a tournament, which has no perks, and elsewhere while the
/// perks are read and that one is not among them.
func speedToSet() -> Double {
    guard let offered = speedOffered, offered.battle == driver.battles,
          driver.tournament.isTournament || options.perkList && !driver.perks.has(SpeedPerk.index) else { return options.gameSpeed }
    return min(options.gameSpeed, offered.speed)
}

/// Keeps what setting the speed to `asked` said of the most the game offers.
func noteSpeedOffered(_ outcome: SpeedOutcome?, asked: Double) {
    if case .notOffered(let nearest)? = outcome, nearest > 0, nearest < asked {
        speedOffered = (nearest, driver.battles)
        noteSpeedTop(nearest)
    }
}

/// The fastest the battle in hand was found to go, and whether it had the speed perk then: the perk makes it
/// more, and so may the next battle. What the apps' steppers end at (`gameSpeedTop`, since 2026-12-27).
nonisolated(unsafe) var speedTop: (speed: Double, battle: Int, withPerk: Bool)? = nil

func noteSpeedTop(_ speed: Double) {
    speedTop = (speed, driver.battles, driver.perks.has(SpeedPerk.index))
    tellSpeedTop()
}

/// The top as it still holds, or nil: of this battle, with the perk as it was when it was found.
func speedTopNow() -> Double? {
    guard let top = speedTop, top.battle == driver.battles, top.withPerk == driver.perks.has(SpeedPerk.index) else { return nil }
    return top.speed
}

/// Tells the apps the top, or that it is not known any more (a new battle, the perk taken since).
func tellSpeedTop() {
    let top = speedTopNow()
    remoteFacts.withLock { if $0.gameSpeedTop != top { $0.gameSpeedTop = top } }
}

/// From a speed just reached, on to the control's top: "+" once more, on the control as a look just taken
/// shows it, for as long as the figure rises (twice at the most: the perk's part over x1.00 is under a half).
/// Gives the speed the game then stands at. A look that does not show `reached` taps nothing.
func speedToItsTop(above reached: Double) -> Double {
    var top = reached
    for _ in 0..<2 where !stopRequested {
        guard let seen = look(), let speed = speedShown(seen), abs(speed.value - top) < 0.001 else { break }
        tap(seen.point(speed.word, right: 0.075), wait: 0.4, purpose: .speed)
        guard let after = look(), let now = speedShown(after) else { break }
        driver.speedSeen = now.value
        guard now.value > top + 0.001 else { break }
        top = now.value
    }
    return top
}

/// Whether the phone has asked for a speed in this run (`chooseSpeed`): under --keep-speed, it is
/// the one the perk holds to.
nonisolated(unsafe) var speedChosenByPhone = false

/// The speed the run goes at from here: what each pause of the tool's puts the game back to.
func runAtSpeed(_ speed: Double) {
    options.gameSpeed = speed
    onMain { dashboardModel.gameSpeed = speed }
}

/// --keep-speed: what the run makes of the speed the game was found at.
///
/// A battle found faster than the game goes without the perk has the perk: it goes on at that
/// speed, and the battles after it, which have yet to take the perk, start at the fastest there is
/// without it (as after `raiseGameSpeed`). A game found at x0.0 stood paused, which says nothing of
/// its speed: the run goes at --speed's.
enum FoundSpeed {
    static func kept(_ found: Double) -> (run: Double, laterBattles: Double?)? {
        guard found > 0 else { return nil }
        return found > SpeedPerk.topWithout + 0.001 ? (found, SpeedPerk.topWithout) : (found, nil)
    }
}

/// Whether the speed the battle was found at has been read: by the pause at once, or else by the
/// set-up's first look at the control (`setUpForStats`).
nonisolated(unsafe) var speedFoundRead = false

/// Whether the first speed found has been held against the run carried on (`keepFoundSpeed`).
nonisolated(unsafe) var foundSpeedWeighed = false

/// --keep-speed: the speed the game was found at becomes the run's.
///
/// Not the x1 the run before this one had slowed the game to for Demon Mode's watch, where this start carries
/// that run on (a start by `./capture`, or by hand within minutes): the speed it was slowed from is the run's,
/// and the watch sets it back when Demon Mode is no longer waited for (`settleDemonSpeed`). Kept as found, x1.0
/// was the speed of the rest of the battle and of every battle after it (seen in the code on 2026-12-27; no run
/// kept shows it).
func keepFoundSpeed(_ found: Double) {
    speedFoundRead = true
    let first = !foundSpeedWeighed
    foundSpeedWeighed = true
    if first, abs(found - demonWaitSpeed) < 0.001, !outDir.isEmpty, let from = slowedForDemonBefore(outDir) {
        runAtSpeed(demonWaitSpeed)
        if chosenGameSpeed == nil { chosenGameSpeed = min(from, SpeedPerk.topWithout) }
        driver.demon.slowedFrom = from
        return
    }
    guard let kept = FoundSpeed.kept(found) else { return }
    runAtSpeed(kept.run)
    if let later = kept.laterBattles, chosenGameSpeed == nil { chosenGameSpeed = later }
}

/// A new battle begins at the speed asked for, whatever the last was slowed or raised to: the
/// governor's reasons were the last battle's, and it has no perk yet.
func startAtChosenSpeed() {
    if let chosen = chosenGameSpeed { runAtSpeed(chosen) }
}

/// A speed asked for by the phone is the one later battles begin at, no faster than a battle
/// without the perk goes.
func chooseSpeed(_ speed: Double) {
    chosenGameSpeed = min(speed, SpeedPerk.topWithout)
    speedChosenByPhone = true
}

/// The game set faster, from home, now that the battle has the perk for it.
func raiseGameSpeed(to speed: Double) {
    let from = options.gameSpeed
    driver.perks.speedTries += 1
    let reached: Double
    switch setSpeedQuick(speed) {
    case .reached: reached = speedToItsTop(above: speed)
    case .notOffered(let nearest): reached = nearest
    case .unread:
        // What the clicks did is not known: back to the speed the run goes at.
        _ = setSpeedQuick(from)
        print(timePrefix(stamp()) + warning(String(format: "The battle has the game speed perk, but x%.1f could not be set: the speed control could not be read.", speed)))
        return
    case .battleOver: return
    }
    guard reached > SpeedPerk.topWithout + 0.001 else {
        // The game does not offer it after all (a perk misread). Not tried again this battle.
        driver.perks.speedTries = SpeedPerk.triesAtMost
        if abs(reached - from) > 0.001 { _ = setSpeedQuick(from) }
        return
    }
    driver.perks.speedTries = SpeedPerk.triesAtMost
    if chosenGameSpeed == nil { chosenGameSpeed = from }
    runAtSpeed(reached)
    noteSpeedTop(reached)
    home.wavesSinceSpeedChange = 0
    home.work = []
    recordEvent("gameSpeedRaised", ["from": from, "to": reached, "wave": driver.wave ?? 0, "why": "the battle has the Increase Max Game Speed perk"])
    print(timePrefix(stamp()) + paint(String(format: "⏫ Game speed x%.1f → x%.1f: the battle has the game speed perk. A wave there is no time for goes by unfilmed, to keep it.", from, reached), .bold, .green))
}

/// The game slowed a step, from home (the modal closed), for its waves to hold their cycles.
func lowerGameSpeed(to speed: Double) {
    let from = options.gameSpeed
    let outcome = setSpeedQuick(speed)
    guard outcome.isAt(speed) else {
        print(timePrefix(stamp()) + warning(String(format: "The game could not be slowed to x%.1f for each wave's STATS film to fit.", speed)))
        home.wavesSinceSpeedChange = 0
        return
    }
    if chosenGameSpeed == nil { chosenGameSpeed = from }
    runAtSpeed(speed)
    home.wavesSinceSpeedChange = 0
    home.work = []
    recordEvent("gameSpeedLowered", ["from": from, "to": speed, "wave": driver.wave ?? 0, "why": "the wave's STATS film overran two of the last three waves"])
    print(timePrefix(stamp()) + paint(String(format: "⏬ Game speed x%.1f → x%.1f: each wave's STATS film did not fit in the wave (two of the last three)", from, speed), .bold, .yellow))
}

/// The STATS list filmed from its top, with the modal open on it: the stop frames sent to their
/// readers, the trip that ended (`ending`, with the waves passed over in it) finished after its
/// count, and the whole list read on the sweep lane and written as a line of stats-sections.jsonl.
func filmStatsAtTurn(from shot: Screenshot, ending: (trip: Int, seconds: Double, passedOver: Int, wave: (tier: Int, wave: Int)?)?, paused: Bool = false) {
    let clock = TimedScope("wave: STATS filmed"); defer { clock.end() }
    defer { if let ending = ending { pipeline.finishTrip(ending.trip, seconds: ending.seconds, passedOver: ending.passedOver, through: driver.tripPassedThrough) } }
    guard let window = findWindow(owner: options.app) else { return }
    var image = shot.image
    var words = filmWords(image, regions: [statsReadRegion, statsTitleRegion])
    if !(StatsListMap.place(words)?.topInView ?? false), let top = flingList(sweepRecording.kind, in: window, towardsTop: true, count: statsFlings) ?? picture(of: window) {
        image = top
        words = filmWords(image, regions: [statsReadRegion, statsTitleRegion])
    }
    let seen = Look(window: window, image: image, words: words)
    let key = lastPanelKey, trip = currentTrip
    // The wave the film is made for: the title the modal opened on as the wave turned.
    let filmWave: (tier: Int, wave: Int)? = {
        if case let (tier?, wave?) = titleTierWave(key) { return (tier, wave) }
        return nil
    }()
    let began = AwakeClock()
    let filmedAt = captureStamp().name
    // Films already waiting are not added to without end: this one is made for its stops alone.
    let unread = sweepFinisher.full
    let pass = filmPass(from: seen, pitch: nil, unread: unread, stops: waveFilmStops) { item, frame in
        let (capturedAt, name) = captureStamp()
        switch item.section {
        case "Total Enemies":
            guard let ending = ending else { return }
            pipeline.read(StatsJob(path: "\(outDir)/\(name)-stats.png", capturedAt: capturedAt, name: "\(name)-stats.png", trip: ending.trip, crop: statsCropBox,
                                   image: frame, moves: nil, endOfWave: true, endedWave: ending.wave, filmWave: filmWave))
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
                                       image: again, moves: nil, endOfWave: true, endedWave: ending.wave, filmWave: filmWave))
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
    if unread {
        timings.add("wave: the film's frames left unread, the reader behind", 0)
        recordDroppedSweep("the reader is behind", made)
        print(timePrefix(stamp()) + warning("The films of STATS wait to be read: this wave's was made for its stops alone."))
    } else {
        sweepFinisher.finish(pass, made)
    }
}

/// What is due from home, one at a time, each starting and ending on the battle screen.
func homeDuties() {
    let trip = currentTrip
    home.filmsSinceDuties = 0
    var didDuty = true
    defer { if currentTrip == trip, didDuty { home.extraThisWave = true } }
    if driver.speedOwed, recogniser.failure == nil, let window = findWindow(owner: options.app), let image = picture(of: window), tileInSight(image) {
        // After a sleep (`afterWake`): the window gives pictures again.
        let back = setSpeedQuick(speedToSet())
        if back != .unread {
            driver.speedOwed = false
            recordEvent("speedSet", ["speed": driver.speedSeen ?? options.gameSpeed, "by": "after a sleep"])
            print(timePrefix(stamp()) + "The game's speed is set again after the sleep: x\(driver.speedSeen ?? options.gameSpeed)")
        }
    } else if let speed = speedRaiseDue() {
        raiseGameSpeed(to: speed)
    } else if !WavePass.keepsSpeed(at: speedNow()),
              let speed = SpeedGovernor.decide(recent: home.work, current: options.gameSpeed, step: speedStep ?? 1, sinceChange: home.wavesSinceSpeedChange) {
        lowerGameSpeed(to: speed)
    } else if recogniser.failure == nil, cardSwapDuty() {
        // A card swapped after Demon Mode, and the buying that goes before it (CardSwap.swift).
    } else if home.passed == nil, !demonGuardOn, !demonDangerOn, driver.extraLooks < 2, pipeline.wantsAnotherFrame(of: currentTrip) {
        // The wave's WAVE INFO screenshot did not read completely: one more. (Not in a wave passed
        // over, whose WAVE INFO is its own.)
        driver.extraLooks += 1
        if openModalQuick() != nil {
            visitWaveInfo(count: false)
            _ = closeModalQuick()
        }
    } else if recogniser.failure != nil {
        // Perks and upgrades are found and read by the recogniser: they wait for it.
    } else if perkChoiceDue() {
        offerPerkChoice(home: true)
    } else if (perkListDue() && !demonDangerOn) || (heatReadDue() && !demonGuardOn) {
        readPerksDuringRun(home: true)
    } else if let state = buyingUpgrades, upgradesDue(state) {
        buyDuringRun(state, why: "export", returnTo: .home)
    } else if let state = buyingUpgrades, upgradesDueByCash(state) {
        buyDuringRun(state, why: "cash", returnTo: .home)
    } else if let state = buyingUpgrades, liveCash(within: 10) == nil, upgradesDueByWaves(state) {
        buyDuringRun(state, why: "waves", ifAffordable: true, returnTo: .home)
    } else {
        didDuty = false
    }
}
