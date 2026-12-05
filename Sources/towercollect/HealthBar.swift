// The tower's own health, read from the bar on the battle screen.

import CoreGraphics
import Foundation
import Synchronization
import Vision

// MARK: - Where the bar is, and what it says
//
// The battle screen has a panel at the bottom left, beside the Tier / Wave tile: damage, health
// regeneration and the coins multiplier on its first line, and under them a bar with the tower's
// health written on it as "49.77B / 3.04B": current, then maximum. Current is routinely above
// maximum (Recovery Packages heal past it, up to the Max Recovery cap), and the game writes it
// just the same, so that is not a misread.
//
// The Tier / Wave modal covers the whole of that panel on both of its tabs. So under --stats,
// where the tool stays on STATS, the bar is only there to read on the looks the tool makes with
// the modal closed: a look for a gem, a visit to the upgrade panel, the set-up. Those are every
// few minutes, not every wave. Nothing is clicked, closed or waited for on health's account.
//
// It is read two ways, as the Wave Info panel is. By glyph: the bar's text is white, always in
// the same typeface at the same size, so it is cut into glyphs and each compared with stored
// drawings (health-glyphs.json, made from kept peek-*.png screenshots by --health-learn). By
// vote: the recogniser reads the strip under several preparations, and what a majority gives is
// taken. The look's own words (the recogniser has already read the whole screen) are the glyph
// reading's check.

/// The strip the bar's text is looked for in, as fractions of the window (down from the top).
/// In a 1284 by 1902 screenshot the bar's inside is about 165...608 across and 1085...1130 down.
let healthStripAcross = 0.137...0.467
let healthStripDown = 0.5715...0.5935

/// "49.77B/3.04B" as its two halves, or nil when the text is not a health reading.
func parseHealth(_ text: String) -> (current: String, max: String)? {
    let bare = text.replacingOccurrences(of: " ", with: "")
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?[KMBTqQsSOND]?)/(\d+(?:\.\d+)?[KMBTqQsSOND]?)$"#, in: bare, caseSensitive: true) else { return nil }
    return (m[1], m[2])
}

/// The bar's text cut into glyphs, with the pixels they were cut from.
struct HealthGlyphs: Sendable {
    var pixels: Pixels
    var run: GlyphRun
}

func healthStrip(of image: CGImage, margin: CGFloat = 0) -> CGImage? {
    let width = CGFloat(image.width), height = CGFloat(image.height)
    let box = CGRect(x: healthStripAcross.lowerBound * width - margin, y: healthStripDown.lowerBound * height - margin,
                     width: (healthStripAcross.upperBound - healthStripAcross.lowerBound) * width + 2 * margin,
                     height: (healthStripDown.upperBound - healthStripDown.lowerBound) * height + 2 * margin).integral
    return image.cropping(to: box)
}

/// The glyphs of the bar's text, or nil when the strip holds no line of white text (the modal
/// is over it, or another screen is showing).
func healthGlyphs(_ image: CGImage) -> HealthGlyphs? {
    guard let strip = healthStrip(of: image), let pixels = Pixels(strip) else { return nil }
    let lines = inkLines(pixels, white: true, x: 0..<pixels.width, y: 0..<pixels.height)
    // The text is the one tall line. It does not touch the strip's top or bottom.
    guard let line = lines.max(by: { $0.count < $1.count }), line.count * 2 >= pixels.height,
          line.lowerBound > 0, line.upperBound < pixels.height else { return nil }
    let pieces = glyphPieces(pixels, white: true, x: 0..<pixels.width, line: line)
    // "0/0" is the shortest there could be; the longest, "999.99B/999.99B", is fifteen.
    guard pieces.count >= 3, pieces.count <= 20, pieces.first!.x0 > 0, pieces.last!.x1 < pixels.width else { return nil }
    // Digits and suffixes are all one height: the tall pieces give it. (A point is short.)
    let tall = pieces.filter { $0.height * 10 >= line.count * 7 }
    guard let unit = median(tall.map { $0.height }), let top = median(tall.map { $0.y0 }), unit >= 8 else { return nil }
    return HealthGlyphs(pixels: pixels, run: GlyphRun(pieces: pieces, top: top, unit: unit))
}

// MARK: - The drawings

/// health-glyphs.json sits beside glyph-templates.json; TOWER_HEALTH_TEMPLATES names another.
let healthTemplatesPath: String = {
    if let named = environment["TOWER_HEALTH_TEMPLATES"] { return named }
    let home = packageFolder ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    return home.appendingPathComponent("health-glyphs.json").path
}()

func loadHealthTemplates(_ path: String) -> [GlyphTemplate] {
    guard let data = FileManager.default.contents(atPath: path) else { return [] }
    return (try? JSONDecoder().decode([GlyphTemplate].self, from: data)) ?? []
}

/// The stored drawings of the bar's characters. With none (the file is missing), health is read
/// by vote only.
let healthTemplates: TemplateIndex = indexed(loadHealthTemplates(healthTemplatesPath))

/// What the glyphs spell, and whether every one was matched with confidence.
///
/// The slash is found first, weighing every drawing; then each side is read as a value: figures,
/// with a suffix only where one can stand (see `glyphPlace`), so an 8 is not weighed against a B.
func spellHealth(_ glyphs: HealthGlyphs, with templates: TemplateIndex) -> (text: String, sure: Bool) {
    let shapes = glyphs.run.pieces.map { GlyphShape(glyphs.pixels, $0, in: glyphs.run, white: true) }
    let first = shapes.map { nearest($0, in: templates) }
    let slashes = first.indices.filter { first[$0].character == "/" && first[$0].sure }
    guard slashes.count == 1, let slash = slashes.first, slash > 0, slash < shapes.count - 1 else {
        return (first.map { $0.character }.joined(), false)
    }
    var text = "", sure = true
    for side in [0..<slash, (slash + 1)..<shapes.count] {
        var value = ""
        for index in side {
            let match = nearest(shapes[index], in: templates, at: glyphPlace(after: value, last: index == side.upperBound - 1))
            value += match.character
            if !match.sure { sure = false }
        }
        text += value + (side.lowerBound == 0 ? "/" : "")
    }
    return (text, sure)
}

// MARK: - Reading

/// One reading of the bar. `corroborated`: two readers that share nothing gave the same text
/// (the glyphs and the recogniser).
struct HealthRead: Sendable, Equatable {
    var current: String
    var max: String
    /// "glyph" or "vote".
    var reader: String
    var corroborated: Bool
    /// Two pictures a moment apart read the same by glyph (see `glimpseHealth`): what one frame
    /// caught half-drawn is not there in the next.
    var seenTwice = false
}

/// What the recogniser's words say the bar reads, among a look's words: those in the strip.
func healthWord(in words: [Word]) -> String? {
    let inStrip = words.filter {
        healthStripAcross.contains(Double($0.box.midX)) && (healthStripDown.lowerBound - 0.006...healthStripDown.upperBound + 0.006).contains(Double(1 - $0.box.midY))
    }.sorted { $0.box.minX < $1.box.minX }
    let text = inStrip.map { $0.text }.joined().replacingOccurrences(of: " ", with: "")
    return parseHealth(text) == nil ? nil : text
}

/// The bar read by the recogniser alone: the strip under each preparation, and the text most of
/// them give. `also` is a reading already in hand (the look's own words), which has one vote.
/// Two votes are needed, and more than any other text has.
func voteHealth(_ image: CGImage, also word: String? = nil) -> String? {
    // The recogniser does better with some room around a line.
    guard let strip = healthStrip(of: image, margin: CGFloat(image.height) * 0.008) else { return nil }
    let shot = Shot(strip)
    var votes: [String: Int] = [:]
    if let word = word { votes[word, default: 0] += 1 }
    func winner() -> String? {
        guard let top = votes.max(by: { $0.value < $1.value }), top.value >= 2, votes.filter({ $0.value == top.value }).count == 1 else { return nil }
        return top.key
    }
    for (index, preparation) in preparations.enumerated() {
        // The first three always; the last two only while those have not settled it.
        if index >= 3, winner() != nil { break }
        let text = recognise(shot, as: preparation).sorted { $0.box.minX < $1.box.minX }.map { $0.text }.joined().replacingOccurrences(of: " ", with: "")
        if parseHealth(text) != nil { votes[text, default: 0] += 1 }
    }
    return winner()
}

/// The bar in a screenshot of the bare battle screen, or nil when it cannot be read.
///
/// By glyph first. A glyph reading with every glyph sure is taken, and is corroborated when the
/// look's own words agree; when they do not, the strip is put to the vote, and a vote that sides
/// against the glyphs is the one taken (uncorroborated). Without a sure glyph reading it is the
/// vote alone, which is only made when `mayVote` (the look is known to be of the battle screen).
func readHealth(_ image: CGImage, words: [Word], templates: TemplateIndex = healthTemplates, mayVote: Bool = true) -> HealthRead? {
    let word = healthWord(in: words)
    if !templates.isEmpty, let glyphs = healthGlyphs(image) {
        let spelled = spellHealth(glyphs, with: templates)
        if spelled.sure, let parts = parseHealth(spelled.text) {
            if word == spelled.text { return HealthRead(current: parts.current, max: parts.max, reader: "glyph", corroborated: true) }
            guard mayVote else { return HealthRead(current: parts.current, max: parts.max, reader: "glyph", corroborated: false) }
            let vote = voteHealth(image, also: word)
            if let vote = vote, vote != spelled.text, let other = parseHealth(vote) {
                return HealthRead(current: other.current, max: other.max, reader: "vote", corroborated: false)
            }
            return HealthRead(current: parts.current, max: parts.max, reader: "glyph", corroborated: vote == spelled.text)
        }
    }
    guard mayVote, let vote = voteHealth(image, also: word), let parts = parseHealth(vote) else { return nil }
    return HealthRead(current: parts.current, max: parts.max, reader: "vote", corroborated: false)
}

/// A figure of the bar as an exact number: "264.02B" is 264020000000, where the same sum in
/// floating point gives 264019999999.99997.
func healthAmount(_ text: String) -> NSDecimalNumber? {
    guard let m = firstMatch(#"^(\d+(?:\.\d+)?)([KMBTqQsSOND]?)$"#, in: text, caseSensitive: true) else { return nil }
    let powers = ["": 0, "K": 3, "M": 6, "B": 9, "T": 12, "q": 15, "Q": 18, "s": 21, "S": 24, "O": 27, "N": 30, "D": 33]
    guard let power = powers[m[2]] else { return nil }
    let number = NSDecimalNumber(string: m[1])
    return number == .notANumber ? nil : number.multiplying(byPowerOf10: Int16(power))
}

// MARK: - Checks

/// One reading as it is written: the two figures as the game wrote them and as numbers, when it
/// was taken, who read it, and why it is not to be trusted, if it is not.
struct HealthSample: Sendable, Equatable {
    var current: String
    var max: String
    var currentValue: Double
    var maxValue: Double
    /// When the look was made, to the millisecond ("2026-12-02T20-32-45-906").
    var at: String
    var reader: String
    var suspect: [String] = []
}

/// Maximum health was read as one figure and is now read as another.
struct MaxHealthChange: Sendable, Equatable {
    var wave: Int?
    var from: String
    var to: String
    var ratio: Double
    /// When the look before this one was made: a step came between then and now.
    var fromAt: String
    var fields: [String: Any] {
        // (As a decimal, so the line says 0.3 and not 0.29999999999999999.)
        var fields: [String: Any] = ["from": from, "to": to, "ratio": NSDecimalNumber(string: String(format: "%.3f", ratio)), "fromAt": fromAt]
        if let wave = wave { fields["wave"] = wave }
        return fields
    }
}

/// Current health this many times maximum is a misread (a point or a suffix lost), not overheal.
/// The most seen in the kept screenshots is 16.4 times ("49.77B / 3.04B").
let healthOverhealLimit = 100.0

/// What maximum health has been through a battle, and whether each new reading can be believed.
///
/// Maximum health changes for a reason (a Health level bought in the run, a perk, the Death Wave
/// bonus), and then stays. A reading that changes it is believed at once when two readers agree
/// on it; a reading only one reader vouches for has to be seen again, and until then it is
/// suspect. One that is gone on the next look was a misread and never becomes a change.
///
/// Not every change is an event. In a long battle maximum health creeps up by a thousandth every
/// wave or two (18.13B, 18.14B, 18.15B over three waves on 2026-12-03), and health.csv has every
/// one of those. An event is written when maximum is a hundredth or more away from what it was at
/// the last event (or at the battle's first reading); `from` is that figure.
struct HealthTrack: Sendable {
    private(set) var accepted: (text: String, value: Double, at: String)? = nil
    /// Max health as the last event left it.
    private var said: (text: String, value: Double)? = nil
    static let leastChange = 0.01
    private var pending: String? = nil
    private var wave: Int? = nil

    mutating func take(_ read: HealthRead, wave now: Int?, at: String) -> (sample: HealthSample, change: MaxHealthChange?) {
        var sample = HealthSample(current: read.current, max: read.max, currentValue: 0, maxValue: 0, at: at, reader: read.reader)
        guard let current = panelAmount(read.current), let max = panelAmount(read.max) else {
            sample.suspect.append("not a number")
            return (sample, nil)
        }
        sample.currentValue = current
        sample.maxValue = max
        // A lower wave than the last is a new battle: its maximum is its own.
        if let now = now, let before = wave, now < before {
            accepted = nil
            pending = nil
            said = nil
        }
        if let now = now { wave = now }
        if max <= 0 { sample.suspect.append("max is zero") }
        if max > 0, current > max * healthOverhealLimit { sample.suspect.append("current is over \(Int(healthOverhealLimit)) times max") }
        guard sample.suspect.isEmpty else { return (sample, nil) }
        guard let before = accepted else {
            if read.corroborated || read.seenTwice || pending == read.max {
                accepted = (read.max, max, at)
                said = (read.max, max)
                pending = nil
            } else {
                pending = read.max
                sample.suspect.append("max read once, by one reader")
            }
            return (sample, nil)
        }
        if read.max == before.text {
            accepted?.at = at
            pending = nil
            return (sample, nil)
        }
        guard read.corroborated || read.seenTwice || pending == read.max else {
            pending = read.max
            sample.suspect.append("max changed on one look, by one reader")
            return (sample, nil)
        }
        accepted = (read.max, max, at)
        pending = nil
        guard let from = said, from.value > 0, abs(max / from.value - 1) >= HealthTrack.leastChange else { return (sample, nil) }
        said = (read.max, max)
        return (sample, MaxHealthChange(wave: now, from: from.text, to: read.max, ratio: (max / from.value * 1000).rounded() / 1000, fromAt: before.at))
    }
}

/// A wave's health: the last reading before its title turned, and the lowest current health any
/// reading of it showed. Suspect readings are counted and listed, and give neither.
struct WaveHealth: Sendable {
    private(set) var last: HealthSample? = nil
    private(set) var least: HealthSample? = nil
    private(set) var looks = 0
    private(set) var suspects: [HealthSample] = []

    mutating func take(_ sample: HealthSample) {
        looks += 1
        guard sample.suspect.isEmpty else {
            suspects.append(sample)
            return
        }
        last = sample
        if sample.currentValue < least?.currentValue ?? .infinity { least = sample }
    }

    /// The row's "health" field.
    var fields: [String: Any] {
        var fields: [String: Any] = ["looks": looks]
        if let last = last, let least = least {
            fields["current"] = last.current
            fields["max"] = last.max
            fields["min"] = least.current
            fields["currentValue"] = healthAmount(last.current) ?? NSNumber(value: last.currentValue)
            fields["maxValue"] = healthAmount(last.max) ?? NSNumber(value: last.maxValue)
            fields["minValue"] = healthAmount(least.current) ?? NSNumber(value: least.currentValue)
            fields["capturedAt"] = last.at
            fields["reader"] = last.reader
        }
        if !suspects.isEmpty {
            fields["suspect"] = suspects.map { ["current": $0.current, "max": $0.max, "capturedAt": $0.at, "reader": $0.reader, "why": $0.suspect.joined(separator: "; ")] }
        }
        return fields
    }
}

/// The readings of each wave still to be written, by the trip the driver was on when they were
/// made. The capture thread adds; the thread that writes rows takes.
final class HealthLog: Sendable {
    private let waves = Mutex<[Int: WaveHealth]>([:])
    func note(_ sample: HealthSample, trip: Int) {
        waves.withLock { $0[trip, default: WaveHealth()].take(sample) }
    }
    /// A trip's readings, for its row. Those of trips before it will never be asked for.
    func take(_ trip: Int) -> WaveHealth? {
        waves.withLock { all in
            let found = all.removeValue(forKey: trip)
            for key in all.keys where key < trip { all[key] = nil }
            return found
        }
    }
}

let healthLog = HealthLog()

// MARK: - health.csv

var healthCsvPath: String { "\(outDir)/health.csv" }
let healthCsvHeader = "capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect"

/// One reading as a line of health.csv.
func healthCsvLine(_ sample: HealthSample, tier: Int?, wave: Int?) -> String {
    return [sample.at, tier.map(String.init) ?? "", wave.map(String.init) ?? "", sample.current, sample.max,
            healthAmount(sample.current)?.stringValue ?? "", healthAmount(sample.max)?.stringValue ?? "", sample.reader,
            sample.suspect.joined(separator: "; ")].map(csvField).joined(separator: ",")
}

// MARK: - During a capture

/// What the capture thread keeps between looks.
nonisolated(unsafe) var healthTrack = HealthTrack()
/// Looks at the bare battle screen whose bar could not be read, and those that were.
nonisolated(unsafe) var healthLooks = (read: 0, unread: 0, seconds: 0.0)

/// A look has been made. When it shows the battle screen with the modal closed, the health bar
/// is read from the same screenshot and noted for the wave under way. Called on the capture
/// thread, from `look()`, under --stats.
func noteHealth(_ seen: Look) {
    healthPlaces.take(seen.words)
    guard !outDir.isEmpty, !seen.modalOpen else { return }
    // The Tier / Wave tile is only there on the battle screen with nothing over it. Without it
    // (another screen, or a recogniser that is failing) only a sure glyph reading is taken.
    let onBattle = seen.tile != nil
    let began = Date()
    let read = readHealth(seen.image, words: seen.words, mayVote: onBattle)
    healthLooks.seconds += Date().timeIntervalSince(began)
    guard let read = read else {
        if onBattle { healthLooks.unread += 1 }
        return
    }
    healthLooks.read += 1
    recordHealth(read)
}

/// A reading goes through the checks and is written: to its wave, to health.csv, and as an
/// event when it changes max health.
func recordHealth(_ read: HealthRead) {
    let wave = driver.wave
    let (sample, change) = healthTrack.take(read, wave: wave, at: captureStamp().name)
    healthLog.note(sample, trip: currentTrip)
    if !FileManager.default.fileExists(atPath: healthCsvPath) { append(healthCsvHeader, to: healthCsvPath) }
    append(healthCsvLine(sample, tier: titleTierWave(lastPanelKey).tier, wave: wave), to: healthCsvPath)
    if let change = change {
        recordEvent("maxHealthChanged", change.fields)
        print(timePrefix(stamp()) + paint("♥ max health \(change.from) → \(change.to)", .bold) + paint(" (x\(change.ratio)), now \(sample.current) / \(sample.max)", .dim))
    }
}

// MARK: - A look at the bar as each wave begins
//
// The modal covers the bar, so a wave's health can only be had by closing the modal for a
// moment. Once a wave, after its count and its WAVE INFO are in hand, the driver clicks the
// modal's X where it was last found, takes pictures until the bar reads by glyph (twice running,
// with the same max), clicks the Tier / Wave tile where it was last found, and takes pictures until the
// modal is back on STATS. No recognised look is made: two clicks and a few pictures.
//
// The tile is only clicked when the bar has just been read: the box a battle ends on has a
// button where the tile was, and it covers the bar. A look that does not go as it should hands
// over to the slow way back (`showStats`), and three in a row end these looks for the run.

/// Where the modal's X and the Tier / Wave tile were last found, as fractions of the window
/// (down from the top).
struct HealthPlaces: Sendable, Equatable {
    var close: CGPoint? = nil
    var tile: CGPoint? = nil

    /// Takes what a look's words show: the X from the modal's title, or the tile with the modal closed.
    mutating func take(_ words: [Word]) {
        func found(_ pattern: String) -> Word? { words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil } }
        if let title = found(titlePattern) {
            // As `closeModal` places it: a third of the window right of the middle, a little above the title's line.
            close = CGPoint(x: 0.835, y: 1 - title.box.midY - 0.012)
        } else if knownPopUps.allSatisfy({ $0.title(in: words) == nil }), !isGameStats(words), let tile = found(#"^Wave\s*\d+$"#) {
            self.tile = CGPoint(x: tile.box.midX, y: 1 - tile.box.midY)
        }
    }
}

/// How the looks have gone: three failures running and no more are made.
struct HealthLookWatch: Sendable, Equatable {
    private(set) var failures = 0
    private(set) var off = false
    private(set) var made = 0
    private(set) var seconds = 0.0
    static let patience = 3

    /// A look was made. True when it is the failure that ends them.
    mutating func took(_ seconds: Double, read: Bool, back: Bool) -> Bool {
        made += 1
        self.seconds += seconds
        guard !read || !back else { failures = 0; return false }
        failures += 1
        guard failures >= HealthLookWatch.patience, !off else { return false }
        off = true
        return true
    }
}

nonisolated(unsafe) var healthPlaces = HealthPlaces()
nonisolated(unsafe) var healthLookWatch = HealthLookWatch()

/// Whether the Tier / Wave tile may be clicked by its place after this reading of the bar: only
/// with the tower alive.
func tileMayBeClicked(after read: HealthRead) -> Bool { (panelAmount(read.current) ?? 0) > 0 }

/// The modal is on STATS with the wave's count and table in hand: close it, read the bar, open it again.
func glimpseHealth() {
    guard !options.noHealthLooks, !healthLookWatch.off, !healthTemplates.isEmpty, !stopRequested,
          let closeAt = healthPlaces.close, let tileAt = healthPlaces.tile, let window = findWindow(owner: options.app) else { return }
    clickWindow = window
    let began = Date()
    var laps = Laps()
    // Out: the X, and pictures until two running read the same.
    var read: HealthRead? = nil, last: HealthRead? = nil
    // The pictures the bar was read from: the battle with the modal out of the way (for a gem).
    var barPictures: [CGImage] = []
    var limit = Date().addingTimeInterval(0.7)
    let closePoint = pointIn(window, fx: Double(closeAt.x), fy: Double(closeAt.y))
    tap(closePoint, wait: 0.05)
    var clickedAgain = false
    while Date() < limit, !stopRequested {
        guard let image = picture(of: window) else { pause(0.03); continue }
        if let now = readHealth(image, words: [], mayVote: false) {
            // (The last three: a look whose readings keep differing takes a picture every 30 ms.)
            barPictures = barPictures.suffix(2) + [image]
            // (Current moves from one picture to the next; max is what has to hold.)
            if now.max == last?.max { read = now; break }
            // The first reading of the bar: the modal is out of the way, and the second reading
            // is given its time. (The limit once ran out between the two: see below.)
            if last == nil { limit = max(limit, Date().addingTimeInterval(0.5)) }
            last = now
        } else if !clickedAgain, Date().timeIntervalSince(began) > 0.35 {
            // The click did not take: once more, and only with the modal still there to close.
            clickedAgain = true
            if case .neither = showing(image) {} else { tap(closePoint, wait: 0.05) }
        }
        pause(0.03)
    }
    laps.lap(read != nil ? "health look: out, bar read" : "health look: out, bar not read twice")
    if var read = read {
        read.seenTwice = true
        healthLooks.read += 1
        recordHealth(read)
    }
    // Back: the tile, only with the bar in sight, and pictures until the modal shows STATS.
    // (And not with the tower at no health: the box a battle ends on is about to come up, with
    // its PERKS button where the tile is. On 2026-12-03 the bar read "0 / 3.01B" and the tile was
    // clicked a moment before the box showed.)
    var back = false
    // A bar read once is enough to know the modal is closed and the tower alive, though it is
    // not written down as the health: without it the tile was not clicked, and the modal came
    // back the slow way, by recognised looks, in 5 to 17 seconds. On the run of 2026-12-04 that
    // was one wave in nine ("bar NOT read, NOT back by place"), and nearly every wave whose count
    // stopped early or that went by unseen.
    var alive = (read ?? last).map { tileMayBeClicked(after: $0) } ?? false
    /// Whether the Tier / Wave tile is where it is kept, read from its own small part of a
    /// picture: the battle screen with the modal closed. (The box a battle ends on has its
    /// PERKS button there.)
    func tileShows(_ image: CGImage) -> Bool {
        let part = CGRect(x: max(0, tileAt.x - 0.16), y: max(0, 1 - tileAt.y - 0.05), width: 0.32, height: 0.1)
        return recognise(image, region: part).contains { firstMatch(#"^(Tier|Wave)\s*\d+"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
    }
    if read == nil, last == nil, !stopRequested, let shot = takeShot() {
        // No reading of the bar at all (one wave in nine on the runs of 2026-12-04, and nearly
        // every wave whose count stopped early). What the picture shows decides the way back,
        // each quicker than recognised looks, which took 5 to 17 seconds.
        var what = "neither"
        switch showing(shot.image) {
        case .stats(let key):
            // The modal never closed.
            what = "STATS"
            if key == lastPanelKey { sendStats(shot) }
            back = true
        case .waveInfo:
            what = "WAVE INFO"
            back = switchTo(stats: true) != nil
        case .neither:
            // The modal is closed and the bar did not read: the tile itself says the battle is on.
            alive = tileShows(shot.image)
            what = alive ? "the battle, its tile in place" : "neither, and no tile"
        }
        if environment["TOWER_DRIVE_DEBUG"] != nil {
            let file = "health-miss-\(shot.name).png"
            _ = writePNG(shot.image, to: "\(outDir)/\(file)")
            FileHandle.standardError.write("health look: no reading of the bar; the picture shows \(what) (kept as \(file))\n".data(using: .utf8)!)
        }
    }
    laps.lap("health look: between")
    if alive, !back, !stopRequested {
        let tile = pointIn(window, fx: Double(tileAt.x), fy: Double(tileAt.y))
        tap(tile, wait: 0.05)
        // Three seconds, with the tile clicked again every 0.4 while the bar still shows: on the
        // run of 2026-12-04, with every part of the tool at work, the modal did not come back
        // within 1.2 seconds in one wave of six, and the slow way back (recognised looks) took 5
        // to 17 seconds each time: the wave's count stopped early and waves went by unseen.
        limit = Date().addingTimeInterval(3.0)
        var clicked = Date()
        search: while Date() < limit, !stopRequested {
            guard let shot = takeShot() else { pause(0.03); continue }
            switch showing(shot.image) {
            case .stats(let key):
                if key == lastPanelKey { sendStats(shot) }
                back = true
                break search
            case .waveInfo:
                back = switchTo(stats: true) != nil
                break search
            case .neither:
                // Still the battle, half a second on: the click did not take.
                // (Only with the tower still alive on this picture, as for the first click.)
                if Date().timeIntervalSince(clicked) > 0.4, readHealth(shot.image, words: [], mayVote: false).map({ tileMayBeClicked(after: $0) }) ?? tileShows(shot.image) {
                    tap(tile, wait: 0.05)
                    clicked = Date()
                }
            }
            pause(0.03)
        }
    }
    laps.lap(back ? "health look: back by place" : "health look: not back by place")
    let seconds = Date().timeIntervalSince(began)
    let ended = healthLookWatch.took(seconds, read: read != nil, back: back)
    if environment["TOWER_DRIVE_DEBUG"] != nil {
        FileHandle.standardError.write(String(format: "health look: %@, %@ after %.2fs\n", read == nil ? "bar NOT read" : "bar read", back ? "back on STATS" : "NOT back by place", seconds).data(using: .utf8)!)
    }
    // --upgrades: the cash at the top left, from the last picture of the bar, read once the tile
    // has been clicked: the loop buys as soon as it covers the preset's next level (`upgradesDueByCash`).
    if let state = driver.upgrades, state.preset != nil, cashVisitEvery(state.preset!) > 0, let image = barPictures.last,
       let wave = titleTierWave(lastPanelKey).wave {
        if let cash = cashOnBattleScreen(image) { state.cashSeen = (cash, wave) }
        laps.lap("health look: cash")
    }
    // --gems: a gem in those pictures is noted, and the loop's next look takes it. Looked for
    // once the tile has been clicked: the modal is not kept closed any longer for it.
    if !barPictures.isEmpty {
        noteGemsInSight(barPictures)
        // And Demon Mode's button, while it is due (DemonMode.swift).
        noteDemonButtonInSight(barPictures)
        laps.lap("health look: gems")
    }
    guard !back, !stopRequested else { return }
    // The slow way back, as after a look for a gem. (If the battle has ended there is no modal
    // to open, and the loop finds that out on its next look.)
    if let seen = look(), seen.screen == .battleEnded || seen.screen == .mainMenu { sawScreen(seen.screen, image: seen.image) } else { _ = showStats() }
    laps.lap("health look: the slow way back")
    nothingKnownSince = nil
    if ended {
        recordEvent("healthLooksOff", ["made": healthLookWatch.made, "why": read == nil ? "the bar was not read" : "the modal did not come back by its place"])
        print(timePrefix(stamp()) + warning("three looks at the tower's health bar in a row did not go as they should (\(read == nil ? "the bar was not read" : "the modal did not come back by its place")). "
            + "No more are made in this run; health is still read on the looks for gems and the upgrade visits."))
    }
}

// MARK: - --health-read, --health-learn

/// --health-read <picture>: the health bar a kept picture shows, by each reader, and how long each took.
func readHealthPicture(_ path: String) {
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    var began = Date()
    let glyphs = healthGlyphs(image)
    let spelled = glyphs.map { spellHealth($0, with: healthTemplates) }
    let glyphSeconds = Date().timeIntervalSince(began)
    began = Date()
    let vote = voteHealth(image)
    let voteSeconds = Date().timeIntervalSince(began)
    let words = recognise(image)
    began = Date()
    let read = readHealth(image, words: words)
    let readSeconds = Date().timeIntervalSince(began)
    print("glyph: \(spelled.map { "\($0.text)\($0.sure ? "" : " (not sure)")" } ?? "no line of text in the strip")   " + String(format: "%.1f ms", glyphSeconds * 1000))
    print("vote:  \(vote ?? "no agreement")   " + String(format: "%.1f ms", voteSeconds * 1000))
    print("look:  \(healthWord(in: words) ?? "not among the look's words")")
    print("read:  " + (read.map { "\($0.current) / \($0.max) by \($0.reader)\($0.corroborated ? ", corroborated" : "")" } ?? "unread") + String(format: "   %.1f ms", readSeconds * 1000))
    if environment["TOWER_HEALTH_DEBUG"] != nil, let glyphs = glyphs {
        print("pieces: " + glyphs.run.pieces.map { "\($0.x0)+\($0.width)x\($0.height)@\($0.y0)" }.joined(separator: " ") + "  top \(glyphs.run.top) unit \(glyphs.run.unit)")
    }
}

/// --health-learn <folder>: makes health-glyphs.json from the peek-*.png screenshots under a
/// folder of runs. Each bar is cut into glyphs and read by the recogniser under every
/// preparation; where at least three of the five agree and the text has a character for each
/// glyph, each glyph's drawing is put down under its character. A drawing given two characters
/// is left out. Then every picture is read again by glyph and set against the recogniser.
func learnHealthGlyphs(from folder: String) {
    var pictures: [String] = []
    if let walker = FileManager.default.enumerator(atPath: folder) {
        for case let name as String in walker where (name as NSString).lastPathComponent.hasPrefix("peek-") && name.hasSuffix(".png") { pictures.append("\(folder)/\(name)") }
    }
    pictures.sort()
    print("\(pictures.count) peek pictures under \(folder)")
    // What the file already holds is kept: the system's recogniser can stop working part of the
    // way through (see RecogniserOutage), and a second go then adds to the first.
    var labels: [GlyphShape: [String: Int]] = [:]
    for template in loadHealthTemplates(healthTemplatesPath) { labels[template.shape, default: [:]][template.character, default: 0] += template.samples }
    let before = labels.count
    var known: [(path: String, text: String?)] = []
    var noBar = 0, noAgreement = 0, wrongLength = 0, failed = 0
    for path in pictures {
        autoreleasepool {
            guard recogniser.failure == nil else { failed += 1; return }
            guard let image = loadImage(path), let glyphs = healthGlyphs(image) else { noBar += 1; return }
            guard let strip = healthStrip(of: image, margin: CGFloat(image.height) * 0.008) else { return }
            let shot = Shot(strip)
            var votes: [String: Int] = [:]
            for preparation in preparations {
                let text = recognise(shot, as: preparation).sorted { $0.box.minX < $1.box.minX }.map { $0.text }.joined().replacingOccurrences(of: " ", with: "")
                if parseHealth(text) != nil { votes[text, default: 0] += 1 }
            }
            guard recogniser.failure == nil else { failed += 1; return }
            guard let top = votes.max(by: { $0.value < $1.value }), top.value >= 3 else { noAgreement += 1; known.append((path, nil)); return }
            known.append((path, top.key))
            let characters = top.key.map { String($0) }
            guard characters.count == glyphs.run.pieces.count else { wrongLength += 1; return }
            for (piece, character) in zip(glyphs.run.pieces, characters) {
                labels[GlyphShape(glyphs.pixels, piece, in: glyphs.run, white: true), default: [:]][character, default: 0] += 1
            }
        }
    }
    var templates: [GlyphTemplate] = []
    var disputed = 0
    for (shape, named) in labels {
        guard named.count == 1, let (character, samples) = named.first else { disputed += 1; continue }
        templates.append(GlyphTemplate(character: character, shape: shape, samples: samples))
    }
    templates.sort { ($0.character, $1.samples, $0.shape.width) < ($1.character, $0.samples, $1.shape.width) }
    print("\(noBar) with no bar showing, \(noAgreement) the recogniser did not agree on, \(wrongLength) cut into a different number of glyphs")
    if failed > 0 { print(warning("the recogniser stopped working with \(failed) pictures unread. Run it again to add them.")) }
    guard templates.count > before || before == 0 && !templates.isEmpty else {
        print("Nothing new was learned, and \(healthTemplatesPath) is left as it was.")
        return
    }
    print("\(templates.count) drawings of \(Set(templates.map { $0.character }).sorted().joined()) (\(disputed) given two characters and left out)")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(templates), FileManager.default.createFile(atPath: healthTemplatesPath, contents: data) else { fail("could not write \(healthTemplatesPath)") }
    print("written to \(healthTemplatesPath)")
    // Every picture again, by glyph, against what the recogniser agreed on.
    let index = indexed(templates)
    var same = 0, differ = 0, unsure = 0, glyphOnly = 0
    for (path, text) in known {
        autoreleasepool {
            guard let image = loadImage(path), let glyphs = healthGlyphs(image) else { return }
            let spelled = spellHealth(glyphs, with: index)
            guard spelled.sure, parseHealth(spelled.text) != nil else {
                unsure += 1
                print("  not sure: \((path as NSString).lastPathComponent)  glyph \(spelled.text)  recogniser \(text ?? "no agreement")")
                return
            }
            guard let text = text else { glyphOnly += 1; print("  glyph only: \((path as NSString).lastPathComponent)  \(spelled.text)"); return }
            if text == spelled.text { same += 1 } else {
                differ += 1
                print("  differ: \((path as NSString).lastPathComponent)  glyph \(spelled.text)  recogniser \(text)")
            }
        }
    }
    print("by glyph: \(same) as the recogniser, \(differ) different, \(unsure) not sure, \(glyphOnly) read where the recogniser did not agree")
}
