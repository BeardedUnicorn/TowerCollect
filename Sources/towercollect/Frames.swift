// Waiting on the screen, not on the clock.
//
// A click used to be followed by a fixed wait (0.25 to 1.2 s), and a drag by a fixed settle (0.3
// to 0.8 s), sized for the slowest case, before a look that cost a whole-window read. The game draws
// about sixty frames a second and the stream hands each one over (GameWindow.swift), so the
// screen can be asked instead: is what the click was for showing yet (`waitUntil`), and has the
// list stopped moving (`waitUntilStill`). Each test is a few pixels or a glyph read of the newest
// frame, made as each frame comes, with a deadline after which the caller goes its slower way.

import CoreGraphics
import Foundation

// MARK: - What a part of the window looks like, in small

/// A part of a picture shrunk to a few cells of grey: enough to tell whether it has changed, and
/// nothing like enough to read. Made in well under a millisecond.
struct RegionSignature: Sendable, Equatable {
    let cells: [UInt8]

    /// How far apart two signatures are: the mean difference of their cells, 0 to 255. Nil when
    /// they are of different sizes.
    func distance(to other: RegionSignature) -> Double? {
        guard cells.count == other.cells.count, !cells.isEmpty else { return nil }
        var sum = 0
        for index in cells.indices { sum += abs(Int(cells[index]) - Int(other.cells[index])) }
        return Double(sum) / Double(cells.count)
    }
}

/// The signature of `region` of `image` (in the recogniser's fractions, measured up from the
/// bottom), as `columns` × `rows` cells of grey.
func regionSignature(_ image: CGImage, region: CGRect, columns: Int = 24, rows: Int = 16) -> RegionSignature? {
    guard columns > 0, rows > 0, let part = cropped(image, to: region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))),
          let context = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    context.interpolationQuality = .medium
    context.draw(part, in: CGRect(x: 0, y: 0, width: columns, height: rows))
    guard let data = context.data else { return nil }
    let bytes = data.bindMemory(to: UInt8.self, capacity: columns * rows)
    return RegionSignature(cells: Array(UnsafeBufferPointer(start: bytes, count: columns * rows)))
}

/// Whether a part of the screen has come to rest: the same, within `tolerance`, on `frames`
/// signatures running. (Playwright's "stable" is the same box on two animation frames running.)
struct StillWatch: Sendable {
    let frames: Int
    let tolerance: Double
    private var last: RegionSignature? = nil
    private var still = 0

    init(frames: Int = 2, tolerance: Double = 2.0) {
        self.frames = max(2, frames)
        self.tolerance = tolerance
    }

    /// Takes the next signature. True when the last `frames` of them were the same.
    mutating func saw(_ signature: RegionSignature) -> Bool {
        defer { last = signature }
        guard let before = last, let distance = signature.distance(to: before) else { return false }
        // `still` counts the signatures running that were the same as the one before them.
        still = distance <= tolerance ? still + 1 : 0
        return still >= frames - 1
    }
}

// MARK: - Waiting on frames

/// The newest picture of the window, then each new one as it comes, until `test` passes on one
/// (given back) or `deadline` seconds have gone by (nil). Each is tested once. Without the stream
/// (pictures by the screenshot command, which has no frames to wait on) a picture is taken every
/// tenth of a second.
func waitUntil(_ label: String, deadline seconds: Double, in window: GameWindow? = nil, _ test: (CGImage) -> Bool) -> CGImage? {
    let clock = TimedScope("wait: " + label)
    defer { clock.end() }
    let limit = Date().addingTimeInterval(seconds)
    var tested: Int? = nil
    while !stopRequested {
        pollStop()
        guard let window = window ?? findWindow(owner: options.app), let image = picture(of: window) else {
            if Date() >= limit { return nil }
            pause(0.05)
            continue
        }
        // Each frame is tested once: a wait that ran out with no new frame (a hitch, a still
        // screen) does not hand the same frame over again, which a test for stillness would take
        // for a frame that had not changed. (Pictures not from the stream have no number: each is new.)
        let number = camera.frameNumber
        let fromStream = camera.lastWay == "memory"
        if !fromStream || number != tested {
            tested = number
            if test(image) { return image }
        }
        if Date() >= limit { return nil }
        // The next frame, or a tenth of a second when none comes (the screen has not changed,
        // or pictures are not from the stream).
        _ = camera.waitForFrame(after: number, timeout: min(0.1, max(0.001, limit.timeIntervalSinceNow)))
    }
    return nil
}

/// Waits until `region` of the window has been still for `frames` frames running (a list that has
/// stopped coasting, a panel done with its animation), and gives the picture that showed it; nil
/// at the deadline. Only for parts of the screen that are still when at rest: the battle itself
/// never is.
func waitUntilStill(_ label: String, region: CGRect, frames: Int = 2, tolerance: Double = 2.0, deadline seconds: Double, in window: GameWindow? = nil) -> CGImage? {
    var watch = StillWatch(frames: frames, tolerance: tolerance)
    return waitUntil("still: " + label, deadline: seconds, in: window) { image in
        guard let signature = regionSignature(image, region: region) else { return false }
        return watch.saw(signature)
    }
}

/// Taps `point`, then waits until `region` has changed from how it was before the tap and has
/// come to rest: the screen has answered. For a tap whose effect shows in a part of the screen
/// that is still at rest (a panel's heading, a card's price). Gives up quietly at the deadline
/// (the look after it says how things stand); it was a fixed wait of 0.25 to 0.4 s.
func tapUntilChanged(_ point: CGPoint, region: CGRect, label: String, deadline: Double = 0.6, in window: GameWindow? = nil, purpose: TapPurpose = .step) {
    let window = window ?? clickWindow
    let before = window.flatMap { picture(of: $0) }.flatMap { regionSignature($0, region: region) }
    tap(point, wait: 0, purpose: purpose)
    var changed = before == nil
    var still = StillWatch(frames: 2)
    _ = waitUntil("a tap answered: " + label, deadline: deadline, in: window) { image in
        guard let signature = regionSignature(image, region: region) else { return false }
        if !changed {
            changed = (before.flatMap { signature.distance(to: $0) } ?? 99) > 3
            return false
        }
        return still.saw(signature)
    }
}
