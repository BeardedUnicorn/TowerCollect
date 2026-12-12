// Tournaments: a battle of one is told from a battle of a tier, has no perks, and has heat. The
// bar at the top of the screen is the heat's, and the modal a tap on it opens says what the heat
// is: both are read and recorded.

import CoreGraphics
import Foundation

// MARK: - Telling a tournament
//
// A tournament's Tier / Wave tile writes its league as a tier with a plus, "Tier 5+", with a
// trophy before it that the recogniser now and then reads as a letter ("g Tier 5+"). The modal's
// title does not: it says "Tier 5 - Wave 753" there as on a battle of Tier 5 (the runs of
// 2026-12-04 21:42 and 22:27, Gold league). The bar at the top is drawn in flames instead of
// purple, but behind the modal it is too dark to be told by its colour (measured on the kept
// pictures), and the export has no field that says a battle under way is a tournament.

/// The league a tile's word writes as a tier with a plus ("Tier 5+" gives "5+"), or nil.
func tournamentTier(_ text: String) -> String? {
    firstMatch(#"Tier\s*(\d+)\s*\+\s*$"#, in: text.trimmingCharacters(in: .whitespaces)).map { "\($0[1])+" }
}

/// The league among a look's words, when one of them is written so.
func tournamentTier(in words: [Word]) -> String? { words.lazy.compactMap { tournamentTier($0.text) }.first }

/// The bar's second number in a tournament: the wave the heat next steps up at. It is followed
/// as the perk bar is, by its second number alone. Its first number is not always the wave ("2 /
/// 20" at wave 10, "111 / 150" at wave 120, the run of 2026-12-04 21:42), so it is not held to the
/// title's wave. A new number is believed once it has been read twice.
struct HeatBarWatch: Sendable, Equatable {
    var next: Int? = nil
    var unsettled: Int? = nil

    var wantsAnotherRead: Bool { unsettled != nil }

    /// A read of the bar's second number. Gives the step it settles: from the number before (nil
    /// for the battle's first read) to this one. A lower number read twice puts a misread right
    /// and is no step: the heat only goes up.
    mutating func saw(_ number: Int) -> (before: Int?, next: Int)? {
        guard number != next else { unsettled = nil; return nil }
        guard unsettled == number else { unsettled = number; return nil }
        let before = next
        next = number
        unsettled = nil
        if let before = before, number < before { return nil }
        return (before, number)
    }
}

/// What the driver knows of a tournament battle.
struct TournamentWatch: Sendable {
    /// The league as the tile writes it ("5+"), once the battle is known to be a tournament.
    var tier: String? = nil
    var by: String? = nil
    var heat = HeatBarWatch()
    /// The heat modal is to be read: once when the battle is known to be a tournament (both
    /// tabs), and at each step of the heat (the Heat tab).
    var heatDue = false
    var overheatRead = false
    /// The Heat tab's rows as last read: what a step changed is said against them.
    var lastHeat: [HeatRow] = []
    /// Set when the modal would not open or close: it is not opened again this run.
    var heatGivenUp = false

    var isTournament: Bool { tier != nil }

    mutating func newBattle() {
        let givenUp = heatGivenUp
        self = TournamentWatch()
        heatGivenUp = givenUp
    }
}

/// The battle is a tournament: said and recorded once, and its heat read (with --perk-list).
func markTournament(tier given: String?, by: String) {
    guard !driver.tournament.isTournament else { return }
    let tier = given ?? titleTierWave(lastPanelKey).tier.map { "\($0)+" } ?? "+"
    driver.tournament.tier = tier
    driver.tournament.by = by
    driver.tournament.heatDue = true
    // No perk is taken in a tournament: nothing the perk bar said is followed up.
    driver.perks.listDue = false
    driver.perks.choiceDue = false
    var fields: [String: Any] = ["tier": tier, "by": by]
    if let wave = driver.wave { fields["wave"] = wave }
    recordEvent("tournament", fields)
    print(timePrefix(stamp()) + paint("🏆 a tournament battle (Tier \(tier), seen by its \(by)): there are no perks; the bar at the top is the heat's"
        + (options.perkList ? ", and the heat is read from the modal it opens." : ". (--perk-list reads the heat itself.)"), .bold, .cyan))
}

/// A look the driver made: a tile that says "Tier 5+", or the heat modal, makes the battle a tournament.
func noteBattleKind(_ seen: Look) {
    guard !driver.tournament.isTournament else { return }
    if seen.popUp?.popUp.name == tournamentHeatPopUp { markTournament(tier: nil, by: "heat modal"); return }
    guard !seen.modalOpen, let tier = tournamentTier(in: seen.words) else { return }
    markTournament(tier: tier, by: "tile")
}

/// A new wave's read of the bar, in a tournament: a step of the heat is recorded (`heatBar`), and
/// makes the heat modal due.
func watchHeatBar(_ words: [Word], wave: Int) {
    guard let bar = perkBar(in: words), let step = driver.tournament.heat.saw(bar.next) else { return }
    var fields: [String: Any] = ["wave": wave, "shows": bar.wave, "next": step.next]
    if let before = step.before { fields["before"] = before } else { fields["start"] = true }
    recordEvent("heatBar", fields)
    guard step.before != nil else { return }
    driver.tournament.heatDue = true
    print(timePrefix(stamp()) + paint("🔥 the heat stepped up at wave \(wave): the next step is at wave \(step.next).", .bold, .cyan))
}

/// Whether the heat modal should be read now (--perk-list).
func heatReadDue() -> Bool {
    options.perkList && driver.tournament.isTournament && driver.tournament.heatDue && !driver.tournament.heatGivenUp
}

// MARK: - The conditions' names

/// The battle conditions' names as the game writes them (battle-conditions.json, written from
/// TheTowerSDK by names.ts). A row of the heat modal is folded onto the nearest by its letters.
struct BattleConditionCatalog: Sendable {
    var names: [String]
    private var letters: [String]

    init(names: [String]) {
        self.names = names
        letters = names.map { PerkText($0).letters }
    }

    /// The condition a text names, by its letters (as perks are matched), or nil when none is
    /// near enough or two are as near.
    func match(_ text: String) -> String? {
        let read = PerkText(text).letters
        guard read.count >= 3 else { return nil }
        var best: (name: String, distance: Int)? = nil, tied = false
        for (name, letters) in zip(names, letters) {
            let distance = editDistance(read, letters)
            guard distance <= PerkCatalog.allowance(letters.count) else { continue }
            if let now = best, distance >= now.distance { tied = tied || distance == now.distance; continue }
            best = (name, distance)
            tied = false
        }
        return tied ? nil : best?.name
    }
}

var battleConditionsPath: String { "\(packageFolder?.path ?? ".")/battle-conditions.json" }

func parseBattleConditions(_ data: Data) throws -> BattleConditionCatalog {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let names = root["conditions"] as? [String] else {
        throw PerkError("battle-conditions.json is not the JSON names.ts writes")
    }
    return BattleConditionCatalog(names: names)
}

/// The catalog, loaded once. Without it (no battle-conditions.json) the heat is recorded as read.
let battleConditions: BattleConditionCatalog = {
    guard let data = FileManager.default.contents(atPath: battleConditionsPath) else {
        if options.stats || options.heatRead != nil {
            print(timePrefix(stamp()) + warning("\(battleConditionsPath) is missing (./capture writes it from TheTowerSDK: pnpm install is needed). A tournament's heat is recorded as it is read."))
        }
        return BattleConditionCatalog(names: [])
    }
    do { return try parseBattleConditions(data) } catch {
        print(timePrefix(stamp()) + warning("\(error). A tournament's heat is recorded as it is read."))
        return BattleConditionCatalog(names: [])
    }
}()

// MARK: - The heat modal
//
// As the runs of 2026-12-04 kept it (21:42, perks-…22-13-37-088.png; 22:27, perks-…22-27-40-985.png),
// 1284 by 1902 with the window's own title bar, in Vision's terms (the top is 1):
//
// - its title, "TOURNAMENT HEAT" on the Heat tab and "OVERHEAT" on the Overheat tab, 0.869 up,
//   with its X 0.827 across on the same line and an (i) at the left, which is never tapped;
// - the tabs "Heat" (0.333 across) and "Overheat" (0.673 across), 0.731 up;
// - on Heat, the bar again ("752 / 800", 0.670 up), then a row for each condition: its name at
//   the left and "Level 50" at the right (0.78 across) on one line, and under them a line or two
//   that says what it does ("Knockback force applied to enemies is reduced to / 50.0%");
// - on Overheat, the same rows with "Wave 1" at the right: the wave each condition starts at.
//
// The modal opens on the tab it was last left on.

enum HeatTab: String, Sendable { case heat, overheat }

/// One condition of the modal, as read.
struct HeatRow: Sendable, Equatable {
    /// The catalog's name, or the text as read when it names none.
    var name: String
    var raw: String
    var matched: Bool
    /// The level (Heat) or the wave it starts at (Overheat), when it was read.
    var value: Int?
    /// What it does, as the modal writes it.
    var text: String

    func object(_ tab: HeatTab) -> [String: Any] {
        var object: [String: Any] = ["name": name, "text": text]
        if let value = value { object[tab == .heat ? "level" : "wave"] = value }
        if raw != name { object["raw"] = raw }
        if !matched { object["unmatched"] = true }
        return object
    }
}

/// The tab of the heat modal a look's words show, by its title. Nil when the modal is not open.
func heatTab(in words: [Word]) -> HeatTab? {
    guard let popUp = knownPopUps.first(where: { $0.name == tournamentHeatPopUp }), let title = popUp.title(in: words) else { return nil }
    return firstMatch(#"^OVERHEAT$"#, in: title.text.trimmingCharacters(in: .whitespaces)) != nil ? .overheat : .heat
}

/// Where the modal's list ends at the bottom (its frame is 0.148 up): words under it are the
/// battle screen's, dimmed behind it.
private let heatListBottom: CGFloat = 0.15

/// One tab of the heat modal, read from a look's words.
struct HeatTabRead: Sendable, Equatable {
    var tab: HeatTab
    /// The Heat tab's own bar ("752 / 800"), when it was read.
    var bar: PerkBar?
    var rows: [HeatRow]

    init?(_ words: [Word], catalog: BattleConditionCatalog) {
        guard let tab = heatTab(in: words) else { return nil }
        self.init(words, tab: tab, catalog: catalog)
    }

    init(_ words: [Word], tab: HeatTab, catalog: BattleConditionCatalog) {
        self.tab = tab
        // Under the tabs, and inside the modal.
        let tabs = words.filter { firstMatch(#"^(Heat|Overheat)$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && $0.box.midY < 0.8 }
        let top = (tabs.map(\.box.midY).max() ?? 0.75) - 0.02
        var list = words.filter { $0.box.midY < top && $0.box.midY > heatListBottom && $0.box.midX > 0.12 && $0.box.midX < 0.9 }
        bar = list.lazy.filter { abs($0.box.midX - 0.5) < 0.12 }.compactMap { perkBar(text: $0.text) }.first
        list.removeAll { perkBar(text: $0.text) != nil && abs($0.box.midX - 0.5) < 0.12 }
        let pattern = tab == .heat ? #"^Level\s*(\d+)$"# : #"^Wave\s*(\d+)$"#
        // A line begins a row when it has the level (or wave) at its right, or names a condition.
        var rows: [HeatRow] = []
        var description: [String] = []
        func finish() {
            guard !rows.isEmpty else { description = []; return }
            rows[rows.count - 1].text = description.joined(separator: " ")
            description = []
        }
        for line in groupIntoRows(list) {
            let value = line.first { $0.box.midX > 0.62 && firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
            let left = line.filter { $0.box.minX < (value?.box.minX ?? 2) }.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            let named = catalog.match(left)
            if value != nil || named != nil {
                finish()
                let number = value.flatMap { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) }.flatMap { Int($0[1]) }
                rows.append(HeatRow(name: named ?? left, raw: left, matched: named != nil, value: number, text: ""))
            } else {
                description.append(line.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " "))
            }
        }
        finish()
        self.rows = rows
    }

    /// Whether the list may go on past what the modal shows: a word stands low in it.
    static func mayGoOn(_ words: [Word]) -> Bool {
        words.contains { $0.box.midY > heatListBottom && $0.box.midY < 0.22 && $0.box.midX > 0.12 && $0.box.midX < 0.9 }
    }
}

/// What a read of the Heat tab has that the last did not: a condition new to it, or one at
/// another level, with the level it had.
func heatChanges(_ now: [HeatRow], since before: [HeatRow]) -> [(row: HeatRow, was: Int?)] {
    now.compactMap { row in
        guard let had = before.first(where: { $0.name == row.name }) else { return (row, nil) }
        return had.value == row.value ? nil : (row, had.value)
    }
}

/// How a read of the heat is said: what changed, or all of it on a battle's first read.
func heatText(_ rows: [HeatRow], changed: [(row: HeatRow, was: Int?)], first: Bool) -> String {
    func level(_ value: Int?) -> String { value.map(String.init) ?? "?" }
    let shown = first ? rows.map { ($0, nil as Int?) } : changed
    guard !shown.isEmpty else { return "no change" }
    return shown.map { "\($0.0.name) " + ($0.1.map { "\(level($0)) → " } ?? "") + level($0.0.value) }.joined(separator: "; ")
}

/// The fields of a `tournamentHeat` event.
func heatFields(heat: HeatTabRead?, overheat: HeatTabRead?, changed: [(row: HeatRow, was: Int?)], wave: Int?, files: [String], closedBy: String?) -> [String: Any] {
    var fields: [String: Any] = ["tabs": [heat.map { _ in "heat" }, overheat.map { _ in "overheat" }].compactMap { $0 }, "files": files]
    if let wave = wave { fields["wave"] = wave }
    if let heat = heat {
        fields["heat"] = heat.rows.map { $0.object(.heat) }
        if let bar = heat.bar { fields["bar"] = ["shows": bar.wave, "next": bar.next] }
        fields["changed"] = changed.map { entry -> [String: Any] in
            var object: [String: Any] = ["name": entry.row.name]
            if let level = entry.row.value { object["level"] = level }
            if let was = entry.was { object["was"] = was }
            return object
        }
    }
    if let overheat = overheat { fields["overheat"] = overheat.rows.map { $0.object(.overheat) } }
    if let closedBy = closedBy { fields["closedBy"] = closedBy } else { fields["closed"] = false }
    return fields
}

/// How far the list is dragged for more rows, and from where.
private let heatListDrag = (across: 0.5, from: 0.78, to: 0.45)

/// The heat modal is open (`opened`): reads the tab it shows when that is wanted (the Heat tab
/// always, the Overheat tab when `overheatToo`), then the other when it is wanted, keeps a picture
/// of each, closes it by its X, and records what it read (`tournamentHeat`). It is left on the tab
/// read last, not switched back: it opens where it was left, and the next read starts from there
/// (a third tap on a tab, back to Heat, was one more than any read needs). `back` says a look shows
/// the screen it was opened from. Nothing in it is tapped but its tabs and its X; never its (i).
/// True when it closed.
@discardableResult
func readHeatModal(_ opened: Look, overheatToo: Bool, back: (Look) -> Bool) -> Bool {
    let catalog = battleConditions
    let stampName = captureStamp().name
    var files: [String] = []
    var now = opened
    func keep(_ seen: Look, _ tab: HeatTab) {
        let base = "\(tab.rawValue)-\(stampName)"
        let file = base + (files.contains { $0.hasPrefix(base) } ? "-\(files.filter { $0.hasPrefix(base) }.count + 1)" : "") + ".png"
        if keepPicture(seen.image, to: "\(outDir)/\(file)") { files.append(file) }
    }
    /// Reads the tab a look shows, dragging the list for rows past its end, and back.
    func readTab(_ seen: Look) -> HeatTabRead? {
        guard var read = HeatTabRead(seen.words, catalog: catalog) else { return nil }
        keep(seen, read.tab)
        now = seen
        var drags = 0
        while drags < 4, HeatTabRead.mayGoOn(now.words), !stopRequested {
            drag(from: pointIn(now.window, fx: heatListDrag.across, fy: heatListDrag.from), to: pointIn(now.window, fx: heatListDrag.across, fy: heatListDrag.to))
            drags += 1
            guard let more = look(), let next = HeatTabRead(more.words, catalog: catalog), next.tab == read.tab else { break }
            now = more
            let added = next.rows.filter { row in !read.rows.contains { $0.name == row.name } }
            guard !added.isEmpty else { break }
            read.rows += added
            keep(more, read.tab)
        }
        for _ in 0..<drags where !stopRequested {
            drag(from: pointIn(now.window, fx: heatListDrag.across, fy: heatListDrag.to), to: pointIn(now.window, fx: heatListDrag.across, fy: heatListDrag.from))
        }
        if drags > 0, let settled = look() { now = settled }
        return read
    }
    /// Brings up a tab by its word, or where it stands. The look that shows it, or nil.
    func show(_ tab: HeatTab) -> Look? {
        if heatTab(in: now.words) == tab { return now }
        let word = now.word(tab == .heat ? #"^Heat$"# : #"^Overheat$"#, where: { $0.box.midY < 0.8 && $0.box.midY > 0.6 })
        tap(word.map { now.point($0) } ?? pointIn(now.window, fx: tab == .heat ? 0.333 : 0.673, fy: 0.269), wait: 0.5)
        for attempt in 0..<3 where !stopRequested {
            if attempt > 0 { pause(0.3) }
            guard let seen = look() else { continue }
            now = seen
            if heatTab(in: seen.words) == tab { return seen }
        }
        return nil
    }
    var heat: HeatTabRead? = nil, overheat: HeatTabRead? = nil
    switch heatTab(in: now.words) {
    case .overheat?: if overheatToo { overheat = readTab(now) }
    case .heat?: heat = readTab(now)
    case nil: break
    }
    if overheatToo, overheat == nil, !stopRequested, let seen = show(.overheat) { overheat = readTab(seen) }
    if heat == nil, !stopRequested, let seen = show(.heat) { heat = readTab(seen) }
    // Closed by its X, where the title says it is.
    var closedBy: String? = back(now) ? "it was not in the way" : nil
    for _ in 0..<3 where closedBy == nil && !stopRequested {
        guard let close = now.popUpClose else { break }
        tap(close, wait: 0.6)
        guard let after = look() else { continue }
        now = after
        if back(after) { closedBy = "the modal's X" }
    }
    let first = driver.tournament.lastHeat.isEmpty
    let changed = heat.map { heatChanges($0.rows, since: driver.tournament.lastHeat) } ?? []
    recordEvent("tournamentHeat", heatFields(heat: heat, overheat: overheat, changed: changed, wave: driver.wave, files: files, closedBy: closedBy))
    if let heat = heat {
        if !heat.rows.isEmpty { driver.tournament.lastHeat = heat.rows }
        driver.tournament.heatDue = false
        print(timePrefix(stamp()) + paint("🔥 heat at wave \(driver.wave.map(String.init) ?? "?"): " + heatText(heat.rows, changed: changed, first: first), .bold, .cyan)
              + paint(files.isEmpty ? "" : "  (\(files.joined(separator: ", ")))", .dim))
    }
    if let overheat = overheat {
        driver.tournament.overheatRead = true
        print(timePrefix(stamp()) + paint("🔥 overheat: " + (overheat.rows.isEmpty ? "nothing read" : overheat.rows.map { "\($0.name) (wave \($0.value.map(String.init) ?? "?"))" }.joined(separator: "; ")), .bold, .cyan))
    }
    if heat == nil, overheat == nil {
        driver.tournament.heatGivenUp = true
        print(timePrefix(stamp()) + warning("tournament heat: the modal was open but no tab of it could be read" + (files.first.map { " (kept as \($0))" } ?? "") + ". It is not opened again this run."))
    }
    if closedBy == nil {
        driver.tournament.heatGivenUp = true
        sawScreen(now.screen, image: now.image)
        print(timePrefix(stamp()) + warning("tournament heat: the modal would not close. It is left as it is and not opened again this run."))
    }
    return closedBy != nil
}

/// --perk-list in a tournament, from home: `seen` is the bare battle screen, with the game
/// running. The bar is tapped, which opens the heat, and the heat is read and closed.
func readHeat(from seen: Look, back: (Look) -> Bool) {
    let clock = TimedScope("heat read"); defer { clock.end() }
    tap(perkBarPoint(seen), wait: 0.7)
    guard !stopRequested, let opened = look() else { return }
    if opened.popUp?.popUp.name == tournamentHeatPopUp {
        readHeatModal(opened, overheatToo: !driver.tournament.overheatRead, back: back)
        return
    }
    // Something else: kept, closed if it is a pop-up the tool knows, and not tried again this run.
    let file = "heat-\(captureStamp().name).png"
    let kept = keepPicture(opened.image, to: "\(outDir)/\(file)")
    if !back(opened), let close = opened.popUpClose { tap(close, wait: 0.6) }
    driver.tournament.heatGivenUp = true
    var fields: [String: Any] = ["screen": opened.screen.name, "opened": false]
    if let wave = driver.wave { fields["wave"] = wave }
    if kept { fields["file"] = file }
    recordEvent("tournamentHeat", fields)
    print(timePrefix(stamp()) + warning("tournament heat: the tap on the bar opened \(opened.screen.name), not the heat" + (kept ? " (kept as \(file))" : "") + ". It is not tried again this run."))
}

// MARK: - By hand

/// --heat-read <picture|folder>: what a kept picture of the heat modal shows, as the driver reads it.
func readHeatPicture(_ path: String) {
    var isFolder: ObjCBool = false
    let files: [String]
    if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
        files = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter {
            $0.hasSuffix(".png") && ["heat-", "overheat-", "perks-", "unknown-"].contains(where: $0.hasPrefix)
        }.sorted().map { "\(path)/\($0)" }
    } else {
        files = [path]
    }
    var shown = 0
    for file in files {
        guard let image = loadImage(file) else { print("\(file): could not be read"); continue }
        let words = recognise(image)
        guard let read = HeatTabRead(words, catalog: battleConditions) else {
            if files.count == 1 { print("\((file as NSString).lastPathComponent): not the heat modal (the screen is \(classify(words).name))") }
            continue
        }
        shown += 1
        print(paint("\((file as NSString).lastPathComponent): the \(read.tab == .heat ? "Heat" : "Overheat") tab", .bold)
              + (read.bar.map { "   bar \($0.wave) / \($0.next)" } ?? ""))
        let modal = Look(window: GameWindow(id: 0, bounds: CGRect(x: 0, y: 0, width: image.width, height: image.height), pid: 0), image: image, words: words)
        if let close = modal.popUpClose { print(String(format: "  its X at %.3f across, %.3f down", close.x / CGFloat(image.width), close.y / CGFloat(image.height))) }
        for row in read.rows {
            print("  \(row.name)" + (row.value.map { read.tab == .heat ? "   level \($0)" : "   wave \($0)" } ?? "   (no figure read)")
                  + (row.raw != row.name ? paint("   read as: \(row.raw)", .dim) : "") + (row.matched ? "" : paint("   (no condition of the catalog)", .yellow)))
            if !row.text.isEmpty { print(paint("      \(row.text)", .dim)) }
        }
        if HeatTabRead.mayGoOn(words) { print(paint("  the list may go on below: the tool drags it for more", .dim)) }
    }
    if files.count > 1 { print("\(shown) of \(files.count) pictures show the heat modal.") }
}

// MARK: - Entering a tournament, and leaving its box

/// Whether this build knows the main menu's way into a tournament: its button, its screen, the
/// free ticket and the price of another. It does not yet: those screens are learned from pictures of
/// them first, taken with the player watching (README, "Tournaments"). Until then a tournament asked
/// for is said not to be possible, and nothing is tapped for it: no ticket used, nothing bought.
let tournamentEntryKnown = false

/// From the main menu, into a tournament: the free ticket, or one bought for at most `ticketGems`
/// gems. Refused, tapping nothing, while the screens are not known (`tournamentEntryKnown`).
func enterTournament(ticketGems: Int) -> DriverOutcome {
    guard tournamentEntryKnown else {
        return .failed("entering a tournament from the main menu is not known to this build yet: its screens are learned from pictures of them first. No ticket was used and nothing was bought")
    }
    return .failed("entering a tournament is not built")
}

/// Closes a tournament's end box by its OK, for the main menu. True at the main menu. (Only when the
/// run goes on: a run that stops leaves the box for the player, as it always has.)
func closeTournamentBox() -> Bool {
    for _ in 0..<8 where !stopRequested {
        guard let seen = look() else { pause(0.5); continue }
        if seen.screen == .mainMenu { return true }
        // ROUND STATS left open over the box hides its OK.
        if closePopUp(seen) { continue }
        guard let ok = tournamentBoxOK(in: seen.words) else { pause(0.5); continue }
        tap(seen.point(ok), wait: 1.5)
    }
    return false
}

/// The farm the battle in hand is: its tier (the title's), and its Dissonant tab. Nil in a tournament.
func farmInHand() -> Driver.Farm? {
    guard !driver.tournament.isTournament else { return nil }
    let tier = firstMatch(#"Tier\s*(\d+)"#, in: lastPanelKey ?? "").flatMap { Int($0[1]) }
    return Driver.Farm(tier: tier, dissonant: options.dissonant)
}
