// --workshop-survey: the Workshop page, as a look shows it. Pure: words in, what they say out.
// The survey that taps through it is WorkshopSurvey.swift; what it may tap, WorkshopGuard.swift.
//
// Out of a battle the game's bottom bar opens the Workshop (the hammer). It shows the coins, gems
// and stones along the top, "WORKSHOP" with Respec at its right, the workshop presets ("Farm",
// "Dissonant") across the window, then the tab's heading ("ATTACK UPGRADES") with the multiplier
// button at its right, and the tab's cards two to a row, as the battle's upgrade panel shows them:
// a name at the left, a button at the right with the value over the price of what a tap buys (in
// coins, the coin drawn after it: "49.60M ©") or "Max". Under the list are the four tab icons
// (attack, defense, utility, ultimate weapons) and under them the game's bottom bar (battle,
// workshop, cards, modules, labs, shop), all drawings with no words. A locked group of upgrades is
// one wide button at the end of its tab: "Unlock The Wall 500.00M ©". A tap there buys it.
//
// The Ultimate tab has no multiplier. Under its heading a "New Ultimate Weapon 1750 ▲" button buys
// a weapon; then a card for each weapon owned: its name across the top, and three boxes under it,
// each a stat's name, its value and the stones a tap on the box costs. A tap on the weapon's name
// opens its info (the user, 2026-12-07); a tap on a box buys.
//
// A tap on a card's name opens the upgrade's info pop-up: the name, what it does, and "Current
// Level" and "Max Level" with their figures, as in a battle (UpgradeInfoPopUp.swift reads it). A
// weapon's opens a bigger one: its name and drawing, what it does with its numbers filled in, its
// three stats, and an "Enhancements" box of rows. It gives no level. Neither has an X: a tap
// outside closes it, and the blank margin left of the cards is outside both.
//
// Places are fractions of the window, across and down from its top left (title bar included, as
// in every picture), read off the pictures of 2026-12-07 19:32 to 19:36 (1284 × 1902, out of a
// battle, the game at x1 and x100). The recogniser reads the coin after a price as "C", "(C" or
// "©", and the stone after a weapon's cost as "0", "ø", "%" or "2": the figure is the word's first
// part. It reads "Max" as "Mа›", "Ma)", "Ma" or "ма,", and drops some short words altogether (the
// Orbs card's "4" and "Max"): the survey reads the list again closer up when a card lacks one.

import CoreGraphics
import Foundation

/// The Workshop's four tabs, in the order of their icons.
enum WorkshopTab: String, CaseIterable, Sendable {
    case attack, defense, utility, ultimate
    var heading: String { "\(rawValue.uppercased()) UPGRADES" }
    /// The battle's tab of the same name: the upgrade table's (the ultimate weapons are not in it).
    var upgradeTab: UpgradeTab? { UpgradeTab(rawValue: rawValue) }
    /// Its icon's middle, across, on the line `WorkshopLayout.tabIconsDown`.
    var iconAcross: Double { [0.125, 0.374, 0.623, 0.872][WorkshopTab.allCases.firstIndex(of: self)!] }
}

/// Where things are on the Workshop page.
enum WorkshopLayout {
    /// The top bar's figures: coins at the left, gems in the middle, stones right of them.
    static let topBarDown = 0.035...0.085
    static let coinsAcross = 0.0...0.33
    static let gemsAcross = 0.33...0.58
    static let stonesAcross = 0.58...0.86
    /// "WORKSHOP" (0.100 down, 0.134 across) and Respec (0.895 across) on the line under it.
    static let headerDown = 0.08...0.12
    /// The Workshop presets' buttons, one row under it: their names 0.154 down, Farm 0.25 across and
    /// Dissonant 0.75 with two (workshop.png, 2026-12-07). Each button runs from 0.127 to 0.175 down.
    static let presetsDown = 0.135...0.175
    /// The tab's heading is the only "… UPGRADES" this high (the battle's is at 0.64).
    static let headingAtMost = 0.30
    /// The list shows from under the heading's bar (a card higher is cut) to the tab icons.
    static let listTop = 0.258
    static let listBottom = 0.857
    /// The cards' buttons, by column, and how far either side of their middle their words stand.
    static let buttonAcross = [0.405, 0.790]
    static let buttonHalfWidth = 0.085
    /// Where a card's name may stand, by column.
    static let nameSpan: [ClosedRange<Double>] = [0.10...0.32, 0.49...0.70]
    /// A card's value line is this far above its name's middle (a name of one line or three sits in
    /// the middle of the card; the value 0.013 to 0.016 over it, the price 0.026 to 0.029 under it).
    static let valueAboveName = -0.005...0.035
    static let priceBelowName = 0.010...0.045
    /// A card is whole when its price is this far under the heading and its value under the list's
    /// top (a card half under the heading shows its price at 0.303 and a cut value at 0.263), and
    /// its price above `cardsEndDown`, clear of the tab icons.
    static let priceBelowHeading = 0.074
    static let valueBelowListTop = 0.015
    static let cardsEndDown = 0.845
    /// The tab icons' line, and the bottom bar's (battle 0.076 across, workshop 0.245).
    static let tabIconsDown = 0.881
    static let tabBand = 0.857...0.905
    static let navDown = 0.957
    static let navBand = 0.925...1.0
    static let navHomeAcross = 0.076
    static let navWorkshopAcross = 0.245
    /// Where a tap closes a pop-up: the blank margin left of the cards (they begin 0.12 across, a
    /// pop-up 0.18), half way down. The user closed both kinds there on 2026-12-07.
    static let closeMargin = (across: 0.05, down: 0.50)
    /// Where the list is dragged: in that margin, inside the list.
    static let dragAcross = 0.05
    static let dragFrom = 0.75
    static let dragTo = 0.45
    /// The multiplier choices, across, when the recogniser misses one (as in a battle).
    static let choiceAcross: [String: Double] = ["Max": 0.298, "x100": 0.401, "x10": 0.503, "x5": 0.610, "x1": 0.715]
    /// The parts of the window a Workshop look reads.
    static let topRegion = CGRect(x: 0, y: 1 - 0.27, width: 1, height: 0.27)
    static let listRegion = CGRect(x: 0, y: 1 - listBottom, width: 1, height: listBottom - 0.2)
    /// A pop-up's part of the window (both kinds), and the heading's strip: what a tap that opens or
    /// closes one, or changes the tab, changes.
    static let popUpRegion = CGRect(x: 0.2, y: 1 - 0.55, width: 0.6, height: 0.35)
    static let headingRegion = CGRect(x: 0.1, y: 1 - 0.26, width: 0.8, height: 0.055)
    static let listStillRegion = CGRect(x: 0.1, y: 1 - 0.84, width: 0.8, height: 0.56)
}

/// A word, placed as the page is: across, and down from the top.
struct WorkshopSpot: Sendable {
    let text: String
    let across: Double
    let down: Double
    let word: Word
    var left: Double { Double(word.box.minX) }
    var right: Double { Double(word.box.maxX) }
    init(_ word: Word) {
        self.word = word
        text = latin(word.text.trimmingCharacters(in: .whitespaces))
        across = Double(word.box.midX)
        down = Double(1 - word.box.midY)
    }
}

/// The spots on one line, as one line of text: those within `tolerance` of each other going down,
/// left to right.
func spotLines(_ spots: [WorkshopSpot], tolerance: Double = 0.01) -> [[WorkshopSpot]] {
    var rows: [[WorkshopSpot]] = []
    for spot in spots.sorted(by: { $0.down < $1.down }) {
        if let last = rows.last, let first = last.first, abs(spot.down - first.down) < tolerance { rows[rows.count - 1].append(spot) } else { rows.append([spot]) }
    }
    return rows.map { $0.sorted { $0.across < $1.across } }
}

private func joined(_ line: [WorkshopSpot]) -> String {
    line.map(\.text).joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
}

/// A price as the Workshop writes it: "49.60M" with the coin after it ("49.60M C", "500.00M (C",
/// "2.79M ©"), or a few coins with no suffix ("30"). Nil for anything else, and for an in-run price
/// ("$…"). The recogniser reads a B as an 8 now and then ("13.818"): a price has two decimals at
/// most, so a third that is an 8 is its B.
func workshopPrice(_ text: String) -> Double? {
    var figure = latin(text).trimmingCharacters(in: .whitespaces)
    guard !figure.contains("$"), let first = figure.first, first.isNumber else { return nil }
    figure = figure.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "฿", with: "B")
    guard let m = firstMatch(#"^(\d{1,3}(?:\.\d{2})?)([KMBTqQsSOND8]?)(.*)$"#, in: figure, caseSensitive: true) else { return nil }
    // What follows is the coin's drawing: no figure.
    guard !m[3].contains(where: { $0.isNumber || $0 == "." }) else { return nil }
    var suffix = m[2]
    if suffix == "8" {
        guard m[1].contains(".") else { return nil }
        suffix = "B"
    }
    return cashShown(m[1] + suffix)
}

/// Whether a button's lower line says Max: "Max", read as "Mа›", "Ma)", "Ma", "ма," or with the coin
/// after it ("Max C"). It has no figure, which a price always has.
func isWorkshopMax(_ text: String) -> Bool {
    let bare = latin(text).lowercased().replacingOccurrences(of: "м", with: "m").filter { !$0.isWhitespace }
    return bare.hasPrefix("ma") && bare.count <= 7 && !bare.contains(where: \.isNumber)
}

/// The coins, gems and stones along the top, as written.
struct WorkshopTopBar: Sendable, Equatable {
    var coins: String? = nil
    var coinsValue: Double? = nil
    var gems: Int? = nil
    var stones: Int? = nil

    var fields: [String: Any] {
        var fields: [String: Any] = [:]
        if let coins = coins { fields["coins"] = coins }
        if let value = coinsValue { fields["coinsValue"] = value }
        if let gems = gems { fields["gems"] = gems }
        if let stones = stones { fields["stones"] = stones }
        return fields
    }
}

func workshopTopBar(_ spots: [WorkshopSpot]) -> WorkshopTopBar {
    var bar = WorkshopTopBar()
    let line = spots.filter { WorkshopLayout.topBarDown.contains($0.down) }
    // The coins: the leftmost figure, its coin read into it now and then ("@ 3.37B").
    for spot in line.filter({ WorkshopLayout.coinsAcross.contains($0.across) }).sorted(by: { $0.across < $1.across }) {
        for part in spot.text.split(separator: " ").reversed() {
            if let figure = hudFigure(String(part)), let value = panelAmount(figure) {
                (bar.coins, bar.coinsValue) = (figure, value)
                break
            }
        }
        if bar.coins != nil { break }
    }
    // Gems and stones: whole numbers, the stone's drawing read before them now and then ("% 473").
    func whole(_ spot: WorkshopSpot) -> Int? {
        firstMatch(#"(?:^|[^\d])(\d{1,9})$"#, in: spot.text.replacingOccurrences(of: ",", with: "")).flatMap { Int($0[1]) }
            ?? firstMatch(#"^(\d{1,9})$"#, in: spot.text.replacingOccurrences(of: ",", with: "")).flatMap { Int($0[1]) }
    }
    bar.gems = line.filter { WorkshopLayout.gemsAcross.contains($0.across) }.compactMap(whole).first
    bar.stones = line.filter { WorkshopLayout.stonesAcross.contains($0.across) }.compactMap(whole).first
    return bar
}

/// One card of an Attack, Defense or Utility tab, as a look shows it.
struct WorkshopCard: Sendable, Equatable {
    var name: String
    var column: Int
    /// The middle of its name: where a tap opens its info.
    var nameAcross: Double
    var nameDown: Double
    /// The name's lines, top to bottom, as boxes: where a tap may land.
    var nameBox: (left: Double, right: Double, top: Double, bottom: Double)
    var value: String?
    var valueDown: Double?
    /// The price as written, and as coins.
    var price: String?
    var priceCoins: Double?
    var priceDown: Double?
    var maxed: Bool
    /// Its whole button shows (not cut by the heading or the tab icons), with its value and its
    /// price or Max read.
    var whole: Bool

    static func == (a: WorkshopCard, b: WorkshopCard) -> Bool {
        a.name == b.name && a.column == b.column && a.nameAcross == b.nameAcross && a.nameDown == b.nameDown && a.value == b.value
            && a.price == b.price && a.maxed == b.maxed && a.whole == b.whole
    }

    /// The card as the battle's panel reader gives one, for `cardUpgrade` to name.
    var upgradeCard: UpgradeCard {
        UpgradeCard(name: name, column: column, across: WorkshopLayout.buttonAcross[column], down: priceDown ?? nameDown, value: value,
                    price: priceCoins, count: nil, maxed: maxed, nameAcross: nameAcross, nameDown: nameDown)
    }
}

/// A locked group's button at the end of a tab ("Unlock The Wall 500.00M"): never tapped.
struct WorkshopUnlock: Sendable, Equatable {
    var text: String
    var down: Double
}

/// A Workshop preset's button, by its name: where its words are, and the box they take up.
struct WorkshopPresetButton: Sendable, Equatable {
    var name: String
    var across: Double
    var down: Double
    var left: Double
    var right: Double
    /// Its words' box, as the recogniser gives one (origin bottom left).
    var box: CGRect
}

/// What a look shows of the Workshop.
struct WorkshopPageView: Sendable {
    /// "WORKSHOP" is written at the top (it is not, dimmed, under a pop-up).
    var isWorkshop = false
    var tab: WorkshopTab? = nil
    var headingDown: Double? = nil
    /// The multiplier button's label ("x1", "x100", "Max") and where it is.
    var multiplier: String? = nil
    var multiplierAt: (across: Double, down: Double)? = nil
    /// The multiplier choices, when their row is open over the heading, by label; the one in use is
    /// the rightmost, where the button was.
    var choices: [String: Double]? = nil
    var choicesDown: Double? = nil
    var topBar = WorkshopTopBar()
    var respec: (across: Double, down: Double)? = nil
    /// The Workshop presets' buttons, left to right, by the words in them.
    var presets: [WorkshopPresetButton] = []
    var cards: [WorkshopCard] = []
    var unlocks: [WorkshopUnlock] = []
    var ultimate: UltimateTabView? = nil
}

/// What a look's words show of the Workshop page (not of a pop-up over it).
func readWorkshopPage(_ words: [Word]) -> WorkshopPageView {
    let spots = words.map(WorkshopSpot.init)
    var page = WorkshopPageView()
    page.topBar = workshopTopBar(spots)
    page.isWorkshop = spots.contains { $0.text.uppercased() == "WORKSHOP" && WorkshopLayout.headerDown.contains($0.down) && $0.across < 0.4 }
    if let respec = spots.first(where: { $0.text.lowercased() == "respec" && WorkshopLayout.headerDown.contains($0.down) }) {
        page.respec = (respec.across, respec.down)
    }
    // A name of two words ("Preset 3") is read as one word or two: the words of a line within a
    // button's width are one name.
    if page.isWorkshop {
        let row = spots.filter { WorkshopLayout.presetsDown.contains($0.down) && !$0.text.isEmpty }
        for line in spotLines(row, tolerance: 0.015) {
            var groups: [[WorkshopSpot]] = []
            for spot in line {
                if let last = groups.last?.last, spot.left - last.right < 0.03 { groups[groups.count - 1].append(spot) } else { groups.append([spot]) }
            }
            // (A name has a letter: "3" alone is the end of "Preset 3", read apart and too far off.)
            for group in groups where group.contains(where: { $0.text.contains(where: \.isLetter) }) {
                let box = group.map(\.word.box).reduce(group[0].word.box) { $0.union($1) }
                page.presets.append(WorkshopPresetButton(name: group.map(\.text).joined(separator: " "), across: Double(box.midX), down: Double(1 - box.midY),
                                                         left: Double(box.minX), right: Double(box.maxX), box: box))
            }
        }
        page.presets.sort { $0.across < $1.across }
    }
    if let heading = spots.first(where: { $0.down < WorkshopLayout.headingAtMost && firstMatch(#"^(ATTACK|DEFENSE|UTILITY|ULTIMATE)\s*UPGRADES$"#, in: $0.text) != nil }) {
        page.headingDown = heading.down
        // (The first word as the pattern found it: the heading may be read with no space.)
        page.tab = WorkshopTab(rawValue: firstMatch(#"^(ATTACK|DEFENSE|UTILITY|ULTIMATE)\s*UPGRADES$"#, in: heading.text).map { $0[1].lowercased() } ?? "")
        if let button = spots.first(where: { $0.across > 0.7 && abs($0.down - heading.down) < 0.02 && multiplierLabel($0.text) != nil }) {
            page.multiplier = multiplierLabel(button.text)
            page.multiplierAt = (button.across, button.down)
        }
    } else {
        // The choices' row: three labels or more on one line where the heading would be.
        let labels = spots.filter { $0.down > 0.2 && $0.down < WorkshopLayout.listTop && multiplierLabel($0.text) != nil }
        if let row = spotLines(labels, tolerance: 0.015).max(by: { $0.count < $1.count }), row.count >= 3 {
            let down = row.map(\.down).reduce(0, +) / Double(row.count)
            page.headingDown = down
            page.choicesDown = down
            let inUse = row.max { $0.across < $1.across }
            var choices: [String: Double] = [:]
            for spot in row where spot.across != inUse?.across {
                if let label = multiplierLabel(spot.text), choices[label] == nil { choices[label] = spot.across }
            }
            page.choices = choices
            page.multiplier = inUse.flatMap { multiplierLabel($0.text) }
            page.multiplierAt = inUse.map { ($0.across, $0.down) }
        }
    }
    guard let headingDown = page.headingDown else { return page }
    let list = spots.filter { $0.down > headingDown + 0.02 && $0.down < WorkshopLayout.listBottom }
    // The locked groups' buttons, and what is written in them: none of it is a card.
    let unlockWords = list.filter { firstMatch(#"^unlock\b"#, in: $0.text) != nil }
    page.unlocks = unlockWords.map { WorkshopUnlock(text: $0.text, down: $0.down) }
    let inUnlock = { (spot: WorkshopSpot) in unlockWords.contains { spot.down > $0.down - 0.035 && spot.down < $0.down + 0.065 } }
    if page.tab == .ultimate {
        page.ultimate = readUltimateTab(list, headingDown: headingDown)
        return page
    }
    for column in 0..<2 {
        let buttonX = WorkshopLayout.buttonAcross[column]
        let button = spotLines(list.filter { abs($0.across - buttonX) < WorkshopLayout.buttonHalfWidth && !inUnlock($0) })
        // The names: the words in the column's name span, in blocks of lines close together (a
        // name of two or three lines has them 0.023 to 0.026 apart; two cards' names are 0.08 apart
        // or more). A word wider than the span is not a name's.
        let nameWords = list.filter { spot in
            WorkshopLayout.nameSpan[column].contains(spot.across) && !inUnlock(spot) && spot.left >= WorkshopLayout.nameSpan[column].lowerBound - 0.06
                && spot.right <= WorkshopLayout.nameSpan[column].upperBound + 0.04 && spot.text.contains(where: \.isLetter)
        }
        var blocks: [[[WorkshopSpot]]] = []
        for line in spotLines(nameWords) {
            if let last = blocks.last?.last?.first, line[0].down - last.down < 0.032 { blocks[blocks.count - 1].append(line) } else { blocks.append([line]) }
        }
        for block in blocks {
            let all = block.flatMap { $0 }
            let middle = all.map(\.down).reduce(0, +) / Double(all.count)
            // The tap goes on a word of the name: the middle line's, at its middle.
            let mid = block[block.count / 2]
            let tapAt = mid[mid.count / 2]
            let value = button.last { line in WorkshopLayout.valueAboveName.contains(middle - line[0].down) }
            let lower = button.first { line in WorkshopLayout.priceBelowName.contains(line[0].down - middle) }
            let lowerText = lower.map(joined)
            let maxed = lowerText.map(isWorkshopMax) ?? false
            let price = maxed ? nil : lowerText.flatMap(workshopPrice)
            let valueDown = value?[0].down, priceDown = lower?[0].down
            let whole = value != nil && lower != nil && (maxed || price != nil)
                && (priceDown ?? 0) > headingDown + WorkshopLayout.priceBelowHeading && (valueDown ?? 0) > WorkshopLayout.listTop + WorkshopLayout.valueBelowListTop
                && (priceDown ?? 1) < WorkshopLayout.cardsEndDown
            page.cards.append(WorkshopCard(name: block.map(joined).joined(separator: " "), column: column, nameAcross: tapAt.across, nameDown: tapAt.down,
                                           nameBox: (all.map(\.left).min()!, all.map(\.right).max()!,
                                                     all.map { Double(1 - $0.word.box.maxY) }.min()!, all.map { Double(1 - $0.word.box.minY) }.max()!),
                                           value: value.map(joined), valueDown: valueDown, price: maxed ? lowerText : lowerText, priceCoins: price,
                                           priceDown: priceDown, maxed: maxed, whole: whole))
        }
    }
    // Row by row, left before right.
    page.cards.sort { abs($0.nameDown - $1.nameDown) < 0.03 ? $0.column < $1.column : $0.nameDown < $1.nameDown }
    return page
}

/// Where the screen is, for a survey about to begin: the Workshop, the main menu, a pop-up, or a
/// battle (its screen, its modal, or the box it ends on), which the survey will not work in.
enum WorkshopScreen: Equatable, Sendable {
    case workshop, mainMenu, popUp, battle(String), other(String)

    var name: String {
        switch self {
        case .workshop: return "the Workshop"
        case .mainMenu: return "the main menu"
        case .popUp: return "a pop-up"
        case .battle(let why): return "a battle (\(why))"
        case .other(let signature): return "another screen (\(signature))"
        }
    }
}

func workshopScreen(_ words: [Word]) -> WorkshopScreen {
    let texts = words.map { $0.text.trimmingCharacters(in: .whitespaces) }
    // The battle's own: the cash at the top left (the Workshop's coins have no "$"), the modal's
    // title, the tile's "Wave 64", the paused game, and the box a battle ends on.
    if cashIn(words) != nil { return .battle("its cash at the top left") }
    if texts.contains(where: { firstMatch(titlePattern, in: $0) != nil }) { return .battle("the Tier / Wave modal") }
    if texts.contains(where: { firstMatch(#"^Wave\s*\d+$"#, in: $0) != nil }) { return .battle("the Tier / Wave tile") }
    if texts.contains(where: { firstMatch(#"^Game\s*Paused$"#, in: $0) != nil }) { return .battle("Game Paused") }
    if case .battleEnded = classify(words) { return .battle("the box it ended on") }
    if UpgradeInfoRead(words) != nil || UltimateInfoRead(words) != nil { return .popUp }
    if readWorkshopPage(words).isWorkshop { return .workshop }
    if case .mainMenu = classify(words) { return .mainMenu }
    if case .unknown(let signature) = classify(words) { return .other(signature) }
    return .other(classify(words).name)
}
