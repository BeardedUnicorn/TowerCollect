// The perks of a battle: when each was taken, read off the bar at the top of the battle screen,
// and which they are, read off the game's list of them.

import AppKit
import CoreGraphics
import Foundation

// MARK: - Perks
//
// A battle earns a perk every so many waves, and with the Auto Pick Perks lab the game takes it
// itself: no choice is shown that a screenshot could catch (none of the 412 whole-window
// pictures kept up to 2026-12-03 shows one). What the screen does show, all the time, is the
// bar at its top, "806 / 858": the wave, and the wave the next perk comes at. It stays readable
// behind the modal. When its second number moves, a perk was taken; that is `perkBar`, and it
// costs one small read a wave and no click.
//
// Which perk it was is only in the game's list of the battle's perks, behind the bar (a tap on
// it) and behind the PERKS button of the GAME STATS box. That list has not been screenshotted
// yet, so reading it is asked for (--perk-list) and tried by hand first (--perks-probe); what
// it reads is `perks`.

// MARK: The catalog

/// A perk of the game's, as TheTowerSDK's catalog has it (perks.json, written by perks.ts).
struct Perk: Sendable, Equatable {
    var index: Int
    var pool: String
    var name: String
    var maxLevel: Int
}

/// What a perk's text comes down to for comparing: its letters, and the sign each of its
/// numbers carries.
///
/// The numbers themselves are left out. The game writes a perk with the value the player's
/// labs give it ("x1.80 Coins" is the catalog's; a lab makes it more), so the same perk is not
/// the same digits on every account. The sign is kept because it tells perks from what is only
/// written like them: "x1.15 Defense Absolute" is a perk and "+1 Defense Absolute" is the
/// notice of a free upgrade; "x1.15 Damage" is a perk and "Damage" is a card of the upgrade panel.
struct PerkText: Sendable, Equatable {
    var letters: String
    /// For each number, in order: "x", "+", "-" or "" when it has none.
    var signs: [String]

    init(_ text: String) {
        // The recogniser gives Cyrillic for some of the game's letters ("Мах", "х37.60").
        let latin: [Character: Character] = ["х": "x", "×": "x", "а": "a", "е": "e", "о": "o", "с": "c", "р": "p", "м": "m", "т": "t", "н": "h", "к": "k", "в": "b", "–": "-", "—": "-", "−": "-"]
        let plain = String(text.lowercased().map { latin[$0] ?? $0 })
        var letters = "", signs: [String] = []
        let characters = Array(plain)
        var at = 0
        while at < characters.count {
            let character = characters[at]
            if character.isNumber {
                var end = at
                while end < characters.count, characters[end].isNumber || ((characters[end] == "." || characters[end] == ",") && end + 1 < characters.count && characters[end + 1].isNumber) { end += 1 }
                // The sign before the number ("x1.80", "+5.0%", "-70%"), or the x after it ("8x").
                var before = at - 1
                while before >= 0, characters[before] == " " { before -= 1 }
                var sign = ""
                if before >= 0, "x+-".contains(characters[before]), characters[before] != "x" || before == 0 || !characters[before - 1].isLetter {
                    sign = String(characters[before])
                    if sign == "x", letters.hasSuffix("x") { letters.removeLast() }
                } else if end < characters.count, characters[end] == "x", end + 1 == characters.count || !characters[end + 1].isLetter {
                    sign = "x"
                    end += 1
                }
                signs.append(sign)
                at = end
            } else {
                if ("a"..."z").contains(character) { letters.append(character) }
                at += 1
            }
        }
        self.letters = letters
        self.signs = signs
    }

    /// Whether another text's numbers could be this one's: as many, and no sign that differs.
    /// A sign the recogniser dropped is let pass; one it read as another is not.
    func signsFit(_ read: PerkText) -> Bool {
        guard signs.isEmpty == read.signs.isEmpty else { return false }
        return zip(signs, read.signs).allSatisfy { $0.isEmpty || $1.isEmpty || $0 == $1 }
    }
}

/// What a line of text was matched to.
struct PerkMatch: Sendable, Equatable {
    /// The catalog's perk, or nil when the text is none of them.
    var perk: Perk?
    /// The text as it was read: it has the value the game showed.
    var raw: String
    /// Letters that had to change for the match.
    var distance: Int

    var name: String { perk?.name ?? raw }
    /// As it goes into an event: the catalog's name and index, and the text read when it says
    /// anything the name does not.
    var object: [String: Any] {
        var object: [String: Any] = ["perk": name]
        if let perk = perk {
            object["index"] = perk.index
            object["pool"] = perk.pool
            if raw != perk.name { object["raw"] = raw }
        } else {
            object["unmatched"] = true
        }
        return object
    }
}

struct PerkCatalog: Sendable {
    var perks: [Perk]
    var source: String
    private var texts: [PerkText]

    init(perks: [Perk], source: String = "") {
        self.perks = perks
        self.source = source
        texts = perks.map { PerkText($0.name) }
    }

    /// Letters a misread may have wrong (a swapped pair counts as two): none in a short name (where one letter is another
    /// word), one in a middling one, a sixth of a long one.
    static func allowance(_ letters: Int) -> Int { letters < 6 ? 0 : (letters < 12 ? 1 : min(6, letters / 6)) }

    /// The perk a text names: the nearest by letters, when it is near enough, its numbers carry
    /// the same signs, and no other perk is as near. Otherwise the text, unmatched.
    func match(_ text: String) -> PerkMatch {
        let raw = text.trimmingCharacters(in: .whitespaces)
        let read = PerkText(raw)
        var best: (index: Int, distance: Int)? = nil, tied = false
        for (index, known) in texts.enumerated() where known.signsFit(read) {
            let distance = editDistance(read.letters, known.letters)
            guard distance <= Self.allowance(known.letters.count) else { continue }
            if let now = best, distance >= now.distance { tied = tied || distance == now.distance; continue }
            best = (index, distance)
            tied = false
        }
        guard let found = best, !tied else { return PerkMatch(perk: nil, raw: raw, distance: 0) }
        return PerkMatch(perk: perks[found.index], raw: raw, distance: found.distance)
    }
}

struct PerkError: Error, Equatable, CustomStringConvertible {
    var message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

var perkCatalogPath: String { "\(packageFolder?.path ?? ".")/perks.json" }

func parsePerkCatalog(_ data: Data) throws -> PerkCatalog {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = root["perks"] as? [[String: Any]] else {
        throw PerkError("the perk catalog is not the JSON perks.ts writes")
    }
    let perks = try rows.map { row -> Perk in
        guard let index = row["index"] as? Int, let pool = row["pool"] as? String, let name = row["name"] as? String, let maxLevel = row["maxLevel"] as? Int else {
            throw PerkError("the perk catalog has a row it cannot read: \(row["name"] ?? "?")")
        }
        return Perk(index: index, pool: pool, name: name, maxLevel: maxLevel)
    }
    return PerkCatalog(perks: perks, source: root["source"] as? String ?? "")
}

func loadPerkCatalog(_ path: String = perkCatalogPath) throws -> PerkCatalog {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw PerkError("\(path) is missing. ./capture writes it from TheTowerSDK (it needs node and this folder's packages: pnpm install).")
    }
    return try parsePerkCatalog(data)
}

// MARK: The bar

/// The bar at the top of the battle screen: the wave, and the wave the next perk comes at.
struct PerkBar: Sendable, Equatable {
    var wave: Int
    var next: Int
}

/// Where the bar is, in Vision's terms (the window's top is 1). On the 409 whole-window pictures
/// it was read in, its figure sat 0.47 to 0.55 across and 0.93 to 0.94 up: with a battle
/// running, behind the modal, and over the GAME STATS box.
let perkBarStrip = CGRect(x: 0.3, y: 0.9, width: 0.4, height: 0.075)

/// The bar as its text says it, or nil when it is not the bar's.
///
/// It is written "806 / 858". The recogniser also gives it with the stroke lost ("1859 1901")
/// or read as a digit ("23977 2453", on the GAME STATS picture of 2026-12-02, for 2397 / 2453):
/// a first number that is greater than the second, and is not once its last digit is dropped,
/// has the stroke as that digit.
func perkBar(text: String) -> PerkBar? {
    let plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0")
    if let m = firstMatch(#"^(\d+)\s*[/|]\s*(\d+)$"#, in: plain), let wave = Int(m[1]), let next = Int(m[2]), next >= wave {
        return PerkBar(wave: wave, next: next)
    }
    guard let m = firstMatch(#"^(\d+)\s+(\d+)$"#, in: plain), let first = Int(m[1]), let next = Int(m[2]) else { return nil }
    if next >= first { return PerkBar(wave: first, next: next) }
    if let last = m[1].last, "71".contains(last), first / 10 <= next, first / 10 > 0 { return PerkBar(wave: first / 10, next: next) }
    return nil
}

/// The bar among a look's words. It is one word, or (once in 412 pictures) its two numbers as
/// two words side by side.
func perkBar(in words: [Word]) -> PerkBar? {
    let inStrip = words.filter { perkBarStrip.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
    for word in inStrip { if let bar = perkBar(text: word.text) { return bar } }
    let numbers = inStrip.filter { firstMatch(#"^\d+\s*/?$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }.sorted { $0.box.midX < $1.box.midX }
    if numbers.count == 2, abs(numbers[0].box.midY - numbers[1].box.midY) < 0.012 {
        return perkBar(text: numbers[0].text.trimmingCharacters(in: .whitespaces) + " " + numbers[1].text.trimmingCharacters(in: .whitespaces))
            ?? perkBar(text: numbers[0].text.trimmingCharacters(in: .whitespaces) + numbers[1].text.trimmingCharacters(in: .whitespaces))
    }
    return nil
}

/// The part of a screenshot the bar is read from: its own line and no more. (Read with the
/// whole strip, the "Boss Stats" bar a boss wave puts under it is cut through its middle, and
/// the recogniser then gave nothing for either: 8 of 326 kept pictures.)
let perkBarLine = CGRect(x: 0.3, y: 0.915, width: 0.4, height: 0.045)

/// The bar in a screenshot: one read of its line.
func perkBar(in image: CGImage) -> PerkBar? {
    // (A region's words are placed within the region: they are put back in the window.)
    let region = perkBarLine
    let words = recognise(image, region: region).map { word in
        Word(text: word.text, box: CGRect(x: region.minX + word.box.minX * region.width, y: region.minY + word.box.minY * region.height,
                                          width: word.box.width * region.width, height: word.box.height * region.height))
    }
    return perkBar(in: words)
}

/// The bar's second number moved: a perk was taken.
struct PerkBarChange: Sendable, Equatable {
    /// The wave the bar showed when the new number was first seen.
    var wave: Int
    /// The wave the perk came at, where the bar was seen before it, and the wave the next comes at.
    var before: Int?
    var next: Int
    /// Perks seen taken this battle, this one counted, and whether the battle was watched
    /// from before its first (so the count is all of them).
    var taken: Int
    var fromStart: Bool
    /// Set when this is no perk: the number the bar was wrongly read as before, now put right.
    var corrects: Int? = nil

    var fields: [String: Any] {
        var fields: [String: Any] = ["wave": wave, "next": next, "taken": taken, "fromStart": fromStart]
        if let before = before { fields["before"] = before }
        if let corrects = corrects { fields["corrects"] = corrects }
        return fields
    }
    var text: String {
        if let corrects = corrects { return "the next perk comes at wave \(next), not \(corrects) as the bar was read before" }
        return "perk \(fromStart ? "\(taken)" : "(\(taken) seen)") taken" + (before.map { ", due at wave \($0)" } ?? "") + ": seen at wave \(wave), the next comes at \(next)"
    }
}

/// Follows the bar through a battle and says when a perk was taken.
///
/// A read is believed when its first number is the wave the driver is on (the bar and the
/// modal's title say the same wave), and a new second number only once two reads have given it:
/// one misread digit would otherwise be a perk.
struct PerkBarWatch: Sendable {
    /// The wave the next perk comes at, as last settled.
    var next: Int? = nil
    /// A second number seen once and not yet again, with the wave it was seen at.
    var unsettled: (next: Int, wave: Int)? = nil
    var taken = 0
    var fromStart = false
    /// The wave of the last read that was believed.
    var lastWave: Int? = nil

    /// Whether the next look should read the bar again at once: a new number waits to be seen twice.
    var wantsAnotherRead: Bool { unsettled != nil }

    mutating func newBattle() { self = PerkBarWatch() }

    /// A read of the bar, with the wave the modal's title shows. Gives the change it settles.
    mutating func saw(_ bar: PerkBar, wave: Int) -> PerkBarChange? {
        // The wave may have turned between the title's read and the bar's.
        guard abs(bar.wave - wave) <= 1 else { return nil }
        if let last = lastWave, bar.wave < last { newBattle() }
        lastWave = bar.wave
        guard let known = next else {
            // The battle's first read. Before the first perk the bar shows where it comes.
            guard let waiting = unsettled, waiting.next == bar.next else { unsettled = (bar.next, bar.wave); return nil }
            next = bar.next
            unsettled = nil
            // (The first perk comes no sooner than a few dozen waves in: a battle met at wave
            // 1 to 10 has taken none.)
            fromStart = waiting.wave <= 10
            return nil
        }
        guard bar.next != known else { unsettled = nil; return nil }
        guard let waiting = unsettled, waiting.next == bar.next else { unsettled = (bar.next, bar.wave); return nil }
        // A perk is not taken before its wave, and the wave of the next only goes up. Another
        // number on waves short of the one settled, at two of them, is the bar read right
        // where the settled one was read wrong: it is put right, and no perk counted.
        guard bar.next > known, bar.wave >= known else {
            guard waiting.wave != bar.wave else { return nil }
            next = bar.next
            unsettled = nil
            return PerkBarChange(wave: bar.wave, before: nil, next: bar.next, taken: taken, fromStart: fromStart, corrects: known)
        }
        next = bar.next
        unsettled = nil
        taken += 1
        return PerkBarChange(wave: waiting.wave, before: known, next: bar.next, taken: taken, fromStart: fromStart)
    }
}

// MARK: The list

/// One perk of the game's list, as read.
struct PerkListed: Sendable, Equatable {
    var match: PerkMatch
    var count: Int
    var object: [String: Any] {
        var object = match.object
        object["count"] = count
        return object
    }
}

/// The perks named among a screen's words.
///
/// A long perk is written over two or three lines, and each line is a word of its own to the
/// recogniser: lines that stand one under another are also tried joined, the longest join first.
/// A perk that is listed more than once, or with a count after it ("x2"), is counted.
func perksListed(in words: [Word], catalog: PerkCatalog, ignoring known: Set<String> = []) -> [PerkListed] {
    let lines = words.filter { PerkText($0.text).letters.count >= 3 }.sorted { ($0.box.midY, -$0.box.minX) > ($1.box.midY, -$1.box.minX) }
    let height = lineHeight(of: lines)
    func follows(_ lower: Word, _ upper: Word) -> Bool {
        let gap = upper.box.minY - lower.box.maxY
        return gap > -height * 0.5 && gap < height * 1.2 && lower.box.minX < upper.box.maxX && upper.box.minX < lower.box.maxX
    }
    var found: [PerkListed] = []
    var used = Set<Int>()
    for start in lines.indices where !used.contains(start) {
        // The lines under this one, each following the last.
        var chain = [start]
        for next in lines.indices where next > chain.last! && !used.contains(next) && chain.count < 3 {
            if follows(lines[next], lines[chain.last!]) { chain.append(next) }
        }
        for length in stride(from: chain.count, through: 1, by: -1) {
            let part = Array(chain.prefix(length))
            let text = part.map { lines[$0].text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            let match = catalog.match(text)
            guard match.perk != nil, !known.contains(text) else { continue }
            used.formUnion(part)
            // A count written after the name: "x2" at the line's end, beyond the perk's own numbers.
            let extra = PerkText(text).signs.count - PerkText(match.perk!.name).signs.count
            let count = extra > 0 ? firstMatch(#"[x×]\s?(\d{1,2})\)?$"#, in: text).flatMap { Int($0[1]) } : nil
            if let index = found.firstIndex(where: { $0.match.perk == match.perk }) {
                found[index].count += count ?? 1
            } else {
                found.append(PerkListed(match: match, count: count ?? 1))
            }
            break
        }
    }
    return found
}

/// A read of the list, beside the one before it.
struct PerkListRead: Sendable {
    var listed: [PerkListed]
    /// What this read has that the last did not: a perk not there before, or one with a higher count.
    var new: [PerkListed]

    init(_ listed: [PerkListed], after before: [PerkListed]) {
        self.listed = listed
        new = listed.compactMap { now in
            let had = before.first { $0.match.name == now.match.name }?.count ?? 0
            return now.count > had ? PerkListed(match: now.match, count: now.count - had) : nil
        }
    }
    var taken: Int { listed.reduce(0) { $0 + $1.count } }
}

/// The fields of a `perks` event.
func perksFields(_ read: PerkListRead, wave: Int?, where place: String, file: String?, closedBy: String?) -> [String: Any] {
    var fields: [String: Any] = ["active": read.listed.map { $0.object }, "new": read.new.map { $0.object }, "taken": read.taken, "where": place]
    if let wave = wave { fields["wave"] = wave }
    if let file = file { fields["file"] = file }
    if let closedBy = closedBy { fields["closedBy"] = closedBy } else { fields["closed"] = false }
    return fields
}

// MARK: - In the run

/// What the driver knows of the battle's perks.
struct PerkWatch: Sendable {
    var bar = PerkBarWatch()
    /// The list as last read, and whether the bar has moved since.
    var listed: [PerkListed] = []
    var listDue = false
    /// Set when the list would not open, or would not close: it is not tried again this run.
    var listGivenUp = false
    /// The catalog, or nil when perks.json is missing: perks are then recorded as read.
    var catalog: PerkCatalog? = nil
    var catalogAsked = false

    mutating func newBattle() {
        bar.newBattle()
        listed = []
        listDue = false
    }
}

/// The catalog, loaded once. Without it (no perks.json) the names are kept as they were read.
func perkCatalog() -> PerkCatalog {
    if !driver.perks.catalogAsked {
        driver.perks.catalogAsked = true
        do { driver.perks.catalog = try loadPerkCatalog() } catch {
            print(timePrefix(stamp()) + warning("perks: \(error). Perks are recorded as they are read, without the catalog's names."))
        }
    }
    return driver.perks.catalog ?? PerkCatalog(perks: [])
}

/// A new wave's STATS screenshot (or the one after, when a new number waits to be seen twice):
/// reads the bar behind the modal, and records the perk when its second number has moved.
func watchPerkBar(in image: CGImage) {
    guard let wave = driver.wave, recogniser.failure == nil, let bar = perkBar(in: image) else { return }
    guard let change = driver.perks.bar.saw(bar, wave: wave) else { return }
    // The strip is kept: a kept STATS screenshot is cut to the modal, and the bar is above it.
    let file = "perk-bar-\(captureStamp().name).png"
    var fields = change.fields
    if let strip = cropped(image, to: CGRect(x: 0, y: 0.9, width: 1, height: 0.1)), writePNG(strip, to: "\(outDir)/\(file)") { fields["file"] = file }
    recordEvent("perkBar", fields)
    print(timePrefix(stamp()) + paint("✦ " + change.text + ".", .bold, .cyan))
    if change.corrects == nil { driver.perks.listDue = true }
}

/// Whether the list should be read now (--perk-list): the bar has moved since it last was.
func perkListDue() -> Bool { options.perkList && driver.perks.listDue && !driver.perks.listGivenUp }

/// What can close the list, in the order tried. Never a perk: a word that says so, the thing
/// that opened it, and where the modal of the same frame has its X.
private func closeAttempts(_ seen: Look, opener: CGPoint) -> [(name: String, point: CGPoint)] {
    var attempts: [(String, CGPoint)] = []
    if let word = seen.word(#"^(CLOSE|BACK|DONE|OK)$"#) { attempts.append((word.text.trimmingCharacters(in: .whitespaces).uppercased(), seen.point(word))) }
    if let title = seen.word(#"^(ACTIVE\s*|CURRENT\s*|YOUR\s*)?PERKS?(\s*LIST)?$"#, where: { $0.box.midY > 0.5 }) {
        attempts.append(("the X by the title", seen.point(title, right: 0.335 + (0.5 - title.box.midX), up: 0.012)))
    }
    attempts.append(("the same place again", opener))
    return attempts
}

/// Opens the game's list of the battle's perks with one tap at `opener`, reads it, keeps its
/// picture, and closes it. `back` says a look shows the screen the tap was made from.
///
/// Nothing in the list is tapped. If the tap opens nothing that names a perk, or the list will
/// not close, it is said, recorded, and not tried again this run.
@discardableResult
func readPerkList(from first: Look, opener: CGPoint, where place: String, verbose: Bool = false, back: (Look) -> Bool) -> PerkListRead? {
    let catalog = perkCatalog()
    // What the screen already says that reads like a perk (a free upgrade's notice) is not the list's.
    let already = Set(first.words.map { $0.text.trimmingCharacters(in: .whitespaces) })
    tap(opener, wait: 0.7)
    guard !stopRequested, let seen = look() else { return nil }
    let file = "perks-\(captureStamp().name).png"
    let kept = writePNG(seen.image, to: "\(outDir)/\(file)")
    let listed = perksListed(in: seen.words, catalog: catalog, ignoring: already)
    if verbose {
        say("after the tap the screen is: \(seen.screen.name)" + (kept ? "   (kept as \(file))" : ""))
        for word in seen.words.sorted(by: { $0.box.midY > $1.box.midY }) where !already.contains(word.text.trimmingCharacters(in: .whitespaces)) {
            say(String(format: "  %.3f across, %.3f down   ", word.box.midX, 1 - word.box.midY) + word.text)
        }
    }
    // Back to where it was opened from.
    var closedBy: String? = back(seen) ? "it was not in the way" : nil
    var now = seen
    for attempt in closeAttempts(seen, opener: opener) where closedBy == nil && !stopRequested {
        tap(attempt.point, wait: 0.6)
        guard let after = look() else { continue }
        now = after
        if back(after) { closedBy = attempt.name }
        if verbose { say("tapped \(attempt.name): " + (closedBy != nil ? paint("the screen is back", .green) : "the screen is \(after.screen.name)")) }
    }
    let read = PerkListRead(listed, after: driver.perks.listed)
    var fields = perksFields(read, wave: driver.wave ?? perkBar(in: first.words)?.wave, where: place, file: kept ? file : nil, closedBy: closedBy)
    if listed.isEmpty { fields["screen"] = seen.screen.name }
    recordEvent("perks", fields)
    if listed.isEmpty {
        driver.perks.listGivenUp = true
        print(timePrefix(stamp()) + warning("perks: the tap opened nothing that names a perk" + (kept ? " (kept as \(file))" : "") + ". The list is not tried again this run; the bar is still watched."))
    } else {
        driver.perks.listed = listed
        driver.perks.listDue = false
        let news = read.new.map { $0.match.name + ($0.count > 1 ? " ×\($0.count)" : "") }
        print(timePrefix(stamp()) + paint("✦ perks: \(read.taken) taken" + (news.isEmpty ? "" : "; new: " + news.joined(separator: "; ")), .bold, .cyan)
              + paint(kept ? "  (\(file))" : "", .dim))
    }
    if closedBy == nil {
        driver.perks.listGivenUp = true
        sawScreen(now.screen, image: now.image)
        print(timePrefix(stamp()) + warning("perks: the list would not close. It is left as it is and not opened again this run."))
    }
    return listed.isEmpty ? nil : read
}

/// --perk-list, during the battle: the bar has moved, so the modal is closed for a moment, the
/// bar tapped, the list read and closed, and the modal opened again on STATS. The game is not
/// paused for it (as it is not for a look for gems): it is a few seconds of one wave.
func readPerksDuringRun() {
    closeModal()
    var over = false
    defer {
        if !stopRequested, !over, !driver.perks.listGivenUp || driver.screenSeen == .battle(modal: .none, popUp: nil) { _ = showStats() }
        nothingKnownSince = nil
    }
    guard !stopRequested, let seen = look() else { driver.perks.listDue = false; return }
    let screen = seen.screen
    sawScreen(screen, image: seen.image)
    guard screen == .battle(modal: .none, popUp: nil) else {
        // Not the bare battle screen: nothing is clicked, and the next move of the bar asks again.
        over = screen == .battleEnded || screen == .mainMenu
        driver.perks.listDue = false
        return
    }
    let bare: (Look) -> Bool = { $0.screen == .battle(modal: .none, popUp: nil) && $0.tile != nil && perksListed(in: $0.words, catalog: perkCatalog()).isEmpty }
    readPerkList(from: seen, opener: pointIn(seen.window, fx: Double(perkBarStrip.midX), fy: Double(1 - 0.935)), where: "battle", back: bare)
    if let after = look() { sawScreen(after.screen, image: after.image) }
}

/// --perk-list, on the GAME STATS box a battle ends on: its PERKS button opens the same list,
/// with everything the battle took.
func readPerksAtEnd(_ seen: Look, verbose: Bool = false) {
    guard let button = seen.word(#"^PERKS$"#) else { return }
    readPerkList(from: seen, opener: seen.point(button), where: "GAME STATS", verbose: verbose, back: { isGameStats($0.words) && retryButton(in: $0.words) != nil })
}

// MARK: - By hand

/// --perks-read <picture>: the perk bar and the perks a kept picture shows, as the driver reads them.
func readPerkPicture(_ path: String) {
    var isFolder: ObjCBool = false
    if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
        /// A picture's time, which its name ends in ("peek-2026-12-02T21-28-53-651.png").
        func taken(_ name: String) -> String { firstMatch(#"\d{4}-\d{2}-\d{2}T[\d-]+"#, in: name)?[0] ?? name }
        // A run's folder: the bar of each whole-window picture it kept, in order, and the
        // perks the watch makes of them. (A kept reading is cut to the modal and has no bar.)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
            .filter { $0.hasSuffix(".png") && ["peek-", "unknown-", "battle-ended", "ended-under-modal", "perks-"].contains(where: $0.hasPrefix) }
            .sorted { taken($0) < taken($1) }
        var watch = PerkBarWatch(), read = 0
        for name in names {
            guard let image = loadImage("\(path)/\(name)") else { continue }
            guard let bar = perkBar(in: image) else { print("\(name)  bar not read"); continue }
            read += 1
            // (A folder's pictures are minutes apart: each is given twice, as two looks would.)
            let change = watch.saw(bar, wave: bar.wave) ?? watch.saw(bar, wave: bar.wave)
            print("\(name)  \(bar.wave) / \(bar.next)" + (change.map { "   ✦ " + $0.text } ?? ""))
        }
        print("\(read) of \(names.count) pictures gave the bar.")
        return
    }
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    let began = Date()
    let strip = perkBar(in: image)
    let stripSeconds = Date().timeIntervalSince(began)
    let words = recognise(image)
    let whole = perkBar(in: words)
    func text(_ bar: PerkBar?) -> String { bar.map { "wave \($0.wave), the next perk at \($0.next)" } ?? "not read" }
    print("bar (its strip alone, \(String(format: "%.0f", stripSeconds * 1000)) ms): \(text(strip))")
    print("bar (the whole picture): \(text(whole))")
    let again = Date()
    _ = perkBar(in: image)
    print("a second read of the strip: \(String(format: "%.0f", Date().timeIntervalSince(again) * 1000)) ms")
    if environment["TOWER_PERKS_DUMP"] != nil {
        for word in words.sorted(by: { $0.box.midY > $1.box.midY }) { print(String(format: "  %.3f across, %.3f up   ", word.box.midX, word.box.midY) + word.text) }
    }
    let catalog = (try? loadPerkCatalog()) ?? PerkCatalog(perks: [])
    if catalog.perks.isEmpty { print(warning("no perk catalog (perks.json): run ./capture once, or pnpm perks")) }
    let listed = perksListed(in: words, catalog: catalog)
    print(listed.isEmpty ? "perks named: none" : "perks named:")
    for perk in listed {
        print("  [\(perk.match.perk?.index ?? -1)] \(perk.match.name)" + (perk.count > 1 ? "  ×\(perk.count)" : "") + (perk.match.raw != perk.match.name ? paint("   read as: \(perk.match.raw)", .dim) : ""))
    }
}

/// --perks-probe: opens the game's list of perks once, by the bar on the battle screen or the
/// PERKS button of the GAME STATS box, prints every word it shows and what was read as a perk,
/// keeps its picture, and closes it. It taps the bar or the button, and what closes the list;
/// never a perk.
func probePerks() {
    guard AXIsProcessTrusted() else { fail("--perks-probe clicks in the game, which needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    outDir = options.outDir ?? "\(packageFolder?.path ?? ".")/out/perks-probe-\(stamp())"
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    guard var seen = look() else { fail(noWindowText()) }
    if seen.modalOpen {
        say("the modal is open: closing it.")
        closeModal()
        guard let again = look() else { fail(noWindowText()) }
        seen = again
    }
    say("the screen is: \(seen.screen.name)")
    say("the bar: " + (perkBar(in: seen.words).map { "wave \($0.wave), the next perk at \($0.next)" } ?? "not read"))
    if isGameStats(seen.words) {
        guard seen.word(#"^PERKS$"#) != nil else { fail("the GAME STATS box shows no PERKS button.") }
        say("tapping the PERKS button of the GAME STATS box.")
        readPerksAtEnd(seen, verbose: true)
    } else if seen.screen == .battle(modal: .none, popUp: nil) {
        say("tapping the bar at the top of the battle screen.")
        let bare: (Look) -> Bool = { $0.screen == .battle(modal: .none, popUp: nil) && $0.tile != nil && perksListed(in: $0.words, catalog: perkCatalog()).isEmpty }
        readPerkList(from: seen, opener: pointIn(seen.window, fx: Double(perkBarStrip.midX), fy: Double(1 - 0.935)), where: "battle", verbose: true, back: bare)
    } else {
        fail("--perks-probe needs the battle screen or the GAME STATS box; the game shows: \(seen.screen.name)")
    }
    say("pictures and events are in \(outDir)")
}
