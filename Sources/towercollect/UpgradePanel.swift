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
// the button says how many levels a tap buys. The tool reads levels at x1, where the price is one
// level's, and buys many at x10 and x100 (`buyBySteps`), where it is that many levels' together.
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

/// Where the choice `label` may be tapped, by the places just read and those of the looks before; nil while
/// the row may still be moving.
///
/// The row slides in from the right, and by the time a tap goes out it has arrived: tapped where it was read
/// on its way, x100 picked x10, and x10 picked x5. On 2026-12-26 x100 was read at 0.555 and 0.443 and x10 at
/// 0.660 and 0.547, 46 of that day's 178 taps on a choice were off every resting place, and ten buys went a
/// level a tap for it. So a choice is tapped only where it rests; or, on a window of another shape, where
/// three looks running have it in the same place (two may fall close together, with the row still on its
/// way). One that was not read is tapped where it rests when those that were read are at theirs.
func multiplierChoicePlace(_ label: String, read: [String: Double], before: [[String: Double]] = []) -> Double? {
    guard let rest = multiplierChoiceAcross[label] else { return nil }
    func rests(_ choice: String, at across: Double) -> Bool { multiplierChoiceAcross[choice].map { abs($0 - across) <= 0.02 } ?? false }
    guard let across = read[label] else { return !read.isEmpty && read.allSatisfy { rests($0.key, at: $0.value) } ? rest : nil }
    if rests(label, at: across) { return across }
    let last = before.suffix(2)
    return last.count == 2 && last.allSatisfy { look in look[label].map { abs($0 - across) <= 0.01 } ?? false } ? across : nil
}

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
    /// Every card reads DISABLED: the tab a Dissonant run goes without. (On high tiers a Saboteur
    /// does the same to a tab for a while.) No card is given then: the name, the value and the
    /// price under the word are dimmed, and nothing can be bought.
    var disabled = false
    /// The cash at the top left.
    var cash: Double? = nil
}

/// A multiplier's label as the game writes it: "Max", "x1", "x100".
func multiplierLabel(_ text: String) -> String? {
    guard firstMatch(#"^(x\s?\d+|max)$"#, in: text) != nil else { return nil }
    return text.lowercased() == "max" ? "Max" : text.replacingOccurrences(of: " ", with: "").lowercased()
}

/// The cash the battle screen shows, read from its own part of a picture alone, as the cash's
/// lane reads it (Cash.swift). Nil when it does not read.
func cashOnBattleScreen(_ image: CGImage) -> Double? {
    cashIn(recogniseParts(image, [hudRegion]))?.value
}

/// What words of the battle screen show of the upgrade panel. A screen with neither its heading
/// nor the multiplier choices shows none of it (the modal is open, or a pop-up is over it).
func readUpgradePanel(_ words: [Word]) -> UpgradePanelView {
    struct Spot { let text: String; let across: Double; let down: Double; let word: Word }
    let spots = words.map { Spot(text: latin($0.text.trimmingCharacters(in: .whitespaces)), across: Double($0.box.midX), down: Double(1 - $0.box.midY), word: $0) }
    var view = UpgradePanelView()
    // The cash: "$ 4.91M" at the top left, read as the cash's lane reads it (`cashIn`): the "$" by
    // where it stands, so that "Interest: $5.00K" under it is never taken for the cash. (The panel
    // had a reader of its own without that, and the visits plan their buys from it.)
    view.cash = cashIn(words)?.value
    let headingDown: Double
    if let heading = spots.first(where: { firstMatch(#"^(ATTACK|DEFENSE|UTILITY)\s*UPGRADES$"#, in: $0.text) != nil }) {
        headingDown = heading.down
        // The tab is the heading's first word as the pattern found it: read with no space
        // ("ATTACKUPGRADES"), a split on the space gave none, and nothing was bought.
        view.tab = UpgradeTab(rawValue: firstMatch(#"^(ATTACK|DEFENSE|UTILITY)\s*UPGRADES$"#, in: heading.text).map { $0[1].lowercased() } ?? "")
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
    // (Two at the least: the panel shows two cards to a row, and one misread word is not a tab. The
    // word is written over the card's name, and the two are read as one: "BOUNDISABLED™ Rang",
    // "SUPSDISABLÈD® Mult", on the Attack-off run of 2026-12-15.)
    if below.filter({ firstMatch(#"(?i)DISABL"#, in: $0.text) != nil }).count >= 2 {
        view.disabled = true
        return view
    }
    for (column, buttonX) in cardButtonX.enumerated() {
        // A button's lower line: a price, or "Max", on a card that shows whole.
        let ends = below.filter { abs($0.across - buttonX) < 0.08 && ($0.text.hasPrefix("$") || $0.text.lowercased() == "max")
            && $0.down > headingDown + cardBelowHeading && $0.down < cardsEndDown }
        for end in ends {
            // "Max" is also the multiplier's label: only one under a value is a card's.
            // The value: the lowest line over the price, its words joined ("x1.0877" "/ m"). Never
            // the "xN" the Max multiplier writes over the button: a value has decimals.
            let overWords = below.filter { abs($0.across - buttonX) < 0.08 && $0.down < end.down - 0.015 && $0.down > end.down - 0.06 && !$0.text.hasPrefix("$")
                && firstMatch(#"^[xX]\d+$"#, in: $0.text) == nil }
            let lowest = overWords.max { $0.down < $1.down }
            let over = lowest.map { low in
                (text: overWords.filter { abs($0.down - low.down) < 0.01 }.sorted { $0.across < $1.across }.map(\.text).joined(separator: " "), down: low.down)
            }
            let isMax = end.text.lowercased() == "max"
            if isMax, over == nil { continue }
            let nameSpots = below.filter { cardNameSpan[column].contains($0.across) && $0.down > end.down - 0.06 && $0.down < end.down + 0.005 }
                .sorted { $0.down < $1.down }
            let lines = nameSpots.map(\.text)
            guard !lines.isEmpty else { continue }
            let count = below.first { $0.across > buttonX + 0.03 && $0.across < buttonX + 0.1 && $0.down < end.down - 0.03 && $0.down > end.down - 0.08 }
                .flatMap { firstMatch(#"^x(\d+)$"#, in: $0.text) }.flatMap { Int($0[1]) }
            // The price: the "$" word and any words right of it on its line, in the button, as one
            // figure. The recogniser can split "$131.03K" at its point into "$131" and ".03K".
            let priceText = ([end] + below.filter { $0.across > end.across && abs($0.across - buttonX) < 0.08 && abs($0.down - end.down) < 0.01
                && !$0.text.hasPrefix("$") && $0.text.lowercased() != "max" }.sorted { $0.across < $1.across }).map(\.text).joined()
            view.cards.append(UpgradeCard(name: lines.joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression),
                                          column: column, across: end.across, down: end.down, value: over?.text,
                                          price: isMax ? nil : cashShown(priceText), count: count, maxed: isMax,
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
    private(set) var presets: [String: UpgradePreset]
    /// The file the presets were read from, and when it was last written as they were: read again when it has been
    /// written since (`readPresetsAgain`). None for presets given outright (a test's).
    var presetsFile: (path: String, writtenAt: Date?)? = nil
    /// What --upgrades asked for: a preset's name, or "auto". (The phone may ask for another
    /// during the run: RemoteCommands.swift.)
    var asked: String
    var preset: UpgradePreset? = nil
    var presetWhy = ""
    /// What kind of battle is in hand, as far as is known: what the tool started, or an export of
    /// the battle (`refresh`), or a tab seen DISABLED while neither has said (`sawDisabled`).
    private(set) var kind: BattleKind
    /// The card preset the choice went by, and when the export that named it was written.
    var cardPreset: String? = nil
    var presetExportAt: Date? = nil
    var exportPath: String?
    /// When the export was last read.
    var exportReadAt: Date? = nil
    /// The export read and not taken (not read through, or not this battle's by its wave): which one, how often
    /// it has been tried, and when it is read again (`refresh`).
    var exportNotTaken: (written: Date, tries: Int, notBefore: Date)? = nil
    static let mostExportTries = 4
    var levels: RunLevels
    var battleBegan: Date? = nil
    /// Cards not found on their tab this battle: a stat not unlocked shows none.
    var unavailable: Set<UpgradeKey> = []
    /// The cards found on their tabs this battle, and each one's searches that failed in a row
    /// since (`CardMiss`).
    var cardsFound: Set<UpgradeKey> = []
    var cardMisses: [UpgradeKey: Int] = [:]
    /// Buys in a row that could not be made at x10 or x100 (`StepsBought.refused`), and whether the
    /// battle is bought for at x1 alone from here on.
    private(set) var stepRefusals = 0
    private(set) var stepsOff = false
    static let mostStepRefusals = 3
    /// The entry the last plan stopped at for want of cash, as it is said ("Damage, 132 more for $154.64M").
    var waiting: String? = nil
    /// What the tool has bought this run, by name.
    var boughtLevels = 0
    var spent = 0.0
    /// The wave of the last visit to the panel this battle, or of the last look at the cash that
    /// found nothing to buy: where the preset's `everyWaves` counts from.
    var lastVisitWave: Int? = nil
    /// The driver's trip (`driver.tripsBegun`) at the last visit: visits by the cash are at least
    /// --upgrade-every waves shown apart (`cashVisitAllowed`).
    var lastVisitTrip: Int? = nil
    /// The stats whose info pop-up has been read this battle: it is read again only when the
    /// card's price is not one the table has near the counted level, or says fewer.
    var infoRead: Set<UpgradeKey> = []
    /// Every lab's level by the newest export read (labs go with the account, not the battle):
    /// the interest reserve goes by the Interest and Max Interest labs.
    var researchLevels: [Int] = []
    /// What has been said of the interest reserve, so each is said once.
    var interestSaid: Set<String> = []
    /// Whose turn it is this battle, for a preset whose stats take turns (`bracketMinutes`).
    var turns = BracketTurns()

    /// Whether this battle's levels are known: it was seen from its start, or an export of it has
    /// been read.
    var levelsKnown: Bool { battleBegan != nil || levels.export != nil }

    init(table: UpgradeTable, presets: [String: UpgradePreset], asked: String, exportPath: String?, kind: BattleKind = .unknown) {
        self.table = table
        self.presets = presets
        self.asked = asked
        self.kind = kind
        self.exportPath = exportPath
        let export = exportPath.flatMap { readGameExport($0)?.withWorkshopNow().export }
        levels = RunLevels(table: table, workshopFrom: export, at: Date())
        choose(from: export, announce: false)
    }

    /// Reads the presets file again where it has been written since it was read: at each battle's start, and when a
    /// preset is asked for that is not among those read. True when it was read. A file the tool cannot take (the Mac
    /// app's editor has each read through before it is saved, a text editor does not) leaves the presets as they
    /// were, and says so.
    ///
    /// Until 2026-12-27 the presets were read once, as the run started, and the Mac app said so. But the perks and a
    /// Dissonant run's cards were read from the file before every battle (PerkLoadout.swift, CardLoadout.swift): a
    /// preset changed during a capture had its new perks set and its old list bought by, and one added and named for
    /// a battle of the queue was refused ("There is no upgrade preset named …") with nobody told.
    @discardableResult
    func readPresetsAgain() -> Bool {
        guard let file = presetsFile, let written = modifiedAt(file.path), written != file.writtenAt else { return false }
        presetsFile?.writtenAt = written
        do {
            presets = try loadPresets(file.path, table: table)
            print(timePrefix(stamp()) + paint("Upgrades: the presets were read again, as they were saved during the run.", .dim))
            return true
        } catch {
            print(timePrefix(stamp()) + warning("Upgrades: the presets file was changed and cannot be read (\(error)): the presets stay as they were."))
            return false
        }
    }

    /// Picks the preset again: a Dissonant run's own, or with "auto" the one that answers to the card preset in use. A
    /// change is said and recorded (`upgradePreset` in events.jsonl): to another preset, to
    /// none, or from one reason for none to another. The first choice is said by whoever
    /// starts the upgrades.
    func choose(from written: GameExport?, announce: Bool = true) {
        // (The card preset as it is now, where the tool set or saw it after the export was written: GameMenu.swift.)
        let export = written?.withCardsNow()
        if let labs = export?.researchLevels, !labs.isEmpty { researchLevels = labs }
        if let enhancements = export?.utilityEnhancements, enhancements.contains(where: { $0 > 0 }) {
            sayOnce("enhancements", paint("Upgrades: the account has utility enhancements; the Cash one raises max interest, which the interest reserve does not count", .dim))
        }
        let chosen = choosePreset(asked, from: presets, cardPreset: export?.cardPreset, kind: kind, tournament: driver.tournament.isTournament)
        cardPreset = export?.cardPreset
        presetExportAt = export?.writtenAt
        // What the phone shows and chooses from (RemoteProtocol.swift).
        let names = presets.keys.sorted()
        remoteFacts.withLock {
            if let export = export {
                $0.cardPreset = export.cardPreset
                $0.cardPresets = export.cardPresetNames
                if !export.workshopPresetNames.isEmpty {
                    $0.workshopPreset = export.workshopPreset
                    $0.workshopPresets = export.workshopPresetsSaved
                }
            }
            $0.upgradePreset = chosen.preset?.name
            $0.upgradePresetWhy = chosen.why
            $0.upgradePresets = names
            $0.upgradePresetPerks = remotePerks(of: presets)
        }
        let changed = chosen.preset?.name != preset?.name || (chosen.preset == nil && chosen.why != presetWhy)
        // (The same preset, read again from a file saved since: it has what the file has now, and nothing is said.)
        guard changed else { if let same = chosen.preset { preset = same }; return }
        let before = preset?.name
        preset = chosen.preset
        presetWhy = chosen.why
        guard announce else { return }
        print(timePrefix(stamp()) + (chosen.preset.map { paint("▲ Now buying by upgrade preset \($0.name) (\(chosen.why))", .bold) }
            ?? warning("No upgrade preset to buy by now (\(chosen.why)). Nothing is bought until there is one.")))
        fflush(stdout)
        recordEvent("upgradePreset", ["from": before ?? "", "to": chosen.preset?.name ?? "", "why": chosen.why, "cardPreset": export?.cardPreset ?? ""])
    }

    /// How the choice was made, with the age of the export it went by when the card preset made it.
    func presetReason(now: Date = Date()) -> String {
        guard byCardPreset, let at = presetExportAt else { return presetWhy }
        return "\(presetWhy), by the export written \(ageText(now.timeIntervalSince(at))) ago"
    }

    /// Whether the choice is the card preset's: asked for as "auto", and not a Dissonant run's own.
    private var byCardPreset: Bool { upgradesAskedAuto(asked) && preset?.dissonant == nil }

    /// Whether the card preset is known too long ago to buy by: the choice is the card preset's
    /// ("auto") and the export that named it is older than the game leaves one while it runs.
    func presetIsStale(now: Date = Date()) -> Bool {
        guard byCardPreset else { return false }
        guard let at = presetExportAt else { return true }
        return now.timeIntervalSince(at) > exportStaleAfter
    }

    /// A battle the tool did not see begin, though the title's wave went down (a battle started
    /// again by hand and caught later than its start, or a title misread lower): its levels are
    /// not the workshop's and not known until an export of it is read, and nothing is bought by
    /// the workshop's meanwhile.
    func metPartWay() {
        kind = .unknown
        let export = exportPath.flatMap(readExportNow)
        levels = RunLevels(table: table, workshopFrom: export, at: Date())
        battleBegan = nil
        unavailable = []
        cardsFound = []
        cardMisses = [:]
        (stepRefusals, stepsOff) = (0, false)
        lastVisitWave = nil
        lastVisitTrip = nil
        // (What the last battle waited for is not this one's: its first visit said it until 2026-12-28.)
        waiting = nil
        infoRead = []
        turns = BracketTurns()
        choose(from: export)
    }

    /// How a buy at x10 or x100 went. One whose taps did what they should not have ends them for the battle at
    /// once; one that was never begun (the multiplier or the price not read as it should be) is tried again at
    /// the next buy, and ends them after three in a row, as one misread price says little.
    func stepsWent(refused: Bool, taps wrong: Bool) {
        stepRefusals = refused ? stepRefusals + 1 : 0
        if wrong || stepRefusals >= Self.mostStepRefusals { stepsOff = true }
    }

    /// A new battle: the levels start again from the workshop's. `kind` is what the tool started,
    /// when it started it: the export there is at a battle's start is of the battle before.
    func newBattle(at date: Date = Date(), kind: BattleKind = .unknown) {
        self.kind = kind
        // The presets as the file has them now: saved from the Mac app during the run, they are this battle's.
        readPresetsAgain()
        // (After a Workshop preset was switched at the main menu, the export before the battle has the
        // preset before: WorkshopPresets.swift.)
        let export = exportPath.flatMap(readExportNow)
        levels = RunLevels(table: table, workshopFrom: export, at: date)
        battleBegan = date
        unavailable = []
        cardsFound = []
        cardMisses = [:]
        (stepRefusals, stepsOff) = (0, false)
        lastVisitWave = nil
        lastVisitTrip = nil
        // (What the last battle waited for is not this one's: its first visit said it until 2026-12-28.)
        waiting = nil
        infoRead = []
        turns = BracketTurns()
        choose(from: export)
    }

    /// Reads the export when it has been written since it was last read, and takes its levels if
    /// it is of this battle. True when it did.
    ///
    /// An export that was not taken is read again, a few times: one caught half written cannot be read, and one a
    /// wave or two ahead of where the driver is does not look like this battle's yet. (Marked as read at its first
    /// reading until 2026-12-27, either was let go until the game wrote its next, five minutes on. Seen in the code.)
    func refresh(tier: Int?, wave: Int?, now: Date = Date()) -> Bool {
        if exportPath == nil { exportPath = findGameExport() }
        guard let path = exportPath, let at = modifiedAt(path) else { return false }
        if at == exportReadAt {
            guard let again = exportNotTaken, again.written == at, again.tries < UpgradeState.mostExportTries, now >= again.notBefore else { return false }
        }
        exportReadAt = at
        func notTaken(after seconds: Double) {
            exportNotTaken = (at, (exportNotTaken?.written == at ? exportNotTaken!.tries : 0) + 1, now.addingTimeInterval(seconds))
        }
        guard let export = readExportNow(path) else { notTaken(after: 1); return false }
        let belongs = exportBelongs(export, battleBegan: battleBegan, tier: tier, wave: wave)
        if belongs, let said = export.battleKind { kind = said }
        choose(from: export)
        guard belongs else { notTaken(after: 15); return false }
        exportNotTaken = nil
        levels.adopt(export, table: table)
        keepExport(export)
        // The stats the cards showed since the last line, before levels move on.
        writeTowerStats(why: "export")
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
        preset.map { planPurchases($0, table: table, levels: levels, wave: wave, cash: cash, unavailable: unavailable.union(table.keys(on: kind.disabledTab)),
                                   interest: interestReserve(), turns: turns) }
    }

    /// A tab of the panel read DISABLED. While nothing better has said what kind of battle this is (a
    /// battle started by hand, before its first export), it is a Dissonant run without that tab. Once
    /// the kind is known it says nothing: on high tiers a Saboteur disables a tab for a while.
    func sawDisabled(_ tab: UpgradeTab) {
        guard kind == .unknown, let without = DissonantTab(tab) else { return }
        kind = .dissonant(without)
        choose(from: exportPath.flatMap(readGameExport))
    }

    /// The cash a wave's most interest needs, by the Interest / Wave level counted now and the labs
    /// of the newest export. Nil when the table has no interest (written before it was added).
    func interestReserve() -> InterestReserve? {
        guard let interest = table.interest else {
            sayOnce("no table", warning("Upgrades: the table of the game's upgrades is from before it said what interest needs, so no cash is held for it."))
            return nil
        }
        guard let info = table.named(interest.upgrade) else { return nil }
        if researchLevels.isEmpty {
            sayOnce("no labs", paint("Upgrades: no export has given the labs' levels yet: the interest reserve counts them at 0", .dim))
        }
        return interest.reserve(level: levels.level(info.key), labs: researchLevels)
    }

    /// The game's export, with the Workshop's levels as they are now: one written before the tool
    /// switched the Workshop preset has the preset before, and the levels it keeps for the one
    /// switched to stand in for its own.
    private func readExportNow(_ path: String) -> GameExport? {
        guard let read = readGameExport(path)?.withWorkshopNow() else { return nil }
        if let preset = read.fromPreset {
            sayOnce("workshop \(captureStampName(read.export.writtenAt))",
                    paint("Upgrades: the game's export was written before the Workshop was switched to \(preset): the levels it keeps for \(preset) are taken", .dim))
        }
        return read.export
    }

    private func sayOnce(_ key: String, _ text: String) {
        guard !interestSaid.contains(key) else { return }
        interestSaid.insert(key)
        say(text)
    }
}

/// The tier and wave the driver's title shows ("Tier7-Wave691").
func titleTierWave(_ key: String?) -> (tier: Int?, wave: Int?) {
    guard let key = key, let m = firstMatch(#"Tier(\d+)-Wave(\d+)"#, in: key) else { return (nil, nil) }
    return (Int(m[1]), Int(m[2]))
}

/// The upgrades the run buys, where there are any to buy: the driver's own, while buying is on.
var buyingUpgrades: UpgradeState? { driver.buying ? driver.upgrades : nil }

/// What a run needs to buy upgrades: the in-run table, the presets, and the game's export where
/// it is found. Thrown: the table or the presets could not be read.
func loadUpgrades(_ asked: String) throws -> UpgradeState {
    let table = try loadUpgradeTable()
    let file = options.upgradePresets ?? upgradePresetsPath, written = modifiedAt(file)
    let presets = try loadPresets(file, table: table)
    let path = findGameExport()
    if path == nil { say(warning("Upgrades: the game's export was not found. Levels start from 0 until it is.")) }
    let state = UpgradeState(table: table, presets: presets, asked: asked, exportPath: path, kind: driver.battleKind)
    state.presetsFile = (file, written)
    return state
}

/// --upgrades: everything the run needs to buy, or the run ends here saying what is missing.
func startUpgrades(_ asked: String) -> UpgradeState? {
    let state: UpgradeState
    do {
        state = try loadUpgrades(asked)
    } catch {
        // On by default and not asked for: the run goes on without buying.
        guard options.upgradesByDefault else { fail("Upgrades cannot be bought: \(error)") }
        say(warning("Upgrades: \(error). Nothing is bought in this run."))
        return nil
    }
    // A preset asked for by name has to be there: a name misspelt would otherwise buy nothing all run.
    if !upgradesAskedAuto(asked), state.preset == nil { fail("Upgrades cannot be bought: \(state.presetWhy)") }
    say(state.preset.map { paint("✓", .green) + " upgrades: preset \($0.name) (\(state.presetReason())), \($0.buy.count) entries" }
        ?? warning("Upgrades: no upgrade preset to buy by (\(state.presetReason())). Nothing is bought until there is one."))
    recordEvent("upgradePreset", ["from": "", "to": state.preset?.name ?? "", "why": state.presetWhy, "cardPreset": state.cardPreset ?? ""])
    if let interest = state.interestReserve() { say(paint("✓", .green) + " upgrades: " + interest.text + ", never spent") }
    return state
}

// MARK: - Working the panel

/// A look at the battle screen with the panel showing, or nil (the modal is open, a pop-up).
func panelLook() -> (look: Look, panel: UpgradePanelView)? {
    let clock = TimedScope("upgrade: panel look"); defer { clock.end() }
    // The panel's part of the window and the cash's, read: not the whole window (the battle above
    // the panel and the bar have nothing it needs), about half the time.
    guard let window = findWindow(owner: options.app), let image = picture(of: window) else { return nil }
    clickWindow = window
    let words = recogniseParts(image, [upgradePanelRegion]) + recogniseParts(image, [hudRegion])
    let seen = Look(window: window, image: image, words: words)
    if options.stats { hudReader.take(words: words, hudPlace(at: captureStamp().name)) }
    let panel = seen.upgradePanel
    // Every card's value goes into the battle's stats (TowerStats.swift).
    noteTowerStats(panel)
    if panel.disabled, let tab = panel.tab { driver.upgrades?.sawDisabled(tab) }
    return panel.headingDown == nil ? nil : (seen, panel)
}

/// The part of the window the upgrade panel is in, in the recogniser's fractions: its heading
/// (0.64 down on a window 1284 × 1902), the cards and the tab icons under them.
let upgradePanelRegion = CGRect(x: 0, y: 0, width: 1, height: 0.41)

/// The strip of the panel's heading and multiplier, in the recogniser's fractions: what changes
/// when its tab or its multiplier does.
func panelHeadingRegion(_ panel: UpgradePanelView) -> CGRect {
    let down = panel.headingDown ?? 0.64
    return CGRect(x: 0, y: 1 - down - 0.03, width: 1, height: 0.06)
}

/// The part of the panel's list the cards scroll in, in the recogniser's fractions.
let upgradeListRegion = CGRect(x: 0, y: 0.04, width: 1, height: 0.28)

/// Closes the multiplier choices if they are open, by picking the one in use again. Gives the
/// look after, with the heading back.
func closeMultiplierChoices(_ now: (look: Look, panel: UpgradePanelView)) -> (look: Look, panel: UpgradePanelView)? {
    guard now.panel.choices != nil, let at = now.panel.multiplierAt else { return now }
    tapUntilChanged(pointIn(now.look.window, fx: at.across, fy: at.down), region: panelHeadingRegion(now.panel), label: "the multiplier choices closed", in: now.look.window, purpose: .panel)
    return panelLook()
}

/// Taps the tab's icon until the panel's heading names it, and sets that tab's multiplier to x1:
/// each tab keeps its own (2026-12-02: attack at x1, defense and utility still at Max).
func showUpgradeTab(_ tab: UpgradeTab) -> (look: Look, panel: UpgradePanelView)? {
    for attempt in 0..<4 where !stopRequested {
        guard let seen = panelLook(), let now = closeMultiplierChoices(seen) else { pause(0.3); continue }
        if now.panel.tab == tab { return now.panel.multiplier == "x1" ? now : multiplierToX1() }
        if attempt == 3 { break }
        // An icon is tapped only with the heading naming another tab. With it unread (the
        // multiplier's choices still over it), the tab showing could be the one asked for, and a
        // tap on the icon of the tab that is open folds the panel away: the choices are closed
        // again instead, on the next look.
        guard now.panel.tab != nil else { continue }
        tapUntilChanged(pointIn(now.look.window, fx: upgradeTabAcross[tab]!, fy: upgradeTabsDown), region: panelHeadingRegion(now.panel), label: "the panel's tab", in: now.look.window, purpose: .panel)
    }
    return nil
}

/// Sets the multiplier to x1, where levels are read and bought one by one.
func multiplierToX1() -> (look: Look, panel: UpgradePanelView)? { setPanelMultiplier("x1") }

/// Sets the multiplier of the tab showing: its button opens the row of choices, and `label` ("x1",
/// "x10", "x100") is picked there, once the row stands still (`multiplierChoicePlace`). Six taps at the most, and
/// the looks that only wait for the row are counted apart. `evenStopping`: with a stop asked for too, to leave
/// the panel at x1.
func setPanelMultiplier(_ label: String, evenStopping: Bool = false) -> (look: Look, panel: UpgradePanelView)? {
    guard multiplierChoiceAcross[label] != nil else { return nil }
    let clock = TimedScope("upgrade: the multiplier set"); defer { clock.end() }
    var taps = 0, before: [[String: Double]] = []
    for _ in 0..<24 where taps < 6 && (evenStopping || !stopRequested) {
        guard let now = panelLook() else { pause(0.3); continue }
        if let choices = now.panel.choices, let down = now.panel.headingDown {
            guard let across = multiplierChoicePlace(label, read: choices, before: before) else {
                before.append(choices)
                pause(0.15)
                continue
            }
            before = []
            taps += 1
            tapUntilChanged(pointIn(now.look.window, fx: across, fy: down), region: panelHeadingRegion(now.panel), label: "the multiplier picked", in: now.look.window, purpose: .panel)
            continue
        }
        if now.panel.multiplier == label { return now }
        guard let at = now.panel.multiplierAt else { return nil }
        before = []
        taps += 1
        tapUntilChanged(pointIn(now.look.window, fx: at.across, fy: at.down), region: panelHeadingRegion(now.panel), label: "the multiplier choices opened", in: now.look.window, purpose: .panel)
    }
    return nil
}

/// Drags the list `by` of the window's height (a row and a half unless told: about 0.1 a row),
/// 0.2 at the most: `down` brings later cards up. Both ends of the drag stay inside the list,
/// which runs from under the panel's heading (0.67 down) to over the tab icons: a drag that began
/// at 0.66, on the heading, moved nothing, and the list was taken to be at its end (2026-12-05,
/// Health "not found" on the Defense tab). The drag eases out at its end so that the list keeps
/// little of its speed, and the list is watched until it is still (it was a fixed 0.35 s).
func scrollUpgradeList(_ window: GameWindow, down: Bool, by: Double = 0.16) {
    let low = 0.92, high = low - min(0.2, max(0.04, by))
    drag(from: pointIn(window, fx: listDragAcross, fy: down ? low : high), to: pointIn(window, fx: listDragAcross, fy: down ? high : low), settle: 0, slowing: true)
    if waitUntilStill("the upgrade list", region: upgradeListRegion, frames: 2, deadline: 0.6, in: window) == nil { pause(0.05) }
}

/// How far the panel's list must move for the card at `target` (its place in the tab's order,
/// two cards a row) to come into view, as a fraction of the window's height (positive: later
/// cards come up), from the cards showing (each with its place and how far down it is). Nil when
/// fewer than two rows show, so the rows' spacing is not known.
func upgradeListDistance(to target: Int, showing: [(index: Int, down: Double)]) -> Double? {
    let rows = Dictionary(grouping: showing, by: { $0.index / 2 }).mapValues { cards in cards.map(\.down).reduce(0, +) / Double(cards.count) }
    let ordered = rows.sorted { $0.key < $1.key }
    guard ordered.count >= 2, let first = ordered.first, let last = ordered.last, last.key > first.key else { return nil }
    let pitch = (last.value - first.value) / Double(last.key - first.key)
    guard pitch > 0.02 else { return nil }
    let row = target / 2
    // The middle of the rows showing is where the card is brought.
    let middleRow = Double(first.key + last.key) / 2, middleDown = (first.value + last.value) / 2
    let targetDown = middleDown + (Double(row) - middleRow) * pitch
    return targetDown - middleDown
}

/// Brings an upgrade's card into view on its tab, scrolling towards it, and gives it. Nil when it
/// is not on the tab (not unlocked) or could not be read.
///
/// Cards are in the tab's order, so the cards showing say which way it is. When they do not (none
/// of them is known), the list is searched down and then up. A list that stops moving the way the
/// card must be is at its end: the card is not there.
func findCard(_ info: UpgradeInfo, table: UpgradeTable) -> (look: Look, card: UpgradeCard)? {
    if case .found(let look, let card) = searchCard(info, table: table) { return (look, card) }
    return nil
}

/// What a search for an upgrade's card came to.
enum CardSearch {
    case found(Look, UpgradeCard)
    /// The tab's list was gone through to its end, its cards read, and the card is not among them.
    case notOnTab
    /// The search did not get that far: the tab would not show, or the panel was not read.
    case unread
    /// The tab reads DISABLED: its cards are there and none can be bought.
    case disabled
}

/// What a card not found means for the rest of the battle.
///
/// A stat not unlocked has no card, and is not looked for again (`UpgradeState.unavailable`). But
/// every miss was taken so: on 2026-12-08 01:03 (Tier 14) Enemy Health Level Skip, bought at
/// wave 22, was not found at wave 25, and was not planned again that battle. A card found before
/// in the battle is there, and a search that never read the tab's list says nothing of it: those
/// are tried again at the next visit, three times in a row before the stat is given up.
enum CardMiss {
    static let most = 3

    /// Whether the stat is given up for the battle. `misses` counts this one.
    static func givenUp(listSearched: Bool, foundBefore: Bool, misses: Int) -> Bool {
        (listSearched && !foundBefore) || misses >= most
    }
}

/// `findCard`, saying what a search that found nothing came to.
func searchCard(_ info: UpgradeInfo, table: UpgradeTable) -> CardSearch {
    let clock = TimedScope("upgrade: find a card"); defer { clock.end() }
    func found(_ pair: (look: Look, card: UpgradeCard)) -> CardSearch { .found(pair.look, pair.card) }
    guard var now = showUpgradeTab(info.key.tab) else { return .unread }
    if now.panel.disabled { return .disabled }
    // TOWER_UPGRADE_FILM=film: the tab filmed the first time a visit opens it (every card's stat,
    // and a fresh map); otherwise by the map the set-up's film made (UpgradeFilm.swift).
    if upgradeFinding == .film, !driver.upgradeTabsFilmed.contains(info.key.tab) {
        driver.upgradeTabsFilmed.insert(info.key.tab)
        if filmUpgradeTab(info.key.tab, from: now, table: table) != nil, let again = panelLook() { now = again }
    }
    if let shown = now.panel.cards.first(where: { cardUpgrade($0, tab: info.key.tab, table: table)?.key == info.key }) { return .found(now.look, shown) }
    if let byMap = cardByMap(info, table: table, now: &now) { return found(byMap) }
    var down = true
    var ends: Set<Bool> = []
    // Looks running that showed the same cards after a drag.
    var stoodStill = 0
    var lastJump: Bool? = nil, jumpsTurned = false
    for _ in 0..<16 where !stopRequested {
        let shown = now.panel.cards.compactMap { card in cardUpgrade(card, tab: info.key.tab, table: table).map { (card, $0) } }
        if let card = shown.first(where: { $0.1.key == info.key }) { return .found(now.look, card.0) }
        var sure = false
        if let first = shown.map({ $0.1.key.index }).min(), let last = shown.map({ $0.1.key.index }).max() {
            if info.key.index > last { down = true; sure = true } else if info.key.index < first { down = false; sure = true }
        }
        if ends.contains(down) {
            if sure || ends.count == 2 { return .notOnTab }
            down.toggle()
        }
        let before = now.panel.cards.map(\.name)
        // The cards showing say how far the one wanted is: the list is moved that far at once. A
        // stat not unlocked shows no card, so the places can be off by the cards missing: once a
        // jump has gone past the card and the way turns, the list goes a row and a half at a time.
        let showing = shown.map { (index: $0.1.key.index, down: $0.0.down) }
        if sure, let jumped = lastJump, jumped != down { jumpsTurned = true }
        if sure, !jumpsTurned, let distance = upgradeListDistance(to: info.key.index, showing: showing) {
            scrollUpgradeList(now.look.window, down: distance > 0, by: abs(distance))
            lastJump = distance > 0
        } else {
            scrollUpgradeList(now.look.window, down: down)
        }
        guard let again = panelLook() else { return .unread }
        now = again
        // The list's end that way, or a drag the game did not take: told apart by one more drag, as the perks' list
        // is (`findPerk`). (One look that had not changed was the end until 2026-12-27: with the way to the card
        // certain it was then "not on this tab", and a stat not found before in the battle was not looked for again
        // in it. Seen in the code; a drag the game drops is seen often enough elsewhere.)
        if now.panel.cards.map(\.name) == before {
            stoodStill += 1
            if stoodStill >= 2 { ends.insert(down); stoodStill = 0 }
        } else {
            stoodStill = 0
        }
    }
    return .unread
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
///
/// When the panel's own read (`panelLook`, its part of the window) misses the card, the whole
/// window is read once before anything else. A card the cash no longer pays for is greyed out,
/// and the panel's read drops it where the whole window's gets it: after the last tap of a buy
/// that spent the cash down ("Health 29.95B $561.43K" with $381.93K on hand). On the run of
/// 2026-12-05 06:47 that happened at four buys, each counted by the cash after three more reads,
/// a search for the card and two whole looks: about two seconds more of the game paused.
func cardAgain(_ info: UpgradeInfo, table: UpgradeTable) -> (look: Look, card: UpgradeCard)? {
    for attempt in 0..<3 where !stopRequested {
        if attempt > 0 { pause(0.3) }
        guard let after = panelLook(), let tab = after.panel.tab else { continue }
        if let card = after.panel.cards.first(where: { cardUpgrade($0, tab: tab, table: table)?.key == info.key }) { return (after.look, card) }
        if attempt == 0, let whole = cardInWholeLook(info, table: table, tab: tab) { return whole }
    }
    return stopRequested ? nil : findCard(info, table: table)
}

/// The upgrade's card among the words of a whole-window look made now (which reads a greyed-out
/// card), on `tab` unless the look's own heading says another.
func cardInWholeLook(_ info: UpgradeInfo, table: UpgradeTable, tab: UpgradeTab) -> (look: Look, card: UpgradeCard)? {
    guard let whole = look() else { return nil }
    let panel = whole.upgradePanel
    let onTab = panel.tab ?? tab
    return panel.cards.first(where: { cardUpgrade($0, tab: onTab, table: table)?.key == info.key }).map { (whole, $0) }
}

/// The cash on the panel, from a look made now: three tries. (It is read whether or not the
/// panel's heading is.)
func cashNow() -> Double? {
    let clock = TimedScope("upgrade: cash by a whole look"); defer { clock.end() }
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
    /// A price after a burst that was read twice lower than the one before it (levels only rise):
    /// not taken, and recorded as such.
    var priceAfterRefused: Double? = nil
    var countedBy: String? = nil
    /// The stat's level as its card showed it before the first tap.
    var levelBefore: Int? = nil
    /// The card showed the stat at the buy's aim or past it: nothing was wanted.
    var alreadyThere = false
    /// The buy was ended, or not begun, to keep the cash the plan holds (`levelsWithinReserve`).
    var heldBack = false
    /// The level the stat's info pop-up said, and the one its price said when that was another.
    var levelByInfo: Int? = nil
    var levelByPrice: Int? = nil
    /// The cash on the panel at the buy's first look and its last. The game is paused, so one
    /// buy's last is the next one's first: no look is made for the cash alone.
    var cashBefore: Double? = nil
    var cashAfter: Double? = nil
    /// The multipliers the buy was made at beside x1 ("x100", "x10"), the levels they bought, and why
    /// it was not made at one that was tried.
    var steps: [String] = []
    var levelsBySteps = 0
    var stepRefused: String? = nil
}

/// What the part of a buy made at x10 and x100 came to (`buyBySteps`).
struct StepsBought {
    /// The multipliers tapped at.
    var steps: [String] = []
    /// Why no more was bought at a multiplier that was tried.
    var refused: String? = nil
    /// Taps went out and what they bought could not be told on the spot: the x1 price says.
    var unsettled = false
    /// The multiplier was changed, and is x1 again.
    var changed = false
    var backAtX1 = true
}

/// The stat's card on a look made now at x`step`, its price read: three tries. Nil when the look does not
/// itself say that tab and that multiplier. The card is never searched for here, as `cardAgain` does:
/// a search brings the tab back at x1 (`showUpgradeTab`), and a tap there is another number of levels.
private func cardAtStep(_ info: UpgradeInfo, step: Int, table: UpgradeTable) -> (look: Look, card: UpgradeCard)? {
    for attempt in 0..<3 where !stopRequested {
        if attempt > 0 { pause(0.3) }
        guard let now = panelLook(), now.panel.tab == info.key.tab, now.panel.multiplier == "x\(step)" else { continue }
        if let card = now.panel.cards.first(where: { cardUpgrade($0, tab: info.key.tab, table: table)?.key == info.key }), card.price != nil || card.maxed { return (now.look, card) }
        // (A card the cash no longer pays for is greyed, and read off the whole window: `cardAgain`.)
        if attempt == 0, let whole = cardInWholeLook(info, table: table, tab: info.key.tab), whole.look.upgradePanel.multiplier == "x\(step)",
           whole.card.price != nil || whole.card.maxed { return whole }
    }
    return nil
}

/// Buys the tens and hundreds of a buy at x100 and x10, and sets the panel to x1 again, on every way
/// out. What is left (under thirty levels, or all of it when a multiplier could not be used) is the
/// caller's to buy at x1. `card` is the stat's at x1, its level already checked.
///
/// A tap is sent only on a card that a look has just shown at that multiplier, at the price the table has
/// for that many levels from where the stat stands; and only for levels that are still wanted, that the
/// cash pays for with `held` kept, and that the stat has left. So what the game does with a tap at x100
/// that the cash or the stat's last level does not cover is never put to the test. After each burst the
/// levels are counted in whole taps, by the price the card shows then, and by the cash where the price
/// does not say. A count that is not settled that way ends the steps, and the x1 price settles it.
private func buyBySteps(_ info: UpgradeInfo, card single: UpgradeCard, state: UpgradeState, tally: inout BuyCount, wanted: inout Int, taps: inout Int,
                        cashLeft: inout Double?, held: Double, allowance: Double) -> StepsBought {
    var out = StepsBought()
    /// The levels that may be bought now.
    func fits() -> Int {
        levelsWithinReserve(info, gained: tally.start + tally.levels, wanted: min(wanted - tally.levels, info.maxLevel - state.levels.level(info.key)),
                            cash: cashLeft, held: held, allowance: allowance - tally.cost)
    }
    var last = Int.max
    steps: while !stopRequested, !out.unsettled, out.refused == nil, taps > 0, cashLeft != nil, let price = single.price {
        let step = buyStep(fits())
        guard step > 1, step < last else { break }
        last = step
        out.changed = true
        guard setPanelMultiplier("x\(step)") != nil, let first = cardAtStep(info, step: step, table: state.table) else {
            if !stopRequested {
                // (Which one the panel stood at instead is what told, on 2026-12-26, that the taps went one choice too far.)
                let stood = panelLook()?.panel.multiplier.flatMap { $0 == "x\(step)" ? nil : $0 }
                out.refused = "its card was not seen at x\(step)" + (stood.map { ": the panel stood at \($0)" } ?? "")
            }
            break
        }
        // Where the stat stands: as counted, or, before anything is bought, a neighbour that x1 writes the same.
        let counted = tally.start + tally.levels
        guard let shown = first.card.price, let gained = tally.sent == 0 ? gainedAtStep(shown, info, counted: counted, single: price, step: step)
                : showsPrice(shown, info, gained: counted, step: step) ? counted : nil else {
            out.refused = "its price at x\(step), " + (first.card.price.map { "$\(abbreviated($0))" } ?? "Max") + ", is not that of \(step) levels"
            break
        }
        if gained > counted {
            state.levels.saw(info.key, gained: gained)
            wanted -= gained - counted
            tally = BuyCount(info, start: gained, cash: tally.cashAtStart)
        }
        var (seen, card) = first
        var burstSize = 1, misses = 0
        while !stopRequested {
            // As many levels again are left to the stat after the last tap: with fewer, what the card writes at
            // this multiplier is not known, and the tap could not be counted by it. The next one down has those.
            let room = info.maxLevel - state.levels.level(info.key) - step
            let size = min(burstSize, min(fits(), room) / step, taps)
            guard size > 0 else { break }
            let row = tally.start + tally.levels
            let cost = info.cost(gained: row, levels: size * step) ?? 0
            let cardRegion = CGRect(x: max(0, card.across - 0.15), y: max(0, 1 - card.down - 0.05), width: 0.3, height: 0.1)
            burst(pointIn(seen.window, fx: card.across, fy: card.down), count: size, purpose: .upgrade)
            taps -= size
            tally.tapped(size, step: step)
            if out.steps.last != "x\(step)" { out.steps.append("x\(step)") }
            _ = waitUntilStill("the card after a burst", region: cardRegion, frames: 3, deadline: 0.3, in: seen.window)
            let after = cardAtStep(info, step: step, table: state.table)
            let cash = after?.look.upgradePanel.cash
            let bought = after?.card.price.flatMap { tapsShowing($0, info, from: row, step: step, sent: size) }
            let got = tally.saw(gained: bought.map { row + $0 * step }, cash: cash, step: step)
            if got > 0 { state.levels.bought(info.key, levels: got, at: Date()) }
            cashLeft = cash ?? cashLeft.map { $0 - cost }
            guard let after = after, bought != nil || got == size * step else {
                out.unsettled = true
                break steps
            }
            (seen, card) = after
            // Every tap counted, and by the cash alone: the price did not say where the stat stands, so the next
            // tap has nothing to be held to.
            guard bought != nil else { break }
            if got > 0 {
                (misses, burstSize) = (0, 10)
            } else {
                misses += 1
                burstSize = 1
                if misses >= 2 {
                    out.refused = "a tap at x\(step) bought nothing"
                    break
                }
            }
        }
    }
    if out.refused != nil, !outDir.isEmpty, let shot = look() { keepPicture(shot.image, to: "\(outDir)/upgrade-step-refused-\(captureStamp().name).png") }
    if out.changed { out.backAtX1 = setPanelMultiplier("x1", evenStopping: true) != nil }
    return out
}

/// Buys what is still wanted of one planned buy. Before any tap the stat's level is checked.
/// With `checkInfo` (the first buy of a stat in a visit) its card's info pop-up is opened by a tap
/// on its name, and the level it says ("Current Level 2009") is the stat's: it is logged with the
/// wave, and the pop-up closed before anything is bought. Otherwise, or when the pop-up does not
/// say it, the card's price says how many levels the stat has gained this battle. Either way that
/// takes in what was bought by hand or by an earlier run since the export, and free levels. Only
/// the levels still short of the buy's aim are bought (`levelsStillWanted`); a card whose price
/// cannot be read, or (with no level from its info) is no price the table has near the level, is
/// not bought at all.
///
/// Thirty levels and more are bought at x10 and x100 first (`buyBySteps`, since 2026-12-26), and the
/// rest at x1.
///
/// Taps come in bursts (one first, then up to ten), and after each the card is read again: the
/// levels bought are how far its price has moved on in the table from where the buy began (or
/// that it shows Max), and where the price says less than the taps sent, what the cash has fallen
/// by (`BuyCount`). The game is paused, so nothing else moves either. A card that cannot be read
/// after a burst is found again; if it still cannot, the burst is counted by the cash and a
/// picture is kept. `taps` is what the visit has left.
///
/// No burst takes the cash under `held` (the plan's: the interest reserve or `keepCash`), nor the
/// buy past what the plan gave it: each is sized by the cash the panel shows then
/// (`levelsWithinReserve`), and the buy ends where none fits.
func buyLevels(_ info: UpgradeInfo, buy: PlannedBuy, state: UpgradeState, taps: inout Int, checkInfo: Bool = false, infoAllowed: Bool = true,
               cashKnown: Double? = nil, held: Double = 0) -> BuyResult {
    let clock = TimedScope("upgrade: one stat bought"); defer { clock.end() }
    let search = searchCard(info, table: state.table)
    // (No miss: the card is there, and on high tiers a Saboteur lets the tab go again.)
    if case .disabled = search { return BuyResult(note: "the \(info.key.tab.rawValue) tab reads DISABLED: nothing can be bought on it") }
    guard case .found(let first, let firstCard) = search else {
        // What the screen showed is kept: nothing else says why the card was missed.
        let file = "upgrade-card-not-found-\(captureStamp().name).png"
        if let shot = look() { keepPicture(shot.image, to: "\(outDir)/\(file)") }
        var listSearched = false
        if case .notOnTab = search { listSearched = true }
        let misses = state.cardMisses[info.key, default: 0] + 1
        state.cardMisses[info.key] = misses
        let tab = info.key.tab.rawValue
        let what = listSearched ? "its card was not found on the \(tab) tab" : "the \(tab) tab was not read to its end, and its card not found"
        guard !CardMiss.givenUp(listSearched: listSearched, foundBefore: state.cardsFound.contains(info.key), misses: misses) else {
            state.unavailable.insert(info.key)
            return BuyResult(note: "\(what): not looked for again this battle (\(file))")
        }
        return BuyResult(note: "\(what): looked for again at the next visit (\(file))")
    }
    state.cardsFound.insert(info.key)
    state.cardMisses[info.key] = nil
    var seen = first, card = firstCard
    // A price not read: the card once more, and with none still, nothing is bought blind.
    if card.price == nil, !card.maxed, let (again, againCard) = cardAgain(info, table: state.table) { (seen, card) = (again, againCard) }
    var result = BuyResult(priceBefore: card.price, priceAfter: card.price)
    result.cashBefore = seen.upgradePanel.cash
    result.cashAfter = result.cashBefore
    /// A card that shows Max: the stat is at its highest level, whatever the count said. (It was
    /// left as counted, and a stat bought to 198 of 200 by the run before was recorded at 136, and
    /// planned for, on 2026-12-05.)
    func maxed() -> BuyResult {
        state.levels.shown(info.key, level: info.maxLevel)
        result.note = "the card shows Max"
        return result
    }
    if card.maxed { return maxed() }
    // The info pop-up is read at a stat's first buy in the battle (`checkInfo`), and again only
    // when the card's price says nothing of its level here (it is looked for from the counted
    // level up: free levels show as more, and are taken from the price). Once a visit at the most
    // (`infoAllowed`).
    if infoAllowed, checkInfo || gainedOnCard(card, info, levels: state.levels) == nil {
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
    var wanted = levelsStillWanted(buy, levelNow: levelNow)
    guard wanted > 0 else {
        result.alreadyThere = true
        result.note = "its \(result.levelByInfo == nil ? "card" : "info") says level \(levelNow): already at the \(buy.aim) this buy was for"
        return result
    }
    // The cash the panel shows; else what the visit last saw of it (the game is paused, so it
    // stands); and a look for it only when neither is known. (Not the live reading of the top left:
    // a big drop by an earlier buy waits there for a second reading, and the count would be credited
    // with levels the cash never paid for.)
    let cashAtStart = seen.upgradePanel.cash ?? cashKnown ?? cashNow()
    var tally = BuyCount(info, start: state.levels.gained(info.key), cash: cashAtStart)
    var misses = 0, burstSize = 1
    /// The cash as last known: the panel's after each burst, and where that did not read, less
    /// what the burst's taps cost had each bought.
    var cashLeft = cashAtStart
    /// The plan's cash for this buy, at the card's prices when the card is ahead of the plan.
    let allowance = allowanceAtCard(buy, info, gained: tally.start, wanted: wanted, cashRead: cashAtStart != nil)
    /// The levels the next burst may buy with the held cash kept, and the plan's cash for this buy.
    func fits() -> Int {
        levelsWithinReserve(info, gained: tally.start + tally.levels, wanted: wanted - tally.levels, cash: cashLeft, held: held,
                            allowance: allowance - tally.cost)
    }
    guard fits() > 0 else {
        let next = info.cost(gained: tally.start, levels: 1).map { " costs $\(abbreviated($0))" } ?? " is past the table"
        result.note = "at level \(levelNow) its next level\(next): " + (cashLeft.map { $0 - held < allowance } ?? false
            ? "that would take the $\(abbreviated(cashLeft ?? 0)) on hand under the $\(abbreviated(held)) held"
            : "more than the $\(abbreviated(allowance)) planned for it")
        result.heldBack = true
        return result
    }
    /// Takes a look's count into the levels and the result. Gives the levels newly counted.
    func counted(gained: Int?, cash: Double?, step: Int = 1) -> Int {
        let got = tally.saw(gained: gained, cash: cash, step: step)
        if got > 0 { state.levels.bought(info.key, levels: got, at: Date()) }
        result.levels = tally.levels
        result.cost = tally.cost
        result.taps = tally.taps
        if tally.levels > 0 { result.countedBy = tally.byCash ? "cash" : "price" }
        return got
    }
    if !state.stepsOff, cashAtStart != nil, buyStep(fits()) > 1 {
        let bought = buyBySteps(info, card: card, state: state, tally: &tally, wanted: &wanted, taps: &taps, cashLeft: &cashLeft, held: held, allowance: allowance)
        _ = counted(gained: nil, cash: nil)
        result.steps = bought.steps
        result.stepRefused = bought.refused
        if cashLeft != nil, !bought.steps.isEmpty { result.cashAfter = cashLeft }
        var wrong = false
        if bought.changed {
            // At x1 again: the card's price says where the stat stands, whatever was counted on the way.
            let back = bought.backAtX1 ? cardAgain(info, table: state.table) : nil
            if let (look, again) = back {
                let before = tally.levels
                (seen, card) = (look, again)
                result.priceAfter = again.price
                let cash = look.upgradePanel.cash
                if let cash = cash { (cashLeft, result.cashAfter) = (cash, cash) }
                if bought.unsettled {
                    // A tap was for ten levels at the least, so the stat stands whole tens on, or the taps did
                    // something else: then it is looked for as far on as they could have taken it, and the
                    // multiplier is not trusted again this battle. (Taps the game missed are whole tens too.)
                    let from = tally.start + before, most = tally.sent - before
                    let tens = again.price.flatMap { price in stride(from: 0, through: most, by: 10).first { showsPrice(price, info, gained: from + $0, step: 1) } }
                    let now = again.maxed ? info.maxLevel - state.levels.workshopLevel(info.key)
                        : tens.map { from + $0 } ?? again.price.flatMap { gainedShowing($0, info, from: from, within: most + 10) }
                    wrong = !again.maxed && again.price != nil && tens == nil
                    _ = counted(gained: now, cash: wrong ? nil : cash, step: 10)
                }
            }
            if back == nil || (bought.unsettled && card.price == nil && !card.maxed) {
                state.stepsWent(refused: true, taps: bought.unsettled)
                result.levelsBySteps = tally.levels
                result.note = stopRequested ? "the run was stopped after \(tally.taps) tap\(tally.taps == 1 ? "" : "s")"
                    : bought.backAtX1 ? "its card could not be read at x1 after the taps at \(bought.steps.joined(separator: " and "))" : "the multiplier would not go back to x1"
                return result
            }
        }
        result.levelsBySteps = tally.levels
        state.stepsWent(refused: bought.refused != nil, taps: wrong)
        if state.stepsOff { say(warning("Upgrades are bought at x1 for the rest of this battle: " + (bought.refused ?? "\(info.name)'s taps did not buy what they should have") + ".")) }
    }
    while tally.levels < wanted, taps > 0, !stopRequested, !card.maxed {
        let fit = fits()
        guard fit > 0 else {
            result.note = "stopped at +\(tally.levels) of \(wanted): the next level would take the cash under the $\(abbreviated(held)) held, or past the $\(abbreviated(allowance)) planned"
            result.heldBack = true
            return result
        }
        let size = min(burstSize, fit, taps)
        let costIfAllBuy = info.cost(gained: tally.start + tally.levels, levels: size)
        let cardRegion = CGRect(x: max(0, card.across - 0.15), y: max(0, 1 - card.down - 0.05), width: 0.3, height: 0.1)
        burst(pointIn(seen.window, fx: card.across, fy: card.down), count: size, purpose: .upgrade)
        taps -= size
        tally.tapped(size)
        // The card's price and level move as the taps buy, and stand still once the last has: that
        // is watched for (a fixed 0.25 s before). The game is paused, so nothing else moves there.
        _ = waitUntilStill("the card after a burst", region: cardRegion, frames: 3, deadline: 0.3, in: seen.window)
        guard let (lookAfter, cardAfter) = cardAgain(info, table: state.table) else {
            // The taps were sent, and what they bought shows in the cash.
            let file = "upgrade-unread-\(captureStamp().name).png"
            let shot = look()
            if let shot = shot { keepPicture(shot.image, to: "\(outDir)/\(file)") }
            let before = tally.levels
            // The look just made has the cash on it; another is made only when it did not read.
            let cash = shot?.upgradePanel.cash ?? cashNow()
            if let cash = cash { result.cashAfter = cash }
            _ = counted(gained: nil, cash: cash)
            // A stop asked for meanwhile is why, not the card (2026-12-05 23:51: "could not be read
            // after 92 taps", with the run stopped from the dashboard in the middle of the buy).
            result.note = (stopRequested ? "the run was stopped after \(tally.taps) tap\(tally.taps == 1 ? "" : "s")"
                           : "its card could not be read after \(tally.taps) tap\(tally.taps == 1 ? "" : "s")")
                + (tally.levels > before ? ": the last \(tally.levels - before) counted by the cash" : "") + " (\(file))"
            return result
        }
        var (after, again) = (lookAfter, cardAfter)
        // A price lower than the one before the burst (levels only rise) is misread: "$131" for
        // $131.03K, Vision splitting the figure at its point (seven buys of 2026-12-05 and -06, each
        // on a greyed card but one). The card is read once more; still so, the price is not taken.
        // (One the table has no row for near the count is not: a third of buys are counted by the
        // cash, and a read more for each would hold the game paused longer.)
        let before = card.price ?? price
        let misread = { (card: UpgradeCard) in !card.maxed && (card.price.map { $0 < before } ?? false) }
        if misread(again), let (look, reread) = cardAgain(info, table: state.table) { (after, again) = (look, reread) }
        if misread(again) {
            result.priceAfterRefused = again.price
            again.price = nil
        } else {
            result.priceAfterRefused = nil
        }
        result.priceAfter = again.price
        let now = again.maxed ? info.maxLevel - state.levels.workshopLevel(info.key) : gainedOnCard(again, info, levels: state.levels)
        let got = counted(gained: now, cash: after.upgradePanel.cash)
        seen = after
        card = again
        if let cash = after.upgradePanel.cash {
            result.cashAfter = cash
            cashLeft = cash
        } else if let had = cashLeft, let cost = costIfAllBuy {
            cashLeft = had - cost
        }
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
        say(warning("The upgrade panel was not found, or its multiplier would not go to x1: nothing bought."))
        return (0, 0, [])
    }
    // The cash the panel shows; else the top left's as last read (Cash.swift); the export's only
    // when neither is known: it is minutes old, and a battle's cash moves (2026-12-05: a visit
    // whose panel cash went unread planned 116 levels by the export's cash, with $0.5M on hand).
    // Taken at the least the screen could mean (`cashSurely`).
    guard let cash = now.panel.cash ?? liveCash(within: 5) ?? state.levels.export?.cash,
          let plan = state.plan(wave: wave, cash: cashSurely(cash)), !plan.buys.isEmpty else { return (0, 0, []) }
    var taps = options.upgradeTaps, total = 0, cost = 0.0
    var lines: [[String: Any]] = []
    // Each stat's info pop-up is read once a visit at the most, and at its first buy in the
    // battle (`UpgradeState.infoRead`): later ones go by the count and the card's price.
    var infoTried: Set<UpgradeKey> = []
    // The cash the panel showed last: the game is paused, so what one buy leaves is what the next has.
    var cashKnown: Double? = now.panel.cash
    let kind = state.kind
    let buys = visitOrder(plan.buys, startingOn: now.panel.tab, taps: taps, steps: !state.stepsOff)
    for (place, buy) in buys.enumerated() where !stopRequested && taps > 0 {
        guard let info = state.table[buy.key] else { continue }
        // The kind of battle became known on the way (a tab read DISABLED): the plan was made by
        // another list, and the next visit makes one by the run's own.
        if state.kind != kind { break }
        // The cash left pays for no level of it: not looked for, and not tapped.
        let gained = state.levels.gained(info.key)
        if let cash = cashKnown, gained >= 0, gained < info.prices.count, shownCash(info.prices[gained]) > cash - plan.held {
            recordEvent("upgradeBought", ["stat": info.name, "planned": buy.levels, "levels": 0, "cost": 0.0, "level": state.levels.level(info.key),
                                          "gained": gained, "taps": 0, "cashBefore": cash, "aim": buy.aim, "held": plan.held,
                                          "note": "the cash left, less what is held, does not pay for a level"])
            continue
        }
        let result = buyLevels(info, buy: buy, state: state, taps: &taps, checkInfo: !state.infoRead.contains(buy.key),
                               infoAllowed: !infoTried.contains(buy.key), cashKnown: cashKnown, held: plan.held)
        infoTried.insert(buy.key)
        if result.levelByInfo != nil { state.infoRead.insert(buy.key) }
        let cashBefore = result.cashBefore ?? cashKnown
        let cashAfter = result.cashAfter ?? cashBefore
        cashKnown = cashAfter
        var line: [String: Any] = ["stat": info.name, "planned": buy.levels, "levels": result.levels, "cost": result.cost,
                                   "level": state.levels.level(info.key), "gained": state.levels.gained(info.key), "taps": result.taps]
        if let before = cashBefore { line["cashBefore"] = before }
        if let after = cashAfter { line["cashAfter"] = after }
        // What the screen itself said: the cash the buy took, and the card's price before and after.
        if let before = cashBefore, let after = cashAfter { line["spent"] = before - after }
        if let price = result.priceBefore { line["priceBefore"] = price }
        if let price = result.priceAfter { line["priceAfter"] = price }
        if let price = result.priceAfterRefused { line["priceAfterRefused"] = price }
        if let by = result.countedBy { line["countedBy"] = by }
        if !result.steps.isEmpty { (line["steps"], line["levelsBySteps"]) = (result.steps, result.levelsBySteps) }
        if let why = result.stepRefused { line["stepRefused"] = why }
        if let note = result.note { line["note"] = note }
        line["aim"] = buy.aim
        line["held"] = plan.held
        if result.heldBack { line["heldBack"] = true }
        // Where the buy stood in the preset's order, when the visit made them in another (by tab).
        if let index = plan.buys.firstIndex(of: buy), index != place { line["planOrder"] = index + 1 }
        if let level = result.levelBefore { line["levelBefore"] = level }
        if let level = result.levelByInfo { line["levelByInfo"] = level }
        if let level = result.levelByPrice { line["levelByPrice"] = level }
        // A buy that left the cash under what is held, for all the floor: its own line, and a warning.
        let under = overspend(cashBefore: cashBefore, cashAfter: cashAfter, held: plan.held)
        if let under = under { line["overspent"] = under }
        lines.append(line)
        recordEvent("upgradeBought", line)
        if let under = under, let before = cashBefore, let after = cashAfter {
            var event: [String: Any] = ["stat": info.name, "held": plan.held, "cashBefore": before, "cashAfter": after, "under": under,
                                        "planned": buy.levels, "plannedCost": buy.cost, "levels": result.levels, "taps": result.taps]
            if let reserve = plan.interest { event["interestReserve"] = reserve.cash }
            if let price = result.priceBefore { event["priceBefore"] = price }
            if let price = result.priceAfter { event["priceAfter"] = price }
            if let by = result.countedBy { event["countedBy"] = by }
            if let note = result.note { event["note"] = note }
            recordEvent("upgradeOverspend", event)
            say(warning("Overspent: \(info.name) left $\(abbreviated(after)), $\(abbreviated(under)) under the $\(abbreviated(plan.held)) held (\(result.taps) taps, \(result.levels) levels counted, $\(abbreviated(before)) before)."))
        }
        total += result.levels
        cost += result.cost
        let text = "\(info.name) +\(result.levels)" + (result.levels < buy.levels ? " of \(buy.levels)" : "") + " → \(state.levels.level(info.key))"
            + (result.cost > 0 ? " for $\(abbreviated(result.cost))" : "") + (result.note.map { " (\($0))" } ?? "")
        print(timePrefix(stamp()) + (result.levels > 0 ? paint("▲ " + text, .bold, .green) : result.alreadyThere ? paint("  " + text, .dim) : warning(text)))
    }
    state.boughtLevels += total
    state.spent += cost
    // The turns move on with a visit that bought: one that bought nothing leaves them as they were.
    if total > 0 { state.turns = plan.turns }
    state.waiting = plan.waitingFor.map { "\($0.name), \($0.levels) more" + ($0.cost.map { " for $\(abbreviated($0))" } ?? "") }
    if let waiting = plan.waitingFor {
        say(paint("  next: \(waiting.name), \(waiting.levels) more" + (waiting.cost.map { " for $\(abbreviated($0))" } ?? ""), .dim))
    }
    return (total, cost, lines)
}

/// A visit to the panel during the run, from home: the game paused (`pauseForWork`), the plan
/// bought, and the game set going again.
///
/// `ifAffordable`: no reading of the cash is at hand (`liveCash`), so it is read off the battle
/// screen first, and when it buys nothing of the preset the game is never paused.
///
/// `returnTo`: where the visit ends. Every visit is made from home and ends there (`.home`).
/// Where a visit ends: at home on the battle screen (Home.swift). `.stats` and `.battle` are what
/// the old loop used (back on STATS, and the battle screen for its Demon Mode watch); nothing asks
/// for them now.
enum VisitEnd: Sendable { case stats, battle, home }

func buyDuringRun(_ state: UpgradeState, why: String, ifAffordable: Bool = false, returnTo end: VisitEnd = .stats) {
    let clock = TimedScope("upgrade visit"); defer { clock.end() }
    let began = AwakeClock()
    // (In a lean battle the wave the game is on is the tile's, not the last film's: Collection.swift.)
    let wave = driver.waveNow ?? 0
    var laps = Laps()
    driver.infoReadThisVisit = []
    driver.upgradeTabsFilmed = []
    if ifAffordable {
        let closed = closeModal()
        takeGemsInSight(closed, during: "upgrade visit")
        if !stopRequested, let cash = closed?.upgradePanel.cash, let plan = state.plan(wave: wave, cash: cashSurely(cash)), plan.buys.isEmpty {
            state.lastVisitWave = wave
            state.lastVisitTrip = driver.shownNow
            state.waiting = plan.waitingFor.map { "\($0.name), \($0.levels) more" + ($0.cost.map { " for $\(abbreviated($0))" } ?? "") }
            if !stopRequested, end == .stats { backToStats() }
            nothingKnownSince = nil
            recordEvent("upgradeCheck", ["why": why, "preset": state.preset?.name ?? "", "cash": cash, "waiting": state.waiting ?? "",
                                         "interestReserve": plan.interest?.cash ?? 0, "seconds": (began.seconds() * 100).rounded() / 100])
            return
        }
    }
    // How long the game stood still for the visit: from the clicks that pause it to the ones that
    // set it going again (or to the hand-over to a sweep, which counts its own).
    let paused = pauseForWork("upgrade visit")
    laps.lap("upgrade visit: pause")
    state.lastVisitWave = wave
    state.lastVisitTrip = driver.shownNow
    // Buying goes by a panel that stands still: with the game running, cash and free levels move
    // under the count (2026-12-03, 03:52: the cash fell by what fits no number of levels).
    var result: (levels: Int, cost: Double, lines: [[String: Any]]) = (0, 0, [])
    if paused.paused, !stopRequested {
        result = buyPlanned(state, wave: wave)
    } else if !stopRequested, paused.pause != .battleOver {
        print(timePrefix(stamp()) + warning("Upgrades: the game's speed could not be read, so it is not known to be paused: nothing is bought this time."))
    }
    laps.lap("upgrade visit: buying")
    // Health and Damage's info, on their schedule, while the game is still paused (not from the
    // Demon Mode watch: the pop-up would cover the health bar it watches).
    if paused.paused, end != .battle, !stopRequested {
        readScheduledInfo()
        laps.lap("upgrade visit: info pop-ups")
    }
    writeTowerStats(why: "visit")
    let resumed = resumeAfterWork(paused, what: "to buy upgrades")
    let pausedSeconds = resumed.pausedSeconds
    laps.lap("upgrade visit: unpause")
    if !stopRequested, end == .stats, paused.pause != .battleOver, resumed.back != .battleOver { backToStats() }
    laps.lap("upgrade visit: STATS again")
    nothingKnownSince = nil
    // The game stood still for the visit: the wave has not been standing all that time.
    driver.waveSeenAt = Date()
    // Seconds awake: a visit the Mac slept through is not that much longer (`SleepWatch`).
    let seconds = began.seconds()
    if paused.paused { driver.held(pausedSeconds) }
    var held: [String: Any] = [:]
    if paused.paused { held["pausedSeconds"] = (pausedSeconds * 100).rounded() / 100 }
    recordEvent("upgradeVisit", held.merging(["why": why, "preset": state.preset?.name ?? "", "levels": result.levels, "cost": result.cost,
                                 "seconds": (seconds * 100).rounded() / 100, "paused": paused.paused, "stats": result.lines.count,
                                 "cardPreset": state.cardPreset ?? "", "waiting": state.waiting ?? "",
                                 "interestReserve": state.interestReserve()?.cash ?? 0,
                                 "cashPerMinute": (state.levels.cashPerMinute() ?? 0).rounded()]) { first, _ in first })
}

/// The order a visit makes its buys in: the tab on show first, then the others, each in the order
/// of its cards, so that the panel changes tab and scrolls as little as it can. The game is paused,
/// so the cash the plan was made with pays for them in any order. When the taps a visit may send
/// (`--upgrade-taps`) would not cover the plan, it is kept in the preset's order: the taps go to
/// what the preset puts first. Buys of one stat keep their order (a lower aim first).
/// `steps`: many levels are bought at x10 and x100, in fewer taps (`tapsToBuy`).
func visitOrder(_ buys: [PlannedBuy], startingOn tab: UpgradeTab?, taps: Int, steps: Bool = false) -> [PlannedBuy] {
    guard buys.reduce(0, { $0 + tapsToBuy($1.levels, steps: steps).taps }) <= taps else { return buys }
    func rank(_ key: UpgradeKey) -> Int {
        let tabRank = key.tab == tab ? 0 : 1 + (UpgradeTab.allCases.firstIndex(of: key.tab) ?? 0)
        return tabRank * 10_000 + key.index
    }
    return buys.enumerated().sorted { a, b in
        rank(a.element.key) != rank(b.element.key) ? rank(a.element.key) < rank(b.element.key) : a.offset < b.offset
    }.map { $0.element }
}

/// Whether the set-up's battle is a fresh one, bought for from the workshop levels: begun by
/// RETRY, or caught at wave 1, the wave known. A battle whose wave was not read is taken as met
/// part way: its levels are not the workshop's, and buying waits for an export of its own. (An
/// unread wave was once taken for wave 1, and a battle met at wave 752 bought from the workshop.)
func setUpIsFresh(again: Bool, wave: Int?) -> Bool { again || (wave.map { $0 <= 1 } ?? false) }

/// The upgrades at a battle's set-up: bought for, where buying is on. Off, the battle is another all the
/// same, and what was so of the last one's levels, visits and cards is not of it. (Left as it was until
/// 2026-12-16: buying switched on again later in the battle waited for the wave of the last one's last
/// visit, and took its levels for this one's.)
func upgradesAtSetUp(_ state: UpgradeState, again: Bool, seenWave: Int?) {
    if driver.buying {
        buyAtSetUp(state, again: again, seenWave: seenWave)
    } else if setUpIsFresh(again: again, wave: titleTierWave(lastPanelKey).wave ?? seenWave) {
        state.newBattle(kind: driver.battleKind)
    }
}

/// At the set-up, with the game paused and the modal closed. A battle caught at its start (or
/// begun by RETRY) starts from the workshop levels and buys with its starting cash. One caught
/// later waits for an export of its own: the workshop levels are not its levels. The wave is the
/// one the set-up's WAVE INFO screenshot showed, or else `seenWave` (the modal's title, or the tile).
func buyAtSetUp(_ state: UpgradeState, again: Bool, seenWave: Int? = nil) {
    let began = Date()
    let (tier, titleWave) = titleTierWave(lastPanelKey)
    let wave = titleWave ?? seenWave
    if setUpIsFresh(again: again, wave: wave) {
        state.newBattle(at: began, kind: driver.battleKind)
        // The battle has no export of its own yet, so the card preset is the last export's. One
        // written while the game ran (five minutes ago at most) is gone by; an older one is not.
        if state.presetIsStale(now: began) {
            let refused = state.presetExportAt == nil && (state.exportPath ?? findGameExport()).map(exportReadRefused) == true
            let age = state.presetExportAt.map { "written \(ageText(began.timeIntervalSince($0))) ago" } ?? (refused ? "not readable" : "not there")
            say(paint("Upgrades: the game's export is \(age), so the card preset in use is not known; buying waits for its next export" + (refused ? ". \(exportRefusedText)." : ""), .dim))
            return
        }
    } else {
        _ = state.refresh(tier: tier, wave: wave)
        guard state.levels.export != nil else {
            say(paint("Upgrades: the battle was caught " + (wave.map { "at wave \($0)" } ?? "at a wave that could not be read") + "; buying waits for the game's next export of its levels", .dim))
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
    let tier = titleTierWave(lastPanelKey).tier, wave = driver.waveNow
    guard state.refresh(tier: tier, wave: wave), let wave = wave, let cash = state.levels.export?.cash,
          let plan = state.plan(wave: wave, cash: cash) else { return false }
    return !plan.buys.isEmpty
}

/// Whether to visit the panel now by the cash the top left shows (Cash.swift): read within the
/// last two seconds, and buying some level of the preset now; at least --upgrade-every waves
/// shown since the last visit; and, for a preset with `everyWaves`, that many wave numbers since
/// it (`cashVisitAllowed`). The modal is not closed to find out: the cash stands above it.
/// (Until 2026-12-05 a battle was bought for only when the game wrote its export, every five
/// minutes: on the farm of 2026-12-04 the next level was affordable two seconds after each visit,
/// the median, and the cash waited 36 waves for the next.)
func upgradesDueByCash(_ state: UpgradeState, now: Date = Date()) -> Bool {
    guard recogniser.failure == nil, let preset = state.preset, !state.presetIsStale(now: now), state.levelsKnown,
          let every = cashVisitEvery(option: options.upgradeEvery),
          let wave = driver.waveNow, let cash = liveCash(within: 2, now: now) else { return false }
    guard cashVisitAllowed(shown: driver.shownNow, lastVisitTrip: state.lastVisitTrip, every: every,
                           wave: wave, lastVisitWave: state.lastVisitWave, everyWaves: preset.everyWaves) else { return false }
    return !(state.plan(wave: wave, cash: cashSurely(cash))?.buys.isEmpty ?? true)
}

/// The least the cash can be, as the screen writes it: its last written digit cut off. The game
/// cuts, not rounds, so "$3.85M" is 3.85M to 3.8599M, and a price written the same may be more
/// than the cash (2026-12-05: a visit tapped "$3.85M" with "$3.85M" on hand, and it bought nothing).
func cashSurely(_ shown: Double) -> Double {
    guard shown >= 1000 else { return shown }
    return shown - pow(1000, (log10(shown) / 3).rounded(.down)) / 100
}

/// Waves shown at the least between two visits made by the cash: --upgrade-every (3 unless said).
/// Nil when --upgrade-every is 0: visits are made only when the export is written.
func cashVisitEvery(option: Int) -> Int? {
    option > 0 ? option : nil
}

/// Whether a visit by the cash may be made with `shown` waves shown so far, the last visit made at
/// `lastVisitTrip` (nil: none this battle), `every` waves shown apart at the least; and, for a
/// preset with `everyWaves`, at wave `wave` that many wave numbers after `lastVisitWave`, as
/// `waveVisitDue` and the replay count them.
///
/// Until 2026-12-11 `everyWaves` was counted here in waves shown. Under Wave Skip a tournament
/// shows about one wave number in ten until Second Wind, so the Tournament preset's 50 came to
/// some 500 wave numbers: in the tournament of 2026-12-11 18:27 all 22 visits were made when the
/// export was written (about every 100 wave numbers), none by the cash, and half as often as the
/// replay that chose the preset bought.
func cashVisitAllowed(shown: Int, lastVisitTrip: Int?, every: Int, wave: Int = 0, lastVisitWave: Int? = nil, everyWaves: Int? = nil) -> Bool {
    if let last = lastVisitTrip, shown - last < every { return false }
    if let everyWaves = everyWaves, everyWaves > 0, let last = lastVisitWave, wave < last + everyWaves { return false }
    return true
}

/// Whether to look at the cash now, by the preset's `everyWaves` (`waveVisitDue`), when the cash
/// has not been read lately (the run loop asks). Not while the card preset the choice went by is
/// too old to buy by.
func upgradesDueByWaves(_ state: UpgradeState) -> Bool {
    guard recogniser.failure == nil, let preset = state.preset, !state.presetIsStale(),
          let wave = driver.waveNow else { return false }
    return waveVisitDue(every: preset.everyWaves, wave: wave, lastVisitWave: state.lastVisitWave, levelsKnown: state.levelsKnown)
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
        _ = keepPicture(now.look.image, to: "\(outDir)/upgrades-\(tab.rawValue).png")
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
    let kind = export.battleKind ?? .unknown
    let own = presets.values.compactMap { preset in preset.dissonant.map { (tab: $0, preset: preset) } }
    if !own.isEmpty {
        print("Dissonant runs, and the upgrade preset and cards of each:")
        for tab in DissonantTab.allCases {
            let found = own.first { $0.tab == tab }?.preset
            print("  " + (kind == .dissonant(tab) ? "▸ " : "  ") + "without \(tab.name)".padding(toLength: 26, withPad: " ", startingAt: 0)
                  + (found.map { $0.name + ($0.cards.map { paint("  (\($0.equip.count) cards for \($0.preset))", .dim) } ?? "") } ?? paint("none: bought for as a usual battle", .dim)))
        }
    }
    if let own = presets.keys.sorted().compactMap({ presets[$0] }).first(where: { $0.tournament }) {
        print("tournaments, whatever the cards in use: \(own.name)")
    }
    if !export.cardPresetNames.isEmpty {
        print("card presets, and the upgrade preset each is bought by:")
        for name in export.cardPresetNames {
            let serves = choosePreset("auto", from: presets, cardPreset: name).preset
            let inUse = presetNameKey(name) == presetNameKey(export.cardPreset ?? "")
            print("  " + (inUse ? "▸ " : "  ") + name.padding(toLength: 18, withPad: " ", startingAt: 0) + (serves?.name ?? paint("none: buys nothing", .dim)))
        }
    }
    let chosen = choosePreset(asked, from: presets, cardPreset: export.cardPreset, kind: kind)
    guard let preset = chosen.preset else { fail("--upgrades-plan: \(chosen.why)") }
    print("preset \(preset.name) (\(chosen.why)): free upgrades counted on for \(preset.freeHorizonWaves) waves, $\(abbreviated(preset.keepCash)) kept"
          + (preset.everyWaves.map { ", a visit every \($0) wave\($0 == 1 ? "" : "s")" } ?? ", a visit when the export is written")
          + (preset.bracketMinutes.map { minutes in ", turns of \(minutes) min of cash" + (levels.cashPerMinute().map { " ($\(abbreviated($0 * minutes)) at $\(abbreviated($0)) a minute)" } ?? " (the cash a minute is not known: a strict order until it is)") } ?? ""))
    print("")
    print("  " + "upgrade".padding(toLength: 24, withPad: " ", startingAt: 0) + "workshop   run   gained   free/wave   target")
    for entry in preset.buy {
        guard let info = table[entry.key] else { continue }
        let rate = levels.freeRate(entry.key).map { String(format: "%.3f", $0) } ?? "-"
        print("  " + info.name.padding(toLength: 24, withPad: " ", startingAt: 0)
              + padLeft(String(levels.workshopLevel(entry.key)), 8) + padLeft(String(levels.level(entry.key)), 6)
              + padLeft(String(levels.gained(entry.key)), 9) + padLeft(rate, 12)
              + padLeft(entry.gain.map { "\(entry.target(workshop: levels.workshopLevel(entry.key), maxLevel: info.maxLevel)) (+\($0))" } ?? entry.to.map(String.init) ?? "max", entry.gain == nil ? 9 : 16)
              + (entry.fromWave.map { " from W\($0)" } ?? "") + (entry.brackets > 1 ? " x\(entry.brackets) brackets" : ""))
    }
    print("")
    let interest = table.interest.flatMap { interest in table.named(interest.upgrade).map { interest.reserve(level: levels.level($0.key), labs: export.researchLevels) } }
    let plan = planPurchases(preset, table: table, levels: levels, wave: export.wave ?? 0, cash: export.cash ?? 0, unavailable: table.keys(on: kind.disabledTab), interest: interest)
    print(interest.map { $0.text + (preset.keepCash > $0.cash ? " (keepCash $\(abbreviated(preset.keepCash)) is more, and is held instead)" : "") }
          ?? paint("no cash held for interest: \(upgradeTablePath) was written before it said what interest needs", .yellow))
    if !export.researchLevels.isEmpty, let interest = table.interest, export.researchLevels.count > max(interest.labIndex, interest.maxLabIndex) {
        print(paint("  (Interest lab \(export.researchLevels[interest.labIndex]), Max Interest lab \(export.researchLevels[interest.maxLabIndex]))", .dim))
    }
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
    // As a visit reads it (`panelLook`): the panel's part of the window and the cash's alone.
    let parts = readUpgradePanel(recogniseParts(image, [upgradePanelRegion]) + recogniseParts(image, [hudRegion]))
    print("as a visit reads it: tab \(parts.tab?.rawValue ?? "none"), heading \(parts.headingDown.map { String(format: "%.3f", $0) } ?? "not found"), multiplier \(parts.multiplier ?? "?"), "
        + "\(parts.cards.count) cards (\(parts.cards.map(\.name).joined(separator: ", ")))")
}
