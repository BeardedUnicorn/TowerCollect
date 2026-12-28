// The perks a battle is played with: which are never offered (Ban Perks) and the order Auto Pick
// takes them in, set in the game before the battle starts.
//
// The game has one list of each for every kind of battle, and what a perk is worth goes by the kind.
// A Dissonant run without Utility lives on lifesteal (97% of what healed the T7 run of 2026-12-23),
// and "Enemies Have -50% Health, but Tower Health Regen and Lifesteal -90%" stood seventh of the seven
// perks ranked for it; one without Defense has a health of 1, and the same perk is among its best. So
// each upgrade preset may say its own ("perks" in upgrade-presets.json), and the tool sets them from
// the main menu as it sets the cards of a Dissonant run. The game has presets for this too (v30), for
// a lab of 350T coins or twenty keys.
//
// Bans and the ranking cannot be changed with a battle in hand. How many perks can be banned is the
// Ban Perks lab's level and how many are ranked the Auto Pick Ranking lab's: a perk ranked lower than
// that is not ranked at all, and an offer with none ranked is settled by its first option (TheTowerSDK,
// perk.autoPick). A tournament has no perks.
//
// How the PERKS box works was learned on the game on 2026-12-24 (Tests/Fixtures/screens: perks-ban-three,
// -empty and -end, perks-order, perks-order-lower). It opens on the tab it was closed on, each tab
// scrolled as it was left. Ban Perks has the slots first, under "Selected Perks", one with nothing in it
// saying "Empty Slot", and then every perk in the catalog's order under "Available Perks", those banned
// with a green tick: a tap on a slot empties it, a tap on a perk fills one, at once and with nothing
// asked. Auto Pick has a row to every perk. Dragged by the dots at its left a row moves, and takes
// another's place once it is past its middle; held at the list's top edge it goes on up, the list moving
// under it. Dragged by its text, the list scrolls.
//
// The screen says what the game has, not the export: that is written every five minutes, and may be from
// before the player changed something by hand. So the box is opened before every
// battle started from the main menu whose preset has perks, and with nothing to change nothing is
// tapped in it. Each tap and each drag of a row is made from a look just taken, one at a time, and what
// it did is read off the screen before the next.

import ApplicationServices
import CoreGraphics
import Foundation
import Synchronization

/// The perks a preset wants, by the catalog's names, each list the most wanted first: as many are
/// banned as can be, and as many ranked. Those after them are for when a lab gives more.
struct PerkSet: Sendable, Equatable {
    var ban: [String] = []
    var rank: [String] = []
}

/// The perks as the game has them for the next battle, by their index in the catalog.
struct PerkChoices: Sendable, Equatable {
    var banned: [Int] = []
    /// Every perk, the one ranked first in front. Only the first `rankSlots` are ranked.
    var order: [Int] = []
    var banSlots = 0
    var rankSlots = 0
    /// Whether Auto Pick Perks is on: without it the ranking does nothing.
    var autoPick = true
}

/// The labs by their research index (TheTowerSDK's LAB_RESEARCH_SLUG_TO_INDEX: ban_perks, auto_pick_ranking).
let perkLabs = (ban: 87, ranking: 153)

/// What an export says of them. Since v30 it is kept by perk preset, whether or not any but the first is
/// unlocked: the one in use is `CurrentPerkPreset`.
func perkChoicesOf(_ root: [String: Any], labs: [Int]) -> PerkChoices? {
    func indices(_ value: Any?) -> [Int]? { (value as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }.filter { $0 >= 0 } }
    let presets = root["PerkPresets"] as? [[String: Any]] ?? [], current = (root["CurrentPerkPreset"] as? NSNumber)?.intValue ?? 0
    guard presets.indices.contains(current), let order = indices(presets[current]["AutoPickOrder"]), !order.isEmpty,
          let banned = indices(presets[current]["BannedPerkIndices"]) else { return nil }
    func level(_ lab: Int) -> Int { labs.indices.contains(lab) ? labs[lab] : 0 }
    return PerkChoices(banned: banned, order: order, banSlots: level(perkLabs.ban), rankSlots: level(perkLabs.ranking),
                       autoPick: (root["AutoPickPerk"] as? NSNumber)?.boolValue ?? true)
}

/// A perk brought to a place in the ranking, from 0.
struct PerkMove: Sendable, Equatable {
    var perk: Int
    var to: Int
}

/// What is to be done for a set, from what the game has: the bans taken out, those put in, and the
/// ranking's rows moved, one after another, each from where the one before left them.
struct PerkChanges: Sendable, Equatable {
    var out: [Int] = []
    var put: [Int] = []
    var moves: [PerkMove] = []
    var none: Bool { out.isEmpty && put.isEmpty && moves.isEmpty }
}

func perkChanges(wanted: PerkSet, now: PerkChoices, catalog: PerkCatalog) -> PerkChanges {
    var changes = PerkChanges()
    func indices(_ names: [String], _ most: Int) -> [Int] { Array(names.compactMap { catalog.match($0).perk?.index }.prefix(max(0, most))) }
    // A list left out leaves the game's as it is.
    if !wanted.ban.isEmpty {
        let ban = indices(wanted.ban, now.banSlots)
        changes.out = now.banned.filter { !ban.contains($0) }
        changes.put = ban.filter { !now.banned.contains($0) }
    }
    var order = now.order
    for (place, perk) in indices(wanted.rank, now.rankSlots).enumerated() where place < order.count && order[place] != perk {
        order.removeAll { $0 == perk }
        order.insert(perk, at: place)
        changes.moves.append(PerkMove(perk: perk, to: place))
    }
    return changes
}

// MARK: - The PERKS box

/// The box the main menu's perks button opens, by the tab it is on, as far as it is in sight.
struct PerksBox: Equatable, Sendable {
    enum Tab: Equatable, Sendable { case ban, ranking }
    /// A perk's row: how far down the window its middle is, in fractions of it.
    struct Row: Equatable, Sendable {
        var perk: Int
        var down: Double
        /// On the Ban Perks tab, whether it stands among those banned.
        var banned = false
        /// On the Auto Pick tab, its number in the ranking, from 1.
        var rank: Int? = nil
    }
    var tab: Tab
    var rows: [Row]
    /// The slots of the tab: how many perks can be banned, or are ranked. Nil unless all of them are in
    /// sight, each with its perk read or seen empty.
    var slots: Int? = nil
    /// On the Ban Perks tab, whether its head is in sight ("Selected Perks").
    var atHead = false
    /// From one row of the ranking to the next (perks-auto-pick, 2026-12-14).
    static let row = 0.0525
    /// From one ban slot to the next, and one perk to the next in the list under them (2026-12-24).
    static let slot = 0.1065
    static let listed = 0.0885
    /// Where the lists are in sight whole: a row in these can be tapped, and has its tick.
    static let sight = 0.29...0.885
    /// The dots a row of the ranking is dragged by, and the edge at which the list goes on under it.
    static let handle = 0.192
    static let topEdge = 0.262
    /// The tick of a perk that is banned, from the middle of its row.
    static let tick = (across: 0.807, below: 0.031)
    /// The main menu's button for the box: the hand, third of the squares under MISSIONS.
    static let button = (across: 0.957, down: 0.297)
}

/// Reads the box. The tab is told by its own sentence, not by which button is green: "Select perks to
/// never show up on perk choices", "Select the order for auto picking perks" (First Perks, which the
/// tool leaves alone, has neither and is nil).
func readPerksBox(_ words: [Word], catalog: PerkCatalog) -> PerksBox? {
    func said(_ word: Word) -> String { word.text.trimmingCharacters(in: .whitespaces) }
    guard homeBox(words)?.name == "Perks" else { return nil }
    let banning = words.first { firstMatch(#"(?i)^Select\s*perks\s*to\s*never"#, in: said($0)) != nil }
    let ranking = words.first { firstMatch(#"(?i)^Select\s*the\s*order"#, in: said($0)) != nil }
    guard let heading = banning ?? ranking, banning == nil || ranking == nil else { return nil }
    // (In the ban list one perk takes three lines, and the last of them, "x3" alone, was not read on any of
    // the seven looks of 2026-12-24 that had it: without it the perk's name matched none.)
    let under = words.filter { $0.box.midY < heading.box.minY }.map { word in
        firstMatch(#"(?i)^reduced,\s*but\s*ranged\s*enemies\s*damage$"#, in: said(word)) == nil ? word : Word(text: said(word) + " x3", box: word.box)
    }
    let placed = perksPlaced(in: under, catalog: catalog).compactMap { each in each.perk.match.perk.map { (perk: $0.index, down: each.y) } }.sorted { $0.down < $1.down }
    if banning != nil {
        // Those banned stand between the two headings; under them, or with neither in sight, the list of all.
        func down(_ pattern: String) -> Double? { words.first { firstMatch(pattern, in: said($0)) != nil }.map { Double(1 - $0.box.midY) } }
        let head = down(#"(?i)^Selected\s*Perks$"#), available = down(#"(?i)^Available\s*Perks$"#)
        var box = PerksBox(tab: .ban, rows: placed.map { PerksBox.Row(perk: $0.perk, down: $0.down, banned: $0.down < (available ?? (head == nil ? 0 : 1))) }, atHead: head != nil)
        if let head = head, let available = available {
            // The headings stand as far apart as the slots between them take: none may have gone unread.
            let slots = Int(((available - head - 0.05) / PerksBox.slot).rounded())
            let empty = under.count { firstMatch(#"(?i)^Empty\s*Slot$"#, in: said($0)) != nil }
            if box.rows.count(where: \.banned) + empty == slots { box.slots = slots }
        }
        return box
    }
    // The numbers down the right side: some go unread (1, 3 and 6 on the kept screen), so a row without
    // one has the number its neighbour's says it has, where the two stand a row apart. A row between them
    // that was not named, or the line under the last perk ranked, makes the gap wider, and nothing is said.
    let numbers = under.compactMap { word in abs(word.box.midX - 0.803) < 0.03 ? Int(said(word)).map { (value: $0, down: Double(1 - word.box.midY)) } : nil }
    var ranks = placed.map { row in numbers.first { abs($0.down - row.down) < 0.014 }?.value }
    func beside(_ a: Int, _ b: Int) -> Bool { abs(placed[a].down - placed[b].down) < PerksBox.row * 1.4 }
    for place in placed.indices.dropFirst() where ranks[place] == nil && beside(place, place - 1) { ranks[place] = ranks[place - 1].map { $0 + 1 } }
    for place in placed.indices.dropLast().reversed() where ranks[place] == nil && beside(place, place + 1) { ranks[place] = ranks[place + 1].map { $0 - 1 } }
    // Numbers that do not go up down the list are misread: none is believed.
    let known = ranks.compactMap { $0 }
    if zip(known, known.dropFirst()).contains(where: { $0 >= $1 }) { ranks = ranks.map { _ in nil } }
    var box = PerksBox(tab: .ranking, rows: zip(placed, ranks).map { PerksBox.Row(perk: $0.perk, down: $0.down, rank: $1) })
    // "7 Rankings Unlocked" stands under the last perk ranked. (The rows over it are counted: its own
    // figure was read as a "/" on one look of five.) With no such line in sight, those in sight.
    let line = under.first { firstMatch(#"(?i)Rankings?\s*Unlocked$"#, in: said($0)) != nil }.map { Double(1 - $0.box.midY) }
    let ranked = box.rows.filter { $0.down < line ?? 1 }
    if !ranked.isEmpty, ranked.map(\.rank) == (1...ranked.count).map({ $0 }) {
        if let line = line {
            if line - ranked[ranked.count - 1].down < PerksBox.row * 1.4 { box.slots = ranked.count }
        } else {
            box.slots = ranked.count
        }
    }
    return box
}

// MARK: - Working the box

/// How setting the perks came out, by their names.
struct PerkLoadout: Equatable, Sendable {
    /// The bans and the ranking are as asked, by a last reading of each.
    var done = false
    var out: [String] = []
    var put: [String] = []
    /// Rows of the ranking that were moved.
    var moved: [String] = []
    /// Asked for and not on the game's list (a weapon's perk without the weapon): the next in line took the slot.
    var missing: [String] = []
    /// How many perks the game lets be banned, and how many it ranks, as the box showed them (the Ban Perks and
    /// Auto Pick Ranking labs' levels): nil for a list the set leaves out, or one whose head was not read. A
    /// preset may name more than fit, for when a lab gives more, and until 2026-12-27 nothing said how many had:
    /// Farm names four bans and eleven ranks, three and seven were set, "Set as the preset has them" was said of
    /// all of them, and the fourth ban was offered and taken at wave 2,421 that day.
    var banSlots: Int? = nil
    var rankSlots: Int? = nil
    var why: String? = nil
    var changed: Bool { !out.isEmpty || !put.isEmpty || !moved.isEmpty }
}

/// The box as it shows now, on the tab asked for. A look that is not of it is looked at again, a few
/// times; then nil, and nothing more is tapped.
private func perksLook(_ tab: PerksBox.Tab, _ catalog: PerkCatalog) -> (seen: Look, box: PerksBox)? {
    for _ in 0..<4 where !stopRequested {
        if let seen = look(), let box = readPerksBox(seen.words, catalog: catalog), box.tab == tab, !box.rows.isEmpty || box.atHead { return (seen, box) }
        pause(0.4)
    }
    return nil
}

/// Opens a tab of the box by its button, unless it is showing.
private func showPerksTab(_ tab: PerksBox.Tab, _ catalog: PerkCatalog) -> Bool {
    for _ in 0..<3 where !stopRequested {
        guard let seen = look(), homeBox(seen.words)?.name == "Perks" else { pause(0.5); continue }
        if readPerksBox(seen.words, catalog: catalog)?.tab == tab { return true }
        let named = tab == .ban ? #"(?i)^Ban\s*Perks$"# : #"(?i)^Auto\s*Pick$"#
        guard let button = seen.words.first(where: { firstMatch(named, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && $0.box.midY > 0.8 }) else { pause(0.5); continue }
        tap(seen.point(button), wait: 0.8, purpose: .info)
    }
    return perksLook(tab, catalog) != nil
}

/// The list dragged by its rows' text, which scrolls it and taps nothing, and watched until it has stopped.
/// It is taken hold of on a row just read: between two rows there is nothing to drag by, and at the ban
/// list's end the height every drag began at, 0.30, fell there (2026-12-24, 05:03: sixteen drags moved
/// nothing, and the bans were given up).
private func scrollPerks(_ window: GameWindow, _ rows: [PerksBox.Row], down: Bool, by: Double = 0.55) {
    let best = down ? 0.85 : 0.85 - by
    func end(_ from: Double) -> Double { min(0.9, max(0.27, from + (down ? -by : by))) }
    // (Not on one with no room left to go: a drag that hardly moves is a tap, which bans.)
    let from = rows.map(\.down).filter { PerksBox.sight.contains($0) && abs(end($0) - $0) >= min(by, 0.1) - 0.001 }.min { abs($0 - best) < abs($1 - best) } ?? best
    let to = end(from)
    drag(from: pointIn(window, fx: 0.5, fy: from), to: pointIn(window, fx: 0.5, fy: to), settle: 0, slowing: true)
    guard scriptedGame == nil else { return }
    if waitUntilStill("the perk list", region: CGRect(x: 0.16, y: 0.08, width: 0.68, height: 0.67), frames: 3, deadline: 2.5, in: window) == nil { pause(0.3) }
}

/// The tab's head, with every slot read: scrolled up to where it is not in sight.
private func perksHead(_ tab: PerksBox.Tab, _ catalog: PerkCatalog) -> (seen: Look, box: PerksBox, slots: Int)? {
    var unread = 0
    for _ in 0..<16 where !stopRequested {
        guard let (seen, box) = perksLook(tab, catalog) else { return nil }
        if let slots = box.slots { return (seen, box, slots) }
        if tab == .ban ? box.atHead : box.rows.first?.rank == 1 {
            unread += 1
            guard unread < 4 else { return nil }
            pause(0.4)
        }
        // (At the head already it stays there; one whose first row went unread is scrolled the same.)
        scrollPerks(seen.window, box.rows, down: false)
    }
    return nil
}

/// Scrolls until a perk's row is in sight whole, and gives the look it is in. `ahead` is whether it is
/// further down than the rows of a look. Nil with `gone` when the list was looked through without it, to
/// one end and back to the other: a row that went unread on the way is not a perk the game has not got.
private func findPerk(_ perk: Int, _ tab: PerksBox.Tab, _ catalog: PerkCatalog, ahead: (PerksBox) -> Bool) -> (found: (seen: Look, row: PerksBox.Row)?, gone: Bool) {
    var step = 0.4, before: [PerksBox.Row] = [], stands = 0, last: Bool? = nil, back: Bool? = nil
    for _ in 0..<40 where !stopRequested {
        guard let (seen, box) = perksLook(tab, catalog) else { return (nil, false) }
        let row = box.rows.first { $0.perk == perk && !$0.banned }
        if let row = row, PerksBox.sight.contains(row.down) { return ((seen, row), false) }
        // The end of the list, or a drag the game did not take: dragged once more to tell them apart.
        let still = box.rows.map(\.perk) == before.map(\.perk) && zip(box.rows, before).allSatisfy { abs($0.down - $1.down) < 0.008 }
        stands = still ? stands + 1 : 0
        if stands >= 2 {
            guard back == nil, let last = last else { return (nil, true) }
            (back, stands) = (!last, 0)
        }
        before = box.rows
        let way = row.map { $0.down > PerksBox.sight.upperBound } ?? back ?? ahead(box)
        // Past it and back again: half as far each time the way turns.
        if back == nil, let last = last, last != way { step = max(0.06, step / 2) }
        last = way
        scrollPerks(seen.window, box.rows, down: way, by: row == nil ? step : 0.1)
    }
    return (nil, !stopRequested)
}

private func perkName(_ perk: Int, _ catalog: PerkCatalog) -> String { catalog.perk(index: perk)?.name ?? "perk \(perk)" }

/// Whether a row of the ban list has the green tick; nil where its place is neither a tick nor plainly none.
private func perkTicked(_ row: PerksBox.Row, _ seen: Look) -> Bool? {
    guard let pixels = Pixels(seen.image) else { return nil }
    let share = tickShare(pixels, across: PerksBox.tick.across, down: row.down + PerksBox.tick.below)
    return share > 0.12 ? true : share < 0.02 ? false : nil
}

/// The bans made those asked for: what is not wanted out of its slot first, then the rest in. It is done
/// when the slots, read again, hold them; a perk whose tap did nothing is tapped once more at most.
private func setBans(_ names: [String], _ catalog: PerkCatalog, _ result: inout PerkLoadout) -> Bool {
    let asked = names.compactMap { catalog.match($0).perk?.index }
    var gone: Set<Int> = [], tries: [Int: Int] = [:]
    for _ in 0..<40 where !stopRequested {
        guard let (seen, box, slots) = perksHead(.ban, catalog) else { result.why = "the banned perks could not be read"; return false }
        result.banSlots = slots
        let banned = box.rows.filter(\.banned), wanted = Array(asked.filter { !gone.contains($0) }.prefix(slots))
        // What the taps so far came to, by the slots.
        for perk in tries.keys {
            let name = perkName(perk, catalog), isBanned = banned.contains { $0.perk == perk }
            if isBanned, wanted.contains(perk), !result.put.contains(name) { result.put.append(name) }
            if !isBanned, !wanted.contains(perk), !result.out.contains(name) { result.out.append(name) }
        }
        if let row = banned.first(where: { !wanted.contains($0.perk) }) {
            tries[row.perk, default: 0] += 1
            guard tries[row.perk]! <= 2 else { result.why = "\(perkName(row.perk, catalog)) would not come out of its ban slot"; return false }
            tap(pointIn(seen.window, fx: 0.5, fy: row.down), wait: 0.7, purpose: .perk)
            continue
        }
        let lacking = wanted.filter { perk in !banned.contains { $0.perk == perk } }.sorted()
        if lacking.isEmpty { return true }
        // Down the list once, each perk's tick looked for after its tap; then the slots are read again.
        for perk in lacking {
            let found = findPerk(perk, .ban, catalog) { box in box.rows.allSatisfy { $0.banned || $0.perk < perk } }
            guard let (at, row) = found.found else {
                guard found.gone else { result.why = "the PERKS box was lost at \(perkName(perk, catalog))"; return false }
                gone.insert(perk)
                result.missing.append(perkName(perk, catalog))
                continue
            }
            // (Ticked, it is banned, whatever was read of the slots: a tap would let it back.)
            guard perkTicked(row, at) == false else { continue }
            tries[perk, default: 0] += 1
            guard tries[perk]! <= 2 else { result.why = "\(perkName(perk, catalog)) would not be banned"; return false }
            tap(pointIn(at.window, fx: 0.5, fy: row.down), wait: 0.6, purpose: .perk)
            for _ in 0..<3 where !stopRequested {
                guard let (after, box) = perksLook(.ban, catalog) else { result.why = "the PERKS box was lost at \(perkName(perk, catalog))"; return false }
                if let row = box.rows.first(where: { $0.perk == perk && !$0.banned }), perkTicked(row, after) == true { break }
                pause(0.4)
            }
        }
    }
    result.why = result.why ?? "the bans were not all made"
    return false
}

/// The ranking made the one asked for: the rows that are out of sight fetched to the top of the list,
/// then from the first place down the row that belongs there brought to it, the top read again after each.
private func setRanking(_ names: [String], _ catalog: PerkCatalog, _ result: inout PerkLoadout) -> Bool {
    let asked = names.compactMap { catalog.match($0).perk?.index }
    var gone: Set<Int> = [], tries: [Int: Int] = [:]
    for _ in 0..<60 where !stopRequested {
        guard let (seen, box, slots) = perksHead(.ranking, catalog) else { result.why = "the ranking could not be read"; return false }
        result.rankSlots = slots
        let wanted = Array(asked.filter { !gone.contains($0) }.prefix(slots))
        guard let wrong = wanted.indices.first(where: { box.rows[$0].perk != wanted[$0] }) else { return true }
        // Those out of sight are fetched before any is put in order: one that comes down at the top pushes
        // those in their places out of them.
        let inSight = Set(box.rows.filter { $0.down <= PerksBox.sight.upperBound }.map(\.perk))
        let place = wanted.indices.last { !inSight.contains(wanted[$0]) } ?? wrong
        let perk = wanted[place], name = perkName(perk, catalog)
        tries[perk, default: 0] += 1
        guard tries[perk]! <= 4 else { result.why = "\(name) would not go to place \(place + 1) of the ranking"; return false }
        // A little past the middle of the row whose place it takes, and short of the one over that.
        var (at, row, to, hold) = (seen, box.rows.first { $0.perk == perk && inSight.contains(perk) }, box.rows[place].down - PerksBox.row * 0.35, 0.3)
        if row == nil {
            let found = findPerk(perk, .ranking, catalog) { _ in true }
            guard let (lower, further) = found.found else {
                guard found.gone else { result.why = "the PERKS box was lost at \(name)"; return false }
                gone.insert(perk)
                result.missing.append(name)
                continue
            }
            // Held at the top edge until the list is at its head: more than two rows a second go by
            // (five and a half in the two seconds it was held on 2026-12-24). Where it comes down is read.
            let above = Double((further.rank ?? 34) - 1) - (further.down - PerksBox.topEdge) / PerksBox.row
            (at, row, to, hold) = (lower, further, PerksBox.topEdge, 0.8 + max(0, above) / 2)
        }
        guard let from = row else { continue }
        drag(from: pointIn(at.window, fx: PerksBox.handle, fy: from.down), to: pointIn(at.window, fx: PerksBox.handle, fy: to), settle: 0.6, hold: hold, shortFirst: true, purpose: .perk)
        if !result.moved.contains(name) { result.moved.append(name) }
    }
    result.why = result.why ?? "the ranking was not all set"
    return false
}

/// From the main menu with no battle in hand: the PERKS box opened, the bans and the ranking made the
/// set's, and the box closed. A list the set leaves out is not looked at.
func setPerks(_ set: PerkSet, catalog: PerkCatalog) -> PerkLoadout {
    var result = PerkLoadout()
    guard let menu = look(), menu.screen == .mainMenu, battleButton(in: menu.words) != nil else {
        result.why = "the main menu is not showing with no battle waiting to be resumed"
        return result
    }
    tap(pointIn(menu.window, fx: PerksBox.button.across, fy: PerksBox.button.down), wait: 1.0, purpose: .info)
    defer { _ = goToHomeTab(.battle) }
    var opened = false
    for _ in 0..<4 where !stopRequested && !opened {
        opened = look().map { homeBox($0.words)?.name == "Perks" } ?? false
        if !opened { pause(0.5) }
    }
    guard opened else { result.why = "the PERKS box did not open"; return result }
    var done = true
    if !set.ban.isEmpty {
        if showPerksTab(.ban, catalog) { done = setBans(set.ban, catalog, &result) } else { (done, result.why) = (false, "the Ban Perks tab did not open") }
    }
    // (The ranking is worth setting where a ban would not be made.)
    if !set.rank.isEmpty, !stopRequested {
        if showPerksTab(.ranking, catalog) { done = setRanking(set.rank, catalog, &result) && done } else { (done, result.why) = (false, "the Auto Pick tab did not open") }
    }
    result.done = done && !stopRequested
    if stopRequested, result.why == nil { result.why = "stopped" }
    return result
}

// MARK: - Before a battle the tool starts

/// Sets a preset's perks, and says and keeps how it went (`perksSet`).
@discardableResult
func setPerks(of preset: UpgradePreset) -> PerkLoadout? {
    guard let set = preset.perks else { return nil }
    let catalog: PerkCatalog
    do { catalog = try loadPerkCatalog() } catch {
        print(timePrefix(stamp()) + warning("Perks: not set for \(preset.name): \(error)"))
        remoteFacts.withLock { $0.perksSet = RemotePerksSet(preset: preset.name, done: false, why: "\(error)") }
        return PerkLoadout(why: "\(error)")
    }
    let began = Date()
    let result = setPerks(set, catalog: catalog)
    var fields: [String: Any] = ["preset": preset.name, "done": result.done, "put": result.put, "out": result.out, "moved": result.moved, "missing": result.missing,
                                 "seconds": (Date().timeIntervalSince(began) * 10).rounded() / 10]
    if let why = result.why { fields["why"] = why }
    if let slots = result.banSlots { fields["banSlots"] = slots }
    if let slots = result.rankSlots { fields["rankSlots"] = slots }
    recordEvent("perksSet", fields)
    // What the apps say under the preset in use (RemoteProtocol.swift).
    remoteFacts.withLock { $0.perksSet = RemotePerksSet(preset: preset.name, done: result.done, why: result.why, banSlots: result.banSlots, rankSlots: result.rankSlots) }
    let changed = [result.out.isEmpty ? nil : "let back: \(result.out.joined(separator: ", "))", result.put.isEmpty ? nil : "banned: \(result.put.joined(separator: ", "))",
                   result.moved.isEmpty ? nil : "moved: \(result.moved.joined(separator: ", "))"].compactMap { $0 }
    if result.done {
        print(timePrefix(stamp()) + paint("Perks: set for \(preset.name)" + (changed.isEmpty ? ", as they were" : " (\(changed.joined(separator: "; ")))"), .cyan)
              + (result.missing.isEmpty ? "" : paint("; not on the game's list: \(result.missing.joined(separator: ", "))", .dim)))
        if let waiting = perksWaiting(set, result) { print(timePrefix(stamp()) + paint("Perks: \(waiting).", .dim)) }
        if !set.rank.isEmpty, findGameExport().flatMap(readGameExport)?.perkChoices?.autoPick == false {
            print(timePrefix(stamp()) + warning("Perks: Auto Pick Perks was off in the last battle: the ranking does nothing until it is on."))
        }
    } else {
        print(timePrefix(stamp()) + warning("Perks: not all as \(preset.name) has them: \(result.why ?? "they could not be set")" + (changed.isEmpty ? "" : " (\(changed.joined(separator: "; ")))") + "."))
    }
    return result
}

/// What of a set did not fit the labs, in words, or nil where all of it did: "3 of 4 bans fit the Ban Perks
/// lab, 7 of 11 ranks the Auto Pick Ranking lab: the rest wait for a level".
func perksWaiting(_ set: PerkSet, _ result: PerkLoadout) -> String? {
    let said = [result.banSlots.flatMap { $0 < set.ban.count ? "\($0) of \(set.ban.count) bans fit the Ban Perks lab" : nil },
                result.rankSlots.flatMap { $0 < set.rank.count ? "\($0) of \(set.rank.count) ranks the Auto Pick Ranking lab" : nil }].compactMap { $0 }
    return said.isEmpty ? nil : said.joined(separator: ", ") + ": the rest wait for a level"
}

/// The preset whose battle comes next, of those that say which perks: for a Dissonant run its tab's, and for
/// any other the one bought by, which mostly goes by the card preset in use. That is read off the Cards
/// screen: the export may be of a battle before the player changed it.
private func perksPreset(dissonant kind: String?) -> (preset: UpgradePreset?, moved: Bool) {
    // (A test's game: the player's own presets are not read by one that names none. With the player's
    // file beside the code, and its Farm ranked otherwise than the game on 2026-12-24, a test of a
    // battle's start went to the Cards screen first, and failed for it.)
    guard scriptedGame == nil || options.upgradePresets != nil else { return (nil, false) }
    guard let presets = try? loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()), presets.values.contains(where: { $0.perks != nil }) else { return (nil, false) }
    let asked = perksAskedBy()
    if let kind = kind {
        let tab = DissonantTab(rawValue: kind)
        guard let without = tab ?? dissonantTabInBox() else { return (nil, tab == nil) }
        return (choosePreset(asked, from: presets, cardPreset: nil, kind: .dissonant(without)).preset, tab == nil)
    }
    guard upgradesAskedAuto(asked) else { return (choosePreset(asked, from: presets, cardPreset: nil, kind: .usual).preset, false) }
    let cards = goToHomeTab(.cards)
    let inUse = cards.look.map { seen in cardPresetButtons(in: seen.words).filter { cardPresetChosen($0, in: seen.image) } } ?? []
    _ = goToHomeTab(.battle)
    guard inUse.count == 1 else {
        print(timePrefix(stamp()) + warning("Perks: left as they are: the card preset in use could not be read, and with it which preset the battle is for"))
        return (nil, true)
    }
    // (Seen in use just now: what the battle is bought by goes by it too, over an export from before.)
    noteCardPreset(inUse[0].text)
    return (choosePreset(asked, from: presets, cardPreset: inUse[0].text, kind: .usual).preset, true)
}

/// The upgrade preset asked for, by which the perks go: what the apps chose last (`keepPresetAsked`), also in a run
/// that buys nothing, else --upgrades', else the card preset's own. (Until 2026-12-27 it was --upgrades' alone,
/// which a run started with buying off does not have: a preset named for it never reached its perks.)
func perksAskedBy() -> String { driver.presetAsked ?? options.upgrades ?? "auto" }

/// At the main menu, after the cards and before a battle is started: its perks. True when the game was
/// taken anywhere, so that the main menu is looked at again. As with the cards, a battle is started
/// whatever comes of it.
func preparePerks(dissonant kind: String?) -> Bool {
    guard !observeOnly, !stopRequested else { return false }
    let (preset, moved) = perksPreset(dissonant: kind)
    guard let preset = preset, preset.perks != nil else { return moved }
    let result = setPerks(of: preset)
    perksRefused.withLock { $0 = result?.done == true ? nil : ($0 ?? PerksRefusal(preset: preset.name)).failed(preset.name) }
    return true
}

/// A preset whose perks could not all be set: a battle that would be started by RETRY is not taken by the main
/// menu again and again for them. The battle after a try that failed goes by RETRY; the one after that is tried
/// again, and after three tries running that failed it is left for the rest of the run.
///
/// (Until 2026-12-27 one try was all: a single look of the box that went unread, and every battle to the
/// process's end went by RETRY on whatever perks the game had.)
struct PerksRefusal: Equatable, Sendable {
    var preset: String
    var failures = 0
    /// The battle that comes next is left to RETRY.
    var restNext = false
    static let most = 3

    func failed(_ name: String) -> PerksRefusal {
        PerksRefusal(preset: name, failures: (name == preset ? failures : 0) + 1, restNext: true)
    }

    /// Whether the check before RETRY is passed over for a preset, this once. Asking spends the rest.
    mutating func holdsBack(_ name: String) -> Bool {
        guard name == preset else { return false }
        if failures >= PerksRefusal.most { return true }
        defer { restNext = false }
        return restNext
    }
}

let perksRefused = Mutex<PerksRefusal?>(nil)

/// Whether RETRY would start a battle on other perks than its preset has. The export says what the game
/// has here: it was written during the battle that has just ended, which had them as they still are.
func perksDiffer(_ export: GameExport?, presets: [String: UpgradePreset], asked: String, catalog: PerkCatalog) -> Bool {
    guard let export = export, let now = export.perkChoices,
          let preset = choosePreset(asked, from: presets, cardPreset: export.cardPreset, kind: .usual).preset, let set = preset.perks,
          !perkChanges(wanted: set, now: now, catalog: catalog).none else { return false }
    // (Asked last, and only where they do differ: the asking is what lets the next battle be tried again.)
    return !perksRefused.withLock { $0?.holdsBack(preset.name) ?? false }
}

/// The same for the battle in hand, from the files.
func perksDifferNow() -> Bool {
    // (A test's game: the player's own files are not read by one.)
    guard scriptedGame == nil, let presets = try? loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()), presets.values.contains(where: { $0.perks != nil }),
          let catalog = try? loadPerkCatalog() else { return false }
    return perksDiffer(findGameExport().flatMap(readGameExport), presets: presets, asked: perksAskedBy(), catalog: catalog)
}

/// --perks-set PRESET: sets an upgrade preset's perks in the game, and ends: no battle is started.
func perksSetOnce(_ name: String) -> Never {
    guard AXIsProcessTrusted() else { fail("--perks-set taps in the game, which needs Accessibility permission for the app this runs from.") }
    guard setWindowLocation != nil else { fail("--perks-set cannot click in the background on this Mac.") }
    let presets: [String: UpgradePreset]
    do { presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()) } catch { fail("--perks-set: \(error)") }
    guard let preset = presets.values.first(where: { presetNameKey($0.name) == presetNameKey(name) }) else {
        fail("--perks-set: there is no upgrade preset called \(name) (there are: \(presets.keys.sorted().joined(separator: ", ")))")
    }
    guard preset.perks != nil else { fail("--perks-set: the preset \(preset.name) says nothing of perks (\"perks\" in upgrade-presets.json). Nothing was changed.") }
    clickMode = .background
    let home = goToHomeTab(.battle)
    // (A battle left for the main menu has RESUME BATTLE there: its perks cannot be changed.)
    guard let seen = home.look, battleButton(in: seen.words) != nil else {
        fail("--perks-set: the main menu with no battle in hand was not reached" + (home.why.map { ": \($0)" } ?? "") + ". Nothing was changed.")
    }
    exit(setPerks(of: preset)?.done == true ? 0 : 1)
}
