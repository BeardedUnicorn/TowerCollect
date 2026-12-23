// Filming a list as it is scrolled: one drag without a stop, a frame kept every so often by the
// window's stream, each frame read as it comes.
//
// The STATS sweep was the first list read this way (StatsSections.swift); the perk list and the
// upgrade panel's lists are read the same way now. What differs between them is where the list
// is, how far a press can carry it, what a frame's rows are and what tells two frames' rows are
// the same: `FilmKind` and the reader each list gives. What is the same is here: the presses, the
// spacing of the frames, the reading of them as they come, whether they cover the list, and the
// putting of their rows together.
//
// The recogniser takes one request at a time for the whole program (`RecognitionGate`), so a film
// costs the frames it reads times what each costs: frames are kept so far apart that two in a row
// share a little over a third of the view, not every 0.09 s, and each is read for the list's part
// of the window only.

import CoreGraphics
import Foundation

/// A list to be filmed: where it is and how it is dragged.
struct FilmKind: Sendable {
    var name: String
    /// The part of the window the list scrolls in, in the recogniser's fractions: what is read of a
    /// frame, and what is watched for the list to come to rest.
    var region: CGRect
    /// Where a press begins, as fractions across and down the window.
    var across: Double
    var from: Double
    /// The longest press the list follows, as a fraction of the window's height.
    var longest: Double
    /// How fast it is dragged, in window heights a second, and how far apart the frames kept are,
    /// as a fraction of the list's view.
    var speed: Double
    var spacing: Double
    /// How many anchors two frames in a row must share for nothing to have gone by between them.
    var minShared: Int
    /// Each press begins with a short move, which the list does not follow, so that its first step
    /// is not the one lost (`drag`). A film whose stops are held to their places asks for it: the
    /// STATS film's stood 0.05 of the height short for every press before them without it
    /// (2026-12-07 23:55), 0.16 at Total Enemies, most of the 0.19 that section has to spare.
    var shortFirst = false

    /// The view's height, as a fraction of the window's.
    var view: Double { Double(region.height) }
    /// Seconds between the frames kept.
    var every: Double { FilmCover.frameEvery(spacing: spacing, view: view, speed: speed) }
}

/// Where a film's stop stands, by its picture (`filmList`'s `offBy`).
enum StopCheck: Equatable, Sendable {
    /// Where it was wanted, or near enough that what the stop is for is in view whole.
    case inPlace
    /// Off its place: how much further the list has to go (negative: it went past).
    case off(Double)
    /// The picture does not say.
    case unknown
}

/// One press of a film: how far it carries the list (a fraction of the window's height), in how
/// many steps of how long; and, for a press that ends at a stop, the stop's name: the list is held
/// still under the press there and a frame is taken of it, tagged with the name.
struct FilmPress: Sendable, Equatable {
    var distance: Double
    var steps: Int
    var step: Double
    var stop: String? = nil
}

enum FilmCover {
    /// The presses that carry a list `distance` at an even `speed` (window heights a second): as
    /// few as fit `longest` each, in steps of `step`. A stop (`at`, its distance from the start)
    /// ends a press there, so that the list stands still on that place for a frame.
    static func presses(distance: Double, speed: Double, longest: Double, step: Double = 1.0 / 60, stops: [(name: String, at: Double)] = []) -> [FilmPress] {
        guard distance > 0, speed > 0, longest > 0, step > 0 else { return [] }
        var legs: [(length: Double, stop: String?)] = []
        var from = 0.0
        for stop in stops.sorted(by: { $0.at < $1.at }) where stop.at > from + 1e-6 && stop.at < distance - 1e-6 {
            legs.append((stop.at - from, stop.name))
            from = stop.at
        }
        legs.append((distance - from, nil))
        var presses: [FilmPress] = []
        for leg in legs {
            let count = max(1, Int((leg.length / longest - 1e-9).rounded(.up))), each = leg.length / Double(count)
            let steps = max(2, Int((each / speed / step).rounded()))
            for index in 0..<count { presses.append(FilmPress(distance: each, steps: steps, step: step, stop: index == count - 1 ? leg.stop : nil)) }
        }
        return presses
    }

    /// Seconds between the frames kept, for each to be `spacing` of the list's view (`view`, a
    /// fraction of the window's height) on from the one before at `speed`. The stream sends thirty
    /// frames a second at most.
    static func frameEvery(spacing: Double, view: Double, speed: Double) -> Double {
        guard spacing > 0, view > 0, speed > 0 else { return 0.15 }
        return max(1.0 / 30, spacing * view / speed)
    }

    /// How far a list moved between two frames, by the anchors both show (each an identity and
    /// where it is, as a fraction of the window's height from the top): the middle of what each
    /// moved, down positive. Nil with fewer than `minShared` in common.
    static func shift(from before: [String: Double], to after: [String: Double], minShared: Int) -> Double? {
        let moved = before.compactMap { name, y in after[name].map { $0 - y } }
        return moved.count >= max(1, minShared) ? middle(moved) : nil
    }

    /// Whether frames, in the order taken, cover a list: every two in a row share `minShared`
    /// anchors or more, so nothing went by between them, and the last is at the list's end.
    /// `endSeen` says whether it is, when the list's own order can tell; nil leaves it to the list
    /// having stood still over the last two frames. Nil when they cover it; otherwise why not.
    static func gap(_ frames: [[String: Double]], minShared: Int, endSeen: Bool?) -> String? {
        guard frames.count >= 2 else { return "\(frames.count) frame\(frames.count == 1 ? "" : "s")" }
        var still = false
        for index in 1..<frames.count {
            guard let moved = shift(from: frames[index - 1], to: frames[index], minShared: minShared) else {
                return "nothing in common between frames \(index) and \(index + 1)"
            }
            still = abs(moved) < 0.005
        }
        if let endSeen = endSeen { return endSeen ? nil : "the last frame is not at the list's end" }
        return still ? nil : "the last frame is not at the list's end"
    }

    /// The rows of the frames, in the order taken and each frame's in its own order, as one list.
    /// A row met again (by `key`) is not added twice: `better` says which of the two stands (the
    /// one held, unless told). A frame taken while the list moved has a row cut by each of the
    /// list's edges, which reads as a row of its own: its first and last rows are left to the
    /// frames either side, where they stand whole.
    static func stitch<Row>(_ frames: [(rows: [Row], moving: Bool)], key: (Row) -> String, better: (Row, Row) -> Row = { held, _ in held }) -> [Row] {
        var out: [Row] = []
        var at: [String: Int] = [:]
        for frame in frames {
            let rows = frame.moving && frame.rows.count > 2 ? Array(frame.rows.dropFirst().dropLast()) : frame.rows
            for row in rows {
                let name = key(row)
                if let index = at[name] {
                    out[index] = better(out[index], row)
                } else {
                    at[name] = out.count
                    out.append(row)
                }
            }
        }
        return out
    }
}

/// The frames of a film, each read as it comes, two at a time: the recogniser takes one request
/// at a time, and the second frame's glyphs are cut and spelled while the first is with it.
/// Each frame's picture is let go once it is read, unless the film keeps them (`keepImages`:
/// --stats-survey writes every frame).
final class FilmFrameReader<Read: Sendable>: @unchecked Sendable {
    struct Frame {
        /// The stop the frame was taken at ("top", "end", or a press's stop), nil for one kept
        /// while the list moved.
        var tag: String?
        var image: CGImage?
        var words: [Word]
        var read: Read
        /// When it was taken.
        var at: Date
        var moving: Bool { tag == nil }
    }

    private let lock = NSLock()
    private let queue = OperationQueue()
    private let group = DispatchGroup()
    private let unread: Bool
    private let keepImages: Bool
    private let keepTagged: Bool
    private let reader: @Sendable (CGImage, [Word]?) -> (words: [Word], read: Read)
    private var count = 0
    private var frames: [Int: Frame] = [:]

    /// `reader` reads a frame: its words (given when already read, as for a look made before the
    /// film), and what the list shows on it.
    /// `keepTagged` keeps the pictures of the frames taken at rest (the top, the end, a stop) and
    /// lets the others go. `unread` reads none of them: the film is made for its stops alone
    /// (`SweepFinisher.full`).
    init(_ label: String, atOnce: Int = 2, keepImages: Bool = false, keepTagged: Bool = false, unread: Bool = false,
         reader: @escaping @Sendable (CGImage, [Word]?) -> (words: [Word], read: Read)) {
        queue.name = label
        // The frames that wait hold no thread. (Each had one of its own until 2026-12-23, asleep until
        // its turn came: some thirty for every film.)
        queue.maxConcurrentOperationCount = max(1, atOnce)
        self.unread = unread
        self.keepImages = keepImages
        self.keepTagged = keepTagged
        self.reader = reader
    }

    /// A frame to read, and when it was taken. Frames come from two threads (the stream's kept
    /// frames, and the driver's at a stop), so they are put in the order taken, not the order given.
    func add(_ image: CGImage, words known: [Word]? = nil, tag: String? = nil, at time: Date = Date()) {
        if unread { return }
        let index = lock.withLock { () -> Int in
            defer { count += 1 }
            return count
        }
        group.enter()
        queue.addOperation { [self] in
            defer { group.leave() }
            // (What a reading autoreleases is let go with it, as on a lane: `Lane.run`.)
            autoreleasepool {
                let done = reader(image, known)
                let frame = Frame(tag: tag, image: keepImages || (keepTagged && tag != nil) ? image : nil, words: done.words, read: done.read, at: time)
                lock.withLock { frames[index] = frame }
            }
        }
    }

    /// How many frames have been given so far.
    var given: Int { lock.withLock { count } }

    /// Every frame, read, in the order taken: once all are. (A STATS film was dropped as not
    /// covering the list now and then, two frames given out of turn about a stop.)
    func all() -> [Frame] {
        group.wait()
        return lock.withLock { frames.sorted { ($0.value.at, $0.key) < ($1.value.at, $1.key) }.map { $0.value } }
    }
}

/// The words of a frame's list, read from that part of the frame alone (`recogniseParts`, cut out
/// before it is prepared): what the film readers ask of every frame but a look already read.
func filmWords(_ image: CGImage, regions: [CGRect]) -> [Word] {
    recogniseParts(Shot(image), as: preparations[0], regions: regions)
}

/// Films a list as it is dragged: `presses` made one after another from where `kind` says,
/// without a stop between them, `up` (the finger going up the screen, which brings later rows
/// into view) unless told otherwise, while the stream keeps a frame every `kind.every` seconds for
/// `reader`. A press with a stop is held still at its end, and the picture then goes to the reader
/// tagged with the stop's name; `offBy` says how much further the list has to go to stand where
/// the stop wants it (nil when it does), and it is taken there first. After the last press the list's part of the window is watched
/// until it comes to rest, and that picture goes too, tagged "end". False when the window's
/// pictures are not coming from the stream: there is nothing to film.
@discardableResult
func filmList<Read>(_ kind: FilmKind, in window: GameWindow, presses: [FilmPress], reader: FilmFrameReader<Read>, up: Bool = true,
                    from start: Double? = nil, endWait: Double = 0.6, offBy: ((String, CGImage) -> StopCheck)? = nil,
                    onStop: ((String, CGImage) -> Void)? = nil) -> Bool {
    let clock = TimedScope("film: \(kind.name)"); defer { clock.end() }
    guard !presses.isEmpty, camera.record(window, every: kind.every, deliver: { image, at in reader.add(image, at: at) }) else { return false }
    clickWindow = window
    let x = window.bounds.minX + window.bounds.width * kind.across
    let from = window.bounds.minY + window.bounds.height * (start ?? kind.from)
    for press in presses where !stopRequested {
        let to = from + (up ? -1 : 1) * window.bounds.height * press.distance
        // A stop: the press holds still a moment before its lift, and the list with it.
        drag(from: CGPoint(x: x, y: from), to: CGPoint(x: x, y: to), settle: 0, steps: press.steps, step: press.step, hold: press.stop == nil ? 0 : 0.1, shortFirst: kind.shortFirst)
        if let name = press.stop, var image = picture(of: window) {
            // The list does not always go as far as the presses (`StatsListMap.stopMiss`): a stop
            // that stands off its place is put there by a short press of its own, slowing to a
            // hold, and the picture taken again, until it is in place (three presses at most: one
            // went a whole section past on a loaded Mac, 2026-12-13). The presses after it start
            // from the right place.
            if let offBy = offBy {
                let since = Date()
                var check = offBy(name, image), corrections = 0
                while case .off(let further) = check, corrections < 3, !stopRequested {
                    corrections += 1
                    let begin = window.bounds.minY + window.bounds.height * ((start ?? kind.from) + (further < 0 ? (up ? -0.3 : 0.3) : 0))
                    drag(from: CGPoint(x: x, y: begin), to: CGPoint(x: x, y: begin + (up ? -1 : 1) * window.bounds.height * further),
                         settle: 0, steps: 10, step: 0.015, hold: 0.1, slowing: true)
                    image = picture(of: window) ?? image
                    check = offBy(name, image)
                }
                if corrections > 0 {
                    timings.add(check == .inPlace ? "film: a stop put right" : check == .unknown ? "film: a stop put right, its place then not told" : "film: a stop still off its place",
                                Date().timeIntervalSince(since))
                }
            }
            reader.add(image, tag: name)
            onStop?(name, image)
        }
    }
    let rest = waitUntilStill("\(kind.name) at its end", region: kind.region, frames: 3, deadline: endWait, in: window)
    camera.stopRecording()
    if let rest = rest ?? picture(of: window) { reader.add(rest, tag: "end") }
    return true
}

/// Swipes a list quickly `count` times towards its top (or its end), so that it coasts on after
/// each and the end stops it; then waits for it to come to rest. The picture at rest, nil when it
/// did not come to rest in time.
@discardableResult
func flingList(_ kind: FilmKind, in window: GameWindow, towardsTop: Bool = true, count: Int = 3) -> CGImage? {
    let top = 1 - Double(kind.region.maxY) + 0.04, bottom = 1 - Double(kind.region.minY) - 0.04
    clickWindow = window
    let high = pointIn(window, fx: kind.across, fy: top), low = pointIn(window, fx: kind.across, fy: bottom)
    for index in 0..<count where !stopRequested {
        drag(from: towardsTop ? high : low, to: towardsTop ? low : high, settle: index < count - 1 ? 0.1 : 0, steps: 4, step: 0.012, hold: 0)
    }
    return waitUntilStill("\(kind.name) after a fling", region: kind.region, frames: 3, deadline: 0.8, in: window)
}
