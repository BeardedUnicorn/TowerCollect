// Second Wind and Demon Mode: each time either fires is recorded with its wave, read off the
// STATS tab's Counts rows. And with --demon-on-second-wind, once Second Wind fires Demon Mode's
// button is watched from home with the tower's health, the game slowed to x1, and tapped when the
// health falls under half, when one hit (a live boss's, or after Second Wind any) would end the tower, or, where
// bosses come every 9 waves, as the wave before the next boss begins. In a tournament the watch
// begins before Second Wind, once the tower's overheal is gone (`DemonWatch.guarding`).

import CoreGraphics
import Foundation
import Synchronization

// MARK: - What the cards do
//
// Second Wind (a card) brings the tower back at half health, with a shield for 10 to 40 seconds,
// when a hit would end it. Demon Mode (a card) is turned on by hand, by its button on the battle
// screen: 300 times the damage and no damage taken for 180 to 300 seconds. Each fires once a
// battle unless its lab makes it recharge (every 300 to 2,000 waves), and in a tournament both
// stop after a limit (TheTowerSDK's oracle, and the wiki's pages for both cards, 2026-12-04).
//
// The STATS tab counts both, in its Counts section ("Second Wind 0", "Demon Mode 0"), and the
// frame each wave's film of STATS holds on the Utility section shows Counts too, under it: the
// counts come at no cost.

// MARK: - The counts

/// Counts read on one screenshot of the STATS tab: the frame a wave's film holds on Utility (on the
/// STATS lane), or the film's read of the whole list (on the sweep lane).
struct CountsSighting: Sendable, Equatable {
    var secondWind: Int?
    var demonMode: Int?
    var tier: Int?
    var wave: Int?
    /// The other life saves' rows, which stand just above those two (since 2026-12-26): Death Defy,
    /// Hits Absorbed By Energy Shield, Nuke. Recorded as they rise; none of them makes anything due.
    var deathDefy: Int? = nil
    var shieldHits: Int? = nil
    var nuke: Int? = nil
}

/// From the reading lanes to the driver: the counts each Utility frame and film read, in order.
let countsSightings = Mutex<[CountsSighting]>([])

/// From the writer lane to the driver: the waves whose WAVE INFO showed a boss (its Chance above
/// 0%), in order. Each look at the panel adds one, so a wave can come more than once.
let bossSightings = Mutex<[Int]>([])

/// From the writer lane to the driver: what one hit of the wave's Basic enemies is, off WAVE INFO.
struct AttackSighting: Sendable, Equatable {
    var wave: Int
    var attack: Double
}
let attackSightings = Mutex<[AttackSighting]>([])

/// A count rose: Second Wind or Demon Mode fired.
struct CountRise: Sendable, Equatable {
    var name: String
    var count: Int
    /// The first reading that showed it, and the last that showed the count before: it fired between them.
    var wave: Int?
    var since: Int?
    /// The battle's first reading already showed it: it fired before the tool was watching.
    var beforeWatching: Bool = false
}

/// Follows the two counts through a battle. A count never falls within a battle: one read lower
/// than the last is held back, and taken only when three readings running say so (the higher
/// was then the misread), with no rise for coming back up. A rise is taken on one reading: the
/// counts are spelled glyph by glyph, or agreed on by two readings of the recogniser.
struct CountsWatch: Sendable, Equatable {
    private struct Held: Sendable, Equatable {
        var count: Int
        /// The last reading's wave that showed this count.
        var wave: Int?
        var lower: (count: Int, times: Int)? = nil
        static func == (a: Held, b: Held) -> Bool { a.count == b.count && a.wave == b.wave && a.lower?.count == b.lower?.count && a.lower?.times == b.lower?.times }
    }
    private var held: [String: Held] = [:]

    /// Readings of the battle so far, by count: the rises they make.
    mutating func saw(_ name: String, count: Int, wave: Int?) -> CountRise? {
        guard var now = held[name] else {
            held[name] = Held(count: count, wave: wave)
            return count > 0 ? CountRise(name: name, count: count, wave: wave, since: nil, beforeWatching: true) : nil
        }
        defer { held[name] = now }
        if count == now.count {
            now.wave = wave ?? now.wave
            now.lower = nil
            return nil
        }
        if count < now.count {
            let times = (now.lower.map { $0.count == count ? $0.times : 0 } ?? 0) + 1
            if times >= 3 { now = Held(count: count, wave: wave) } else { now.lower = (count, times) }
            return nil
        }
        let rise = CountRise(name: name, count: count, wave: wave, since: now.wave)
        now = Held(count: count, wave: wave)
        return rise
    }

    /// The count last taken, if any reading has given one.
    func count(_ name: String) -> Int? { held[name]?.count }
}

let secondWindName = "Second Wind"
let demonModeName = "Demon Mode"
let deathDefyName = "Death Defy"
let shieldHitsName = "Hits Absorbed By Energy Shield"
let nukeName = "Nuke"
/// The rows of the Counts section read beside Utility, in the list's order: the five life saves.
/// (Second Wind and Demon Mode alone until 2026-12-26.)
let countsNames = [deathDefyName, shieldHitsName, nukeName, secondWindName, demonModeName]
/// What a rise of each is called in events.jsonl.
let countEvents = [secondWindName: "secondWind", demonModeName: "demonMode", deathDefyName: "deathDefy", shieldHitsName: "energyShieldHit", nukeName: "nuke"]

extension CountsSighting {
    /// The sighting a reading's Counts rows make, by their names, or nil when it has none of them.
    init?(counts: [String: String], tier: Int?, wave: Int?) {
        func count(_ name: String) -> Int? { counts[name].flatMap { Int($0) } }
        guard countsNames.contains(where: { counts[$0] != nil }) else { return nil }
        self.init(secondWind: count(secondWindName), demonMode: count(demonModeName), tier: tier, wave: wave,
                  deathDefy: count(deathDefyName), shieldHits: count(shieldHitsName), nuke: count(nukeName))
    }
}

/// "1st", "2nd", "3rd", "4th".
func ordinal(_ n: Int) -> String {
    let tens = n % 100
    if (11...13).contains(tens) { return "\(n)th" }
    return "\(n)" + ([1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th")
}

// MARK: - The button
//
// As the run of 2026-12-04 21:42 kept it (a tournament, Tournament card preset), 1284 by 1902: a
// square frame 125 by 88 pixels, its middle at 0.277 across and 0.494 down, right of the Nuke's
// green one, with a demon's horns drawn in white inside. It sits under the modal. Two looks:
//
// - enabled (peek-…22-13-26-504.png, wave 751): the frame a light pink, (255, 177, 177), in a
//   magenta glow;
// - disabled (peek-…21-42-37-988.png, …21-46-09-658.png, …22-02-27-015.png, waves 10 to 490): the
//   frame a dull mauve, about (122, 96, 99), no glow. The Nuke's frame was dull too, and a
//   stopwatch crossed out stood at the left: the battle was still in its Intro Sprint.
//
// While Demon Mode runs the frame is gone and a red ring runs down round the horns; once it is over
// the button is gone altogether (the two Tier 15 battles of 2026-12-24, out/2026-12-24T18-42-05 and
// 19-24-30, a picture every few seconds: 78 seconds of the wall at x5 for a card at level 5). Neither
// is a frame, and neither is tapped. With the Nuke card in use the buttons
// stand one place to the right: Nuke's, Missile Barrage's, then this one at 0.395 across. (The
// "Nuke's green one" above was Missile Barrage's: the yellow one is Nuke's, NukeWatch.swift.)

enum DemonButtonState: String, Sendable { case enabled, disabled }

struct DemonButton: Sendable, Equatable {
    var state: DemonButtonState
    /// The frame's middle: across as a fraction of the width, down as a fraction of the height.
    var x: Double
    var y: Double
    /// Pixels of frame it was found by.
    var frame: Int
}

@inline(__always) private func isEnabledFrame(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    r >= 225 && (125...205).contains(g) && (140...210).contains(b) && Int(r) - Int(g) >= 40
}
@inline(__always) private func isDisabledFrame(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    (100...180).contains(r) && (70...112).contains(g) && (80...118).contains(b) && Int(r) - Int(g) >= 12 && Int(r) - Int(b) >= 5
}

/// Where the button is looked for: left of the speed control, above the stat panels.
let demonBand = (across: 0.03...0.62, down: 0.40...0.58)
/// The frame's size, as fractions of the window's width (125 and 88 pixels of 1284).
let demonFrame = (wide: 0.0974, tall: 0.0685)

/// A button's frame in a picture of the battle screen with the modal closed: the most of the pixels
/// `isFrame` takes that make a hollow outline of the buttons' size, in the band the buttons stand in.
/// Its middle, across as a fraction of the width and down as a fraction of the height, and the
/// pixels it was found by. (Demon Mode's and, since 2026-12-24, Nuke's: NukeWatch.swift.)
func findButtonFrame(_ pixels: Pixels, isFrame: (UInt8, UInt8, UInt8) -> Bool) -> (x: Double, y: Double, frame: Int)? {
    let width = Double(pixels.width), height = Double(pixels.height)
    let x0 = Int(demonBand.across.lowerBound * width), x1 = min(pixels.width, Int(demonBand.across.upperBound * width))
    let y0 = Int(demonBand.down.lowerBound * height), y1 = min(pixels.height, Int(demonBand.down.upperBound * height))
    guard x1 > x0, y1 > y0 else { return nil }
    let w = x1 - x0, h = y1 - y0
    var best: (x: Double, y: Double, frame: Int)? = nil
    var mask = [Bool](repeating: false, count: w * h)
    pixels.data.withUnsafeBufferPointer { data in
        for y in 0..<h {
            var i = ((y + y0) * pixels.width + x0) * 4
            for x in 0..<w {
                if isFrame(data[i], data[i + 1], data[i + 2]) { mask[y * w + x] = true }
                i += 4
            }
        }
    }
    // Pieces of frame, joined across a pixel or two (something passing over it cuts it).
    var seen = [Bool](repeating: false, count: w * h)
    var stack: [Int] = []
    let wide = demonFrame.wide * width, tall = demonFrame.tall * width
    for start in 0..<(w * h) where mask[start] && !seen[start] {
        var members = 0
        seen[start] = true
        stack.append(start)
        var minX = w, maxX = 0, minY = h, maxY = 0
        while let at = stack.popLast() {
            members += 1
            let x = at % w, y = at / w
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            for dy in -2...2 { for dx in -2...2 {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                let next = ny * w + nx
                if mask[next], !seen[next] { seen[next] = true; stack.append(next) }
            } }
        }
        let across = Double(maxX - minX + 1), down = Double(maxY - minY + 1)
        // The frame's size, within a fifth either way.
        guard across >= wide * 0.8, across <= wide * 1.2, down >= tall * 0.8, down <= tall * 1.2 else { continue }
        // A frame: enough of its outline (a few pixels thick all round), and hollow.
        guard Double(members) >= (across + down) * 2 * 2.5 else { continue }
        let mx = Double(minX + maxX) / 2, my = Double(minY + maxY) / 2
        var inside = 0
        for y in Int(my - down * 0.25)...Int(my + down * 0.25) { for x in Int(mx - across * 0.25)...Int(mx + across * 0.25) where mask[y * w + x] { inside += 1 } }
        guard inside * 10 < members else { continue }
        if members > best?.frame ?? 0 { best = ((mx + Double(x0)) / width, (my + Double(y0)) / height, members) }
    }
    return best
}

/// The Demon Mode button in a picture of the battle screen with the modal closed, and whether
/// it is enabled. Nil when no frame of its size and colour is there.
func findDemonButton(_ pixels: Pixels) -> DemonButton? {
    var best: DemonButton? = nil
    for state in [DemonButtonState.enabled, .disabled] {
        guard let found = findButtonFrame(pixels, isFrame: state == .enabled ? isEnabledFrame : isDisabledFrame) else { continue }
        if found.frame > best?.frame ?? 0 { best = DemonButton(state: state, x: found.x, y: found.y, frame: found.frame) }
    }
    return best
}

/// --find-demon: says where the Demon Mode button is in a picture, or each picture of a folder, and whether it is enabled.
func findDemonIn(_ path: String) {
    var isFolder: ObjCBool = false
    FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
    let files = isFolder.boolValue
        ? ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".png") }.sorted().map { "\(path)/\($0)" } : [path]
    var found = 0
    for file in files {
        guard let image = loadImage(file), let pixels = Pixels(image) else { print("\(file)  could not be read"); continue }
        let began = Date()
        let button = findDemonButton(pixels)
        if button != nil { found += 1 }
        // Its neighbours in the row, Nuke's and Missile Barrage's, when they show ready.
        let nuke = findNukeButton(pixels), barrage = findBarrageButton(pixels)
        print((file as NSString).lastPathComponent + "  " + (button.map { String(format: "%@ at %.3f, %.3f (%d of frame)", $0.state.rawValue, $0.x, $0.y, $0.frame) } ?? "no Demon Mode button")
            + (nuke.map { String(format: "; Nuke ready at %.3f, %.3f", $0.x, $0.y) } ?? "")
            + (barrage.map { String(format: "; Missile Barrage ready at %.3f, %.3f", $0.x, $0.y) } ?? "")
            + String(format: "  %.0f ms", Date().timeIntervalSince(began) * 1000))
    }
    if files.count > 1 { print("\(found) of \(files.count) pictures show the button.") }
}

// MARK: - The card preset

/// What cards.json says of one card besides its name: its template's id ("dmg"), its rarity, its
/// mastery's name, and its value and effect at each level from 1 to 7. An older cards.json has none
/// of these.
struct CardInfo: Sendable, Equatable {
    var id: String
    var rarity: String
    var mastery: String?
    var values: [String]
    var effects: [String]

    /// The value and effect at a level (1 to 7), or nil outside them.
    func at(level: Int) -> (value: String, effect: String)? {
        guard level >= 1, level <= values.count, level <= effects.count else { return nil }
        return (values[level - 1], effects[level - 1])
    }
}

/// The cards' indices in the save's card arrays (cards.json, written from TheTowerSDK by names.ts).
struct CardCatalog: Sendable {
    var cards: [(index: Int, name: String)]
    /// What is known of each card besides its name, by its index.
    var info: [Int: CardInfo] = [:]
    func index(of name: String) -> Int? { cards.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.index }
    func name(of index: Int) -> String? { cards.first { $0.index == index }?.name }
}

var cardCatalogPath: String { "\(packageFolder?.path ?? ".")/cards.json" }

func parseCardCatalog(_ data: Data) throws -> CardCatalog {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = root["cards"] as? [[String: Any]] else {
        throw PerkError("the list of the game's cards is not in the form the capture knows")
    }
    var info: [Int: CardInfo] = [:]
    for row in rows {
        guard let index = row["index"] as? Int, let id = row["id"] as? String else { continue }
        info[index] = CardInfo(id: id, rarity: row["rarity"] as? String ?? "common", mastery: row["mastery"] as? String,
                               values: row["values"] as? [String] ?? [], effects: row["effects"] as? [String] ?? [])
    }
    return CardCatalog(cards: rows.compactMap { row in (row["index"] as? Int).flatMap { index in (row["name"] as? String).map { (index, $0) } } }, info: info)
}

/// The catalog, loaded once. Without it the card preset is not known, and the screen decides.
let cardCatalog: CardCatalog? = {
    guard let data = FileManager.default.contents(atPath: cardCatalogPath) else { return nil }
    return try? parseCardCatalog(data)
}()

/// Whether a card is among those in use, by the export's `CardActive`. Nil when it cannot be told.
func cardInUse(_ name: String, active: [Bool], catalog: CardCatalog?) -> Bool? {
    guard let index = catalog?.index(of: name), index < active.count else { return nil }
    return active[index]
}

// MARK: - Deciding
//
// Second Wind brings the tower back at half its health. Demon Mode is not tapped then, but when the
// tower falls under half its health again: from the Second Wind seen until the tap, the bar and the
// button are read on every frame at home (`demonModeFrame`, Home.swift). Health comes back quickly (lifesteal, recovery packages), so a dip may
// show on a few frames only.
//
// Where bosses come every 9 waves (Tier 14: WAVE INFO shows Boss 100% at 9, 18, 27 ...),
// a boss takes the whole overheal buffer in one hit, and the tower never shows a health under
// half before it dies: in the nine T14 battles of 2026-12-06 to 11 Demon Mode never fired, and on
// 2026-12-11 it was tapped at "health 0% (0 / 7.26B)". So there it is also tapped as the wave
// before the next boss begins: at level 1 it lasts 180 s, about five T14 waves, and the boss's hit
// falls inside it. Tournaments and the tiers under 14 keep the health rule alone (a T7 farm dies to
// Ranged and Basic, and its tap at 48% on 2026-12-09 fired Demon Mode).
//
// Tier 15 and up have bosses closer still: every 8 waves, then 7, 6, and 5 from Tier 18 (More Bosses, the
// SDK's table and the wiki's; the five T15 battles of 2026-12-23 and 24 had them at 8, 16, 24 ... 48).
// Until 2026-12-26 nine was the only spacing known here, so no boss of theirs was ever met ahead, and they
// were held for Second Wind as Tier 12 is. The spacing is the tier's by the table (`bossesEvery`), and not
// worked out from the bosses seen: 10, 20 and 30 are steps of five as well.
//
// A tournament is lost as its Intro Sprint ends (2026-12-16, from the five tournaments kept). The
// game lets nobody turn Demon Mode on during the sprint, and Second Wind fired within about a wave
// of the sprint's end in all five. On 2026-12-15 it fired behind the modal while wave 980 was
// filmed, and the battle was over before the modal would close: the tool learnt of Second Wind two
// seconds before it saw the end box. 2026-12-08 went the same way at wave 702. So in a tournament
// the watch begins before that, when the tower's overheal is gone, and from then the modal stays
// closed (`guarding`). (It was tapped under 80% there for one tournament, 2026-12-16 15:09. Second
// Wind leaves exactly half, so the tap came with it, under Second Wind's own shield and before the
// game could be slowed. Under half again since, the user's choice: the shield runs out at x1.)
//
// Once Second Wind has fired the game goes at x1 until Demon Mode is tapped (the user's choice,
// 2026-12-16): the two seconds there were at x5 are ten.
//
// And a farm's tower may be one that any hit ends: in the three Tier 7 battles of 2026-12-15 its
// most health was 10, against hits of 1.73B and more, and the bar went from full to 0. There it is
// tapped as soon as Second Wind is seen.
//
// A boss that one hit of which would end the tower is answered as soon as it is alive, Second Wind
// seen or not (the user's choice, 2026-12-16). WAVE INFO gives a boss the attack of a Basic, before
// the tower's Defense %: with 69.10% the hits on the bar were 0.31 and 0.32 of it in four runs of
// Tier 14 and of tournaments (the second hit of an enemy is 4% more). On the runs kept it would have
// come first at the boss that took Second Wind, or a later one that ended the battle.
// Since 2026-12-24, before Second Wind and out of a tournament that is so only where bosses come every 9
// waves or closer (`bossesOffTheSpacing`; Tier 15 and up since 2026-12-26): elsewhere Second Wind takes the
// hit, and Demon Mode follows it.
//
// With an Energy Shield charge ready no one hit ends the tower, so a tap made only because one would waits
// until the charge is spent (since 2026-12-26, out of a tournament; EnergyShield.swift).

/// Tier 14's boss spacing, the widest for which Demon Mode is tapped ahead of the next boss; what a battle's
/// is taken to be where the tier or the table is not known.
let demonBossSpacing = 9

/// The part of the tower's health under which Demon Mode is tapped.
let demonHealthPart = 0.5
/// What is added to a hit worked out from WAVE INFO: an enemy's second hit is 4% more than its first.
let demonHitMargin = 1.05
/// The speed the game goes at from Second Wind until Demon Mode is tapped.
let demonWaitSpeed = 1.0
/// The tower in danger before Second Wind (`DemonWatch.noteDanger`): how long after overheal was last
/// seen a tower at its most or under counts as having just lost it, how long one such reading holds
/// the wave's cycle, and how many waves running are let by before one is filmed all the same.
let demonDangerOverhealSeconds = 60.0
let demonDangerSeconds = 10.0
let demonDangerWaves = 8

/// What one hit of the wave's enemies takes, a boss's among them: the attack off WAVE INFO less the
/// Defense %, where it is known, and a little over.
func hitTaken(attack: Double, defense: Double?) -> Double {
    attack * (1 - min(max(defense ?? 0, 0), 1)) * demonHitMargin
}

/// A battle's bosses against what the tower holds: whether one alive would end it with one hit, and
/// whether an earlier one was outlasted. Demon Mode's watch asks it, and Missile Barrage's
/// (MissileBarrage.swift), each of its own.
struct BossHits: Sendable, Equatable {
    /// A boss was alive this battle with the tower holding more than its hit. Until one was, a boss
    /// that would end the tower says nothing: in the battles of 2026-12-15 with a most of 10 every boss
    /// would have from wave 10, none came near, and they went on for 1,500 waves.
    private(set) var outlasted = false

    /// One frame: whether a boss is alive whose hit is as much as the tower holds. `believed` is
    /// whether such a boss counts yet. The picture is asked (`alive`) only where the answer matters.
    mutating func ends(hit: Double, holds current: Double, believed: Bool, alive: () -> Bool) -> Bool {
        let ends = hit >= current
        guard ends ? believed : !outlasted, alive() else { return false }
        if !ends { outlasted = true }
        return ends
    }
}

/// What one picture of the watch comes to.
enum DemonStep: Sendable, Equatable {
    /// Nothing to do yet.
    case hold
    /// The button shows disabled: said once, and the watch goes on.
    case waiting
    /// No button for three seconds with the battle in sight (or half a minute of looks in all):
    /// given up for this Second Wind.
    case gaveUp
    /// Tap it, for this reason ("health 43%").
    case tap(String)
}

/// What the driver knows of the battle's Second Wind and Demon Mode, and whether to tap.
struct DemonWatch: Sendable {
    var counts = CountsWatch()
    /// Whether the card preset in use has Second Wind and Demon Mode, by the game's export. Nil
    /// while it is not known: the screen then decides.
    var cards: (secondWind: Bool, demonMode: Bool)? = nil
    var offSaid = false
    /// The Vault's Smart Demon Mode Automation is owned (LifeSaves.swift): the game turns Demon Mode
    /// on itself at the killing blow, and nothing here taps it, watches for it or holds a wave for it.
    /// The account's, so a new battle keeps it.
    var leftToGame = false
    /// Demon Mode is due: why, the wave it fell due at, and the Second Wind count that made it.
    var due: (why: String, wave: Int?, secondWind: Int)? = nil
    var taps = 0
    /// The tool tapped the button, and the Demon Mode count has not yet risen: readings since.
    var tapUnconfirmed: Int? = nil
    /// When the watch began for this Second Wind (nil: not yet, and not yet said).
    var armedAt: Date? = nil
    var waitingSaid = false
    /// Since when the watch has seen no button, and no reading of the bar.
    private(set) var buttonMissingSince: Date? = nil
    private(set) var healthUnreadSince: Date? = nil
    /// The max of the last reading under half that was not believed on its own (`look`).
    private(set) var lastDip: String? = nil
    /// The watch found something other than the battle (the box a battle ends on, a pop-up): the
    /// run loop's own looks have the screen until then.
    var resumeAfter: Date? = nil
    /// When the watch last visited the upgrade panel.
    var visitAt: Date? = nil
    /// The waves of this battle whose WAVE INFO showed a boss.
    private(set) var bossWaves: Set<Int> = []
    /// A Second Wind the battle had spent before the tool was watching, seen while Demon Mode's own
    /// count was not read: Demon Mode falls due once a reading says it is still at 0.
    private(set) var spentBeforeWatching: (wave: Int?, count: Int)? = nil
    /// How many waves apart this battle's bosses come, by its tier (`takeCounts`).
    var bossesEvery = demonBossSpacing
    /// A look held a tap that one hit asked for, because the Energy Shield is ready to take it.
    private(set) var heldForShield = false
    var shieldHold = ShieldHold()
    /// The last wave WAVE INFO was read for, and what one hit of its Basic enemies is.
    private(set) var attack: AttackSighting? = nil
    /// The tower's Defense %, from 0 to 1, off its upgrade card. Nil while it has not been read.
    var defense: Double? = nil
    /// The battle's bosses against what the tower holds (`BossHits`).
    private var bossHits = BossHits()
    var bossOutlasted: Bool { bossHits.outlasted }
    /// The last frame showed a boss alive, one hit of which would end the tower.
    private(set) var bossThreat = false
    private var bossGivenUp = false
    /// The wave Demon Mode was tapped at.
    private var tapWave: Int? = nil
    /// The button as last recorded, and how often it was (`buttonTurned`).
    private var buttonSaid: (state: DemonButtonState?, times: Int)? = nil
    /// The tower has held more than its most health this battle: every battle begins without.
    private(set) var overhealSeen = false
    /// A tournament's overheal is gone (`noteHealth`).
    private(set) var guardSet = false
    /// The guard has been given up this battle, for want of a button (`look`): it does not begin again.
    private var guardGivenUp = false
    /// Demon Mode was tapped and the button then no longer showed enabled.
    private(set) var used = false
    /// The last reading of the bar `noteHealth` was given, and the last under half it believed.
    private var lastBarMax: String? = nil
    private var lastLow: (max: String, at: Date)? = nil
    /// The Second Wind count a rise on the bar stood for, and the films since that count fewer.
    private(set) var barSecondWind: Int? = nil
    private var barDoubts = 0
    /// How long the battle has been looked at with no button on it, in all, and the last such look.
    private var buttonGone: (seconds: Double, at: Date)? = nil
    /// The speed the run went at before the game was slowed for the watch; the tries made at it.
    var slowedFrom: Double? = nil
    var slowTries = 0
    /// When the bar last showed more than the tower's most, and when it last showed the tower in
    /// danger with Second Wind still to come (`noteDanger`).
    private var overheldAt: Date? = nil
    private var dangerAt: Date? = nil
    /// The waves let by running for that danger (`demonDangerLetsBy`).
    var dangerWavesLetBy = 0

    mutating func sawAttack(_ sighting: AttackSighting) { attack = sighting }

    /// What one hit of the wave's enemies takes, a boss's among them: the attack less the Defense %,
    /// where it is known, and a little over.
    var hit: Double? { attack.map { hitTaken(attack: $0.attack, defense: defense) } }

    /// One frame at home, before `noteHealth`: whether a boss is alive and one hit of it would end the
    /// tower. Before Second Wind that counts only with the Defense % known and an earlier boss outlasted.
    mutating func noteBoss(alive: () -> Bool, _ read: HealthRead, knownMax: String?) -> Bool {
        bossThreat = false
        guard !isOff, !leftToGame, !spent, taps < 2, !bossGivenUp, let hit = hit, let current = panelAmount(read.current), current > 0,
              read.max == knownMax || read.max == lastBarMax else { return false }
        bossThreat = bossHits.ends(hit: hit, holds: current, believed: due != nil || (defense != nil && bossHits.outlasted), alive: alive)
        return bossThreat
    }

    /// Whether the button shows otherwise than it was last recorded, forty times a battle at the most.
    mutating func buttonTurned(_ state: DemonButtonState?) -> Bool {
        if let said = buttonSaid, said.state == state || said.times >= 40 { return false }
        buttonSaid = (state, (buttonSaid?.times ?? 0) + 1)
        return true
    }

    mutating func sawBoss(wave: Int) { bossWaves.insert(wave) }

    /// The boss Demon Mode is to meet: the first wave after `after` that the battle's bosses fall
    /// on, when they come every nine waves or closer (`bossesEvery`). That takes the last three boss waves seen
    /// to be whole steps of the spacing apart (so one misread Chance cannot set it). A step may be
    /// more than one: Wave Skip jumps boss waves (the Rush run of 2026-12-11 skipped W63 and W90,
    /// and saw bosses at 54, 72, 81), and the panel can miss one. Nil otherwise.
    func nextBossWave(after: Int) -> Int? {
        let last = Array(bossWaves.sorted().suffix(3))
        let steps = zip(last, last.dropFirst()).map { $1 - $0 }
        guard bossesEvery > 0, bossesEvery <= demonBossSpacing, last.count == 3,
              steps.allSatisfy({ $0 > 0 && $0 % bossesEvery == 0 }) else { return nil }
        var next = last[2]
        while next <= after { next += bossesEvery }
        return next
    }

    /// A tier whose bosses come every ten waves, where a climb lasts hundreds of waves past Demon Mode:
    /// by the table, or by a boss seen on WAVE INFO off the battle's step.
    var bossesOffTheSpacing: Bool { bossesEvery > demonBossSpacing || bossWaves.contains { $0 % bossesEvery != 0 } }

    var isOff: Bool { cards.map { !$0.secondWind || !$0.demonMode } ?? false }

    /// Waiting for a Second Wind to answer: on, Demon Mode not due, and not yet used this battle
    /// (no tap, its count not above 0). The Counts rows are then read every second wave however
    /// short the waves are (`utilityVisitDue`): read only at the sweeps, a Second Wind was seen
    /// eleven waves after the one before it, and Demon Mode came half a minute late (2026-12-05).
    var waitingForSecondWind: Bool { !isOff && !leftToGame && due == nil && taps == 0 && (counts.count(demonModeName) ?? 0) == 0 }

    /// Demon Mode is due and has a tap left: the health is watched until it is tapped.
    var armed: Bool { !isOff && !leftToGame && due != nil && taps < 2 }

    /// Demon Mode has been used this battle, by the tool or by hand.
    private var spent: Bool { used || (counts.count(demonModeName) ?? 0) > 0 }

    /// A tournament's tower has lost its overheal, and Demon Mode is still there to use: the modal
    /// stays closed, and the bar and the button are read on every frame, Second Wind seen or not
    /// (only a film reads its count, and none is made). Overheal that comes back does not end it: on
    /// 2026-12-08 the tower held twice its most and the battle was over eleven seconds later.
    var guarding: Bool { guardSet && !isOff && !leftToGame && !spent && taps < 2 }

    /// Whether the game is to go at x1 for the watch: Second Wind has fired, and Demon Mode is there
    /// to answer it. (A second Second Wind with Demon Mode spent would slow the rest of the battle
    /// for a button that may never come back.)
    var wantsSlow: Bool { armed && !spent && (due?.secondWind ?? 0) > 0 }

    /// One reading of the bar at home, before `look`: whether the guard begins with it, and whether
    /// it shows Second Wind firing. Believed when its max is the one the battle's readings agree on
    /// (`knownMax`), or the last reading's.
    ///
    /// Second Wind leaves the tower at exactly half its most, from anywhere under it: 39.83M, then
    /// 8.11B / 16.22B (2026-12-11 22:46:43); 128.46M, then 20.84B / 41.68B (2026-12-13 21:30:20); and
    /// 15.12B, then 21.19B / 42.38B (2026-12-16 15:19:38), which a rise from under a fifth alone missed.
    /// The three are all the rises to exactly half in the readings kept.
    mutating func noteHealth(_ read: HealthRead, knownMax: String?, tournament: Bool, wave: Int?, at now: Date) -> (guardBegan: Bool, secondWind: Bool) {
        defer { lastBarMax = read.max }
        guard !isOff, !spent, let current = panelAmount(read.current), let max = panelAmount(read.max), max > 0,
              read.max == knownMax || read.max == lastBarMax else { return (false, false) }
        // Second Wind, on the bar.
        var fired = false
        let digit = lastDigit(of: read.current), maxDigit = lastDigit(of: read.max)
        if current + digit < max / 2 {
            lastLow = (read.max, now)
        } else {
            // From under half a moment ago; or from anywhere, while the wave's cycle is held for a tower
            // in danger (`noteDanger`): one hit can end a tower that holds more than half (288.48B /
            // 87.97B, then Second Wind, 2026-12-24 11:59), no film is made to count it meanwhile, and
            // a count that does not bear it out takes it back (`saw`).
            let low = lastLow.map { $0.max == read.max && now.timeIntervalSince($0.at) <= 1.5 } ?? false
            if low || holdsForSecondWind(at: now), due == nil,
               current <= (max + maxDigit) / 2, current + digit >= max / 2 {
                let count = (counts.count(secondWindName) ?? 0) + 1
                (barSecondWind, barDoubts) = (count, 0)
                due = ("second wind seen on the health bar", wave, count)
                newlyDue()
                fired = true
            }
            lastLow = nil
        }
        // The guard: no overheal, where there has been some; or, met too late to have seen any (a
        // capture started part way), the health already under half.
        if current > max { overhealSeen = true }
        let gone = overhealSeen ? current <= max : current > 0 && current + digit < max * demonHealthPart
        let began = tournament && !guardSet && !guardGivenUp && gone
        if began {
            guardSet = true
            buttonGone = nil
        }
        return (began, fired)
    }

    /// One reading of the bar at home, before `noteHealth`, out of a tournament: whether the tower is
    /// in danger with Second Wind and Demon Mode both still to come. That is a tower at its most or
    /// under within a minute of holding more (its overheal just lost), or one under half. True when
    /// the danger begins. While it lasts (`holdsForSecondWind`) the wave's cycle is not made, for the
    /// modal hides the bar and the button for five to eight seconds of a wave of nine: on 2026-12-24
    /// (out/2026-12-24T20-29-30, Tier 12, x6) the bar read 370.28B / 150.64B at 22:00:34 and 150.75B /
    /// 150.75B at 22:00:40, the modal opened at 22:00:43, and by 22:00:50 the tower had fallen, come
    /// back under Second Wind and fallen for good, with Demon Mode unused. A tower that stays without
    /// overheal for more than the minute is not held for: every battle begins so.
    mutating func noteDanger(_ read: HealthRead, knownMax: String?, tournament: Bool, at now: Date) -> Bool {
        guard !tournament, waitingForSecondWind, !secondWindFired, barSecondWind == nil,
              let current = panelAmount(read.current), let max = panelAmount(read.max), max > 0, current > 0,
              read.max == knownMax || read.max == lastBarMax else { return false }
        if current > max {
            overheldAt = now
            return false
        }
        let lost = overheldAt.map { now.timeIntervalSince($0) <= demonDangerOverhealSeconds } ?? false
        guard lost || current + lastDigit(of: read.current) < max * demonHealthPart else { return false }
        let began = !holdsForSecondWind(at: now)
        dangerAt = now
        return began
    }

    /// Whether the wave's cycle is held for a tower in danger: a reading said so in the last
    /// `demonDangerSeconds`, and Second Wind has not been seen since, on the bar or in the count.
    func holdsForSecondWind(at now: Date) -> Bool {
        guard waitingForSecondWind, !secondWindFired, barSecondWind == nil, let danger = dangerAt else { return false }
        return now.timeIntervalSince(danger) <= demonDangerSeconds
    }

    mutating func newBattle() {
        let left = leftToGame
        self = DemonWatch()
        leftToGame = left
    }

    /// The counts a screenshot read: the rises they make, in order. Each rise of Second Wind
    /// makes Demon Mode due; so does the battle's first reading showing Second Wind with Demon
    /// Mode at 0 (it fired before the tool was watching, and Demon Mode is still there to use).
    mutating func saw(_ sighting: CountsSighting) -> [CountRise] {
        var rises: [CountRise] = []
        for (name, count) in [(deathDefyName, sighting.deathDefy), (shieldHitsName, sighting.shieldHits), (nukeName, sighting.nuke)] {
            if let count = count, let rise = counts.saw(name, count: count, wave: sighting.wave) { rises.append(rise) }
        }
        if let count = sighting.demonMode, let rise = counts.saw(demonModeName, count: count, wave: sighting.wave) { rises.append(rise) }
        if let count = sighting.secondWind, let rise = counts.saw(secondWindName, count: count, wave: sighting.wave) {
            rises.append(rise)
            if let onBar = barSecondWind, rise.count <= onBar {
                // The bar showed this one as it fired: it is due already, or answered.
            } else if spent, let tapped = tapWave, (rise.since ?? 0) <= tapped {
                // Counted by the first film after the tap, and it may have fired before it: Demon Mode
                // has answered. (On 2026-12-16 it was said to be due again twelve seconds after the tap.)
            } else if !rise.beforeWatching {
                due = ("second wind seen", sighting.wave, rise.count)
            } else if counts.count(demonModeName) == 0 {
                due = ("second wind before the capture was watching", sighting.wave, rise.count)
            } else if counts.count(demonModeName) == nil {
                spentBeforeWatching = (sighting.wave, rise.count)
            }
            if due?.secondWind == rise.count, barSecondWind.map({ rise.count > $0 }) ?? true { newlyDue() }
        }
        // Demon Mode's count read for the first time at 0, after a Second Wind spent before watching.
        if due == nil, taps == 0, let spent = spentBeforeWatching, counts.count(demonModeName) == 0 {
            spentBeforeWatching = nil
            due = ("second wind before the capture was watching", sighting.wave ?? spent.wave, spent.count)
            newlyDue()
        }
        // The Second Wind that made it due was a misread, taken back (three readings lower): it is due
        // no more. (It was tapped all the same, and the real Second Wind later found it spent.)
        // One seen on the bar is ahead of the count, which films made before it still give: three
        // readings of later waves take it back.
        if let onBar = barSecondWind, let count = sighting.secondWind {
            barDoubts = count < onBar && (sighting.wave ?? 0) > (due?.wave ?? 0) ? barDoubts + 1 : 0
        }
        if let made = due, taps == 0, let count = counts.count(secondWindName), count < made.secondWind,
           made.secondWind != barSecondWind || barDoubts >= 3 {
            due = nil
            (barSecondWind, barDoubts) = (nil, 0)
            (armedAt, waitingSaid) = (nil, false)
        }
        return rises
    }

    /// Demon Mode has just fallen due: the watch starts afresh.
    private mutating func newlyDue() {
        taps = 0
        (armedAt, waitingSaid, resumeAfter) = (nil, false, nil)
        restartTimers()
    }

    /// Demon Mode cannot be turned on again this battle: tapped and taken, or counted in STATS.
    var isSpent: Bool { spent }
    /// Second Wind has been counted this battle.
    var secondWindFired: Bool { (counts.count(secondWindName) ?? 0) > 0 }

    /// One picture of the watch: the button's state (nil: none found) and the bar's reading (nil:
    /// not read). `knownMax` is the max the battle's readings agree on (`HealthTrack`), and
    /// `healthReadable` whether the bar can be read at all (its drawings are there).
    ///
    /// Tapped when the button is enabled and the tower is under half its health: a reading whose
    /// max is the agreed one, or (another max: one misread, or a max just raised) two readings
    /// running with the same max. Exactly half, as Second Wind leaves it, is not under. With no
    /// way to read the bar, or none read for three seconds, it is tapped once enabled, as before
    /// the watch: held for a health it cannot see, the battle could be lost with it unused.
    ///
    /// Outside a tournament, with the battle's bosses every nine waves or closer (`bossesEvery`), it is also
    /// tapped once `wave` is the wave before the next boss after the one Second Wind was seen at
    /// (`due.wave`): whichever comes first. A tournament's guard (`guarding`) and a boss that would end
    /// the tower (`bossThreat`) are answered as Second Wind is. With Second Wind seen, outside a
    /// tournament, it is tapped too when one hit (`hit`) is as much as the tower holds, overheal and all;
    /// but not on Tier 14, whose next boss is what it waits for. (On Tier 15 the Basics end the tower as
    /// well.) With `shield` ready, out of a tournament, neither that nor `bossThreat` taps. A tower
    /// at 0 is dead, and nothing is tapped: the eight taps at 0 of 2026-12-11 to 16 left the button
    /// as it was, the battle over.
    mutating func look(button: DemonButtonState?, health: HealthRead?, knownMax: String?, healthReadable: Bool, at now: Date,
                       wave: Int? = nil, tournament: Bool = false, shield: ShieldState? = nil) -> DemonStep {
        heldForShield = false
        let shielded = shield == .ready && !tournament
        guard armed || guarding || bossThreat else { return .hold }
        if let health = health, panelAmount(health.current) == 0 { return .hold }
        // The button out of sight, look upon look: the three seconds below start again with each
        // stretch at home, which is a second long, and a guard would wait for good on a card preset
        // without the card.
        if button == nil {
            let before = buttonGone
            let gone = (before?.seconds ?? 0) + (before.map { now.timeIntervalSince($0.at) }.map { $0 <= 1.5 ? $0 : 0 } ?? 0)
            buttonGone = (gone, now)
            if gone >= 30 {
                due = nil
                // (Begun again at the next reading of the bar until 2026-12-16: it was given up for nothing, and
                // no wave was filmed for the rest of the battle.)
                if guardSet { (guardSet, guardGivenUp) = (false, true) }
                (bossThreat, bossGivenUp) = (false, true)
                buttonGone = nil
                return .gaveUp
            }
        } else {
            buttonGone = nil
        }
        switch button {
        case nil where due == nil:
            return .hold
        case nil:
            let since = buttonMissingSince ?? now
            buttonMissingSince = since
            guard now.timeIntervalSince(since) >= 3 else { return .hold }
            due = nil
            return .gaveUp
        case .disabled?:
            buttonMissingSince = nil
            guard due != nil, !waitingSaid else { return .hold }
            waitingSaid = true
            return .waiting
        case .enabled?:
            buttonMissingSince = nil
        }
        if bossThreat, let health = health, let attack = attack {
            // Before Second Wind, out of a tournament, on a tier whose bosses come further apart than nine
            // waves: held for Second Wind (since 2026-12-24). On Tier 12 that day it was tapped at wave
            // 590 for a boss, Second Wind fired at wave 710 with nothing left to follow it, and the tower
            // died that wave (out/2026-12-24T13-33-14); the run before, with Second Wind at 702 and
            // Demon Mode at 703, went on to 747 (out/2026-12-24T10-04-50). One run each way.
            if due == nil, !tournament, bossesOffTheSpacing { return .hold }
            guard shielded else { return .tap("a boss is alive, and one hit of it would end the tower (\(health.current) / \(health.max), a hit at wave \(attack.wave) is \(String(format: "%.3g", hit ?? 0)))") }
            // The shield takes that hit; the rules below still go.
            heldForShield = true
        }
        if !tournament, let wave = wave, let boss = nextBossWave(after: due?.wave ?? wave), wave >= boss - 1 {
            return .tap("boss due at wave \(boss)")
        }
        guard healthReadable else { return due == nil ? .hold : .tap("the health bar cannot be read, and its button is enabled") }
        guard let health = health, let current = panelAmount(health.current), let max = panelAmount(health.max), max > 0 else {
            let since = healthUnreadSince ?? now
            healthUnreadSince = since
            return due != nil && now.timeIntervalSince(since) >= 3 ? .tap("the health bar not read for 3 s") : .hold
        }
        healthUnreadSince = nil
        let fraction = current / max
        let waitsForBoss = bossesEvery == demonBossSpacing && nextBossWave(after: due?.wave ?? wave ?? 0) != nil
        let wouldEnd = !tournament && due != nil && !waitsForBoss && (hit ?? 0) >= current
        if wouldEnd, shielded { heldForShield = true }
        let oneHit = wouldEnd && !shielded
        // Under half for certain. The bar cuts its figures to two decimals: the tower's health is
        // under the figure shown plus one in its last place, and its most at least the figure
        // shown. Taken as shown, exactly half was under it whenever the most's last digit was odd
        // (Second Wind leaves half of 3.0549B, shown 1.52B / 3.05B: 0.498).
        let digit = lastDigit(of: health.current)
        guard oneHit || (digit > 0 ? current + digit <= max * demonHealthPart : current < max * demonHealthPart) else {
            lastDip = nil
            return .hold
        }
        guard health.max == knownMax || health.max == lastDip else {
            lastDip = health.max
            return .hold
        }
        if oneHit, let attack = attack { return .tap("one hit would end it (\(health.current) / \(health.max), a hit at wave \(attack.wave) is \(String(format: "%.3g", hit ?? 0)))") }
        return .tap("health \(Int((fraction * 100).rounded(.down)))% (\(health.current) / \(health.max))")
    }

    /// The game stood still (an upgrade visit): what was being timed starts again.
    mutating func restartTimers() {
        buttonMissingSince = nil
        healthUnreadSince = nil
        lastDip = nil
    }

    /// The button was tapped, and after the tap showed so. Done with this Second Wind unless it still shows enabled (at most two taps).
    mutating func tapped(after: DemonButtonState?, wave: Int? = nil) {
        taps += 1
        tapWave = wave ?? tapWave
        tapUnconfirmed = 0
        if after != .enabled { used = true }
        if after != .enabled || taps >= 2 { due = nil }
    }
}

// MARK: - In the run

/// Every rise this run, for the closing lines: the battle, which, the count, and its wave.
nonisolated(unsafe) var countRises: [(battle: Int, rise: CountRise)] = []

/// The counts the STATS lane (each wave's Utility frame) and the sweep lane (each wave's film) have
/// read since the last look: each
/// rise is recorded (`secondWind`, `demonMode`) with the wave it was seen at and the wave of the
/// reading before, and a Second Wind makes Demon Mode due.
func takeCounts() {
    let sightings = countsSightings.withLock { held -> [CountsSighting] in
        let all = held
        held = []
        return all
    }
    // How far apart the bosses come, by the battle's tier. A tournament's are the league's, and stay as they were.
    if !driver.tournament.isTournament, let tier = titleTierWave(lastPanelKey).tier {
        driver.demon.bossesEvery = battleConditions.bossesEvery(tier: tier) ?? demonBossSpacing
    }
    // The boss waves WAVE INFO showed, for the watch's timing (a wave of the last battle's, read
    // after this one began, is left out as the counts are).
    for wave in bossSightings.withLock({ held -> [Int] in defer { held = [] }; return held }) {
        if let now = driver.wave, wave > now + 5 { continue }
        driver.demon.sawBoss(wave: wave)
    }
    for sighting in attackSightings.withLock({ held -> [AttackSighting] in defer { held = [] }; return held }) {
        if let now = driver.waveNow, sighting.wave > now + 5 { continue }
        driver.demon.sawAttack(sighting)
    }
    for sighting in sightings {
        // A reading of the last battle's, read after this one began: not this battle's.
        if let wave = sighting.wave, let now = driver.wave, wave > now + 5 { continue }
        let tappedBefore = driver.demon.tapUnconfirmed != nil
        let rises = driver.demon.saw(sighting)
        for rise in rises { recordRise(rise, byTool: rise.name == demonModeName ? tappedBefore : rise.name == nukeName && driver.nuke.taps > 0) }
        if rises.contains(where: { $0.name == demonModeName && !$0.beforeWatching }) {
            driver.demon.tapUnconfirmed = nil
        } else if let readings = driver.demon.tapUnconfirmed, sighting.demonMode != nil {
            // Two readings after the tap, and the count has not moved: the tap is not borne out.
            if readings + 1 >= 2 {
                driver.demon.tapUnconfirmed = nil
                recordEvent("demonModeUnconfirmed", ["wave": sighting.wave ?? driver.wave ?? 0, "demonMode": sighting.demonMode ?? 0])
                print(timePrefix(stamp()) + warning("Demon Mode was tapped, and two readings of STATS since still count \(sighting.demonMode ?? 0): the tap is not borne out."))
            } else {
                driver.demon.tapUnconfirmed = readings + 1
            }
        }
    }
}

/// A rise of a life save's count: said, and written to events.jsonl.
func recordRise(_ rise: CountRise, byTool: Bool) {
    var fields: [String: Any] = ["count": rise.count]
    if let wave = rise.wave { fields["wave"] = wave }
    if let since = rise.since { fields["since"] = since }
    if rise.beforeWatching { fields["beforeWatching"] = true }
    let pressed = rise.name == demonModeName || rise.name == nukeName
    if pressed { fields["byTool"] = byTool }
    recordEvent(countEvents[rise.name] ?? "demonMode", fields)
    // The closing lines list the three that fire once or twice a battle; Death Defy and the shield's
    // hits can come every wave or two, and are in the events.
    if rise.name != deathDefyName, rise.name != shieldHitsName { countRises.append((driver.battles, rise)) }
    let said = [secondWindName: "💨 Second Wind fired ", demonModeName: "😈 Demon Mode fired ", deathDefyName: "🍀 Death Defy turned a hit away ",
                shieldHitsName: "🛡️ The Energy Shield took a hit ", nukeName: "☢️ Nuke fired "]
    let when = rise.beforeWatching ? "before the capture was watching (\(rise.count) by wave \(rise.wave.map(String.init) ?? "?"))"
        : "at wave \(rise.wave.map(String.init) ?? "?")" + (rise.since.map { $0 != rise.wave && $0 + 1 != rise.wave ? " (after wave \($0))" : "" } ?? "")
            + " (\(ordinal(rise.count)) this battle)"
    print(timePrefix(stamp()) + paint((said[rise.name] ?? "\(rise.name) ") + when
        + (pressed && byTool ? ", tapped by the capture" : ""), .bold, .magenta))
}

/// The closing lines' account of the triggers, by battle.
func countRisesLine() -> String? {
    guard !countRises.isEmpty else { return nil }
    let byBattle = Dictionary(grouping: countRises, by: \.battle).sorted { $0.key < $1.key }
    let parts = byBattle.map { battle, rises in
        (byBattle.count > 1 ? "battle \(battle): " : "") + rises.map { entry in
            "\(entry.rise.name) " + (entry.rise.beforeWatching ? "before wave \(entry.rise.wave.map(String.init) ?? "?")" : "at wave \(entry.rise.wave.map(String.init) ?? "?")")
        }.joined(separator: ", ")
    }
    return (countRises.contains { $0.rise.name == nukeName } ? "Second Wind, Demon Mode and Nuke: " : "Second Wind and Demon Mode: ") + parts.joined(separator: "; ") + "."
}

/// What the game's export says of the cards in use: whether the card preset has Second Wind and
/// Demon Mode. With either missing, --demon-on-second-wind is off for the battle, and said once.
/// Only an export written within the last six minutes is gone by (the game writes one every five
/// while it runs): an older one may be of another card preset.
func noteCardsInUse(_ export: GameExport, ageSeconds: Int) {
    guard ageSeconds <= Int(exportStaleAfter), !export.cardsActive.isEmpty,
          let secondWind = cardInUse(secondWindName, active: export.cardsActive, catalog: cardCatalog),
          let demonMode = cardInUse(demonModeName, active: export.cardsActive, catalog: cardCatalog) else { return }
    let wasOff = driver.demon.isOff
    driver.demon.cards = (secondWind, demonMode)
    // The card's level, for how long Demon Mode lasts where its ring cannot be watched (NukeWatch.swift).
    demonModeLevel = cardCatalog?.index(of: demonModeName).flatMap { $0 < export.cardLevels.count ? export.cardLevels[$0] : nil }.flatMap { $0 > 0 ? $0 : nil }
    guard options.demonOnSecondWind else { return }
    if driver.demon.isOff, !driver.demon.offSaid {
        driver.demon.offSaid = true
        let missing = [(secondWindName, secondWind), (demonModeName, demonMode)].filter { !$0.1 }.map { $0.0 }
        recordEvent("demonModeOff", ["cardPreset": export.cardPreset ?? "", "missing": missing])
        print(timePrefix(stamp()) + paint("Demon Mode after Second Wind: off for this battle: the card preset in use"
            + (export.cardPreset.map { ", \($0)," } ?? "") + " has no " + missing.joined(separator: " and no ") + ".", .dim))
    } else if wasOff, !driver.demon.isOff {
        driver.demon.offSaid = false
        print(timePrefix(stamp()) + paint("Demon Mode after Second Wind: on: the card preset in use" + (export.cardPreset.map { ", \($0)," } ?? "") + " has both cards.", .dim))
    }
}

/// Says what the watch made of the button, and records it.
private func tell(_ step: DemonStep, picture: CGImage?) {
    let file = "demon-\(captureStamp().name).png"
    let kept = picture.map { keepPicture($0, to: "\(outDir)/\(file)") } ?? false
    var fields: [String: Any] = ["wave": driver.wave ?? 0]
    if kept { fields["file"] = file }
    switch step {
    case .waiting:
        fields["button"] = "disabled"
        recordEvent("demonModeWaiting", fields)
        print(timePrefix(stamp()) + paint("😈 Demon Mode is due, and its button is disabled: the watch goes on, and it is tapped once enabled with the tower under half its health (or, with bosses every \(demonBossSpacing) waves, the wave before the next boss).", .magenta))
    case .gaveUp:
        fields["found"] = false
        fields["tapped"] = false
        recordEvent("demonModeTap", fields)
        print(timePrefix(stamp()) + warning("Demon Mode is due, and no Demon Mode button showed for three seconds: the card may not be in this card preset, or it was tapped by hand. Given up for this Second Wind" + (kept ? " (a picture was kept)." : ".")))
    case .hold, .tap:
        break
    }
}

/// Whether home watches for Demon Mode's button now: Demon Mode is due, and the card preset in
/// use has both cards (`DemonWatch.armed`). A Second Wind of a preset without Demon Mode still
/// makes it due, but starts no watch: until 2026-12-08 it looked for the button three seconds,
/// kept a picture and gave up, every Second Wind of the Push preset.
var demonWatchOn: Bool { options.demonOnSecondWind && (driver.demon.armed || driver.demon.guarding) }

/// A tournament's guard (`DemonWatch.guarding`): no film, no WAVE INFO and no heat read until Demon
/// Mode is tapped, for the modal hides the bar and the button.
var demonGuardOn: Bool { options.demonOnSecondWind && driver.demon.guarding }

/// A tower in danger before Second Wind, out of a tournament (`DemonWatch.holdsForSecondWind`): the wave's cycle
/// is not made (`demonDangerLetsBy`), and nor is what else at home would put the modal or a list over the bar and
/// the button with the game running: a second look at WAVE INFO, the list of perks. (Those went on until
/// 2026-12-27: held back for the tournament's guard alone, they could cover the bar in the seconds it was held for.
/// Seen in the code.) What pauses the game first (a perk's choice, a visit to the upgrades) is no danger to it.
var demonDangerOn: Bool { options.demonOnSecondWind && driver.demon.holdsForSecondWind(at: Date()) }

/// Whether a wave the tile has turned to is let by for the guard. Not a lower one (a new battle), nor
/// one further on than the sprint's tens go in a few waves unread: the modal's title is asked of those.
func demonGuardLetsBy(tile: Int?) -> Bool {
    guard demonGuardOn, let tile = tile, let now = driver.waveNow else { return false }
    return tile > now && tile <= now + 40
}

/// Whether a wave the tile has turned to is let by for a tower in danger before Second Wind
/// (`DemonWatch.noteDanger`), by the same bounds as the guard's. After `demonDangerWaves` running one
/// is filmed all the same: a danger that never ends would otherwise leave the battle unfilmed.
func demonDangerLetsBy(tile: Int?, at now: Date = Date()) -> Bool {
    guard options.demonOnSecondWind, driver.demon.holdsForSecondWind(at: now), let tile = tile, let wave = driver.waveNow,
          tile > wave, tile <= wave + 40 else {
        driver.demon.dangerWavesLetBy = 0
        return false
    }
    guard driver.demon.dangerWavesLetBy < demonDangerWaves else {
        driver.demon.dangerWavesLetBy = 0
        return false
    }
    driver.demon.dangerWavesLetBy += 1
    return true
}

/// Whether a boss is alive that one hit of which would end the tower (`DemonWatch.noteBoss`): asked of
/// each frame at home with the tower alive, before its health is noted.
func demonBossThreat(_ health: HealthRead, bossAlive: () -> Bool) -> Bool {
    guard options.demonOnSecondWind else { return false }
    if let defense = defenseRead() { driver.demon.defense = defense }
    return driver.demon.noteBoss(alive: bossAlive, health, knownMax: healthTrack.accepted?.text)
}

/// The tower's Defense %, from 0 to 1, off its upgrade card as last read. Nil while it has not been.
func defenseRead() -> Double? {
    guard let card = driver.towerStats.latest["Defense %"]?.value, card.unit == "%" else { return nil }
    return card.number / 100
}

/// One reading of the bar at home, with --demon-on-second-wind: the guard's beginning and a Second
/// Wind the bar shows, recorded and said.
func noteDemonHealth(_ health: HealthRead, at now: Date) {
    guard options.demonOnSecondWind else { return }
    let wave = driver.waveNow
    let bar = "\(health.current) / \(health.max)"
    if driver.demon.noteDanger(health, knownMax: healthTrack.accepted?.text, tournament: driver.tournament.isTournament, at: now) {
        recordEvent("demonModeDanger", ["wave": wave ?? 0, "health": bar])
        print(timePrefix(stamp()) + paint("😈 The tower is in danger (\(bar)) at wave \(wave.map(String.init) ?? "?"), with Second Wind still to come: the modal stays closed while it lasts, so that Second Wind is seen on the health bar and Demon Mode can follow it.", .bold, .magenta))
    }
    let seen = driver.demon.noteHealth(health, knownMax: healthTrack.accepted?.text, tournament: driver.tournament.isTournament, wave: wave, at: now)
    if seen.guardBegan {
        recordEvent("demonModeGuard", ["wave": wave ?? 0, "health": bar])
        print(timePrefix(stamp()) + paint("😈 The tower's overheal is gone (\(bar)) at wave \(wave.map(String.init) ?? "?"): the modal stays closed, and Demon Mode is tapped once its button is enabled with the health under half, or a boss is alive that would end the tower in one hit. No wave is filmed until then.", .bold, .magenta))
    }
    if seen.secondWind {
        recordEvent("secondWindOnBar", ["wave": wave ?? 0, "health": bar])
        print(timePrefix(stamp()) + paint("💨 Second Wind, by the health bar: \(bar) at wave \(wave.map(String.init) ?? "?")", .bold, .magenta))
    }
}

/// The game's speed for the watch: x1 from Second Wind until Demon Mode is tapped or given up, then
/// what it was. Called from home with the modal closed.
func settleDemonSpeed() {
    let wanted = options.demonOnSecondWind && driver.demon.wantsSlow
    if wanted, driver.demon.slowedFrom == nil, driver.demon.slowTries < 2, options.gameSpeed > demonWaitSpeed {
        let from = options.gameSpeed
        driver.demon.slowTries += 1
        let outcome = setSpeedQuick(demonWaitSpeed)
        guard outcome.isAt(demonWaitSpeed) else {
            if outcome != .battleOver { print(timePrefix(stamp()) + warning("The game could not be slowed to x\(demonWaitSpeed) while Demon Mode is waited for.")) }
            return
        }
        // What later battles start at, as when the governor slows one (`lowerGameSpeed`).
        if chosenGameSpeed == nil { chosenGameSpeed = from }
        driver.demon.slowedFrom = from
        runAtSpeed(demonWaitSpeed)
        home.wavesSinceSpeedChange = 0
        home.work = []
        recordEvent("demonModeSpeed", ["from": from, "to": demonWaitSpeed, "wave": driver.waveNow ?? 0, "why": "second wind has fired"])
        print(timePrefix(stamp()) + paint("⏬ Game speed x\(from) → x\(demonWaitSpeed): Second Wind has fired, and Demon Mode is waited for.", .bold, .magenta))
    } else if !wanted, let before = driver.demon.slowedFrom {
        driver.demon.slowedFrom = nil
        driver.demon.slowTries = 0
        runAtSpeed(before)
        home.wavesSinceSpeedChange = 0
        home.work = []
        // Not read: set when it can be (`homeDuties`).
        driver.speedOwed = setSpeedQuick(speedToSet()) == .unread
        recordEvent("demonModeSpeed", ["from": demonWaitSpeed, "to": before, "wave": driver.waveNow ?? 0, "why": "demon mode is no longer waited for"])
        print(timePrefix(stamp()) + paint("⏫ Game speed x\(demonWaitSpeed) → x\(before): Demon Mode is no longer waited for.", .bold, .magenta))
    }
}

/// Second Wind has fired (`DemonWatch.armed`): the watch. Home already reads the health bar on
/// every frame the stream hands over (Home.swift); while Demon Mode is due it finds the button on
/// each frame too (`demonModeFrame`), and taps it when `DemonWatch.look` says. Nothing else waits:
/// each wave's cycle still opens the modal for its few seconds, when the bar is out of sight, and
/// an upgrade visit pauses the game, so the health cannot fall meanwhile. (Until 2026-12-05, when
/// the tool stayed on STATS, the modal was closed for the watch and STATS, WAVE INFO, Utility, the
/// sweeps, gems and perks waited.)
/// Records the watch's start, the first time Demon Mode is found due: the event and a line.
func armDemonWatch(first: CGImage?) {
    guard driver.demon.armed, let due = driver.demon.due, driver.demon.armedAt == nil else { return }
    let readable = !healthTemplates.isEmpty
    do {
        driver.demon.armedAt = Date()
        var fields: [String: Any] = ["why": due.why, "secondWind": due.secondWind]
        if let wave = driver.wave { fields["wave"] = wave }
        if let health = first.flatMap({ readHealth($0, words: [], mayVote: false) }) { fields["health"] = "\(health.current) / \(health.max)" }
        recordEvent("demonModeArmed", fields)
        print(timePrefix(stamp()) + paint("😈 Demon Mode is due (\(due.why)): its button is watched from the battle screen with the tower's health, and tapped once the health is under half"
            + (driver.demon.nextBossWave(after: due.wave ?? driver.wave ?? 0).map { " or at wave \($0 - 1), the wave before the next boss" } ?? "") + ".", .bold, .magenta)
            + paint(" Each wave's cycle still opens the modal for a few seconds; everything else goes on as before.", .dim))
        if !readable { print(timePrefix(stamp()) + warning("The health bar's drawings are missing on the Mac, so the health bar cannot be read: Demon Mode is tapped as soon as its button is enabled.")) }
    }
}

/// One frame of the watch, with Demon Mode due: the button found by its pixels, and tapped when
/// `DemonWatch.look` says. True when the watch is over for this Second Wind (tapped, or given up).
func demonModeFrame(_ image: CGImage, pixels: Pixels, health: HealthRead?, in window: GameWindow, at now: Date) -> Bool {
    let button = findDemonButton(pixels)
    // Each change of the button: on 2026-12-16 it was not tapped for a seventh of a second of the dip
    // that took Second Wind, and nothing said whether it was still disabled or not found.
    if demonWatchOn || driver.demon.bossThreat, driver.demon.buttonTurned(button?.state) {
        var fields: [String: Any] = ["wave": driver.waveNow ?? 0, "button": button?.state.rawValue ?? "none"]
        if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
        recordEvent("demonModeButton", fields)
    }
    let shield = energyShield(pixels)
    let step = driver.demon.look(button: button?.state, health: health, knownMax: healthTrack.accepted?.text, healthReadable: !healthTemplates.isEmpty, at: now,
                                 wave: driver.waveNow, tournament: driver.tournament.isTournament, shield: shield)
    if driver.demon.shieldHold.noted(held: driver.demon.heldForShield && step == .hold, shield: shield) { tellShieldHold(demonModeName, health: health) }
    switch step {
    case .tap(let reason):
        guard let button = button else { return false }
        tapDemonMode(button, in: window, picture: image, reason: reason, health: health, shield: shield)
        return driver.demon.due == nil
    case .gaveUp:
        tell(.gaveUp, picture: image)
        return true
    case .waiting:
        tell(.waiting, picture: image)
    case .hold:
        break
    }
    return false
}

/// Taps the Demon Mode button the watch found enabled. A picture before the tap and one after
/// are kept, and `demonModeTap` says what each showed, why it was tapped, and how long it waited.
private func tapDemonMode(_ button: DemonButton, in window: GameWindow, picture image: CGImage, reason: String, health: HealthRead?, shield: ShieldState?) {
    // Tapped for the guard or a boss, with no Second Wind seen: due from here, for the second tap and its count.
    if driver.demon.due == nil { driver.demon.due = (driver.demon.bossThreat ? "a boss that would end the tower" : "the tower's overheal was gone", driver.waveNow, driver.demon.counts.count(secondWindName) ?? 0) }
    guard let due = driver.demon.due else { return }
    let wave = driver.waveNow
    let stampName = captureStamp().name
    let file = "demon-\(stampName).png", fileAfter = "demon-after-\(stampName).png"
    let kept = keepPicture(image, to: "\(outDir)/\(file)")
    tap(pointIn(window, fx: button.x, fy: button.y), wait: 0, purpose: .demon)
    // The button changes once the tap is taken: watched for, 0.4 s at the most.
    let after = waitUntil("Demon Mode's button after the tap", deadline: 0.4, in: window) { image in
        Pixels(image).flatMap(findDemonButton)?.state != .enabled
    } ?? picture(of: window)
    let afterButton = after.flatMap { Pixels($0) }.flatMap(findDemonButton)
    let keptAfter = after.map { keepPicture($0, to: "\(outDir)/\(fileAfter)") } ?? false
    let waited = driver.demon.armedAt.map { Date().timeIntervalSince($0) }
    driver.demon.tapped(after: afterButton?.state, wave: wave)
    // Where its horns stand while it lasts: Nuke waits for them to go (NukeWatch.swift).
    driver.nuke.demonButton = (button.x, button.y)
    // From here a card swap counts its waves, once the count bears the tap out (CardSwap.swift).
    driver.cardSwap.tapWave = wave
    var fields: [String: Any] = ["why": due.why, "reason": reason, "secondWind": due.secondWind, "found": true, "tapped": true, "buttonBefore": button.state.rawValue,
                                 "buttonAfter": afterButton?.state.rawValue ?? "none", "taps": driver.demon.taps, "shield": shield?.rawValue ?? "none"]
    if let wave = wave { fields["wave"] = wave }
    if let dueAt = due.wave, let wave = wave { fields["waitedWaves"] = wave - dueAt }
    if let waited = waited { fields["waitedSeconds"] = (waited * 10).rounded() / 10 }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    if let count = driver.demon.counts.count(demonModeName) { fields["demonModeCount"] = count }
    if kept { fields["file"] = file }
    if keptAfter { fields["fileAfter"] = fileAfter }
    if let saves = driver.lifeSaves { fields["restricted"] = saves.shieldOnlyFatal }
    recordEvent("demonModeTap", fields)
    print(timePrefix(stamp()) + paint("😈 Demon Mode tapped at wave \(wave.map(String.init) ?? "?"), \(reason)"
        + (waited.map { String(format: ", %.0fs after Second Wind was seen", $0) } ?? "") + ": the button showed "
        + (afterButton.map { $0.state.rawValue } ?? "no frame it knows") + " after the tap.", .bold, .magenta))
}
