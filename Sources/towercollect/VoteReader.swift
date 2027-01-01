// Reading the Wave Info panel with the system text recogniser: several preparations, a vote,
// then the checks and repairs a reading must pass.

import AppKit
import CoreGraphics
import CoreImage
import CoreML
import Foundation
import ImageIO
import Synchronization
import Vision

// MARK: - Reading the panel

struct Word: Sendable {
    let text: String
    let box: CGRect // Vision's normalised box: origin bottom-left, 0...1.
    /// How sure the recogniser says it is: 1, 0.5 or 0.3, and nothing between. It is 1 for all
    /// but seven words in a thousand (12,522 of 12,610 on 148 kept pictures, 2026-12-07), and the
    /// rest are nearly all words it made of something that is not one: a row the list's edge
    /// cuts ("aotuer rovver", "24024114.0701"), a drawing ("₩29"). A word made here is sure.
    var confidence: Float = 1
    /// Whether the recogniser itself doubts the word.
    var doubted: Bool { confidence < 1 }
}

func loadImage(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// One way of showing a screenshot to the recogniser.
struct Preparation: Hashable, Sendable {
    let scale: CGFloat
    let grey: Bool
    let invert: Bool
}

/// The recogniser misreads the game's font now and then (a 6 as a 5, a lone 9 as "g"), and no
/// way of preparing the screenshot stops it. But each preparation makes different mistakes: the
/// plain screenshot gave fifteen 6-as-5 misreads in eighty screenshots, the inverted one none of
/// those and five others. So every screenshot is read several ways and each cell is put to a vote
/// (readPanel). The first three are read always, the last two only when those three disagree.
let preparations = [
    Preparation(scale: 1, grey: true, invert: true),
    Preparation(scale: 2, grey: false, invert: true),
    Preparation(scale: 1, grey: false, invert: false),
    Preparation(scale: 1, grey: false, invert: true),
    Preparation(scale: 2, grey: true, invert: true),
]
let ciContext = CIContext()

/// What several threads each put one result into, by place.
final class Gathered<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [Value?]
    init(_ count: Int) { slots = [Value?](repeating: nil, count: count) }
    func set(_ index: Int, _ value: Value) {
        lock.lock()
        slots[index] = value
        lock.unlock()
    }
    var values: [Value?] {
        lock.lock()
        defer { lock.unlock() }
        return slots
    }
}

/// A screenshot, with the prepared copies of it made so far. One is made for each read and
/// handed down through it, so reads on different threads share nothing.
final class Shot: @unchecked Sendable {
    let image: CGImage
    private let lock = NSLock()
    private var made: [Preparation: CGImage] = [:]

    init(_ image: CGImage) { self.image = image }

    /// The screenshot as a preparation shows it.
    func prepared(_ preparation: Preparation) -> CGImage {
        if preparation.scale == 1, !preparation.grey, !preparation.invert { return image }
        lock.lock()
        let ready = made[preparation]
        lock.unlock()
        if let ready = ready { return ready }
        var laps = Laps()
        defer { laps.lap(preparation.scale == 1 ? "prepare a picture" : "prepare a picture, scaled") }
        var result = image
        if preparation.grey || preparation.invert {
            // What Core Image autoreleases holds the whole screenshot it was given. Let go here, whoever
            // asks: the set-up had no pool of its own, and kept every picture it looked at (2026-12-23).
            autoreleasepool {
                var filtered = CIImage(cgImage: image)
                if preparation.grey { filtered = filtered.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]) }
                if preparation.invert { filtered = filtered.applyingFilter("CIColorInvert") }
                if let made = ciContext.createCGImage(filtered, from: filtered.extent) { result = made }
            }
        }
        if preparation.scale != 1 {
            let width = Int(CGFloat(result.width) * preparation.scale), height = Int(CGFloat(result.height) * preparation.scale)
            if let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.interpolationQuality = .high
                context.draw(result, in: CGRect(x: 0, y: 0, width: width, height: height))
                if let made = context.makeImage() { result = made }
            }
        }
        lock.lock()
        made[preparation] = result
        lock.unlock()
        return result
    }
}

/// The system recogniser, and whether it is working.
///
/// A request can fail outright, and once one has, every request after it throws for as long as
/// the process lives (`CRImageReaderError error 1`; in the system log, E5RT cannot make an
/// operation from its precompiled model, code 13). Seen on 2026-11-30, 2026-12-01 and
/// 2026-12-02. On the last two, a Debug build of `towercollect` had been started beside
/// the run: the model the recogniser runs is compiled into a cache named after the process, a
/// different binary of that name compiles it again, and a recogniser already running from the
/// old one fails when it is done (reproduced on 2026-12-02: a release --reread failed 77 seconds
/// after a Debug --ocr-file started). A live capture now goes by its own name
/// (`liveProcessName`), so a one-off process cannot do that to it; a failure that comes all the
/// same ends the run so that `./capture` can start a fresh process (`RecogniserOutage`).
///
/// A failure is not "no text on the screen", so it is kept here for the readers and the driver
/// to ask about. (Making the failed request again on the CPU was tried: it answered once at
/// most.) Guarded by its lock: any thread may ask.
final class Recogniser: @unchecked Sendable {
    typealias Request = @Sendable (_ image: CGImage, _ region: CGRect?, _ level: VNRequestTextRecognitionLevel, _ onCPU: Bool) throws -> [Word]
    private let lock = NSLock()
    private var request: Request
    private let gate: RecognitionGate
    /// How long a request may take before it is noted as slow (RecogniserTrouble.swift).
    private let slowAfter: Double
    private var failed: String? = nil
    /// When the failing began: the first failed request since the last one that answered.
    private var failedAt: Date? = nil
    /// When each failing of the last ten minutes began (`RecogniserOutage.restartDue`).
    private var begun: [Date] = []
    private var asked = 0
    /// The request the recogniser is working on, and whether it was noted as hung.
    private var underWay: (since: Date, width: Int, height: Int, part: Bool, asker: String, noted: Bool)? = nil
    /// What went wrong since the driver last took it (`recordRecogniserTroubles`), the last fifty.
    private var troubles: [RecogniserTrouble] = []
    /// TOWER_RECOGNISER_CPU=1 runs every request on the CPU.
    private var onCPU = environment["TOWER_RECOGNISER_CPU"] != nil
    /// TOWER_RECOGNISER_FAILS_AFTER=N makes every request after the Nth fail, to try what a run
    /// does when the recogniser stops.
    private let failsAfter = environment["TOWER_RECOGNISER_FAILS_AFTER"].flatMap { Int($0) }

    /// (The system's recogniser, in this process or by a worker: `recogniserWords`.)
    init(_ request: @escaping Request = recogniserWords, gate: RecognitionGate = recognitionGate, slowAfter: Double = RecogniserTrouble.slowAfter) {
        (self.request, self.gate, self.slowAfter) = (request, gate, slowAfter)
    }

    /// Why the last request failed, or nil when it did not.
    var failure: String? {
        lock.lock()
        defer { lock.unlock() }
        return failed
    }

    /// Since when every request has failed, or nil when the last one answered.
    var failingSince: Date? {
        lock.lock()
        defer { lock.unlock() }
        return failed == nil ? nil : failedAt
    }

    /// When each failing of the last ten minutes began, whether or not a request answered after.
    var failingsBegun: [Date] {
        lock.lock()
        defer { lock.unlock() }
        return begun
    }

    /// What went wrong since this was last asked.
    func takeTroubles() -> [RecogniserTrouble] {
        lock.lock()
        defer { lock.unlock() }
        defer { troubles = [] }
        return troubles
    }

    /// Notes what is wrong with the request under way. One that hangs is noted once as hung,
    /// however many wait on it, and once more when it comes back.
    private func note(_ what: RecogniserTrouble.What, error: String? = nil) {
        let mac = MacState.now
        lock.lock()
        defer { lock.unlock() }
        guard let request = underWay, !(what == .hung && request.noted) else { return }
        if what == .hung { underWay?.noted = true }
        let now = Date()
        troubles = troubles.suffix(49) + [RecogniserTrouble(what: what, at: now, seconds: now.timeIntervalSince(request.since), width: request.width, height: request.height,
                                                            part: request.part, asker: request.asker, error: error, mac: mac)]
    }

    /// The words, or nil when the request failed.
    func words(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel) -> [Word]? {
        lock.lock()
        asked += 1
        let (request, number, onCPU) = (self.request, asked, self.onCPU)
        lock.unlock()
        /// Keeps how this request went, and gives how the one before it went.
        func settle(_ failure: String?) -> String? {
            lock.lock()
            defer { lock.unlock() }
            let before = failed
            failed = failure
            if failure == nil {
                failedAt = nil
            } else if before == nil {
                let now = Date()
                failedAt = now
                begun = begun.filter { now.timeIntervalSince($0) < 600 } + [now]
            }
            return before
        }
        // One request at a time, the driver's first (`RecognitionGate`). A request that has hung
        // holding it is a failure like any other, and lasts while it hangs.
        let asker = RecognitionPriority.current
        let outcome = gate.run(asker) { () -> [Word]? in
            let since = Date()
            lock.withLock { underWay = (since, image.width, image.height, region != nil, asker.name, false) }
            defer { lock.withLock { underWay = nil } }
            do {
                if let limit = failsAfter, number > limit { throw RecogniserStopped() }
                let words = try timed(region == nil ? "recognise, whole picture" : "recognise, a region") { try request(image, region, level, onCPU) }
                if Date().timeIntervalSince(since) >= slowAfter { note(.slow) }
                if settle(nil) != nil { say(paint("✓ Text recognition is working again", .green)) }
                return words
            } catch {
                let why = error is RecogniserStopped ? "stopped by TOWER_RECOGNISER_FAILS_AFTER" : (error as NSError).localizedDescription
                note(.failed, error: why)
                // The failure seen is the system's own (the Neural Engine losing its compiled
                // model), and once it starts it lasts for the life of the process. The same request
                // on the CPU does not go that way: it is tried, and if it answers the CPU is used
                // from then on. Slower, and the run keeps its readings.
                // (A worker that has gone is no such failure, and another starts with the next request. Asked again
                // here, the request held the gate past the fifteen seconds it has, and the run ended for a
                // recogniser stuck; or it was answered, and the CPU was used from then on for nothing.)
                if !(error is RecogniserStopped), (error as? WorkerFailed)?.gone != true, !onCPU, let words = try? request(image, region, level, true) {
                    lock.lock()
                    self.onCPU = true
                    lock.unlock()
                    _ = settle(nil)
                    say(warning("Text recognition failed (\(why)) and answers on the CPU: it is run there from now on, which is slower."))
                    return words
                }
                if settle(why) == nil { say(paint("✗ Text recognition is failing: \(why)", .bold, .red)) }
                return nil
            }
        }
        guard let answered = outcome else {
            let why = String(format: "a request has not come back for %.0f s", gate.stuckAfter)
            note(.hung)
            if settle(why) == nil { say(paint("✗ Text recognition is failing: \(why)", .bold, .red)) }
            return nil
        }
        return answered
    }

    /// Puts another recogniser in place of the system's, for a test, and forgets what went before.
    func replace(with request: @escaping Request = recogniserWords) {
        lock.lock()
        self.request = request
        failed = nil
        failedAt = nil
        begun = []
        troubles = []
        lock.unlock()
    }

    private func say(_ text: String) {
        print(timePrefix(stamp()) + text)
        fflush(stdout)
    }
}
struct RecogniserStopped: Error {}
let recogniser = Recogniser()

// MARK: - One request at a time, the driver's first

/// Who is asking the recogniser. The system recogniser answers one request at a time in a
/// process, however many threads ask at once: two reads of a whole window together took twice as
/// long as one, and a read of a small strip made while a lane read a whole window waited 220 to
/// 290 ms for it (measured 2026-12-05; on the CPU just the same). Asked by turns, the driver's
/// read (a look it acts on) goes before the HUD's (cash and coins), and those before the lanes'
/// (readings that can wait). A read under way is never cut short: the driver waits for one at
/// the most.
enum RecognitionPriority: Int, Sendable, CaseIterable {
    case lane = 0, hud = 1, driver = 2

    var name: String {
        switch self {
        case .lane: return "lane"
        case .hud: return "hud"
        case .driver: return "driver"
        }
    }

    private static let key = "towercollect.recognitionPriority"

    /// The priority of the thread asking: the one it was given (`mark`), else a lane's.
    static var current: RecognitionPriority {
        (Thread.current.threadDictionary[key] as? Int).flatMap(RecognitionPriority.init(rawValue:)) ?? .lane
    }

    /// Gives the calling thread its priority for the rest of its life.
    static func mark(_ priority: RecognitionPriority) {
        Thread.current.threadDictionary[key] = priority.rawValue
    }
}

/// Lets one request to the recogniser through at a time: a waiting request of a higher priority
/// goes first, and among the same priority any may. The time each waited is counted under
/// "recogniser: waited, <priority>" (Timing.swift), which says whether the lanes still hold the
/// driver up.
final class RecognitionGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var busy = false
    private var busySince: UInt64 = 0
    private var hung = false
    private var waiting = [Int](repeating: 0, count: RecognitionPriority.allCases.count)
    /// How long one request may hold the recogniser before it is taken to have hung inside the
    /// system's text recognition. On 2026-12-05 21:14 one request of a film's frame never came
    /// back, and every request after it, the driver's among them, waited on it for good: the run
    /// stood still until it was stopped by hand.
    let stuckAfter: Double

    init(stuckAfter: Double = 15) { self.stuckAfter = stuckAfter }

    /// Whether the request under way has held the recogniser past `stuckAfter`. Measured here as
    /// well as by a request waiting its turn: with none waiting (the player's pause, a stop with
    /// the driver reading nothing) nothing marked it, and a stop waited on the hung lane for good.
    var stuck: Bool {
        condition.withLock { hung || (busy && Double(DispatchTime.now().uptimeNanoseconds - busySince) / 1e9 > stuckAfter) }
    }

    /// Runs `work` when its turn comes; nil, without running it, when the request under way has
    /// hung (`stuck`): the caller takes the recogniser for failed.
    func run<T>(_ priority: RecognitionPriority, _ work: () throws -> T) rethrows -> T? {
        let began = DispatchTime.now().uptimeNanoseconds
        condition.lock()
        waiting[priority.rawValue] += 1
        while busy || waiting[(priority.rawValue + 1)...].contains(where: { $0 > 0 }) {
            if busy, Double(DispatchTime.now().uptimeNanoseconds - busySince) / 1e9 > stuckAfter { hung = true }
            if hung {
                waiting[priority.rawValue] -= 1
                condition.broadcast()
                condition.unlock()
                return nil
            }
            condition.wait(until: Date().addingTimeInterval(min(1, stuckAfter)))
        }
        waiting[priority.rawValue] -= 1
        busy = true
        busySince = DispatchTime.now().uptimeNanoseconds
        condition.unlock()
        timings.add("recogniser: waited, \(priority.name)", Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9)
        defer {
            condition.lock()
            busy = false
            // A request that comes back at last frees the recogniser again.
            hung = false
            condition.broadcast()
            condition.unlock()
        }
        return try work()
    }

    /// Requests waiting now, by priority: for a test.
    var waitingNow: [Int] { condition.withLock { waiting } }
}

let recognitionGate = RecognitionGate()

/// When a capture gives up on a failing recogniser. The failure lasts for the life of the
/// process and a new process has a recogniser that works, so a run that `./capture` started
/// (and will start again) ends after a minute of it, with `exitCode`. Until then STATS is read by
/// glyph (`StatsLayout`), and the looks that need the recogniser (gems, sweeps) wait. A run
/// started by hand carries on like that, and says once that starting it again would help.
///
/// A recogniser can also fail on and off: a request hangs, the next answers, the one after
/// hangs. Each answer ended the minute's count, so the live run of 2026-12-07 20:14 went on like
/// that for 3 minutes 42 seconds (twelve hangs of 15 s, twenty seconds apart) before one failing
/// lasted the minute; ten waves had no row and STATS was not read meanwhile. A third failing
/// begun within two minutes ends the run as a minute of one does.
enum RecogniserOutage {
    static let patience: TimeInterval = 60
    /// Failings begun within `flapWindow` that end the run, though requests answered in between.
    static let flapLimit = 3
    static let flapWindow: TimeInterval = 120
    /// The status that asks `./capture` to start the tool again (EX_TEMPFAIL).
    static let exitCode: Int32 = 75
    /// Whether `./capture` started this process: it says how many times it has started it again.
    static var underScript: Bool { environment["TOWER_CAPTURE_RELAUNCH"] != nil }

    static func restartDue(failingSince: Date?, now: Date, underScript: Bool, stuck: Bool = false, failingsBegun: [Date] = []) -> Bool {
        guard underScript else { return false }
        if failingsBegun.filter({ now.timeIntervalSince($0) <= flapWindow }).count >= flapLimit { return true }
        guard let since = failingSince else { return false }
        // A request that hangs holds the recogniser until the process ends: no use waiting a minute.
        return stuck || now.timeIntervalSince(since) >= patience
    }
}

/// The name a live capture goes by. The recogniser's model is compiled into a cache named after
/// the process (~/Library/Caches/<name>/com.apple.e5rt.e5bundlecache), and another binary of the
/// same name (a Debug build, another checkout's) compiles it again beneath a running process,
/// whose recogniser then fails for good. A capture is the one process that runs for hours, so it
/// has a name, and a cache, of its own: the one-off modes (--ocr-file, --reread, the probes) keep
/// the program's name and cannot reach it. Checked on 2026-12-02: the cache moves with the name,
/// and a live capture read on while a Debug --ocr-file rebuilt the other one. Its first start
/// compiles its own cache (about a minute); later ones take seconds.
let liveProcessName = "towercollect-live"

/// Takes `liveProcessName`, before the recogniser is first asked anything.
func takeLiveProcessName() {
    ProcessInfo.processInfo.processName = liveProcessName
    // setprogname keeps the pointer it is given: the copy is never freed.
    setprogname(strdup(liveProcessName))
}

/// One request to the system recogniser.
func visionWords(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel, onCPU: Bool) throws -> [Word] {
    // What a request autoreleases is let go here: the threads that read never end.
    try autoreleasepool { try visionWordsUnpooled(image, region: region, level: level, onCPU: onCPU) }
}

private func visionWordsUnpooled(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel, onCPU: Bool) throws -> [Word] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    // Pinned, so that a new system does not change the readings under the same code unawares.
    request.revision = VNRecognizeTextRequestRevision3
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    if let region = region { request.regionOfInterest = region }
    if onCPU, let stages = try? request.supportedComputeStageDevices {
        for (stage, devices) in stages {
            let cpu = devices.first { if case .cpu = $0 { return true } else { return false } }
            if let cpu = cpu { request.setComputeDevice(cpu, for: stage) }
        }
    }
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? []).compactMap { observation in
        // One candidate is all there is to ask for: with language correction off, revision 3 gave
        // a single candidate for every one of 12,610 words of 148 kept pictures (2026-12-07).
        guard let candidate = observation.topCandidates(1).first else { return nil }
        return Word(text: candidate.string, box: observation.boundingBox, confidence: candidate.confidence)
    }
}

/// The words in a screenshot (or in one region of it), as one preparation shows it. A request
/// that failed gives none: ask `recogniser.failure` to tell that from a screen with no text.
func recognise(_ shot: Shot, as preparation: Preparation = preparations[0], region: CGRect? = nil,
               level: VNRequestTextRecognitionLevel = .accurate) -> [Word] {
    recogniser.words(shot.prepared(preparation), region: region, level: level) ?? []
}

/// The same for an image read once, in the first preparation.
func recognise(_ image: CGImage, region: CGRect? = nil, level: VNRequestTextRecognitionLevel = .accurate) -> [Word] {
    recognise(Shot(image), region: region, level: level)
}

/// The words in some parts of a picture, read as one request over the smallest rectangle that holds
/// them all, each word's box given back in the whole picture's fractions. One request is cheaper
/// than one a part: the cash, the coins and the perk bar at the top of the window took 51 ms
/// together, and 93 to 108 ms apart (2026-12-05).
func recogniseParts(_ image: CGImage, _ regions: [CGRect], level: VNRequestTextRecognitionLevel = .accurate) -> [Word] {
    let union = regions.reduce(CGRect.null) { $0.union($1) }.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    guard !union.isNull, !union.isEmpty else { return [] }
    return recognise(image, region: union, level: level).map { word in
        Word(text: word.text, box: CGRect(x: union.minX + word.box.minX * union.width, y: union.minY + word.box.minY * union.height,
                                          width: word.box.width * union.width, height: word.box.height * union.height), confidence: word.confidence)
    }
}

/// The words in some parts of a shot, as one preparation shows it, each word's box given back in the
/// whole picture's fractions. Unlike a read of a region of the whole (`recognise(_:as:region:)`),
/// which prepares the whole picture and then reads a part of it, the smallest rectangle holding
/// the parts is cut out first, and only that is prepared and read: a whole window prepared at
/// twice its size took 71 ms before the recogniser began (2026-12-05), and the recogniser's own
/// time grows with the picture it is shown and the words in it.
func recogniseParts(_ shot: Shot, as preparation: Preparation, regions: [CGRect], level: VNRequestTextRecognitionLevel = .accurate) -> [Word] {
    let union = regions.reduce(CGRect.null) { $0.union($1) }.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    guard !union.isNull, !union.isEmpty else { return [] }
    let width = CGFloat(shot.image.width), height = CGFloat(shot.image.height)
    // In whole pixels, from the top: the part's own box in fractions is worked out from these.
    let pixels = CGRect(x: union.minX * width, y: (1 - union.maxY) * height, width: union.width * width, height: union.height * height)
        .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    guard !pixels.isEmpty, let part = shot.image.cropping(to: pixels) else { return recognise(shot, as: preparation, region: union, level: level) }
    let box = CGRect(x: pixels.minX / width, y: 1 - pixels.maxY / height, width: pixels.width / width, height: pixels.height / height)
    return recognise(Shot(part), as: preparation, level: level).map { word in
        Word(text: word.text, box: CGRect(x: box.minX + word.box.minX * box.width, y: box.minY + word.box.minY * box.height,
                                          width: word.box.width * box.width, height: word.box.height * box.height), confidence: word.confidence)
    }
}

/// The height of one line of panel text. The median over every word read, because the box around
/// any single word can come back a fifth taller than its neighbours'.
func lineHeight(of words: [Word]) -> CGFloat {
    let heights = words.map { $0.box.height }.sorted()
    return heights.isEmpty ? 0.016 : heights[heights.count / 2]
}

/// The footer's counters sit to the right of a two-line label, level with the gap between its
/// lines. This is the cell one of them occupies, given the label's first line.
func valueCell(beside label: Word, lineHeight height: CGFloat) -> CGRect {
    let minX = min(label.box.maxX + 0.01, 0.99)
    let cell = CGRect(x: minX, y: label.box.midY - 0.5 * height - 0.95 * height, width: min(0.16, 1 - minX), height: 1.9 * height)
    return cell.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
}

/// A counter that the whole-image pass missed. A lone "0" is dropped when the recogniser reads
/// the full screenshot and comes back (as "o") only when it is shown that one cell.
func readCell(_ shot: Shot, as preparation: Preparation, beside label: Word, lineHeight: CGFloat) -> String? {
    let cell = valueCell(beside: label, lineHeight: lineHeight)
    guard cell.width > 0, cell.height > 0 else { return nil }
    for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
        if let text = recognise(shot, as: preparation, region: cell, level: level).first?.text { return text }
    }
    return nil
}

/// Words that sit on one line of the image, left to right.
func groupIntoRows(_ words: [Word]) -> [[Word]] {
    var rows: [[Word]] = []
    for word in words.sorted(by: { $0.box.midY > $1.box.midY }) {
        if let last = rows.last, let anchor = last.first, abs(anchor.box.midY - word.box.midY) < max(anchor.box.height, word.box.height) * 0.6 {
            rows[rows.count - 1].append(word)
        } else {
            rows.append([word])
        }
    }
    return rows.map { $0.sorted(by: { $0.box.minX < $1.box.minX }) }
}

/// A pattern, compiled once. The patterns are a few dozen literals, asked for on every cell of
/// every reading and on every redraw of the dashboard: each call used to compile its own.
private struct CompiledPattern: @unchecked Sendable { let regex: NSRegularExpression? }
private let compiledPatterns = Mutex<[String: CompiledPattern]>([:])
private func compiled(_ pattern: String, caseSensitive: Bool) -> NSRegularExpression? {
    let key = (caseSensitive ? "s" : "i") + pattern
    return compiledPatterns.withLock { known -> CompiledPattern in
        if let found = known[key] { return found }
        let made = CompiledPattern(regex: try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive]))
        known[key] = made
        return made
    }.regex
}

/// The groups of the first match. Case is ignored unless `caseSensitive` says otherwise: labels
/// come back in any case, but the suffixes of an amount are told apart by theirs.
func firstMatch(_ pattern: String, in text: String, caseSensitive: Bool = false) -> [String]? {
    guard let regex = compiled(pattern, caseSensitive: caseSensitive) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        guard let r = Range(match.range(at: index), in: text) else { return "" }
        return String(text[r])
    }
}

/// The game's characters are sometimes read as lookalikes: its 0 as "O", its 6 as the Cyrillic
/// "Б", a K suffix as the Cyrillic "К" and a B suffix as the baht sign "฿".
/// A token is repaired only when the repair turns it into a number the panel could have written;
/// anything else (a label such as "Boss") is returned untouched.
func repairNumber(_ token: String) -> String {
    // Latin O and D and Cyrillic О for 0, Cyrillic З for 3 and Б for 6, Cyrillic К М В Т for the
    // K M B T suffixes, ฿ for B, and g for the q suffix ("919.10g").
    let swaps: [Character: Character] = ["O": "0", "o": "0", "D": "0", "О": "0", "о": "0", "З": "3", "з": "3", "Б": "6", "б": "6",
                                         "К": "K", "М": "M", "В": "B", "Т": "T", "฿": "B", "g": "q"]
    var result = token
    if token.contains(where: { swaps[$0] != nil }) {
        let repaired = String(token.map { swaps[$0] ?? $0 })
        if firstMatch(#"^\(?\d+(\.\d+)?\)?(%|[KMBTqsm])?$"#, in: repaired) != nil { result = repaired }
    }
    // A chance above 100 has lost its point. The panel writes a fractional chance with exactly two
    // decimals, so "133%" can only have been "1.33%".
    if let m = firstMatch(#"^(\d+)(\d{2})%$"#, in: result), let value = Double(m[1] + m[2]), value > 100 {
        result = "\(m[1]).\(m[2])%"
    }
    // The panel writes exactly two decimals, so a third that is a 5 is the s suffix: "1.41s" read
    // as "1.415".
    if let m = firstMatch(#"^(\d+\.\d{2})5$"#, in: result) {
        result = m[1] + "s"
    }
    // Likewise a third decimal that is a 9 is the q suffix: "2.44q" read as "2.449".
    if let m = firstMatch(#"^(\d+\.\d{2})9$"#, in: result) {
        result = m[1] + "q"
    }
    // And a third decimal that is a zero is the O suffix, which the game draws as a zero. (A q or
    // Q is now and then read as a zero too; settleSuffixCase tells those apart by size.)
    if let m = firstMatch(#"^(\d+\.\d{2})0$"#, in: result) {
        result = m[1] + "O"
    }
    return result
}

/// Two neighbouring cells are sometimes read as one word with no space between them: an attack
/// and the speed after it as "484.08M5.47". A suffix letter can only end a cell, so a number that
/// carries on after one is two cells.
func splitMergedCells(_ token: String) -> [String] {
    guard let m = firstMatch(#"^(\d+\.\d{2}[KMBTqsOND])(\d+\.\d{2}[KMBTqsOND]?)$"#, in: token) else { return [token] }
    return [m[1], m[2]]
}

let enemyNames = ["Basic", "Fast", "Tank", "Ranged", "Boss", "Protector", "Vampire", "Scatter", "Ray", "Saboteur", "Commander", "Overcharge"]
let columnNames = ["chance", "health", "attack", "speed", "mass"]
/// The enemies that share one draw: their chances total 100, give or take the panel's rounding.
let ordinaryChanceNames = ["Basic", "Fast", "Tank", "Ranged", "Protector"]

/// Digits the recogniser takes for one another in the game's font. Its 6 read as a 5 is by far
/// the commonest ("2.61" as "2.51", wave "6672" as "6572"); the skip counters also show a 3 read
/// as a 5 and a 7 read as a 1.
let lookalikeDigits: [Character: [Character]] = ["5": ["6", "3"], "6": ["5"], "3": ["5"], "1": ["7"], "7": ["1"]]

/// Every spelling of `text` with one or two of its digits exchanged for a lookalike.
func lookalikeSpellings(_ text: String) -> [String] {
    var found: Set<String> = []
    func exchange(_ base: [Character], from start: Int, left: Int) {
        guard left > 0, start < base.count else { return }
        for index in start..<base.count {
            for other in lookalikeDigits[base[index]] ?? [] {
                var next = base
                next[index] = other
                found.insert(String(next))
                exchange(next, from: index + 1, left: left - 1)
            }
        }
    }
    exchange(Array(text), from: 0, left: 2)
    return Array(found)
}

/// Tank, Boss and Protector mass stand alone in their column, so a misread digit there ("14.46"
/// read as "14.45") agrees with nothing. Each is a fixed fraction of Saboteur mass, which is large
/// enough to pin them to the hundredth: 0.0051 and 0.013 on tiers 1, 7 and 20, and 0.0021 for the
/// Protector on tiers 1 to 12.
let massFractionsOfSaboteur: [(name: String, fraction: Double)] = [("Tank", 0.0051), ("Boss", 0.013), ("Protector", 0.0021)]
/// Half a hundredth of display rounding, and a little for the arithmetic.
let massFractionTolerance = 0.0056


func rememberReading(_ reading: Reading) {
    // A panel the Boss alone misfits is right but for the perk's figure, so it says where Basic's health is
    // all the same. (Until 2027-01-01 only a complete reading was taken. The last one was of wave 2648 when
    // Basic reached 1.00Q at wave 3955, and the "Q" of 554 panels was taken for the "q" nearer to it.)
    guard reading.complete || reading.bossAloneMisfits else { return }
    if let text = reading.enemies["Basic"], text.count > 1, let value = panelAmount(text[1]) { lastBasicHealth = value }
    guard reading.complete else { return }
    if let tier = reading.tier, let wave = reading.panelWave {
        // A complete reading has both counters, or the panel showed neither.
        lastSeen = (tier, wave, reading.attackSkips, reading.healthSkips)
        sequenceMisses = 0
    }
}

/// A panel number as a value: "28.39M" is 28,390,000.
func panelAmount(_ text: String) -> Double? {
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?)([KMBTqQsSOND]?)$"#, in: text, caseSensitive: true), let number = Double(m[1]) else { return nil }
    // The suffix after q (1e15) is a capital Q (1e18): Saboteur health reads "1.06Q" by wave 4663
    // on tier 1. After Q come s (1e21) and S (1e24): Boss health reads "1.12s" at wave 6146. Each
    // pair differs only by case; settleSuffixCase and the health multiples deal with one read as
    // the other. After S comes O (1e27): Boss health reads "1.10O" at wave 9598. The game's O is
    // close to its zero and the recogniser returns one ("1.100"); repairNumber turns a third
    // decimal that is a zero back into the suffix. N (1e30) and D (1e33) follow and have not been
    // seen.
    // A letter in the wrong case ("6.04k") is no suffix, and is not passed as the bare number.
    return suffixUnits[m[2]].map { number * $0 }
}

/// The game's suffixes, each as its power of ten: the one table the panel's amounts
/// (`panelAmount`), the health bar's (`healthAmount`) and the cards' (`cardValue`) are read by.
/// It was written out three times, and the three had to be kept the same by hand.
let suffixPowers: [String: Int] = ["": 0, "K": 3, "M": 6, "B": 9, "T": 12, "q": 15, "Q": 18, "s": 21, "S": 24, "O": 27, "N": 30, "D": 33]
/// The same as numbers, written out so that each is the literal it always was (`pow` need not give it).
let suffixUnits: [String: Double] = ["": 1, "K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12, "q": 1e15, "Q": 1e18, "s": 1e21, "S": 1e24, "O": 1e27, "N": 1e30, "D": 1e33]

/// What the "Boss health -X%, but boss speed +50%" perk leaves of the Boss's health (0.29 for
/// -71.0%), from the game's list of perks (Perks.swift).
struct BossPerk: Sendable {
    /// As this battle's list says it; nil until the list has the perk, and again at a new battle.
    private(set) var own: Double? = nil
    /// As any battle of this run last had it listed.
    private(set) var last: Double? = nil
    /// What the Boss is held to: the battle's own figure, and the last one known until its list has
    /// been read. The figure is the account's (the Improve Trade-off Perks lab's), not the battle's,
    /// and a Boss without the perk is still twenty times Basic. A row is judged as it is written, and
    /// a battle's last one waits for its count until the next battle has begun: with the figure let
    /// go there (until 2027-01-01), the last rows of six battles from 2026-12-28 to 2026-12-31 were written
    /// incomplete, and so was the wave a perk was taken at, before its list was read.
    var figure: Double? { own ?? last }

    /// A list of perks has been read: these are its lines.
    mutating func read(_ lines: [String]) {
        own = bossHealthKept(in: lines, before: own)
        last = own ?? last
    }
    mutating func newBattle() { own = nil }
}
/// The driver writes it, and the lanes' cross-checks read it (`cellsAgree`).
let bossPerkKept = Mutex(BossPerk())

/// The part of the Boss's health a list of perks, as read, says the Boss health perk leaves.
/// Nil when no line is that perk, or its figure is not one the perk can have.
func bossHealthKept(in lines: [String]) -> Double? {
    for line in lines {
        guard let m = firstMatch(#"boss\s*health\s*[-–—−]?\s*(\d{2}(?:\.\d+)?)\s*%"#, in: line), let cut = Double(m[1]),
              (50...95).contains(cut) else { continue }
        return 1 - cut / 100
    }
    return nil
}

/// The same once another list has been read, `before` being what the battle's lists have said so
/// far. A perk never leaves a battle: a list without the row is a row missed. (Until 2026-12-22 such
/// a reading took the figure away, and every wave up to the next good one was marked incomplete:
/// 962 waves of the three runs of 2026-12-15 12:27 to 15:58.)
func bossHealthKept(in lines: [String], before: Double?) -> Double? { bossHealthKept(in: lines) ?? before }

struct Reading: Sendable {
    var tier: Int? = nil
    var panelWave: Int? = nil
    var headerWave: Int? = nil
    /// In a tournament the bar above the modal is the heat's, not the battle's: its first number
    /// is not the wave (it ran nine behind the title in the Intro Sprint of 2026-12-05, and every
    /// row was called stale). It is moved here from `headerWave` (see `RowContext`).
    var heatBarWave: Int? = nil
    var enemies: [String: [String]] = [:] // name -> the five column values, as written
    var activeEnemies: Int? = nil
    var spawnRate: Int? = nil
    var attackSkips: Int? = nil
    var healthSkips: Int? = nil
    /// The panel has no Enemy Attack Level Skip or Enemy Health Level Skip row: seen by its pixels,
    /// with neither label in sight (`PanelGlyphs.skipsShown`). A Dissonant run without Utility on
    /// game build 1326 showed neither (out/2026-12-17T14-55-22), and every one of its 210 readings
    /// was held incomplete for the counters it did not have. Its STATS list said 0 skipped of each.
    var skipsNotShown = false
    /// A preparation found the label of either skip counter on the panel (`parseOnce`), whether or
    /// not the number beside it was read: the counters are shown.
    var skipLabelSeen = false
    var rowsFoundByPosition: [String] = []
    var rowsReadAgain: [String] = []
    /// Values the preparations could not agree on (see readPanel). Any leaves the reading incomplete.
    var unsettled: [String] = []
    /// Which reader produced this: "vote" or "match".
    var reader = "vote"
    /// The five ordinary chances were read the same way twice, independently (see
    /// `chancesTotalFits`): a total of 99 or 101 is then the panel's rounding, not a misread.
    var chancesRoundOff = false
    /// The part of the screenshot the panel's text covers, in the recogniser's fractions.
    var panelBox: CGRect? = nil

    var panelOpen: Bool { tier != nil && panelWave != nil }
    /// In a tournament: the bar read as the header is the heat's, and no measure of the panel.
    mutating func takeBarAsHeat() {
        guard let bar = headerWave else { return }
        heatBarWave = bar
        headerWave = nil
    }
    /// A bar read far from the panel's wave is misread, not ahead of it: of 75,428 rows up to
    /// 2026-12-22 the bar was within three waves of the panel on all but 38, and those were 41 waves
    /// off or more ("777" at wave 414, "8862" at 2911).
    mutating func dropFarBar() {
        if let panel = panelWave, let bar = headerWave, abs(bar - panel) > 20 { headerWave = nil }
    }
    var stale: Bool {
        guard let panel = panelWave, let header = headerWave else { return false }
        return abs(header - panel) > 2
    }
    /// What must change for a screenshot to be worth keeping: every chance, and the spawn rate.
    /// Boss is left out: it reads 100% on every boss wave and 0% otherwise, which is not a step.
    var signature: String {
        let chances = enemyNames.filter { $0 != "Boss" }.map { enemies[$0]?.first ?? "?" }.joined(separator: "|")
        return "\(tier ?? -1)|\(chances)|\(spawnRate ?? -1)"
    }
    /// Basic, Fast, Tank, Ranged and Protector share one draw, so their chances total 100. A total
    /// that is off by one is usually a misread digit: the game's 6 has been read as a 5. Not
    /// always: the panel rounds each chance to a whole percent, and in the tournament of
    /// 2026-12-11 it wrote 73% 11% 10% 5% 2% (101) at wave 60 and 89% 6% 1% 1% 2% (99) at wave 1,
    /// 45 waves of two battles. In 43,000 readings of other battles it never did. See
    /// `chancesTotalFits`.
    /// (Added up in hundredths, the panel's finest step: as doubles, chances with decimals that
    /// total 100 can come to a hair under or over it.)
    var ordinaryChancesTotal: Double? {
        var hundredths = 0.0
        for name in ordinaryChanceNames {
            guard let text = enemies[name]?.first, text.hasSuffix("%"), let value = Double(text.dropLast()) else { return nil }
            hundredths += (value * 100).rounded()
        }
        return hundredths / 100
    }
    /// The five ordinary chances, as written.
    var ordinaryChances: [String?] { ordinaryChanceNames.map { enemies[$0]?.first } }
    /// Whether the chances' total passes: exactly 100, or, when the chances were read the same way
    /// twice by independent means (`chancesRoundOff`), within the rounding of five whole percents
    /// (each off by under a half, so the total by at most 2).
    var chancesTotalFits: Bool {
        guard let total = ordinaryChancesTotal else { return false }
        return total == 100 || (chancesRoundOff && abs(total - 100) <= 2)
    }
    /// q and Q are different suffixes, as are s and S, and the recogniser sometimes returns the
    /// wrong case ("4.14S" where the rows beside it read "4.14s"). The wrong case is a thousand
    /// times off, and no health in the panel is that far from Basic health, so the case is settled
    /// by size: Basic, Fast, Ranged and Ray show one health and take the spelling most of them
    /// have; every other row takes whichever case puts it between half and 500 times Basic. The same
    /// rule recovers a suffix read as a zero.
    mutating func settleSuffixCase() {
        let otherCase: [Character: Character] = ["q": "Q", "Q": "q", "s": "S", "S": "s"]
        func flipped(_ text: String) -> String? {
            guard let last = text.last, let other = otherCase[last] else { return nil }
            return String(text.dropLast()) + String(other)
        }
        func health(_ name: String) -> String? {
            guard let values = enemies[name], values.count > 1 else { return nil }
            return values[1]
        }
        let shared = ["Basic", "Fast", "Ranged", "Ray"]
        let spellings = shared.compactMap(health)
        guard var basicText = spellings.max(by: { a, b in spellings.filter { $0 == a }.count < spellings.filter { $0 == b }.count }),
              var basic = panelAmount(basicText), basic > 0 else { return }
        // All four can be read in the wrong case at once, and then every row follows them and the
        // reading agrees with itself a thousand times off. Basic health moves by a few percent a
        // wave, so the last complete reading says which case is right.
        if let anchor = lastBasicHealth, anchor > 0, let other = flipped(basicText), let alternative = panelAmount(other) {
            func near(_ value: Double) -> Bool { value / anchor > 1.0 / 30 && value / anchor < 30 }
            if !near(basic), near(alternative) {
                basicText = other
                basic = alternative
            }
        }
        // With no earlier reading to go by, the rows whose suffix has no other case decide: Boss
        // health "1.10O" is twenty times "55.17S" and twenty thousand times "55.17s".
        if lastBasicHealth == nil, let other = flipped(basicText), let alternative = panelAmount(other) {
            func rowsThatFit(_ base: Double) -> Int {
                enemyNames.filter { name in
                    guard !shared.contains(name), let text = health(name), let own = panelAmount(text) else { return false }
                    let either = [own] + (flipped(text).flatMap(panelAmount).map { [$0] } ?? [])
                    return either.contains { $0 / base >= 0.5 && $0 / base < 500 }
                }.count
            }
            if rowsThatFit(alternative) > rowsThatFit(basic) {
                basicText = other
                basic = alternative
            }
        }
        // A q or Q suffix is also sometimes read as a zero, leaving three decimals ("7.44q" as
        // "7.440"), and the O suffix is drawn as a zero to begin with. The panel writes exactly two
        // decimals, so the third is the suffix, and the same size rule says which one. The row still
        // has to agree with the rows that repeat it.
        for name in enemyNames {
            guard let text = health(name), text.hasSuffix("O") || text.hasSuffix("0"),
                  let m = firstMatch(#"^(\d+\.\d{2})[0O]$"#, in: text) else { continue }
            for suffix in ["q", "Q", "O"] {
                let candidate = m[1] + suffix
                guard let amount = panelAmount(candidate) else { continue }
                let fits = shared.contains(name) ? candidate == basicText : (amount / basic >= 0.5 && amount / basic < 500)
                if fits {
                    enemies[name]?[1] = candidate
                    break
                }
            }
        }
        for name in enemyNames {
            guard let text = health(name), let other = flipped(text) else { continue }
            if shared.contains(name) {
                if other == basicText { enemies[name]?[1] = other }
                continue
            }
            guard let own = panelAmount(text), let alternative = panelAmount(other) else { continue }
            func plausible(_ value: Double) -> Bool { value / basic >= 0.5 && value / basic < 500 }
            if !plausible(own), plausible(alternative) { enemies[name]?[1] = other }
        }
    }

    /// A 6 read as a 5 leaves a well-formed cell that a second look at the row often reads the
    /// same way. Two things say what the cell really shows. Where three or more cells always
    /// match and exactly one differs, the others outvote it. And Tank, Boss and Protector mass
    /// are pinned by Saboteur mass. Either is used only when the cell as read is one or two
    /// lookalike digits away from the value it should have; anything further off is left alone
    /// and the reading stays incomplete.
    mutating func settleRepeatedCells() {
        // Chance 0, health 1, attack 2, speed 3, mass 4.
        let groups: [(names: [String], column: Int)] = [
            (["Vampire", "Scatter", "Ray"], 0),
            (["Basic", "Fast", "Ranged", "Ray"], 1), (["Saboteur", "Commander", "Overcharge"], 1),
            // Ray's attack is not in this group: since build 1320 it is twice the others' (see
            // `cellsAgree`), and as the odd one out it would keep a real slip from being outvoted.
            (["Basic", "Fast", "Tank", "Boss", "Protector", "Vampire"], 2),
            (["Protector", "Vampire", "Ray"], 3),
            (["Basic", "Fast", "Ranged"], 4), (["Saboteur", "Commander", "Overcharge"], 4),
        ]
        for group in groups {
            let cells = group.names.compactMap { name -> String? in
                guard let values = enemies[name], values.count > group.column else { return nil }
                return values[group.column]
            }
            guard cells.count == group.names.count,
                  let majority = cells.first(where: { cell in cells.filter { $0 == cell }.count == cells.count - 1 }),
                  let odd = cells.firstIndex(where: { $0 != majority }),
                  lookalikeSpellings(cells[odd]).contains(majority) else { continue }
            enemies[group.names[odd]]?[group.column] = majority
        }
        guard let saboteur = enemies["Saboteur"], saboteur.count > 4, let whole = panelAmount(saboteur[4]) else { return }
        for (name, fraction) in massFractionsOfSaboteur {
            guard let values = enemies[name], values.count > 4, let mass = panelAmount(values[4]) else { continue }
            func fits(_ value: Double) -> Bool { abs(value - whole * fraction) < massFractionTolerance }
            if fits(mass) { continue }
            let candidates = lookalikeSpellings(values[4]).filter { panelAmount($0).map(fits) ?? false }
            if candidates.count == 1 { enemies[name]?[4] = candidates[0] }
        }
    }

    /// The wave and the two skip counters stand alone on the panel, so nothing in one reading
    /// says a digit of theirs was misread. The reading before does: on one tier the wave only goes
    /// up, and a counter never falls and gains at most one a wave. A value that breaks that is
    /// replaced by the one lookalike spelling that keeps it, or dropped (which leaves the reading
    /// incomplete and its screenshot kept). Three waves in a row that will not fit are taken as
    /// read, since then it is the remembered reading that was wrong.
    mutating func settleBySequence() {
        guard sequenceChecksEnabled, let last = lastSeen, tier == last.tier, var wave = panelWave else { return }
        // Only a wave that went backwards is repaired. A jump forwards is normal when a folder of
        // kept screenshots is read again, and "repairing" one there would corrupt a good reading.
        if wave < last.wave {
            let candidates = Set(lookalikeSpellings(String(wave)).compactMap { Int($0) }.filter { $0 >= last.wave && $0 <= last.wave + 3 })
            if candidates.count == 1, let repaired = candidates.first {
                wave = repaired
                panelWave = repaired
            }
        }
        // A wave below the last one is a new run: nothing carries over.
        guard wave >= last.wave else { return }
        // One a wave, and one more for a counter that moves before the wave number does.
        let room = wave - last.wave + 1
        func settled(_ value: Int?, after previous: Int?) -> Int? {
            guard let value = value else { return nil }
            // After a panel that did not show the counters there is nothing to hold one to.
            guard let previous = previous else { return value }
            if value >= previous, value <= previous + room { return value }
            let candidates = Set(lookalikeSpellings(String(value)).compactMap { Int($0) }.filter { $0 >= previous && $0 <= previous + room })
            return candidates.count == 1 ? candidates.first : nil
        }
        let attack = settled(attackSkips, after: last.attackSkips), health = settled(healthSkips, after: last.healthSkips)
        if (attackSkips != nil && attack == nil) || (healthSkips != nil && health == nil) {
            if lastSequenceMissWave != wave {
                sequenceMisses += 1
                lastSequenceMissWave = wave
            }
            if sequenceMisses >= 3 { return }
        }
        attackSkips = attack
        healthSkips = health
    }

    var complete: Bool { complete(bossHealthKept: bossPerkKept.withLock { $0.figure }) }

    /// The same with the Boss health perk's figure given (`cellsAgree`): for a finished run's rows.
    /// `bossHeld: false` leaves the Boss's health out of what is held (`bossAloneMisfits`).
    func complete(bossHealthKept: Double?, bossHeld: Bool = true) -> Bool {
        // Every row has five cells and every cell reads as the panel writes it: a percentage for
        // the chance, and a number with an optional K M B T q suffix for the rest.
        guard panelOpen, unsettled.isEmpty, spawnRate != nil, countersStand else { return false }
        for name in enemyNames where !rowIsWellFormed(enemies[name] ?? []) { return false }
        return chancesTotalFits && (!crossChecksEnabled || cellsAgree(bossHealthKept: bossHealthKept, bossHeld: bossHeld))
    }

    /// Whether the reading is incomplete for the Boss's health and for nothing else: every cell
    /// well-formed, every other check passed, and the Boss no multiple of Basic the battle's perks
    /// allow. The panel is then right and the perk's figure is not. A level of the Improve
    /// Trade-off Perks lab that finishes while a battle runs raises the perks the battle holds at
    /// once (the Boss health one by half the lab's bonus): on 2026-12-25 at 13:34 the lab went from
    /// level 8 to 9, "Boss health -72.8%" became -73.1%, and the Boss went from 43.52 to 42.97
    /// times Basic at wave 4753 (out/2026-12-25T05-07-30). The list of perks was not read again
    /// until the next perk was taken, and 37 waves running were left to the vote and written
    /// incomplete. See `BossMisfits`.
    var bossAloneMisfits: Bool { bossAloneMisfits(bossHealthKept: bossPerkKept.withLock { $0.figure }) }

    func bossAloneMisfits(bossHealthKept kept: Double?) -> Bool {
        !complete(bossHealthKept: kept) && complete(bossHealthKept: kept, bossHeld: false)
    }

    /// Both skip counters read, or a panel that shows neither (`skipsNotShown`) and none read.
    var countersStand: Bool {
        skipsNotShown ? attackSkips == nil && healthSkips == nil : attackSkips != nil && healthSkips != nil
    }

    /// Whether the title and the table passed their checks, whatever became of the footer. The
    /// footer's counters are the hardest thing on the panel for the recogniser (a lone small
    /// digit), and a reading that is incomplete only for them still says what every glyph of the
    /// table is. The matcher learns from that (see `learnFromVote`).
    var tableStands: Bool {
        let footer: Set<String> = ["spawn rate", "attack skips", "health skips"]
        guard panelOpen, unsettled.allSatisfy({ footer.contains($0) }) else { return false }
        for name in enemyNames where !rowIsWellFormed(enemies[name] ?? []) { return false }
        return chancesTotalFits && (!crossChecksEnabled || cellsAgree)
    }

    /// The panel repeats itself: several rows always show the same health, attack, speed or mass,
    /// and Tank, Boss, Protector and Vampire health are fixed multiples of Basic. A misread digit
    /// in one cell ("13.00" read as "15.00") is well-formed, so only its disagreement with the
    /// cells that should match gives it away.
    ///
    /// These held in every reading on tiers 1 and 7. An enemy-specific lab or a battle condition
    /// could break one legitimately; --no-cross-checks turns them off.
    ///
    /// The Boss row has four forms, from two trade-off perks seen in one tier 1 run. "Boss health
    /// -70.3%, but boss speed +50%" (wave 1500) takes health from 20 times Basic to 5.93 times and
    /// speed from the Protector's to the Tank's. "Bosses have x8 health" (wave 5638) multiplies
    /// either by eight. The -70.3% is that account's figure then, and the perk grows: by 2026-12-11
    /// it was -71.0%, 46.31 times Basic at wave 3690 of a tier 7 run, which -70.3%'s 47.44 did
    /// not let by. Every wave of that battle was then left to the vote, whose load hung text
    /// recognition until the tool gave up. The perk's own figure, from the game's list of perks
    /// (`bossPerkKept`), is let by as well.
    ///
    /// Ray's attack was Basic's in every reading up to game build 1301. From build 1320 (v30) it
    /// is twice Basic's: 3.65B beside 1.82B at wave 1505 and 3.75B beside 1.87B at wave 1521, on
    /// all 13 waves of the Tier 7 run of 2026-12-07 19:21. Either is taken, so a run recorded
    /// before the update still reads complete when it is read again.
    var cellsAgree: Bool { cellsAgree(bossHealthKept: bossPerkKept.withLock { $0.figure }) }

    /// The same, with `bossHealthKept` the part of the Boss's health the battle's "Boss health
    /// -X%" perk leaves (`bossPerkKept`), when the game's list of perks has it.
    func cellsAgree(bossHealthKept: Double?, bossHeld: Bool = true) -> Bool {
        func cell(_ name: String, _ column: Int) -> String? {
            guard let values = enemies[name], values.count > column else { return nil }
            return values[column]
        }
        func same(_ names: [String], _ column: Int) -> Bool {
            let cells = names.map { cell($0, column) }
            return cells.allSatisfy { $0 != nil && $0 == cells[0] }
        }
        func amount(_ text: String?) -> Double? { text.flatMap(panelAmount) }
        // Health 1, attack 2, speed 3, mass 4.
        guard same(["Basic", "Fast", "Ranged", "Ray"], 1), same(["Saboteur", "Commander", "Overcharge"], 1), same(["Vampire", "Scatter"], 1),
              same(["Basic", "Fast", "Tank", "Boss", "Protector", "Vampire"], 2),
              same(["Protector", "Vampire", "Ray"], 3), same(["Tank", "Scatter"], 3), same(["Commander", "Overcharge"], 3),
              same(["Boss", "Protector"], 3) || same(["Boss", "Tank"], 3),
              same(["Basic", "Fast", "Ranged"], 4), same(["Vampire", "Scatter"], 4), same(["Saboteur", "Commander", "Overcharge"], 4),
              // The three elites always share one chance, and no chance is above 100 ("1.33%"
              // read without its point is "133%").
              same(["Vampire", "Scatter", "Ray"], 0),
              enemyNames.allSatisfy({ name in Double((cell(name, 0) ?? "").dropLast()).map { $0 <= 100 } ?? false })
        else { return false }
        guard let basic = amount(cell("Basic", 1)), basic > 0 else { return false }
        // The panel cuts a health to two decimals, so a written "426.70B" stands for anything from
        // there to just under "426.71B" (and half a step below, in case a value is rounded
        // instead). An exact multiple has to fall inside the range the other cell stands for: a
        // looser test lets a 3 read as a 5 through ("2.13T" as "2.15T" beside five times 426.70B).
        // The two Boss forms that come from the -70.3% perk are measured, not exact, and keep 1%.
        // The perk's own figure is held to what it and the two cells can stand for: "1.00Q" is
        // anything up to 1.01Q, and beside it 1% was too little (waves 2493 and 2627 of 2026-12-20
        // 11:59). The list cuts the perk's percentage to one decimal, as it cuts a health to two.
        func range(_ name: String, _ column: Int = 1) -> (low: Double, high: Double)? {
            guard let text = cell(name, column), let m = firstMatch(#"^\d+\.\d{2}([KMBTqsOND]?)$"#, in: text),
                  let value = panelAmount(text), let unit = panelAmount("1" + String(text.suffix(m[1].count))) else { return nil }
            return (value - 0.005 * unit, value + 0.01 * unit)
        }
        func multiple(_ name: String, _ exact: [Double], roughly: [Double] = []) -> Bool {
            guard let health = amount(cell(name, 1)), let own = range(name), let base = range("Basic") else { return false }
            return exact.contains { $0 * base.low * (1 - 1e-6) < own.high && $0 * base.high * (1 + 1e-6) > own.low }
                || roughly.contains { abs(health / basic / $0 - 1) < 0.01 }
        }
        func bossUnderPerk() -> Bool {
            guard let kept = bossHealthKept, let own = range("Boss"), let base = range("Basic") else { return false }
            let least = (kept - 0.001) * base.low * (1 - 1e-6), most = (kept + 0.0005) * base.high * (1 + 1e-6)
            return [20.0, 160.0].contains { times in times * least < own.high && times * most > own.low }
        }
        func massFraction(_ name: String, _ fraction: Double) -> Bool {
            guard let mass = amount(cell(name, 4)), let saboteur = amount(cell("Saboteur", 4)) else { return false }
            return abs(mass - saboteur * fraction) < massFractionTolerance
        }
        // Ray's attack: Basic's as written, or twice it, by the same ranges.
        func rayAttackFits() -> Bool {
            if same(["Basic", "Ray"], 2) { return true }
            guard let own = range("Ray", 2), let base = range("Basic", 2), base.low > 0 else { return false }
            return 2 * base.low * (1 - 1e-6) < own.high && 2 * base.high * (1 + 1e-6) > own.low
        }
        return rayAttackFits() && multiple("Tank", [5]) && multiple("Saboteur", [20]) && (!bossHeld || multiple("Boss", [20, 160], roughly: [5.93, 47.44]) || bossUnderPerk())
            && multiple("Protector", [0.6]) && multiple("Vampire", [2])
            && massFractionsOfSaboteur.allSatisfy { massFraction($0.name, $0.fraction) }
    }
}

/// The whole number in the cell beside `label`: from the words already read, else from a second
/// look at just that cell. Never a number from a neighbouring row.
func numberBeside(_ label: Word, in words: [Word], shot: Shot, as preparation: Preparation) -> Int? {
    let height = lineHeight(of: words)
    let cell = valueCell(beside: label, lineHeight: height)
    // A counter is a whole number and nothing else, so a "g" or "q" in it is a 9: a lone "9" is
    // dropped from the whole screenshot and comes back from its own cell as "g".
    func counter(_ text: String) -> Int? {
        Int(String(repairNumber(text.trimmingCharacters(in: .whitespaces)).map { $0 == "g" || $0 == "q" ? "9" : $0 }))
    }
    for word in words where cell.contains(CGPoint(x: word.box.midX, y: word.box.midY)) {
        if let value = counter(word.text) { return value }
    }
    return readCell(shot, as: preparation, beside: label, lineHeight: height).flatMap(counter)
}

func activeAndSpawnRate(in text: String) -> (active: Int, rate: Int)? {
    // "56 (34)": active enemies, then the spawn rate in brackets.
    let pieces = text.split(separator: " ").map { repairNumber(String($0)) }.joined(separator: " ")
    guard let m = firstMatch(#"^\s*(\d+)\s*\((\d+)\)\s*$"#, in: pieces), let active = Int(m[1]), let rate = Int(m[2]) else { return nil }
    return (active, rate)
}

/// One preparation's reading of the screenshot, and where each enemy row sits in it.
func parseOnce(_ words: [Word], shot: Shot, as preparation: Preparation) -> (reading: Reading, bands: [String: CGRect]) {
    var reading = Reading()
    var panelText: [CGRect] = [] // the title, the enemy rows and the footer labels, for --save-all
    for word in words {
        if reading.panelWave == nil, let m = firstMatch(#"Tier\s*(\d+)\s*[-–—]\s*Wave\s*(\d+)"#, in: word.text) {
            reading.tier = Int(m[1])
            reading.panelWave = Int(m[2])
            panelText.append(word.box)
        }
        // The battle header above the panel: "1602 / 1620".
        if reading.headerWave == nil, word.box.midY > 0.85, let m = firstMatch(#"^\s*(\d+)\s*/\s*(\d+)\s*$"#, in: word.text) {
            reading.headerWave = Int(m[1])
        }
        if reading.spawnRate == nil, let found = activeAndSpawnRate(in: word.text) {
            reading.activeEnemies = found.active
            reading.spawnRate = found.rate
        }
    }
    // The footer is only meaningful with the panel open: the battle screen behind it has its own
    // "Enemy Attack Level Skip" upgrade tile.
    if reading.panelOpen {
        for word in words {
            if word.text.range(of: "Attack Level", options: .caseInsensitive) != nil || word.text.range(of: "Health Level", options: .caseInsensitive) != nil {
                reading.skipLabelSeen = true
            }
            if word.text.range(of: "Attack Level", options: .caseInsensitive) != nil, reading.attackSkips == nil {
                reading.attackSkips = numberBeside(word, in: words, shot: shot, as: preparation)
                panelText.append(word.box)
            }
            if word.text.range(of: "Health Level", options: .caseInsensitive) != nil, reading.healthSkips == nil {
                reading.healthSkips = numberBeside(word, in: words, shot: shot, as: preparation)
                panelText.append(word.box)
            }
            if word.text.range(of: "Active Enemies", options: .caseInsensitive) != nil, reading.spawnRate == nil,
               let text = readCell(shot, as: preparation, beside: word, lineHeight: lineHeight(of: words)), let found = activeAndSpawnRate(in: text) {
                reading.activeEnemies = found.active
                reading.spawnRate = found.rate
            }
        }
    }
    // The twelve enemy rows, top to bottom. A row is normally found by its label. The recogniser
    // sometimes drops a label, leaving five bare values; such a row is accepted only by position,
    // and only when all twelve rows are present and every label that WAS read is in its place.
    var table: [(name: String?, values: [String], band: CGRect)] = []
    let height = lineHeight(of: words)
    for row in groupIntoRows(words) {
        // The strip of the screenshot this row occupies, for a second look at it alone.
        let middle = row.map { $0.box.midY }.reduce(0, +) / CGFloat(row.count)
        let band = CGRect(x: 0.08, y: middle - 1.1 * height, width: 0.9, height: 2.2 * height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        var tokens = row.flatMap { $0.text.split(separator: " ").flatMap { splitMergedCells(repairNumber(String($0))) } }
        // The row's icon is occasionally read as a stray word ("0000") ahead of the label.
        if tokens.count == 7, enemyNames.contains(where: { $0.caseInsensitiveCompare(tokens[1]) == .orderedSame }) {
            tokens.removeFirst()
        }
        guard let first = tokens.first else { continue }
        if let name = enemyNames.first(where: { $0.caseInsensitiveCompare(first) == .orderedSame }) {
            if !table.contains(where: { $0.name == name }) {
                table.append((name, Array(tokens.dropFirst()), band))
                panelText += row.map { $0.box }
            }
        } else if !table.isEmpty, table.count < enemyNames.count, tokens.count == 5, first.contains("%") {
            table.append((nil, tokens, band))
            panelText += row.map { $0.box }
        }
    }
    let inPlace = table.count == enemyNames.count
        && table.enumerated().allSatisfy { $0.element.name == nil || $0.element.name == enemyNames[$0.offset] }
    var bands: [String: CGRect] = [:]
    for (index, entry) in table.enumerated() {
        if let name = entry.name {
            reading.enemies[name] = entry.values
            bands[name] = entry.band
        } else if inPlace {
            reading.enemies[enemyNames[index]] = entry.values
            bands[enemyNames[index]] = entry.band
            reading.rowsFoundByPosition.append(enemyNames[index])
        }
    }

    reading.settleSuffixCase()
    if reading.panelOpen, table.count == enemyNames.count, let first = panelText.first {
        reading.panelBox = panelText.dropFirst().reduce(first) { $0.union($1) }
    }
    return (reading, bands)
}

/// What several readings of one screenshot agree on. A row votes only where it came out
/// well-formed. On the first pass a value stands only if every reading gave it; after that, if at
/// least three did. Anything else is listed in `unsettled`, with the commonest value kept.
func voted(_ reads: [Reading], firstPass: Bool) -> Reading {
    var result = Reading()
    func pick<Value: Hashable>(_ name: String, _ votes: [Value?]) -> Value? {
        let cast = votes.compactMap { $0 }
        guard var top = cast.first else { return nil }
        var counts: [Value: Int] = [:]
        for vote in cast { counts[vote, default: 0] += 1 }
        for vote in cast where counts[vote]! > counts[top]! { top = vote }
        let settled = firstPass ? counts[top]! == reads.count : counts[top]! >= min(3, reads.count)
        if !settled { result.unsettled.append(name) }
        return top
    }
    if let title = pick("wave", reads.map { $0.panelOpen ? [$0.tier!, $0.panelWave!] : nil }) {
        result.tier = title[0]
        result.panelWave = title[1]
    }
    result.headerWave = reads.compactMap { $0.headerWave }.first
    result.panelBox = reads.compactMap { $0.panelBox }.first
    if let footer = pick("spawn rate", reads.map { r in r.spawnRate.map { [r.activeEnemies ?? -1, $0] } }) {
        result.activeEnemies = footer[0] < 0 ? nil : footer[0]
        result.spawnRate = footer[1]
    }
    result.attackSkips = pick("attack skips", reads.map { $0.attackSkips })
    result.healthSkips = pick("health skips", reads.map { $0.healthSkips })
    for name in enemyNames {
        let rows = reads.map { r -> [String]? in
            guard let values = r.enemies[name], rowIsWellFormed(values) else { return nil }
            return values
        }
        if rows.allSatisfy({ $0 == nil }) {
            // No preparation read the row whole: keep the first attempt for the second looks.
            if let attempt = reads.compactMap({ $0.enemies[name] }).first { result.enemies[name] = attempt }
            continue
        }
        result.enemies[name] = columnNames.indices.map { column in
            pick("\(name) \(columnNames[column])", rows.map { $0?[column] }) ?? ""
        }
        if reads.contains(where: { $0.rowsFoundByPosition.contains(name) }) { result.rowsFoundByPosition.append(name) }
    }
    return result
}


func readPanel(_ image: CGImage) -> Reading {
    if readerKind == "match" { return matchPanel(image) }
    guard readerKind == "auto", matcherAvailable else { return votePanel(image) }
    // The matcher is quick and, when it reads a panel completely, was never wrong on the
    // screenshots it was tested on. Anything else goes to the vote: a glyph it is unsure of, a
    // window size its templates do not fit, or no panel at all. What the vote then reads teaches
    // the matcher the drawings it was unsure of.
    var matched = matchPanel(image)
    if matched.complete {
        readerCounts.match += 1
        // The matcher reads the panel's glyphs alone. The bar above the modal ("241 / 250": the
        // perk bar, or a tournament's heat) is what tells a panel a wave behind the battle
        // (`stale`), and the vote reads it with the rest; here it is read from its own strip.
        // (With --reader auto the default since 2026-12-05, it went unread, and a stale panel
        // was taken for the wave its title showed.)
        if matched.headerWave == nil, let m = perkBarWords(in: image).lazy.compactMap({ firstMatch(#"^\s*(\d+)\s*/\s*(\d+)\s*$"#, in: $0.text) }).first {
            matched.headerWave = Int(m[1])
        }
        return matched
    }
    readerCounts.vote += 1
    var voted = votePanel(image)
    // Two readers that share nothing (pictures of glyphs, and the text recogniser) giving the same
    // five chances: a total of 99 or 101 is the panel's rounding (`chancesTotalFits`).
    if !voted.chancesRoundOff, voted.ordinaryChances == matched.ordinaryChances, !voted.ordinaryChances.contains(nil) {
        voted.chancesRoundOff = true
    }
    // Said once a wave: the loop looks at the same wave several times.
    if voted.complete, let wave = voted.panelWave, wave != lastVoteSaidWave {
        lastVoteSaidWave = wave
        print(paint("          · W\(wave) WAVE INFO read by vote" + (matched.unsettled.isEmpty ? "" : " (the matcher was unsure of \(matched.unsettled.prefix(6).joined(separator: ", ")))"), .yellow))
    }
    learnFromVote(image, voted)
    return voted
}

/// The panel in a screenshot by the text recogniser: read several ways, voted on, then checked.
func votePanel(_ image: CGImage) -> Reading {
    let shot = Shot(image)
    var reads: [(reading: Reading, bands: [String: CGRect])] = []
    func read(_ preparation: Preparation) {
        reads.append(parseOnce(recognise(shot, as: preparation), shot: shot, as: preparation))
    }
    /// Several preparations at once, each on its own thread; their readings are kept in the
    /// preparations' order, so the vote is the same as if they had been read one after another.
    func readTogether(_ list: ArraySlice<Preparation>) {
        let results = Gathered<(reading: Reading, bands: [String: CGRect])>(list.count)
        DispatchQueue.concurrentPerform(iterations: list.count) { index in
            let preparation = list[list.startIndex + index]
            results.set(index, parseOnce(recognise(shot, as: preparation), shot: shot, as: preparation))
        }
        reads += results.values.compactMap { $0 }
    }
    read(preparations[0])
    // Nothing to vote on if the panel is not showing.
    guard reads[0].reading.panelOpen else { return reads[0].reading }
    let first = min(3, maxReads)
    readTogether(preparations[1..<first])
    var reading = voted(reads.map { $0.reading }, firstPass: true)
    if !reading.unsettled.isEmpty, maxReads > first {
        readTogether(preparations[first..<min(maxReads, preparations.count)])
        reading = voted(reads.map { $0.reading }, firstPass: false)
    }
    let bands = reads.first(where: { $0.bands.count == enemyNames.count })?.bands ?? reads[0].bands
    // A row that came out whole in only one or two readings has too few votes to settle (small
    // values such as "0.00" are the ones dropped). Its strip is read alone under each preparation
    // for more votes, and the row stands once three agree on every cell.
    for name in enemyNames where reading.unsettled.contains(where: { $0.hasPrefix(name + " ") }) {
        guard let band = bands[name] else { continue }
        var rows = reads.compactMap { $0.reading.enemies[name] }.filter(rowIsWellFormed)
        for preparation in preparations.prefix(maxReads) {
            if let values = rereadRow(shot, as: preparation, band: band, name: name) { rows.append(values) }
        }
        var agreed: [String] = []
        for column in columnNames.indices {
            let cells = rows.map { $0[column] }
            guard let top = agreedCell(cells) else { break }
            agreed.append(top)
        }
        if agreed.count == columnNames.count {
            reading.enemies[name] = agreed
            reading.unsettled.removeAll { $0.hasPrefix(name + " ") }
        }
    }
    // No counter read and no label of one seen: the panel may not show them. Its pixels say
    // (`panelGlyphs`), and only when the rest of its layout is found too. (The recogniser now and
    // then drops a small word, so its silence alone is not taken for a footer without them.)
    if reading.attackSkips == nil, reading.healthSkips == nil, !reads.contains(where: { $0.reading.skipLabelSeen }),
       let pixels = Pixels(image), let glyphs = panelGlyphs(pixels), !glyphs.skipsShown {
        reading.skipsNotShown = true
        reading.unsettled.removeAll { $0 == "attack skips" || $0 == "health skips" }
    }
    guard repairsEnabled else { return reading }

    // Second looks, for what the vote left malformed or at odds with the rest of the panel. Reading
    // one row's strip alone usually gets it right, and the result is taken only if all five cells
    // are well-formed.
    func lookAgain(_ name: String) {
        guard let band = bands[name], let values = rereadRow(shot, as: preparations[0], band: band, name: name) else { return }
        if values != reading.enemies[name] {
            reading.enemies[name] = values
            if !reading.rowsReadAgain.contains(name) { reading.rowsReadAgain.append(name) }
        }
    }
    for name in enemyNames where !rowIsWellFormed(reading.enemies[name] ?? []) { lookAgain(name) }
    if let total = reading.ordinaryChancesTotal, total != 100 {
        // Each row's strip read alone is a second, independent look. When every one gives back
        // the chance the vote had, the total is the panel's rounding (`chancesTotalFits`).
        let before = reading.ordinaryChances
        var again: [String?] = []
        for name in ordinaryChanceNames {
            if let band = bands[name], let values = rereadRow(shot, as: preparations[0], band: band, name: name) {
                again.append(values.first)
                if values != reading.enemies[name] {
                    reading.enemies[name] = values
                    if !reading.rowsReadAgain.contains(name) { reading.rowsReadAgain.append(name) }
                }
            } else {
                again.append(nil)
            }
        }
        reading.chancesRoundOff = again == before && !before.contains(nil)
    }
    reading.settleSuffixCase()
    if crossChecksEnabled, enemyNames.allSatisfy({ rowIsWellFormed(reading.enemies[$0] ?? []) }), !reading.cellsAgree {
        for name in enemyNames { lookAgain(name) }
        reading.settleSuffixCase()
        reading.settleRepeatedCells()
    }
    reading.settleBySequence()
    return reading
}

/// What a cell is taken to say after more votes: the reading most of them gave, when three or
/// more gave it and no other reading was given as often. (The first reading to have three votes
/// once stood, though a later one might have five.)
func agreedCell(_ cells: [String]) -> String? {
    var votes: [String: Int] = [:]
    for cell in cells { votes[cell, default: 0] += 1 }
    guard let top = votes.max(by: { $0.value < $1.value }), top.value >= 3,
          votes.filter({ $0.value == top.value }).count == 1 else { return nil }
    return top.key
}

/// Five cells, each as the panel writes it. The chance is a whole percentage or one with two
/// decimals ("8%", "1.33%"). The other four always carry exactly two decimals and an optional
/// K M B T q suffix ("28.39M", "0.00", "1000.00"), so a dropped point ("2839M") or a suffix read
/// as a digit ("1.638") is not well-formed.
func rowIsWellFormed(_ values: [String]) -> Bool {
    guard values.count == 5, firstMatch(#"^\d+(\.\d{2})?%$"#, in: values[0]) != nil else { return false }
    return values.dropFirst().allSatisfy { firstMatch(#"^\d+\.\d{2}[KMBTqQsSOND]?$"#, in: $0, caseSensitive: true) != nil }
}

/// One enemy row read from its own strip of the screenshot, or nil if that does not give five
/// well-formed cells either.
func rereadRow(_ shot: Shot, as preparation: Preparation, band: CGRect, name: String) -> [String]? {
    guard band.width > 0, band.height > 0 else { return nil }
    // The same strip can garble the same cell again, so a taller and a shorter strip are tried too.
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let strips = [1.0, 1.35, 0.8].map { band.insetBy(dx: 0, dy: band.height * (1 - $0) / 2).intersection(whole) }
    for (strip, level) in strips.flatMap({ strip in [VNRequestTextRecognitionLevel.accurate, .fast].map { (strip, $0) } }) {
        let words = recognise(shot, as: preparation, region: strip, level: level).sorted { $0.box.minX < $1.box.minX }
        var tokens = words.flatMap { $0.text.split(separator: " ").flatMap { splitMergedCells(repairNumber(String($0))) } }
        if let label = tokens.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            tokens = Array(tokens[(label + 1)...])
        } else if tokens.count > 5 {
            tokens = Array(tokens.suffix(5))
        }
        if rowIsWellFormed(tokens) { return tokens }
    }
    return nil
}

/// Rewrites a kept screenshot as just the panel: the text's box and a margin for the row icons,
/// the footer's second lines and the panel's border. Lossless, so it reads the same afterwards.
/// A screenshot whose panel was not found is left whole.
func cropToPanel(_ path: String, _ reading: Reading) {
    guard let image = loadImage(path), let panel = panelOnly(image, reading) else { return }
    writePNG(panel, to: path)
}

/// A screenshot cut down to the panel, or nil if the reading did not find the panel.
func panelOnly(_ image: CGImage, _ reading: Reading) -> CGImage? {
    guard let box = reading.panelBox else { return nil }
    return cropped(image, to: CGRect(x: box.minX - 0.07, y: box.minY - 0.05, width: box.width + 0.10, height: box.height + 0.07)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
}
