// Reading, apart from driving.
//
// Where the tool drives the game one thread works it: it screenshots and clicks, and reads only
// what it acts on. Every screenshot it wants read goes to one of two lanes here, and what they
// read goes to a third, which writes it:
//
//   driver ──► Wave Info lane ──┐
//      └─────► STATS lane ──────┴──► writer ──► readings.csv, readings.jsonl, stats.csv, the log, the dashboard
//
// Each wave, as it turns, the driver films STATS (Home.swift): the frames it holds on Total
// Enemies, Utility and the survival sections go to the STATS lane, and the whole film to the sweep
// lane (StatsSections.swift); then one screenshot of WAVE INFO goes to the Wave Info lane. The
// writer keeps the Total Enemies frame that read completely: the count as the wave ended. (Until
// 2026-12-05 the driver stayed on STATS and sent a screenshot of it on every look.)
//
// Each lane is one thread doing its jobs in the order they were given. The order matters: a
// reading is checked against the one before it (the wave only goes up, a count never falls), and
// a drawing is learned from two sightings. The two lanes share nothing but learning, which
// has its own lock (learningLock), so they run side by side.
//
// A slow reading (a vote, a STATS tab that will not add up) therefore costs the game nothing: the
// driver is already taking the next screenshot. The lanes fall behind and catch up.

import AppKit
import CoreGraphics
import Foundation
import Synchronization

/// A thread that does jobs one at a time, in the order they were given.
final class Lane: @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [@Sendable () -> Void] = []
    private var busy = false

    /// `priority` is the lane's turn at the recogniser (`RecognitionGate`): a lane's, unless it
    /// reads what the driver acts on soon (the cash and coins).
    init(_ name: String, priority: RecognitionPriority = .lane) {
        let thread = Thread { [unowned self] in
            RecognitionPriority.mark(priority)
            self.run()
        }
        thread.name = name
        // The readers ran on the capture thread before, with room to spare.
        thread.stackSize = 16 << 20
        thread.start()
    }

    func async(_ job: @escaping @Sendable () -> Void) {
        condition.lock()
        jobs.append(job)
        condition.signal()
        condition.unlock()
    }

    /// Jobs given and not yet finished.
    var waiting: Int {
        condition.lock()
        defer { condition.unlock() }
        return jobs.count + (busy ? 1 : 0)
    }

    /// Waits until every job given so far is done.
    func drain() {
        condition.lock()
        while !jobs.isEmpty || busy { condition.wait() }
        condition.unlock()
    }

    /// Waits until every job given so far is done, unless `givingUp` says, when asked (each
    /// second), that the job under way will not finish: a request hung in the recogniser. Whether
    /// every job was done.
    @discardableResult
    func drain(unless givingUp: () -> Bool) -> Bool {
        while true {
            condition.lock()
            let done = jobs.isEmpty && !busy
            if !done { condition.wait(until: Date().addingTimeInterval(1)) }
            let doneNow = jobs.isEmpty && !busy
            condition.unlock()
            if doneNow { return true }
            // (Asked with the lane's lock let go: the gate has a lock of its own.)
            if givingUp() { return false }
        }
    }

    private func run() {
        while true {
            condition.lock()
            while jobs.isEmpty { condition.wait() }
            let job = jobs.removeFirst()
            busy = true
            condition.unlock()
            // This thread never ends, so nothing the system autoreleased for a job (the
            // recogniser's objects, a picture being written) would ever be let go without this.
            autoreleasepool { job() }
            condition.lock()
            busy = false
            condition.broadcast()
            condition.unlock()
        }
    }
}

/// Which of a wave's STATS screenshots are still worth reading when the lane gets to them.
///
/// The driver sends one on every look, sixteen or so a wave, and only the last that reads
/// completely is kept. A lane that keeps up reads each as it comes, and every one is then the
/// newest. A lane that is behind (a Mac that has slowed: 2026-12-03, each read 25 times its
/// usual length, the lane seven minutes behind and the rows written without counts) reads only
/// the newest two of each wave: two, because a count that moved is taken when two looks agree
/// (`UntypedGap`).
final class StatsQueue: @unchecked Sendable {
    static let kept = 2
    private let lock = NSLock()
    private var newest: [Int: Int] = [:]

    /// A screenshot of `trip` is queued. Gives its number among the trip's.
    func queued(trip: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let number = (newest[trip] ?? 0) + 1
        newest[trip] = number
        // Trips long past are let go.
        if newest.count > 400 { newest = newest.filter { $0.key > trip - 200 } }
        return number
    }

    /// Whether the trip's screenshot `number` is among its newest `kept`.
    func worthReading(_ number: Int, trip: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return number > (newest[trip] ?? number) - StatsQueue.kept
    }
}

/// A screenshot of the WAVE INFO tab for the Wave Info lane. `trip` numbers the wave as the
/// driver counts them; the STATS screenshots taken during that wave carry the same number.
struct WaveJob: Sendable {
    /// Where the screenshot is kept if it is kept. The file is there already only when `image` is nil.
    var path: String
    var capturedAt: String
    var trip: Int?
    /// The screenshot, in memory.
    var image: CGImage? = nil
    /// The title the driver read off this screenshot by its pixels ("Tier7-Wave691"), when it did.
    var title: String? = nil
    /// Wave numbers the title jumped over to reach this wave, and those it was found past when
    /// the driver came back to it.
    var skippedBefore: Int? = nil
    var unseenBefore: Int? = nil
    /// The battle of the run it was taken in (`driver.battles`): --auto-restart starts several.
    var battle: Int = 1
    /// What the driver knew of the battle when it took the screenshot: a tournament, the speed.
    var context = RowContext()
}

/// What a wave's row says of the battle it was read in, beyond what its panel shows, so that a
/// row is read alone: whether the battle is a tournament, and the game speed the control last
/// showed. Taken by the driver with the screenshot (`Driver.rowContext`).
struct RowContext: Sendable {
    var tournament = false
    /// The tournament's own tier ("5+" on the tile), while one is in hand.
    var tournamentTier: Int? = nil
    var gameSpeed: Double? = nil
    /// The coin multiplier the battle screen showed this battle (CoinBonuses.swift).
    var coinMultiplier: Double? = nil
    /// The battle of the run as the driver counts it (`driver.battles`). A row counts its own, by
    /// its panel's wave, and says the driver's beside it where the two differ (`rowBattle`).
    var battle: Int? = nil
    /// The driver counted that battle after it saw the one before it end (`restartBattle`), and not
    /// from a lower title, which may be one misread.
    var begunAfterEnd = false
    /// Filmed in a lean battle (Collection.swift): its trip ends only at the next film, many waves on.
    var lean = false
}

/// A screenshot of the STATS tab for the STATS lane.
struct StatsJob: Sendable {
    var path: String
    var capturedAt: String
    /// The file's name, as stats.csv gives it.
    var name: String
    var trip: Int
    /// The modal's part of the screenshot, for --save-all.
    var crop: CGRect?
    /// The screenshot, in memory. The file at `path` is there already only when this is nil.
    var image: CGImage? = nil
    /// How many drags the driver had made when it took the screenshot (`StatsMoment`). Nil when
    /// the list may still have been coasting after the last drag (`listSettled`), and outside a capture.
    var moves: Int? = nil
    /// Taken by the film just after the wave turned (Home.swift): the count as the trip's wave
    /// ended. Its title shows the next wave; it is put down as the trip's own.
    var endOfWave: Bool = false
    /// The wave that ended, as the driver's title said it: what the count is put down as when the
    /// WAVE INFO reading did not settle the trip's wave.
    var endedWave: (tier: Int, wave: Int)? = nil
    /// The wave the film was made for, as the modal's title said it as the wave turned: what the
    /// title on an end-of-wave screenshot is held to. (It was held to the trip's own wave, which
    /// the film is past by a wave at least, by many in a lean battle or after a Wave Skip: its
    /// title was then taken as misread and the count could not be checked, 101 of 149 waves of the
    /// lean run of 2026-12-14 01:04.)
    var filmWave: (tier: Int, wave: Int)? = nil
}

/// Whether a wave's WAVE INFO is looked at again when its reading is incomplete. A second look
/// reads a panel the first look caught mid-change, but costs a modal opened between two waves: if
/// the wave turns while it is open, the wave that ended is never filmed, and its STATS count is
/// lost. On 2026-12-17 (out/2026-12-17T14-55-22) every reading was incomplete for a footer the
/// readers did not know, the looks went on all battle, and 50 of 210 waves lost their counts so.
/// Once `incompleteAtMost` waves running have had no complete reading, no more are asked for
/// until one does, or a new battle begins.
struct SecondLooks: Sendable {
    static let incompleteAtMost = 3
    /// The trip last read, and whether any of its readings was complete.
    private var trip: Int? = nil
    private var tripComplete = false
    private var battle: Int? = nil
    /// Trips before the one being read, in a row, with no complete reading.
    private(set) var incompleteTrips = 0
    /// True at the one reading that gives up asking, for it to be said once.
    private(set) var saysGivenUp = false

    /// A reading of `trip`: whether to ask for another look at its wave, should it be incomplete.
    mutating func read(trip: Int, battle: Int, complete: Bool) -> Bool {
        saysGivenUp = false
        if battle != self.battle { self = SecondLooks(); self.battle = battle }
        let before = incompleteTrips
        if trip != self.trip {
            if self.trip != nil { incompleteTrips = tripComplete ? 0 : incompleteTrips + 1 }
            self.trip = trip
            tripComplete = false
        }
        if complete {
            tripComplete = true
            incompleteTrips = 0
            return false
        }
        saysGivenUp = before < Self.incompleteAtMost && incompleteTrips == Self.incompleteAtMost
        return incompleteTrips < Self.incompleteAtMost
    }
}

/// When the list of perks is asked for again because the Boss's health has stopped fitting the
/// Boss health perk as the list last gave it (`Reading.bossAloneMisfits`). Two waves running read
/// so, with no complete reading between, ask once: one such reading can be a digit misread, two of
/// different waves are the perk. (Two and not more: a lean battle reads a wave in fifty.) The list
/// is not asked for again within a hundred waves unless its figure has changed since, so a misfit
/// the list does not cure costs one film and no more.
struct BossMisfits: Sendable {
    static let wavesRunning = 2
    static let notAgainWithin = 100
    private var battle: Int? = nil
    /// The trip last counted as a misfit: a wave looked at twice is one wave.
    private var counted: Int? = nil
    private var running = 0
    private var asked: (wave: Int, kept: Double?)? = nil

    /// A reading of `trip`, of `wave`: whether the list is to be asked for now. `kept` is the
    /// perk's figure as held when it was read.
    mutating func read(trip: Int, battle: Int, wave: Int, misfits: Bool, complete: Bool, kept: Double?) -> Bool {
        if battle != self.battle { self = BossMisfits(); self.battle = battle }
        if complete { running = 0; counted = nil; return false }
        // Incomplete for something else: it says nothing of the Boss either way.
        guard misfits else { return false }
        if counted != trip { running += 1; counted = trip }
        guard running >= Self.wavesRunning else { return false }
        if let asked = asked, asked.kept == kept, abs(wave - asked.wave) < Self.notAgainWithin { return false }
        asked = (wave, kept)
        running = 0
        return true
    }
}

final class ReadPipeline: @unchecked Sendable {
    let waveLane = Lane("wave info reader")
    let statsLane = Lane("stats reader")
    let writer = Lane("writer")

    // The wave each trip's Wave Info reading gave, which the STATS reading of that trip is held to.
    private let tripsCondition = NSCondition()
    private var tripWaves: [Int: (tier: Int, wave: Int)?] = [:]
    /// The newest trip the STATS lane has asked about: older ones are no longer needed.
    private var newestTripAsked = 0

    // What the Wave Info lane asks of the driver: the trip it wants another screenshot for, or -1.
    private let frameWanted = Atomic<Int>(-1)
    /// When it asks. Only the Wave Info lane touches it.
    private var secondLooks = SecondLooks()
    /// The battle whose list of perks the Wave Info lane wants read again, or -1 (`BossMisfits`).
    private let perkListWanted = Atomic<Int>(-1)
    private var bossMisfits = BossMisfits()

    /// Screenshots handed over and not yet read.
    var behind: Int { waveLane.waiting + statsLane.waiting }

    // MARK: From the driver

    func read(_ given: WaveJob) {
        var waiting = given
        if let image = given.image, crowded, writePNG(image, to: given.path) { waiting.image = nil }
        let job = waiting
        waveLane.async { self.readWave(job) }
        sayBehind()
    }

    func read(_ given: StatsJob) {
        var waiting = given
        if let image = given.image, crowded, writePNG(image, to: given.path) { waiting.image = nil }
        let job = waiting
        let number = statsQueue.queued(trip: given.trip)
        statsLane.async {
            // A screenshot the lane comes to late, with two newer ones of its wave waiting, is
            // not read: only the wave's last complete count is kept.
            guard self.statsQueue.worthReading(number, trip: job.trip) else {
                if job.image == nil { try? FileManager.default.removeItem(atPath: job.path) }
                self.sayBehind()
                return
            }
            self.readStatsTab(job)
        }
        sayBehind()
    }

    private let statsQueue = StatsQueue()

    /// Screenshots wait in memory. When the readers are this far behind, a new one is written to
    /// its file and waits there, so a long backlog costs disk and not memory.
    /// The writer's jobs hold their screenshots too, so they are counted.
    var crowded: Bool { behind + writer.waiting > 12 }

    /// A Utility or survival screenshot handed to the STATS lane: in memory, or, the readers
    /// being behind (`crowded`), in a file of its own until the lane comes to it. They were held
    /// in memory whatever the backlog, a whole window's picture each (about 10 MB).
    func park(_ image: CGImage?, name: String) -> (image: CGImage?, parkedAt: String?) {
        guard let image = image, crowded else { return (image, nil) }
        let path = "\(outDir)/waiting-\(name)"
        return writePNG(image, to: path) ? (nil, path) : (image, nil)
    }

    /// The screenshot `park` gave, back in memory, and its file removed.
    func unpark(_ image: CGImage?, parkedAt: String?) -> CGImage? {
        guard let path = parkedAt else { return image }
        defer { try? FileManager.default.removeItem(atPath: path) }
        return image ?? loadImage(path)
    }

    /// Whether the Wave Info lane has asked for another screenshot of this trip's wave (its
    /// reading of the last one was incomplete). Asking clears the request.
    func wantsAnotherFrame(of trip: Int) -> Bool {
        frameWanted.compareExchange(expected: trip, desired: -1, ordering: .relaxed).exchanged
    }

    /// Whether the Wave Info lane has asked for this battle's list of perks to be read again.
    /// Asking clears the request; one left over from another battle is cleared and not answered.
    func wantsPerkList(in battle: Int) -> Bool {
        perkListWanted.exchange(-1, ordering: .relaxed) == battle
    }
    func askForPerkList(of battle: Int) { perkListWanted.store(battle, ordering: .relaxed) }

    /// The driver is leaving STATS for WAVE INFO, and is back. The time away goes into the wave's row.
    func visitBegins(_ trip: Int) { writer.async { visitBegan(trip) } }
    func visitEnds(_ trip: Int, seconds: Double) { writer.async { visitEnded(trip, seconds: seconds) } }

    /// The wave is over: the driver will send no more STATS screenshots for it. This goes through
    /// the STATS lane, so it reaches the writer after every screenshot of the wave has been read.
    /// ROUND STATS says the battle's Total Enemies: after every count still being read
    /// (`confirmLastCount`).
    func roundStatsTotal(_ total: Double, wave: Int?) {
        statsLane.async { self.writer.async { confirmLastCount(total: total, wave: wave) } }
    }

    func finishTrip(_ trip: Int, seconds: Double? = nil, passedOver: Int = 0, through: Int? = nil) {
        // The wave's length is the driver's own figure and waits for no reading.
        if let seconds = seconds { writer.async { tripLasted(trip, seconds: seconds, passedOver: passedOver, through: through) } }
        statsLane.async { self.writer.async { tripFinished(trip) } }
    }

    /// The driver has started a new battle. The dashboard is told by the same way the last
    /// battle's waves went (the STATS lane, then the writer), so it hears after them.
    func battleBegins() {
        guard outputView == .dashboard else { return }
        // (The last battle's last wave, where it did not read completely, is held until another wave comes:
        // told after this it was taken for the new battle's first, and the new battle for one more.)
        statsLane.async { self.writer.async { flushHeld(); onMain { dashboardModel.battleBegins() } } }
    }

    /// No WAVE INFO screenshot could be taken for a wave: the STATS lane need not wait for its reading.
    func noWaveInfo(for trip: Int) {
        settle(trip, nil)
    }

    /// Reads everything still waiting and writes it, saying so if there is much. A lane whose
    /// request has hung in the recogniser is not waited for (`hung`, by default the gate's word):
    /// what the others have read is written, and the rows still waiting go out without what that
    /// lane would have given them. (`fail` and `stopNow` waited on such a lane for good, and the
    /// rows held for their counts were never written.)
    func drain(hung: () -> Bool = { recognitionGate.stuck }) {
        let left = behind
        if left > 1 { print(paint("Reading the last \(left) screenshots…", .dim)) }
        var finished = waveLane.drain(unless: hung)
        finished = statsLane.drain(unless: hung) && finished
        // The cash and coins of the last waves, before their rows are written.
        finished = hudReader.drain(unless: hung) && finished
        if !finished { print(warning("Text recognition has hung: the screenshots still waiting are not read.")) }
        writer.async {
            finishEveryTrip()
            flushHeld()
            writeReadyRows(force: true)
        }
        // Waited for however the recogniser is: nothing the writer does asks it. (Given up on after a second
        // with the recogniser hung, the rows held for their counts could go unwritten: what this is for.)
        writer.drain()
        // The pictures the driver kept are written too.
        pictureWriter.drain()
    }

    // MARK: The Wave Info lane

    private func readWave(_ job: WaveJob) {
        defer { sayBehind() }
        guard let image = job.image ?? loadImage(job.path) else {
            if let trip = job.trip { settle(trip, nil) }
            return
        }
        // A screenshot of a new battle carries on from nothing the last battle's left.
        readerMemory.enter(battle: job.battle)
        let began = Date()
        var reading = timed("readPanel") { readPanel(image) }
        let readerSeconds = Date().timeIntervalSince(began)
        // A tournament's bar is the heat's: its first number is no header to hold the panel to.
        if job.context.tournament { reading.takeBarAsHeat() } else { reading.dropFarBar() }
        if reading.panelOpen {
            rememberReading(reading)
        } else if case let (tier?, wave?) = titleTierWave(job.title) {
            // The driver read the title off this very screenshot, so the panel was showing: the
            // readers found nothing of it. The wave is written as an incomplete reading and its
            // screenshot kept, and another look is asked for. (It was once dropped without a
            // row, and its screenshot deleted.)
            reading.tier = tier
            reading.panelWave = wave
            reading.unsettled.append("the panel was not read: its wave is the title's")
        }
        if let trip = job.trip {
            // Only a complete reading's wave is trusted enough to hold the STATS title to.
            settle(trip, reading.complete ? (reading.tier!, reading.panelWave!) : nil)
            // An incomplete reading: another look at the same wave may read completely. Not once
            // three waves running have not (`SecondLooks`).
            let ask = secondLooks.read(trip: trip, battle: job.battle, complete: reading.complete)
            if secondLooks.saysGivenUp {
                print(timePrefix(job.capturedAt) + warning("WAVE INFO has not read completely for \(SecondLooks.incompleteAtMost) waves running: it is not looked at again until a wave reads completely. A wave that turns during such a look loses its STATS count."))
            }
            if reading.panelOpen, !reading.complete, ask { frameWanted.store(trip, ordering: .relaxed) }
            // The Boss's health alone does not fit, two waves running: the perk's figure has moved
            // (a lab finished), and the driver reads the list again (`watchPerkBar`).
            if let wave = reading.panelWave, !job.context.tournament,
               bossMisfits.read(trip: trip, battle: job.battle, wave: wave, misfits: reading.bossAloneMisfits, complete: reading.complete,
                                kept: bossPerkKept.withLock({ $0.figure })) {
                askForPerkList(of: job.battle)
            }
        }
        let read = reading
        writer.async { recordOncePerWave(read, capturedAt: job.capturedAt, path: job.path, trip: job.trip, image: job.image, readerSeconds: readerSeconds,
                                         skippedBefore: job.skippedBefore, unseenBefore: job.unseenBefore, context: job.context) }
    }

    private func settle(_ trip: Int, _ wave: (tier: Int, wave: Int)?) {
        tripsCondition.lock()
        // The first reading that found the panel stands.
        if (tripWaves[trip] ?? nil) == nil { tripWaves[trip] = .some(wave) }
        // Only what the STATS lane has passed is dropped: when it is far behind, the Wave Info
        // lane's answers have to wait for it.
        tripWaves = tripWaves.filter { $0.key > newestTripAsked - 5 }
        tripsCondition.broadcast()
        tripsCondition.unlock()
    }

    /// The wave the Wave Info reading of a trip gave, waiting a while for that reading to finish.
    private func waveOf(_ trip: Int, upTo seconds: Double) -> (tier: Int, wave: Int)? {
        let limit = Date().addingTimeInterval(seconds)
        tripsCondition.lock()
        defer { tripsCondition.unlock() }
        newestTripAsked = max(newestTripAsked, trip)
        while tripWaves[trip] == nil, tripsCondition.wait(until: limit) {}
        return tripWaves[trip] ?? nil
    }

    // MARK: The STATS lane

    /// The last "read by vote" line said. Only the STATS lane touches it.
    private var lastVoteSaid = ""
    /// How the last STATS screenshot was read: "read" as usual, "layout" by glyph with the
    /// recogniser failing, "unread" not at all. Only the STATS lane touches it.
    private var statsWay = "read"

    /// The trips whose count as their wave ended has been read completely: the second frame the
    /// film takes of it (Home.swift) is then not read. Only the STATS lane touches it.
    private var endsRead: Set<Int> = []

    private func readStatsTab(_ job: StatsJob) {
        defer { sayBehind() }
        if job.endOfWave, endsRead.contains(job.trip) {
            // Not read: a screenshot waiting in its file (`crowded`) is the job's to remove.
            if job.image == nil { try? FileManager.default.removeItem(atPath: job.path) }
            return
        }
        guard let image = job.image ?? loadImage(job.path) else {
            try? FileManager.default.removeItem(atPath: job.path)
            return
        }
        // The wave the Wave Info lane read for this trip. The first STATS screenshot of a wave is
        // taken before its WAVE INFO one, so this may wait a moment.
        let tripWave = timed("stats lane: waiting for the wave's WAVE INFO") { waveOf(job.trip, upTo: 20) }
        // The title is held to the wave on screen: the film's own for an end-of-wave screenshot,
        // else the trip's.
        let expected = job.endOfWave ? job.filmWave ?? tripWave : tripWave
        var read = timed("readStats") { readStats(image, expecting: expected, moment: job.moves.map { StatsMoment(trip: job.trip, moves: $0) },
                                                  regions: job.endOfWave ? [statsReadRegion, statsTitleRegion] : nil) }
        // Put down as the wave that ended; the wave on its title is kept beside it (`shownWave`).
        if job.endOfWave, let ended = tripWave ?? job.endedWave { putDown(&read, as: ended, filmWave: job.filmWave?.wave) }
        let stats = read
        if !stats.complete, let kind = stats.whyKind { timings.add("readStats: incomplete, \(kind)", 0) }
        if job.endOfWave, stats.complete {
            endsRead.insert(job.trip)
            endsRead = endsRead.filter { $0 > job.trip - 50 }
        }
        if stats.complete {
            lastStats = stats
            // Said once for a wave and a set of rows: STATS is read on every look.
            let said = "\(stats.wave ?? 0) \(stats.voteRows)"
            if !stats.voteRows.isEmpty, said != lastVoteSaid {
                lastVoteSaid = said
                print(paint("          · W\(stats.wave ?? 0) STATS read by vote: \(stats.voteRows.joined(separator: ", "))  (\(statNames.count - stats.voteRows.count) of \(statNames.count) rows by glyph)", .yellow))
            }
        }
        // Said when it starts and when it ends. The screenshots are still taken and kept, so
        // the waves in between can be read again afterwards (--reread). A reading by layout that
        // falls short is still the layout's: the way only changes with the recogniser.
        let way = stats.fromLayout ? "layout" : stats.unread ? "unread" : "read"
        if way != statsWay {
            statsWay = way
            let why = recogniser.failure ?? "it gave no words for a screen showing the STATS tab"
            print(timePrefix(job.capturedAt) + (way == "layout"
                ? warning("Text recognition is failing (\(why)): STATS is read by glyph from where its rows last were.")
                : way == "unread"
                ? paint("✗ STATS is not being read: text recognition is failing (\(why)). Its screenshots are still kept.", .bold, .red)
                : paint("✓ STATS is being read again", .green)))
        }
        writer.async { statsRead(stats, trip: job.trip, capturedAt: job.capturedAt, name: job.name, path: job.path, crop: job.crop, image: job.image) }
    }

    // MARK: The dashboard

    private let saidBehind = Atomic<Int>(0)
    private func sayBehind() {
        let now = behind
        guard outputView == .dashboard, saidBehind.exchange(now, ordering: .relaxed) != now else { return }
        onMain { dashboardModel.readingBehind = now }
    }
}

/// The lanes this run reads on. Made when a capture that drives the game starts.
let pipeline = ReadPipeline()
