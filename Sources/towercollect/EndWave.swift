// A Dissonant run ended at a wave the player chose (since 2026-12-30).
//
// The run's boost goes by the best wave its tab has reached on the tier and stops growing at wave 5,000: past
// the wave wanted it only costs the farm its hours. On 2026-12-19 a run without Attack on Tier 6 went on to wave
// 5,624 until it was ended by hand. Ending one by hand loses nothing: the game's next export had exactly the wave
// the end box said (5,624), and so had a run without Ultimate Weapons ended at 118.
//
// The wave belongs to the run it was asked for with (`Options.ask`, `Driver.NextKind`, `Driver.Farm`), and is let go
// with it (`battleCounted`): no farm battle after it is ended by it. A battle ended on a misread wave cannot be had
// back, so two readings must agree, the Tier / Wave tile's and the modal's own title. The rest is as for any battle
// that has ended: what comes next, or that nothing does, is `goesOn`'s and `restartBattle`'s.

import Foundation

/// The waves a run may be asked to end at.
let endWaves = 2...99_999

/// How often the battle is tried to be ended, each time on a later wave, before it is left to go on.
let endWaveTries = 3

/// An end wave whose battle may not be the one in hand: after a crash (`doneBefore`), or once a title has shown a
/// lower wave, which is a new battle or a misreading. The first title that is not `key` settles it (`settleEndWave`).
struct EndWaveBefore: Equatable, Sendable {
    var wave: Int
    /// The battle's tier and the wave it was last known at, where any title said them.
    var tier: Int? = nil
    var reached: Int? = nil
    /// The title there was as it was put aside.
    var key: String? = nil

    /// Whether the battle that title is of is the one the wave was set for: on its tier, and at no lower wave.
    func isStill(tier now: Int?, wave: Int?) -> Bool {
        guard let now = now, let wave = wave else { return false }
        return (tier ?? now) == now && wave >= (reached ?? 0)
    }
}

/// Sets the wave the battle in hand is ended at, or none, and tells the apps. Written down, so that a start after a
/// crash knows it (`doneBefore`).
func setEndWave(_ wave: Int?, by: String) {
    driver.endWave = wave
    driver.endWaveBefore = nil
    (driver.endWaveTries, driver.endWaveTriedAt) = (0, nil)
    remoteFacts.withLock { $0.endWave = wave }
    recordEvent("endWaveSet", ["endWave": wave.map { $0 as Any } ?? NSNull(), "by": by])
}

/// The battle the end wave was set for is over: the next has none.
func letEndWaveGo() {
    (driver.endWave, driver.endWaveBefore, driver.endedForWave) = (nil, nil, nil)
    (driver.endWaveTries, driver.endWaveTriedAt) = (0, nil)
    remoteFacts.withLock { $0.endWave = nil }
}

/// The Dissonant run just started from the main menu is ended at the wave it was asked for with.
func takeEndWaveAsked() {
    guard let wave = options.endWave else { return }
    setEndWave(wave, by: "start")
    print(timePrefix(stamp()) + paint("This Dissonant run is ended at wave \(wave).", .bold, .cyan))
}

/// An end wave put aside is taken up again or let go, by the first title since.
func settleEndWave() {
    guard let before = driver.endWaveBefore, !driver.titleIsLastBattles, let key = lastPanelKey, key != before.key else { return }
    driver.endWaveBefore = nil
    let now = titleTierWave(key)
    guard before.isStill(tier: now.tier, wave: now.wave) else { return }
    setEndWave(before.wave, by: "carried on")
}

/// Whether the battle in hand is to be ended at a wave: a Dissonant run's, and never a tournament's.
var endWaveNow: Int? { inADissonantRun() && !driver.tournament.isTournament ? driver.endWave : nil }

/// The tile shows the end wave, or a later one (Wave Skip and the Intro Sprint pass waves over): the wave is not let
/// by, and its cycle reads the modal's title (`waveTurned`).
func endWaveDue(tile: Int?) -> Bool {
    guard let set = endWaveNow, let tile = tile else { return false }
    return tile >= set
}

/// Ends the battle in hand when both the tile and the modal's title are at its end wave or past it. True when it has
/// ended. One that does not end is tried again on a later wave, three times at most; then it goes on, and that is said.
@discardableResult
func endAtWaveIfReached() -> Bool {
    settleEndWave()
    guard let set = endWaveNow, endWaveDue(tile: home.tileWave), let tile = home.tileWave, let title = driver.waveRead, title >= set else { return false }
    // (Paused for the player, or with no text read, the menu is not worked: it is looked at again.)
    guard recogniser.failure == nil, !pauseRequested, !stopRequested, driver.endWaveTriedAt.map({ tile > $0 }) ?? true else { return false }
    driver.endWaveTriedAt = tile
    driver.endWaveTries += 1
    print(timePrefix(stamp()) + paint("Wave \(title): this Dissonant run was to end at wave \(set). It is ended.", .bold, .cyan))
    let ended = surrenderBattle(paused: false, forWave: set)
    if ended.done { return true }
    let why = ended.message ?? "The battle was not seen to end"
    guard driver.endWaveTries >= endWaveTries else {
        print(timePrefix(stamp()) + warning("The battle was not ended at wave \(set), and is tried again on the next wave. \(why)."))
        return false
    }
    print(timePrefix(stamp()) + warning("The battle could not be ended at wave \(set) in \(endWaveTries) tries, and goes on. \(why)."))
    letEndWaveGo()
    recordEvent("endWaveNotDone", ["endWave": set, "tries": endWaveTries, "why": why])
    return false
}
