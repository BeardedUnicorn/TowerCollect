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
// it opens a "Perks" panel) and behind the PERKS button of the GAME STATS box. Reading it is
// asked for (--perk-list): it pauses the game for a few seconds after each perk. What it reads
// is `perks`. The panel off the bar was seen by --perks-probe on 2026-12-03; the one off the
// GAME STATS button has not been yet.

// MARK: The catalog

/// A perk of the game's, as TheTowerSDK's catalog has it (perks.json, written by perks.ts).
struct Perk: Sendable, Equatable {
    var index: Int
    var pool: String
    var name: String
    var maxLevel: Int
}

/// What a perk's text comes down to for comparing: its letters, the sign each of its numbers
/// carries, and whether it opens with a number.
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
    /// Whether a number comes before the letters ("x1.15 Damage", not "Damage x3"). One letter
    /// before it does not count: a row's icon is sometimes read as one ("c x1.82 coins, but tower
    /// max health" for the coin's). A row whose top lines were cut off has lost its opening: the wrapped end of "Ranged Enemies Attack Distance
    /// Reduced, but Ranged Enemies Damage x3", read alone as "damage x3", has the letters and the
    /// sign of "x1.15 Damage" (2026-12-06, wave 1818: the Ranged perk was not named, and Damage
    /// was recorded as taken again).
    var opensWithNumber = false

    init(_ text: String) {
        // The recogniser gives Cyrillic for some of the game's letters ("Мах", "х37.60").
        let latin: [Character: Character] = ["х": "x", "×": "x", "а": "a", "е": "e", "о": "o", "с": "c", "р": "p", "м": "m", "т": "t", "н": "h", "к": "k", "в": "b", "–": "-", "—": "-", "−": "-"]
        var characters = Array(text.lowercased().map { latin[$0] ?? $0 })
        // A 1 the recogniser read as a letter, after a sign and not part of a word, is the digit:
        // "Orbs +I" was the list's top row on 2026-12-04, matched nothing, and the perk was
        // booked 83 waves late, at the next read.
        for at in characters.indices where "il|!".contains(characters[at]) {
            var before = at - 1
            while before >= 0, characters[before] == " " { before -= 1 }
            guard before >= 0, "+-".contains(characters[before]) else { continue }
            if at + 1 == characters.count || !characters[at + 1].isLetter { characters[at] = "1" }
        }
        var letters = "", signs: [String] = [], opens = false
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
                // Nothing before the first number but its sign (and an icon read as a letter): the
                // text opens with it.
                if signs.isEmpty, letters.count <= 1 { opens = true }
                signs.append(sign)
                at = end
            } else {
                if ("a"..."z").contains(character) { letters.append(character) }
                at += 1
            }
        }
        self.letters = letters
        self.signs = signs
        opensWithNumber = opens
    }

    /// Whether another text's numbers could be this one's: as many, and no sign that differs.
    /// A sign the recogniser dropped is let pass; one it read as another is not.
    func signsFit(_ read: PerkText) -> Bool {
        guard signs.isEmpty == read.signs.isEmpty else { return false }
        return zip(signs, read.signs).allSatisfy { $0.isEmpty || $1.isEmpty || $0 == $1 }
    }
}

/// A line the game's list writes for a perk once it is taken that is not the perk's name: perk
/// 11, "Unlock a Random Ultimate Weapon", is listed as the weapon it gave, "Chrono Field
/// unlocked" (the run of 2026-12-04, where the list showed eleven rows and ten were read).
/// TheTowerSDK has one per weapon (listPerkUnlockTexts); perks.ts writes them into perks.json.
struct PerkUnlock: Sendable, Equatable {
    var text: String
    var perkIndex: Int
    /// The weapon's index in the SDK's ULTIMATE_WEAPON_IMPORT_CATALOG.
    var ultimateWeaponIndex: Int
}

/// What a line of text was matched to.
struct PerkMatch: Sendable, Equatable {
    /// The catalog's perk, or nil when the text is none of them.
    var perk: Perk?
    /// The text as it was read: it has the value the game showed.
    var raw: String
    /// Letters that had to change for the match.
    var distance: Int
    /// The catalog's line the text was, when it was a weapon unlocked rather than a perk's name.
    var unlock: PerkUnlock? = nil

    var name: String { perk?.name ?? raw }
    /// As it goes into an event: the catalog's name and index, and the text read when it says
    /// anything the name does not.
    var object: [String: Any] {
        var object: [String: Any] = ["perk": name]
        if let perk = perk {
            object["index"] = perk.index
            object["pool"] = perk.pool
            if raw != perk.name { object["raw"] = raw }
            if let unlock = unlock {
                object["unlock"] = unlock.text
                object["ultimateWeapon"] = unlock.ultimateWeaponIndex
            }
        } else {
            object["unmatched"] = true
        }
        return object
    }
}

struct PerkCatalog: Sendable {
    var perks: [Perk]
    var unlocks: [PerkUnlock]
    var source: String

    /// A text a read is compared with: a perk's name, or a line the list writes for it once taken.
    private struct Candidate: Sendable {
        var text: PerkText
        var perk: Perk
        var unlock: PerkUnlock?
    }
    private var candidates: [Candidate]

    init(perks: [Perk], unlocks: [PerkUnlock] = [], source: String = "") {
        self.perks = perks
        self.unlocks = unlocks
        self.source = source
        // An unlock line is only a perk when the catalog has the perk it is written for.
        candidates = perks.map { Candidate(text: PerkText($0.name), perk: $0, unlock: nil) }
            + unlocks.compactMap { unlock in
                perks.first { $0.index == unlock.perkIndex }.map { Candidate(text: PerkText(unlock.text), perk: $0, unlock: unlock) }
            }
    }

    /// Letters a misread may have wrong (a swapped pair counts as two): none in a short name (where one letter is another
    /// word), one in a middling one, a sixth of a long one.
    static func allowance(_ letters: Int) -> Int { letters < 6 ? 0 : (letters < 12 ? 1 : min(6, letters / 6)) }

    /// The perk the game numbers so.
    func perk(index: Int) -> Perk? { perks.first { $0.index == index } }

    /// The perk a text names: the nearest perk name or unlock line by letters, when it is near
    /// enough, its numbers carry the same signs, it opens as the name does (with a number or with
    /// letters), and nothing else is as near. Otherwise the text, unmatched.
    func match(_ text: String) -> PerkMatch {
        let raw = text.trimmingCharacters(in: .whitespaces)
        let read = PerkText(raw)
        var best: (candidate: Candidate, distance: Int)? = nil, tied = false
        for candidate in candidates where candidate.text.signsFit(read) && candidate.text.opensWithNumber == read.opensWithNumber {
            let distance = editDistance(read.letters, candidate.text.letters)
            guard distance <= Self.allowance(candidate.text.letters.count) else { continue }
            if let now = best, distance >= now.distance { tied = tied || distance == now.distance; continue }
            best = (candidate, distance)
            tied = false
        }
        guard let found = best, !tied else { return PerkMatch(perk: nil, raw: raw, distance: 0) }
        return PerkMatch(perk: found.candidate.perk, raw: raw, distance: found.distance, unlock: found.candidate.unlock)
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
        throw PerkError("the list of the game's perks is not in the form the capture knows")
    }
    let perks = try rows.map { row -> Perk in
        guard let index = row["index"] as? Int, let pool = row["pool"] as? String, let name = row["name"] as? String, let maxLevel = row["maxLevel"] as? Int else {
            throw PerkError("the perk catalog has a row it cannot read: \(row["name"] ?? "?")")
        }
        return Perk(index: index, pool: pool, name: name, maxLevel: maxLevel)
    }
    // A catalog written before TheTowerSDK 3.9.0 has no unlock lines; ./capture writes it again.
    let unlocks = try (root["unlocks"] as? [[String: Any]] ?? []).map { row -> PerkUnlock in
        guard let text = row["text"] as? String, let perkIndex = row["perkIndex"] as? Int, let weapon = row["ultimateWeaponIndex"] as? Int else {
            throw PerkError("the perk catalog has an unlock line it cannot read: \(row["text"] ?? "?")")
        }
        return PerkUnlock(text: text, perkIndex: perkIndex, ultimateWeaponIndex: weapon)
    }
    return PerkCatalog(perks: perks, unlocks: unlocks, source: root["source"] as? String ?? "")
}

func loadPerkCatalog(_ path: String = perkCatalogPath) throws -> PerkCatalog {
    guard let data = FileManager.default.contents(atPath: path) else {
        throw PerkError("the list of the game's perks is missing on the Mac (it is written from TheTowerSDK when a capture is started)")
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

/// The words of the bar's line in a screenshot: one read of it.
func perkBarWords(in image: CGImage) -> [Word] {
    // (A region's words are placed within the region: they are put back in the window.)
    let region = perkBarLine
    return recognise(image, region: region).map { word in
        Word(text: word.text, box: CGRect(x: region.minX + word.box.minX * region.width, y: region.minY + word.box.minY * region.height,
                                          width: word.box.width * region.width, height: word.box.height * region.height))
    }
}

/// The bar in a screenshot: one read of its line.
func perkBar(in image: CGImage) -> PerkBar? { perkBar(in: perkBarWords(in: image)) }

/// Whether the bar says "New Perk": with Auto Pick Perks off a perk that is earned waits there
/// for the player, and the bar shows those words in place of its two numbers until one is picked.
func perkWaiting(in words: [Word]) -> Bool {
    words.contains { perkBarStrip.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) && firstMatch(#"^New\s*Perk!?$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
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
        if let corrects = corrects { return "The next perk comes at wave \(next), not \(corrects) as the bar was read before" }
        return "Perk \(fromStart ? "\(taken)" : "(\(taken) seen)") taken" + (before.map { ", due at wave \($0)" } ?? "") + ": seen at wave \(wave), the next comes at \(next)"
    }
}

/// Follows the bar through a battle and says when a perk was taken.
///
/// A read is believed when its first number is the wave the driver is on or a few past it
/// (the bar runs ahead of the modal's title), and a new second number only once two reads have given it:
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
        // The bar runs ahead of the modal's title: the title shows a wave once it has begun,
        // the bar counts it sooner, and a wave the Wave Skip card skips is one more (title
        // 2988 under a bar of 2990 / 3059, on the run of 2026-12-03 20:44, where a guard of
        // one wave either way let no read through). A misread first number is far from both.
        guard bar.wave >= wave - 1, bar.wave <= wave + 5 else { return nil }
        // A lower wave is a new battle (the driver says so too: `PerkWatch.newBattle`). One a
        // few waves lower is a digit misread (a 6 taken for a 5), which the guard above lets
        // by: it is passed over, and the battle's count kept. It once started the count again.
        if let last = lastWave, bar.wave < last {
            guard bar.wave < last - 5 else { return nil }
            newBattle()
        }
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

/// The game's export against the bar: the export lists every perk taken, with its wave, and
/// the bar counts one each time its second number moves. One move can be many perks: on the
/// run of 2026-12-04 the game took twelve at wave 1350, when a third Perk Wave Requirement
/// brought the waves a perk needs below what had already gone by, and the bar counted one.
struct PerkReconcile: Sendable, Equatable {
    /// The bar's count, and the export's.
    var barTaken: Int
    var exportTaken: Int
    /// The waves at which the export lists more than one perk, each with its perks in order.
    var crowded: [(wave: Int, perks: [Int])]

    static func == (a: PerkReconcile, b: PerkReconcile) -> Bool {
        a.barTaken == b.barTaken && a.exportTaken == b.exportTaken
            && a.crowded.map(\.wave) == b.crowded.map(\.wave) && a.crowded.map(\.perks) == b.crowded.map(\.perks)
    }

    func fields(_ catalog: PerkCatalog) -> [String: Any] {
        ["taken": barTaken, "export": exportTaken,
         "crowded": crowded.map { ["wave": $0.wave, "perks": $0.perks, "names": $0.perks.map { catalog.perk(index: $0)?.name ?? "perk \($0)" }] as [String: Any] }]
    }

    func text(_ catalog: PerkCatalog) -> String {
        let waves = crowded.map { group -> String in
            // Each perk once, in the order first taken, with how many times.
            var order: [Int] = [], times: [Int: Int] = [:]
            for perk in group.perks {
                if times[perk] == nil { order.append(perk) }
                times[perk, default: 0] += 1
            }
            let names = order.map { (catalog.perk(index: $0)?.name ?? "perk \($0)") + (times[$0]! > 1 ? " ×\(times[$0]!)" : "") }
            return "\(group.perks.count) at wave \(group.wave) (" + names.joined(separator: ", ") + ")"
        }
        return "The game's export lists \(exportTaken) perks taken; the bar counted \(barTaken)" + (waves.isEmpty ? "" : ". " + waves.joined(separator: "; "))
    }
}

/// What the export's picks say the bar missed, or nil when they say nothing new: the battle was
/// not watched from its start (the bar's count is then not all of them), or the export lists no
/// more than the bar has counted (it may be older than the bar's last read). `next` is the wave the bar
/// says the next perk comes at: one taken there or after is the bar's still to count, once its new number
/// has been read twice. (Counted here as well, it was counted twice, and every count after it was one high.)
func reconcilePerks(barTaken: Int, fromStart: Bool, picks: [PerkPick], next: Int? = nil) -> PerkReconcile? {
    let picks = picks.filter { pick in next.map { (pick.wave ?? 0) < $0 } ?? true }
    guard fromStart, picks.count > barTaken else { return nil }
    var crowded: [(wave: Int, perks: [Int])] = []
    for pick in picks {
        guard let wave = pick.wave else { continue }
        if let last = crowded.last, last.wave == wave { crowded[crowded.count - 1].perks.append(pick.perk) } else { crowded.append((wave, [pick.perk])) }
    }
    return PerkReconcile(barTaken: barTaken, exportTaken: picks.count, crowded: crowded.filter { $0.perks.count > 1 })
}

/// An export of the battle under way has been read: when it lists perks the bar did not count,
/// that is said and recorded (`perksReconciled`), and the bar's count becomes the export's.
func reconcilePerks(with export: GameExport) {
    guard let found = reconcilePerks(barTaken: driver.perks.bar.taken, fromStart: driver.perks.bar.fromStart, picks: export.perksPicked, next: driver.perks.bar.next) else { return }
    let catalog = perkCatalog()
    driver.perks.bar.taken = found.exportTaken
    recordEvent("perksReconciled", found.fields(catalog))
    print(timePrefix(stamp()) + paint("✦ " + found.text(catalog) + ".", .bold, .cyan))
}

// MARK: The list
//
// The list as the probe of 2026-12-03 showed it (perks-2026-12-03T19-50-22-746.png): a panel
// over the battle, "Perks" at its top with an X to the right, an Auto Pick Perks box, and under
// "Selected Perks" one row for each perk the battle has, seven and a half rows at a time: it
// scrolls. A perk taken more than once is still one row, with the value it has come to
// ("x2.18 max health", "Orbs +2"), so there is no count to read: a perk taken again shows as
// its value changing. The rows stand newest first: a perk taken, or taken again, goes to the
// top (seen on two reads of one battle, 2026-12-03). The panel opens where it was last left.

/// One perk of the game's list, as read.
struct PerkListed: Sendable, Equatable {
    var match: PerkMatch
    /// The numbers the row shows, as written: what the perk has come to.
    var values: [String] { allMatches(#"\d+(?:\.\d+)?"#, in: match.raw) }
    var object: [String: Any] { match.object }
}

/// Every match of a pattern in a text.
func allMatches(_ pattern: String, in text: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
}

/// The perks named among a screen's words, in the order they stand, each once.
///
/// A long perk is written over two or three lines, and each line is a word of its own to the
/// recogniser: lines that stand one under another are also tried joined, the longest join first.
func perksListed(in given: [Word], catalog: PerkCatalog, ignoring known: Set<String> = []) -> [PerkListed] {
    perksPlaced(in: given, catalog: catalog, ignoring: known).map(\.perk)
}

/// The same, each perk with where its row stands: the middle of its lines, as a fraction of the
/// window's height from the top. What frames of a filmed list are matched by (`FilmCover`).
func perksPlaced(in given: [Word], catalog: PerkCatalog, ignoring known: Set<String> = []) -> [(perk: PerkListed, y: Double)] {
    // Only what stands under the "Selected Perks" heading, when the panel shows it. With a perk
    // to choose, the perks on offer stand above it ("Choose a New Perk"): they are not taken.
    let heading = given.first { firstMatch(#"^Selected\s*Perks$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
    let words = heading.map { heading in given.filter { $0.box.midY < heading.box.minY } } ?? given
    // (A line may be numbers alone: the "-70.0%" a trade-off ends on. It names nothing itself.)
    let lines = words.filter { PerkText($0.text).letters.count >= 3 || !PerkText($0.text).signs.isEmpty }.sorted { ($0.box.midY, -$0.box.minX) > ($1.box.midY, -$1.box.minX) }
    let height = lineHeight(of: lines)
    // By the lines' middles, not their boxes' edges: the recogniser sometimes takes a row's icon and
    // its second line for one word, in a box four lines tall that reaches up past the first line
    // ("speed +50%" of the Boss health perk, 2026-12-15). By its edges it followed nothing, and the
    // first line alone is no perk's name.
    func follows(_ lower: Word, _ upper: Word) -> Bool {
        let apart = upper.box.midY - lower.box.midY
        return apart > height * 0.4 && apart < height * 2.2 && lower.box.minX < upper.box.maxX && upper.box.minX < lower.box.maxX
    }
    var found: [(perk: PerkListed, y: Double)] = []
    var used = Set<Int>()
    for start in lines.indices where !used.contains(start) && PerkText(lines[start].text).letters.count >= 3 {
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
            let y = 1 - part.map { Double(lines[$0].box.midY) }.reduce(0, +) / Double(part.count)
            if !found.contains(where: { $0.perk.match.perk == match.perk }) { found.append((PerkListed(match: match), y)) }
            break
        }
    }
    return found
}

/// A read of the list, beside the one before it.
struct PerkListRead: Sendable {
    var listed: [PerkListed]
    /// What this read has that the last did not: a perk not there before, or one whose value
    /// has changed (it was taken again), with the text it had before.
    var new: [(perk: PerkListed, was: String?)]

    init(_ listed: [PerkListed], after before: [PerkListed]) {
        self.listed = listed
        new = listed.compactMap { now in
            guard let had = before.first(where: { $0.match.name == now.match.name }) else { return (now, nil) }
            return had.values == now.values ? nil : (now, had.match.raw)
        }
    }
}

/// The perks known of the battle that a read of its list lacks, by name. A battle never loses a
/// perk, so each of them is there and went unread. (They were told by how many were listed, and a
/// perk gained since the last read hid one that was missed: on the run of 2026-12-15 12:27 fifteen
/// reads of twenty had no Boss health perk, the list's last row, and two of those were filmed
/// again.)
func perksMissing(from listed: [PerkListed], known: [PerkListed]) -> [PerkListed] {
    known.filter { had in !listed.contains { $0.match.name == had.match.name } }
}

/// Whether the panel's Auto Pick Perks box is ticked: the box stands left of those words, and
/// its tick is green. Nil when the words are not on the screen (the panel is not).
///
/// With the box ticked the game takes each perk itself as it is earned; with it clear the perk
/// waits for the player to choose. So the box, as it stands when the list is read after a perk,
/// says who took that perk.
func autoPickPerks(in words: [Word], image: CGImage) -> Bool? {
    guard let label = words.first(where: { firstMatch(#"^Auto\s*Pick\s*Perks$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }),
          let pixels = Pixels(image) else { return nil }
    let width = Double(pixels.width), height = Double(pixels.height)
    let columns = max(0, Int((Double(label.box.minX) - 0.135) * width))..<max(1, Int((Double(label.box.minX) - 0.045) * width))
    let middle = (1 - Double(label.box.midY)) * height
    let rows = max(0, Int(middle - 0.02 * height))..<min(pixels.height, Int(middle + 0.02 * height))
    guard !columns.isEmpty, !rows.isEmpty else { return nil }
    var green = 0
    for y in rows {
        for x in columns {
            let at = (y * pixels.width + x) * 4
            let r = Int(pixels.data[at]), g = Int(pixels.data[at + 1]), b = Int(pixels.data[at + 2])
            if g > 150, g > r + 40, g > b + 40 { green += 1 }
        }
    }
    return green * 100 >= columns.count * rows.count * 3
}

/// The fields of a `perks` event. `pages` is how many screens of the list were read, and `carried`
/// the perks among `read`'s that this read did not see, kept from the reads before it.
func perksFields(_ read: PerkListRead, wave: Int?, where place: String, files: [String], pages: Int = 1, closedBy: String?, autoPick: Bool? = nil, pickedByPlayer: Bool = false,
                 carried: [PerkListed] = []) -> [String: Any] {
    let new = read.new.map { entry -> [String: Any] in
        var object = entry.perk.object
        if let was = entry.was { object["was"] = was }
        // A perk the tool has just watched the player pick is the player's, whatever the box
        // says by the time the list is read (on 2026-12-04 it was ticked in between).
        if pickedByPlayer { object["by"] = "player" } else if let autoPick = autoPick { object["by"] = autoPick ? "auto" : "player" }
        return object
    }
    var fields: [String: Any] = ["active": read.listed.map { $0.object }, "new": new, "distinct": read.listed.count, "where": place, "pages": pages]
    if !carried.isEmpty { fields["carried"] = carried.map { $0.match.name } }
    if let autoPick = autoPick { fields["autoPick"] = autoPick }
    if let wave = wave { fields["wave"] = wave }
    if let file = files.first { fields["file"] = file }
    if files.count > 1 { fields["files"] = files }
    if let closedBy = closedBy { fields["closedBy"] = closedBy } else { fields["closed"] = false }
    return fields
}

// MARK: - In the run

/// What the driver knows of the battle's perks.
struct PerkWatch: Sendable {
    var bar = PerkBarWatch()
    /// The list as last read, and whether the bar has moved since.
    var listed: [PerkListed] = []
    /// Of those, the names the last read did not see and kept from before. The list is not filmed
    /// again for one of these: a name misread once would cost a second film at every read.
    var carried: Set<String> = []
    var listDue = false
    /// Set when the list would not close: it is not opened again in this battle.
    var listGivenUp = false
    /// The taps running that opened no list, and when the next may be made (`listMissed`).
    private(set) var listMisses = 0
    private(set) var listNotBefore: Date? = nil
    static let listTries = 3
    /// The catalog, or nil when perks.json is missing: perks are then recorded as read.
    var catalog: PerkCatalog? = nil
    var catalogAsked = false
    /// The bar says "New Perk": a perk waits for the player to pick it.
    var choiceDue = false
    /// Whether that has been said for the perk now waiting.
    var choiceSaid = false
    /// After a choice nobody made: it is not offered again before this.
    var choiceNotBefore: Date? = nil
    /// Set when the choice would not close: it is not opened again this run.
    var choiceGivenUp = false
    /// Which end of the list the last film left it at (the panel opens where it was left): the
    /// next is filmed from there. Nil when not known.
    var leftAtEnd: Bool? = nil
    /// The times this battle's speed has been raised for its perk, or tried to be (`SpeedPerk`).
    var speedTries = 0

    /// Whether the list, as last read, has the perk the game numbers so.
    func has(_ index: Int) -> Bool { listed.contains { $0.match.perk?.index == index } }

    /// The tap opened no list. It is made again ten seconds on, three times in all; then the list
    /// waits for the next thing that asks for it (a perk taken, the Boss's health), which has one try.
    /// Gives back whether it is to be made again. (Until 2027-01-01 one such tap ended the reading of
    /// perks for the run: at wave 2112 of the run of 2026-12-31 11:50 the game took no notice of
    /// one, and no perk of that battle from there on, nor of the next, was listed. With the Boss health
    /// perk of each not known, 2,985 waves were written incomplete.)
    mutating func listMissed(at now: Date) -> Bool {
        listMisses += 1
        listDue = listMisses < Self.listTries
        listNotBefore = listDue ? now.addingTimeInterval(10) : nil
        return listDue
    }
    /// The list opened: whatever asked for it has been answered.
    mutating func listOpened() { (listDue, listMisses, listNotBefore) = (false, 0, nil) }

    mutating func newBattle() {
        bar.newBattle()
        listOpened()
        listGivenUp = false
        listed = []
        carried = []
        bossPerkKept.withLock { $0.newBattle() }
        choiceDue = false
        choiceSaid = false
        choiceNotBefore = nil
        leftAtEnd = nil
        speedTries = 0
    }
}

/// The catalog, loaded once. Without it (no perks.json) the names are kept as they were read.
func perkCatalog() -> PerkCatalog {
    if !driver.perks.catalogAsked {
        driver.perks.catalogAsked = true
        do { driver.perks.catalog = try loadPerkCatalog() } catch {
            print(timePrefix(stamp()) + warning("Perks: \(error). Perks are recorded as they are read, without the catalog's names."))
        }
    }
    return driver.perks.catalog ?? PerkCatalog(perks: [])
}

/// The Wave Info lane's word that the Boss's health no longer fits the Boss health perk as the
/// list last gave it (`BossMisfits`): the list is made due, to be read as it is after a perk. It
/// is the same film of the list, and nothing else is tapped for it. Since 2026-12-25.
func answerPerkListRequest() {
    guard pipeline.wantsPerkList(in: driver.battles), options.perkList, !driver.perks.listGivenUp, !driver.perks.listDue else { return }
    driver.perks.listDue = true
    print(timePrefix(stamp()) + paint("✦ The Boss's health on WAVE INFO no longer fits the Boss health perk as it was listed: the list of perks is read again.", .bold, .cyan))
}

/// A new wave's STATS screenshot (or the one after, when a new number waits to be seen twice):
/// reads the bar behind the modal, and records the perk when its second number has moved.
func watchPerkBar(in image: CGImage) {
    guard let wave = driver.waveNow, recogniser.failure == nil else { return }
    let words = perkBarWords(in: image)
    // A tournament has no perks: the bar is its heat (Tournament.swift).
    if driver.tournament.isTournament { watchHeatBar(words, wave: wave); return }
    answerPerkListRequest()
    if perkWaiting(in: words) {
        // With Auto Pick Perks off: the perk waits for the player (see `offerPerkChoice`).
        driver.perks.choiceDue = true
        if !driver.perks.choiceSaid {
            driver.perks.choiceSaid = true
            recordEvent("perkWaiting", ["wave": wave])
            print(timePrefix(stamp()) + paint("✦ The perk bar says New Perk at wave \(wave): a perk waits to be picked.", .bold, .cyan))
        }
        return
    }
    guard let bar = perkBar(in: words) else { return }
    driver.perks.choiceDue = false
    driver.perks.choiceSaid = false
    let followed = driver.perks.bar.next != nil
    guard let change = driver.perks.bar.saw(bar, wave: wave) else {
        // The bar's first settled read of a battle met part way: the perks it took before are
        // not seen being taken, so where it stands is recorded, and the list read at once.
        if !followed, let next = driver.perks.bar.next, !driver.perks.bar.fromStart {
            recordEvent("perkBar", ["wave": bar.wave, "next": next, "taken": 0, "fromStart": false, "start": true])
            print(timePrefix(stamp()) + paint("✦ The battle was met at wave \(bar.wave), part way: the next perk comes at \(next)."
                + (options.perkList ? " The perks it has are read from the list now." : " (Which perks it has is not read: the perk list is off.)"), .bold, .cyan))
            driver.perks.listDue = true
        }
        return
    }
    // The strip is kept: a kept STATS screenshot is cut to the modal, and the bar is above it.
    let file = "perk-bar-\(captureStamp().name).png"
    var fields = change.fields
    if let strip = cropped(image, to: CGRect(x: 0, y: 0.9, width: 1, height: 0.1)), keepPicture(strip, to: "\(outDir)/\(file)") { fields["file"] = file }
    recordEvent("perkBar", fields)
    print(timePrefix(stamp()) + paint("✦ " + change.text + ".", .bold, .cyan))
    if change.corrects == nil { driver.perks.listDue = true }
}

/// Whether the list should be read now (--perk-list): the bar has moved since it last was.
/// (Not with a perk waiting: a tap on the bar then opens the choice, not the list.)
func perkListDue(now: Date = Date()) -> Bool {
    options.perkList && driver.perks.listDue && !driver.perks.listGivenUp && !driver.perks.choiceDue && !driver.tournament.isTournament
        && (driver.perks.listNotBefore.map { now >= $0 } ?? true)
}

/// Whether the choice should be opened for the player now: the bar says "New Perk".
func perkChoiceDue(now: Date = Date()) -> Bool {
    driver.perks.choiceDue && !driver.perks.choiceGivenUp && !driver.tournament.isTournament && (driver.perks.choiceNotBefore.map { now >= $0 } ?? true)
}

/// How long a choice is left open for the player before the run carries on without one.
let perkChoiceWait = 300.0

/// What can close the list, in the order tried. Never a perk, and never the Auto Pick Perks
/// box: the panel's X, where the panel says it is; a word that says so; the X placed from the
/// "Perks" title (0.295 of the window to its right, on its line: the probe of 2026-12-03).
private func closeAttempts(_ seen: Look) -> [(name: String, point: CGPoint)] {
    var attempts: [(String, CGPoint)] = []
    if let close = seen.popUpClose { attempts.append(("the panel's X", close)) }
    if let word = seen.word(#"^(CLOSE|BACK|DONE|OK)$"#) { attempts.append((word.text.trimmingCharacters(in: .whitespaces).uppercased(), seen.point(word))) }
    if let title = seen.word(#"^PERKS$"#, where: { $0.box.midY > 0.8 && abs($0.box.midX - 0.5) < 0.1 }) {
        attempts.append(("the X by the title", seen.point(title, right: 0.295)))
    }
    // With perks on offer nothing is clicked but the X on the title's own line, in the top
    // fifth of the window: everything under it may be a perk.
    if seen.perkChoiceOpen {
        let top = seen.window.bounds.minY + seen.window.bounds.height * 0.2
        attempts.removeAll { $0.1.y > top }
    }
    return attempts
}

/// How far the list is dragged for its next screen, and from where: from low in the panel to
/// under its heading, which is a little over half of the rows it shows.
private let perkListDrag = (across: 0.5, from: 0.80, to: 0.40)

/// How the perk list is filmed: TOWER_PERK_FILM=pages reads it screen by screen as before, and
/// TOWER_PERK_FILM=speed,spacing sets the film. Its rows are 0.09 of the window apart, from 0.30
/// to 0.92 down, seven and a half at a time; a press starts low in the list and goes no higher
/// than its top.
let perkRecording = SweepRecording(environment["TOWER_PERK_FILM"], speed: 2.0, spacing: 0.5)
/// The film of the perk list. Its region reaches up to just under the "Selected Perks" heading (0.767 up), not only to the
/// top row's middle: a row of three lines at the top of the list has its first line higher, at
/// 0.72 up, and was read without it (2026-12-06, wave 1818: "reduced, but ranged enemies" and
/// "damage x3", and the Ranged trade-off perk was not named). Across, it is the rows' text alone,
/// from 0.312 to 0.811, without the icons, which end at 0.295: with them in it the recogniser took
/// an icon and the second line beside it for one word, or gave no second line at all, and eight reads
/// of the run of 2026-12-15 12:27 missed the Boss health perk with its row in view. (On 318 kept
/// pictures, 2,055 lines, 27 came out otherwise than from the whole window with the icons in, and 6
/// without them, 4 of which were the whole window's own misreads.)
let perkFilmKind = FilmKind(name: "the perk list", region: CGRect(x: 0.30, y: 0.07, width: 0.53, height: 0.68), across: 0.5, from: 0.88,
                            longest: 0.55, speed: perkRecording.speed, spacing: perkRecording.spacing, minShared: 2)
/// A perk row's height, as a fraction of the window's.
private let perkRowPitch = 0.09

/// The perk list read by film (ListFilm.swift): from the end it was left at, to the other, with
/// a frame kept every half view, each read for its perks and where they stand. The panel opens
/// where it was last left, so the list is flung to its top first only when that is not known.
/// Nil when no film could be made, or its frames do not cover the list: the list is then read
/// screen by screen. `known` is the perks of the list's last read: a film that lacks one of them
/// missed it, or did not start at an end (the list was moved by hand), and the list is filmed
/// again from its top, unless it is one the last read had missed as well (`carried`).
private func filmPerkList(from seen: Look, catalog: PerkCatalog, ignoring already: Set<String>, known: [PerkListed], carried: Set<String>)
    -> (listed: [PerkListed], frames: Int, kept: [CGImage])? {
    guard perkRecording.on else { return nil }
    let clock = TimedScope("perk list: filmed"); defer { clock.end() }
    let window = seen.window, kind = perkFilmKind
    var before: [PerkListed] = []
    for attempt in 0..<2 where !stopRequested {
        var fromEnd = driver.perks.leftAtEnd == true
        let reader = FilmFrameReader<[(perk: PerkListed, y: Double)]>("perk frames", keepTagged: true) { image, words in
            let read = words ?? filmWords(image, regions: [kind.region])
            return (read, perksPlaced(in: read, catalog: catalog, ignoring: already))
        }
        // A list the view holds whole (a battle's first few perks) does not scroll: dragging it only
        // pulls it past its ends, and two frames of that had nothing in common (2026-12-05 23:00).
        // Its rows end well above the panel's foot on the look made as it opened.
        let opened = perksPlaced(in: seen.words, catalog: catalog, ignoring: already)
        if attempt == 0, !opened.isEmpty, opened.count <= 6, (opened.map(\.y).max() ?? 1) < 0.80 {
            return (opened.map(\.perk), 1, [seen.image])
        }
        if driver.perks.leftAtEnd == nil || attempt > 0 {
            // Where the list stands is not known: to its top first.
            fromEnd = false
            guard let top = flingList(kind, in: window, towardsTop: true) ?? picture(of: window) else { return nil }
            reader.add(top, tag: "top")
        } else if fromEnd {
            // The panel opens where it was left, and that was the list's end when it was left: a
            // perk gained since stands on top, and the last row is under the view's foot. A film
            // up from there never had it (2026-12-15: the Boss health perk, on seven reads). So the
            // list is swiped to its end first.
            guard let end = flingList(kind, in: window, towardsTop: false, count: 1) ?? picture(of: window) else { return nil }
            reader.add(end, tag: "end")
        } else {
            reader.add(seen.image, words: seen.words, tag: "top")
        }
        // As far as the perks known could reach, and a little past: the list stops at its end. With
        // none known yet (the battle's first read), as far as the catalog's could (19 perks were
        // listed at the first read of the run of 2026-12-05 20:49, and a film of eight fell short).
        let most = max(catalog.perks.count, 34)
        let rows = Double(!known.isEmpty && attempt == 0 ? min(known.count + 3, most) : most)
        let distance = max(0.3, rows * perkRowPitch - kind.view + 0.3)
        let presses = FilmCover.presses(distance: distance, speed: kind.speed, longest: kind.longest)
        guard filmList(kind, in: window, presses: presses, reader: reader, up: !fromEnd, from: fromEnd ? 1 - Double(kind.region.maxY) + 0.06 : kind.from) else { return nil }
        let frames = reader.all()
        // The frames in the list's own order, top first: a film from the end went up it.
        let ordered = fromEnd ? Array(frames.reversed()) : frames
        driver.perks.leftAtEnd = !fromEnd
        // The presses go past the list's length (the perks known and three more, or the whole
        // catalog's), so the film is at the end: the list is pulled past it and springs back, and
        // never stands still over the last frames (dropped for that on the run of 2026-12-05 21:01).
        // What is checked is that no row went by between two frames.
        if let why = FilmCover.gap(frames.map { Dictionary($0.read.map { ($0.perk.match.name, $0.y) }, uniquingKeysWith: { a, _ in a }) },
                                   minShared: frames.count > 2 ? 2 : 1, endSeen: true) {
            timings.add("perk list: film dropped", 0)
            FileHandle.standardError.write("perks: the film did not cover the list (\(why), \(frames.count) frames)\n".data(using: .utf8)!)
            if attempt == 0 { continue }
            return nil
        }
        var listed = FilmCover.stitch(ordered.map { (rows: $0.read.map(\.perk), moving: $0.moving) }, key: { $0.match.name })
        // What the first film saw and the second did not is on the list all the same.
        listed += perksMissing(from: listed, known: before)
        if attempt == 0, perksMissing(from: listed, known: known).contains(where: { !carried.contains($0.match.name) }) {
            timings.add("perk list: filmed again for a perk not seen", 0)
            before = listed
            continue
        }
        return (listed, frames.count, ordered.compactMap(\.image))
    }
    return nil
}

/// Opens the game's list of the battle's perks with one tap at `opener`, reads it, keeps a
/// picture of each screen read, and closes it. `back` says a look shows the screen the tap was
/// made from.
///
/// The panel opens where it was last left, so the list is first dragged to its top. The rows
/// stand newest first (the run of 2026-12-03 20:48: a perk taken, or taken again, is the top
/// row), so when the list has been read before in this battle, the top screen is enough: what
/// it shows new or changed is what was taken. If it shows nothing new, or the list has not been
/// read yet, or `full`, every screen is read, top to end, and the list left at its top again.
///
/// Nothing in the list is tapped. If the tap opens nothing that names a perk, it is said, recorded,
/// and made again a little later (`PerkWatch.listMissed`). If the list will not close, it is said,
/// and not opened again in the battle.
@discardableResult
func readPerkList(from first: Look, opener: CGPoint, where place: String, verbose: Bool = false, full: Bool = false,
                  pickedByPlayer: Bool = false, back: (Look) -> Bool) -> PerkListRead? {
    let catalog = perkCatalog()
    // What the screen already says that reads like a perk (a free upgrade's notice) is not the list's.
    let already = Set(first.words.map { $0.text.trimmingCharacters(in: .whitespaces) })
    tap(opener, wait: 0.7, purpose: .info)
    guard !stopRequested, let seen = look() else { return nil }
    if seen.popUp?.popUp.name == tournamentHeatPopUp {
        // A tournament: the bar is the heat's, and the tap opened its modal. There are no perks
        // to read; the heat is read instead (Tournament.swift), and the modal closed.
        markTournament(tier: nil, by: "heat modal")
        readHeatModal(seen, overheatToo: !driver.tournament.overheatRead, back: back)
        driver.perks.listDue = false
        return PerkListRead([], after: driver.perks.listed)
    }
    let stampName = captureStamp().name
    var files: [String] = []
    func keep(_ image: CGImage) {
        let file = "perks-\(stampName)" + (files.isEmpty ? "" : "-\(files.count + 1)") + ".png"
        if keepPicture(image, to: "\(outDir)/\(file)") { files.append(file) }
    }
    func rows(_ look: Look) -> [PerkListed] { perksListed(in: look.words, catalog: catalog, ignoring: already) }
    func shown(_ look: Look) -> [String] { rows(look).map { $0.match.raw } }
    func tell(_ look: Look) {
        guard verbose else { return }
        say("the screen is: \(look.screen.name)" + (files.last.map { "   (kept as \($0))" } ?? ""))
        for word in look.words.sorted(by: { $0.box.midY > $1.box.midY }) where !already.contains(word.text.trimmingCharacters(in: .whitespaces)) {
            say(String(format: "  %.3f across, %.3f down   ", word.box.midX, 1 - word.box.midY) + word.text)
        }
    }
    /// Drags the list a screen towards its top or its end, and looks. Nil when the screen did not move.
    func move(_ from: Look, toTop: Bool) -> Look? {
        let low = pointIn(from.window, fx: perkListDrag.across, fy: perkListDrag.from), high = pointIn(from.window, fx: perkListDrag.across, fy: perkListDrag.to)
        drag(from: toTop ? high : low, to: toTop ? low : high)
        guard !stopRequested, let next = look(), shown(next) != shown(from) else { return nil }
        return next
    }
    var now = seen, pages = 1
    if seen.perkChoiceOpen {
        // The tap opened a choice of perks, not the list alone: nothing is dragged over the
        // perks on offer and nothing read. The panel is closed by its X, and the choice is
        // offered to the player in its own step (`offerPerkChoice`).
        driver.perks.choiceDue = true
        if keepPicture(seen.image, to: "\(outDir)/perk-choice-\(stampName).png") {}
        for attempt in closeAttempts(seen) where !stopRequested {
            tap(attempt.point, wait: 0.6, purpose: .close)
            if let after = look(), back(after) { return PerkListRead([], after: driver.perks.listed) }
        }
        driver.perks.listGivenUp = true
        print(timePrefix(stamp()) + warning("Perks: a choice of perks was open and would not close. It is left as it is, and the list is not opened again in this battle."))
        return PerkListRead([], after: driver.perks.listed)
    }
    let panelOpened = seen.popUp?.popUp.name == "Perks"
    let autoPick = autoPickPerks(in: seen.words, image: seen.image)
    var listed: [PerkListed] = []
    var filmed = false
    if rows(seen).isEmpty {
        keep(seen.image)
        tell(seen)
    } else if !verbose, let film = filmPerkList(from: seen, catalog: catalog, ignoring: already, known: driver.perks.listed, carried: driver.perks.carried) {
        // Filmed from one end to the other: every perk, in a scroll or two.
        filmed = true
        listed = film.listed
        pages = film.frames
        for image in film.kept { keep(image) }
    } else {
        // To the top of the list, from wherever it was left.
        for _ in 0..<12 { guard let higher = move(now, toTop: true) else { break }; now = higher }
        keep(now.image)
        tell(now)
        listed = rows(now)
        let known = driver.perks.listed
        if !full, !known.isEmpty, !PerkListRead(listed, after: known).new.isEmpty {
            // The top screen has what was taken: the rest stands as it was read before, under it.
            listed += known.filter { old in !listed.contains { $0.match.perk == old.match.perk } }
        } else {
            // Every screen, to the end, and back to the top for the next read.
            while pages < 12, let lower = move(now, toTop: false) {
                now = lower
                pages += 1
                keep(lower.image)
                tell(lower)
                listed += rows(lower).filter { row in !listed.contains { $0.match.perk == row.match.perk } }
            }
            for _ in 0..<12 { guard let higher = move(now, toTop: true) else { break }; now = higher }
        }
    }
    // Back to where it was opened from. After a film the panel's X is where the first look found
    // it, and the panel gone is watched for on the frames: no look.
    var closedBy: String? = !filmed && back(now) ? "it was not in the way" : nil
    if filmed, let attempt = closeAttempts(seen).first, !stopRequested {
        tap(attempt.point, wait: 0, purpose: .close)
        if waitUntil("the perk list closed", deadline: 1.0, in: seen.window, { bareBattle($0) }) != nil {
            closedBy = attempt.name
        } else {
            timings.add("perk list: closed the careful way", 0)
            if let after = look() { now = after; if back(after) { closedBy = attempt.name } }
        }
    }
    for _ in 0..<2 where closedBy == nil {
        for attempt in closeAttempts(now) where closedBy == nil && !stopRequested {
            tap(attempt.point, wait: 0.6, purpose: .close)
            guard let after = look() else { continue }
            now = after
            if back(after) { closedBy = attempt.name }
            if verbose { say("tapped \(attempt.name): " + (closedBy != nil ? paint("the screen is back", .green) : "the screen is \(after.screen.name)")) }
        }
    }
    // A battle never loses a perk: one read before and not seen now is kept as it was read.
    let unseen = listed.isEmpty ? [] : perksMissing(from: listed, known: driver.perks.listed)
    listed += unseen
    let read = PerkListRead(listed, after: driver.perks.listed)
    var fields = perksFields(read, wave: driver.wave ?? perkBar(in: first.words)?.wave, where: place, files: files, pages: pages, closedBy: closedBy, autoPick: autoPick, pickedByPlayer: pickedByPlayer, carried: unseen)
    if listed.isEmpty { fields["screen"] = seen.screen.name }
    recordEvent("perks", fields)
    if listed.isEmpty, panelOpened {
        // The panel, with no row: the battle has no perk yet.
        driver.perks.listOpened()
        print(timePrefix(stamp()) + paint("✦ Perks: the list is empty: no perk has been taken yet.", .dim))
    } else if listed.isEmpty {
        let again = driver.perks.listMissed(at: Date())
        print(timePrefix(stamp()) + warning("Perks: the tap opened nothing that names a perk" + (files.isEmpty ? "" : " (a picture was kept)")
            + "." + (closedBy == nil || place != "battle" ? "" : again ? " It is made again in ten seconds." : " The list is tried again at the next perk.")))
    } else {
        driver.perks.listed = listed
        driver.perks.carried = Set(unseen.map(\.match.name))
        bossPerkKept.withLock { $0.read(listed.map(\.match.raw)) }
        driver.perks.listOpened()
        let news = read.new.map { $0.perk.match.raw + ($0.was.map { " (was \($0))" } ?? "") }
        print(timePrefix(stamp()) + paint("✦ Perks: \(listed.count) kind\(listed.count == 1 ? "" : "s") listed" + (news.isEmpty ? "" : "; new: " + news.joined(separator: "; ") + (pickedByPlayer ? ", taken by the player" : autoPick.map { $0 ? ", taken by the game" : ", taken by the player" } ?? "")), .bold, .cyan)
              + paint(unseen.isEmpty ? "" : "  (not seen on this read, kept from before: \(unseen.map(\.match.raw).joined(separator: "; ")))", .dim)
              + paint(files.isEmpty ? "" : "  (\(files.count) picture\(files.count == 1 ? "" : "s") kept)", .dim))
    }
    if closedBy == nil {
        driver.perks.listGivenUp = true
        sawScreen(now.screen, image: now.image)
        print(timePrefix(stamp()) + warning("Perks: the list would not close. It is left as it is and not opened again in this battle."))
    }
    return listed.isEmpty && !panelOpened ? nil : read
}

/// Where the bar is tapped: its middle.
func perkBarPoint(_ seen: Look) -> CGPoint { pointIn(seen.window, fx: Double(perkBarStrip.midX), fy: 1 - 0.935) }
/// The battle screen with nothing over it.
func bareBattle(_ seen: Look) -> Bool { seen.screen == .battle(modal: .none, popUp: nil) && seen.tile != nil }

/// --perk-list, during the battle: the bar has moved, so the bar is tapped from home, and the list
/// filmed from one end to the other and closed. (`home: false`, which nothing asks for now, ends on
/// STATS as the old loop did.) The game is not paused for it: the film takes a second or two where screen by screen took ten to twenty, with
/// the game paused (2026-12-05). In a tournament the bar opens the heat, which is read the same way
/// (`readHeat`).
func readPerksDuringRun(home: Bool = false) {
    let clock = TimedScope("perk list read"); defer { clock.end() }
    takeGemsInSight(picture: closeModalQuick(), during: "perk list")
    var over = false
    defer {
        if !stopRequested, !over, !home { backToStats() }
        nothingKnownSince = nil
        driver.waveSeenAt = Date()
    }
    guard !stopRequested, let seen = look() else { driver.perks.listDue = false; return }
    let screen = seen.screen
    sawScreen(screen, image: seen.image)
    guard bareBattle(seen) else {
        // Not the bare battle screen: nothing is clicked, and the next move of the bar asks again.
        over = screen == .battleEnded || screen == .mainMenu
        driver.perks.listDue = false
        return
    }
    if driver.tournament.isTournament {
        // A tournament (known by now from the look just made, whose tile says "Tier 5+"): the
        // bar opens its heat, not a list of perks.
        driver.perks.listDue = false
        if heatReadDue() { readHeat(from: seen, back: bareBattle) }
    } else if perkWaiting(in: seen.words) || perkWaiting(in: perkBarWords(in: seen.image)) {
        // A perk waiting: a tap on the bar would open the choice, not the list. The choice goes first.
        driver.perks.choiceDue = true
        return
    } else {
        readPerkList(from: seen, opener: perkBarPoint(seen), where: "battle", back: bareBattle)
    }
}

/// When a choice of perks may be opened again: ten minutes after one the player left unpicked, all of it
/// or a part (another perk waits behind the one picked), and at once when nothing is left of it. (With one
/// picked and one left it was opened again at once, and the game stood for five minutes more.)
func perkChoiceAgain(picked: Int, waiting: Bool, at now: Date) -> Date? { picked == 0 || waiting ? now.addingTimeInterval(600) : nil }

/// The bar says "New Perk" (Auto Pick Perks is off): a wave is some eight seconds at x5 and the
/// modal opens for each wave's cycle, so the player can hardly get at the choice. From home the
/// game is paused and the bar tapped, which opens the choice; then the tool waits, clicking nothing,
/// until the bar shows its two numbers again (a perk was picked) or five minutes are up. After
/// a pick the game's list of perks is read, which says what was picked, and the speed is set
/// again (`home: false`, which nothing asks for now, opens STATS after). A perk is never tapped. Several perks can wait at once: the
/// choice is opened again while the bar still says so.
func offerPerkChoice(home: Bool = false) {
    let clock = TimedScope("perk choice offered"); defer { clock.end() }
    let began = Date()
    takeGemsInSight(closeModal(), during: "perk choice")
    var over = false
    var stopped: SpeedOutcome? = nil
    defer {
        if !stopRequested, AfterPause.step(pause: stopped) == .setSpeedAgain,
           // (The most this battle offers, where it has said so: asked for more, it says so again, four seconds each time.)
           let said = AfterPause.warning(for: setSpeed(speedToSet(), must: false), after: "for a perk to be picked") {
            print(timePrefix(stamp()) + warning(said))
        }
        if !stopRequested, !over, !home { _ = showStats() }
        nothingKnownSince = nil
        driver.waveSeenAt = Date()
        driver.held(Date().timeIntervalSince(began))
    }
    driver.perks.choiceDue = false
    if !stopRequested { stopped = setSpeed(0, must: false) }
    // Not with the game running: the wait is for a person, and waves would go by unread.
    guard stopped?.isAt(0) ?? false, !stopRequested, var now = look() else {
        driver.perks.choiceNotBefore = Date().addingTimeInterval(60)
        return
    }
    sawScreen(now.screen, image: now.image)
    func waiting(_ seen: Look) -> Bool { perkWaiting(in: seen.words) || perkWaiting(in: perkBarWords(in: seen.image)) }
    func numbers(_ seen: Look) -> Bool { perkBar(in: seen.words) != nil || perkBar(in: perkBarWords(in: seen.image)) != nil }
    /// Back to the bare battle screen by what closes the list (an X, a word that says so). Only
    /// after a pick, or when the wait is given up: never while a choice is the player's to make.
    func closeIt() -> Bool {
        for _ in 0..<2 {
            if bareBattle(now) { return true }
            for attempt in closeAttempts(now) where !stopRequested {
                tap(attempt.point, wait: 0.6, purpose: .close)
                guard let after = look() else { continue }
                now = after
                if bareBattle(after) { return true }
            }
        }
        return bareBattle(now)
    }
    let wave = driver.wave
    var picked = 0, files: [String] = []
    let stampName = captureStamp().name
    let limit = Date().addingTimeInterval(perkChoiceWait)
    var said = false
    offers: for _ in 0..<8 where !stopRequested {
        guard bareBattle(now) else {
            // Not the bare battle screen: nothing is clicked.
            over = now.screen == .battleEnded || now.screen == .mainMenu
            break
        }
        guard waiting(now) else { break }
        tap(perkBarPoint(now), wait: 0.7, purpose: .info)
        guard let opened = look() else { break }
        now = opened
        // The perks already selected, as the panel lists them under its heading now.
        let known = perksListed(in: opened.words, catalog: perkCatalog()).count
        let file = "perk-choice-\(stampName)" + (files.isEmpty ? "" : "-\(files.count + 1)") + ".png"
        if keepPicture(opened.image, to: "\(outDir)/\(file)") { files.append(file) }
        if !said {
            said = true
            print(timePrefix(stamp()) + paint("✦ A perk is waiting: the game is paused and the choice is open. Pick a perk in the game. The capture carries on when you have, or in \(Int(perkChoiceWait / 60)) minutes without one.", .bold, .yellow))
        }
        var chosen = false
        while Date() < limit, !stopRequested {
            pollStop()
            pause(1.0)
            guard let seen = look() else { continue }
            now = seen
            // Picked: the bar has its numbers again, or the list has a row it did not have.
            if numbers(seen) { chosen = true; break }
            if seen.popUp?.popUp.name == "Perks", perksListed(in: seen.words, catalog: perkCatalog()).count > known { chosen = true; break }
            // Closed by the player with nothing picked.
            if bareBattle(seen), waiting(seen) { break }
        }
        guard chosen else { break }
        picked += 1
        guard closeIt() else { break offers }
    }
    let waited = Date().timeIntervalSince(began)
    var fields: [String: Any] = ["picked": picked, "waited": (waited * 10).rounded() / 10]
    if let wave = wave { fields["wave"] = wave }
    if let file = files.first { fields["file"] = file }
    if files.count > 1 { fields["files"] = files }
    recordEvent("perkChoice", fields)
    guard !stopRequested, !over else { return }
    guard closeIt() else {
        driver.perks.choiceGivenUp = true
        sawScreen(now.screen, image: now.image)
        print(timePrefix(stamp()) + warning("Perks: the choice would not close. It is left as it is and not opened again this run."))
        return
    }
    driver.perks.choiceNotBefore = perkChoiceAgain(picked: picked, waiting: waiting(now), at: Date())
    if picked == 0 {
        print(timePrefix(stamp()) + warning("No perk was picked in \(Int(waited)) s: the capture carries on, and the choice is opened again in ten minutes if the bar still says New Perk."))
        return
    }
    print(timePrefix(stamp()) + paint("✦ \(picked) perk\(picked == 1 ? "" : "s") picked by the player after \(Int(waited)) s.", .bold, .cyan))
    // The bar's new number is the perk's own line, and the list says which perk it was.
    for _ in 0..<2 { if let seen = look() { now = seen; watchPerkBar(in: seen.image) } }
    if !driver.perks.listGivenUp, bareBattle(now), !waiting(now) {
        // (Of a battle met part way the list has perks from before the tool was watching: those
        // are not known to be the player's.)
        readPerkList(from: now, opener: perkBarPoint(now), where: "battle", pickedByPlayer: !driver.perks.listed.isEmpty || driver.perks.bar.fromStart, back: bareBattle)
    }
    if let after = look() { sawScreen(after.screen, image: after.image) }
}

/// --perk-list, on the GAME STATS box a battle ends on: its PERKS button opens the same list,
/// with everything the battle took.
func readPerksAtEnd(_ seen: Look, verbose: Bool = false) {
    guard let button = seen.word(#"^PERKS$"#) else { return }
    readPerkList(from: seen, opener: seen.point(button), where: "GAME STATS", verbose: verbose, full: true, back: { isGameStats($0.words) && retryButton(in: $0.words) != nil })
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
    print("Auto Pick Perks: " + (autoPickPerks(in: words, image: image).map { $0 ? "ticked" : "clear" } ?? "not on this picture"))
    print(listed.isEmpty ? "perks named: none" : "perks named:")
    for perk in listed {
        print("  [\(perk.match.perk?.index ?? -1)] \(perk.match.name)" + (perk.match.raw != perk.match.name ? paint("   read as: \(perk.match.raw)", .dim) : ""))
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
        readPerkList(from: seen, opener: perkBarPoint(seen), where: "battle", verbose: true, back: bareBattle)
    } else {
        fail("--perks-probe needs the battle screen or the GAME STATS box; the game shows: \(seen.screen.name)")
    }
    say("pictures and events are in \(outDir)")
}
