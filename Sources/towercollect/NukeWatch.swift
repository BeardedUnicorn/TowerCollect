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
// Once Nuke is spent its button is gone altogether, and Missile Barrage's takes the first place
// (the third battle of that day, out/2026-12-24T19-42-47: tapped at wave 43, 84 seconds after Demon
// Mode's tap and as its button went; the look after the tap had no yellow frame, and a yellow blast
// crossed the field). Not seen: the button during an Intro Sprint (when the game lets nobody press
// it), with the Recharge Nuke lab, and whether Smart Nuke Automation changes it. So only that yellow
// frame is tapped, a picture is kept before and after each tap, and what the button showed after is said.
//
// When it is tapped. Demon Mode comes first, by its own rules. Nuke is for after it: Second Wind
// has fired, Demon Mode is spent (or is not in the card preset) and is over, by the horns its button
// shows while it runs (`demonHornsShown`), and
// then the tower is under half its health, or one hit of the wave's enemies is as much as it holds. On
// Tier 15 that day Second Wind fired at wave 14, Demon Mode was tapped at wave 16, and the tower
// fell at wave 30, to a Basic, with Nuke unspent. The second battle (out/2026-12-24T19-24-30, with
// this watch on): Second Wind and Demon Mode at wave 33, Demon Mode over at about wave 43, and the
// tower gone at wave 46 from seven times its most health. Nuke was not tapped: the watch took Demon
// Mode to be running still (see `demonHornsShown`), and waited for a health under half that a tower
// ended by one hit never shows. The third (out/2026-12-24T19-42-47), with both put right: Second
// Wind and Demon Mode at wave 33, Nuke at wave 43 ("one hit would end it", 105.49B held against a
// hit of 117B), the end at wave 46, 24 seconds after the tap. The same wave as the battle before.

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

/// Whether Demon Mode is running, by its button: while it runs the frame is gone and the white horns
/// stand in a red ring that runs down; when it is over the button is gone altogether. `at` is the
/// button's middle as the tap found it. White pixels in its place: 609 to 848 while it ran, in the two
/// Tier 15 battles of 2026-12-24, and 0 to 15 once it was over.
///
/// (The ring was what this looked for at first. On the second of those battles,
/// out/2026-12-24T19-24-30, the red outlines of the enemies of waves 44 to 46 crossed the button's
/// place and read as 58 to 188 pixels of ring: Demon Mode was taken to be running for the half
/// minute after it was over, and Nuke was never tapped.)
func demonHornsShown(_ pixels: Pixels, at button: (x: Double, y: Double)) -> Bool {
    let width = Double(pixels.width), height = Double(pixels.height)
    let half = demonFrame.wide * width * 0.35
    let x0 = max(0, Int(button.x * width - half)), x1 = min(pixels.width, Int(button.x * width + half))
    let y0 = max(0, Int(button.y * height - half)), y1 = min(pixels.height, Int(button.y * height + half))
    guard x1 > x0, y1 > y0 else { return false }
    var white = 0
    pixels.data.withUnsafeBufferPointer { data in
        for y in y0..<y1 {
            var i = (y * pixels.width + x0) * 4
            for _ in x0..<x1 {
                if data[i] >= 235, data[i + 1] >= 235, data[i + 2] >= 235 { white += 1 }
                i += 4
            }
        }
    }
    // Of a picture 1284 wide: by the picture's own width.
    return Double(white) >= 300 * (width / 1284) * (width / 1284)
}

/// How long Demon Mode lasts, in the game's seconds, by the card's level, 1 to 7 (the wiki's Cards
/// page, 2026-12-24). What the cards do goes by their levels (the player, the same day): Second Wind's
/// shield 10 to 40 seconds, Demon Mode these, and Nuke the share of the field it destroys.
let demonModeSeconds: [Double] = [180, 200, 220, 240, 260, 280, 300]

/// The level of the Demon Mode card, by the last export that said which cards are in use
/// (`noteCardsInUse`). Nil until one has.
nonisolated(unsafe) var demonModeLevel: Int? = nil

/// The seconds of the game Nuke waits after Demon Mode is spent where its button cannot be looked at
/// (a tap the tool did not make): twice what the card lasts at its level, or at level 7 where the
/// level is not known. Twice, because the clock here is the wall's times the game's speed, and on
/// 2026-12-24 that ran half ahead of the button (78 s at x5 in both battles, for the 260 of a card
/// at level 5).
func nukeAfterDemonSeconds(level: Int?) -> Double {
    2 * (level.flatMap { (1...demonModeSeconds.count).contains($0) ? demonModeSeconds[$0 - 1] : nil } ?? demonModeSeconds[demonModeSeconds.count - 1])
}
/// How long the horns must have been gone, in seconds of the wall: something passing over them hides them for a frame.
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
    /// Where Demon Mode's button was when the tool tapped it: its horns are looked for there.
    ///
    /// Not seen (2026-12-27): whether they stay there. The row closes up when a button to the left goes: with Nuke
    /// spent, Missile Barrage's stands where Nuke's did. Should Missile Barrage's go as it is pressed, with Demon
    /// Mode running, the horns would move a place to the left, be missed here, and Demon Mode taken for over: Nuke
    /// would be tapped while it still runs. That needs --barrage-on-boss, which no run kept has had, and what its
    /// button shows once pressed is in no picture. Looking a place to the left as well is not done blind: Nuke's
    /// and Missile Barrage's own buttons are drawn in white there while they are ready, and would read as horns.
    var demonButton: (x: Double, y: Double)? = nil
    /// Since when the horns have not been seen.
    private var ringGoneSince: Date? = nil
    /// A reading under half whose most the battle's readings do not agree on yet (as Demon Mode's `lastDip`).
    private var lastDip: String? = nil

    /// A look held a tap that one hit asked for, because the Energy Shield is ready to take it.
    private(set) var heldForShield = false
    var shieldHold = ShieldHold()

    /// The Vault's Smart Nuke Automation is owned (LifeSaves.swift): the game presses Nuke itself at
    /// the killing blow, and nothing here taps it. The account's, so a new battle keeps it.
    var leftToGame = false

    mutating func newBattle() {
        let left = leftToGame
        self = NukeWatch()
        leftToGame = left
    }

    var over: Bool { used || taps >= 2 || leftToGame }

    /// One picture at home. `ready` is whether the yellow frame was found; `demon` what Demon Mode's
    /// watch knows (Second Wind fired, Demon Mode spent, the card preset without Demon Mode); `hit`
    /// what one hit of the wave's enemies takes (`DemonWatch.hit`); `speed` what the game goes at.
    /// `shield` is the Energy Shield's charge: with one ready no one hit ends the tower, and that rule waits.
    /// `demonRunning` is whether Demon Mode's horns show, nil where its button's place is not known.
    mutating func look(ready: Bool, secondWind: Bool, demonSpent: Bool, demonOff: Bool, demonRunning: Bool? = nil, demonLevel: Int? = nil,
                       health: HealthRead?, knownMax: String?, hit: (wave: Int, takes: Double)? = nil, speed: Double, shield: ShieldState? = nil, at now: Date) -> NukeStep {
        heldForShield = false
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
        // One hit is as much as the tower holds, overheal and all: on Tier 15 it stood at seven times its
        // most (123.54B / 17.59B at wave 45, out/2026-12-24T19-24-30) and was gone at the next look. No
        // health under half is ever shown there.
        let wouldEnd = (hit?.takes ?? 0) >= current
        heldForShield = wouldEnd && shield == .ready
        let oneHit = wouldEnd && shield != .ready
        // Under half for certain, as Demon Mode's rule has it (the bar cuts its figures to two decimals).
        let digit = lastDigit(of: health.current)
        guard oneHit || (digit > 0 ? current + digit <= most * demonHealthPart : current < most * demonHealthPart) else {
            lastDip = nil
            return .hold
        }
        guard health.max == knownMax || health.max == lastDip else {
            lastDip = health.max
            return .hold
        }
        if oneHit, let hit = hit { return .tap("one hit would end it (\(health.current) / \(health.max), a hit at wave \(hit.wave) is \(String(format: "%.3g", hit.takes)))") }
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
    let button = findNukeButton(pixels), shield = energyShield(pixels)
    let hit = driver.demon.hit.flatMap { takes in driver.demon.attack.map { (wave: $0.wave, takes: takes) } }
    let step = driver.nuke.look(ready: button != nil, secondWind: driver.demon.secondWindFired, demonSpent: driver.demon.isSpent, demonOff: driver.demon.isOff,
                                demonRunning: driver.nuke.demonButton.map { demonHornsShown(pixels, at: $0) }, demonLevel: demonModeLevel, health: health, knownMax: healthTrack.accepted?.text, hit: hit, speed: options.gameSpeed,
                                shield: driver.tournament.isTournament ? nil : shield, at: now)
    if driver.nuke.shieldHold.noted(held: driver.nuke.heldForShield && step == .hold, shield: shield) { tellShieldHold("Nuke", health: health) }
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
    var fields: [String: Any] = ["reason": reason, "buttonAfter": stillReady ? "ready" : "none", "taps": driver.nuke.taps, "shield": shield?.rawValue ?? "none"]
    if let wave = wave { fields["wave"] = wave }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    if kept { fields["file"] = file }
    if keptAfter { fields["fileAfter"] = fileAfter }
    if let saves = driver.lifeSaves { fields["restricted"] = saves.shieldOnlyFatal }
    recordEvent("nukeTap", fields)
    print(timePrefix(stamp()) + paint("☢️ Nuke tapped at wave \(wave.map(String.init) ?? "?"), \(reason): the button showed "
        + (stillReady ? "ready still" : "no frame it knows") + " after the tap.", .bold, .yellow))
}
