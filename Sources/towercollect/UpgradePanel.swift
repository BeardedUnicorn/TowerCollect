// --upgrades: the battle screen's upgrade panel, read and worked. What to buy is decided in
// Upgrades.swift; this finds the cards and taps them.

import AppKit
import CoreGraphics
import Foundation

// MARK: - The panel, as a look shows it
//
// With the modal closed the battle screen's lower part is the upgrade panel (kept pictures of
// 2026-12-02): a heading ("ATTACK UPGRADES") with the multiplier button at its right, then cards
// two to a row in the tab's own order, and four icon tabs along the bottom (attack, defense,
// utility, ultimate weapons). A card is a name on the left and a button on the right: the stat's
// value over the price of what a tap buys, or a dimmed "Max". On the Max multiplier an "xN" over
// the button says how many levels a tap buys; the tool works at x1, where the price is one level's.
// Only two and a half rows show: the list scrolls.
//
// The multiplier button does not step: a tap opens a row of choices over the heading ("Max",
// "x100", "x10", "x5", "x1", and the one in use at the right, where the button was), and a tap
// on one picks it. While that row is open the heading, and so the tab, cannot be read (seen
// 2026-12-02, the probe's first try).
//
// Places are fractions of the window, across and down from the top left, read off those pictures
// (1284 pixels wide). The recogniser now and then returns a Cyrillic letter for a Latin one ("Maх").

/// The middle of each column's button, and the span of its name.
let cardButtonX: [Double] = [0.397, 0.781]
let cardNameSpan: [ClosedRange<Double>] = [0.10...0.32, 0.49...0.70]
/// The icon tabs, across, on the line `upgradeTabsDown`.
let upgradeTabAcross: [UpgradeTab: Double] = [.attack: 0.125, .defense: 0.374, .utility: 0.623]
let upgradeTabsDown = 0.975
/// A card is taken only when the whole of it shows. Its price must be this far below the heading
/// (the top of its name or value is about 0.045 above its price, and the heading's bar ends 0.023
/// below the heading), and above `cardsEndDown`, clear of the tab bar (which starts near 0.95): a
/// tap on a price half under it could land on a tab. A card half under the heading was read as
/// "kecovery Amount" and as "Meter" (2026-12-02); half of "Wall Health" would read as "Health".
let cardBelowHeading = 0.074
let cardsEndDown = 0.93
/// Where the list is dragged: in the margin left of the cards, so no button is pressed.
let listDragAcross = 0.06
/// The multiplier choices' places across, when the recogniser misses one ("x5" was not read).
let multiplierChoiceAcross: [String: Double] = ["Max": 0.302, "x100": 0.404, "x10": 0.506, "x5": 0.612, "x1": 0.718]

/// The Latin letter for a Cyrillic one that looks the same, and x for the multiplication sign.
func latin(_ text: String) -> String {
    let swaps: [Character: Character] = ["А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X",
                                         "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x", "у": "y", "×": "x"]
    return String(text.map { swaps[$0] ?? $0 })
}

struct UpgradeCard: Sendable, Equatable {
    var name: String
    var column: Int
    /// The price's middle, down from the top: where a tap buys.
    var across: Double
    var down: Double
    var value: String?
    /// What a tap costs, nil when the card shows "Max".
    var price: Double?
    /// The "xN" over the button on the Max multiplier.
    var count: Int?
    var maxed: Bool
    /// The middle of its name: where a tap opens its info pop-up (UpgradeInfoPopUp.swift).
    var nameAcross: Double? = nil
    var nameDown: Double? = nil
}

struct UpgradePanelView: Sendable {
    var tab: UpgradeTab? = nil
    /// The heading's line, or the multiplier choices' when they are open over it.
    var headingDown: Double? = nil
    /// The multiplier button's label ("x1", "Max") and where it is.
    var multiplier: String? = nil
    var multiplierAt: (across: Double, down: Double)? = nil
    /// The multiplier choices, when their row is open, by label.
    var choices: [String: Double]? = nil
    var cards: [UpgradeCard] = []
    /// The cash at the top left.
    var cash: Double? = nil
}

/// A multiplier's label as the game writes it: "Max", "x1", "x100".
private func multiplierLabel(_ text: String) -> String? {
    guard firstMatch(#"^(x\s?\d+|max)$"#, in: text) != nil else { return nil }
    return text.lowercased() == "max" ? "Max" : text.replacingOccurrences(of: " ", with: "").lowercased()
}

/// The part of the battle screen the cash stands in ("$ 4.91M" at the top left), in the
/// recogniser's fractions (up from the bottom).
let cashPart = CGRect(x: 0, y: 0.88, width: 0.36, height: 0.09)

/// The cash the battle screen shows, read from its own part of a picture alone: each health look
/// sees it, the modal being closed then (`glimpseHealth`). Nil when it does not read.
func cashOnBattleScreen(_ image: CGImage) -> Double? {
    let words = recognise(image, region: cashPart).map { word in
        // The recogniser gives a region's boxes in the region's own fractions.
        Word(text: word.text, box: CGRect(x: cashPart.minX + word.box.minX * cashPart.width, y: cashPart.minY + word.box.minY * cashPart.height,
                                          width: word.box.width * cashPart.width, height: word.box.height * cashPart.height))
    }
    return readUpgradePanel(words).cash
}

/// What words of the battle screen show of the upgrade panel. A screen with neither its heading
/// nor the multiplier choices shows none of it (the modal is open, or a pop-up is over it).
func readUpgradePanel(_ words: [Word]) -> UpgradePanelView {
    struct Spot { let text: String; let across: Double; let down: Double; let word: Word }
    let spots = words.map { Spot(text: latin($0.text.trimmingCharacters(in: .whitespaces)), across: Double($0.box.midX), down: Double(1 - $0.box.midY), word: $0) }
    var view = UpgradePanelView()
    // The cash: "$ 4.91M" at the top left. Its "$" is drawn apart and in another colour, and now
    // and then comes back as a word of its own: the figure is then the word to its right.
    let top = spots.filter { $0.down < 0.1 && $0.across < 0.35 }
    view.cash = top.filter { $0.text.hasPrefix("$") }.compactMap { sign in
        cashShown(sign.text) ?? top.filter { $0.across > sign.across && abs($0.down - sign.down) < 0.02 }.min { $0.across < $1.across }.flatMap { cashShown($0.text) }
    }.first
    let headingDown: Double
    if let heading = spots.first(where: { firstMatch(#"^(ATTACK|DEFENSE|UTILITY)\s*UPGRADES$"#, in: $0.text) != nil }) {
        headingDown = heading.down
        view.tab = UpgradeTab(rawValue: heading.text.split(separator: " ").first.map { $0.lowercased() } ?? "")
        if let button = spots.first(where: { $0.across > 0.7 && abs($0.down - heading.down) < 0.02 && multiplierLabel($0.text) != nil }) {
            view.multiplier = multiplierLabel(button.text)
            view.multiplierAt = (button.across, button.down)
        }
    } else {
        // The choices' row: three labels or more on one line, where the heading would be. (A
        // card's "x543" is written like a label, a row lower.)
        let labels = spots.filter { $0.down > 0.58 && $0.down < 0.70 && multiplierLabel($0.text) != nil }
        let lines = labels.map { label in labels.filter { abs($0.down - label.down) < 0.015 } }
        guard let row = lines.max(by: { $0.count < $1.count }), row.count >= 3 else { return view }
        headingDown = row.map(\.down).reduce(0, +) / Double(row.count)
        var choices: [String: Double] = [:]
        // The rightmost is the one in use, where the button stands: not a choice.
        let inUse = row.max { $0.across < $1.across }
        for spot in row where spot.across != inUse?.across {
            if let label = multiplierLabel(spot.text), choices[label] == nil { choices[label] = spot.across }
        }
        view.choices = choices
        view.multiplier = inUse.flatMap { multiplierLabel($0.text) }
        view.multiplierAt = inUse.map { ($0.across, $0.down) }
    }
    view.headingDown = headingDown
    let below = spots.filter { $0.down > headingDown + 0.02 && $0.down < cardsEndDown + 0.03 }
    for (column, buttonX) in cardButtonX.enumerated() {
        // A button's lower line: a price, or "Max", on a card that shows whole.
        let ends = below.filter { abs($0.across - buttonX) < 0.08 && ($0.text.hasPrefix("$") || $0.text.lowercased() == "max")
            && $0.down > headingDown + cardBelowHeading && $0.down < cardsEndDown }
        for end in ends {
            // "Max" is also the multiplier's label: only one under a value is a card's.
            let over = below.filter { abs($0.across - buttonX) < 0.08 && $0.down < end.down - 0.015 && $0.down > end.down - 0.06 && !$0.text.hasPrefix("$") }
                .max { $0.down < $1.down }
            let isMax = end.text.lowercased() == "max"
            if isMax, over == nil { continue }
            let nameSpots = below.filter { cardNameSpan[column].contains($0.across) && $0.down > end.down - 0.06 && $0.down < end.down + 0.005 }
                .sorted { $0.down < $1.down }
            let lines = nameSpots.map(\.text)
            guard !lines.isEmpty else { continue }
            let count = below.first { $0.across > buttonX + 0.03 && $0.across < buttonX + 0.1 && $0.down < end.down - 0.03 && $0.down > end.down - 0.08 }
                .flatMap { firstMatch(#"^x(\d+)$"#, in: $0.text) }.flatMap { Int($0[1]) }
            view.cards.append(UpgradeCard(name: lines.joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression),
                                          column: column, across: end.across, down: end.down, value: over?.text,
                                          price: isMax ? nil : cashShown(end.text), count: count, maxed: isMax,
                                          nameAcross: nameSpots.map(\.across).reduce(0, +) / Double(nameSpots.count),
                                          nameDown: nameSpots.map(\.down).reduce(0, +) / Double(nameSpots.count)))
        }
    }
    // Row by row, left before right: the two of a row sit a hair apart, either way up.
    view.cards.sort { $0.down < $1.down }
    var rows: [[UpgradeCard]] = []
    for card in view.cards {
        if let last = rows.last?.first, card.down - last.down < 0.02 { rows[rows.count - 1].append(card) } else { rows.append([card]) }
    }
    view.cards = rows.flatMap { $0.sorted { $0.column < $1.column } }
    return view
}

extension Look {
    var upgradePanel: UpgradePanelView { readUpgradePanel(words) }
}

/// How many letters must change to turn one name into the other.
func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    var row = Array(0...b.count)
    for i in 1...max(1, a.count) where !a.isEmpty {
        var previous = row[0]
        row[0] = i
        for j in 1...max(1, b.count) where !b.isEmpty {
            let above = row[j]
            row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
            previous = above
        }
    }
    return a.isEmpty ? b.count : row[b.count]
}

/// The upgrade a card is, by its name among the tab's. A name read a letter or two wrong
/// ("Kange", "Multishot largets") is the tab's one upgrade it is that close to, if only one is.
func cardUpgrade(_ card: UpgradeCard, tab: UpgradeTab, table: UpgradeTable) -> UpgradeInfo? {
    if let info = table.named(card.name) { return info.key.tab == tab ? info : nil }
    let read = upgradeNameKey(card.name)
    guard read.count >= 4 else { return nil }
    let near = table.tab(tab).map { info in
        (info, min(editDistance(read, upgradeNameKey(info.name)), editDistance(read, upgradeNameKey(info.stat))))
    }.filter { $0.1 <= 2 }.sorted { $0.1 < $1.1 }
    guard let best = near.first, near.dropFirst().first?.1 != best.1 else { return nil }
    return best.0
}

// MARK: - What the driver keeps

/// The tool's in-run upgrades for the run. It belongs to the thread that works the game.
final class UpgradeState: @unchecked Sendable {
    let table: UpgradeTable
    let presets: [String: UpgradePreset]
    /// What --upgrades asked for: a preset's name, or "auto".
    let asked: String
    var preset: UpgradePreset? = nil
    var presetWhy = ""
    /// The card preset the choice went by, and when the export that named it was written.
    var cardPreset: String? = nil
    var presetExportAt: Date? = nil
    var exportPath: String?
    /// When the export was last read.
    var exportReadAt: Date? = nil
    var levels: RunLevels
    var battleBegan: Date? = nil
    /// Cards not found on their tab this battle: a stat not unlocked shows none.
    var unavailable: Set<UpgradeKey> = []
    /// The entry the last plan stopped at for want of cash, as it is said ("Damage, 132 more for $154.64M").
    var waiting: String? = nil
    /// What the tool has bought this run, by name.
    var boughtLevels = 0
    var spent = 0.0
    /// The wave of the last visit to the panel this battle, or of the last look at the cash that
    /// found nothing to buy: where the preset's `everyWaves` counts from.
    var lastVisitWave: Int? = nil
    /// The cash the last health look read off the battle screen, and the wave it was read at
    /// (`upgradesDueByCash`).
    var cashSeen: (cash: Double, wave: Int)? = nil

    /// Whether this battle's levels are known: it was seen from its start, or an export of it has
    /// been read.
    var levelsKnown: Bool { battleBegan != nil || levels.export != nil }

    init(table: UpgradeTable, presets: [String: UpgradePreset], asked: String, exportPath: String?) {
        self.table = table
        self.presets = presets
        self.asked = asked
        self.exportPath = exportPath
        let export = exportPath.flatMap(readGameExport)
        levels = RunLevels(table: table, workshopFrom: export, at: Date())
        choose(from: export, announce: false)
    }

    /// Picks the preset again: with "auto", the one that answers to the card preset in use. A
    /// change is said and recorded (`upgradePreset` in events.jsonl): to another preset, to
    /// none, or from one reason for none to another. The first choice is said by whoever
    /// starts the upgrades.
    func choose(from export: GameExport?, announce: Bool = true) {
        let chosen = choosePreset(asked, from: presets, cardPreset: export?.cardPreset)
        cardPreset = export?.cardPreset
        presetExportAt = export?.writtenAt
        let changed = chosen.preset?.name != preset?.name || (chosen.preset == nil && chosen.why != presetWhy)
        guard changed else { return }
        let before = preset?.name
        preset = chosen.preset
        presetWhy = chosen.why
        guard announce else { return }
        print(timePrefix(stamp()) + (chosen.preset.map { paint("▲ upgrades: now buying by preset \($0.name) (\(chosen.why))", .bold) }
            ?? warning("upgrades: no preset to buy by now (\(chosen.why)). Nothing is bought until there is one.")))
        fflush(stdout)
        recordEvent("upgradePreset", ["from": before ?? "", "to": chosen.preset?.name ?? "", "why": chosen.why, "cardPreset": export?.cardPreset ?? ""])
    }

    /// How the choice was made, with the age of the export it went by when the card preset made it.
    func presetReason(now: Date = Date()) -> String {
        guard upgradesAskedAuto(asked), let at = presetExportAt else { return presetWhy }
        return "\(presetWhy), by the export written \(ageText(now.timeIntervalSince(at))) ago"
    }

    /// Whether the card preset is known too long ago to buy by: the choice is the card preset's
    /// ("auto") and the export that named it is older than the game leaves one while it runs.
    func presetIsStale(now: Date = Date()) -> Bool {
        guard upgradesAskedAuto(asked) else { return false }
        guard let at = presetExportAt else { return true }
        return now.timeIntervalSince(at) > exportStaleAfter
    }

    /// A battle the tool did not see begin, though the title's wave went down (a battle started
    /// again by hand and caught later than its start, or a title misread lower): its levels are
    /// not the workshop's and not known until an export of it is read, and nothing is bought by
    /// the workshop's meanwhile.
    func metPartWay() {
        let export = exportPath.flatMap(readGameExport)
        levels = RunLevels(table: table, workshopFrom: export, at: Date())
        battleBegan = nil
        unavailable = []
        lastVisitWave = nil
        cashSeen = nil
        choose(from: export)
    }

    /// A new battle: the levels start again from the workshop's.
    func newBattle(at date: Date = Date()) {
        let export = exportPath.flatMap(readGameExport)
        levels = RunLevels(table: table, workshopFrom: export, at: date)
        battleBegan = date
        unavailable = []
        lastVisitWave = nil
        cashSeen = nil
        choose(from: export)
    }

    /// Reads the export when it has been written since it was last read, and takes its levels if
    /// it is of this battle. True when it did.
    func refresh(tier: Int?, wave: Int?) -> Bool {
        if exportPath == nil { exportPath = findGameExport() }
        guard let path = exportPath, let at = modifiedAt(path), at != exportReadAt else { return false }
        exportReadAt = at
        guard let export = readGameExport(path) else { return false }
        choose(from: export)
        guard exportBelongs(export, battleBegan: battleBegan, tier: tier, wave: wave) else { return false }
        levels.adopt(export, table: table)
        keepExport(export)
        return true
    }

    /// An export of the battle under way has been read. What it says of the battle is recorded
    /// (`gameExport`: the perks picked, the game's own count of waves skipped, every stat's
    /// level, its clocks). The file itself is kept by ExportCopies.swift, under exports/.
    func keepExport(_ export: GameExport) {
        guard !outDir.isEmpty else { return }
        recordEvent("gameExport", export.eventFields)
        reconcilePerks(with: export)
    }

    func plan(wave: Int, cash: Double) -> UpgradePlan? {
        preset.map { planPurchases($0, table: table, levels: levels, wave: wave, cash: cash, unavailable: unavailable) }
    }
}

/// The tier and wave the driver's title shows ("Tier7-Wave691").
func titleTierWave(_ key: String?) -> (tier: Int?, wave: Int?) {
    guard let key = key, let m = firstMatch(#"Tier(\d+)-Wave(\d+)"#, in: key) else { return (nil, nil) }
    return (Int(m[1]), Int(m[2]))
}

/// --upgrades: everything the run needs to buy, or the run ends here saying what is missing.
func startUpgrades(_ asked: String) -> UpgradeState {
    let table: UpgradeTable, presets: [String: UpgradePreset]
    do {
        table = try loadUpgradeTable()
        presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: table)
    } catch {
        fail("--upgrades: \(error)")
    }
    let path = findGameExport()
    if path == nil { say(warning("--upgrades: the game's export (tool_export.json) was not found. Levels start from 0 until it is.")) }
    let state = UpgradeState(table: table, presets: presets, asked: asked, exportPath: path)
    // A preset asked for by name has to be there: a name misspelt would otherwise buy nothing all run.
    if !upgradesAskedAuto(asked), state.preset == nil { fail("--upgrades: \(state.presetWhy)") }
    say(state.preset.map { paint("✓", .green) + " upgrades: preset \($0.name) (\(state.presetReason())), \($0.buy.count) entries" }
        ?? warning("--upgrades: no preset to buy by (\(state.presetReason())). Nothing is bought until there is one."))
    recordEvent("upgradePreset", ["from": "", "to": state.preset?.name ?? "", "why": state.presetWhy, "cardPreset": state.cardPreset ?? ""])
    return state
}

// MARK: - Working the panel

/// A look at the battle screen with the panel showing, or nil (the modal is open, a pop-up).
func panelLook() -> (look: Look, panel: UpgradePanelView)? {
    guard let seen = look() else { return nil }
    let panel = seen.upgradePanel
    return panel.headingDown == nil ? nil : (seen, panel)
}

/// Closes the multiplier choices if they are open, by picking the one in use again. Gives the
/// look after, with the heading back.
func closeMultiplierChoices(_ now: (look: Look, panel: UpgradePanelView)) -> (look: Look, panel: UpgradePanelView)? {
    guard now.panel.choices != nil, let at = now.panel.multiplierAt else { return now }
    tap(pointIn(now.look.window, fx: at.across, fy: at.down), wait: 0.35)
    return panelLook()
}

/// Taps the tab's icon until the panel's heading names it, and sets that tab's multiplier to x1:
/// each tab keeps its own (2026-12-02: attack at x1, defense and utility still at Max).
func showUpgradeTab(_ tab: UpgradeTab) -> (look: Look, panel: UpgradePanelView)? {
    for attempt in 0..<4 where !stopRequested {
        guard let seen = panelLook(), let now = closeMultiplierChoices(seen) else { pause(0.3); continue }
        if now.panel.tab == tab { return now.panel.multiplier == "x1" ? now : multiplierToX1() }
        if attempt == 3 { break }
        tap(pointIn(now.look.window, fx: upgradeTabAcross[tab]!, fy: upgradeTabsDown), wait: 0.4)
    }
    return nil
}

/// Sets the multiplier to x1: its button opens the row of choices, and x1 is picked there.
func multiplierToX1() -> (look: Look, panel: UpgradePanelView)? {
    for _ in 0..<6 where !stopRequested {
        guard let now = panelLook() else { pause(0.3); continue }
        if let choices = now.panel.choices, let down = now.panel.headingDown {
            tap(pointIn(now.look.window, fx: choices["x1"] ?? multiplierChoiceAcross["x1"]!, fy: down), wait: 0.4)
            continue
        }
        if now.panel.multiplier == "x1" { return now }
        guard let at = now.panel.multiplierAt else { return nil }
        tap(pointIn(now.look.window, fx: at.across, fy: at.down), wait: 0.4)
    }
    return nil
}

/// Drags the list one row and a half: `down` brings later cards up.
func scrollUpgradeList(_ window: GameWindow, down: Bool) {
    let low = 0.92, high = 0.76
    drag(from: pointIn(window, fx: listDragAcross, fy: down ? low : high), to: pointIn(window, fx: listDragAcross, fy: down ? high : low), settle: 0.35)
}

/// Brings an upgrade's card into view on its tab, scrolling towards it, and gives it. Nil when it
/// is not on the tab (not unlocked) or could not be read.
///
/// Cards are in the tab's order, so the cards showing say which way it is. When they do not (none
/// of them is known), the list is searched down and then up. A list that stops moving the way the
/// card must be is at its end: the card is not there.
func findCard(_ info: UpgradeInfo, table: UpgradeTable) -> (look: Look, card: UpgradeCard)? {
    guard var now = showUpgradeTab(info.key.tab) else { return nil }
    var down = true
    var ends: Set<Bool> = []
    for _ in 0..<16 where !stopRequested {
        let shown = now.panel.cards.compactMap { card in cardUpgrade(card, tab: info.key.tab, table: table).map { (card, $0) } }
        if let found = shown.first(where: { $0.1.key == info.key }) { return (now.look, found.0) }
        var sure = false
        if let first = shown.map({ $0.1.key.index }).min(), let last = shown.map({ $0.1.key.index }).max() {
            if info.key.index > last { down = true; sure = true } else if info.key.index < first { down = false; sure = true }
        }
        if ends.contains(down) {
            if sure || ends.count == 2 { return nil }
            down.toggle()
        }
        let before = now.panel.cards.map(\.name)
        scrollUpgradeList(now.look.window, down: down)
        guard let again = panelLook() else { return nil }
        now = again
        if now.panel.cards.map(\.name) == before { ends.insert(down) }
    }
    return nil
}

/// What a card's x1 price says of the stat, as against the count: levels gained, when the price
/// is one the table has near it.
func gainedOnCard(_ card: UpgradeCard, _ info: UpgradeInfo, levels: RunLevels) -> Int? {
    guard let price = card.price else { return nil }
    return gainedShowing(price, info, from: levels.gained(info.key))
}

/// The upgrade's card on a look made now, tried three times: by what the card is (its name
/// read a letter or two wrong is still it, as `findCard` has it), and then by finding it again,
/// which also brings the tab and the list back if they have moved.
func cardAgain(_ info: UpgradeInfo, table: UpgradeTable) -> (look: Look, card: UpgradeCard)? {
    for attempt in 0..<3 where !stopRequested {
        if attempt > 0 { pause(0.3) }
        guard let after = panelLook(), let tab = after.panel.tab else { continue }
        if let card = after.panel.cards.first(where: { cardUpgrade($0, tab: tab, table: table)?.key == info.key }) { return (after.look, card) }
    }
    return stopRequested ? nil : findCard(info, table: table)
}

/// The cash on the panel, from a look made now: three tries. (It is read whether or not the
/// panel's heading is.)
func cashNow() -> Double? {
    for attempt in 0..<3 where !stopRequested {
        if attempt > 0 { pause(0.2) }
        if let cash = look()?.upgradePanel.cash { return cash }
    }
    return nil
}

/// What a buy of one upgrade came to.
struct BuyResult {
    var levels = 0
    var cost = 0.0
    var note: String? = nil
    /// Taps sent, the card's price before the first and after the last, and whether the cash
    /// or the card's price gave the count.
    var taps = 0
    var priceBefore: Double? = nil
    var priceAfter: Double? = nil
    var countedBy: String? = nil
    /// The stat's level as its card showed it before the first tap.
    var levelBefore: Int? = nil
    /// The card showed the stat at the buy's aim or past it: nothing was wanted.
    var alreadyThere = false
    /// The level the stat's info pop-up said, and the one its price said when that was another.
    var levelByInfo: Int? = nil
    var levelByPrice: Int? = nil
}

/// Buys what is still wanted of one planned buy at x1. Before any tap the stat's level is checked.
/// With `checkInfo` (the first buy of a stat in a visit) its card's info pop-up is opened by a tap
/// on its name, and the level it says ("Current Level 2009") is the stat's: it is logged with the
/// wave, and the pop-up closed before anything is bought. Otherwise, or when the pop-up does not
/// say it, the card's price says how many levels the stat has gained this battle. Either way that
/// takes in what was bought by hand or by an earlier run since the export, and free levels. Only
/// the levels still short of the buy's aim are bought (`levelsStillWanted`); a card whose price
/// cannot be read, or (with no level from its info) is no price the table has near the level, is
/// not bought at all.
///
/// Taps come in bursts (one first, then up to ten), and after each the card is read again: the
/// levels bought are how far its price has moved on in the table from where the buy began (or
/// that it shows Max), and where the price says less than the taps sent, what the cash has fallen
/// by (`BuyCount`). The game is paused, so nothing else moves either. A card that cannot be read
/// after a burst is found again; if it still cannot, the burst is counted by the cash and a
/// picture is kept. `taps` is what the visit has left.
func buyLevels(_ info: UpgradeInfo, buy: PlannedBuy, state: UpgradeState, taps: inout Int, checkInfo: Bool = false) -> BuyResult {
    guard let (first, firstCard) = findCard(info, table: state.table) else {
        state.unavailable.insert(info.key)
        return BuyResult(note: "its card was not found on the \(info.key.tab.rawValue) tab")
    }
    var seen = first, card = firstCard
    // A price not read: the card once more, and with none still, nothing is bought blind.
    if card.price == nil, !card.maxed, let (again, againCard) = cardAgain(info, table: state.table) { (seen, card) = (again, againCard) }
    var result = BuyResult(priceBefore: card.price, priceAfter: card.price)
    /// A card that shows Max: the stat is at its highest level, whatever the count said. (It was
    /// left as counted, and a stat bought to 198 of 200 by the run before was recorded at 136, and
    /// planned for, on 2026-12-05.)
    func maxed() -> BuyResult {
        state.levels.shown(info.key, level: info.maxLevel)
        result.note = "the card shows Max"
        return result
    }
    if card.maxed { return maxed() }
    if checkInfo {
        // The level by the stat's own info pop-up, taken into the levels as it is read.
        let (level, closed) = levelFromInfo(card, on: seen, info)
        guard closed else {
            result.note = "its info pop-up would not close: nothing bought"
            return result
        }
        if let level = level {
            result.levelByInfo = level
            if let (again, againCard) = cardAgain(info, table: state.table) { (seen, card) = (again, againCard) }
            result.priceBefore = card.price
            result.priceAfter = card.price
            if card.maxed { return maxed() }
        }
    }
    guard let price = card.price else {
        result.note = "its price could not be read, so " + (result.levelByInfo == nil ? "its level was not checked: " : "what it bought could not be counted: ") + "nothing bought"
        return result
    }
    let shown = gainedOnCard(card, info, levels: state.levels)
    if result.levelByInfo == nil {
        guard let shown = shown else {
            result.note = "its price $\(abbreviated(price)) is not one the table has near level \(state.levels.level(info.key))"
            return result
        }
        // Levels the card shows beyond the count (free, or bought since the export): the level is the card's.
        state.levels.saw(info.key, gained: shown)
    } else if shown != state.levels.gained(info.key) {
        // The price says another level than the info did (or none near it): the info's is the
        // stat's, and the price's is kept beside it.
        result.levelByPrice = shown.map { state.levels.workshopLevel(info.key) + $0 }
    }
    let levelNow = state.levels.level(info.key)
    result.levelBefore = levelNow
    let wanted = levelsStillWanted(buy, levelNow: levelNow)
    guard wanted > 0 else {
        result.alreadyThere = true
        result.note = "its \(result.levelByInfo == nil ? "card" : "info") says level \(levelNow): already at the \(buy.aim) this buy was for"
        return result
    }
    var tally = BuyCount(info, start: state.levels.gained(info.key), cash: seen.upgradePanel.cash ?? cashNow())
    var misses = 0, burstSize = 1
    /// Takes a look's count into the levels and the result. Gives the levels newly counted.
    func counted(gained: Int?, cash: Double?) -> Int {
        let got = tally.saw(gained: gained, cash: cash)
        if got > 0 { state.levels.bought(info.key, levels: got, at: Date()) }
        result.levels = tally.levels
        result.cost = tally.cost
        result.taps = tally.taps
        if tally.levels > 0 { result.countedBy = tally.byCash ? "cash" : "price" }
        return got
    }
    while tally.levels < wanted, taps > 0, !stopRequested, !card.maxed {
        let size = min(burstSize, wanted - tally.levels, taps)
        burst(pointIn(seen.window, fx: card.across, fy: card.down), count: size)
        taps -= size
        tally.tapped(size)
        pause(0.25)
        guard let (after, again) = cardAgain(info, table: state.table) else {
            // The taps were sent, and what they bought shows in the cash.
            let file = "upgrade-unread-\(captureStamp().name).png"
            if let shot = look() { writePNG(shot.image, to: "\(outDir)/\(file)") }
            let before = tally.levels
            _ = counted(gained: nil, cash: cashNow())
            result.note = "its card could not be read after \(tally.taps) tap\(tally.taps == 1 ? "" : "s")"
                + (tally.levels > before ? ": the last \(tally.levels - before) counted by the cash" : "") + " (\(file))"
            return result
        }
        result.priceAfter = again.price
        let now = again.maxed ? info.maxLevel - state.levels.workshopLevel(info.key) : gainedOnCard(again, info, levels: state.levels)
        let got = counted(gained: now, cash: after.upgradePanel.cash)
        seen = after
        card = again
        if got > 0 {
            misses = 0
            burstSize = 10
        } else {
            // Nothing bought: too little cash, or taps the game did not take. Once more, then leave it.
            misses += 1
            if misses >= 2 {
                result.note = card.price.map { "a tap at $\(abbreviated($0)) bought nothing" } ?? "a tap bought nothing"
                return result
            }
            burstSize = 1
        }
    }
    return result
}

/// Buys what the plan says, the modal closed and the game paused. Gives what was bought.
func buyPlanned(_ state: UpgradeState, wave: Int) -> (levels: Int, cost: Double, lines: [[String: Any]]) {
    guard let now = multiplierToX1() else {
        say(warning("the upgrade panel was not found, or its multiplier would not go to x1: nothing bought."))
        return (0, 0, [])
    }
    guard let cash = now.panel.cash ?? state.levels.export?.cash, let plan = state.plan(wave: wave, cash: cash), !plan.buys.isEmpty else { return (0, 0, []) }
    var taps = options.upgradeTaps, total = 0, cost = 0.0
    var lines: [[String: Any]] = []
    // Each stat's info pop-up is read once a visit, at its first buy: later rungs go by the count.
    var infoRead: Set<UpgradeKey> = []
    for buy in plan.buys where !stopRequested && taps > 0 {
        guard let info = state.table[buy.key] else { continue }
        let cashBefore = cashNow()
        let result = buyLevels(info, buy: buy, state: state, taps: &taps, checkInfo: !infoRead.contains(buy.key))
        infoRead.insert(buy.key)
        // The cash after, from a look made after: never the one from before the buy.
        let cashAfter = cashNow()
        var line: [String: Any] = ["stat": info.name, "planned": buy.levels, "levels": result.levels, "cost": result.cost,
                                   "level": state.levels.level(info.key), "gained": state.levels.gained(info.key), "taps": result.taps]
        if let before = cashBefore { line["cashBefore"] = before }
        if let after = cashAfter { line["cashAfter"] = after }
        // What the screen itself said: the cash the buy took, and the card's price before and after.
        if let before = cashBefore, let after = cashAfter { line["spent"] = before - after }
        if let price = result.priceBefore { line["priceBefore"] = price }
        if let price = result.priceAfter { line["priceAfter"] = price }
        if let by = result.countedBy { line["countedBy"] = by }
        if let note = result.note { line["note"] = note }
        line["aim"] = buy.aim
        if let level = result.levelBefore { line["levelBefore"] = level }
        if let level = result.levelByInfo { line["levelByInfo"] = level }
        if let level = result.levelByPrice { line["levelByPrice"] = level }
        lines.append(line)
        recordEvent("upgradeBought", line)
        total += result.levels
        cost += result.cost
        let text = "\(info.name) +\(result.levels)" + (result.levels < buy.levels ? " of \(buy.levels)" : "") + " → \(state.levels.level(info.key))"
            + (result.cost > 0 ? " for $\(abbreviated(result.cost))" : "") + (result.note.map { " (\($0))" } ?? "")
        print(timePrefix(stamp()) + (result.levels > 0 ? paint("▲ " + text, .bold, .green) : result.alreadyThere ? paint("  " + text, .dim) : warning(text)))
    }
    state.boughtLevels += total
    state.spent += cost
    state.waiting = plan.waitingFor.map { "\($0.name), \($0.levels) more" + ($0.cost.map { " for $\(abbreviated($0))" } ?? "") }
    if let waiting = plan.waitingFor {
        say(paint("  next: \(waiting.name), \(waiting.levels) more" + (waiting.cost.map { " for $\(abbreviated($0))" } ?? ""), .dim))
    }
    return (total, cost, lines)
}

/// A visit to the panel during the run: the modal is closed and the game paused (as a sweep of
/// STATS does), the plan bought, and the game set going again on STATS.
///
/// `thenSweep`: a sweep of STATS is due as well, and is made under the same pause. The game is
/// then left paused with the modal closed, which is where a sweep begins, and the sweep sets it
/// going again. (They were two pauses, each with its own closing, pausing, speed and opening.)
///
/// `ifAffordable`: no export has said what the cash is (a visit by the preset's `everyWaves`), so
/// the cash is read off the battle screen once the modal is closed, and when it buys nothing of
/// the preset the modal is opened again without pausing the game. A cash that cannot be read is
/// looked for on the panel, as any visit does.
func buyDuringRun(_ state: UpgradeState, why: String, ifAffordable: Bool = false, thenSweep: Bool = false) {
    let began = AwakeClock()
    let wave = driver.wave ?? 0
    let closed = closeModal()
    takeGemsInSight(closed, during: "upgrade visit")
    if ifAffordable, !stopRequested, let cash = closed?.upgradePanel.cash, let plan = state.plan(wave: wave, cash: cash), plan.buys.isEmpty {
        state.lastVisitWave = wave
        state.waiting = plan.waitingFor.map { "\($0.name), \($0.levels) more" + ($0.cost.map { " for $\(abbreviated($0))" } ?? "") }
        if !stopRequested { _ = showStats() }
        nothingKnownSince = nil
        recordEvent("upgradeCheck", ["why": why, "preset": state.preset?.name ?? "", "cash": cash, "waiting": state.waiting ?? "",
                                     "seconds": (began.seconds() * 100).rounded() / 100])
        return
    }
    let pause: SpeedOutcome? = stopRequested ? nil : setSpeed(0, must: false)
    let paused = pause?.isAt(0) ?? false
    state.lastVisitWave = wave
    // Buying goes by a panel that stands still: with the game running, cash and free levels move
    // under the count (2026-12-03, 03:52: the cash fell by what fits no number of levels).
    var result: (levels: Int, cost: Double, lines: [[String: Any]]) = (0, 0, [])
    if paused, !stopRequested {
        result = buyPlanned(state, wave: wave)
    } else if !stopRequested, pause != .battleOver {
        print(timePrefix(stamp()) + warning("upgrades: the game's speed could not be read, so it is not known to be paused: nothing is bought this time."))
    }
    let sweepNext = thenSweep && paused && !stopRequested
    if !sweepNext {
        if !stopRequested, AfterPause.step(pause: pause) == .setSpeedAgain {
            let back = setSpeed(options.gameSpeed, must: false)
            if let text = AfterPause.warning(for: back, after: "to buy upgrades") { print(timePrefix(stamp()) + warning(text)) }
        }
        if !stopRequested, pause != .battleOver { _ = showStats() }
    }
    nothingKnownSince = nil
    // The game stood still for the visit: the wave has not been standing all that time.
    driver.waveSeenAt = Date()
    // Seconds awake: a visit the Mac slept through is not that much longer (`SleepWatch`).
    let seconds = began.seconds()
    if paused { driver.held(seconds) }
    recordEvent("upgradeVisit", ["why": why, "preset": state.preset?.name ?? "", "levels": result.levels, "cost": result.cost,
                                 "seconds": (seconds * 100).rounded() / 100, "paused": paused, "stats": result.lines.count,
                                 "cardPreset": state.cardPreset ?? "", "sweepFollows": sweepNext, "waiting": state.waiting ?? ""])
    if sweepNext { sweepDuringRun(alreadyPaused: true) }
}

/// Whether the set-up's battle is a fresh one, bought for from the workshop levels: begun by
/// RETRY, or caught at wave 1, the wave known. A battle whose wave was not read is taken as met
/// part way: its levels are not the workshop's, and buying waits for an export of its own. (An
/// unread wave was once taken for wave 1, and a battle met at wave 752 bought from the workshop.)
func setUpIsFresh(again: Bool, wave: Int?) -> Bool { again || (wave.map { $0 <= 1 } ?? false) }

/// At the set-up, with the game paused and the modal closed. A battle caught at its start (or
/// begun by RETRY) starts from the workshop levels and buys with its starting cash. One caught
/// later waits for an export of its own: the workshop levels are not its levels. The wave is the
/// one the set-up's WAVE INFO screenshot showed, or else `seenWave` (the modal's title, or the tile).
func buyAtSetUp(_ state: UpgradeState, again: Bool, seenWave: Int? = nil) {
    let began = Date()
    let (tier, titleWave) = titleTierWave(lastPanelKey)
    let wave = titleWave ?? seenWave
    if setUpIsFresh(again: again, wave: wave) {
        state.newBattle(at: began)
        // The battle has no export of its own yet, so the card preset is the last export's. One
        // written while the game ran (five minutes ago at most) is gone by; an older one is not.
        if state.presetIsStale(now: began) {
            let age = state.presetExportAt.map { "written \(ageText(began.timeIntervalSince($0))) ago" } ?? "not there"
            say(paint("upgrades: the game's export is \(age), so the card preset in use is not known; buying waits for its next export", .dim))
            return
        }
    } else {
        _ = state.refresh(tier: tier, wave: wave)
        guard state.levels.export != nil else {
            say(paint("upgrades: the battle was caught " + (wave.map { "at wave \($0)" } ?? "at a wave that could not be read") + "; buying waits for the game's next export of its levels", .dim))
            return
        }
    }
    // Buying goes by what the recogniser reads (the cards, the speed): not while it is failing.
    // (A new battle's levels are set going above all the same.)
    guard state.preset != nil, recogniser.failure == nil else { return }
    state.lastVisitWave = wave ?? 0
    let result = buyPlanned(state, wave: wave ?? 0)
    say(paint("✓", .green) + " upgrades: \(result.levels) level\(result.levels == 1 ? "" : "s") bought at the set-up" + (result.cost > 0 ? " for $\(abbreviated(result.cost))" : ""))
    recordEvent("upgradeVisit", ["why": again ? "retry" : "set-up", "preset": state.preset?.name ?? "", "levels": result.levels, "cost": result.cost,
                                 "cardPreset": state.cardPreset ?? "", "waiting": state.waiting ?? "",
                                 "seconds": (Date().timeIntervalSince(began) * 100).rounded() / 100, "paused": true, "stats": result.lines.count])
}

/// Whether to visit the panel now: the export has just been written (every five minutes) with
/// this battle's levels, and its cash buys something of the preset.
func upgradesDue(_ state: UpgradeState) -> Bool {
    guard recogniser.failure == nil else { return false }
    let (tier, wave) = titleTierWave(lastPanelKey)
    guard state.refresh(tier: tier, wave: wave), let wave = wave, let cash = state.levels.export?.cash,
          let plan = state.plan(wave: wave, cash: cash) else { return false }
    return !plan.buys.isEmpty
}

/// Whether to look at the cash now, by the preset's `everyWaves` (`waveVisitDue`). Not while the
/// card preset the choice went by is too old to buy by, nor when a health look has read the cash
/// this wave: `upgradesDueByCash` has decided already, with the modal left open.
func upgradesDueByWaves(_ state: UpgradeState) -> Bool {
    guard recogniser.failure == nil, let preset = state.preset, !state.presetIsStale(),
          let wave = titleTierWave(lastPanelKey).wave, state.cashSeen?.wave != wave else { return false }
    return waveVisitDue(every: preset.everyWaves, wave: wave, lastVisitWave: state.lastVisitWave, levelsKnown: state.levelsKnown)
}

/// How many waves a visit by the cash waits after the last visit: the preset's `everyWaves`, or
/// else --upgrade-every (5 unless said; 0: none).
func cashVisitEvery(_ preset: UpgradePreset) -> Int { preset.everyWaves ?? options.upgradeEvery }

/// Whether to visit the panel now by the cash a health look read this wave: it buys the next
/// level the preset waits for, and `cashVisitEvery` waves have gone by since the last visit.
/// Until 2026-12-05 a battle was bought for only when the game wrote its export, every five
/// minutes: on the farm of 2026-12-04 the next level was affordable two seconds after each
/// visit (the median), and the cash waited 36 waves for the next.
func upgradesDueByCash(_ state: UpgradeState) -> Bool {
    guard recogniser.failure == nil, let preset = state.preset, !state.presetIsStale(),
          let wave = titleTierWave(lastPanelKey).wave, let seen = state.cashSeen, seen.wave == wave,
          waveVisitDue(every: cashVisitEvery(preset), wave: wave, lastVisitWave: state.lastVisitWave, levelsKnown: state.levelsKnown),
          let plan = state.plan(wave: wave, cash: seen.cash) else { return false }
    return !plan.buys.isEmpty
}

// MARK: - Probes

/// --upgrades-probe: closes the modal if it is open, sets the multiplier to x1, and on each tab
/// prints the cards it reads, scrolling the list down and back. Keeps a picture of each tab.
/// Taps the tabs, the multiplier and the list; never a price.
func probeUpgrades() {
    guard AXIsProcessTrusted() else { fail("--upgrades-probe clicks in the game, which needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil {
        fail("--upgrades-probe cannot click in the background on this system (a function it relies on is missing). Run it with --foreground-clicks instead.")
    }
    if let seen = look(), seen.modalOpen { closeModal() }
    let table = try? loadUpgradeTable()
    guard let x1 = multiplierToX1() else {
        fail("the upgrade panel was not found (is a battle showing, with nothing over it?), or its multiplier would not go to x1.")
    }
    print("multiplier: \(x1.panel.multiplier ?? "?")   cash: \(x1.panel.cash.map { "$" + abbreviated($0) } ?? "not read")")
    for tab in UpgradeTab.allCases where !stopRequested {
        guard var now = showUpgradeTab(tab) else { print("\(tab.heading): the tab would not come up"); continue }
        _ = writePNG(now.look.image, to: "\(outDir)/upgrades-\(tab.rawValue).png")
        print(paint(tab.heading, .bold))
        var printed: Set<String> = []
        var lastNames = ""
        for down in [true, false] {
            for _ in 0..<10 where !stopRequested {
                for card in now.panel.cards where !printed.contains(card.name) {
                    printed.insert(card.name)
                    let info = table.flatMap { cardUpgrade(card, tab: tab, table: $0) }
                    var line = "  " + card.name.padding(toLength: 24, withPad: " ", startingAt: 0)
                    line += (card.value ?? "?").padding(toLength: 14, withPad: " ", startingAt: 0)
                    line += card.maxed ? "Max" : (card.price.map { "$" + abbreviated($0) } ?? "?") + (card.count.map { "  x\($0)" } ?? "")
                    if let info = info, let price = card.price {
                        line += "   row " + (gainedShowing(price, info, from: 0, within: info.prices.count).map(String.init) ?? "?")
                    } else if info == nil {
                        line += paint("   (no such upgrade)", .yellow)
                    }
                    print(line)
                }
                let names = now.panel.cards.map(\.name).joined(separator: "|")
                if names == lastNames { break }
                lastNames = names
                scrollUpgradeList(now.look.window, down: down)
                guard let again = panelLook() else { break }
                now = again
            }
            lastNames = ""
        }
    }
    _ = showUpgradeTab(.attack)
}

/// --upgrades-plan: the levels the export gives, and what the preset would buy now. Clicks nothing.
func showUpgradePlan(_ asked: String) {
    let table: UpgradeTable, presets: [String: UpgradePreset]
    do {
        table = try loadUpgradeTable()
        presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: table)
    } catch {
        fail("--upgrades-plan: \(error)")
    }
    guard let path = findGameExport(), let export = readGameExport(path) else { fail("--upgrades-plan: the game's export (tool_export.json) was not found or could not be read.") }
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    print("export: \(path)")
    print("written \(formatter.string(from: export.writtenAt)); round \(export.roundActive == true ? "on" : "not on"), tier \(export.tier.map(String.init) ?? "?"), wave \(export.wave.map(String.init) ?? "?"), cash \(export.cash.map { "$" + abbreviated($0) } ?? "?"), card preset \(export.cardPreset ?? "?")")
    var levels = RunLevels(table: table, workshopFrom: export, at: export.writtenAt)
    if export.roundActive == true { levels.adopt(export, table: table) }
    let age = Date().timeIntervalSince(export.writtenAt)
    print("the export is \(ageText(age)) old" + (age > exportStaleAfter ? paint(" (the game writes one every five minutes while it runs: this one is from before)", .yellow) : ""))
    if !export.cardPresetNames.isEmpty {
        print("card presets, and the upgrade preset each is bought by:")
        for name in export.cardPresetNames {
            let serves = choosePreset("auto", from: presets, cardPreset: name).preset
            let inUse = presetNameKey(name) == presetNameKey(export.cardPreset ?? "")
            print("  " + (inUse ? "▸ " : "  ") + name.padding(toLength: 18, withPad: " ", startingAt: 0) + (serves?.name ?? paint("none: buys nothing", .dim)))
        }
    }
    let chosen = choosePreset(asked, from: presets, cardPreset: export.cardPreset)
    guard let preset = chosen.preset else { fail("--upgrades-plan: \(chosen.why)") }
    print("preset \(preset.name) (\(chosen.why)): free upgrades counted on for \(preset.freeHorizonWaves) waves, $\(abbreviated(preset.keepCash)) kept"
          + (preset.everyWaves.map { ", a visit every \($0) wave\($0 == 1 ? "" : "s")" } ?? ", a visit when the export is written"))
    print("")
    print("  " + "upgrade".padding(toLength: 24, withPad: " ", startingAt: 0) + "workshop   run   gained   free/wave   target")
    for entry in preset.buy {
        guard let info = table[entry.key] else { continue }
        let rate = levels.freeRate(entry.key).map { String(format: "%.3f", $0) } ?? "-"
        print("  " + info.name.padding(toLength: 24, withPad: " ", startingAt: 0)
              + padLeft(String(levels.workshopLevel(entry.key)), 8) + padLeft(String(levels.level(entry.key)), 6)
              + padLeft(String(levels.gained(entry.key)), 9) + padLeft(rate, 12)
              + padLeft(entry.to.map(String.init) ?? "max", 9) + (entry.fromWave.map { " from W\($0)" } ?? ""))
    }
    print("")
    let plan = planPurchases(preset, table: table, levels: levels, wave: export.wave ?? 0, cash: export.cash ?? 0)
    if plan.buys.isEmpty { print("Nothing to buy now.") }
    for buy in plan.buys {
        print(paint("  buy \(buy.name) +\(buy.levels) (\(buy.fromLevel) → \(buy.fromLevel + buy.levels)) for $\(abbreviated(buy.cost))", .green))
    }
    for note in plan.notes { print(paint("  " + note, .dim)) }
    if let waiting = plan.waitingFor {
        print("  then waiting for \(waiting.name): \(waiting.levels) more" + (waiting.cost.map { " for $\(abbreviated($0))" } ?? ""))
    }
}

/// --upgrades-read <picture>: the upgrade panel a kept picture shows, as the driver would read it.
func readUpgradePicture(_ path: String) {
    guard let image = loadImage(path) else { fail("could not read \(path)") }
    let words = recognise(image)
    let panel = readUpgradePanel(words)
    let table = try? loadUpgradeTable()
    print("tab: \(panel.tab?.rawValue ?? "none")   multiplier: \(panel.multiplier ?? "?")   cash: \(panel.cash.map { "$" + abbreviated($0) } ?? "?")")
    // The speed control, both ways the driver reads it, and every word the recogniser gave where it is.
    let inStrip = words.filter { speedStrip.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }.map { "\"\($0.text)\"" }.joined(separator: " ")
    print("speed: \(speedWord(in: words).map { "x\($0.value)" } ?? "not read") among the window's words, \(speedInStrip(image).map { "x\($0.value)" } ?? "not read") from its strip alone   (words there: \(inStrip))")
    for card in panel.cards {
        let info = table.flatMap { table in panel.tab.flatMap { cardUpgrade(card, tab: $0, table: table) } }
        print("  " + card.name.padding(toLength: 24, withPad: " ", startingAt: 0) + (card.value ?? "?").padding(toLength: 14, withPad: " ", startingAt: 0)
              + (card.maxed ? "Max" : (card.price.map { "$" + abbreviated($0) } ?? "?")) + (card.count.map { "  x\($0)" } ?? "")
              + (info == nil ? paint("   (no such upgrade)", .yellow) : String(format: "   at %.3f, %.3f", card.across, card.down)))
    }
}
