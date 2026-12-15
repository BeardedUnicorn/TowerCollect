// Second Wind and Demon Mode: each time either fires is recorded with its wave, read off the
// STATS tab's Counts rows. And with --demon-on-second-wind, once Second Wind fires Demon Mode's
// button is watched from home with the tower's health, and tapped when the health falls under half,
// or, where bosses come every 9 waves, as the wave before the next boss begins.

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
}

/// From the reading lanes to the driver: the counts each Utility frame and film read, in order.
let countsSightings = Mutex<[CountsSighting]>([])

/// From the writer lane to the driver: the waves whose WAVE INFO showed a boss (its Chance above
/// 0%), in order. Each look at the panel adds one, so a wave can come more than once.
let bossSightings = Mutex<[Int]>([])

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
/// The two rows of the Counts section read beside Utility.
let countsNames = [secondWindName, demonModeName]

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
// What it looks like while Demon Mode runs has not been seen: anything else is neither, and is
// not tapped.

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

/// The Demon Mode button in a picture of the battle screen with the modal closed, and whether
/// it is enabled. Nil when no frame of its size and colour is there.
func findDemonButton(_ pixels: Pixels) -> DemonButton? {
    let width = Double(pixels.width), height = Double(pixels.height)
    let x0 = Int(demonBand.across.lowerBound * width), x1 = min(pixels.width, Int(demonBand.across.upperBound * width))
    let y0 = Int(demonBand.down.lowerBound * height), y1 = min(pixels.height, Int(demonBand.down.upperBound * height))
    guard x1 > x0, y1 > y0 else { return nil }
    let w = x1 - x0, h = y1 - y0
    var best: DemonButton? = nil
    for state in [DemonButtonState.enabled, .disabled] {
        var mask = [Bool](repeating: false, count: w * h)
        pixels.data.withUnsafeBufferPointer { data in
            for y in 0..<h {
                var i = ((y + y0) * pixels.width + x0) * 4
                for x in 0..<w {
                    let r = data[i], g = data[i + 1], b = data[i + 2]
                    if state == .enabled ? isEnabledFrame(r, g, b) : isDisabledFrame(r, g, b) { mask[y * w + x] = true }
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
            if members > best?.frame ?? 0 {
                best = DemonButton(state: state, x: (mx + Double(x0)) / width, y: (my + Double(y0)) / height, frame: members)
            }
        }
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
        print((file as NSString).lastPathComponent + "  " + (button.map { String(format: "%@ at %.3f, %.3f (%d of frame)", $0.state.rawValue, $0.x, $0.y, $0.frame) } ?? "no Demon Mode button")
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
        throw PerkError("cards.json is not the JSON names.ts writes")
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
// Where bosses come every 9 waves (Tier 14 and up: WAVE INFO shows Boss 100% at 9, 18, 27 ...),
// a boss takes the whole overheal buffer in one hit, and the tower never shows a health under
// half before it dies: in the nine T14 battles of 2026-12-06 to 11 Demon Mode never fired, and on
// 2026-12-11 it was tapped at "health 0% (0 / 7.26B)". So there it is also tapped as the wave
// before the next boss begins: at level 1 it lasts 180 s, about five T14 waves, and the boss's hit
// falls inside it. Tournaments and other tiers keep the health rule alone (a T7 farm dies to
// Ranged and Basic, and its tap at 48% on 2026-12-09 fired Demon Mode).

/// The boss spacing for which Demon Mode is tapped ahead of the next boss.
let demonBossSpacing = 9

/// What one picture of the watch comes to.
enum DemonStep: Sendable, Equatable {
    /// Nothing to do yet.
    case hold
    /// The button shows disabled: said once, and the watch goes on.
    case waiting
    /// No button for three seconds with the battle in sight: given up for this Second Wind.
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

    mutating func sawBoss(wave: Int) { bossWaves.insert(wave) }

    /// The boss Demon Mode is to meet: the first wave after `after` that the battle's bosses fall
    /// on, when they come every `demonBossSpacing` waves. That takes the last three boss waves seen
    /// to be whole steps of the spacing apart (so one misread Chance cannot set it). A step may be
    /// more than one: Wave Skip jumps boss waves (the Rush run of 2026-12-11 skipped W63 and W90,
    /// and saw bosses at 54, 72, 81), and the panel can miss one. Nil otherwise.
    func nextBossWave(after: Int) -> Int? {
        let last = Array(bossWaves.sorted().suffix(3))
        let steps = zip(last, last.dropFirst()).map { $1 - $0 }
        guard last.count == 3, steps.allSatisfy({ $0 > 0 && $0 % demonBossSpacing == 0 }) else { return nil }
        var next = last[2]
        while next <= after { next += demonBossSpacing }
        return next
    }

    var isOff: Bool { cards.map { !$0.secondWind || !$0.demonMode } ?? false }

    /// Waiting for a Second Wind to answer: on, Demon Mode not due, and not yet used this battle
    /// (no tap, its count not above 0). The Counts rows are then read every second wave however
    /// short the waves are (`utilityVisitDue`): read only at the sweeps, a Second Wind was seen
    /// eleven waves after the one before it, and Demon Mode came half a minute late (2026-12-05).
    var waitingForSecondWind: Bool { !isOff && due == nil && taps == 0 && (counts.count(demonModeName) ?? 0) == 0 }

    /// Demon Mode is due and has a tap left: the health is watched until it is tapped.
    var armed: Bool { !isOff && due != nil && taps < 2 }

    mutating func newBattle() { self = DemonWatch() }

    /// The counts a screenshot read: the rises they make, in order. Each rise of Second Wind
    /// makes Demon Mode due; so does the battle's first reading showing Second Wind with Demon
    /// Mode at 0 (it fired before the tool was watching, and Demon Mode is still there to use).
    mutating func saw(_ sighting: CountsSighting) -> [CountRise] {
        var rises: [CountRise] = []
        if let count = sighting.demonMode, let rise = counts.saw(demonModeName, count: count, wave: sighting.wave) { rises.append(rise) }
        if let count = sighting.secondWind, let rise = counts.saw(secondWindName, count: count, wave: sighting.wave) {
            rises.append(rise)
            if !rise.beforeWatching {
                due = ("second wind seen", sighting.wave, rise.count)
            } else if counts.count(demonModeName) == 0 {
                due = ("second wind before the tool was watching", sighting.wave, rise.count)
            } else if counts.count(demonModeName) == nil {
                spentBeforeWatching = (sighting.wave, rise.count)
            }
            if due != nil { newlyDue() }
        }
        // Demon Mode's count read for the first time at 0, after a Second Wind spent before watching.
        if due == nil, taps == 0, let spent = spentBeforeWatching, counts.count(demonModeName) == 0 {
            spentBeforeWatching = nil
            due = ("second wind before the tool was watching", sighting.wave ?? spent.wave, spent.count)
            newlyDue()
        }
        // The Second Wind that made it due was a misread, taken back (three readings lower): it is due
        // no more. (It was tapped all the same, and the real Second Wind later found it spent.)
        if let made = due, taps == 0, let count = counts.count(secondWindName), count < made.secondWind {
            due = nil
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
    /// Outside a tournament, with the battle's bosses every `demonBossSpacing` waves, it is also
    /// tapped once `wave` is the wave before the next boss after the one Second Wind was seen at
    /// (`due.wave`): whichever comes first.
    mutating func look(button: DemonButtonState?, health: HealthRead?, knownMax: String?, healthReadable: Bool, at now: Date,
                       wave: Int? = nil, tournament: Bool = false) -> DemonStep {
        guard armed else { return .hold }
        switch button {
        case nil:
            let since = buttonMissingSince ?? now
            buttonMissingSince = since
            guard now.timeIntervalSince(since) >= 3 else { return .hold }
            due = nil
            return .gaveUp
        case .disabled?:
            buttonMissingSince = nil
            guard !waitingSaid else { return .hold }
            waitingSaid = true
            return .waiting
        case .enabled?:
            buttonMissingSince = nil
        }
        if !tournament, let wave = wave, let boss = nextBossWave(after: due?.wave ?? wave), wave >= boss - 1 {
            return .tap("boss due at wave \(boss)")
        }
        guard healthReadable else { return .tap("its button is enabled (the health bar cannot be read)") }
        guard let health = health, let current = panelAmount(health.current), let max = panelAmount(health.max), max > 0 else {
            let since = healthUnreadSince ?? now
            healthUnreadSince = since
            return now.timeIntervalSince(since) >= 3 ? .tap("the health bar not read for 3 s") : .hold
        }
        healthUnreadSince = nil
        let fraction = current / max
        // Under half for certain. The bar cuts its figures to two decimals: the tower's health is
        // under the figure shown plus one in its last place, and its most at least the figure
        // shown. Taken as shown, exactly half was under it whenever the most's last digit was odd
        // (Second Wind leaves half of 3.0549B, shown 1.52B / 3.05B: 0.498).
        guard current + lastDigit(of: health.current) <= max / 2 else {
            lastDip = nil
            return .hold
        }
        guard health.max == knownMax || health.max == lastDip else {
            lastDip = health.max
            return .hold
        }
        return .tap("health \(Int((fraction * 100).rounded(.down)))% (\(health.current) / \(health.max))")
    }

    /// The game stood still (an upgrade visit): what was being timed starts again.
    mutating func restartTimers() {
        buttonMissingSince = nil
        healthUnreadSince = nil
        lastDip = nil
    }

    /// The button was tapped, and after the tap showed so. Done with this Second Wind unless it still shows enabled (at most two taps).
    mutating func tapped(after: DemonButtonState?) {
        taps += 1
        tapUnconfirmed = 0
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
    // The boss waves WAVE INFO showed, for the watch's timing (a wave of the last battle's, read
    // after this one began, is left out as the counts are).
    for wave in bossSightings.withLock({ held -> [Int] in defer { held = [] }; return held }) {
        if let now = driver.wave, wave > now + 5 { continue }
        driver.demon.sawBoss(wave: wave)
    }
    for sighting in sightings {
        // A reading of the last battle's, read after this one began: not this battle's.
        if let wave = sighting.wave, let now = driver.wave, wave > now + 5 { continue }
        let tappedBefore = driver.demon.tapUnconfirmed != nil
        let rises = driver.demon.saw(sighting)
        for rise in rises { recordRise(rise, byTool: rise.name == demonModeName && tappedBefore) }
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

/// A rise of Second Wind's or Demon Mode's count: said, and written to events.jsonl.
func recordRise(_ rise: CountRise, byTool: Bool) {
    var fields: [String: Any] = ["count": rise.count]
    if let wave = rise.wave { fields["wave"] = wave }
    if let since = rise.since { fields["since"] = since }
    if rise.beforeWatching { fields["beforeWatching"] = true }
    if rise.name == demonModeName { fields["byTool"] = byTool }
    recordEvent(rise.name == secondWindName ? "secondWind" : "demonMode", fields)
    countRises.append((driver.battles, rise))
    let when = rise.beforeWatching ? "before the tool was watching (\(rise.count) by wave \(rise.wave.map(String.init) ?? "?"))"
        : "at wave \(rise.wave.map(String.init) ?? "?")" + (rise.since.map { $0 != rise.wave && $0 + 1 != rise.wave ? " (after wave \($0))" : "" } ?? "")
            + " (\(ordinal(rise.count)) this battle)"
    print(timePrefix(stamp()) + paint((rise.name == secondWindName ? "💨 Second Wind fired " : "😈 Demon Mode fired ") + when
        + (rise.name == demonModeName && byTool ? ", tapped by the tool" : ""), .bold, .magenta))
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
    return "Second Wind and Demon Mode: " + parts.joined(separator: "; ") + "."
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
        print(timePrefix(stamp()) + warning("Demon Mode is due, and no Demon Mode button showed for three seconds: the card may not be in this card preset, or it was tapped by hand. Given up for this Second Wind" + (kept ? " (\(file))." : ".")))
    case .hold, .tap:
        break
    }
}

/// Whether home watches for Demon Mode's button now: Demon Mode is due, and the card preset in
/// use has both cards (`DemonWatch.armed`). A Second Wind of a preset without Demon Mode still
/// makes it due, but starts no watch: until 2026-12-08 it looked for the button three seconds,
/// kept a picture and gave up, every Second Wind of the Push preset.
var demonWatchOn: Bool { options.demonOnSecondWind && driver.demon.armed }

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
        print(timePrefix(stamp()) + paint("😈 Demon Mode is due (\(due.why)): its button is watched from home with the tower's health, and tapped once the health is under half"
            + (driver.demon.nextBossWave(after: due.wave ?? driver.wave ?? 0).map { " or at wave \($0 - 1), the wave before the next boss" } ?? "") + ".", .bold, .magenta)
            + paint(" Each wave's cycle still opens the modal for a few seconds; everything else goes on as before.", .dim))
        if !readable { print(timePrefix(stamp()) + warning("health-glyphs.json is missing, so the health bar cannot be read: Demon Mode is tapped as soon as its button is enabled.")) }
    }
}

/// One frame of the watch, with Demon Mode due: the button found by its pixels, and tapped when
/// `DemonWatch.look` says. True when the watch is over for this Second Wind (tapped, or given up).
func demonModeFrame(_ image: CGImage, pixels: Pixels, health: HealthRead?, in window: GameWindow, at now: Date) -> Bool {
    let button = findDemonButton(pixels)
    switch driver.demon.look(button: button?.state, health: health, knownMax: healthTrack.accepted?.text, healthReadable: !healthTemplates.isEmpty, at: now,
                             wave: driver.waveNow, tournament: driver.tournament.isTournament) {
    case .tap(let reason):
        guard let button = button else { return false }
        tapDemonMode(button, in: window, picture: image, reason: reason, health: health)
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
private func tapDemonMode(_ button: DemonButton, in window: GameWindow, picture image: CGImage, reason: String, health: HealthRead?) {
    guard let due = driver.demon.due else { return }
    let wave = driver.wave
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
    driver.demon.tapped(after: afterButton?.state)
    var fields: [String: Any] = ["why": due.why, "reason": reason, "secondWind": due.secondWind, "found": true, "tapped": true, "buttonBefore": button.state.rawValue,
                                 "buttonAfter": afterButton?.state.rawValue ?? "none", "taps": driver.demon.taps]
    if let wave = wave { fields["wave"] = wave }
    if let dueAt = due.wave, let wave = wave { fields["waitedWaves"] = wave - dueAt }
    if let waited = waited { fields["waitedSeconds"] = (waited * 10).rounded() / 10 }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    if let count = driver.demon.counts.count(demonModeName) { fields["demonModeCount"] = count }
    if kept { fields["file"] = file }
    if keptAfter { fields["fileAfter"] = fileAfter }
    recordEvent("demonModeTap", fields)
    print(timePrefix(stamp()) + paint("😈 Demon Mode tapped at wave \(wave.map(String.init) ?? "?"), \(reason)"
        + (waited.map { String(format: ", %.0fs after Second Wind was seen", $0) } ?? "") + ": the button showed "
        + (afterButton.map { $0.state.rawValue } ?? "no frame it knows") + " after the tap.", .bold, .magenta))
}
