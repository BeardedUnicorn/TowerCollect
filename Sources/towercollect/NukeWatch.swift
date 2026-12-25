// Nuke: its button found on the battle screen and tapped once Demon Mode is over and the tower is
// about to fall again. With --demon-on-second-wind, as Demon Mode's own watch is.
//
// Nuke (a card) is turned on by hand, by its button on the battle screen, once a battle unless its
// lab makes it recharge: it destroys a share of the enemies on the field (25% to 100% by the card's
// level) and the tower cannot die for 15 seconds after (the wiki's Cards page, 2026-12-24). It had
// been in no card preset since the tournaments of the first week of December, and nothing pressed it.
//
// The button, as the Tier 15 battle of 2026-12-24 showed it (out/2026-12-24T18-42-05, Rush cards
// with Nuke in, a picture of the window every three seconds, 1284 by 1902): the first of the row
// of buttons over the stat panels, its frame of the size of Demon Mode's and yellow, about
// (245, 228, 110), from 142 to 270 across and 896 to 985 down, so its middle at 0.160 across and
// 0.494 down; a bomb over three small rings drawn in white inside. Missile Barrage's green frame is
// next (0.278), then Demon Mode's (0.395): a card preset without Nuke has those two one place to
// the left. The frame was the same from wave 1 to the battle's end at wave 30: nothing pressed it.
//
// Not seen: the button once Nuke is spent, the button during an Intro Sprint (when the game lets
// nobody press it), and whether Smart Nuke Automation changes it. So only that yellow frame is
// tapped, a picture is kept before and after each tap, and what the button showed after is said: the
// first battle with a tap is where the rest is learned from.
//
// When it is tapped. Demon Mode comes first, by its own rules. Nuke is for after it: Second Wind
// has fired, Demon Mode is spent (or is not in the card preset) and is over, by the ring its button
// shows while it runs (`demonRingShown`), and
// then the tower is under half its health, or a boss is alive one hit of which would end it. On
// Tier 15 that day Second Wind fired at wave 14, Demon Mode was tapped at wave 16, and the tower
// fell at wave 30, to a Basic, with Nuke unspent.

import CoreGraphics
import Foundation

@inline(__always) private func isNukeFrame(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    r >= 225 && g >= 200 && (60...160).contains(b) && Int(r) - Int(b) >= 80 && Int(g) - Int(b) >= 70
}

/// Nuke's button, ready to be pressed: its yellow frame's middle, across as a fraction of the
/// width and down as a fraction of the height, and the pixels of frame it was found by.
struct NukeButton: Sendable, Equatable {
    var x: Double
    var y: Double
    var frame: Int
}

/// Nuke's button in a picture of the battle screen with the modal closed, when it shows ready. Nil
/// when no yellow frame of the buttons' size is there: no Nuke in the card preset, or a look of the
/// button that has not been seen.
func findNukeButton(_ pixels: Pixels) -> NukeButton? {
    findButtonFrame(pixels, isFrame: isNukeFrame).map { NukeButton(x: $0.x, y: $0.y, frame: $0.frame) }
}

/// Whether Demon Mode is running, by its button: while it runs the frame is gone and a red ring,
/// about (230, 50, 100), runs down round the horns; once it is over the horns stand alone. `at` is
/// the button's middle as the tap found it. Pixels of ring in the button's place: 368 and 348 early
/// in the run of 2026-12-24, 116 with a sixth of the ring left, 16 and none once it was over.
func demonRingShown(_ pixels: Pixels, at button: (x: Double, y: Double)) -> Bool {
    let width = Double(pixels.width), height = Double(pixels.height)
    let halfWide = demonFrame.wide * width * 0.6, halfTall = demonFrame.tall * width * 0.75
    let x0 = max(0, Int(button.x * width - halfWide)), x1 = min(pixels.width, Int(button.x * width + halfWide))
    let y0 = max(0, Int(button.y * height - halfTall)), y1 = min(pixels.height, Int(button.y * height + halfTall))
    guard x1 > x0, y1 > y0 else { return false }
    var ring = 0
    pixels.data.withUnsafeBufferPointer { data in
        for y in y0..<y1 {
            var i = (y * pixels.width + x0) * 4
            for _ in x0..<x1 {
                if data[i] >= 200, data[i + 1] <= 90, (60...140).contains(data[i + 2]) { ring += 1 }
                i += 4
            }
        }
    }
    return ring >= 60
}

/// How long Demon Mode lasts, in the game's seconds, by the card's level, 1 to 7 (the wiki's Cards
/// page, 2026-12-24). What the cards do goes by their levels (the player, the same day): Second Wind's
/// shield 10 to 40 seconds, Demon Mode these, and Nuke the share of the field it destroys.
let demonModeSeconds: [Double] = [180, 200, 220, 240, 260, 280, 300]

/// The level of the Demon Mode card, by the last export that said which cards are in use
/// (`noteCardsInUse`). Nil until one has.
nonisolated(unsafe) var demonModeLevel: Int? = nil

/// The seconds of the game Nuke waits after Demon Mode is spent where its ring cannot be looked for
/// (a tap the tool did not make): twice what the card lasts at its level, or at level 7 where the
/// level is not known. Twice, because the clock here is the wall's times the game's speed, and on
/// 2026-12-24 that ran a third to a half ahead of the ring (68 s at x5 or x6 for the 260 of a card
/// at level 5).
func nukeAfterDemonSeconds(level: Int?) -> Double {
    2 * (level.flatMap { (1...demonModeSeconds.count).contains($0) ? demonModeSeconds[$0 - 1] : nil } ?? demonModeSeconds[demonModeSeconds.count - 1])
}
/// How long the ring must have been gone, in seconds of the wall: something passing over it hides it for a frame.
let nukeRingGoneSeconds = 1.5

enum NukeStep: Sendable, Equatable {
    case hold
    case tap(String)
}

/// Follows Nuke through a battle: whether it is due, and what became of its taps.
struct NukeWatch: Sendable {
    /// Taps made this battle: two at the most.
    private(set) var taps = 0
    /// Tapped, and the frame then no longer showed ready.
    private(set) var used = false
    /// When Demon Mode was first seen spent this battle, and the game's seconds counted since.
    private var demonSpentAt: Date? = nil
    private var counted: (seconds: Double, at: Date)? = nil
    /// Where Demon Mode's button was when the tool tapped it: its ring is looked for there.
    var demonButton: (x: Double, y: Double)? = nil
    /// Since when the ring has not been seen.
    private var ringGoneSince: Date? = nil
    /// A reading under half whose most the battle's readings do not agree on yet (as Demon Mode's `lastDip`).
    private var lastDip: String? = nil

    mutating func newBattle() { self = NukeWatch() }

    var over: Bool { used || taps >= 2 }

    /// One picture at home. `ready` is whether the yellow frame was found; `demon` what Demon Mode's
    /// watch knows (Second Wind fired, Demon Mode spent, the card preset without Demon Mode); `boss`
    /// whether a boss is alive one hit of which would end the tower; `speed` what the game goes at.
    /// `demonRunning` is whether Demon Mode's ring shows, nil where its button's place is not known.
    mutating func look(ready: Bool, secondWind: Bool, demonSpent: Bool, demonOff: Bool, demonRunning: Bool? = nil, demonLevel: Int? = nil,
                       health: HealthRead?, knownMax: String?, boss: Bool, speed: Double, at now: Date) -> NukeStep {
        guard !over, secondWind, demonSpent || demonOff else { return .hold }
        if demonSpent, let running = demonRunning {
            if running { ringGoneSince = nil; return .hold }
            let since = ringGoneSince ?? now
            ringGoneSince = since
            guard now.timeIntervalSince(since) >= nukeRingGoneSeconds else { return .hold }
        } else if demonSpent {
            // The game's seconds since Demon Mode was spent: each stretch between two pictures at the speed of the later.
            if demonSpentAt == nil { (demonSpentAt, counted) = (now, (0, now)) }
            if let before = counted { counted = (before.seconds + max(0, now.timeIntervalSince(before.at)) * max(speed, 0), now) }
            guard (counted?.seconds ?? 0) >= nukeAfterDemonSeconds(level: demonLevel) else { return .hold }
        }
        guard ready else { return .hold }
        guard let health = health, let current = panelAmount(health.current), let most = panelAmount(health.max), most > 0, current > 0 else { return .hold }
        if boss { return .tap("a boss is alive, and one hit of it would end the tower (\(health.current) / \(health.max))") }
        // Under half for certain, as Demon Mode's rule has it (the bar cuts its figures to two decimals).
        let digit = lastDigit(of: health.current)
        guard digit > 0 ? current + digit <= most * demonHealthPart : current < most * demonHealthPart else {
            lastDip = nil
            return .hold
        }
        guard health.max == knownMax || health.max == lastDip else {
            lastDip = health.max
            return .hold
        }
        return .tap("health \(Int((current / most * 100).rounded(.down)))% (\(health.current) / \(health.max))")
    }

    /// The button was tapped, and after the tap showed ready still or no longer.
    mutating func tapped(stillReady: Bool) {
        taps += 1
        if !stillReady { used = true }
    }
}

// MARK: - In the run

/// Whether Nuke's button is looked for on the frames at home: Second Wind has fired this battle,
/// Demon Mode is spent or not in the card preset, and Nuke has not been.
var nukeWatchOn: Bool {
    options.demonOnSecondWind && !driver.nuke.over && driver.demon.secondWindFired && (driver.demon.isSpent || driver.demon.isOff)
}

/// One frame at home with the watch on: the button found by its pixels, and tapped when
/// `NukeWatch.look` says. A picture before the tap and one after are kept, and `nukeTap` says what
/// each showed and why it was tapped.
func nukeFrame(_ image: CGImage, pixels: Pixels, health: HealthRead?, in window: GameWindow, at now: Date) {
    let button = findNukeButton(pixels)
    let boss = health.map { read in driver.demon.bossEnds(alive: { bossBarShown(pixels) }, read, knownMax: healthTrack.accepted?.text) } ?? false
    let step = driver.nuke.look(ready: button != nil, secondWind: driver.demon.secondWindFired, demonSpent: driver.demon.isSpent, demonOff: driver.demon.isOff,
                                demonRunning: driver.nuke.demonButton.map { demonRingShown(pixels, at: $0) }, demonLevel: demonModeLevel, health: health, knownMax: healthTrack.accepted?.text, boss: boss, speed: options.gameSpeed, at: now)
    guard case .tap(let reason) = step, let button = button else { return }
    let wave = driver.waveNow
    let stampName = captureStamp().name
    let file = "nuke-\(stampName).png", fileAfter = "nuke-after-\(stampName).png"
    let kept = keepPicture(image, to: "\(outDir)/\(file)")
    tap(pointIn(window, fx: button.x, fy: button.y), wait: 0, purpose: .nuke)
    // The button changes once the tap is taken: watched for, 0.4 s at the most.
    let after = waitUntil("Nuke's button after the tap", deadline: 0.4, in: window) { image in
        Pixels(image).flatMap(findNukeButton) == nil
    } ?? picture(of: window)
    let stillReady = after.flatMap { Pixels($0) }.flatMap(findNukeButton) != nil
    let keptAfter = after.map { keepPicture($0, to: "\(outDir)/\(fileAfter)") } ?? false
    driver.nuke.tapped(stillReady: stillReady)
    var fields: [String: Any] = ["reason": reason, "buttonAfter": stillReady ? "ready" : "none", "taps": driver.nuke.taps]
    if let wave = wave { fields["wave"] = wave }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    if kept { fields["file"] = file }
    if keptAfter { fields["fileAfter"] = fileAfter }
    recordEvent("nukeTap", fields)
    print(timePrefix(stamp()) + paint("☢️ Nuke tapped at wave \(wave.map(String.init) ?? "?"), \(reason): the button showed "
        + (stillReady ? "ready still" : "no frame it knows") + " after the tap.", .bold, .yellow))
}
