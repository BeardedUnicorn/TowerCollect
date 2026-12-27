// Missile Barrage: its button found on the battle screen, and pressed at a boss whose hit would end
// the tower. With --barrage-on-boss.
//
// Missile Barrage is a lab's ability, not a card: once a battle, by hand, it launches a barrage of
// missiles at the same time, 20 of them, or 25 to 50 with the Missile Barrage Quantity lab; the
// Recharge Missile Barrage lab (from Tier 14 wave 60) lets it charge again after 1,500 to 200 waves
// (the wiki's Lab/Missile Barrage pages, 2026-12-26). The player's export of that day has the lab
// at level 1 and the other two at 0. Until then nothing here pressed it: its button was known as
// Nuke's neighbour only, and stood ready through every battle.
//
// The button, in the pictures kept of the Tier 15 battles of 2026-12-24 (Tests/Fixtures/buttons,
// 1284 by 1902): a frame of the size of Nuke's and Demon Mode's, pale green, about (208, 255, 214),
// five pixels thick in a green glow, three missiles drawn in white inside. With the Nuke card in
// the card preset it is the second of the row, from 290 to 422 across and 896 to 985 down, so its
// middle at 0.277 across and 0.494 down; without Nuke, and once Nuke is spent, it is the first
// (0.161). Not seen: the button once it is pressed, during an Intro Sprint (when Nuke's and Demon
// Mode's are drawn dull), and with the recharge lab. So only that pale green frame is tapped, a
// picture is kept before and after each tap, and what the button showed after is said.
//
// When it is pressed (the player's rule, 2026-12-26): at the first boss that threatens. A boss is
// alive (the Boss Stats bar shows) and one hit of it is as much as the tower holds, with the
// Defense % read and an earlier boss outlasted, which is what Demon Mode's watch asks of a boss
// before Second Wind (`BossHits`, DemonMode.swift). It is no life save: it waits for none of them,
// and is not held for the Energy Shield. In a tournament the rule is the same.
//
// Not verified in a battle. What the missiles did is in rows the film of STATS already reads:
// Damage / Smart Missiles and Enemies Destroyed By / Smart Missiles, in the sweeps either side of
// the tap. The wiki says Smart Missiles deal a multiple of the tower's damage, and does not say the
// barrage's are the same.

import CoreGraphics
import Foundation

@inline(__always) private func isBarrageFrame(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    g >= 235 && (170...232).contains(r) && (170...236).contains(b) && Int(g) - Int(r) >= 20 && Int(g) - Int(b) >= 18
}

/// Missile Barrage's button, ready to be pressed: its pale green frame's middle, across as a
/// fraction of the width and down as a fraction of the height, and the pixels of frame it was
/// found by.
struct BarrageButton: Sendable, Equatable {
    var x: Double
    var y: Double
    var frame: Int
}

/// Missile Barrage's button in a picture of the battle screen with the modal closed, when it shows
/// ready. Nil when no pale green frame of the buttons' size is there: the lab not researched, the
/// barrage spent, or a look of the button that has not been seen.
func findBarrageButton(_ pixels: Pixels) -> BarrageButton? {
    findButtonFrame(pixels, isFrame: isBarrageFrame).map { BarrageButton(x: $0.x, y: $0.y, frame: $0.frame) }
}

enum BarrageStep: Sendable, Equatable {
    case hold
    case tap(String)
}

/// Follows Missile Barrage through a battle: whether a boss asks for it, and what became of its taps.
struct BarrageWatch: Sendable {
    /// Taps made this battle: two at the most.
    private(set) var taps = 0
    /// Tapped, and the frame then no longer showed ready.
    private(set) var used = false
    /// The battle's bosses against what the tower holds.
    private var bossHits = BossHits()
    /// The max of the last reading of the bar: one that differs from what the battle's readings
    /// agree on is believed the second time (as Demon Mode's watch has it).
    private var lastBarMax: String? = nil

    mutating func newBattle() { self = BarrageWatch() }

    var over: Bool { used || taps >= 2 }
    var bossOutlasted: Bool { bossHits.outlasted }

    /// One picture at home. `hit` is what one hit of the wave's enemies takes, a boss's among them,
    /// and `defenseRead` whether the Defense % it was worked out with has been read: without it the
    /// hit may be three times too high. `bossAlive` and `ready` (whether the pale green frame is
    /// there) are asked of the picture only where the answer matters.
    mutating func look(health: HealthRead?, knownMax: String?, hit: (wave: Int, takes: Double)?, defenseRead: Bool,
                       bossAlive: () -> Bool, ready: () -> Bool) -> BarrageStep {
        guard !over, let health = health, let current = panelAmount(health.current), current > 0 else { return .hold }
        let believedMax = health.max == knownMax || health.max == lastBarMax
        lastBarMax = health.max
        guard believedMax, let hit = hit else { return .hold }
        guard bossHits.ends(hit: hit.takes, holds: current, believed: defenseRead && bossHits.outlasted, alive: bossAlive), ready() else { return .hold }
        return .tap("a boss is alive, and one hit of it would end the tower (\(health.current) / \(health.max), a hit at wave \(hit.wave) is \(String(format: "%.3g", hit.takes)))")
    }

    /// The button was tapped, and after the tap showed ready still or no longer.
    mutating func tapped(stillReady: Bool) {
        taps += 1
        if !stillReady { used = true }
    }
}

// MARK: - The lab

/// The Missile Barrage lab's level, by the last export that said (`noteBarrageLab`). Nil until one
/// has: the screen then decides, as there is no button without the lab.
nonisolated(unsafe) var missileBarrageLab: Int? = nil
nonisolated(unsafe) private var barrageOffSaid = false

/// What an export says of the lab. At level 0 there is no button to look for: said once a run.
func noteBarrageLab(_ export: GameExport) {
    guard let index = lifeSaveCatalog?.labs["missileBarrage"], export.researchLevels.indices.contains(index) else { return }
    let level = export.researchLevels[index]
    missileBarrageLab = level
    guard options.barrageOnBoss, level == 0, !barrageOffSaid else { return }
    barrageOffSaid = true
    recordEvent("barrageOff", ["lab": level])
    print(timePrefix(stamp()) + paint("Missile Barrage at a boss: off: the Missile Barrage lab is not researched, so the battle has no button for it.", .dim))
}

// MARK: - In the run

/// Whether Missile Barrage's rule is asked of the frames at home: asked for, not spent this battle,
/// and the lab not known to be missing.
var barrageWatchOn: Bool {
    options.barrageOnBoss && !driver.barrage.over && missileBarrageLab != 0
}

/// One frame at home with the watch on: what one hit takes worked out as Demon Mode's watch works
/// it out, from the attack WAVE INFO last showed and the Defense % card.
func barrageFrame(_ image: CGImage, pixels: () -> Pixels?, health: HealthRead?, bossAlive: () -> Bool, in window: GameWindow) {
    let defense = defenseRead()
    let hit = driver.demon.attack.map { (wave: $0.wave, takes: hitTaken(attack: $0.attack, defense: defense)) }
    barrageFrame(image, pixels: pixels, health: health, knownMax: healthTrack.accepted?.text, hit: hit, defenseRead: defense != nil, bossAlive: bossAlive, in: window)
}

/// The same with what it goes by handed in: tapped when `BarrageWatch.look` says. A picture before
/// the tap and one after are kept, and `barrageTap` says what the button showed after and why it
/// was tapped.
func barrageFrame(_ image: CGImage, pixels: () -> Pixels?, health: HealthRead?, knownMax: String?, hit: (wave: Int, takes: Double)?, defenseRead: Bool,
                  bossAlive: () -> Bool, in window: GameWindow) {
    var found: BarrageButton? = nil
    let step = driver.barrage.look(health: health, knownMax: knownMax, hit: hit, defenseRead: defenseRead, bossAlive: bossAlive) {
        found = pixels().flatMap(findBarrageButton)
        return found != nil
    }
    guard case .tap(let reason) = step, let button = found else { return }
    let wave = driver.waveNow
    let stampName = captureStamp().name
    let file = "barrage-\(stampName).png", fileAfter = "barrage-after-\(stampName).png"
    let kept = keepPicture(image, to: "\(outDir)/\(file)")
    tap(pointIn(window, fx: button.x, fy: button.y), wait: 0, purpose: .barrage)
    // The button changes once the tap is taken: watched for, 0.4 s at the most.
    let after = waitUntil("Missile Barrage's button after the tap", deadline: 0.4, in: window) { image in
        Pixels(image).flatMap(findBarrageButton) == nil
    } ?? picture(of: window)
    let stillReady = after.flatMap { Pixels($0) }.flatMap(findBarrageButton) != nil
    let keptAfter = after.map { keepPicture($0, to: "\(outDir)/\(fileAfter)") } ?? false
    driver.barrage.tapped(stillReady: stillReady)
    var fields: [String: Any] = ["reason": reason, "buttonAfter": stillReady ? "ready" : "none", "taps": driver.barrage.taps]
    if let wave = wave { fields["wave"] = wave }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    if kept { fields["file"] = file }
    if keptAfter { fields["fileAfter"] = fileAfter }
    recordEvent("barrageTap", fields)
    print(timePrefix(stamp()) + paint("🚀 Missile Barrage tapped at wave \(wave.map(String.init) ?? "?"), \(reason): the button showed "
        + (stillReady ? "ready still" : "no frame it knows") + " after the tap.", .bold, .green))
}
