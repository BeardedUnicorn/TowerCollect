// The cash and the coins, read on every look.
//
// The battle screen writes the run's cash ("$ 1.17M") at its top left, and the coins under it
// ("10.26B"). Both stand above the Tier / Wave modal, so they are in sight on nearly every
// screenshot the driver takes, modal open or not; open, they are dimmed (their white at about half
// its brightness) but read the same. They were only read inside a visit to the upgrade panel, so
// the dashboard's cash moved only when something was bought.
//
// Now each STATS screenshot goes to a lane of its own (`hudReader`), which reads the two lines from
// their own small part of the picture (about 25 ms, against 170 to 260 for the whole window),
// and only when that part has changed since its last read. The words of any look the driver makes
// for itself (with the whole window read) are taken too, at no cost. A reading goes through
// `CashTrack` before it counts: a figure on its own a long way from the last, or coins that fall
// within a battle, wait to be read the same a second time (an "interest" figure floats up over
// the cash now and then, and stray marks were read into it: "•$ 5.09M", ">$ Z.32M").
//
// What is read goes to cash.csv (every reading, with why it was set aside if it was), to the
// wave's row (`cash`: the figures at the wave's last reading, and `coinsGained` since the row
// before), to the dashboard as it changes, and to the upgrade checks (`liveHud`), which decide
// from it whether a visit to the panel buys anything, without closing the modal to look.

import CoreGraphics
import Foundation
import Synchronization

// MARK: - Where the figures are

/// The part of the window the cash and the coins are written in, in the recogniser's fractions
/// (measured up from the bottom): the left 35%, from 0.035 to 0.125 of the height down. On a
/// window 1284 × 1902 the cash's ink is 0.056 to 0.075 down and the coins' about 0.105; the gems
/// under them (0.142) are left out, and the perk bar to the right (0.3 across and on).
let hudRegion = CGRect(x: 0, y: 1 - 0.125, width: 0.35, height: 0.09)

/// Where the coin drawn before the coins' figure ends, as a fraction of the width.
let coinDrawingEnds = 0.055

/// The furthest across the cash's "$" stands, as a fraction of the width: it is drawn at 0.027 to
/// 0.043, and the "$" of "Interest: $5.00K" under it about 0.15 (`cashIn`).
let cashSignAcrossAtMost = 0.09

/// The line the cash is on, and the one the coins are on, as fractions of the height down.
let cashLine = 0.035...0.085
let coinsLine = 0.085...0.125

// MARK: - Reading the figures from words

/// A figure of the top left as the game writes it, cleaned of marks around it, or nil when what
/// was read is not one. The game writes the cash in whole dollars below a thousand ("$18", "$375"),
/// and above that, like the coins, with two decimals and a suffix ("$1.17M", "10.26B").
///
/// Marks before the figure are dropped ("•$ 5.09M", ">$ 2.18M"), and those after it ("$ 2.18M ®"),
/// as are spaces and commas; a Z is a 2 ("$ Z.32M"), ฿ a B, and the Cyrillic letters the
/// recogniser gives for the suffixes are theirs. But a figure that reads anything else where a
/// digit or its suffix should be is set aside, not mended: a point with no digit before it
/// ("$S.09M" taken as 09M would be 9.0M), a letter in a digit's place ("$l.17M"), a suffix the game
/// does not write ("$6.04k"). (The panel's rules for a third decimal read as a suffix are not
/// used here: the top left never writes one.)
func hudFigure(_ text: String) -> String? {
    var figure = latin(text)
    if let sign = figure.firstIndex(of: "$") { figure = String(figure[figure.index(after: sign)...]) }
    // (A lowercase k is a K read small, dimmed under the modal: the game writes no other k.)
    figure = String(figure.filter { $0 != "," && !$0.isWhitespace }.map { $0 == "Z" ? "2" : $0 == "฿" ? "B" : $0 == "k" ? "K" : $0 })
    // What comes before the first digit is a mark, unless it is a point or a letter: then the
    // figure's first digit was misread or lost.
    guard let first = figure.firstIndex(where: { $0.isNumber || $0.isLetter || $0 == "." }), figure[first].isNumber else { return nil }
    figure = String(figure[first...])
    guard let m = firstMatch(#"^(0|[1-9]\d{0,2})(\.\d{2})?([KMBTqQsSOND]?)(.*)$"#, in: figure, caseSensitive: true) else { return nil }
    // A suffix with no decimals, or decimals with no suffix, is not how the game writes it.
    guard (m[2].isEmpty) == (m[3].isEmpty) else { return nil }
    // What follows may be marks, but no letter or digit: those would be part of a figure misread.
    guard !m[4].contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
    return m[1] + m[2] + m[3]
}

/// The cash a look's words show: the "$" word on the cash's line, at the left; or, when the "$"
/// came back as a word of its own, the figure to its right. A word with a "+" before its "$" is
/// the interest that floats up over the cash, not the cash.
///
/// "Interest: $5.00K", written under the cash when interest is paid, is not the cash either. As one
/// word its letters before the "$" say so. Read as two ("Interest:" and "$5.00K"), or with the first
/// lost, the "$5.00K" passed for the cash: three times on the run of 2026-12-05 06:47 (06:56:07,
/// 07:00:27, 07:01:16), set aside only because it was far from the cash before. The cash's "$" is
/// drawn at the window's left edge (0.027 to 0.043 across), the label's about 0.15 across: a "$"
/// further right than `cashSignAcrossAtMost` is the label's. (Not "a word of letters before it on
/// its line": the label's line is 0.013 under the cash's, and that took the cash for a label.)
func cashIn(_ words: [Word]) -> (text: String, value: Double)? {
    struct Spot { let text: String; let across: Double; let down: Double; let left: Double; let width: Double }
    let spots = words.map { Spot(text: latin($0.text.trimmingCharacters(in: .whitespaces)), across: Double($0.box.midX), down: Double(1 - $0.box.midY),
                                 left: Double($0.box.minX), width: Double($0.box.width)) }
        .filter { cashLine.contains($0.down) && $0.across < 0.35 }
    func isCash(_ spot: Spot) -> Bool {
        let text = spot.text
        guard let sign = text.firstIndex(of: "$"), !text.contains("+"), !text[..<sign].contains(where: { $0.isLetter }) else { return false }
        // Where the "$" stands: its share of the word's characters along the word's box.
        let place = spot.left + spot.width * Double(text.distance(from: text.startIndex, to: sign)) / Double(max(1, text.count))
        return place <= cashSignAcrossAtMost
    }
    for sign in spots.filter(isCash).sorted(by: { $0.across < $1.across }) {
        let own = hudFigure(sign.text)
        let beside = spots.filter { $0.across > sign.across && abs($0.down - sign.down) < 0.02 && !$0.text.contains("+") && !$0.text.contains("$") }
            .min { $0.across < $1.across }.flatMap { hudFigure($0.text) }
        for figure in [own, beside].compactMap({ $0 }) {
            if let value = panelAmount(figure) { return ("$" + figure, value) }
        }
    }
    return nil
}

/// The coins a look's words show: the leftmost figure on the line under the cash. The line is
/// placed by the cash when it was read (the coins stand 0.04 of the height under it), else taken
/// as 0.09 to 0.125 down: "Interest: $5.00K" is written between the two, its figure now and then
/// read on its own ("5.00K"), and must not pass for the coins. The coin's own drawing before the
/// figure comes back now and then as a letter of its own ("@ 10.26B", "0 10.26B"): the last part
/// of a word that is a figure is taken.
func coinsIn(_ words: [Word]) -> (text: String, value: Double)? {
    let down = { (word: Word) in Double(1 - word.box.midY) }
    let cashDown = words.filter { $0.text.contains("$") && $0.box.midX < 0.35 && cashLine.contains(down($0)) && cashIn([$0]) != nil }.map(down).first
    let band = cashDown.map { ($0 + 0.025)...($0 + 0.06) } ?? 0.09...0.125
    let line = words.filter { band.contains(down($0)) && $0.box.midX < 0.35 && !$0.text.contains("$") }.sorted { $0.box.minX < $1.box.minX }
    for word in line {
        var text = latin(word.text)
        // A word that begins where the coin is drawn (left of 0.055 of the width; the figure's
        // digits begin at about 0.07) has the coin read into it: "17.22B" for 7.22B on the live run
        // of 2026-12-05, "©7.24B". Its first letter is the coin's.
        if word.box.minX < coinDrawingEnds, let first = text.first, !first.isWhitespace, text.count > 1 { text = String(text.dropFirst()) }
        for part in text.split(separator: " ").reversed() {
            guard let figure = hudFigure(String(part)), let value = panelAmount(figure) else { continue }
            return (figure, value)
        }
    }
    return nil
}

/// Where the coin multiplier is written: on the battle screen, left of the Tier / Wave tile, after
/// a coin drawn at 0.396 across ("x194.25", the account's All Coins Bonuses total). Its ink is 0.42
/// to 0.485 across and 0.541 to 0.556 down on the kept pictures (1284 × 1902). The speed "x5.0"
/// stands right of the tile (0.70 across, 0.505 down), the cards' "x34.35" and the panel's "x1"
/// lower (0.64 down and below), the main menu's "x180.80" higher (0.475 down): none is in the box.
let coinMultiplierAcross = 0.40...0.50
let coinMultiplierDown = 0.53...0.565

/// The coin multiplier a look's words show, with its word (a click on it opens All Coins Bonuses):
/// the x-figure in its box on a battle screen with nothing over it. The coin drawn before it now
/// and then comes back as a letter of the word ("@ x194.25"): the last part is taken. Nil when the
/// modal or a pop-up is over it.
///
/// The figure is placed by its own share of the word, and the word given back is that share: the
/// recogniser now and then reads the health regeneration, the coin and the multiplier as one word
/// ("3.49K/s (C) x194.11", its middle 0.381 across). Placed by that middle the multiplier was
/// passed over, as at the set-up of 2026-12-14 22:17, and a click there would have missed it.
func coinMultiplierIn(_ words: [Word]) -> (text: String, value: Double, word: Word)? {
    for word in words {
        guard coinMultiplierDown.contains(Double(1 - word.box.midY)) else { continue }
        let whole = latin(word.text)
        let letter = word.box.width / CGFloat(max(1, whole.count))
        for part in whole.split(separator: " ").reversed() {
            let box = CGRect(x: word.box.minX + letter * CGFloat(whole.distance(from: whole.startIndex, to: part.startIndex)), y: word.box.minY,
                             width: letter * CGFloat(part.count), height: word.box.height)
            guard coinMultiplierAcross.contains(Double(box.midX)) else { continue }
            let text = String(part)
            // Two decimals, as the game writes it: "x5.0" is the speed's form, not this one.
            guard firstMatch(#"^[xX]\d+[.,]\d{2}$"#, in: text) != nil, let value = speedValue(of: text) else { continue }
            return ("x" + String(text.dropFirst()).replacingOccurrences(of: ",", with: "."), value, Word(text: text, box: box, confidence: word.confidence))
        }
    }
    return nil
}

/// The first line of the panel beside the tile, left of the coin multiplier: the tower's damage
/// after a sword ("7.63M", 0.17 to 0.24 across) and its health regeneration after a heart
/// ("920/s", 0.28 to 0.37), both 0.548 down on the kept pictures (1284 × 1902). The same figures
/// as the Damage and Health Regen cards, there to read on every look with the modal closed.
let towerStripRegion = CGRect(x: 0.12, y: 1 - 0.565, width: 0.29, height: 0.035)

/// The strip and the coin multiplier right of it (0.40 to 0.50 across), on the same line: read
/// together at home once a wave.
let towerStripAndMultiplierRegion = CGRect(x: 0.12, y: 1 - 0.565, width: 0.39, height: 0.035)

/// The damage and the health regeneration the panel beside the tile shows. Each as written and
/// as a number; the icons before them, read into a word, are left out (the last part is taken).
func towerStripIn(_ words: [Word]) -> (damage: (text: String, value: Double)?, regen: (text: String, value: Double)?) {
    var damage: (text: String, value: Double)? = nil
    var regen: (text: String, value: Double)? = nil
    for word in words.sorted(by: { $0.box.minX < $1.box.minX }) where !word.doubted {
        let across = Double(word.box.midX), down = Double(1 - word.box.midY)
        guard (0.53...0.565).contains(down), (0.12...0.41).contains(across) else { continue }
        for part in latin(word.text).split(separator: " ").reversed() {
            // The edge of the heart or the coin drawn beside a figure comes back as a mark ("132.46M'").
            var text = String(part).trimmingCharacters(in: CharacterSet(charactersIn: "'’‘`\".,;:•|")).replacingOccurrences(of: "฿", with: "B")
            // The strip writes two decimals and no more: a third that is an 8 is the B ("1.168"
            // for 1.16B at wave 2232 of 2026-12-06, "3.088" for five waves running).
            if let m = firstMatch(#"^(\d{1,3}\.\d{2})8(/s)?$"#, in: text) { text = m[1] + "B" + m[2] }
            // Only a figure as the strip writes it (`isStripFigure`): any number passed once, and
            // a "1" was written down for 2.66B.
            if text.hasSuffix("/s") {
                if regen == nil, isStripFigure(text, perSecond: true), let value = panelAmount(String(text.dropLast(2))) { regen = (text, value) }
                break
            }
            if across < 0.27, damage == nil, isStripFigure(text, perSecond: false), let value = panelAmount(text) { damage = (text, value); break }
        }
    }
    return (damage, regen)
}

/// Whether a reading of one of the strip's figures counts. The figure moves a little at a time
/// (a level bought, a perk), and the recogniser takes its digits for one another: "119/s" came back
/// as "719/s" for one wave, and "111/s" as "711/s" (2026-12-06). So a reading that is the last
/// one with a single digit exchanged for its lookalike (`lookalikeDigits`), or more than three
/// times away from it, waits until it is read the same again; any other counts at once.
struct StripTrack: Sendable {
    private(set) var accepted: (text: String, value: Double)? = nil
    private var held: String? = nil

    /// Takes a reading: whether it counts.
    mutating func take(_ figure: (text: String, value: Double)) -> Bool {
        guard let last = accepted, figure.text != last.text else {
            (accepted, held) = (figure, nil)
            return true
        }
        let ratio = figure.value / max(last.value, 1e-9)
        let doubtful = oneDigitExchanged(last.text).contains(figure.text) || !((1.0 / 3)...3).contains(ratio)
        if !doubtful || held == figure.text {
            (accepted, held) = (figure, nil)
            return true
        }
        held = figure.text
        return false
    }

    /// Whether a reading is waiting to be read a second time.
    var holding: Bool { held != nil }
}

/// The damage and regeneration of each wave still to be written, by trip, as last read.
final class StripLog: Sendable {
    private struct State {
        var waves: [Int: (damage: (text: String, value: Double)?, regen: (text: String, value: Double)?, at: String)] = [:]
        var damage = StripTrack(), regen = StripTrack()
    }
    private let state = Mutex(State())

    /// Notes a reading of the strip. True when a figure of it waits to be read again (`StripTrack`).
    @discardableResult
    func note(trip: Int, damage: (text: String, value: Double)?, regen: (text: String, value: Double)?, at: String) -> Bool {
        state.withLock { state in
            let damage = damage.flatMap { state.damage.take($0) ? $0 : nil }, regen = regen.flatMap { state.regen.take($0) ? $0 : nil }
            let before = state.waves[trip]
            if damage != nil || regen != nil || before != nil { state.waves[trip] = (damage ?? before?.damage, regen ?? before?.regen, at) }
            return state.damage.holding || state.regen.holding
        }
    }

    /// A trip's figures, as the row's "towerStrip" field. Those of trips before it will never be asked for.
    func take(_ trip: Int) -> [String: Any]? {
        guard let wave = state.withLock({ state -> (damage: (text: String, value: Double)?, regen: (text: String, value: Double)?, at: String)? in
            let found = state.waves.removeValue(forKey: trip)
            for key in state.waves.keys where key < trip { state.waves[key] = nil }
            return found
        }) else { return nil }
        var fields: [String: Any] = ["capturedAt": wave.at]
        if let damage = wave.damage { fields["damage"] = damage.text; fields["damageValue"] = damage.value }
        if let regen = wave.regen { fields["regen"] = regen.text; fields["regenValue"] = regen.value }
        return fields
    }
}

let stripLog = StripLog()

// MARK: - Which readings count

/// One reading of the two figures, as it came.
struct HudReading: Sendable {
    var cash: (text: String, value: Double)?
    var coins: (text: String, value: Double)?
    /// When the picture was taken ("2026-12-05T04-02-56-842").
    var at: String
    /// "crop" (its own small read), "look" (the words of a look the driver made).
    var reader: String
}

/// Whether a reading of a figure counts: the same as the last that counted; or near it (within
/// three times either way); or, a long way off, read the same twice running. Coins never fall
/// within a battle, so coins that fall wait for a second reading too, and coins that fall to a
/// sliver of what they were for many more (`sliverReadings`). A figure set aside says why.
struct FigureTrack: Sendable {
    let rises: Bool
    /// How far from the last a reading may be and count at once (a ratio either way, or up for
    /// a figure that only rises), and how many readings running a figure further off needs.
    let near: ClosedRange<Double>
    let readings: Int
    /// How close readings running must be to each other to stand for one figure: the cash moves
    /// between two readings (interest and kills, half a second apart), the coins hardly.
    let agree: ClosedRange<Double>
    /// A figure that only rises, read at under a tenth of the last: how many readings running it
    /// needs. The coins are drawn over for three to six seconds at a time and read clipped, the
    /// same each second: "74" for 74.06B three times running at wave 3058 of 2026-12-25 03:58, and
    /// "0.03B" for 20.03B, 17 times in the runs of 2026-12-20 to 12-25. Three readings let each
    /// in, and the rows of two waves had the coins gained wrong. Coins spent from the game's menus
    /// in a battle do fall, and stay fallen: twenty readings, about twenty seconds, let that by.
    /// (Since 2026-12-25.)
    static let sliver = 0.1
    static let sliverReadings = 20
    private(set) var accepted: (text: String, value: Double)? = nil
    private var held: (value: Double, count: Int)? = nil

    /// The cash: within three times either way at once (interest, kills, a buy), else on two
    /// readings running that agree within a fifth (after a buy it rises at every reading: two
    /// readings the same never came, and the cash was stuck at what it was before the buy). The
    /// coins: they only rise, and slowly against what is held (a wave's coins are a sliver of
    /// them), so a rise of a tenth counts at once and anything else on three readings running
    /// within a hundredth of each other.
    init(rises: Bool) {
        self.rises = rises
        near = rises ? 1.0...1.1 : (1.0 / 3)...3
        readings = rises ? 3 : 2
        agree = rises ? 0.99...1.01 : 0.8...1.25
    }

    /// Takes a reading. Nil when it counts; else why it was set aside.
    mutating func take(_ figure: (text: String, value: Double)) -> String? {
        defer { if accepted?.value == figure.value { held = nil } }
        let count = held.map { agree.contains(figure.value / max($0.value, 1e-9)) ? $0.count + 1 : 1 } ?? 1
        guard let last = accepted else {
            if count >= 2 { accepted = figure; return nil }
            held = (figure.value, count)
            return "the first reading, until it is read again"
        }
        if figure.value == last.value { accepted = figure; return nil }
        let ratio = figure.value / max(last.value, 1e-9)
        let small = last.value < 1000 && figure.value < 1000
        if small || near.contains(ratio) { accepted = figure; return nil }
        let needed = rises && ratio < Self.sliver ? Self.sliverReadings : readings
        if count >= needed { accepted = figure; return nil }
        held = (figure.value, count)
        let fell = rises && figure.value < last.value
        return (fell ? "lower than \(last.text)" : "far from \(last.text)") + ": until it is read \(needed == 2 ? "again" : "\(needed) times running")"
    }

    /// The figure is no longer held to the last: a new battle (its coins start again).
    mutating func forget() {
        accepted = nil
        held = nil
    }

    /// Whether a reading is waiting to be read a second time.
    var holding: Bool { held != nil }
}

/// The cash and the coins, each held to itself.
struct CashTrack: Sendable {
    var cash = FigureTrack(rises: false)
    var coins = FigureTrack(rises: true)

    /// Takes a reading: why each figure was set aside, if it was.
    mutating func take(_ reading: HudReading) -> (cash: String?, coins: String?) {
        (reading.cash.flatMap { cash.take($0) }, reading.coins.flatMap { coins.take($0) })
    }

    mutating func newBattle() {
        cash.forget()
        coins.forget()
    }

    var holding: Bool { cash.holding || coins.holding }
}

// MARK: - For the wave's row

/// The readings that counted during one wave.
struct WaveCash: Sendable {
    var looks = 0
    var cash: (text: String, value: Double)? = nil
    var coins: (text: String, value: Double)? = nil
    var at: String? = nil
    var battle: Int = 1
    var setAside = 0
}

/// The figures of each wave still to be written, by the trip the driver was on. The cash lane
/// adds; the thread that writes rows takes.
final class CashLog: Sendable {
    private let waves = Mutex<[Int: WaveCash]>([:])
    /// The coins of the last row written, and its battle, for `coinsGained`.
    private let lastRow = Mutex<(coins: Double, battle: Int)?>(nil)

    func note(trip: Int, battle: Int, cash: (text: String, value: Double)?, coins: (text: String, value: Double)?, at: String, setAside: Bool) {
        waves.withLock { all in
            var wave = all[trip] ?? WaveCash()
            wave.looks += 1
            wave.battle = battle
            if setAside { wave.setAside += 1 }
            if let cash = cash { wave.cash = cash; wave.at = at }
            if let coins = coins { wave.coins = coins; wave.at = at }
            all[trip] = wave
        }
    }

    /// A trip's figures, as the row's "cash" field, and the coins gained since the row before in
    /// the same battle. Those of trips before it will never be asked for.
    func take(_ trip: Int) -> [String: Any]? {
        guard let wave = waves.withLock({ all -> WaveCash? in
            let found = all.removeValue(forKey: trip)
            for key in all.keys where key < trip { all[key] = nil }
            return found
        }), wave.cash != nil || wave.coins != nil else { return nil }
        var fields: [String: Any] = ["looks": wave.looks]
        if let cash = wave.cash { fields["cash"] = cash.text; fields["cashValue"] = cash.value }
        if let coins = wave.coins { fields["coins"] = coins.text; fields["coinsValue"] = coins.value }
        if let at = wave.at { fields["capturedAt"] = at }
        if wave.setAside > 0 { fields["setAside"] = wave.setAside }
        if let coins = wave.coins {
            let before = lastRow.withLock { last -> (coins: Double, battle: Int)? in
                defer { last = (coins.value, wave.battle) }
                return last
            }
            // Not a jump of half as much again: that is a misreading put right.
            if let before = before, before.battle == wave.battle, coins.value >= before.coins, coins.value <= before.coins * 1.5 {
                fields["coinsGained"] = coins.value - before.coins
            }
        }
        return fields
    }
}

let cashLog = CashLog()

/// A row's "cash" field into the wave the dashboard is given.
func takeCash(_ fields: [String: Any]?, into wave: inout WaveRecord) {
    guard let fields = fields else { return }
    wave.cashText = fields["cash"] as? String
    wave.cash = (fields["cashValue"] as? NSNumber)?.doubleValue
    wave.coinsText = fields["coins"] as? String
    wave.coins = (fields["coinsValue"] as? NSNumber)?.doubleValue
}

// MARK: - The figures now

/// The cash and coins that counted last, and when, for the upgrade checks and the dashboard.
struct LiveHud: Sendable {
    var cash: Double? = nil
    var cashText: String? = nil
    var coins: Double? = nil
    var coinsText: String? = nil
    /// When the cash was last read and counted (a reading the same as before counts).
    var cashAt: Date? = nil
    var wave: Int? = nil
}

let liveHud = Mutex(LiveHud())

/// The cash read within `seconds`, or nil.
func liveCash(within seconds: Double = 2, now: Date = Date()) -> Double? {
    liveHud.withLock { hud in hud.cashAt.flatMap { now.timeIntervalSince($0) <= seconds ? hud.cash : nil } }
}

// MARK: - cash.csv

var cashCsvPath: String { "\(outDir)/cash.csv" }
let cashCsvHeader = "capturedAt,tier,wave,cash,cashValue,coins,coinsValue,reader,suspect"

func cashCsvLine(_ reading: HudReading, tier: Int?, wave: Int?, suspect: [String]) -> String {
    let number = { (value: Double?) in value.map { String(format: "%.0f", $0) } ?? "" }
    return [reading.at, tier.map(String.init) ?? "", wave.map(String.init) ?? "", reading.cash?.text ?? "", number(reading.cash?.value),
            reading.coins?.text ?? "", number(reading.coins?.value), reading.reader, suspect.joined(separator: "; ")].map(csvField).joined(separator: ",")
}

// MARK: - The lane that reads them

/// Reads the cash and coins off the driver's thread, at the recogniser's turn after the driver's
/// and before the other lanes' (`RecognitionPriority.hud`). Only the newest picture waiting is
/// read; a picture whose top left is as it was at the last read is not read again, unless a
/// figure is waiting to be read a second time.
final class HudReader: @unchecked Sendable {
    private let lane = Lane("cash reader", priority: .hud)
    private let newest = Atomic<Int>(0)
    // The lane's own.
    private var track = CashTrack()
    private var lastSignature: RegionSignature? = nil
    private var lastBattle = 1
    /// Whether the last reading's cash counted: an unchanged picture still shows it.
    private var lastCounted = false

    struct Where: Sendable {
        var trip: Int
        var tier: Int?
        var wave: Int?
        var battle: Int
        var at: String
    }

    /// A picture with the top left in sight, to read when the lane comes to it.
    func read(_ image: CGImage, _ place: Where) {
        guard !outDir.isEmpty else { return }
        let number = newest.add(1, ordering: .relaxed).newValue
        lane.async { [self] in
            // A newer picture is waiting: this one is not read.
            guard newest.load(ordering: .relaxed) == number else { return }
            let signature = regionSignature(image, region: hudRegion, columns: 48, rows: 8)
            // The same picture would be read the same: not read again. (Not even for a figure that
            // waits to be read a second time: the same pixels would give the same misreading.)
            if let signature = signature, let last = lastSignature, (signature.distance(to: last) ?? 99) < 0.75 {
                timings.add("cash read: the top left unchanged", 0)
                // The figures that counted last are still what the screen shows.
                if lastCounted { liveHud.withLock { $0.cashAt = $0.cash == nil ? nil : Date() } }
                return
            }
            lastSignature = signature
            let words = timed("cash read") { recogniseParts(image, [hudRegion]) }
            take(words, place, reader: "crop")
        }
    }

    /// Waits until every picture and look given has been read.
    func drain() { lane.drain() }
    func drain(unless givingUp: () -> Bool) -> Bool { lane.drain(unless: givingUp) }

    /// The words of a look the driver made, which read the whole window: the figures are among them.
    func take(words: [Word], _ place: Where) {
        guard !outDir.isEmpty else { return }
        lane.async { [self] in take(words, place, reader: "look") }
    }

    private func take(_ words: [Word], _ place: Where, reader: String) {
        // The panel beside the tile, when the words are a whole window's with the modal closed.
        let strip = towerStripIn(words)
        if strip.damage != nil || strip.regen != nil { stripLog.note(trip: place.trip, damage: strip.damage, regen: strip.regen, at: place.at) }
        if place.battle != lastBattle {
            lastBattle = place.battle
            track.newBattle()
        }
        let reading = HudReading(cash: cashIn(words), coins: coinsIn(words), at: place.at, reader: reader)
        // (A picture neither figure was read in counts for nothing, however long it stands: the cash before it
        // was said to be as new as the picture.)
        if reader == "crop" { lastCounted = false }
        guard reading.cash != nil || reading.coins != nil else { return }
        let setAside = track.take(reading)
        if reader == "crop" { lastCounted = reading.cash != nil && setAside.cash == nil }
        let counted = (cash: setAside.cash == nil ? reading.cash : nil, coins: setAside.coins == nil ? reading.coins : nil)
        let suspect = [setAside.cash.map { "cash " + $0 }, setAside.coins.map { "coins " + $0 }].compactMap { $0 }
        if !FileManager.default.fileExists(atPath: cashCsvPath) { append(cashCsvHeader, to: cashCsvPath) }
        append(cashCsvLine(reading, tier: place.tier, wave: place.wave, suspect: suspect), to: cashCsvPath)
        cashLog.note(trip: place.trip, battle: place.battle, cash: counted.cash, coins: counted.coins, at: place.at, setAside: !suspect.isEmpty)
        guard counted.cash != nil || counted.coins != nil else { return }
        let now = Date()
        let changed = liveHud.withLock { hud -> LiveHud? in
            let before = hud
            if let cash = counted.cash { hud.cash = cash.value; hud.cashText = cash.text; hud.cashAt = now }
            if let coins = counted.coins { hud.coins = coins.value; hud.coinsText = coins.text }
            hud.wave = place.wave ?? hud.wave
            return before.cashText != hud.cashText || before.coinsText != hud.coinsText ? hud : nil
        }
        if let hud = changed, outputView == .dashboard { onMain { dashboardModel.hud = hud } }
    }
}

let hudReader = HudReader()

/// Where the driver is now, for a reading of the top left: its trip, the title's tier and wave, its battle.
func hudPlace(at: String) -> HudReader.Where {
    return HudReader.Where(trip: currentTrip, tier: titleTierWave(lastPanelKey).tier, wave: driver.waveNow, battle: driver.battles, at: at)
}

// MARK: - --cash-read

/// --cash-read <picture>: what a kept picture's top left reads as, and how long each way took.
func readCashPicture(_ path: String) {
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    // The first request of a process also readies the recogniser: the read is timed three times.
    var times: [Double] = []
    var words: [Word] = []
    for _ in 0..<3 {
        let began = Date()
        words = recogniseParts(image, [hudRegion])
        times.append(Date().timeIntervalSince(began))
    }
    print("words in the top left: " + words.map { "\"\($0.text)\"" }.joined(separator: ", ")
        + "  (" + times.map { String(format: "%.0f", $0 * 1000) }.joined(separator: ", ") + " ms; the first readies the recogniser)")
    print("cash:  " + (cashIn(words).map { "\($0.text) = \(String(format: "%.0f", $0.value))" } ?? "not read"))
    print("coins: " + (coinsIn(words).map { "\($0.text) = \(String(format: "%.0f", $0.value))" } ?? "not read"))
}
