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
    // The tournaments' own upgrade preset, where one says it is (choosePreset): chosen now, not at
    // the next export, which a tournament of fifteen minutes cannot wait five for.
    if let state = driver.upgrades { state.choose(from: state.exportPath.flatMap(readGameExport)) }
    print(timePrefix(stamp()) + paint("🏆 A tournament battle (Tier \(tier), seen by its \(by)): there are no perks; the bar at the top is the heat's"
        + (options.perkList ? ", and the heat is read from the modal it opens." : ". (The heat itself is not read: reading the perk list is off.)"), .bold, .cyan))
}

/// A look the driver made: a tile that says "Tier 5+", or the heat modal, makes the battle a tournament.
func noteBattleKind(_ seen: Look) {
    guard !driver.tournament.isTournament else { return }
    // (The heat shown before the battle, with the BATTLE that starts it: none is under way yet.)
    guard tournamentStartButton(in: seen.words) == nil else { return }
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
    print(timePrefix(stamp()) + paint("🔥 The heat stepped up at wave \(wave): the next step is at wave \(step.next).", .bold, .cyan))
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
    /// How many waves apart the bosses come, by the tier; empty in a file written before 2026-12-26.
    var bossSpacing: [Int]
    private var letters: [String]

    init(names: [String], bossSpacing: [Int] = []) {
        self.names = names
        self.bossSpacing = bossSpacing
        letters = names.map { PerkText($0).letters }
    }

    /// How many waves apart a tier's bosses come. Nil where the file does not say.
    func bossesEvery(tier: Int) -> Int? {
        guard tier > 0, tier < bossSpacing.count, bossSpacing[tier] > 0 else { return nil }
        return bossSpacing[tier]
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
        throw PerkError("The list of battle conditions is not in the form the capture knows")
    }
    return BattleConditionCatalog(names: names, bossSpacing: root["bossSpacing"] as? [Int] ?? [])
}

/// The catalog, loaded once. Without it (no battle-conditions.json) the heat is recorded as read.
let battleConditions: BattleConditionCatalog = {
    guard let data = FileManager.default.contents(atPath: battleConditionsPath) else {
        if options.stats || options.heatRead != nil {
            print(timePrefix(stamp()) + warning("The list of battle conditions is missing on the Mac (it is written from TheTowerSDK when a capture is started). A tournament's heat is recorded as it is read."))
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
        tap(word.map { now.point($0) } ?? pointIn(now.window, fx: tab == .heat ? 0.333 : 0.673, fy: 0.269), wait: 0.5, purpose: .info)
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
        tap(close, wait: 0.6, purpose: .close)
        guard let after = look() else { continue }
        now = after
        if back(after) { closedBy = "the modal's X" }
    }
    let first = driver.tournament.lastHeat.isEmpty
    let changed = heat.map { heatChanges($0.rows, since: driver.tournament.lastHeat) } ?? []
    recordEvent("tournamentHeat", heatFields(heat: heat, overheat: overheat, changed: changed, wave: driver.waveNow, files: files, closedBy: closedBy))
    if let heat = heat {
        if !heat.rows.isEmpty { driver.tournament.lastHeat = heat.rows }
        driver.tournament.heatDue = false
        print(timePrefix(stamp()) + paint("🔥 Heat at wave \(driver.waveNow.map(String.init) ?? "?"): " + heatText(heat.rows, changed: changed, first: first), .bold, .cyan)
              + paint(files.isEmpty ? "" : "  (\(files.count) picture\(files.count == 1 ? "" : "s") kept)", .dim))
    }
    if let overheat = overheat {
        driver.tournament.overheatRead = true
        print(timePrefix(stamp()) + paint("🔥 Overheat: " + (overheat.rows.isEmpty ? "nothing read" : overheat.rows.map { "\($0.name) (wave \($0.value.map(String.init) ?? "?"))" }.joined(separator: "; ")), .bold, .cyan))
    }
    if heat == nil, overheat == nil {
        driver.tournament.heatGivenUp = true
        print(timePrefix(stamp()) + warning("The heat modal was open but no tab of it could be read" + (files.isEmpty ? "" : " (a picture was kept)") + ". It is not opened again this run."))
    }
    if closedBy == nil {
        driver.tournament.heatGivenUp = true
        sawScreen(now.screen, image: now.image)
        print(timePrefix(stamp()) + warning("The heat modal would not close. It is left as it is and not opened again this run."))
    }
    return closedBy != nil
}

/// --perk-list in a tournament, from home: `seen` is the bare battle screen, with the game
/// running. The bar is tapped, which opens the heat, and the heat is read and closed.
func readHeat(from seen: Look, back: (Look) -> Bool) {
    let clock = TimedScope("heat read"); defer { clock.end() }
    tap(perkBarPoint(seen), wait: 0.7, purpose: .info)
    guard !stopRequested, let opened = look() else { return }
    if opened.popUp?.popUp.name == tournamentHeatPopUp {
        readHeatModal(opened, overheatToo: !driver.tournament.overheatRead, back: back)
        return
    }
    // Something else: kept, closed if it is a pop-up the tool knows, and not tried again this run.
    let file = "heat-\(captureStamp().name).png"
    let kept = keepPicture(opened.image, to: "\(outDir)/\(file)")
    if !back(opened), let close = opened.popUpClose { tap(close, wait: 0.6, purpose: .close) }
    driver.tournament.heatGivenUp = true
    var fields: [String: Any] = ["screen": opened.screen.name, "opened": false]
    if let wave = driver.waveNow { fields["wave"] = wave }
    if kept { fields["file"] = file }
    recordEvent("tournamentHeat", fields)
    print(timePrefix(stamp()) + warning("The tap on the bar opened \(opened.screen.name), not the heat" + (kept ? " (a picture was kept)" : "") + ". It is not tried again this run."))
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

/// Whether this build knows the main menu's way into a tournament. It does: the screens were
/// learned on 2026-12-12 with the player watching (Tests/Fixtures/main-menu-tournament-open.png,
/// tournament-menu-no-ticket.png, tournament-buy-ticket.png), and a ticket bought for 20 gems
/// entered the battle at once, with no box after it.
let tournamentEntryKnown = true

// As the screens were kept on 2026-12-12, 1284 by 1902 with the window's own title bar, in
// Vision's terms (the top is 1):
//
// - the main menu: a trophy at the top left, with "OPEN" under it (0.087 across, 0.769 up) while a
//   tournament takes entries (0.690 up with a CLAIM tile over it, 2026-12-15); the trophy itself is a fifteenth of the window above the word. The
//   gems held are at the top, 0.433 across and 0.940 up, on every menu screen;
// - the tournament's screen: "TOURNAMENT" at the top left (0.900 up, where the main menu says
//   "BATTLE"), the league ("Gold League"), the board, the prizes, BATTLE low in the middle (0.189
//   up), "Time left to join: 13m 20s" under it, and "Tap To Return To Game" at the foot (0.048 up);
// - the first visit to each tournament: before its screen, the free ticket is given, "1 TICKET"
//   (0.504 across, 0.387 up) over a CLAIM (0.497 across, 0.134 up), with a SKIP at the top right
//   that is never tapped (2026-12-15, Tests/Fixtures/tournament-ticket-claim.png);
// - with a ticket in hand, BATTLE starts the battle, or first shows the tournament's heat
//   ("TOURNAMENT HEAT", as in a battle, but with no bar) with a second BATTLE under the box, the
//   ticket on it (0.52 across, 0.067 up; Tests/Fixtures/tournament-heat-before-battle.png). On
//   2026-12-15 the first press showed the heat, which was closed by its X, and the next press
//   started the battle at once: the second BATTLE has not been tapped in the game yet;
// - with no ticket, BATTLE opens "Buy Ticket" (0.635 up) with Cancel (0.362 across, 0.359 up) and
//   the price beside a gem (0.633 across): 20 on the day's second extra ticket. Its price is tapped
//   to buy, and the battle starts at once;
// - the first extra ticket has a play button in the price's place, and no word on it (0.643 across,
//   0.361 up; 2026-12-16 14:35, Tests/Fixtures/tournament-ticket-play.png). It is the ticket an advert
//   pays for, and free with the Disable Ads pack (the game's notes of 2024-07-15), which the player
//   has: pressed, it gives the ticket. The "1 TICKET" screen with its CLAIM comes next, then the
//   tournament's own, and its BATTLE started the battle at once (2026-12-16 15:01, no advert).

private func tournamentWord(_ pattern: String, in words: [Word], where test: (Word) -> Bool = { _ in true }) -> Word? {
    words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && test($0) }
}

/// The main menu's "OPEN" under the trophy: a tournament takes entries. (Its other states, a time
/// to the next, are not known yet: anything but OPEN is taken as closed.)
///
/// The column at the left moves down when gems are to be claimed, for the CLAIM tile at its top:
/// OPEN is then 0.690 up, not 0.769 (2026-12-15; it was looked for above 0.7 alone until then, and
/// a tournament that was open would have been said not to be). The highest in the column is the
/// trophy's: what stands under it is the event's and the season's.
func tournamentOpenWord(in words: [Word]) -> Word? {
    words.filter { $0.box.midX < 0.2 && $0.box.midY > 0.6 && firstMatch(#"(?i)^OPEN$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
        .max { $0.box.midY < $1.box.midY }
}

/// How far above "OPEN" the trophy is, as a fraction of the window's height.
let tournamentTrophyAbove: CGFloat = 0.068

/// The main menu holds a battle: its button says RESUME BATTLE, not BATTLE.
func battleInHand(_ words: [Word]) -> Bool {
    tournamentWord(#"(?i)^RESUME\s*BATTLE$"#, in: words) { $0.box.midY < 0.3 } != nil
}

/// Whether the words are of the tournament's own screen.
func isTournamentScreen(_ words: [Word]) -> Bool {
    tournamentWord(#"^TOURNAMENT$"#, in: words) { $0.box.midY > 0.85 && $0.box.midX < 0.4 } != nil
        && (tournamentWord(#"(?i)^Time\s*left\s*to\s*join"#, in: words) != nil || tournamentWord(#"(?i)^Tap\s*To\s*Return\s*To\s*Game$"#, in: words) != nil)
}

/// The CLAIM of the free ticket, when the words are of the screen a tournament gives it on. Both
/// its signs are wanted: the main menu and the missions have a CLAIM of their own.
func ticketClaimButton(in words: [Word]) -> Word? {
    guard tournamentWord(#"(?i)^\d+\s*TICKETS?$"#, in: words, where: { abs($0.box.midX - 0.5) < 0.15 && $0.box.midY > 0.25 && $0.box.midY < 0.6 }) != nil else { return nil }
    return tournamentWord(#"^CLAIM$"#, in: words) { abs($0.box.midX - 0.5) < 0.15 && $0.box.midY < 0.25 }
}

/// The BATTLE under the heat a tournament may show before its battle: the one that uses the ticket. The
/// heat opened in a battle, or from the tournament's screen, has none. (On 2026-12-15 the heat box
/// was taken for a battle under way: the entry was said to be made, and the ticket was not used.)
func tournamentStartButton(in words: [Word]) -> Word? {
    guard heatTab(in: words) != nil else { return nil }
    return tournamentWord(#"^BATTLE$"#, in: words) { $0.box.midY < 0.15 && abs($0.box.midX - 0.5) < 0.15 }
}

/// Whether a look shows the battle entered. Not by the heat box alone, which opens before one too.
func tournamentBattleShows(_ seen: Look) -> Bool {
    guard case .battle = seen.screen else { return false }
    return seen.popUp?.popUp.name != tournamentHeatPopUp
}

/// What takes a look at one of the tournament's own screens towards the main menu, where a start
/// begins (its cards are set from there): the ticket's CLAIM, the X of the heat shown before a
/// battle, the Cancel of a Buy Ticket box left open (as the run of 2026-12-16 14:35 left one), or
/// Tap To Return To Game.
func tournamentWayToMenu(_ seen: Look) -> (point: CGPoint, purpose: TapPurpose)? {
    if let claim = ticketClaimButton(in: seen.words) { return (seen.point(claim), .claim) }
    if tournamentStartButton(in: seen.words) != nil { return seen.popUpClose.map { ($0, .close) } }
    if let (cancel, _) = ticketBoxButtons(in: seen.words) { return (seen.point(cancel), .close) }
    guard isTournamentScreen(seen.words), let back = tournamentReturnButton(in: seen.words) else { return nil }
    return (seen.point(back), .menu)
}

/// The tournament screen's BATTLE, low in the middle.
func tournamentBattleButton(in words: [Word]) -> Word? {
    guard isTournamentScreen(words) else { return nil }
    return tournamentWord(#"^BATTLE$"#, in: words) { $0.box.midY < 0.3 && abs($0.box.midX - 0.5) < 0.15 }
}

/// "Tap To Return To Game", the tournament screen's way back to the main menu.
func tournamentReturnButton(in words: [Word]) -> Word? {
    tournamentWord(#"(?i)^Tap\s*To\s*Return\s*To\s*Game$"#, in: words)
}

/// "13m 20s" of "Time left to join: 13m 20s".
func tournamentTimeLeft(in words: [Word]) -> String? {
    words.lazy.compactMap { firstMatch(#"(?i)^Time\s*left\s*to\s*join\s*:?\s*(.+)$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }.first.map { $0[1] }
}

/// The league the tournament screen names ("Gold").
func tournamentScreenLeague(in words: [Word]) -> String? {
    words.lazy.compactMap { firstMatch(#"^(\w+)\s*League$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }.first.map { $0[1] }
}

/// The Buy Ticket box: its price in gems, the word to tap to buy, and its Cancel.
struct TicketBox: Sendable {
    var price: Int
    var buy: Word
    var cancel: Word
}

/// The Buy Ticket box's Cancel, and the words on the button beside it.
private func ticketBoxButtons(in words: [Word]) -> (cancel: Word, beside: [Word])? {
    guard let title = tournamentWord(#"(?i)^Buy\s*Ticket$"#, in: words),
          let cancel = tournamentWord(#"(?i)^Cancel$"#, in: words, where: { $0.box.midY < title.box.midY }) else { return nil }
    return (cancel, words.filter { abs($0.box.midY - cancel.box.midY) < 0.02 && $0.box.midX > cancel.box.midX + 0.1 })
}

/// The Buy Ticket box, when the words are of one whose price was read.
func ticketBox(in words: [Word]) -> TicketBox? {
    guard let (cancel, row) = ticketBoxButtons(in: words) else { return nil }
    guard let buy = row.first(where: { firstMatch(#"^\D{0,2}\s*\d+\s*\D{0,2}$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }),
          let m = firstMatch(#"(\d+)"#, in: buy.text), let price = Int(m[1]) else { return nil }
    return TicketBox(price: price, buy: buy, cancel: cancel)
}

/// The play button of the Buy Ticket box's free ticket: its middle and its frame's inside, in
/// fractions of the window from its top left.
enum TicketPlay {
    static let middle = (across: 0.643, down: 0.639)
    static let inside = (across: 0.624...0.661, down: 0.628...0.651)
    /// Where each line of the frame is looked for, out from the inside.
    static let reach = (across: 0.008, down: 0.006)
}

/// Whether the play button is drawn on the Buy Ticket box's right button: a square frame whole on its
/// four sides, with the triangle's wide end at the left of it. A price whose digits the recogniser
/// missed leaves the same words as the free ticket does, so the button is known by its own drawing
/// and never by there being no price. Measured on the two kept pictures: each side is 1.00 of its
/// length on the play button, and none is over 0.6 on "20" and its gem.
func ticketPlayShown(_ pixels: Pixels) -> Bool {
    let (w, h) = (Double(pixels.width), Double(pixels.height))
    let x0 = Int(TicketPlay.inside.across.lowerBound * w), x1 = Int(TicketPlay.inside.across.upperBound * w)
    let y0 = Int(TicketPlay.inside.down.lowerBound * h), y1 = Int(TicketPlay.inside.down.upperBound * h)
    let outX = Int(TicketPlay.reach.across * w), outY = Int(TicketPlay.reach.down * h)
    // (A test's picture may be one pixel.)
    guard x1 - x0 > 8, y1 - y0 > 8, x0 - outX >= 0, y0 - outY >= 0, x1 + outX < pixels.width, y1 + outY < pixels.height else { return false }
    func bright(_ x: Int, _ y: Int) -> Bool {
        let i = (y * pixels.width + x) * 4
        return pixels.data[i + 1] > 170 && pixels.data[i + 2] > 170
    }
    func share(row y: Int) -> Double { Double((x0..<x1).filter { bright($0, y) }.count) / Double(x1 - x0) }
    func share(column x: Int) -> Double { Double((y0..<y1).filter { bright(x, $0) }.count) / Double(y1 - y0) }
    guard ((y0 - outY)..<y0).contains(where: { share(row: $0) > 0.9 }), (y1..<(y1 + outY)).contains(where: { share(row: $0) > 0.9 }),
          ((x0 - outX)..<x0).contains(where: { share(column: $0) > 0.9 }), (x1..<(x1 + outX)).contains(where: { share(column: $0) > 0.9 }) else { return false }
    // The triangle: wide in the left third of the inside, and narrowing to nothing in the right.
    let third = (x1 - x0) / 3
    let left = (x0..<(x0 + third)).map { share(column: $0) }.max() ?? 0
    let right = ((x1 - third)..<(x1 - third / 2)).map { share(column: $0) }.max() ?? 1
    return left > 0.5 && right < left * 0.75
}

/// The Buy Ticket box that gives its ticket for a press of its play button: where that is, and the
/// box's Cancel. Nil where a figure was read on the button, whatever is drawn there.
///
/// It is taken to give the ticket at once, as the ad gem's CLAIM is (`--gems`): that is the Disable
/// Ads pack. Without the pack an advert would start, which the tool does not sit through: it is a
/// screen not known, which is not tapped.
func freeTicketBox(_ seen: Look) -> (press: CGPoint, cancel: Word)? {
    guard let (cancel, beside) = ticketBoxButtons(in: seen.words), !beside.contains(where: { $0.text.contains(where: \.isNumber) }),
          let pixels = Pixels(seen.image), ticketPlayShown(pixels) else { return nil }
    return (pointIn(seen.window, fx: TicketPlay.middle.across, fy: TicketPlay.middle.down), cancel)
}

/// The gems held, as a menu screen's top bar writes them (0.433 across, 0.940 up). Nil when they
/// are not a plain number there ("1.2K" is not: a purchase is then not checked against it).
func menuGems(in words: [Word]) -> Int? {
    let near = words.filter { $0.box.midY > 0.92 && $0.box.midY < 0.96 && $0.box.midX > 0.33 && $0.box.midX < 0.53 }
    return near.lazy.compactMap { firstMatch(#"^\D{0,2}\s*(\d{1,5})$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }.compactMap { Int($0[1]) }.first
}

/// The most gems that may be allowed for a ticket, whoever asks: --ticket-gems, the phone's Start
/// (its stepper stops here) and the agent (`maxTicketGems` in remote/protocol/protocol.ts) all
/// refuse more. A limit asked for by mistake, or by a client that checks nothing, stops here.
let maxTicketGems = 200

/// Whether the ticket in the box may be bought, or why not. The price is read on two looks and
/// they must say the same (`again` is the second; nil when the box could not be read again): one
/// reading that drops a digit ("50" for "500") is under the limit, and a ticket would be bought
/// for ten times what was allowed. `opened` is whether the tool's own BATTLE opened the box.
enum TicketVerdict: Equatable {
    case buy
    case refuse(String)
}

func ticketVerdict(price: Int, again: Int?, allowed: Int, held: Int?, opened: Bool) -> TicketVerdict {
    guard opened else { return .refuse("A ticket box the capture did not open was showing: it was cancelled. Nothing was spent") }
    guard price > 0 else { return .refuse("The ticket's price could not be read: none was bought. Nothing was spent") }
    guard price <= min(allowed, maxTicketGems) else {
        return .refuse(allowed == 0 ? "There is no ticket, and another costs \(price) gems: none was bought, as no gems were allowed. Nothing was spent"
                                    : "Another ticket costs \(price) gems, more than the \(min(allowed, maxTicketGems)) allowed: none was bought. Nothing was spent")
    }
    if let held = held, held < price { return .refuse("Another ticket costs \(price) gems and \(held) are held: none was bought. Nothing was spent") }
    guard let again = again else { return .refuse("The ticket's price was read as \(price) gems once and could not be read again: none was bought. Nothing was spent") }
    guard again == price else { return .refuse("The ticket's price was read as \(price) gems and then as \(again): none was bought. Nothing was spent") }
    return .buy
}

/// From the main menu, into a tournament: the trophy, its screen's BATTLE, and, with no ticket in
/// hand, the free one the game offers by a play button, or one bought for at most `ticketGems` gems (0: none is bought). Never with a battle in hand
/// (the main menu's RESUME BATTLE): the tool ends a farm through its own end box first. The gems
/// are read before a purchase and said; a price over the limit (or over the gems held) is cancelled
/// and the screen left for the main menu, nothing bought. Only a box the tool's own BATTLE opened is
/// bought from, at a price read as more than 0.
func enterTournament(ticketGems: Int) -> DriverOutcome {
    var gemsBefore: Int? = nil, league: String? = nil, timeLeft: String? = nil
    var unknown: Look? = nil
    var opened = 0, pressed = 0, claimed = 0, started = 0, played = 0
    var bought: Int? = nil, didNothing = false
    func leave(_ seen: Look) {
        if let back = tournamentReturnButton(in: seen.words) { tap(seen.point(back), wait: 1.0, purpose: .menu) }
    }
    for _ in 0..<30 where !stopRequested {
        guard let seen = look() else { pause(0.5); continue }
        if let box = ticketBox(in: seen.words) {
            guard bought == nil else { pause(0.5); continue }
            // Gems are spent only from a box the tool's own BATTLE opened, at a price it has read
            // twice the same, within the limit and the gems held (`ticketVerdict`): a box left
            // open before, a price read as 0 (which no box shows) or two ways, is cancelled.
            var box = box, seen = seen
            var again: Int? = nil
            if pressed > 0, box.price > 0, box.price <= ticketGems {
                pause(0.3)
                if let second = look(), let read = ticketBox(in: second.words) {
                    again = read.price
                    // The box as it is now is the one tapped: its buttons where they now stand.
                    (seen, box) = (second, TicketBox(price: box.price, buy: read.buy, cancel: read.cancel))
                }
            }
            if case .refuse(let why) = ticketVerdict(price: box.price, again: again, allowed: ticketGems, held: gemsBefore, opened: pressed > 0) {
                tap(seen.point(box.cancel), wait: 0.8, purpose: .close)
                if let after = look() { leave(after) }
                var fields: [String: Any] = ["entered": false, "price": box.price, "allowed": ticketGems]
                if let again = again, again != box.price { fields["priceAgain"] = again }
                recordEvent("tournamentEntry", fields)
                return .failed(why)
            }
            bought = box.price
            print(timePrefix(stamp()) + paint("🏆 Buying a tournament ticket for \(box.price) gems" + (gemsBefore.map { " (\($0) held)" } ?? ""), .bold, .cyan))
            tap(seen.point(box.buy), wait: 1.5, purpose: .ticket)
            continue
        }
        // The ticket given for a press of the play button: no gems, so whatever was allowed. Its CLAIM
        // follows, and the tournament's screen with the ticket in hand: both are known below.
        if let free = freeTicketBox(seen) {
            guard pressed > 0 else {
                tap(seen.point(free.cancel), wait: 0.8, purpose: .close)
                if let after = look() { leave(after) }
                recordEvent("tournamentEntry", ["entered": false, "allowed": ticketGems])
                return .failed("A ticket box the capture did not open was showing: it was cancelled. Nothing was spent")
            }
            unknown = seen
            guard played < 3 else { break }
            played += 1
            print(timePrefix(stamp()) + paint("🏆 Taking the tournament's free extra ticket", .bold, .cyan))
            tap(free.press, wait: 1.5, purpose: .claim)
            continue
        }
        // The heat, shown before the battle: its BATTLE uses the ticket. Only behind the tool's own
        // BATTLE, as with the ticket's box.
        if let start = tournamentStartButton(in: seen.words), pressed > 0 {
            unknown = seen
            guard started < 3 else { break }
            started += 1
            tap(seen.point(start), wait: 1.5, purpose: .start)
            continue
        }
        if tournamentBattleShows(seen), pressed > 0 {
            var fields: [String: Any] = ["entered": true, "ticket": bought != nil ? "bought" : played > 0 ? "free" : "held"]
            if let price = bought { fields["price"] = price }
            if let held = gemsBefore { fields["gemsBefore"] = held }
            if claimed > 0 { fields["claimed"] = true }
            // What a ticket bought took, by the gems the battle screen shows: said when it is not the price.
            if let price = bought, let held = gemsBefore, let after = seen.gemsShown {
                fields["gemsAfter"] = after
                if held - after != price {
                    print(timePrefix(stamp()) + warning("The ticket was \(price) gems and the gems went from \(held) to \(after)."))
                }
            }
            if let league = league { fields["league"] = league }
            if let left = timeLeft { fields["timeLeft"] = left }
            recordEvent("tournamentEntry", fields)
            remoteFacts.withLock { $0.tournament = true }
            return .did((bought.map { "Entered with a ticket bought for \($0) gems" } ?? (played > 0 ? "Entered with the free extra ticket" : "Entered with a ticket already held"))
                        + (league.map { " (\($0) League)" } ?? ""))
        }
        // The free ticket, given at the first visit: claimed, and the tournament's screen follows.
        if let claim = ticketClaimButton(in: seen.words) {
            unknown = seen
            guard claimed < 3 else { break }
            claimed += 1
            print(timePrefix(stamp()) + paint("🏆 Claiming the tournament's free ticket", .bold, .cyan))
            tap(seen.point(claim), wait: 1.5, purpose: .claim)
            continue
        }
        if isTournamentScreen(seen.words) {
            gemsBefore = gemsBefore ?? menuGems(in: seen.words)
            league = league ?? tournamentScreenLeague(in: seen.words)
            timeLeft = timeLeft ?? tournamentTimeLeft(in: seen.words)
            guard let battle = tournamentBattleButton(in: seen.words), pressed < 3 else {
                // (Recorded below with what was pressed and bought: left from here it was said to nobody, and
                // a start after a crash would have entered again, and bought another ticket.)
                if pressed >= 3 {
                    didNothing = true
                    leave(seen)
                    break
                }
                pause(0.5)
                continue
            }
            pressed += 1
            tap(seen.point(battle), wait: 1.2, purpose: .menu)
            continue
        }
        if seen.screen == .mainMenu {
            if pressed > 0 { pause(0.5); continue }
            guard !battleInHand(seen.words) else { return .failed("The main menu says RESUME BATTLE: a tournament is entered only once that battle has ended. Nothing was spent") }
            guard let open = tournamentOpenWord(in: seen.words) else { return .failed("No tournament is open (the main menu's trophy does not say OPEN). Nothing was spent") }
            guard opened < 3 else { return .failed("The tournament's screen did not open. Nothing was spent") }
            opened += 1
            gemsBefore = gemsBefore ?? menuGems(in: seen.words)
            tap(seen.point(open, up: tournamentTrophyAbove), wait: 1.2, purpose: .menu)
            continue
        }
        // A screen that is none of them: never tapped, and the last of them kept below.
        if opened > 0 { unknown = seen }
        pause(0.5)
    }
    // (The free ticket's CLAIM was not known before 2026-12-15, and the entry would have waited here
    // for it and said nothing of why: what stands in the way is learned from its picture.)
    var fields: [String: Any] = ["entered": false, "allowed": ticketGems]
    // BATTLE was tapped, so a ticket may be gone: a start after a crash does not enter again (`doneBefore`).
    if pressed > 0 { fields["pressed"] = true }
    if let price = bought { fields["price"] = price }
    if played > 0 { fields["played"] = true }
    var stoodOn = ""
    if let unknown = unknown {
        fields["screen"] = unknown.screen.name
        stoodOn = ": the game showed \(unknown.screen.name)"
        let file = "tournament-unknown-\(captureStamp().name).png"
        if scriptedGame == nil, keepPicture(unknown.image, to: "\(outDir)/\(file)") {
            fields["file"] = file
            stoodOn += " (a picture was kept)"
        }
    }
    recordEvent("tournamentEntry", fields)
    if let price = bought { return .failed("A ticket was bought for \(price) gems, but the battle was not seen to start\(stoodOn)") }
    if didNothing { return .failed("The tournament's BATTLE did nothing") }
    return .failed("The tournament could not be entered from the main menu\(stoodOn)")
}

/// Closes a tournament's end box by its OK, for the main menu. True at the main menu. (Only when the
/// run goes on, or a swapped card is to be put back: a run that stops leaves the box for the player,
/// as it always has.)
///
/// What the OK led to on 2026-12-16 15:22 was neither the main menu nor the box, and was not kept: OK
/// was tapped once, and five seconds of looks tapped nothing. The tournament's own screen, which the
/// battle is entered from, is left by its way to the menu now; its free ticket is not claimed here. The
/// player says it was the tournament's ranking: so any page or box there is a way back from is left by
/// it (`homeStep`: Tap To Return To Game, a box's X, the bar of tabs). Any other screen is left alone,
/// and kept.
func closeTournamentBox() -> Bool {
    var last: Look? = nil
    for _ in 0..<12 where !stopRequested {
        guard let seen = look() else { pause(0.5); continue }
        if seen.screen == .mainMenu {
            // (Known to be there: else the next battle was said to be begun by a RETRY nobody tapped.)
            sawScreen(.mainMenu)
            return true
        }
        // ROUND STATS left open over the box hides its OK.
        if closePopUp(seen) { continue }
        last = seen
        if let ok = tournamentBoxOK(in: seen.words) {
            tap(seen.point(ok), wait: 1.5, purpose: .close)
        } else if let way = tournamentWayToMenu(seen), way.purpose != .claim {
            tap(way.point, wait: 1.0, purpose: way.purpose)
        } else if case .tap(let across, let down, _) = homeStep(to: .battle, screen: seen.screen, words: seen.words, closeMark: boxCloseMark(seen.image)) {
            tap(pointIn(seen.window, fx: across, fy: down), wait: 1.0, purpose: .close)
        } else {
            pause(0.5)
        }
    }
    if let last = last, !stopRequested {
        let file = "tournament-box-\(captureStamp().name).png"
        let kept = scriptedGame == nil && keepPicture(last.image, to: "\(outDir)/\(file)")
        print(timePrefix(stamp()) + warning("After the tournament's box the game showed \(last.screen.name), not its main menu" + (kept ? " (a picture was kept)" : "") + "."))
    }
    return false
}

/// Whether a farm is started once the tournament has ended: the one it broke into, or one asked for
/// after it, whenever its tier is known; and after a tournament entered from the main menu, only
/// with auto-restart on as it ends (the player's choice of 2026-12-15).
func farmGoesOn(_ farm: Driver.Farm, autoRestart: Bool) -> Bool {
    autoRestart || (!farm.onlyWithRestart && farm.tier != nil)
}

/// Whether another battle comes after one that has ended (not a tournament's): auto-restart, or a
/// battle or a tournament asked for. (A tournament was left out until 2026-12-15: with auto-restart
/// off the run stopped, and the one asked for was never entered.)
func nextBattleComes(autoRestart: Bool) -> Bool {
    autoRestart || driver.nextTier != nil || driver.nextTournament != nil
}

/// Whether the run goes on to another battle from the screen a battle ended on: not after End battle.
/// From the main menu only when the tool ended the battle itself, or a battle was asked for after it:
/// a player who went there by hand is not given a battle by auto-restart.
func goesOn(after screen: Screen?, autoRestart: Bool) -> Bool {
    guard !driver.stopAfterBattle, nextBattleComes(autoRestart: autoRestart) else { return false }
    return screen == .battleEnded || (screen == .mainMenu && (driver.endedByTool || nextBattleComes(autoRestart: false)))
}

/// A new battle has been counted (`driver.battles`): what was so of the last one's end is not of this,
/// and a command is told by this number which battle it was sent in.
func battleCounted() {
    driver.endedByTool = false
    driver.stopAfterBattle = false
    driver.battleLeftSince = nil
    letEndWaveGo()
    let battle = driver.battles
    remoteFacts.withLock { $0.battle = battle }
}

/// The farm the battle in hand is: its tier (the title's), and its Dissonant tab. Nil in a tournament.
/// A Dissonant run that has been played to its end (`finished`) is made once: the farm it leaves is of
/// usual battles (since 2026-12-17, `farmAfterDissonant`).
func farmInHand(finished: Bool = true) -> Driver.Farm? {
    guard !driver.tournament.isTournament else { return nil }
    let tier = firstMatch(#"Tier\s*(\d+)"#, in: lastPanelKey ?? "").flatMap { Int($0[1]) }
    let dissonant = inADissonantRun()
    guard !(finished && dissonant), let tab = options.dissonant else { return Driver.Farm(tier: tier, dissonant: nil) }
    // (The run in hand by the wave it has now, which the apps may have changed since it was asked for.)
    return Driver.Farm(tier: tier, dissonant: tab, endWave: dissonant ? driver.endWave : options.endWave)
}

/// Whether the battle in hand, or the one that has just ended, is a Dissonant run: by what the tool
/// started, else (a battle only met, as after a crash) by what the game's export said of it.
func inADissonantRun() -> Bool {
    switch driver.battleKind {
    case .dissonant: return true
    case .usual: return false
    case .unknown: return remoteFacts.withLock { $0.dissonant } != nil
    }
}

/// A Dissonant run has ended, and no other battle was asked for after it: what comes is a usual battle
/// on its tier, from the main menu, with the cards that were in use before it (`prepareCards`). True
/// when that is so.
///
/// Its boost goes by the best wave its tab has reached on the tier, and by nothing else. Until
/// 2026-12-17 auto-restart made the same run again: in the night of 2026-12-15 four without Defense
/// reached waves 1,489, 1,626, 1,620 and 286, and the last two took three and a half hours for no boost.
/// The farm after a tournament's battle met by a start that carries on the run that entered it: none is kept
/// (it was that process's), so it is as one entered from the main menu, which a farm follows with auto-restart on.
func farmAfterATournamentCarriedOn() -> Driver.Farm? {
    options.tournamentEnteredBefore ? Driver.Farm(tier: nil, dissonant: nil, onlyWithRestart: true) : nil
}

func farmAfterDissonant() -> Bool {
    guard driver.nextTier == nil, !driver.tournament.isTournament, inADissonantRun() else { return false }
    let tier = farmInHand()?.tier
    options.ask(dissonant: nil)
    remoteFacts.withLock { $0.dissonant = nil }
    // (With a tournament to come first, its own farm says the tier: `restartBattle`.)
    if driver.nextTournament == nil { driver.nextTier = tier }
    print(timePrefix(stamp()) + paint("The Dissonant run is done: usual battles" + (tier.map { " on Tier \($0)" } ?? "") + " come after it.", .bold, .cyan))
    return true
}
