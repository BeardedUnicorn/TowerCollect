// Finding the game's window, screenshotting it, and sending it clicks.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import CoreMedia
import ScreenCaptureKit
import Synchronization
import VideoToolbox
import Vision

// MARK: - Finding and capturing the window

struct GameWindow: Sendable {
    let id: CGWindowID
    let bounds: CGRect
    let pid: pid_t
}

/// The window last found, and when. A look asked for it three times and a click twice, each a
/// list of every window on screen (half a millisecond, now and then 80); a window found within
/// `windowCacheSeconds` is taken as still where it was.
private let windowFound = Mutex<(owner: String, window: GameWindow, at: UInt64)?>(nil)
let windowCacheSeconds = 0.5

func findWindow(owner: String) -> GameWindow? {
    // (A test's game: the window its screens are of.)
    if let game = scriptedGame { return game.showing?.window }
    let now = DispatchTime.now().uptimeNanoseconds
    // (Clicks with the real mouse go to the window's place on the screen: they ask every time.)
    if clickMode == .background, let found = windowFound.withLock({ $0 }), found.owner == owner, Double(now - found.at) / 1e9 < windowCacheSeconds { return found.window }
    let window = listWindow(owner: owner)
    windowFound.withLock { $0 = window.map { (owner, $0, now) } }
    return window
}

/// Forgets the window last found: the next `findWindow` lists the windows again.
func forgetWindow() { windowFound.withLock { $0 = nil } }

private func listWindow(owner: String) -> GameWindow? {
    var laps = Laps()
    defer { laps.lap("findWindow") }
    let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: GameWindow? = nil
    for entry in list {
        guard (entry[kCGWindowOwnerName as String] as? String) == owner,
              (entry[kCGWindowLayer as String] as? Int) == 0,
              let number = entry[kCGWindowNumber as String] as? Int,
              let pid = entry[kCGWindowOwnerPID as String] as? Int,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
        if best == nil || bounds.width * bounds.height > best!.bounds.width * best!.bounds.height {
            best = GameWindow(id: CGWindowID(number), bounds: bounds, pid: pid_t(pid))
        }
    }
    return best
}

/// How far back the window sits among the ordinary windows on screen: 0 is on top, and a number
/// that falls means the window has come forward. Background clicks are meant to leave it alone.
func windowRank(_ window: GameWindow) -> Int? {
    let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return nil }
    return list.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        .firstIndex { ($0[kCGWindowNumber as String] as? Int) == Int(window.id) }
}

/// The ordinary windows on screen: those in front of the game's window, and all of them. A window
/// that was in front and is now behind is the game's window having come forward; one that has
/// merely opened or closed in front of it is not, though it changes the rank.
func windowsInFront(of window: GameWindow) -> (inFront: Set<Int>, all: Set<Int>)? {
    let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return nil }
    let numbers = list.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowNumber as String] as? Int }
    guard let place = numbers.firstIndex(of: Int(window.id)) else { return nil }
    return (Set(numbers[..<place]), Set(numbers))
}

/// The window's picture by the system's screenshot command, written to a file. This is the slow
/// way (a process, a PNG written and read back); it is kept for when the quick way fails.
func capture(_ window: GameWindow, to path: String) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    // -x no sound, -o no window shadow, -l capture this window id.
    process.arguments = ["-x", "-o", "-l\(window.id)", path]
    do { try process.run() } catch { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
}

/// Takes the window's picture straight into memory, with ScreenCaptureKit: no process, and no
/// file unless the screenshot turns out to be one that is kept. The window need not be in front.
///
/// A stream of the window is kept running, and a picture is its newest frame, which costs almost
/// nothing. (A single ScreenCaptureKit screenshot, like the screenshot command, took about a
/// second on the game's window; the stream delivers thirty frames a second.) The system sends a
/// frame when the window's content changes, so the newest frame is always what the window shows.
final class WindowCamera: NSObject, SCStreamOutput, @unchecked Sendable {
    // Guards the frame and the stream's state: frames arrive on their own queue.
    private let lock = NSLock()
    private var stream: SCStream? = nil
    /// A stream that is being started and is not yet `stream`. Its first frame is the window as
    /// it is and may be the only one for a while, so its frames are taken from the outset.
    private var starting: SCStream? = nil
    /// (`display` is the pixel scale of the display the window was on when the stream started.)
    private var streaming: (id: CGWindowID, width: Int, height: Int, scale: CGFloat, display: CGFloat?)? = nil
    private var newest: CVPixelBuffer? = nil
    private var newestAt = Date.distantPast
    /// Complete frames so far, the newest's number. A waiter asks for a frame past a number.
    private var frameCount = 0
    /// Signalled on each complete frame, for those waiting on one (`waitForFrame`).
    private let arrived = NSCondition()
    /// When the game was last clicked. A picture must be newer than this: after a background
    /// click the stream was seen to go silent, still holding the frame from before the click.
    private var clickedAt = Date.distantPast

    /// The driver has just clicked in the game: what the stream holds is from before it.
    func clicked() {
        lock.lock()
        clickedAt = Date()
        lock.unlock()
    }
    /// When the system last sent anything, a frame or word that nothing has changed.
    private var heardAt = Date.distantPast
    private let frames = DispatchQueue(label: "window frames")
    /// Stream captures that have failed in a row, and when the stream was given up on.
    private var retry = StreamRetry()
    /// What has changed in how pictures are taken, for the game's thread to record
    /// (`cameraChanged`). Guarded by `lock`.
    private var notes: [[String: Any]] = []
    /// How the last picture was taken, for the checks: "memory" or "file".
    private(set) var lastWay = ""
    /// Why the stream last gave no picture, for the checks.
    private var why = ""
    /// The colour space the screenshot command's pictures are in, once one has been looked at.
    private var colours: String? = nil
    private var coloursKnown = false
    /// While a sweep records the list scrolling (`record`): which frames to keep, and what is done
    /// with each one kept.
    private var recording: (keeper: FrameKeeper, deliver: @Sendable (CGImage, Date) -> Void)? = nil

    /// Hands `deliver` a copy of a frame of the window every `every` seconds or so, on the
    /// stream's own queue, until `stopRecording`. The stream sends a frame whenever the window
    /// changes, thirty a second at most: a list scrolled without a stop is filmed as it goes.
    /// False when the window's pictures are not coming from the stream (it would not start, and
    /// the screenshot command is in use): there is nothing to record then.
    func record(_ window: GameWindow, every: Double, deliver: @escaping @Sendable (CGImage, Date) -> Void) -> Bool {
        // A picture starts the stream for this window if it is not running.
        guard picture(of: window) != nil, lastWay == "memory" else { return false }
        lock.withLock { recording = (FrameKeeper(every: every), deliver) }
        return true
    }

    func stopRecording() {
        lock.withLock { recording = nil }
    }

    /// The number of the newest complete frame (0 before the first).
    var frameNumber: Int { lock.withLock { frameCount } }

    /// Waits until a complete frame newer than `time` has come, woken by its arrival. False when
    /// none came within `timeout`.
    func waitForFrame(newerThan time: Date, timeout: Double) -> Bool {
        let limit = Date().addingTimeInterval(timeout)
        while true {
            if lock.withLock({ newestAt > time }) { return true }
            arrived.lock()
            // (A frame that came between the check and here is caught by the check after the wait.)
            let woken = arrived.wait(until: min(limit, Date().addingTimeInterval(0.05)))
            arrived.unlock()
            if !woken, Date() >= limit { return lock.withLock { newestAt > time } }
        }
    }

    /// Waits until a complete frame after number `number` has come. False when none came within `timeout`.
    func waitForFrame(after number: Int, timeout: Double) -> Bool {
        let limit = Date().addingTimeInterval(timeout)
        while true {
            if lock.withLock({ frameCount > number }) { return true }
            arrived.lock()
            let woken = arrived.wait(until: min(limit, Date().addingTimeInterval(0.05)))
            arrived.unlock()
            if !woken, Date() >= limit { return lock.withLock { frameCount > number } }
        }
    }

    func picture(of window: GameWindow) -> CGImage? {
        // The capture thread never ends: what a picture autoreleases is let go here.
        autoreleasepool { pictureUnpooled(of: window) }
    }

    /// What has changed in how pictures are taken since this was last asked, oldest first.
    func takeNotes() -> [[String: Any]] {
        lock.withLock {
            defer { notes = [] }
            return notes
        }
    }

    private func pictureUnpooled(of window: GameWindow) -> CGImage? {
        let now = Date()
        if retry.shouldTry(at: now) {
            let gaveUpAt = retry.gaveUpAt
            if let image = fromStream(window) {
                if retry.succeeded(), let since = gaveUpAt {
                    lock.withLock { notes.append(["way": "stream", "after": Int(now.timeIntervalSince(since).rounded())]) }
                }
                lastWay = "memory"
                return image
            }
            if retry.failed(at: now) {
                lock.withLock { notes.append(["way": "file", "why": why, "retryIn": Int(StreamRetry.coolDown)]) }
            }
            if environment["TOWER_DRIVE_DEBUG"] != nil {
                FileHandle.standardError.write("  camera: the stream gave no picture (\(why)); failure \(retry.failures) of \(StreamRetry.patience)\n".data(using: .utf8)!)
            }
            stop()
        }
        let path = NSTemporaryDirectory() + "towercollect-\(getpid()).png"
        defer { try? FileManager.default.removeItem(atPath: path) }
        guard capture(window, to: path), let image = loadImage(path) else { return nil }
        // The file is about to go: have the pixels in memory first.
        guard let pixels = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        pixels.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        lastWay = "file"
        return pixels.makeImage()
    }

    private func fromStream(_ window: GameWindow) -> CGImage? {
        lock.lock()
        var current = streaming
        let silentFor = Date().timeIntervalSince(heardAt)
        lock.unlock()
        // A stream for another window, for this one at another size, or one that has gone quiet
        // (the system says so at least once a second while it is alive) is started again.
        // So is one for a window since moved to a display of another pixel scale: its size in
        // points is the same, and its pictures would go on at the old display's scale.
        let display = displayScale(of: window.bounds)
        if let now = current, now.id != window.id || now.width != Int((window.bounds.width * now.scale).rounded())
            || now.height != Int((window.bounds.height * now.scale).rounded()) || silentFor > 5
            || scaleChanged(from: now.display, to: display) {
            why = "restarted: window \(now.id)→\(window.id), \(now.width)x\(now.height) against \(Int((window.bounds.width * now.scale).rounded()))x\(Int((window.bounds.height * now.scale).rounded())), silent \(String(format: "%.1f", silentFor))s"
            if environment["TOWER_DRIVE_DEBUG"] != nil { FileHandle.standardError.write("  camera: \(why)\n".data(using: .utf8)!) }
            stop()
            current = nil
        }
        if current == nil, !start(window) {
            why = "the stream would not start"
            return nil
        }
        // After a click, wait a moment for a frame taken since. If none comes the stream has
        // stalled: a new one starts with the window as it is now. (The game draws about sixty
        // frames a second, every one complete, whether it is running or not, so a frame comes
        // within a sixtieth of a second: measured on 2026-12-05.) The wait is woken by the frame
        // itself, not by polling.
        lock.lock()
        let since = clickedAt
        var fresh = newestAt > since
        lock.unlock()
        if !fresh {
            fresh = waitForFrame(newerThan: since, timeout: 0.3)
            if !fresh {
                // (Not seen since pictures stopped holding the stream's buffers; kept as a guard.)
                if environment["TOWER_DRIVE_DEBUG"] != nil { FileHandle.standardError.write("  camera: no frame since the click; a new stream\n".data(using: .utf8)!) }
                stop()
                guard start(window) else {
                    why = "the stream would not start again"
                    return nil
                }
            }
        }
        // The first frame takes a moment after a start.
        let limit = Date().addingTimeInterval(2)
        var frame: CVPixelBuffer? = nil
        repeat {
            lock.lock()
            frame = newest
            lock.unlock()
            if frame == nil { Thread.sleep(forTimeInterval: 0.01) }
        } while frame == nil && Date() < limit
        guard let buffer = frame else {
            why = "no frame within two seconds of starting"
            return nil
        }
        return copied(buffer)
    }

    /// A frame's pixels, copied out of the stream's buffer into a picture of their own.
    ///
    /// The stream has only a few buffers and reuses them. A picture that merely pointed at one
    /// would hold it for as long as the picture lived, and the tool keeps several pictures at a
    /// time (waiting to be read, or kept for a wave): the stream ran out of buffers and stopped
    /// sending frames. The copy is ten megabytes and takes a millisecond or two.
    private func copied(_ buffer: CVPixelBuffer) -> CGImage? {
        pictureCopied(from: buffer, colours: colours)
    }

    private func start(_ window: GameWindow) -> Bool {
        let id = window.id, bounds = window.bounds
        // The glyph templates were cut from the screenshot command's pictures, and match pixel
        // for pixel. Left to itself a stream gives its frames in another colour space, where
        // nearly every pixel is a little off. So one picture is taken the slow way first, to
        // learn the colour space the stream must use (Display P3 on the screen this was built on).
        if !coloursKnown {
            let path = NSTemporaryDirectory() + "towercollect-colours-\(getpid()).png"
            if capture(window, to: path), let image = loadImage(path) { colours = image.colorSpace?.name as String? }
            try? FileManager.default.removeItem(atPath: path)
            coloursKnown = true
        }
        let colours = self.colours
        let made: (stream: SCStream, width: Int, height: Int, scale: CGFloat)? = waitFor(4) { [self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let found = content.windows.first(where: { $0.windowID == id }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: found)
            let configuration = SCStreamConfiguration()
            // The window at the screen's own resolution, without its shadow or the pointer: what
            // the screenshot command gives with -o, the size the glyph templates were cut at.
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int((bounds.width * scale).rounded())
            configuration.height = Int((bounds.height * scale).rounded())
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            configuration.scalesToFit = false
            configuration.pixelFormat = kCVPixelFormatType_32BGRA
            if let colours = colours { configuration.colorSpaceName = colours as CFString }
            // The game draws about sixty frames a second: a frame is at most a sixtieth old.
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            configuration.queueDepth = 5
            let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
            guard (try? stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)) != nil else { return nil }
            lock.withLock { starting = stream }
            guard (try? await stream.startCapture()) != nil else {
                lock.withLock { if starting === stream { starting = nil } }
                try? stream.removeStreamOutput(self, type: .screen)
                return nil
            }
            return (stream, configuration.width, configuration.height, scale)
        } late: { [self] made in
            // The start took longer than the wait and the caller has gone on without it. Left
            // alone, this stream would run for the rest of the capture, thirty frames a second,
            // with nothing holding it that could stop it.
            lock.withLock { if starting === made.stream { starting = nil } }
            try? made.stream.removeStreamOutput(self, type: .screen)
            let orphan = Unchecked(made.stream)
            Task.detached { try? await orphan.value.stopCapture() }
        }
        guard let made = made else { return false }
        lock.lock()
        stream = made.stream
        starting = nil
        streaming = (id, made.width, made.height, made.scale, displayScale(of: bounds))
        heardAt = Date()
        lock.unlock()
        return true
    }

    private func stop() {
        lock.lock()
        let old = stream
        stream = nil
        starting = nil
        streaming = nil
        newest = nil
        newestAt = .distantPast
        // A new stream's first frame is the window as it is: nothing older is left to mistake.
        clickedAt = .distantPast
        lock.unlock()
        // No more frames from it, whether or not it stops in time.
        if let old = old { try? old.removeStreamOutput(self, type: .screen) }
        if let old = old.map(Unchecked.init) { _ = waitFor(2) { () -> Bool? in try? await old.value.stopCapture(); return true } }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        let status = (attachments?.first?[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:))
        lock.lock()
        // A stream that was stopped or given up on may still have frames on their way.
        guard stream === self.stream || stream === starting else {
            lock.unlock()
            return
        }
        heardAt = Date()
        // Only a complete frame carries a picture; the rest say the window has not changed.
        var kept: (pixels: CVPixelBuffer, at: Date, deliver: @Sendable (CGImage, Date) -> Void)? = nil
        var complete = false
        if status == .complete, let pixels = CMSampleBufferGetImageBuffer(buffer) {
            newest = pixels
            newestAt = Date()
            frameCount += 1
            complete = true
            if var held = recording, held.keeper.keep(at: newestAt) {
                recording = held
                kept = (pixels, newestAt, held.deliver)
            }
        }
        lock.unlock()
        if complete {
            arrived.lock()
            arrived.broadcast()
            arrived.unlock()
        }
        // The copy is made while the stream still lends the buffer: before this returns.
        if let kept = kept, let image = copied(kept.pixels) { kept.deliver(image, kept.at) }
    }
}

/// A frame's pixels as a picture of their own (`WindowCamera.copied`), in memory mapped for it alone
/// and given back to the system the moment the picture is let go.
///
/// The copy was the allocator's until 2026-12-23, and the allocator keeps large blocks it is given
/// back: on the run of 2026-12-23 00:45 the tool stood at 1.1 GB, 750 MB of it some eighty pictures
/// nothing used any more, on a Mac so short of memory that the system gave up drawing parts of
/// the Mac app's window ("Insufficient Memory").
func pictureCopied(from buffer: CVPixelBuffer, colours: String? = nil) -> CGImage? {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    let count = rowBytes * height
    guard count > 0, let pixels = mmap(nil, count, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0), pixels != MAP_FAILED else { return nil }
    memcpy(pixels, base, count)
    guard let provider = CGDataProvider(dataInfo: nil, data: pixels, size: count, releaseData: { _, data, size in munmap(UnsafeMutableRawPointer(mutating: data), size) }) else {
        munmap(pixels, count)
        return nil
    }
    let space = CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() ?? colours.flatMap { CGColorSpace(name: $0 as CFString) } ?? CGColorSpaceCreateDeviceRGB()
    // The stream's frames are blue, green, red, then a byte that is not used.
    let layout = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: space,
                   bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

/// Runs a piece of asynchronous work and waits for it, for a caller that is an ordinary thread.
///
/// The work is not stopped when the wait runs out: it goes on, and what it makes then has no one
/// waiting for it. `late` is given that, to undo it (stop a stream that started too late).
func waitFor<Value>(_ seconds: Double, _ work: @escaping @Sendable () async -> Value?, late: (@Sendable (Value) -> Void)? = nil) -> Value? {
    let box = WaitBox<Value>(), done = DispatchSemaphore(value: 0)
    Task.detached {
        let value = await work()
        let abandoned = box.lock.withLock { () -> Bool in
            if !box.abandoned { box.value = value }
            return box.abandoned
        }
        if abandoned, let value = value { late?(value) }
        done.signal()
    }
    if done.wait(timeout: .now() + seconds) == .success { return box.value }
    // The work may have finished in the moment since: then its value is taken after all.
    return box.lock.withLock {
        if box.value == nil { box.abandoned = true }
        return box.value
    }
}

/// A value handed to another thread on the caller's word that it is safe to: used once, by one
/// thread at a time.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// What `waitFor` hands back across threads: written once, under its lock. `abandoned` is set
/// when the wait ran out first.
final class WaitBox<Value>: @unchecked Sendable {
    let lock = NSLock()
    var value: Value? = nil
    var abandoned = false
}

/// Which frames a recording keeps: one every `every` seconds at the most, the first always.
struct FrameKeeper: Sendable, Equatable {
    var every: Double
    var last: Date? = nil

    mutating func keep(at time: Date) -> Bool {
        if let last = last, time.timeIntervalSince(last) < every { return false }
        last = time
        return true
    }
}

let camera = WindowCamera()

/// When the window's stream is given up on, and when it is tried again. Three pictures in a row
/// that the stream did not give, and the screenshot command takes them; a minute later the
/// stream is tried again, and a minute after that if it still fails.
///
/// It used to be given up on for good. On the run of 2026-12-04 one failure at 16:39 left the
/// last 79 STATS sweeps of a four-hour battle without the stream to film them: they went page by
/// page, about 44 s paused each against about 21 s, and three times as many waves went unseen.
struct StreamRetry: Sendable, Equatable {
    static let patience = 3
    static let coolDown: TimeInterval = 60
    private(set) var failures = 0
    /// When the stream was last given up on; nil while it is in use.
    private(set) var gaveUpAt: Date? = nil

    /// Whether the next picture should be asked of the stream.
    func shouldTry(at now: Date) -> Bool {
        gaveUpAt.map { now.timeIntervalSince($0) >= Self.coolDown } ?? true
    }

    /// The stream gave no picture. True when that is it given up on; a try after the wait that
    /// fails again only starts another wait.
    mutating func failed(at now: Date) -> Bool {
        failures += 1
        if gaveUpAt != nil {
            gaveUpAt = now
            return false
        }
        guard failures >= Self.patience else { return false }
        gaveUpAt = now
        return true
    }

    /// The stream gave a picture. True when it had been given up on: it is back.
    mutating func succeeded() -> Bool {
        defer { failures = 0; gaveUpAt = nil }
        return gaveUpAt != nil
    }
}

/// Records what has changed in how the window's pictures are taken (`cameraChanged`) and says
/// it. The game's thread calls this, once a look.
func reportCamera() {
    for note in camera.takeNotes() {
        recordEvent("cameraChanged", note)
        if note["way"] as? String == "file" {
            print(timePrefix(stamp()) + warning("The window's stream gave no picture three times running (\(note["why"] as? String ?? "?")): pictures are taken the slow way, and STATS is swept page by page. The stream is tried again in a minute."))
        } else {
            print(timePrefix(stamp()) + paint("✓ The window's stream is back after \(note["after"] as? Int ?? 0)s: pictures are taken from it again.", .dim))
        }
    }
}
/// The game window's picture, in memory.
func picture(of window: GameWindow) -> CGImage? {
    // (A test's game: the screen it is showing.)
    if let game = scriptedGame { return game.showing?.image }
    let image = timed("picture") { camera.picture(of: window) }
    // The window may have gone or changed: it is looked for again next time.
    if image == nil { forgetWindow() }
    return image
}

/// Pictures kept by the thread that works the game (a gem look, the perks, the heat, the end of a
/// battle) are written here, one at a time: a whole window's PNG took that thread tens of
/// milliseconds each, at moments a wave was waiting on it. Drained before the run's last lines.
let pictureWriter = Lane("picture writer")

/// Keeps a picture as a PNG at `path`, written on `pictureWriter`. True: the file is on its way
/// (one that could not be written is said when that is found).
@discardableResult
func keepPicture(_ image: CGImage, to path: String) -> Bool {
    pictureWriter.async {
        if !writePNG(image, to: path) { print(warning("A picture could not be written to the run's folder.")) }
    }
    return true
}

/// Writes a picture to a file as a PNG. Lossless, so it reads the same afterwards.
@discardableResult
func writePNG(_ image: CGImage, to path: String) -> Bool {
    // Written beside it under a name of its own, then put in its place: a crash mid-write
    // leaves the file as it was, never half a picture (a crop rewrites its own screenshot).
    let folder = (path as NSString).deletingLastPathComponent
    let partial = (folder.isEmpty ? "" : folder + "/") + ".\((path as NSString).lastPathComponent).\(UUID().uuidString).partial"
    guard let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: partial) as CFURL, "public.png" as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination), rename(partial, path) == 0 else {
        unlink(partial)
        return false
    }
    return true
}

/// One part of a picture, given in the recogniser's fractions (which measure up from the bottom).
func cropped(_ image: CGImage, to box: CGRect) -> CGImage? {
    let width = CGFloat(image.width), height = CGFloat(image.height)
    return image.cropping(to: CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height).integral)
}

/// How a click reaches the game.
///
/// - background: the events are handed to the game's own process. The cursor does not move, the
///   front app does not change, and the game window can sit behind other windows.
/// - screen: a real click at a point on the screen. The cursor goes there and the game window has
///   to be in front and uncovered.
enum ClickMode: String {
    case background, screen
}

/// Sets where in its window an event happened. An event handed straight to a process skips the
/// step where the system works that out, and the game goes by it. The function is part of
/// CoreGraphics but not of its public headers, so it is looked up by name; without it background
/// clicks cannot work and the script says so.
let setWindowLocation: (@convention(c) (CGEvent, CGPoint) -> Void)? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)
}()

func backgroundNotice(active: Bool, _ window: GameWindow) {
    guard sendsToGame else { return }
    NSEvent.otherEvent(with: .appKitDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: Int(window.id), context: nil, subtype: active ? 1 : 2, data1: 0, data2: 0)?.cgEvent?.postToPid(window.pid)
}
/// `located` (by default, every event but a Command one) gives the event its window and its place
/// in it; the Command-click at the corner goes without.
func backgroundMouse(_ type: NSEvent.EventType, at point: CGPoint, command: Bool = false, located: Bool? = nil, _ window: GameWindow) {
    guard sendsToGame else { return }
    if type == .leftMouseDown { backgroundEventNumber += 1 }
    let made = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: Int(window.id), context: nil, eventNumber: backgroundEventNumber, clickCount: 1,
                                  pressure: type == .leftMouseUp ? 0 : 1)
    guard let event = made?.cgEvent else { return }
    if located ?? !command {
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventSubtype, value: 3)
        setWindowLocation?(event, CGPoint(x: point.x - window.bounds.minX, y: point.y - window.bounds.minY))
    }
    event.postToPid(window.pid)
}
/// The end of a background click: the notice an app gets when it stops being active.
func backgroundEnd(_ window: GameWindow) {
    backgroundNotice(active: false, window)
}

/// Which parts of a background click are sent. The default is the sequence the driver uses; the
/// others are for --click-probe, which tries each to see what the game's window does.
struct ClickRecipe: Sendable {
    /// The notices an app gets when it becomes active and when it stops being.
    var notices = true
    /// The Command-click at the window's corner that goes before the press.
    var cornerClick = true
    /// Command held on the press itself. A press without it now and then brought the game's window
    /// forward, to just under the front app's (about one click in a hundred, in a run that logged
    /// it): what an app does with a click on a window of its own that is not its key window. A
    /// Command-click is the one that leaves a window where it is, and the game takes it the same.
    var commandOnPress = true
}

func backgroundBegin(_ window: GameWindow, at point: CGPoint, recipe: ClickRecipe = ClickRecipe()) {
    if recipe.notices { backgroundNotice(active: true, window) }
    if recipe.cornerClick {
        backgroundMouse(.leftMouseDown, at: .zero, command: true, window)
        backgroundMouse(.leftMouseUp, at: .zero, command: true, window)
    }
    backgroundMouse(.mouseMoved, at: point, window)
}

/// One click handed to the game's process.
func backgroundClick(_ window: GameWindow, at point: CGPoint, press: Double = 0.08, recipe: ClickRecipe = ClickRecipe()) {
    backgroundBegin(window, at: point, recipe: recipe)
    backgroundMouse(.leftMouseDown, at: point, command: recipe.commandOnPress, located: true, window)
    Thread.sleep(forTimeInterval: press)
    backgroundMouse(.leftMouseUp, at: point, command: recipe.commandOnPress, located: true, window)
    if recipe.notices { backgroundEnd(window) }
}

func screenMouse(_ type: CGEventType, at point: CGPoint) {
    guard sendsToGame else { return }
    CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}

/// One click. The press is held 0.04 s: the game draws about sixty frames a second and takes a
/// press it has seen on one of them (the speed's bursts press for 0.025 s); it was 0.08 s.
/// `watch` looks at the order of the windows before and after (`watchWindowOrder`): a burst looks
/// once, after its last click, and not twice for each of up to forty.
func click(at point: CGPoint, press: Double = 0.04, watch: Bool = true) {
    // Each click makes several events, and the capture thread never ends to let them go.
    autoreleasepool { clickUnpooled(at: point, press: press, watch: watch) }
}

private func clickUnpooled(at point: CGPoint, press: Double, watch: Bool) {
    defer { camera.clicked() }
    if clickMode == .background, let window = clickWindow {
        if watch { watchWindowOrder(after: "waiting") }
        backgroundClick(window, at: point, press: press)
        lastClickAt = Date()
        if watch { watchWindowOrder(after: "a click") }
        return
    }
    for type in [CGEventType.leftMouseDown, CGEventType.leftMouseUp] {
        screenMouse(type, at: point)
        Thread.sleep(forTimeInterval: press)
    }
}

/// The most clicks one burst makes, whatever is asked: no control of the game's takes more than
/// the speed's forty steps (`speedClicks`), and a count worked out from a misread figure stops here.
let burstLimit = 40

/// Several quick clicks on one spot, for a button that steps a value (the game's speed). In the
/// background the clicks go in one session: the notices and the corner click before the first
/// press and after the last, not around each of them (nine clicks take the speed from x5.0 to
/// x0.0, and a change of speed was most of a second).
func burst(_ point: CGPoint, count: Int, quick: Bool = false, purpose: TapPurpose = .speed) {
    let clicks = min(burstLimit, max(0, count))
    guard clicks > 0 else { return }
    recordTap("burst", at: point, purpose: purpose, count: clicks)
    if clickMode == .background, let window = clickWindow {
        // `quick`: each press and each gap only a little longer than a frame (the game draws sixty a
        // second), 45 ms a click: now and then the game misses one, so only where a click more
        // does no harm (down to x0.0, which it goes no lower than). Otherwise 60 ms a click.
        let (press, gap) = quick ? (0.02, 0.025) : (0.025, 0.035)
        autoreleasepool {
            backgroundBegin(window, at: point)
            for index in 0..<clicks {
                backgroundMouse(.leftMouseDown, at: point, command: true, located: true, window)
                Thread.sleep(forTimeInterval: press)
                backgroundMouse(.leftMouseUp, at: point, command: true, located: true, window)
                if index < clicks - 1 { Thread.sleep(forTimeInterval: gap) }
            }
            backgroundEnd(window)
        }
        lastClickAt = Date()
        camera.clicked()
        watchWindowOrder(after: "a burst of clicks")
        return
    }
    for index in 0..<clicks {
        click(at: point, press: 0.025, watch: index == clicks - 1)
        Thread.sleep(forTimeInterval: 0.035)
    }
}

/// The part of the window the speed control sits in, in the recogniser's fractions. It leaves
/// out the coins multiplier, which is written the same way a little to the left.
let speedStrip = CGRect(x: 0.5, y: 0.40, width: 0.46, height: 0.22)

/// The game's speed and where its text is, from the strip of the window the speed control sits
/// in. Reading just that strip is several times quicker than reading the whole window.
func speedInStrip(_ image: CGImage) -> (value: Double, x: CGFloat, y: CGFloat)? {
    let strip = speedStrip
    for word in recognise(image, region: strip) {
        guard let value = speedValue(of: word.text) else { continue }
        // A region's words are placed within the region: put this one back in the window.
        return (value, strip.minX + word.box.midX * strip.width, strip.minY + word.box.midY * strip.height)
    }
    return nil
}


/// What to do about the pause after each reading of the speed: click "−" enough times to reach
/// zero from the speed shown, read again, and click again if it is not there. Five bursts at
/// most; after that the pause is left to the set-up, which steps the speed down click by click.
struct PauseCheck {
    enum Step: Equatable { case paused, burst(Int), look, unconfirmed }
    private(set) var bursts = 0
    /// `speed` is what the speed control reads now, nil when it could not be read.
    mutating func after(_ speed: Double?) -> Step {
        guard let speed = speed else { return .look }
        if speed <= 0 { return .paused }
        guard bursts < 5 else { return .unconfirmed }
        bursts += 1
        // A step is half a unit or less; clicks past zero do nothing. Forty at the most, and the
        // limit is put on before the figure is made a whole number: the speed is as it was read,
        // and a point dropped from it ("x50") was two hundred clicks, a run of digits a trap.
        let clicks = (speed / 0.25).rounded(.up) + 2
        return .burst(clicks.isFinite ? Int(min(Double(burstLimit), clicks)) : burstLimit)
    }
}

/// --tier: on the main menu, clicks the Difficulty panel's arrows until it shows the tier
/// asked for. Each click is aimed from the tier's word on a fresh look. A tier that will not
/// come up (it is not unlocked, or the menu is not as expected) ends the run before any battle
/// is started: starting the wrong tier is worse than starting none.
///
/// The tier is taken for picked on the second look that shows it (since 2026-12-24; a ticket's price is read
/// twice for the same reason): one look that read another tier's figure as this one's started a battle on the
/// wrong tier, and nothing after it said so.
func pickTier(_ wanted: Int) {
    var last: Int? = nil, stuck = 0, agreed = 0
    for _ in 0..<60 where !stopRequested {
        guard let seen = look() else { pause(0.5); continue }
        guard seen.screen == .mainMenu, let shown = menuTier(in: seen.words) else {
            stuck += 1
            if stuck > 6 { fail("The tier on the main menu could not be read. No battle was started") }
            pause(0.5)
            continue
        }
        guard let step = tierStep(from: shown.tier, to: wanted) else {
            agreed += 1
            if agreed < 2 { pause(0.3); continue }
            print("  " + paint("✓", .green) + " the main menu is on Tier \(wanted)")
            recordEvent("tierPicked", ["tier": wanted])
            return
        }
        agreed = 0
        stuck = shown.tier == last ? stuck + 1 : 0
        if stuck > 3 { fail("Tier \(wanted) did not come up: the main menu stays on Tier \(shown.tier), so it may not be unlocked. No battle was started") }
        last = shown.tier
        tap(seen.point(shown.word, right: step), wait: 0.5, purpose: .menu)
    }
    if !stopRequested { fail("Tier \(wanted) could not be picked on the main menu. No battle was started") }
}

/// What a `battleStarted` says of a battle started from the main menu: what started it, and the tier the menu
/// showed as it was (since 2026-12-24), which the agent's queue holds to the tier it asked for. From a box (RETRY)
/// no tier is said: the menu's is not on it.
func battleStartedFields(by: String, menu words: [Word]) -> [String: Any] {
    guard by != "RETRY", let tier = menuTier(in: words)?.tier else { return ["by": by] }
    return ["by": by, "tier": tier]
}

/// Whether a battle is asked for that only the main menu starts: one on a tier, a Dissonant run, a
/// tournament. (A start after a crash, of a run that had started the battle it was asked for, starts another
/// only with auto-restart on.)
func battleAskedForByTheMenu(_ options: Options) -> Bool {
    guard options.autoStart else { return false }
    return options.tournament || ((options.tier != nil || options.dissonant != nil) && (!options.askedBattleDone || options.autoRestart))
}

/// Pauses the game as the very first thing a driven run does. Everything after it is slow (loading the
/// readers, then the set-up), and until the game is paused waves go by unrecorded: early waves at
/// x5.0 last only a few seconds. One screenshot, one read of the speed strip, then enough quick
/// clicks on "-" to reach zero from the speed shown (clicks past zero do nothing). The set-up
/// that follows confirms the pause and finishes it step by step if the burst fell short.
///
/// Asked to, it starts the battle itself from the main menu, with the cards for it set first
/// (`prepareCards`). `kind` is what the battle is known to be before it is seen (one begun by RETRY).
func pauseAtOnce(app: String, folder: String, foreground: Bool, kind: BattleKind = .unknown) {
    driver.battleKind = kind
    // Read anew for each battle. Left unread here (the modal or a pop-up over the control), the
    // set-up reads it.
    speedFoundRead = false
    guard scriptedGame != nil || (AXIsProcessTrusted() && (foreground || setWindowLocation != nil)) else { return }
    var waiting = false
    var nextStart = Date()
    var unfoldTries = 0
    var tournamentSteps = 0, homeTaps = 0, waysHome = 0
    // The battle the cards have been set for: once for each kind asked for while one is waited for.
    var cardsReadyFor: String? = nil
    var boxesClosed = 0
    // An end box found with RETRY to come: weighed once whether RETRY will do, and gone by HOME where it will not.
    var retryWeighed = false, retryByHome = false
    // The pop-ups closed over whatever is under them, while a battle is looked for.
    var popUpsClosed = 0
    var asked: String { options.tournament ? "usual" : options.dissonant ?? "usual" }
    let giveUp = Date().addingTimeInterval(600)
    /// A battle found in hand, with one asked for (--auto-start --tier, a Dissonant run, a tournament): the one
    /// asked for comes after it, or ends it (`queueAskedBattle`).
    func queueBehindTheBattleFound() {
        guard options.autoStart, options.tier != nil || options.tournament || (!waiting && kind == .unknown && options.dissonant != nil) else { return }
        // (A start after a crash, of a run that had started the battle asked for: this is
        // that battle or one after it, and nothing is queued behind it. A tournament still
        // asked for was not entered: `optionsOnRelaunch` takes out one that was.)
        if options.askedBattleDone, !options.tournament { options.tier = nil } else { queueAskedBattle(found: !waiting) }
    }
    while Date() < giveUp, !stopRequested {
        // (Waiting for a battle is going on, not being stuck: the agent's watch is told so.)
        stampAlive()
        // (Nor is waiting with text recognition out: the run ends itself for `./capture`, as its loop would.)
        restartIfRecognitionIsOut()
        // The phone may ask for a battle on a tier while one is waited for (RemoteCommands.swift).
        // What it asks is tapped in the game's own window, as the rest of the run is.
        if !foreground { clickMode = .background }
        doDriverCommands(at: .waitingForBattle)
        guard let window = findWindow(owner: app), let image = picture(of: window) else {
            settle(0.5)
            continue
        }
        if let speed = speedInStrip(image) {
            clickMode = foreground ? .screen : .background
            clickWindow = window
            // A battle found in hand, with one asked for (--auto-start --tier, or a Dissonant run):
            // this one is recorded, and the one asked for started when it ends, by HOME and the
            // main menu (`restartBattle`); or, --start-when now, it is ended first.
            // (Nor is one the tool has just started itself, `kind`: a tournament entered from a Dissonant farm
            // was taken for a battle found in hand, with the farm's next run to come after it.)
            // (Waited for, only a start not taken yet: one that came in the moment after BATTLE was
            // tapped was lost, and its tier left behind. It comes after this battle.)
            queueBehindTheBattleFound()
            // --keep-speed: the game is put back to the speed it was found at.
            if options.keepSpeed { keepFoundSpeed(speed.value) }
            // The clicks are sent, and then the speed is read again: a battle the script has
            // just started may not be taking clicks yet, and the burst is lost. (It once was
            // sent and never checked: the set-up said "pause sent" over a game still running.)
            let sawAt = Date()
            var check = PauseCheck(), reading: Double? = speed.value, place = speed, confirmed = false
            let limit = Date().addingTimeInterval(6)
            checking: while Date() < limit, !stopRequested {
                switch check.after(reading) {
                case .paused:
                    confirmed = true
                    break checking
                case .burst(let clicks):
                    // The buttons sit either side of the number.
                    burst(pointIn(window, fx: Double(place.x - 0.075), fy: Double(1 - place.y)), count: clicks)
                    settle(0.25)
                case .look:
                    settle(0.1)
                case .unconfirmed:
                    break checking
                }
                if let again = picture(of: window), let now = speedInStrip(again) { reading = now.value; place = now } else { reading = nil }
            }
            pausedAfter = Date().timeIntervalSince(launched)
            driver.pauseReport = (Date().timeIntervalSince(sawAt), check.bursts, confirmed)
            recordEvent("paused", ["seconds": (Date().timeIntervalSince(sawAt) * 100).rounded() / 100, "bursts": check.bursts, "confirmed": confirmed, "speedSeen": speed.value])
            return
        }
        // A battle with its upgrade panel folded away: the speed control has dropped below its
        // strip, and the battle would be waited for while it went on (2026-12-07, four captures).
        // The panel is opened first, and the next look finds the speed and pauses as above.
        // (Three tries, each saying how it went: a panel that will not open is left to the wait below.)
        if unfoldTries < 3, panelFolded(recogniseParts(image, [foldedBand])) {
            unfoldTries += 1
            clickMode = foreground ? .screen : .background
            clickWindow = window
            unfoldUpgradePanel(window, why: "start")
            continue
        }
        // No battle showing. Asked to, the script starts one: the main menu's BATTLE button
        // (--auto-start), or the RETRY of the box a battle ended on (--auto-restart). The click
        // is made again every two seconds while the screen stays.
        if options.autoStart || options.autoRestart, Date() >= nextStart {
            let seen = Look(window: window, image: image, words: recognise(image))
            // The box of a battle that is over, with another asked for: by HOME and the main menu, where its
            // tier, its kind or the tournament is. RETRY starts the old battle again, and the one asked for
            // waited behind all of it.
            // So is one RETRY would start on what the last battle was left with: a card swapped in it, or perks that
            // are not its preset's (`restartBattle` goes by HOME for the same; since 2026-12-27. Until then a capture
            // started, or started again, over the box tapped RETRY whatever the battle before had left).
            if !retryWeighed, options.autoRestart, !battleAskedForByTheMenu(options), tournamentTier(in: seen.words) == nil,
               retryButton(in: seen.words) != nil, homeButton(in: seen.words) != nil {
                retryWeighed = true
                if cardsSwapped() != nil || perksDifferNow() {
                    retryByHome = true
                    options.autoStart = true
                }
            }
            if battleAskedForByTheMenu(options) || retryByHome, homeTaps < 5, let home = homeButton(in: seen.words) {
                homeTaps += 1
                clickMode = foreground ? .screen : .background
                clickWindow = window
                tap(seen.point(home), wait: 1.5, purpose: .menu)
                continue
            }
            let button: (word: Word, name: String)? = options.autoStart && seen.screen == .mainMenu ? battleButton(in: seen.words).map { ($0, "BATTLE") }
                // (Not on a tournament's box, "Tier 5+": another tournament battle takes a ticket.)
                : options.autoRestart && tournamentTier(in: seen.words) == nil ? retryButton(in: seen.words).map { ($0, "RETRY") } : nil
            // The Dissonant Run box left open over the main menu (by a start that was cut short,
            // or by hand): the run is started from it as it stands, its tier as the menu has it.
            if button == nil, options.autoStart, let kind = options.dissonant, dissonantBoostLine(in: seen.words) != nil {
                clickMode = foreground ? .screen : .background
                clickWindow = window
                // The cards are set from the main menu: the box is closed first, and opened again.
                if cardsReadyFor != asked, boxesClosed < 2 {
                    boxesClosed += 1
                    closeDissonantBox(seen)
                    continue
                }
                let started = startDissonantRun(DissonantTab(rawValue: kind))
                guard started.done else { fail("\(started.message ?? "The Dissonant run could not be started"). No battle was started") }
                print(paint("Starting a Dissonant run from its open box: \(started.message ?? "").", .bold, .cyan))
                recordEvent("battleStarted", ["by": "Dissonant Run", "disabled": started.message ?? ""])
                takeEndWaveAsked()
                options.tier = nil
                nextStart = Date().addingTimeInterval(2)
                waiting = true
                continue
            }
            // A tournament asked for from one of its own screens: the main menu first.
            if button == nil, options.autoStart, options.tournament, tournamentSteps < 5, let way = tournamentWayToMenu(seen) {
                tournamentSteps += 1
                clickMode = foreground ? .screen : .background
                clickWindow = window
                tap(way.point, wait: 1.5, purpose: way.purpose)
                continue
            }
            // Another tab of the game, a page or a box over one, with a battle to be started: by the way every
            // other start goes to the Battle tab (`goToHomeTab`; since 2026-12-24). Until then nothing was done
            // from here: the capture waited ten minutes, and ended with a word about the game's speed. (A page
            // opened from a battle's menu goes back to its battle, which the next look finds.)
            if button == nil, options.autoStart, waysHome < 2, case .home = seen.screen {
                waysHome += 1
                clickMode = foreground ? .screen : .background
                clickWindow = window
                let from = seen.screen.name
                if let why = goToHomeTab(.battle).why, !stopRequested {
                    print(timePrefix(stamp()) + warning("The main menu was not reached from \(from): \(why). A battle is waited for."))
                }
                continue
            }
            if let button = button {
                clickMode = foreground ? .screen : .background
                clickWindow = window
                // The cards first, while the main menu shows: a look away from it, and then the rest.
                if button.name == "BATTLE", cardsReadyFor != asked {
                    cardsReadyFor = asked
                    let kind = asked == "usual" ? nil : asked, cardsMoved = prepareCards(dissonant: kind)
                    // Then its perks (PerkLoadout.swift): a tournament has none.
                    let perksMoved = !options.tournament && preparePerks(dissonant: kind)
                    if cardsMoved || perksMoved { continue }
                }
                if button.name == "BATTLE", options.tournament {
                    // A tournament, entered from the main menu: a run of the wrong kind is worse than none.
                    // (Not on a battery that is running out: Power.swift.)
                    if let why = drivingPower.tournamentRefusal { fail("\(why). No battle was started") }
                    let entered = enterTournament(ticketGems: options.ticketGems)
                    guard entered.done else { fail("\(entered.message ?? "The tournament could not be entered"). No battle was started") }
                    recordEvent("battleStarted", ["by": "Tournament"])
                    // With auto-restart on at its end, a farm follows, on the tier the menu was on.
                    driver.farmAfterTournament = Driver.Farm(tier: menuTier(in: seen.words)?.tier, dissonant: nil, onlyWithRestart: true)
                    driver.battleKind = .usual
                    options.tournament = false
                    nextStart = Date().addingTimeInterval(2)
                    waiting = true
                    continue
                }
                if button.name == "BATTLE", let tier = options.tier {
                    // The arrows first; then a fresh look, so BATTLE is clicked where it now is.
                    pickTier(tier)
                    options.tier = nil
                    // (Kept for the set-up, which holds the battle's own title to it: `setUpForStats`.)
                    driver.tierAsked = tier
                    continue
                }
                if button.name == "BATTLE", let kind = options.dissonant {
                    // The Dissonant Run button and its box. A run of the wrong kind is worse than none.
                    let started = startDissonantRun(DissonantTab(rawValue: kind))
                    guard started.done else { fail("\(started.message ?? "The Dissonant run could not be started"). No battle was started") }
                    print(paint("Starting a Dissonant run: \(started.message ?? "").", .bold, .cyan))
                    recordEvent("battleStarted", battleStartedFields(by: "Dissonant Run", menu: seen.words).merging(["disabled": started.message ?? ""]) { first, _ in first })
                    takeEndWaveAsked()
                    nextStart = Date().addingTimeInterval(2)
                    waiting = true
                    continue
                }
                print(paint("Starting a battle: tapping \(button.name).", .bold, .cyan))
                recordEvent("battleStarted", battleStartedFields(by: button.name, menu: seen.words))
                // (RETRY, on a box found as the tool started: what it ended is not known.)
                if button.name == "BATTLE" { driver.battleKind = .usual }
                // No wait here: the speed control is looked for at once, and the pause goes the
                // moment it shows. (The loop's own looks are a fifth of a second apart.)
                tap(seen.point(button.word), wait: 0.2, purpose: button.name == "RETRY" ? .retry : .start)
                nextStart = Date().addingTimeInterval(2)
                waiting = true
                continue
            }
            nextStart = Date().addingTimeInterval(1)
        }
        if !waiting {
            // No speed control. If the modal is open it is only hidden, and the set-up will close
            // the modal and pause. Otherwise no battle is showing yet: wait for one, so the script
            // can be launched first and the battle paused the moment it starts.
            // Either way a battle is in hand, and one asked for comes after it. (Until 2026-12-24 it was queued only
            // where the speed control showed: a capture started over a battle left with its modal open, as a
            // capture that is stopped leaves it, recorded that battle and never started the one asked for.)
            let words = recognise(image)
            if words.contains(where: { firstMatch(titlePattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) { queueBehindTheBattleFound(); return }
            // A pop-up of the game's over it (an upgrade's info, the perks, the heat, ROUND STATS): closed here, and the
            // next look says what is under it. That is a battle, which is then paused at once; or the box a battle
            // ended on, whose PERKS and MORE STATS buttons open the same two, and which is then left by RETRY or HOME
            // as it is when it is met bare. (Until 2026-12-27 any but ROUND STATS was taken for a battle under it and
            // left to the set-up, which closed it, found no speed over an end box, and ended the run; ROUND STATS was
            // closed by nothing, and a battle was waited for under it for ten minutes. A tool started again while it
            // read a battle's end met both. No picture of either is kept: this is by the code.)
            // Not the heat a tournament shows before its battle, which none has started behind.
            let under = Look(window: window, image: image, words: words)
            if popUpsClosed < 3, tournamentStartButton(in: words) == nil, under.popUp != nil, under.popUpClose != nil {
                popUpsClosed += 1
                clickMode = foreground ? .screen : .background
                clickWindow = window
                _ = closePopUp(under)
                continue
            }
            // One that would not close is the set-up's, as before: it reads it, closes it and pauses.
            if tournamentStartButton(in: words) == nil, knownPopUps.contains(where: { $0.name != "Round Stats" && $0.title(in: words) != nil }) { queueBehindTheBattleFound(); return }
            waiting = true
            // (Two lines since 2026-12-24: the news is for the apps too, the key for the terminal alone, `LogLine.terminalOnly`.)
            print(paint("Waiting for a battle to start. Start one now; it will be paused at once.", .bold, .yellow))
            // (Told the agent since 2026-12-24: with the game reached and no battle in it, a start has its answer.)
            recordEvent("waitingForBattle", [:])
            print(paint("(\(outputView == .dashboard ? "q" : "Ctrl-C") to give up.)", .dim))
            fflush(stdout)
        }
        settle(0.2)
    }
}

func pointIn(_ window: GameWindow, fx: Double, fy: Double) -> CGPoint {
    CGPoint(x: window.bounds.minX + window.bounds.width * fx, y: window.bounds.minY + window.bounds.height * fy)
}

/// The display that holds the most of a rectangle, among displays given with their frames.
func holdingMost<ID>(of rect: CGRect, among frames: [(id: ID, frame: CGRect)]) -> ID? {
    func area(_ frame: CGRect) -> CGFloat {
        let shared = frame.intersection(rect)
        return shared.isNull ? 0 : shared.width * shared.height
    }
    guard let most = frames.max(by: { area($0.frame) < area($1.frame) }), area(most.frame) > 0 else { return nil }
    return most.id
}

/// The pixel scale (2 on a Retina display) of the display that holds most of a window.
func displayScale(of bounds: CGRect) -> CGFloat? {
    var count: UInt32 = 0
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    guard CGGetDisplaysWithRect(bounds, 16, &ids, &count) == .success, count > 0 else { return nil }
    let frames = ids.prefix(Int(count)).map { (id: $0, frame: CGDisplayBounds($0)) }
    guard let id = holdingMost(of: bounds, among: frames), let mode = CGDisplayCopyDisplayMode(id), mode.width > 0 else { return nil }
    return CGFloat(mode.pixelWidth) / CGFloat(mode.width)
}

/// Whether a window is on a display of another pixel scale than the one its stream started on.
/// Only when both are known: a scale that cannot be found is no reason to start again.
func scaleChanged(from before: CGFloat?, to now: CGFloat?) -> Bool {
    guard let before = before, let now = now else { return false }
    return abs(before - now) > 0.01
}
