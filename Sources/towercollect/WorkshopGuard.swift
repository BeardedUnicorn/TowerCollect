// --workshop-survey: what the survey may tap on the Workshop, and the checks that nothing was bought.
// Pure: a tap is weighed against the look it was aimed from, and refused unless it is one of the
// few the survey makes, where that one belongs, and clear of everything that buys.
//
// On the Workshop nearly everything spends: a card's button buys a level, a locked group's button
// unlocks it ("Unlock The Wall 500.00M"), a weapon's box buys a stat level, "New Ultimate Weapon"
// buys a weapon, Respec gives the coins back for the stones it costs, and a preset button puts the
// workshop's levels back as that preset has them. The bottom bar leaves the page (the shop is on
// it). The survey taps only a card's name, a weapon's name, the tab icons, the multiplier and its
// choices, the bottom bar's battle and workshop icons, and the blank margin left of the cards (to
// close a pop-up, and to drag the list): each only where it was read on the look the tap is aimed
// from, and never within reach of a figure, a Max, or a button that buys.
//
// A switch of the Workshop preset (since 2026-12-17, asked for from the apps) taps one more thing: a
// preset's button, by the name read in it on the look the tap is aimed from. It can spend coins (v29's
// notes say it is free; the game asked 1.09B more than there were on 2026-12-17: WorkshopPresets.swift),
// and the presets' row is a zone of its own,
// which only that purpose may reach; the top bar over it and Respec stay out of reach of every tap.

import Foundation

/// Why the survey taps.
enum WorkshopTapPurpose: Equatable, Sendable, CustomStringConvertible {
    /// The bottom bar's hammer, from the main menu; its battle icon, back to the main menu.
    case navWorkshop, navHome
    case tab(WorkshopTab)
    case multiplierButton
    case multiplierChoice(String)
    /// A card's name, to open its info; a weapon's drawing, to open its.
    case cardName(String)
    case weaponIcon(String)
    /// The blank margin, to close a pop-up.
    case closePopUp
    /// Either end of a drag of the list, in the margin.
    case drag
    /// A Workshop preset's button, by its name (WorkshopPresets.swift). Never a survey's tap.
    case preset(String)

    var description: String {
        switch self {
        case .navWorkshop: return "the Workshop's icon"
        case .navHome: return "the battle icon (main menu)"
        case .tab(let tab): return "the \(tab.rawValue) tab's icon"
        case .multiplierButton: return "the multiplier button"
        case .multiplierChoice(let label): return "the multiplier choice \(label)"
        case .cardName(let name): return "the name of \(name)"
        case .weaponIcon(let name): return "the drawing of \(name)"
        case .closePopUp: return "the margin (to close the pop-up)"
        case .drag: return "the margin (to drag the list)"
        case .preset(let name): return "the Workshop preset \(name)"
        }
    }
}

/// Where the game is, by the look a tap is aimed from.
enum WorkshopTapContext: Equatable, Sendable {
    case mainMenu, workshop, popUp, other
}

extension WorkshopScreen {
    var tapContext: WorkshopTapContext {
        switch self {
        case .workshop: return .workshop
        case .mainMenu: return .mainMenu
        case .popUp: return .popUp
        case .battle, .other: return .other
        }
    }
}

/// A part of the window no tap may land in, and what it is.
struct ForbiddenZone: Equatable, Sendable {
    var what: String
    var across: ClosedRange<Double>
    var down: ClosedRange<Double>
    func contains(_ point: (across: Double, down: Double)) -> Bool { across.contains(point.across) && down.contains(point.down) }
}

struct WorkshopTapVerdict: Equatable, Sendable {
    var allowed: Bool
    var why: String
    static func refused(_ why: String) -> WorkshopTapVerdict { WorkshopTapVerdict(allowed: false, why: why) }
}

/// The zones of the top bar, the tab icons and the bottom bar, always; the cards' buttons on a
/// cards tab; and on any page every figure and Max read in the list, every locked group's button,
/// the New Ultimate Weapon button and each weapon's boxes.
func workshopForbiddenZones(_ words: [Word], page: WorkshopPageView) -> [ForbiddenZone] {
    var zones = [
        ForbiddenZone(what: "the top bar and Respec", across: 0...1, down: 0...0.125),
        ForbiddenZone(what: "the workshop presets", across: 0...1, down: 0.125...0.205),
        ForbiddenZone(what: "the tab icons", across: 0...1, down: WorkshopLayout.tabBand),
        ForbiddenZone(what: "the bottom bar", across: 0...1, down: WorkshopLayout.navBand),
    ]
    let list = WorkshopLayout.listTop...WorkshopLayout.listBottom
    if page.tab != .ultimate {
        // The buttons' columns, whether their words were read or not.
        for (column, x) in WorkshopLayout.buttonAcross.enumerated() {
            zones.append(ForbiddenZone(what: "the \(column == 0 ? "left" : "right") column of buttons", across: (x - 0.09)...(x + 0.09), down: list))
        }
    }
    for spot in words.map(WorkshopSpot.init) where list.contains(spot.down) {
        let top = Double(1 - spot.word.box.maxY), bottom = Double(1 - spot.word.box.minY)
        // A "Max" is a button's on the Ultimate tab or in a column of buttons; in a card's name
        // ("Max Recovery") it is a name's word.
        let inButtons = page.tab == .ultimate || WorkshopLayout.buttonAcross.contains { abs(spot.across - $0) < 0.1 }
        if spot.text.contains(where: \.isNumber) || (isWorkshopMax(spot.text) && inButtons) {
            zones.append(ForbiddenZone(what: "\"\(spot.text)\"", across: (spot.left - 0.03)...(spot.right + 0.03), down: (top - 0.02)...(bottom + 0.02)))
        }
    }
    // The wide buttons and the weapons' cards span 0.12 to 0.88 across: their zones leave the
    // margin either side, where the list is dragged, and end where the list does.
    let wide = 0.10...0.90
    func clipped(_ top: Double, _ bottom: Double) -> ClosedRange<Double> { top...max(top, min(bottom, WorkshopLayout.listBottom)) }
    for unlock in page.unlocks {
        zones.append(ForbiddenZone(what: "the button \"\(unlock.text)\"", across: wide, down: clipped(unlock.down - 0.045, unlock.down + 0.075)))
    }
    if let ultimate = page.ultimate {
        if let down = ultimate.newWeaponDown {
            zones.append(ForbiddenZone(what: "the button New Ultimate Weapon", across: wide, down: clipped(down - 0.04, down + 0.065)))
        }
        // A weapon's boxes begin 0.312 across: their zone leaves its drawing, at their left.
        for weapon in ultimate.weapons {
            zones.append(ForbiddenZone(what: "\(weapon.name)'s boxes", across: 0.29...0.90, down: clipped(weapon.nameDown + 0.015, weapon.nameDown + 0.115)))
        }
    }
    return zones
}

/// Whether a tap may be made, and why not when it may not. `page` and `zones` are of the look the
/// tap is aimed from; `context` is where that look says the game is.
func workshopTapVerdict(_ purpose: WorkshopTapPurpose, at point: (across: Double, down: Double), context: WorkshopTapContext,
                        page: WorkshopPageView, zones: [ForbiddenZone]) -> WorkshopTapVerdict {
    func near(_ a: Double, _ b: Double, _ within: Double = 0.01) -> Bool { abs(a - b) <= within }
    let onCardsTab = page.tab.map { $0 != .ultimate } ?? false
    // The purpose: where the game must be, and the one place it may tap.
    switch purpose {
    case .navWorkshop:
        guard context == .mainMenu else { return .refused("the Workshop's icon is only tapped from the main menu") }
        guard near(point.across, WorkshopLayout.navWorkshopAcross), near(point.down, WorkshopLayout.navDown) else { return .refused("not where the Workshop's icon is") }
    case .navHome:
        guard context == .workshop, page.isWorkshop else { return .refused("the battle icon is only tapped from the Workshop, with nothing over it") }
        guard near(point.across, WorkshopLayout.navHomeAcross), near(point.down, WorkshopLayout.navDown) else { return .refused("not where the battle icon is") }
    case .tab(let tab):
        guard context == .workshop, page.tab != nil else { return .refused("a tab is only changed on the Workshop, its heading read") }
        guard page.tab != tab else { return .refused("the \(tab.rawValue) tab is open already") }
        guard near(point.across, tab.iconAcross), near(point.down, WorkshopLayout.tabIconsDown) else { return .refused("not where the \(tab.rawValue) tab's icon is") }
    case .multiplierButton:
        guard context == .workshop, onCardsTab, let at = page.multiplierAt, page.choices == nil else { return .refused("no multiplier button was read") }
        guard near(point.across, at.across, 0.02), near(point.down, at.down, 0.015), point.across > 0.7, (0.205...WorkshopLayout.listTop).contains(point.down) else {
            return .refused("not on the multiplier button")
        }
    case .multiplierChoice(let label):
        guard context == .workshop, let choices = page.choices, let row = page.choicesDown else { return .refused("the multiplier choices are not open") }
        // A choice the recogniser missed is where the game always draws it, when the row was read.
        let at = choices[label] ?? (page.multiplier == label ? page.multiplierAt?.across : nil) ?? (choices.count >= 2 ? WorkshopLayout.choiceAcross[label] : nil)
        guard let across = at, near(point.across, across, 0.02), near(point.down, row, 0.015), (0.25...0.86).contains(point.across) else {
            return .refused("not on the choice \(label)")
        }
    case .cardName(let name):
        guard context == .workshop, onCardsTab else { return .refused("a card's name is only tapped on the Workshop's Attack, Defense or Utility tab") }
        guard let card = page.cards.first(where: { $0.name == name && $0.whole }) else { return .refused("no whole card named \(name) was read") }
        let box = card.nameBox
        guard ((box.left - 0.005)...(box.right + 0.005)).contains(point.across), ((box.top - 0.005)...(box.bottom + 0.005)).contains(point.down),
              WorkshopLayout.nameSpan[card.column].contains(point.across),
              ((WorkshopLayout.listTop + 0.02)...WorkshopLayout.cardsEndDown).contains(point.down) else {
            return .refused("not on the name of \(name)")
        }
    case .weaponIcon(let name):
        guard context == .workshop, page.tab == .ultimate else { return .refused("a weapon's drawing is only tapped on the Ultimate tab") }
        guard let weapon = page.ultimate?.weapons.first(where: { $0.name == name && $0.whole }) else { return .refused("no whole weapon named \(name) was read") }
        guard (weaponIconSpan.across.lowerBound + 0.01...weaponIconSpan.across.upperBound - 0.01).contains(point.across),
              ((weapon.nameDown + weaponIconSpan.below.lowerBound + 0.01)...(weapon.nameDown + weaponIconSpan.below.upperBound - 0.01)).contains(point.down),
              ((WorkshopLayout.listTop + 0.02)...(WorkshopLayout.listBottom - 0.02)).contains(point.down) else {
            return .refused("not on the drawing of \(name)")
        }
    case .closePopUp:
        guard context == .popUp else { return .refused("no pop-up is open") }
        guard near(point.across, WorkshopLayout.closeMargin.across, 0.005), near(point.down, WorkshopLayout.closeMargin.down, 0.005) else {
            return .refused("not the blank margin")
        }
    case .drag:
        guard context == .workshop, page.tab != nil else { return .refused("the list is only dragged on the Workshop, with nothing over it") }
        guard point.across <= 0.07, ((WorkshopLayout.listTop + 0.02)...(WorkshopLayout.listBottom - 0.02)).contains(point.down) else {
            return .refused("not in the margin beside the list")
        }
    case .preset(let name):
        guard context == .workshop, page.isWorkshop else { return .refused("a Workshop preset is only tapped on the Workshop, with nothing over it") }
        guard let button = page.presets.first(where: { presetNameKey($0.name) == presetNameKey(name) }) else {
            return .refused("no Workshop preset named \(name) was read")
        }
        let top = Double(1 - button.box.maxY), bottom = Double(1 - button.box.minY)
        guard ((button.left - 0.005)...(button.right + 0.005)).contains(point.across), ((top - 0.005)...(bottom + 0.005)).contains(point.down),
              WorkshopLayout.presetsDown.contains(point.down) else {
            return .refused("not on the name of the Workshop preset \(name)")
        }
    }
    // Clear of everything that buys or leaves (the purpose's own band aside: a tab icon is in the
    // tab icons', the bottom bar's icons in its).
    for zone in zones where zone.contains(point) {
        if case .tab = purpose, zone.what == "the tab icons" { continue }
        if purpose == .navWorkshop || purpose == .navHome, zone.what == "the bottom bar" { continue }
        if case .preset = purpose, zone.what == "the workshop presets" { continue }
        return .refused("it is on \(zone.what)")
    }
    return WorkshopTapVerdict(allowed: true, why: "")
}

/// No tap is aimed from a look taken before the tap before it: the page may have moved since.
struct WorkshopTapClock: Sendable {
    private(set) var lastTap: Date? = nil
    func mayTap(lookTakenAt: Date) -> Bool { lastTap.map { lookTakenAt > $0 } ?? true }
    mutating func tapped(at date: Date = Date()) { lastTap = date }
}

/// What a tap on a name must leave as it was: the coins, gems and stones along the top, and the
/// tapped card's or weapon's figures, by name ("value", "price"; "Damage value", "Damage cost").
struct WorkshopSnapshot: Equatable, Sendable {
    var coins: Double? = nil
    var gems: Int? = nil
    var stones: Int? = nil
    var figures: [String: String] = [:]

    init(page: WorkshopPageView, card: String? = nil, weapon: String? = nil) {
        coins = page.topBar.coinsValue
        gems = page.topBar.gems
        stones = page.topBar.stones
        if let name = card, let card = page.cards.first(where: { $0.name == name }) {
            if let value = card.value { figures["value"] = cardValue(value) != nil ? mendCardFigure(value) : value }
            if card.maxed { figures["price"] = "Max" } else if let coins = card.priceCoins { figures["price"] = String(format: "%.6g", coins) }
        }
        if let name = weapon, let weapon = page.ultimate?.weapons.first(where: { $0.name == name }) {
            for stat in weapon.stats {
                let label = stat.label ?? "box \(stat.column + 1)"
                if let value = stat.value { figures["\(label) value"] = value }
                if stat.maxed { figures["\(label) cost"] = "Max" } else if let stones = stat.costStones { figures["\(label) cost"] = "\(stones)" }
            }
        }
    }
}

/// What differs between two reads of the top bar, of what both read.
func topBarChanges(_ before: WorkshopTopBar, _ after: WorkshopTopBar) -> [String] {
    var changes: [String] = []
    if let a = before.coinsValue, let b = after.coinsValue, a != b { changes.append("coins \(abbreviated(a)) → \(abbreviated(b))") }
    if let a = before.gems, let b = after.gems, a != b { changes.append("gems \(a) → \(b)") }
    if let a = before.stones, let b = after.stones, a != b { changes.append("stones \(a) → \(b)") }
    return changes
}

/// What differs between two snapshots, of what both read.
func snapshotChanges(_ before: WorkshopSnapshot, _ after: WorkshopSnapshot) -> [String] {
    var changes = topBarChanges(WorkshopTopBar(coinsValue: before.coins, gems: before.gems, stones: before.stones),
                                WorkshopTopBar(coinsValue: after.coins, gems: after.gems, stones: after.stones))
    for (key, a) in before.figures.sorted(by: { $0.key < $1.key }) {
        if let b = after.figures[key], a != b { changes.append("\(key) \(a) → \(b)") }
    }
    return changes
}

/// What the game's export counts of spending, before and after: any rise is something bought.
struct ExportSpend: Equatable, Sendable {
    var workshopUpgradesBought: Double? = nil
    var coinsSpentWorkshop: Double? = nil
    var stonesSpent: Double? = nil
    var coins: Double? = nil
    var stones: Double? = nil

    init(_ root: [String: Any]) {
        func number(_ name: String) -> Double? { (root[name] as? NSNumber)?.doubleValue }
        workshopUpgradesBought = number("TotalWorkshopUpgradesBought")
        coinsSpentWorkshop = number("TotalCoinsSpentWorkshop")
        stonesSpent = number("TotalStonesSpent")
        coins = number("Coins")
        stones = number("Stones")
    }

    var fields: [String: Any] {
        var fields: [String: Any] = [:]
        if let n = workshopUpgradesBought { fields["workshopUpgradesBought"] = n }
        if let n = coinsSpentWorkshop { fields["coinsSpentWorkshop"] = n }
        if let n = stonesSpent { fields["stonesSpent"] = n }
        return fields
    }
}

/// The counts that rose between two exports: none, when nothing was bought.
func exportSpendRises(_ before: ExportSpend, _ after: ExportSpend) -> [String] {
    var rises: [String] = []
    func check(_ name: String, _ a: Double?, _ b: Double?) { if let a = a, let b = b, b > a { rises.append("\(name) \(a) → \(b)") } }
    check("workshop upgrades bought", before.workshopUpgradesBought, after.workshopUpgradesBought)
    check("coins spent in the workshop", before.coinsSpentWorkshop, after.coinsSpentWorkshop)
    check("stones spent", before.stonesSpent, after.stonesSpent)
    return rises
}
