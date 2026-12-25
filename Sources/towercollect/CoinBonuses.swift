// The coin multiplier on the battle screen, and the All Coins Bonuses pop-up it opens.
//
// The battle screen writes the account's coin multiplier left of the Tier / Wave tile, after a
// coin ("x194.25"). A click on it opens All Coins Bonuses: a box with a row for each thing that
// multiplies coins ("Disable ads x1.50", "Starter pack x2.00", … , "Total bonus x190.91"), the
// figures at the right (0.68 across), a row the account does not have written "Inactive". Its X is
// up and right of its title (Screen.swift). TheTowerSDK models the same rows
// (`computeTotalCoinBonus`), and had seen only some of them on a screen.
//
// The multiplier did not move through a whole battle of 2026-12-05 (x194.25 from wave 1 to 1564,
// through a coin perk taken and raised), so it is read once a battle, at the set-up, where the
// game is paused with the modal closed; later looks of the battle screen only watch for it to
// change. The pop-up is read at the set-up too, once a battle: a tap, a read, a picture, the X.

import CoreGraphics
import Foundation

/// The name of the pop-up among the known pop-ups (Screen.swift).
let coinBonusesPopUp = "All Coins Bonuses"

/// What the All Coins Bonuses pop-up says: each row as written, top to bottom, and its total.
struct CoinBonusesRead: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        var label: String
        /// As written: "x1.50", or "Inactive".
        var value: String
        /// The multiplier, when the value is one.
        var multiplier: Double? { speedValue(of: value) }
    }
    var rows: [Row] = []
    /// The "Total bonus" row's figure.
    var total: String?

    /// The pop-up's words: nil when its title is not among them. A row is a figure at the right
    /// (an x-figure or "Inactive", right of 0.58 across and under the title) with the words on its
    /// line to its left; the line is told within 0.012 of the window's height.
    init?(_ words: [Word]) {
        func text(_ word: Word) -> String { latin(word.text.trimmingCharacters(in: .whitespaces)) }
        guard let title = words.first(where: { firstMatch(#"^All\s*Coins\s*Bonuses$"#, in: text($0)) != nil }) else { return nil }
        let below = words.filter { $0.box.midY < title.box.midY - 0.015 }
        let figures = below.filter { word in
            word.box.midX > 0.58 && word.box.midX < 0.85
                && (firstMatch(#"^[xX]\s?\d+(?:[.,]\d+)?$"#, in: text(word)) != nil || firstMatch(#"^Inactive$"#, in: text(word)) != nil)
        }.sorted { $0.box.midY > $1.box.midY }
        for figure in figures {
            let label = below.filter { abs($0.box.midY - figure.box.midY) < 0.012 && $0.box.maxX < figure.box.minX && $0.box.midX > 0.15 }
                .sorted { $0.box.minX < $1.box.minX }.map(text).joined(separator: " ")
            guard !label.isEmpty else { continue }
            let value = text(figure)
            if firstMatch(#"^Total\s*bonus$"#, in: label) != nil { total = value } else { rows.append(Row(label: label, value: value)) }
        }
    }

    init(rows: [Row], total: String?) {
        self.rows = rows
        self.total = total
    }

    /// What is recorded of it.
    var fields: [String: Any] {
        var fields: [String: Any] = ["rows": rows.map { ["label": $0.label, "value": $0.value] }]
        if let total = total { fields["total"] = total }
        return fields
    }

    /// The log's words for it: "Disable ads x1.50, Starter pack x2.00, … = x190.91".
    var text: String {
        rows.map { "\($0.label) \($0.value)" }.joined(separator: ", ") + (total.map { " = \($0)" } ?? "")
    }
}

/// The coin multiplier as the driver knows it this battle, and a different one waiting to be read
/// again before it is believed.
struct CoinMultiplierWatch: Sendable {
    var text: String? = nil
    var value: Double? = nil
    var pending: String? = nil

    /// A reading of a battle screen with nothing over it. Returns the change, once a different
    /// figure has been read twice running.
    mutating func take(_ text: String, _ value: Double) -> (from: String, to: String)? {
        guard let known = self.text else { self.text = text; self.value = value; return nil }
        guard text != known else { pending = nil; return nil }
        guard pending == text else { pending = text; return nil }
        self.text = text; self.value = value; pending = nil
        return (known, text)
    }

    mutating func newBattle() { self = CoinMultiplierWatch() }
}

/// A look the driver made: on the battle screen with nothing over it, the coin multiplier is
/// taken; a change from the battle's is recorded (`coinMultiplierChanged`).
func noteCoinMultiplier(_ seen: Look) {
    guard seen.screen == .battle(modal: .none, popUp: nil) else { return }
    noteCoinMultiplier(words: seen.words)
}

/// The same, from words read off a picture known to be the bare battle screen (at home, a frame
/// whose health bar reads: Home.swift).
func noteCoinMultiplier(words: [Word]) {
    guard let read = coinMultiplierIn(words) else { return }
    if let change = driver.coinMultiplier.take(read.text, read.value) {
        var fields: [String: Any] = ["from": change.from, "to": change.to]
        if let wave = driver.wave { fields["wave"] = wave }
        recordEvent("coinMultiplierChanged", fields)
        print(timePrefix(stamp()) + paint("¢ The coin multiplier went from \(change.from) to \(change.to)", .cyan))
    }
}

/// The coin multiplier at the set-up, and the look it was read on: from the look the modal was
/// closed by, else from one more. The game is paused, so a second picture may well read as the
/// first did: read whole it is tried again, and then the panel beside the tile is read by itself,
/// as it is at home. (In the kept pictures of five set-ups that missed the multiplier, the whole
/// window read it into one word with the regeneration. Read alone, the panel gave the multiplier as
/// its own word in all six pictures tried: 2026-12-16.) Only on the bare battle screen: under a
/// pop-up the figure can still be made out, and a click there would be the pop-up's.
func coinMultiplierAtSetUp(_ closed: Look) -> (seen: Look, read: (text: String, value: Double, word: Word)?) {
    if let read = coinMultiplierIn(closed.words) { return (closed, read) }
    timings.add("coin bonuses: the multiplier looked for again", 0)
    guard let again = look() else { return (closed, nil) }
    if let read = coinMultiplierIn(again.words) { return (again, read) }
    guard again.screen == .battle(modal: .none, popUp: nil) else { return (again, nil) }
    let words = recogniseParts(again.image, [towerStripAndMultiplierRegion])
    noteCoinMultiplier(words: words)
    return (again, coinMultiplierIn(words))
}

/// At the set-up, with the game paused and the modal closed: the coin multiplier the battle
/// screen shows, then All Coins Bonuses opened by a click on it, read, kept as a picture, recorded
/// (`coinBonuses`) and closed by its X. Once a battle. If the click opens anything else, or the
/// pop-up will not close, it is said, the picture kept, and it is not tried again this run.
func readCoinBonusesAtSetUp(_ closed: Look?) {
    guard options.stats, !driver.coinBonusesGivenUp, let first = closed else { return }
    let clock = TimedScope("coin bonuses"); defer { clock.end() }
    // (The multiplier on a look is noted when the look is made: `look`.)
    let (bare, read) = coinMultiplierAtSetUp(first)
    guard let multiplier = read else {
        // What the battle screen showed is kept: of the eleven set-ups that said this from 2026-12-05
        // to 2026-12-15 none had kept it, and the cause could be shown for some of them only.
        let file = "coin-multiplier-not-read-\(captureStamp().name).png"
        let kept = !outDir.isEmpty && keepPicture(bare.image, to: "\(outDir)/\(file)")
        say(warning("The coin multiplier was not read on the battle screen in two looks: All Coins Bonuses is not read this battle" + (kept ? " (a picture was kept)." : ".")))
        return
    }
    say(paint("✓", .green) + " coin multiplier \(multiplier.text)")
    // The pop-up dims the battle screen, the multiplier with it, and the game is paused: the
    // multiplier's part of the screen changing and then holding still is the pop-up up, and that
    // part looking as it did again is it gone. Each way was a fixed 0.4 s and up to three looks of
    // the whole window.
    let around = multiplier.word.box.insetBy(dx: -0.02, dy: -0.01).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    let before = picture(of: bare.window).flatMap { regionSignature($0, region: around) }
    tapUntilChanged(bare.point(multiplier.word), region: around, label: "All Coins Bonuses", deadline: 0.8, in: bare.window, purpose: .info)
    var opened: Look? = nil
    var last: Look? = nil
    for attempt in 0..<2 where !stopRequested {
        if attempt > 0 { pause(0.25) }
        guard let now = look() else { continue }
        last = now
        if now.popUp?.popUp.name == coinBonusesPopUp { opened = now; break }
    }
    let stampName = captureStamp().name
    guard let shown = opened else {
        driver.coinBonusesGivenUp = true
        var fields: [String: Any] = ["opened": false]
        if let other = last, keepPicture(other.image, to: "\(outDir)/coin-bonuses-\(stampName).png") { fields["file"] = "coin-bonuses-\(stampName).png" }
        if let other = last, other.popUp != nil, let close = other.popUpClose { tap(close, wait: 0.4, purpose: .close) }
        recordEvent("coinBonuses", fields)
        say(warning("A tap on the coin multiplier did not open All Coins Bonuses; it is not tried again this run."))
        return
    }
    var fields: [String: Any] = ["multiplier": multiplier.text, "opened": true]
    if let read = CoinBonusesRead(shown.words) {
        fields.merge(read.fields) { _, new in new }
        say(paint("✓", .green) + " All Coins Bonuses: " + read.text)
    }
    let file = "coin-bonuses-\(stampName).png"
    if keepPicture(shown.image, to: "\(outDir)/\(file)") { fields["file"] = file }
    var now = shown
    if let before = before, let close = shown.popUpClose {
        tap(close, wait: 0, purpose: .close)
        let back = waitUntil("All Coins Bonuses closed", deadline: 0.8, in: shown.window) { image in
            guard let now = regionSignature(image, region: around) else { return false }
            return (now.distance(to: before) ?? 99) <= 3
        }
        if let image = back {
            now = Look(window: shown.window, image: image, words: [])
        } else {
            timings.add("coin bonuses: closed the careful way", 0)
            // A look before any tap again, in case the first closed it after all.
            if let after = look() { now = after }
        }
    }
    for _ in 0..<3 where !stopRequested {
        guard now.popUp?.popUp.name == coinBonusesPopUp, let close = now.popUpClose else { break }
        tap(close, wait: 0.4, purpose: .close)
        guard let after = look() else { continue }
        now = after
    }
    if now.popUp?.popUp.name == coinBonusesPopUp {
        driver.coinBonusesGivenUp = true
        fields["closed"] = false
        say(warning("All Coins Bonuses would not close by its X; it is not opened again this run."))
    }
    recordEvent("coinBonuses", fields)
}

// MARK: - --coin-bonuses-read

/// --coin-bonuses-read <picture>: the coin multiplier and the All Coins Bonuses rows a kept
/// picture shows, as the driver reads them.
func readCoinBonusesPicture(_ path: String) {
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    let words = recognise(image)
    print("coin multiplier: " + (coinMultiplierIn(words).map { "\($0.text) = \($0.value)" } ?? "not in sight"))
    let stripWords = recogniseParts(image, [towerStripRegion])
    print("the panel beside the tile: " + stripWords.map { String(format: "\"%@\" (%.3f across, %.3f down)", $0.text, $0.box.midX, 1 - $0.box.midY) }.joined(separator: ", "))
    let strip = towerStripIn(stripWords)
    print("tower damage: " + (strip.damage.map { "\($0.text) = \($0.value)" } ?? "not in sight") + "   regeneration: " + (strip.regen.map { "\($0.text) = \($0.value)" } ?? "not in sight"))
    guard let read = CoinBonusesRead(words) else {
        print("All Coins Bonuses: not in this picture")
        return
    }
    for row in read.rows { print("  " + row.label.padding(toLength: 28, withPad: " ", startingAt: 0) + row.value) }
    print("  " + "Total bonus".padding(toLength: 28, withPad: " ", startingAt: 0) + (read.total ?? "not read"))
}
