// Reading, apart from driving.
//
// Under --stats one thread works the game: it screenshots, clicks between the two tabs, and
// reads nothing. Every screenshot it wants read goes to one of two lanes here, and what they
// read goes to a third, which writes it:
//
//   driver ──► Wave Info lane ──┐
//      └─────► STATS lane ──────┴──► writer ──► readings.csv, readings.jsonl, the log, the dashboard
//
// Each lane is one thread doing its jobs in the order they were given. The order matters: a
// reading is checked against the one before it (the wave only goes up, a count never falls), and
// a drawing is learned from two different waves. The two lanes share nothing but learning, which
// has its own lock (learningLock), so they run side by side.
//
// A slow reading (a vote, a STATS tab that will not add up) therefore costs the game nothing: the
// driver has already gone back to watching for the next wave. The lanes fall behind and catch up.

import AppKit
import CoreGraphics
import Foundation
import Synchronization

/// A thread that does jobs one at a time, in the order they were given.
final class Lane: @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [() -> Void] = []
    private var busy = false

    init(_ name: String) {
        let thread = Thread { [unowned self] in self.run() }
        thread.name = name
        // The readers ran on the capture thread before, with room to spare.
        thread.stackSize = 16 << 20
        thread.start()
    }

    func async(_ job: @escaping () -> Void) {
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

    private func run() {
        while true {
            condition.lock()
            while jobs.isEmpty { condition.wait() }
            let job = jobs.removeFirst()
            busy = true
            condition.unlock()
            job()
            condition.lock()
            busy = false
            condition.broadcast()
            condition.unlock()
        }
    }
}

/// A screenshot of the WAVE INFO tab for the Wave Info lane. `trip` numbers the visit to STATS
/// the driver made for this wave; later screenshots of the same wave carry the same number.
struct WaveJob {
    var path: String
    var capturedAt: String
    var trip: Int?
}

/// Screenshots of the STATS tab from one visit, for the STATS lane: the first is read, and the
/// next only if that one does not read completely.
struct StatsJob {
    var paths: [String]
    var capturedAt: String
    /// The name the screenshot that was used is kept under.
    var name: String
    var trip: Int
    /// The modal's part of the screenshot, for --save-all.
    var crop: CGRect?
    /// The driver will not visit again for this wave.
    var last: Bool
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

    // What the lanes ask of the driver: the trip a reader wants another screenshot for, or -1.
    private let frameWanted = Atomic<Int>(-1)
    private let revisitWanted = Atomic<Int>(-1)

    /// Screenshots handed over and not yet read.
    var behind: Int { waveLane.waiting + statsLane.waiting }

    // MARK: From the driver

    func read(_ job: WaveJob) {
        waveLane.async { self.readWave(job) }
        sayBehind()
    }

    func read(_ job: StatsJob) {
        statsLane.async { self.readStatsTab(job) }
        sayBehind()
    }

    /// Whether the Wave Info lane has asked for another screenshot of this trip's wave (its
    /// reading of the last one was incomplete). Asking clears the request.
    func wantsAnotherFrame(of trip: Int) -> Bool {
        frameWanted.compareExchange(expected: trip, desired: -1, ordering: .relaxed).exchanged
    }

    /// The trip the STATS lane wants one more visit for, if it has asked. Asking clears the request.
    func takeRevisitRequest() -> Int? {
        let trip = revisitWanted.exchange(-1, ordering: .relaxed)
        return trip >= 0 ? trip : nil
    }

    /// The driver is leaving WAVE INFO for STATS, and is back. The time away goes into the wave's row.
    func visitBegins(_ trip: Int) { writer.async { visitBegan(trip) } }
    func visitEnds(_ trip: Int, seconds: Double) { writer.async { visitEnded(trip, seconds: seconds) } }

    /// The driver will send no more STATS screenshots for a trip: its wave's row need not wait.
    func finishTrip(_ trip: Int) {
        writer.async { tripFinished(trip) }
    }

    /// Reads everything still waiting and writes it, saying so if there is much.
    func drain() {
        let left = behind
        if left > 1 { print(paint("Reading the last \(left) screenshots…", .dim)) }
        waveLane.drain()
        statsLane.drain()
        writer.async {
            flushHeld()
            writeReadyRows(force: true)
        }
        writer.drain()
    }

    // MARK: The Wave Info lane

    private func readWave(_ job: WaveJob) {
        defer { sayBehind() }
        guard let image = loadImage(job.path) else {
            if let trip = job.trip { settle(trip, nil) }
            return
        }
        let reading = readPanel(image)
        if reading.panelOpen { rememberReading(reading) }
        if let trip = job.trip {
            // Only a complete reading's wave is trusted enough to hold the STATS title to.
            settle(trip, reading.complete ? (reading.tier!, reading.panelWave!) : nil)
            // An incomplete reading: another look at the same wave may read completely.
            if reading.panelOpen, !reading.complete { frameWanted.store(trip, ordering: .relaxed) }
        }
        writer.async { recordOncePerWave(reading, capturedAt: job.capturedAt, path: job.path, trip: job.trip) }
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

    private func readStatsTab(_ job: StatsJob) {
        defer { sayBehind() }
        let expected = waveOf(job.trip, upTo: 30)
        var best: StatsReading? = nil
        var used = 0
        for (index, path) in job.paths.enumerated() {
            guard let image = loadImage(path) else { continue }
            let stats = readStats(image, expecting: expected)
            if best == nil || stats.complete {
                best = stats
                used = index
            }
            if stats.complete { break }
        }
        guard let stats = best else {
            for path in job.paths { try? FileManager.default.removeItem(atPath: path) }
            finishTrip(job.trip)
            return
        }
        // The screenshot that was used is kept when every one is, and when it did not read
        // completely (it is then the only record). The others go.
        let kept = "\(outDir)/\(job.name)"
        for (index, path) in job.paths.enumerated() {
            if index == used, options.keepAll || !stats.complete {
                if path != kept { try? FileManager.default.moveItem(atPath: path, toPath: kept) }
                if options.cropKept, let box = job.crop { cropFile(kept, to: box) }
            } else {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
        if !FileManager.default.fileExists(atPath: statsCsvPath) { append(statsCsvHeader, to: statsCsvPath) }
        append(statsCsvLine(stats, capturedAt: job.capturedAt, file: job.name), to: statsCsvPath)
        if stats.complete {
            lastStats = stats
            if !stats.voteRows.isEmpty {
                print(paint("          · W\(stats.wave ?? 0) STATS read by vote: \(stats.voteRows.joined(separator: ", "))  (\(statNames.count - stats.voteRows.count) of \(statNames.count) rows by glyph)", .yellow))
            }
        } else {
            // A complete reading goes out with its wave; an incomplete one is reported here.
            emitIncomplete(stats: statsRecord(stats), detail: stripColor(describe(stats)).trimmingCharacters(in: .whitespaces))
        }
        let final = stats.complete || job.last
        // Neither screenshot read completely: ask for one more visit while the wave lasts.
        if !final { revisitWanted.store(job.trip, ordering: .relaxed) }
        writer.async { statsArrived(stats, trip: job.trip, final: final) }
    }

    // MARK: The dashboard

    private let saidBehind = Atomic<Int>(0)
    private func sayBehind() {
        let now = behind
        guard outputView == .dashboard, saidBehind.exchange(now, ordering: .relaxed) != now else { return }
        onMain { dashboardModel.readingBehind = now }
    }
}

/// The lanes this run reads on. Made when a --stats capture starts.
let pipeline = ReadPipeline()
