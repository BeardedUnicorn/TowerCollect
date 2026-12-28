// How much a battle is filmed: every wave (full), or only what the run's decisions need and a film
// every so many waves (lean). TowerCollect began to feed TheTowerSDK and the coach the game as it
// is, wave by wave; but a tier farmed for days adds little to what is recorded of it already, and
// each wave's film (open the modal, film STATS, WAVE INFO, fling, close: six seconds of a wave of
// six and a half at x6) loads the text recognition whose hangs restart the tool.
//
// - **full**: as it has been since 2026-12-05: STATS filmed and WAVE INFO read every wave.
// - **lean**: the battle screen is watched as ever (the health bar every frame, the cash, gems, the
//   perk bar, the end), and everything decided from it is decided as before: upgrades bought,
//   gems taken, perks read and chosen, the speed raised, the battle's end and RETRY. The modal is
//   opened for a full film every `--sample-every` waves (50), at the battle's first waves, when the
//   tile goes down (a new battle) or jumps, and every wave while Demon Mode waits for Second Wind
//   (whose count only the film reads). The film's row stands for the waves let by since
//   (`wavesPassedOver`, schema 4): its count and its cash are as the last of them ended.
// - **auto** (the default): full while this kind of battle (the tier, farm or tournament, on this
//   game build) has fewer than `--coverage` (3) battles recorded at full cadence with 300 rows or
//   more under out/, and always for a tournament; lean after. A new game build starts full again.
//
// `--collect full` (or `--every-wave`) forces full; `--collect lean` forces lean. The phone and the
// Mac app change it while a run goes (`setCollection`). Each battle's choice, and each change, is a
// `collectMode` event; run.json says what was asked.

import Foundation
import Synchronization

enum CollectMode: String, Sendable, Equatable {
    case full, lean
}

/// What is asked (auto, full or lean), what is done for the battle in hand and why, and when the
/// next lean film is due.
struct CollectionState: Sendable, Equatable {
    var asked = "auto"
    var mode: CollectMode = .full
    var why = "Every wave, until the battle is known"
    /// The battle the mode was decided for (`driver.battles`), and with what was known then.
    var decidedFor: Int? = nil
    var decidedWith: String? = nil
    /// The tile's wave at or after which the next lean film is made.
    var nextFilm: Int? = nil
}

/// The driver's alone (read and written between its steps, and by the phone's commands it does).
nonisolated(unsafe) var collection = CollectionState()

/// The battles recorded at full cadence, by kind, once they have been counted (off the driver).
let coverageCounted = Mutex<[CoverageKey: Int]?>(nil)

/// A kind of battle: its tier, farm or tournament, and the game's build.
struct CoverageKey: Hashable, Sendable {
    var tier: Int
    var tournament: Bool
    var build: Int?
}

/// The battles of each kind recorded at full cadence: `rows` or more rows, in a folder that did not
/// collect lean. The folder being captured is not among them.
func coverage(of digests: [FolderDigest], rows: Int = 300) -> [CoverageKey: Int] {
    var counted: [CoverageKey: Int] = [:]
    for digest in digests where digest.collect != CollectMode.lean.rawValue {
        for battle in digest.battles where battle.rows >= rows {
            counted[CoverageKey(tier: battle.tier, tournament: battle.tournament, build: digest.gameVersion), default: 0] += 1
        }
    }
    return counted
}

/// Counts the battles recorded under out/, off the driver: until it is done, auto collects full.
func countCoverage(root: String, live: String) {
    DispatchQueue.global(qos: .utility).async {
        let counted = coverage(of: folderDigests(under: root, except: live))
        coverageCounted.withLock { $0 = counted }
    }
}

/// Full or lean, and why, for a battle of `key` (nil while its tier is not known).
func collectMode(asked: String, key: CoverageKey?, coverage: [CoverageKey: Int]?, enough: Int, every: Int) -> (CollectMode, String) {
    let lean = "Lean: a full film every \(every) waves, and what the capture decides by on the battle screen"
    switch asked {
    case "full": return (.full, "Every wave (asked for)")
    case "lean": return (.lean, lean + " (asked for)")
    default: break
    }
    guard let key = key else { return (.full, "Every wave, until the battle's tier is known") }
    if key.tournament { return (.full, "Every wave: a tournament") }
    guard let coverage = coverage else { return (.full, "Every wave, while the battles recorded are counted") }
    // No export read yet (or none can be): the build is not known, and the newest build recorded for
    // this kind stands for it. Counted against no build, every battle would be filmed in full.
    var counted = key, guessed = false
    if key.build == nil, let newest = coverage.keys.filter({ $0.tier == key.tier && $0.tournament == key.tournament }).compactMap(\.build).max() {
        counted.build = newest
        guessed = true
    }
    let have = coverage[counted] ?? 0
    let kind = "Tier \(counted.tier)" + (counted.build.map { guessed ? ", build \($0) (the newest recorded: no export has said)" : ", build \($0)" } ?? "")
    if have < enough { return (.full, "Every wave: \(kind) has \(have) of \(enough) battles recorded in full") }
    return (.lean, "\(lean): \(kind) has \(have) battles recorded in full")
}

/// The battle in hand's kind, as far as it is known: the title's tier, a tournament, the export's build.
///
/// A battle the capture has just started on a tier it picked has no title of its own until its set-up is done,
/// and the title kept is the battle before's: the tier picked stands for it (`driver.tierAsked`, which the
/// set-up lets go as it reads the title). Until 2026-12-28 the last battle's tier did: the queue says how a
/// battle is filmed as it starts, and in out/2026-12-28T01-03-02 a Tier 15 battle began lean on "Tier 7 has 11
/// battles recorded in full", and the Tier 7 farm after it on "Every wave: Tier 15 has 0 of 3", each put right
/// some 45 s later at the first reading. Nothing was lost in those two: a lean battle films its first waves.
func battleKey() -> CoverageKey? {
    guard let tier = driver.tierAsked ?? titleTierWave(lastPanelKey).tier else { return nil }
    return CoverageKey(tier: tier, tournament: driver.tournament.isTournament, build: gameBuild)
}

/// The game's build, from the last export read (run.json has it too).
nonisolated(unsafe) var gameBuild: Int? = nil

/// Decides the battle's mode when it has not been (a new battle), or what it was decided with has
/// changed (the tier read, a tournament seen, the coverage counted), or `force`d (the phone asked).
func decideCollection(force: Bool = false) {
    let key = battleKey()
    let counted = coverageCounted.withLock { $0 }
    let with = "\(key.map { "\($0.tier) \($0.tournament) \($0.build ?? 0)" } ?? "none") \(counted != nil) \(collection.asked)"
    guard force || collection.decidedFor != driver.battles || collection.decidedWith != with else { return }
    let before = collection.mode
    let (mode, why) = collectMode(asked: collection.asked, key: key, coverage: counted, enough: options.coverageBattles, every: options.sampleEvery)
    let firstForBattle = collection.decidedFor != driver.battles
    collection.decidedFor = driver.battles
    collection.decidedWith = with
    collection.mode = mode
    collection.why = why
    // A new battle's first waves are filmed (`leanFilmDue`), and the samples counted from there.
    if firstForBattle { collection.nextFilm = nil }
    remoteFacts.withLock { $0.collect = mode.rawValue; $0.collectWhy = why; $0.collectAsked = collection.asked }
    onMain { dashboardModel.collectNote = mode == .lean ? "lean · film every \(options.sampleEvery)" : nil }
    guard firstForBattle || mode != before || force else { return }
    print(timePrefix(stamp()) + paint(why, .dim))
    var fields: [String: Any] = ["mode": mode.rawValue, "why": why, "asked": collection.asked, "sampleEvery": options.sampleEvery]
    if let key = key, let have = counted?[key] { fields["coverage"] = have }
    recordEvent("collectMode", fields)
}

/// Whether a lean battle films the wave the tile has turned to: a sample is due, the battle has just
/// begun or gone lower (a new one), the tile jumped (a misread, or a long time away), or Demon Mode
/// waits for Second Wind (only the film reads its count).
func leanFilmDue(tile: Int) -> Bool {
    guard let filmed = driver.wave, driver.tripsBegun >= 3 else { return true }
    let now = driver.waveNow ?? filmed
    if tile < filmed || tile > now + 10 { return true }
    if options.demonOnSecondWind, !driver.demon.isOff, driver.demon.taps == 0 { return true }
    // Tapped, and the count has yet to say so: a card swap waits for it, and so does Nuke's watch, which goes by
    // the count of Second Wind (`nukeWatchOn`). (Filmed on only for a swap until 2026-12-27: with Second Wind seen
    // on the bar and Demon Mode tapped in one wave, the next film was fifty waves on, and Nuke was not watched for.)
    if driver.demon.tapUnconfirmed != nil { return true }
    if let next = collection.nextFilm, tile >= next { return true }
    if collection.nextFilm == nil { return true }
    return false
}

/// A wave let by in a lean battle: the trip under way stands for it (its row says so), and what is
/// read once a wave at home (the strip, the perk bar) is read for it.
func letLeanWaveBy(_ tile: Int) {
    home.passed = tile
    driver.spineWave = tile
    driver.passedSinceTrip += 1
    home.stripDue = true
    home.stripReadAgain = 0
    home.barDue = true
    // The battle goes on: the dashboard's (and the phone's) quiet clock goes by the waves the game
    // turns to, not only the waves filmed.
    driver.waveSeenAt = Date()
    onMain { dashboardModel.waveLetBy(tile) }
    timings.add("home: a wave let by (lean)", 0)
}
