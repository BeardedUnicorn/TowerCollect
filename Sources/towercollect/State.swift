// The program's state, gathered by who owns it.
//
// Each group below is one object with one owner: a thread, or a lock. The compiler cannot check
// that (the classes are marked unchecked), so the rule is written on each: who may touch it.
// The names the code has always used (`options`, `lastSeen`, `waitingRows`, …) remain, as
// accessors at the foot of this file onto the group that holds each value.

import CoreGraphics
import Foundation
import Synchronization

/// What the run was started with. Written while the program starts, on the main thread, before
/// any other thread exists; only read after that, but for `options` (behind its lock).
final class Settings: @unchecked Sendable {
    /// Whether a reading must also pass the cross-checks between cells. Off with --no-cross-checks.
    var crossChecksEnabled: Bool = true
    /// Whether the wave and the skip counters are held to the reading before. Off with
    /// --no-sequence-checks.
    var sequenceChecksEnabled: Bool = true
    /// Which reader reads the panel: "vote", "match", or "auto" (match, then vote). Set with --reader.
    /// "auto" by default: the matcher reads WAVE INFO in about 0.02 s where the vote takes about
    /// 1.3 s of the recogniser, which the driver's own reads then wait behind (`RecognitionGate`);
    /// the vote still reads whatever the matcher cannot. ("vote" was the default.)
    var readerKind: String = "auto"
    /// The options this run was started with. Set first thing, before anything reads them.
    /// Unlike the rest they change during a run, on the driver thread (the phone's commands, the
    /// speed it sets, a tier it is asked for), while the lanes and the writer read them: behind a
    /// lock, so a reader never copies a String the driver is replacing. Only the driver writes, so
    /// `options.x = y`'s read and write apart lose nothing.
    var options: Options {
        get { heldOptions.withLock { $0 } }
        set { heldOptions.withLock { $0 = newValue } }
    }
    private let heldOptions = Mutex(Options())
    /// Whether the matcher learns from the vote. Off with --no-learning.
    var learningEnabled: Bool = true
    /// Whether what is learned is also written to `learnedPath`. On while capturing; off when old
    /// screenshots are read again, so a re-read never changes what a later capture knows.
    var learningPersists: Bool = false
    /// Where this run writes. Set once, when a capture starts.
    var outDir: String = ""
    /// When --hours says to stop.
    var deadline: Date? = nil
    /// When the script was launched, and how long after that the game was paused.
    var launched: Date = Date()
    /// Which view is in use. Set before the capture starts, and again on the main thread when the
    /// dashboard falls back to the plain log or the program ends; read on every thread, so it is
    /// held atomically.
    var outputView: OutputView {
        get { heldDashboard.load(ordering: .relaxed) ? .dashboard : .plain }
        set { heldDashboard.store(newValue == .dashboard, ordering: .relaxed) }
    }
    private let heldDashboard = Atomic<Bool>(false)
}
let settings = Settings()

/// What the Wave Info reader remembers from one reading to the next. It belongs to whichever
/// thread reads Wave Info screenshots: the Wave Info lane where the tool drives the game, the capture thread otherwise.
final class ReaderMemory: @unchecked Sendable {
    /// The last complete reading: Basic health for settleSuffixCase, and the wave and skip counters
    /// for settleBySequence.
    var lastBasicHealth: Double? = nil
    /// (The counters are nil where the panel does not show them: see `Reading.skipsNotShown`.)
    var lastSeen: (tier: Int, wave: Int, attackSkips: Int?, healthSkips: Int?)? = nil
    /// Waves in a row whose counters would not follow on from `lastSeen`, and the last such wave.
    var sequenceMisses: Int = 0
    var lastSequenceMissWave: Int? = nil
    /// The panel in a screenshot, by whichever reader --reader names.
    /// The last wave a vote reading was announced for.
    var lastVoteSaidWave: Int = -1
    /// Finds the panel and cuts its text into glyphs. Nil when the panel is not showing, or is not
    /// laid out as expected (twelve rows of five cells, the spawn rate and both skip counters or neither, a title).
    /// How many readings each reader gave under --reader auto.
    var readerCounts: (match: Int, vote: Int) = (0, 0)
    /// The battle of the run (the driver's count) that what is remembered here comes from.
    var battle: Int = 1

    /// Takes up the screenshots of `battle`. What was remembered of another battle is let go: its
    /// wave and counters are not where this one's carry on from, and a new battle's wave 1 read
    /// after the last one's wave 6 was "repaired" to 7 (a 1 can be a misread 7).
    func enter(battle: Int) {
        guard battle != self.battle else { return }
        self.battle = battle
        forget()
    }

    /// Lets go of what earlier readings left: the next reading carries on from nothing.
    func forget() {
        lastBasicHealth = nil
        lastSeen = nil
        sequenceMisses = 0
        lastSequenceMissWave = nil
        lastVoteSaidWave = -1
    }
}
let readerMemory = ReaderMemory()

/// What the STATS reader remembers from one reading to the next. It belongs to the thread that
/// reads STATS screenshots: the STATS lane.
final class StatsMemory: @unchecked Sendable {
    /// Enemies in this battle's Total Enemies that are in none of its type rows, and when that
    /// figure may move.
    var statsGap = UntypedGap()
    var statsLooks: Int = 0
    /// The last complete STATS reading, which a new one may not fall below.
    var lastStats: StatsReading? = nil
    /// Where the last complete reading found the title and the rows, for reading them while the
    /// recogniser is failing.
    var statsLayout: StatsLayout? = nil
}
let statsMemory = StatsMemory()

/// The matcher's templates and what it is learning. Shared by both readers and the driver, and
/// guarded by `learningLock`: every change is made with the lock held.
final class Learning: @unchecked Sendable {
    var loadedTemplates: (values: TemplateIndex, title: TemplateIndex)? = nil
    /// The STATS tab's drawings, loaded with the others.
    var statsIndex: TemplateIndex = [:]
    var learned: GlyphTemplates = GlyphTemplates()
    /// What each set is waiting to learn and has been contradicted on.
    var learners: [GlyphSet: GlyphLearner] = [.values: GlyphLearner(), .title: GlyphLearner(), .stats: GlyphLearner()]
    var learnedCount: Int = 0
    /// This run's name in a sighting: a drawing left waiting by one run is confirmed by another.
    let runID: String = ISO8601DateFormatter().string(from: Date())
    /// Times a complete vote read a drawing as one character where the matcher, closely, reads another.
    var disputedCount: Int = 0
    /// Why the learned file as it was found must be kept before anything is saved over it, if it must.
    var learnedFileSuspect: String? = nil
    /// Whether a failure to save the learned drawings has been said.
    var saveFailureSaid: Bool = false
}
let learning = Learning()

/// What is on its way to the files. It belongs to whoever records: the writer lane where
/// the tool drives the game, the capture thread otherwise. Never both in one run.
final class Recording: @unchecked Sendable {
    var lastSignature: String? = nil
    /// The last screenshot, if nothing has made it worth keeping yet: the next reading may (a step keeps the one before it too).
    var previousUnkept: (path: String, image: CGImage?)? = nil
    var count: Int = 0
    var missing: Int = 0
    /// The wave being watched, whether a complete reading of it is written, and the best incomplete
    /// reading of it so far, held back in case a later look reads it completely.
    var watchedWave: (tier: Int, wave: Int)? = nil
    /// The battle that wave was of, as the driver counts them (`RowContext.battle`).
    var watchedBattle: Int? = nil
    var watchedWaveWritten: Bool = false
    var heldIncomplete: Row? = nil
    /// Rows whose reading is settled, oldest first, waiting for their STATS reading.
    var waitingRows: [Row] = []
    /// Visits to STATS that will send nothing more.
    var finishedTrips: Set<Int> = []
    /// The complete STATS readings not yet written with a row, by tier and wave.
    var statsByWave: [String: StatsReading] = [:]
    /// For each of those, the trip it was read on and when its screenshot was taken (to the
    /// millisecond). The trip tells a count of this battle from one a battle before left behind
    /// for the same tier and wave.
    var statsMeta: [String: (trip: Int, at: String)] = [:]
    /// How long the title showed each finished trip's wave, less the time the game stood paused.
    var tripSeconds: [Int: Double] = [:]
    /// How many waves after its own each finished trip covers: those passed over (`WavePass`).
    var tripPassedOver: [Int: Int] = [:]
    /// The last wave passed over in a trip, by the tile.
    var tripPassedLast: [Int: Int] = [:]
    /// When each trip was said to have ended (`tripLasted`): its row waits for its count from then.
    var tripEndedAt: [Int: Date] = [:]
    /// Rows written without their STATS reading because it had not come in time, by trip: the
    /// battle, tier and wave each was written as. A reading that comes later is written as a
    /// `lateStats` line. And whether that has been said this run.
    var rowsWithoutStats: [Int: (battle: Int, tier: Int, wave: Int)] = [:]
    var lateStatsSaid = false
    /// The last count kept that did not read completely, with when it was taken and the wave's
    /// length: the game's own ROUND STATS may say it was right (`confirmLastCount`). A complete
    /// count after it puts it by.
    var unconfirmedCount: (stats: StatsReading, at: String, seconds: Double?)? = nil
    /// Waves still under way when the run ended: their counts were taken part way (`statsAt: "stop"`).
    var stoppedTrips: Set<Int> = []
    /// Which battle of the run the rows being written are of, the wave of the last row, and
    /// how many rows have been written.
    var battlesWritten: Int = 1
    var lastRowWave: Int? = nil
    /// The rows' battle and the driver's when they were last said to differ (`rowBattle`).
    var battlesApartSaid: (row: Int, driver: Int)? = nil
    /// What the last row was of, as the driver said it, and its tier as written.
    var lastRowContext: (context: RowContext, tier: Int?)? = nil
    /// The same for the lines of stats.csv.
    var statsBattle: Int = 1
    var lastStatsWave: Int? = nil
    /// Waves whose STATS reading has been written, and how many of their screenshots were kept
    /// because a row beside the counts went unread (`statsSampleDue`).
    var statsWaves = 0
    var statsKeptUnread = 0
    var rowsWritten: Int = 0
    /// Visits to STATS the driver is still on, and how long each finished one took. A row waits for
    /// its visit to be timed, so the time goes into the row.
    var visitsUnderWay: Set<Int> = []
    var visitSeconds: [Int: Double] = [:]
    /// The STATS reading kept so far for each wave still under way, with its screenshot.
    var tripStats: [Int: (stats: StatsReading, capturedAt: String, name: String, path: String?, crop: CGRect?, image: CGImage?)] = [:]
    /// What the plain log needs to remember between waves.
    var plainPrevious: WaveRecord? = nil
    var plainLastTotal: (wave: Int, total: Double)? = nil
    var plainWaves: Int = 0
}
let recording = Recording()

/// What the thread that works the game keeps: where it clicks, what it last saw, how far it has
/// got. It belongs to that one thread (the capture thread).
final class Driver: @unchecked Sendable {
    var clickMode: ClickMode = .screen
    /// The game window the last look was at: where a background click is meant for.
    var clickWindow: GameWindow? = nil
    /// Background mouse events. An iOS app on the Mac ignores the mouse while it believes it is
    /// inactive, and goes by where in its window an event happened, not where on the screen. So a click
    /// or drag goes out as this sequence, which is what the game was seen to act on (found by listening
    /// to the events its process receives from a tool that could already do this):
    ///
    ///   1. the notice an app gets when it becomes active;
    ///   2. a Command-click at the window's corner, as when a person Command-clicks a window that is
    ///      not in front;
    ///   3. the real events, each built as a window event (so it carries the window's number), marked
    ///      as a touch and as meant for this window, with its position inside the window measured from
    ///      the window's top left, and with Command held: without it a press now and then brought the
    ///      game's window forward, to just under the front app's;
    ///   4. the notice an app gets when it stops being active.
    var backgroundEventNumber: Int = 0
    /// Where the game's window last sat among the others (0 is on top), what the driver had just
    /// done then, and when it last clicked: for saying so when the window comes forward.
    var windowRankSeen: Int? = nil
    var windowsInFrontSeen: Set<Int>? = nil
    var gameWasFrontApp = false
    var lastClickAt: Date? = nil
    /// When the last drag let go of the list (`listSettleSeconds`).
    var lastLiftAt: Date? = nil
    var pausedAfter: Double? = nil
    /// How the pause at a battle's start went: seconds from the speed control's first showing to
    /// a speed of zero read back, how many bursts of clicks it took, and whether zero was read.
    var pauseReport: (seconds: Double, bursts: Int, confirmed: Bool)? = nil
    /// Where the WAVE INFO and STATS tabs were last found, as fractions of the window.
    var tabPlaces: (waveInfo: CGPoint, stats: CGPoint)? = nil
    var escapeHeldSince: Date? = nil
    /// Where the script last left the real pointer, when it is the one moving it.
    var pointerLeftAt: CGPoint? = nil
    /// Looks, and while the screen is not yet as it should be, acts and looks again.
    ///
    /// During the set-up a step that cannot be done ends the run: nothing has been recorded yet and
    /// the message says what to check. Once the capture is running it does not: the step gives nil,
    /// and the loop waits for the game to come back (see `findTheWayBack`).
    var settingUp: Bool = false
    /// Clicks the minus or plus button until the speed reads `target`. The modal must be closed: it
    /// covers the speed control.
    /// How much one click on "+" or "-" changes the speed, once a click has shown it.
    var speedStep: Double? = nil
    /// The game speed the control last showed, as `setSpeed` read it: each wave's row records it
    /// as `gameSpeed`. nil until it has been read.
    var speedSeen: Double? = nil
    /// The wave the driver is on, counted from the set-up's (0), and what the title showed for it.
    var currentTrip: Int = 0
    var lastPanelKey: String? = nil { didSet { titleIsLastBattles = false } }
    /// The title kept is the battle before's: from where the capture counts a battle it starts itself
    /// (`restartBattle`) until that battle's own title is read at its set-up, which is some 45 s by the main menu
    /// (the cards, the perks, the tier). What is said meanwhile carries no title (`titleNow`). Until 2026-12-28
    /// it carried the last battle's: in out/2026-12-28T01-03-02 the Tier 15 battle's perks, its start and
    /// "Buying by upgrade preset Push" were all said at "Tier 7, wave 4700", on the phone too.
    var titleIsLastBattles = false
    /// How many more times the wave's WAVE INFO has been looked at, after a first reading that
    /// was not complete. Two at most.
    var extraLooks: Int = 0
    /// The title shows a new wave: the next trip begins, with its own extra looks to use. (Every
    /// place a wave begins comes here. One of them once left the last wave's count standing, and
    /// the new wave had fewer second looks, or none.)
    ///
    /// `away` is how long the driver had not seen the title when this look showed the new wave, and
    /// `passed` how many waves the tool let by on the way to it (`WavePass`): the tile's word, so no
    /// more of them are counted than the title has jumped.
    func startNextTrip(_ key: String, away: Double = 0, passed: Int = 0) {
        // A title that jumps a wave or more under the driver's eye: the game never showed the
        // ones between (the Wave Skip card). A jump found after a while without reading the wave
        // (an upgrade visit, a perk read, a wave's cycle that ran long) says less: the waves between were skipped or
        // were played while the driver was away, and it cannot tell which. They are counted
        // apart. (They were all counted as skipped, and the count ran ahead of the game's own:
        // 689 to its 680 on 2026-12-03.) A lower wave is a new battle.
        //
        // A trip whose WAVE INFO was not read has no row to say what was before it, so the next
        // trip's row says it, and the wave itself as one not seen: a wave that turned during its
        // film left the gap in no row at all (116 gaps of 43 runs up to 2026-12-22; the 16 waves
        // before 2613 of the run of that day). The counts of the battle and the run have them already.
        let unread = currentTrip > 0 && !tableTaken ? (skipped: tripSkippedBefore, unseen: tripUnseenBefore + 1) : (skipped: 0, unseen: 0)
        tripSkippedBefore = 0
        tripUnseenBefore = 0
        tripPassedBefore = 0
        lastWaveSeconds = nil
        tripPassedThrough = passed > 0 ? spineWave : nil
        if let before = wave, let now = titleWave(key) {
            if now > before + 1 {
                tripPassedBefore = min(passed, now - before - 1)
                wavesPassedOver += tripPassedBefore
                if now - before - 1 == tripPassedBefore {
                    // Every wave between was passed over.
                } else if WaveJump.seen(away: away, speed: options.gameSpeed, interval: options.interval) {
                    tripSkippedBefore = now - before - 1 - tripPassedBefore
                    wavesNotShown += tripSkippedBefore
                    wavesNotShownThisBattle += tripSkippedBefore
                } else {
                    tripUnseenBefore = now - before - 1 - tripPassedBefore
                    wavesUnseen += tripUnseenBefore
                    wavesUnseenThisBattle += tripUnseenBefore
                }
            } else if now < before {
                wavesNotShownThisBattle = 0
                wavesUnseenThisBattle = 0
            }
            if now > before {
                tripSkippedBefore += unread.skipped
                tripUnseenBefore += unread.unseen
            }
        }
        tripsBegun += 1 + tripPassedBefore
        lastTripSeconds = currentTrip > 0 ? tripSeconds() : nil
        tripBeganAt = Date()
        tripHeld = 0
        waveSeenAt = Date()
        stallChecks = 0
        currentTrip += 1
        lastPanelKey = key
        extraLooks = 0
        tableTaken = false
        spineWave = nil
        passedSinceTrip = 0
    }
    /// When the trip under way began, and the seconds of it the game stood paused for the tool
    /// (a visit to the upgrade panel, a perk choice): a wave's length is what is left.
    var tripBeganAt: Date = Date()
    var tripHeld: Double = 0
    /// How long the trip before this one lasted, less the tool's pauses: the last wave's length,
    /// timed whether or not anything watched it end.
    var lastTripSeconds: Double? = nil
    /// Waves the game has shown (each is a trip, but for those passed over), and wave numbers the
    /// title jumped over: in the run, and in the battle under way.
    var tripsBegun: Int = 0
    /// Wave numbers the title jumped over to reach the wave of the trip under way.
    var tripSkippedBefore: Int = 0
    var wavesNotShown: Int = 0
    var wavesNotShownThisBattle: Int = 0
    /// Wave numbers the title was found past when the driver came back to it: skipped by the
    /// game or played unseen (see `startNextTrip`). For the trip under way, the run, the battle.
    var tripUnseenBefore: Int = 0
    var wavesUnseen: Int = 0
    var wavesUnseenThisBattle: Int = 0
    /// Waves the tool let by unfilmed (`WavePass`): on the way to the trip under way, which the
    /// trip before it covers, and in the run.
    var tripPassedBefore: Int = 0
    /// The last of them, by the tile: in the Intro Sprint each is ten waves on from the one before.
    var tripPassedThrough: Int? = nil
    var wavesPassedOver: Int = 0
    /// When a look last showed the title.
    var titleSeenAt: Date = Date()
    /// Everything the tool has paused the game for this run, in seconds.
    var heldInAll: Double = 0
    func held(_ seconds: Double) {
        tripHeld += seconds
        heldInAll += seconds
    }
    /// The game stood paused for the player (the dashboard's p, until u): the wave's length
    /// leaves it out, and the tool's own pauses (`heldInAll`) do not count it.
    func stoodForPlayer(_ seconds: Double) { tripHeld += seconds }
    /// How long the battle's last wave had been showing when the battle was seen to be over: its trip is
    /// finished only as the next battle is set up, after the end box, ROUND STATS and the menus.
    var lastWaveSeconds: Double? = nil
    /// The battle has been seen to be over, the first time.
    func battleSeenOver(at now: Date = Date()) { lastWaveSeconds = lastWaveSeconds ?? tripSeconds(at: now) }
    /// How long the wave under way has been showing, with the game running.
    func tripSeconds(at now: Date = Date()) -> Double { max(0, now.timeIntervalSince(tripBeganAt) - tripHeld) }
    /// Whether a WAVE INFO screenshot has been sent to be read for the wave the driver is on.
    var tableTaken: Bool = false
    /// Whether a WAVE INFO screenshot showing `key` is one to read: the wave the driver is on has
    /// none yet. (Its visit failed, and the tab came up afterwards. The screenshot was once
    /// thrown away because the title had not changed, and the wave was written with no table.)
    func wantsTable(showing key: String) -> Bool { key == lastPanelKey && !tableTaken }
    /// The modal's part of a STATS screenshot, for --save-all. Found when STATS is scrolled into place.
    var statsCropBox: CGRect? = nil
    var titlePlace: TitlePlace? = nil
    /// When the game last showed something the driver knows: the modal, the tile that opens it, or
    /// the speed control. Nil while it does.
    var nothingKnownSince: Date? = nil
    /// A look showed nothing the driver knows. True once that has lasted a minute: the battle
    /// has ended.
    func nothingKnown(at now: Date) -> Bool {
        let since = nothingKnownSince ?? now
        nothingKnownSince = since
        return now.timeIntervalSince(since) >= 60
    }
    /// The capture is carrying on after a pause. The player may have used the game meanwhile
    /// (and under --no-stats it ran on), so what it showed before says nothing now, and the
    /// minute starts again. (It once ran on through the pause: carrying on after more than a
    /// minute could end the run at the first look.)
    /// (So do the ten minutes a battle left for the main menu is waited for: until 2026-12-16 a longer pause
    /// ended the run as it was carried on.)
    func pauseEnded() { nothingKnownSince = nil; battleLeftSince = nil; waveSeenAt = Date() }
    /// A problem that lasts (no window, a capture that fails) is said when it starts and then once a
    /// minute, not on every look.
    var standingProblem: (text: String, saidAt: Date)? = nil
    /// What the last look showed, and the unknown screens already kept as pictures.
    var screenSeen: Screen? = nil
    /// The card swapped in this battle once Demon Mode has fired (CardSwap.swift).
    var cardSwap = CardSwapWatch()
    /// Asked for from the phone, for the next battle the tool starts: its tier (by HOME and the
    /// main menu, not RETRY), and the card preset to take at the main menu on the way.
    var nextTier: Int? = nil
    /// The tier the battle being started was asked for on, once the menu was set to it: held against the battle's
    /// own title at its set-up, and then let go (since 2026-12-24; `options.tier` is nil by then).
    var tierAsked: Int? = nil
    /// The game's speed that battle was asked for with: taken as it is started (`takeSpeedNext`), and until then
    /// the battle in hand goes on at its own (since 2026-12-24).
    var nextSpeed: Double? = nil
    /// What kind that battle is to be, where a start said it: a usual battle, or a Dissonant run without a tab
    /// ("keep": the tab the game has). Taken as it is started (`takeKindNext`). Until 2026-12-24 it was written
    /// into `options.dissonant` at once, which also says what the farm in hand is (`farmInHand`): a Dissonant run
    /// queued behind a usual battle, and then a tournament, left a Dissonant farm to go back to.
    var nextKind: NextKind? = nil
    /// The upgrade preset of the battle asked for after the one in hand (`takePresetNext`).
    var nextPreset: String? = nil
    /// Why the next battle was not started, where `restartBattle` gave up: said as the run stops for it.
    var restartFailure: String? = nil
    enum NextKind: Equatable, Sendable {
        case usual
        /// The tab it goes without, and the wave it is to be ended at, if any.
        case dissonant(String, endWave: Int? = nil)
        var tab: String? { if case .dissonant(let tab, _) = self { return tab } else { return nil } }
        var endWave: Int? { if case .dissonant(_, let wave) = self { return wave } else { return nil } }
    }
    var nextCards: String? = nil
    /// The Workshop preset to take at the main menu on the way, as the cards are (WorkshopPresets.swift).
    var nextWorkshop: String? = nil
    /// What kind of battle the one in hand is, when the tool started it (`pauseAtOnce`); unknown for
    /// one it only met. The upgrades go by it until an export of the battle says (`UpgradeState.kind`).
    var battleKind = BattleKind.unknown
    /// A start asked for with the battle in hand to be ended first (--start-when now): the battle
    /// found at the start is ended once it is set up, and the one asked for started.
    var endForStart = false
    /// The battle in hand has been ended by the tool (`surrenderBattle`): what comes after it may be
    /// started from the main menu too, and a pause it was ended in is over. Until the next battle.
    var endedByTool = false
    /// End battle was pressed: the game goes to its main menu and the run stops, auto-restart or not
    /// (the player's choice of 2026-12-16). Until the next battle, or a start asked for after it.
    var stopAfterBattle = false
    /// The wave the battle in hand is ended at, a Dissonant run's alone (EndWave.swift); how often that was tried, and
    /// the tile's wave at the last try; the wave it has been ended for; and one that waits to be known for this battle's.
    var endWave: Int? = nil
    var endWaveTries = 0
    var endWaveTriedAt: Int? = nil
    var endedForWave: Int? = nil
    var endWaveBefore: EndWaveBefore? = nil
    /// Since when the main menu has shown with the battle still in hand (RESUME BATTLE).
    var battleLeftSince: Date? = nil
    /// The speed could not be set after the Mac slept, for want of a picture: it is set when there is one.
    var speedOwed = false
    /// A tournament asked for after the battle in hand: the most gems a ticket may cost (0: the
    /// free ticket only). And the farm it breaks into, started again once the tournament has ended.
    var nextTournament: Int? = nil
    var farmAfterTournament: Farm? = nil

    /// A farm the tool started: its tier, and its Dissonant tab when it was a Dissonant run.
    struct Farm: Equatable, Sendable {
        var tier: Int?
        var dissonant: String?
        /// The wave that run was to be ended at: one cut short for a tournament is made again as it was asked for.
        var endWave: Int? = nil
        /// No farm was broken into, nor one asked for: the tournament was entered from the main
        /// menu, and a farm comes after it only while auto-restart is on.
        var onlyWithRestart = false
    }
    var unknownSaved: Set<String> = []
    /// When the title last showed a new wave, and how many times since the driver has closed
    /// the modal to see whether the battle is over behind it (see `StallWatch`).
    var waveSeenAt: Date = Date()
    var stallChecks: Int = 0
    /// Which battle of the run this is: more than one with --auto-restart.
    var battles: Int = 1
    /// Looks in a row that showed the main menu.
    var menuLooks: Int = 0
    /// The wave the title last showed.
    var wave: Int? { lastPanelKey.flatMap { firstMatch(#"Wave(\d+)$"#, in: $0) }.flatMap { Int($0[1]) } }
    /// That wave, for what is written down of the battle in hand: none while the title is the battle before's.
    var waveRead: Int? { titleIsLastBattles ? nil : wave }
    /// In a lean battle (Collection.swift): the wave the tile showed when a wave was last let by since
    /// the last film, and how many were. `waveNow` is the wave the game is on, as far as is known: what
    /// the run decides by (the perk bar, an export's, the upgrades, gems) goes by it, and the trips by `wave`.
    var spineWave: Int? = nil
    var passedSinceTrip = 0
    var waveNow: Int? { spineWave.map { max($0, wave ?? 0) } ?? wave }
    /// The waves shown so far, those let by since the last film among them.
    var shownNow: Int { tripsBegun + passedSinceTrip }
    /// The gems taken, and when to look for the next (--gems).
    var gems = GemWatch()
    /// The in-run upgrades: levels, the preset, what has been bought (--upgrades).
    var upgrades: UpgradeState? = nil
    /// Whether upgrades are bought. Off (the phone's switch), the presets and the levels are
    /// kept as they are and nothing is bought until it is on again.
    var buying = true
    /// The upgrade preset last asked for from the phone, for when what buying needs is read.
    var presetAsked: String? = nil
    /// The battle's perks: the bar that says when one was taken, and the list that names them.
    var perks = PerkWatch()
    /// The upgrades whose info pop-up has been kept as a picture this run (by name).
    var upgradeInfoKept: Set<String> = []
    /// Whether the battle is a tournament, and what its heat has been read as (Tournament.swift).
    var tournament = TournamentWatch()
    /// What a wave's row is to say of the battle (Pipeline.swift), as the driver knows it now.
    var rowContext: RowContext {
        RowContext(tournament: tournament.isTournament, tournamentTier: tournament.tier.flatMap { Int($0.prefix { $0.isNumber }) }, gameSpeed: speedSeen,
                   coinMultiplier: coinMultiplier.value, battle: battles, begunAfterEnd: battleAfterEnd == battles, lean: collection.mode == .lean)
    }
    /// The last battle counted after the end of the one before it was seen (`restartBattle`).
    var battleAfterEnd: Int? = nil
    /// The battle's totals as STATS last had them (RunningTotals.swift): each film's letters, and
    /// ROUND STATS', are held to them.
    var totals = RunningTotals()
    /// The coin multiplier the battle screen shows, as read this battle (CoinBonuses.swift).
    var coinMultiplier = CoinMultiplierWatch()
    /// Set when All Coins Bonuses would not open or close: it is not tried again this run.
    var coinBonusesGivenUp = false
    /// The tower's stats as the upgrade cards have shown them this battle (TowerStats.swift).
    var towerStats = TowerStatsLog()
    /// The wave Health's info pop-up was last read at this battle, and the upgrades whose info was
    /// read in the visit under way (UpgradeInfoPopUp.swift, `readScheduledInfo`).
    var healthInfoWave: Int? = nil
    var infoReadThisVisit: Set<String> = []
    /// Where each tab's cards stand in its list, as the last film of it saw (UpgradeFilm.swift),
    /// and the tabs filmed in the visit under way.
    var upgradeMaps: [UpgradeTab: UpgradeListMap] = [:]
    var upgradeTabsFilmed: Set<UpgradeTab> = []
    /// Second Wind and Demon Mode: their counts, and whether Demon Mode is due (DemonMode.swift).
    var demon = DemonWatch()
    /// Nuke's button, once Demon Mode is over (NukeWatch.swift).
    var nuke = NukeWatch()
    /// Missile Barrage's button, at a boss whose hit would end the tower (MissileBarrage.swift).
    var barrage = BarrageWatch()
    /// What the game's export last said of the life saves (LifeSaves.swift). The account's, not a battle's.
    var lifeSaves: LifeSaves? = nil
    /// Set when ROUND STATS would not open or close at a battle's end: it is not tried again this run.
    var roundStatsGivenUp = false
    /// When the search for the Total Enemies section last failed during the run.
    var statsSearchFailedAt: Date? = nil
    /// Set once a capture has somewhere to write, so a failure knows there may be readings to save.
    var capturing: Bool = false
}
let driver = Driver()

// MARK: - The names the code uses

var crossChecksEnabled: Bool { get { settings.crossChecksEnabled } set { settings.crossChecksEnabled = newValue } }
var sequenceChecksEnabled: Bool { get { settings.sequenceChecksEnabled } set { settings.sequenceChecksEnabled = newValue } }
var readerKind: String { get { settings.readerKind } set { settings.readerKind = newValue } }
var options: Options { get { settings.options } set { settings.options = newValue } }
var learningEnabled: Bool { get { settings.learningEnabled } set { settings.learningEnabled = newValue } }
var learningPersists: Bool { get { settings.learningPersists } set { settings.learningPersists = newValue } }
var outDir: String { get { settings.outDir } set { settings.outDir = newValue } }
var deadline: Date? { get { settings.deadline } set { settings.deadline = newValue } }
var launched: Date { get { settings.launched } set { settings.launched = newValue } }
var outputView: OutputView { get { settings.outputView } set { settings.outputView = newValue } }
var lastBasicHealth: Double? { get { readerMemory.lastBasicHealth } set { readerMemory.lastBasicHealth = newValue } }
var lastSeen: (tier: Int, wave: Int, attackSkips: Int?, healthSkips: Int?)? { get { readerMemory.lastSeen } set { readerMemory.lastSeen = newValue } }
var sequenceMisses: Int { get { readerMemory.sequenceMisses } set { readerMemory.sequenceMisses = newValue } }
var lastSequenceMissWave: Int? { get { readerMemory.lastSequenceMissWave } set { readerMemory.lastSequenceMissWave = newValue } }
var lastVoteSaidWave: Int { get { readerMemory.lastVoteSaidWave } set { readerMemory.lastVoteSaidWave = newValue } }
/// Why the last screenshot could not be cut into glyphs, for TOWER_MATCH_DEBUG. Each thread has
/// its own: the driver cuts screenshots as well as the Wave Info lane, and the one's reason is
/// not the other's.
var matchFailure: String {
    get { Thread.current.threadDictionary["matchFailure"] as? String ?? "" }
    set { Thread.current.threadDictionary["matchFailure"] = newValue }
}
var readerCounts: (match: Int, vote: Int) { get { readerMemory.readerCounts } set { readerMemory.readerCounts = newValue } }
var statsGap: UntypedGap { get { statsMemory.statsGap } set { statsMemory.statsGap = newValue } }
var statsLooks: Int { get { statsMemory.statsLooks } set { statsMemory.statsLooks = newValue } }
var lastStats: StatsReading? { get { statsMemory.lastStats } set { statsMemory.lastStats = newValue } }
var statsLayout: StatsLayout? { get { statsMemory.statsLayout } set { statsMemory.statsLayout = newValue } }
var loadedTemplates: (values: TemplateIndex, title: TemplateIndex)? { get { learning.loadedTemplates } set { learning.loadedTemplates = newValue } }
/// (Read and set with the lock held, like the rest of what is learned: the driver loads the
/// templates on its own thread while the STATS lane reads with them.)
var statsIndex: TemplateIndex {
    get { learningLock.lock(); defer { learningLock.unlock() }; return learning.statsIndex }
    set { learningLock.lock(); defer { learningLock.unlock() }; learning.statsIndex = newValue }
}
var learned: GlyphTemplates { get { learning.learned } set { learning.learned = newValue } }
var learnedCount: Int { get { learning.learnedCount } set { learning.learnedCount = newValue } }
var lastSignature: String? { get { recording.lastSignature } set { recording.lastSignature = newValue } }
var previousUnkept: (path: String, image: CGImage?)? { get { recording.previousUnkept } set { recording.previousUnkept = newValue } }
var count: Int { get { recording.count } set { recording.count = newValue } }
var missing: Int { get { recording.missing } set { recording.missing = newValue } }
var watchedWave: (tier: Int, wave: Int)? { get { recording.watchedWave } set { recording.watchedWave = newValue } }
var watchedBattle: Int? { get { recording.watchedBattle } set { recording.watchedBattle = newValue } }
var watchedWaveWritten: Bool { get { recording.watchedWaveWritten } set { recording.watchedWaveWritten = newValue } }
var heldIncomplete: Row? { get { recording.heldIncomplete } set { recording.heldIncomplete = newValue } }
var waitingRows: [Row] { get { recording.waitingRows } set { recording.waitingRows = newValue } }
var finishedTrips: Set<Int> { get { recording.finishedTrips } set { recording.finishedTrips = newValue } }
var statsByWave: [String: StatsReading] { get { recording.statsByWave } set { recording.statsByWave = newValue } }
var statsMeta: [String: (trip: Int, at: String)] { get { recording.statsMeta } set { recording.statsMeta = newValue } }
var tripSeconds: [Int: Double] { get { recording.tripSeconds } set { recording.tripSeconds = newValue } }
var tripPassedLast: [Int: Int] { get { recording.tripPassedLast } set { recording.tripPassedLast = newValue } }
var tripPassedOver: [Int: Int] { get { recording.tripPassedOver } set { recording.tripPassedOver = newValue } }
var tripEndedAt: [Int: Date] { get { recording.tripEndedAt } set { recording.tripEndedAt = newValue } }
var rowsWithoutStats: [Int: (battle: Int, tier: Int, wave: Int)] { get { recording.rowsWithoutStats } set { recording.rowsWithoutStats = newValue } }
var lateStatsSaid: Bool { get { recording.lateStatsSaid } set { recording.lateStatsSaid = newValue } }
var unconfirmedCount: (stats: StatsReading, at: String, seconds: Double?)? { get { recording.unconfirmedCount } set { recording.unconfirmedCount = newValue } }
var stoppedTrips: Set<Int> { get { recording.stoppedTrips } set { recording.stoppedTrips = newValue } }
var battlesWritten: Int { get { recording.battlesWritten } set { recording.battlesWritten = newValue } }
var lastRowWave: Int? { get { recording.lastRowWave } set { recording.lastRowWave = newValue } }
var battlesApartSaid: (row: Int, driver: Int)? { get { recording.battlesApartSaid } set { recording.battlesApartSaid = newValue } }
var lastRowContext: (context: RowContext, tier: Int?)? { get { recording.lastRowContext } set { recording.lastRowContext = newValue } }
var statsBattle: Int { get { recording.statsBattle } set { recording.statsBattle = newValue } }
var lastStatsWave: Int? { get { recording.lastStatsWave } set { recording.lastStatsWave = newValue } }
var statsWaves: Int { get { recording.statsWaves } set { recording.statsWaves = newValue } }
var statsKeptUnread: Int { get { recording.statsKeptUnread } set { recording.statsKeptUnread = newValue } }
var rowsWritten: Int { get { recording.rowsWritten } set { recording.rowsWritten = newValue } }
var visitsUnderWay: Set<Int> { get { recording.visitsUnderWay } set { recording.visitsUnderWay = newValue } }
var visitSeconds: [Int: Double] { get { recording.visitSeconds } set { recording.visitSeconds = newValue } }
var tripStats: [Int: (stats: StatsReading, capturedAt: String, name: String, path: String?, crop: CGRect?, image: CGImage?)] { get { recording.tripStats } set { recording.tripStats = newValue } }
var plainPrevious: WaveRecord? { get { recording.plainPrevious } set { recording.plainPrevious = newValue } }
var plainLastTotal: (wave: Int, total: Double)? { get { recording.plainLastTotal } set { recording.plainLastTotal = newValue } }
var plainWaves: Int { get { recording.plainWaves } set { recording.plainWaves = newValue } }
var clickMode: ClickMode { get { driver.clickMode } set { driver.clickMode = newValue } }
var clickWindow: GameWindow? { get { driver.clickWindow } set { driver.clickWindow = newValue } }
var backgroundEventNumber: Int { get { driver.backgroundEventNumber } set { driver.backgroundEventNumber = newValue } }
var windowRankSeen: Int? { get { driver.windowRankSeen } set { driver.windowRankSeen = newValue } }
var windowsInFrontSeen: Set<Int>? { get { driver.windowsInFrontSeen } set { driver.windowsInFrontSeen = newValue } }
var gameWasFrontApp: Bool { get { driver.gameWasFrontApp } set { driver.gameWasFrontApp = newValue } }
var lastClickAt: Date? { get { driver.lastClickAt } set { driver.lastClickAt = newValue } }
var lastLiftAt: Date? { get { driver.lastLiftAt } set { driver.lastLiftAt = newValue } }
var pausedAfter: Double? { get { driver.pausedAfter } set { driver.pausedAfter = newValue } }
var tabPlaces: (waveInfo: CGPoint, stats: CGPoint)? { get { driver.tabPlaces } set { driver.tabPlaces = newValue } }
var escapeHeldSince: Date? { get { driver.escapeHeldSince } set { driver.escapeHeldSince = newValue } }
var pointerLeftAt: CGPoint? { get { driver.pointerLeftAt } set { driver.pointerLeftAt = newValue } }
var settingUp: Bool { get { driver.settingUp } set { driver.settingUp = newValue } }
var speedStep: Double? { get { driver.speedStep } set { driver.speedStep = newValue } }
var currentTrip: Int { get { driver.currentTrip } set { driver.currentTrip = newValue } }
var lastPanelKey: String? { get { driver.lastPanelKey } set { driver.lastPanelKey = newValue } }
var statsCropBox: CGRect? { get { driver.statsCropBox } set { driver.statsCropBox = newValue } }
var titlePlace: TitlePlace? { get { driver.titlePlace } set { driver.titlePlace = newValue } }
var nothingKnownSince: Date? { get { driver.nothingKnownSince } set { driver.nothingKnownSince = newValue } }
var standingProblem: (text: String, saidAt: Date)? { get { driver.standingProblem } set { driver.standingProblem = newValue } }
var statsSearchFailedAt: Date? { get { driver.statsSearchFailedAt } set { driver.statsSearchFailedAt = newValue } }
var capturing: Bool { get { driver.capturing } set { driver.capturing = newValue } }
