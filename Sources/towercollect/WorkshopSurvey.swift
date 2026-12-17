// --workshop-survey: out of a battle, the Workshop read through, every upgrade's info opened, and
// nothing bought. --workshop-read: what a kept picture of the Workshop shows, as the survey reads
// it, and what it would tap there. The page is read in WorkshopPage.swift and WorkshopUltimate.swift;
// every tap is put to WorkshopGuard.swift first.

import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Reading a look

/// The two ways the list is read. Read whole, the window loses short words (the Orbs card's "4" and
/// "Max", Chain Lightning's "x2" and "5"); its list read apart loses fewer, and the two ways lose
/// different ones (pictures of 2026-12-07): the plain colours at twice the size read the Orbs "4"
/// and a weapon's costs without the stone after them ("30"), the grey inverted at its own size
/// Chain Lightning's "x2". Each look reads the list both ways and keeps the words of the second
/// the first has nothing at.
let plainTwice = Preparation(scale: 2, grey: false, invert: false)
let greyInverted = Preparation(scale: 1, grey: true, invert: true)

/// The words of a picture of the Workshop. The top of the window (the bar, the heading) and the list
/// are read apart, the top at twice its size (at its own it came back with words put where others
/// are: "WORKSHO" over the title bar, "The Tow" where "Dissonant" is, with the multiplier's choices
/// open); they overlap from 0.22 to 0.30 down, so that a word near where they meet is whole
/// in one of them, and each keeps its own side of 0.25. Then a card (or a weapon's box) whose value
/// or price is still not read has its button read again by itself (`closerWords`).
func workshopWords(_ image: CGImage) -> [Word] {
    let split = 0.25
    let top = CGRect(x: 0, y: 1 - 0.30, width: 1, height: 0.30)
    let list = CGRect(x: 0, y: 1 - WorkshopLayout.listBottom, width: 1, height: WorkshopLayout.listBottom - 0.22)
    func side(_ words: [Word], upper: Bool) -> [Word] { words.filter { (1 - Double($0.box.midY) < split) == upper } }
    let shot = Shot(image)
    let listWords = mergedWords(recogniseParts(shot, as: plainTwice, regions: [list]), recogniseParts(shot, as: greyInverted, regions: [list]))
    let words = closerWords(shot, side(recogniseParts(shot, as: Preparation(scale: 2, grey: true, invert: true), regions: [top]), upper: true) + side(listWords, upper: false))
    return closerInfoWords(shot, words)
}

/// An info pop-up whose level (or max level) was not read has that line read by itself, the ways
/// tried in turn. Enemy Attack Level Skip's Current Level, a lone "0", was lost in the pop-up's read
/// (the survey of 2026-12-07 20:35), and in every read of its figure alone; read with its label it
/// came back as the letter "O", which a level's figure can only be as a 0.
func closerInfoWords(_ shot: Shot, _ words: [Word]) -> [Word] {
    guard let read = UpgradeInfoRead(words), read.level == nil || read.maxLevel == nil else { return words }
    func whole(_ word: Word) -> Bool { firstMatch(#"^\d[\d,]*$"#, in: latin(word.text.trimmingCharacters(in: .whitespaces))) != nil }
    var result = words
    for (pattern, missing) in [(#"^Current\s*Level$"#, read.level == nil), (#"^Max\s*Level$"#, read.maxLevel == nil)] where missing {
        guard let label = words.first(where: { firstMatch(pattern, in: latin($0.text.trimmingCharacters(in: .whitespaces))) != nil && abs($0.box.midX - 0.44) < 0.15 }) else {
            continue
        }
        // The line: the label and its figure, short of where the dimmed cards show at the right. What
        // the recogniser makes of it changes with where the part is cut (Enemy Health Level Skip's
        // "0" came only plain at three times its size, and only cut one way), so a few cuts are tried.
        // Every cut ends inside the pop-up (its edge is 0.775 across, its figures 0.62): the dimmed
        // cards beyond it show their own figures ("89%" beside this one), which no cut may take in.
        let line = CGRect(x: label.box.minX - 0.01, y: label.box.midY - 0.017, width: 0.74 - (label.box.minX - 0.01), height: 0.034)
        let cuts = [line, line.insetBy(dx: 0, dy: -0.004), CGRect(x: label.box.minX - 0.03, y: line.minY - 0.002, width: 0.72 - (label.box.minX - 0.03), height: 0.038)]
        func found(_ words: [Word]) -> Bool { words.contains { whole($0) && $0.box.minX > label.box.maxX && $0.box.maxX < 0.74 } }
        var closer: [Word] = []
        search: for cut in cuts {
            for way in closerWays + [Preparation(scale: 2, grey: true, invert: true), Preparation(scale: 3, grey: true, invert: true)] {
                closer = mergedWords(closer, recogniseParts(shot, as: way, regions: [cut]).map { word in
                    // A lone O right of the label is its 0.
                    guard word.box.minX > label.box.maxX, ["O", "o", "О", "о"].contains(word.text.trimmingCharacters(in: .whitespaces)) else { return word }
                    return Word(text: "0", box: word.box, confidence: word.confidence)
                })
                if found(closer) { break search }
            }
        }
        // The recogniser reads every lone digit of these figures but a 0, which it does not see at
        // all, in any cut or way (Health Regen, Defense Absolute and both Level Skips at level 0 on
        // 2026-12-07). A figure that is one glyph drawn as a ring is that 0.
        let cell = CGRect(x: label.box.maxX + 0.01, y: label.box.midY - 0.015, width: 0.74 - (label.box.maxX + 0.01), height: 0.03)
        if !found(closer), let image = cropped(shot.image, to: cell), loneRing(image) {
            closer.append(Word(text: "0", box: CGRect(x: cell.midX - 0.01, y: label.box.minY, width: 0.02, height: label.box.height), confidence: 0.5))
        }
        guard found(closer) else { continue }
        let span = cuts.reduce(CGRect.null) { $0.union($1) }
        result.removeAll { span.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        result += closer.filter { span.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) && $0.box.maxX < 0.74 }
    }
    return result
}

/// The words of `first`, and those of `second` where `first` has none: a word of the second whose
/// middle is in none of the first's, and none of whose middles is in it.
func mergedWords(_ first: [Word], _ second: [Word]) -> [Word] {
    first + second.filter { extra in
        !first.contains { word in
            word.box.insetBy(dx: -0.004, dy: -0.003).contains(CGPoint(x: extra.box.midX, y: extra.box.midY))
                || extra.box.contains(CGPoint(x: word.box.midX, y: word.box.midY))
        }
    }
}

/// Each button a look left short read again by itself: the recogniser drops a lone short word in a
/// whole list that it reads in a small part, and which way of showing the part reads it varies
/// from word to word (Inner Land Mines' "3" came only grey and inverted at twice its size, the Orbs
/// "4" also plain). So the ways are tried in turn until the part has all its lines. The words of
/// the part replace those the list's read gave inside it.
let closerWays = [plainTwice, greyInverted, Preparation(scale: 2, grey: true, invert: true), Preparation(scale: 3, grey: false, invert: false)]

func closerWords(_ shot: Shot, _ words: [Word]) -> [Word] {
    var result = words
    // The whole button first; then, for what is still not read, the line's own cell alone.
    for cells in [false, true] {
        for part in shortParts(readWorkshopPage(result), cells: cells) {
            var closer: [Word] = []
            for way in closerWays {
                closer = mergedWords(closer, recogniseParts(shot, as: way, regions: [part.box]))
                if spotLines(closer.map(WorkshopSpot.init)).count >= part.lines { break }
            }
            // A card's value cell that is still empty may hold the one figure the recogniser never
            // reads: a lone 0 (Defense Absolute at level 0, 2026-12-07 21:07), drawn as a ring.
            // (Its box's glowing edge left out: it would be ink.)
            if cells, closer.isEmpty, part.value, let image = cropped(shot.image, to: part.box.insetBy(dx: part.box.width * 0.15, dy: part.box.height * 0.12)),
               loneRing(image, white: true) || loneRing(image, white: false) {
                closer = [Word(text: "0", box: part.box.insetBy(dx: part.box.width * 0.35, dy: part.box.height * 0.25), confidence: 0.5)]
            }
            // A cell's read replaces the button's only when it found its line.
            guard !closer.isEmpty, !cells || spotLines(closer.map(WorkshopSpot.init)).count >= part.lines else { continue }
            result.removeAll { part.box.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
            result += closer
        }
    }
    return result
}

/// The parts of a page to read again: each button (or weapon box) with a line not read, and how
/// many lines it shows; or, `cells`, each line not read, by itself.
func shortParts(_ page: WorkshopPageView, cells: Bool) -> [(box: CGRect, lines: Int, value: Bool)] {
    func part(_ across: ClosedRange<Double>, _ top: Double, _ bottom: Double, _ lines: Int, value: Bool = false) -> (box: CGRect, lines: Int, value: Bool)? {
        guard top > WorkshopLayout.listTop, bottom < WorkshopLayout.listBottom else { return nil }
        return (CGRect(x: across.lowerBound, y: 1 - bottom, width: across.upperBound - across.lowerBound, height: bottom - top), lines, value)
    }
    var parts: [(box: CGRect, lines: Int, value: Bool)?] = []
    for card in page.cards where card.value == nil || card.price == nil {
        // The button: its column, from above the value to under the price; its value's cell is the
        // upper half, its price's the lower.
        let x = WorkshopLayout.buttonAcross[card.column], across = (x - WorkshopLayout.buttonHalfWidth)...(x + WorkshopLayout.buttonHalfWidth)
        if !cells {
            parts.append(part(across, card.nameDown - 0.045, card.nameDown + 0.05, 2))
        } else {
            if card.value == nil { parts.append(part(across, card.nameDown - 0.04, card.nameDown + 0.003, 1, value: true)) }
            if card.price == nil { parts.append(part(across, card.nameDown + 0.008, card.nameDown + 0.05, 1)) }
        }
    }
    for weapon in page.ultimate?.weapons ?? [] where weapon.whole {
        for stat in weapon.stats where stat.label == nil || stat.value == nil || stat.cost == nil {
            let band = weaponColumns[stat.column], top = weapon.nameDown
            if !cells {
                parts.append(part(band.lowerBound...band.upperBound, top + weaponLabelBelow.lowerBound, top + weaponCostBelow.upperBound, 3))
            } else {
                let inset = (band.lowerBound + 0.01)...(band.upperBound - 0.01)
                if stat.value == nil { parts.append(part(inset, top + 0.042, top + 0.071, 1)) }
                if stat.cost == nil { parts.append(part(inset, top + 0.074, top + 0.106, 1)) }
            }
        }
    }
    return parts.compactMap { $0 }
}

/// Whether a picture holds one glyph of the figures' cyan (or, `white`, of a card's white), drawn
/// as a ring: the game's 0. One glyph
/// (its columns of ink make one run), at least ten pixels tall, whose middle row crosses the ink
/// twice (its two sides) and whose middle column crosses it twice (its top and bottom), with no ink
/// at its middle. A 6, 8 or 9 crosses three times down its middle, a 4 or 7 never encloses its
/// middle, and two glyphs or more are not one run.
func loneRing(_ image: CGImage, white: Bool = false) -> Bool {
    guard let pixels = Pixels(image), pixels.width > 4, pixels.height > 4 else { return false }
    let columns = (0..<pixels.width).filter { x in (0..<pixels.height).contains { pixels.isInk(x, $0, white: white) } }
    let rows = (0..<pixels.height).filter { y in (0..<pixels.width).contains { pixels.isInk($0, y, white: white) } }
    guard let left = columns.first, let right = columns.last, let top = rows.first, let bottom = rows.last,
          columns.count == right - left + 1, bottom - top + 1 >= 10, right - left + 1 >= 5 else { return false }
    func runs(_ cells: [Bool]) -> Int { zip([false] + cells, cells).filter { !$0 && $1 }.count }
    let midY = (top + bottom) / 2, midX = (left + right) / 2
    let across = runs((left...right).map { pixels.isInk($0, midY, white: white) })
    let down = runs((top...bottom).map { pixels.isInk(midX, $0, white: white) })
    return across == 2 && down == 2 && !pixels.isInk(midX, midY, white: white)
}

/// --workshop-read <picture|folder>: what each picture shows, as the survey reads it. Clicks nothing.
func readWorkshopPictures(_ path: String) {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { fail("\(path): no such file or folder") }
    let files = isFolder.boolValue
        ? ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".png") }.sorted().map { "\(path)/\($0)" }
        : [path]
    for file in files {
        guard let image = loadImage(file) else { print("\(file): not a picture"); continue }
        let words = workshopWords(image)
        print(paint((file as NSString).lastPathComponent, .bold) + "  " + describeWorkshopLook(words))
        // TOWER_PANEL_DUMP=1: every word as a test's fixture writes it: its text, its middle across
        // and down, its width and height.
        if ProcessInfo.processInfo.environment["TOWER_PANEL_DUMP"] == "1" {
            for spot in words.map(WorkshopSpot.init).sorted(by: { $0.down < $1.down }) {
                let text = spot.text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                print(String(format: "    (\"%@\", %.3f, %.3f, %.3f, %.3f),", text, spot.across, spot.down, spot.word.box.width, spot.word.box.height))
            }
        }
    }
}

/// A look's page and pop-up, as lines of text.
func describeWorkshopLook(_ words: [Word]) -> String {
    let screen = workshopScreen(words)
    var out = screen.name
    if let info = UpgradeInfoRead(words) {
        out += "\n  info: \(info.title ?? "?") — \(info.text)" + (info.description.map { "\n    \"\($0)\"" } ?? "")
        return out
    }
    if let info = UltimateInfoRead(words) {
        out += "\n  weapon info: \(info.title)" + (info.description.map { "\n    \"\($0)\"" } ?? "")
        for row in info.stats { out += "\n    stat  \(row.label) = \(row.value ?? "?")" }
        for row in info.enhancements { out += "\n    enh.  \(row.label)" + (row.value.map { " = \($0)" } ?? "") }
        return out
    }
    let page = readWorkshopPage(words)
    guard page.isWorkshop || page.tab != nil else { return out }
    let bar = page.topBar
    out += "  tab \(page.tab?.rawValue ?? "?")  multiplier \(page.multiplier ?? "?")" + (page.choices.map { "  choices open: \($0.keys.sorted().joined(separator: " "))" } ?? "")
        + "  coins \(bar.coins ?? "?")  gems \(bar.gems.map(String.init) ?? "?")  stones \(bar.stones.map(String.init) ?? "?")"
    for card in page.cards {
        out += "\n  " + (card.whole ? "■ " : "□ ") + card.name.padding(toLength: 26, withPad: " ", startingAt: 0)
            + (card.value ?? "—").padding(toLength: 14, withPad: " ", startingAt: 0)
            + (card.maxed ? "Max" : card.priceCoins.map { abbreviated($0) + " (\(card.price ?? ""))" } ?? (card.price.map { "?? \($0)" } ?? "—"))
            + String(format: "   name at %.3f, %.3f", card.nameAcross, card.nameDown)
    }
    for unlock in page.unlocks { out += "\n  ✕ \(unlock.text) at \(String(format: "%.3f", unlock.down))" }
    if let ultimate = page.ultimate {
        if let down = ultimate.newWeaponDown { out += "\n  ✕ New Ultimate Weapon (\(ultimate.newWeaponStones.map(String.init) ?? "?") stones) at \(String(format: "%.3f", down))" }
        for weapon in ultimate.weapons {
            out += "\n  " + (weapon.whole ? "■ " : "□ ") + weapon.name.padding(toLength: 20, withPad: " ", startingAt: 0)
            out += weapon.stats.map { "\($0.label ?? "?") \($0.value ?? "?") [\($0.maxed ? "Max" : $0.costStones.map(String.init) ?? ($0.cost ?? "?"))]" }.joined(separator: " | ")
        }
    }
    out += "\n" + plannedTaps(words, screen: screen, page: page)
    return out
}

/// The taps the survey would make on a look, each with the guard's verdict; and a sweep of the
/// whole window, every purpose at every point, for any allowed where a figure, a Max or a button
/// that buys was read.
func plannedTaps(_ words: [Word], screen: WorkshopScreen, page: WorkshopPageView) -> String {
    let context = screen.tapContext
    let zones = workshopForbiddenZones(words, page: page)
    var planned: [(WorkshopTapPurpose, (across: Double, down: Double))] = []
    for card in page.cards where card.whole { planned.append((.cardName(card.name), (card.nameAcross, card.nameDown))) }
    for weapon in page.ultimate?.weapons ?? [] where weapon.whole { planned.append((.weaponIcon(weapon.name), (weapon.iconAcross, weapon.iconDown))) }
    for tab in WorkshopTab.allCases where tab != page.tab { planned.append((.tab(tab), (tab.iconAcross, WorkshopLayout.tabIconsDown))) }
    if let at = page.multiplierAt, page.choices == nil { planned.append((.multiplierButton, at)) }
    if let choices = page.choices, let row = page.choicesDown { for (label, across) in choices { planned.append((.multiplierChoice(label), (across, row))) } }
    planned.append((.drag, (WorkshopLayout.dragAcross, WorkshopLayout.dragFrom)))
    planned.append((.drag, (WorkshopLayout.dragAcross, WorkshopLayout.dragTo)))
    planned.append((.closePopUp, WorkshopLayout.closeMargin))
    planned.append((.navHome, (WorkshopLayout.navHomeAcross, WorkshopLayout.navDown)))
    planned.append((.navWorkshop, (WorkshopLayout.navWorkshopAcross, WorkshopLayout.navDown)))
    var allowed: [String] = [], refused = 0
    for (purpose, point) in planned {
        let verdict = workshopTapVerdict(purpose, at: point, context: context, page: page, zones: zones)
        if verdict.allowed { allowed.append(purpose.description) } else { refused += 1 }
    }
    let leaks = workshopTapLeaks(words, context: context, page: page)
    return "  taps allowed: " + (allowed.isEmpty ? "none" : allowed.joined(separator: "; ")) + " (\(refused) refused)"
        + (leaks.isEmpty ? "\n  sweep: nothing that buys can be tapped" : "\n  " + warning("sweep: \(leaks.count) taps allowed on what buys: \(leaks.prefix(5).joined(separator: "; "))"))
}

/// Every tap the guard would allow on what buys, as a look read it: each figure and Max in the
/// list, each wide button, each weapon's boxes and each column of buttons, swept a hundredth across
/// and half a hundredth down, for every purpose the survey has and a preset switch's. None, as it
/// should be.
func workshopTapLeaks(_ words: [Word], context: WorkshopTapContext, page: WorkshopPageView) -> [String] {
    let zones = workshopForbiddenZones(words, page: page)
    let buying = zones.filter { $0.what.hasPrefix("\"") || $0.what.hasPrefix("the button") || $0.what.hasSuffix("boxes") || $0.what.hasSuffix("column of buttons") }
    let purposes: [WorkshopTapPurpose] = page.cards.map { .cardName($0.name) } + (page.ultimate?.weapons.map { .weaponIcon($0.name) } ?? [])
        + [.drag, .closePopUp, .multiplierButton, .navHome, .navWorkshop] + WorkshopTab.allCases.map { .tab($0) }
        + (page.choices?.keys.map { .multiplierChoice($0) } ?? []) + page.presets.map { .preset($0.name) }
    var leaks: [String] = []
    for zone in buying {
        for across in stride(from: zone.across.lowerBound, through: zone.across.upperBound, by: 0.01) {
            for down in stride(from: zone.down.lowerBound, through: zone.down.upperBound, by: 0.005) {
                for purpose in purposes where workshopTapVerdict(purpose, at: (across, down), context: context, page: page, zones: zones).allowed {
                    leaks.append("\(purpose) at \(String(format: "%.2f, %.3f", across, down)) in \(zone.what)")
                }
            }
        }
    }
    return leaks
}

// MARK: - The survey
//
// Out of a battle: from the main menu (or the Workshop already open) the hammer opens the Workshop.
// The multiplier is set to x1 (it is one for all the tabs: the export's `WorkshopBuyMultiplier`),
// and each of Attack, Defense and Utility is read from the top of its list to its end, a card's name
// tapped for its info as it comes into sight whole, the info read and kept, and closed with a tap
// in the margin. Then the Ultimate tab, a weapon's name for its info the same way. Then the
// multiplier as it was, the tab it was on, and the main menu if that is where it began.
//
// The first name tapped is a card that cannot be bought (Max, or dearer than the coins held), so
// that a tap aimed wrong could not spend anything. After every info is closed the coins, gems and
// stones, and the tapped card's value and price, must read as before: anything else ends the
// survey. The game's export is copied before and after (exports/), and a rise in what it counts as
// spent is said. Everything read goes to workshop.json; every info's picture is kept.

/// One look at the Workshop: the picture, its words read the Workshop's way, when it was taken, and
/// what it shows.
struct WorkshopLook {
    let look: Look
    let at: Date
    let screen: WorkshopScreen
    let page: WorkshopPageView
    var words: [Word] { look.words }
    var context: WorkshopTapContext { screen.tapContext }
}

/// A card's entry in the record: what its card showed and what its info said.
struct WorkshopUpgradeEntry {
    var info: UpgradeInfo?
    var card: WorkshopCard
    var sightings = 1
    var read: UpgradeInfoRead? = nil
    var file: String? = nil
    var tapped = false
    var firstTap = false
    var titleMatches: Bool? = nil

    var fields: [String: Any] {
        var fields: [String: Any] = ["name": info?.name ?? card.name, "tapped": tapped]
        if let info = info {
            fields["stat"] = info.stat
            fields["categoryIndex"] = info.key.index
        }
        var shown: [String: Any] = ["read": card.name, "maxed": card.maxed, "column": card.column, "sightings": sightings]
        if let value = card.value {
            shown["value"] = value
            if let parsed = cardValue(value) {
                shown["valueNumber"] = parsed.number
                shown["valueUnit"] = parsed.unit
            }
        }
        if let price = card.price, !card.maxed { shown["price"] = price }
        if let coins = card.priceCoins { shown["priceCoins"] = coins }
        fields["card"] = shown
        if let read = read {
            var info = read.fields
            info["title"] = info.removeValue(forKey: "name")
            if let file = file { info["file"] = file }
            fields["info"] = info
        }
        if let matches = titleMatches { fields["titleMatchesCard"] = matches }
        if firstTap { fields["firstTap"] = true }
        return fields
    }
}

/// A weapon's entry in the record.
struct WorkshopWeaponEntry {
    var card: WeaponCard
    var sightings = 1
    var read: UltimateInfoRead? = nil
    var file: String? = nil
    var tapped = false

    /// A later sighting fills in what an earlier one did not read.
    mutating func take(_ seen: WeaponCard) {
        sightings += 1
        for index in card.stats.indices where index < seen.stats.count {
            let later = seen.stats[index]
            if card.stats[index].label == nil { card.stats[index].label = later.label }
            if card.stats[index].value == nil { card.stats[index].value = later.value }
            if card.stats[index].cost == nil, later.cost != nil {
                (card.stats[index].cost, card.stats[index].costStones, card.stats[index].maxed) = (later.cost, later.costStones, later.maxed)
            }
        }
    }

    var fields: [String: Any] {
        var fields: [String: Any] = ["name": ultimateWeaponNames[card.slot], "read": card.name, "slot": card.slot, "tapped": tapped,
                                     "sightings": sightings, "stats": card.stats.map(\.fields)]
        if let read = read {
            var info = read.fields
            if let file = file { info["file"] = file }
            fields["info"] = info
        }
        return fields
    }
}

/// What the survey read of one tab.
struct WorkshopTabRecord {
    var tab: WorkshopTab
    var multiplier: String? = nil
    var pictures: [String] = []
    var upgrades: [String: WorkshopUpgradeEntry] = [:]
    var unmatched: [String: WorkshopCard] = [:]
    var weapons: [Int: WorkshopWeaponEntry] = [:]
    var newWeaponStones: Int? = nil
    var notSeen: [String] = []
    var endedOn: String? = nil

    var fields: [String: Any] {
        var fields: [String: Any] = ["tab": tab.rawValue, "heading": tab.heading, "pictures": pictures]
        if let multiplier = multiplier { fields["multiplier"] = multiplier }
        if tab == .ultimate {
            fields["weapons"] = weapons.sorted { $0.key < $1.key }.map(\.value.fields)
            if let stones = newWeaponStones { fields["newWeapon"] = ["stones": stones] }
        } else {
            fields["upgrades"] = upgrades.values.sorted { ($0.info?.key.index ?? 99, $0.card.name) < ($1.info?.key.index ?? 99, $1.card.name) }.map(\.fields)
            fields["unmatched"] = unmatched.values.sorted { $0.name < $1.name }.map { card -> [String: Any] in
                var entry: [String: Any] = ["read": card.name, "maxed": card.maxed, "tapped": false]
                if let value = card.value { entry["value"] = value }
                if let price = card.price, !card.maxed { entry["price"] = price }
                return entry
            }
        }
        if !notSeen.isEmpty { fields["notSeen"] = notSeen }
        if let ended = endedOn { fields["listEndedOn"] = ended }
        return fields
    }
}

/// --workshop-survey.
func surveyWorkshop() {
    guard AXIsProcessTrusted() else { fail("--workshop-survey clicks in the game, which needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    if clickMode == .background, setWindowLocation == nil {
        fail("--workshop-survey cannot click in the background on this system (a function it relies on is missing). Run it with --foreground-clicks instead.")
    }
    let table: UpgradeTable
    do { table = try loadUpgradeTable() } catch { fail("\(error) The survey names the cards by it.") }
    WorkshopSurvey(table: table).run()
}

final class WorkshopSurvey {
    let table: UpgradeTable
    let began = Date()
    var clock = WorkshopTapClock()
    var tabs: [WorkshopTab: WorkshopTabRecord] = [:]
    var startedOn = "?"
    var endedOn: String? = nil
    var topBefore: WorkshopTopBar? = nil
    var topAfter: WorkshopTopBar? = nil
    var multiplierBefore: String? = nil
    var multiplierRestored: Bool? = nil
    var export: [String: Any] = [:]
    var refusals: [[String: Any]] = []
    var notes: [String] = []
    var aborted: String? = nil
    var stopped = false
    /// The first name tap is on a card that cannot be bought; until it has gone as it should, no other.
    var firstTapDone = false
    /// Cards were in sight that could not be tapped before the first tap had gone well (`nextCard`).
    var cardsPassedOver = false
    var infoCount = 0

    init(table: UpgradeTable) { self.table = table }

    // MARK: Looking and tapping

    func look() -> WorkshopLook {
        guard let window = findWindow(owner: options.app), let image = picture(of: window) else { abort("the game's window is not on screen") }
        clickWindow = window
        let words = workshopWords(image)
        return WorkshopLook(look: Look(window: window, image: image, words: words), at: Date(), screen: workshopScreen(words), page: readWorkshopPage(words))
    }

    /// A tap, put to the guard first: refused, it is recorded with the picture, and nothing is tapped.
    @discardableResult
    func tap(_ purpose: WorkshopTapPurpose, at point: (across: Double, down: Double), on seen: WorkshopLook, region: CGRect, label: String) -> Bool {
        stopIfAsked()
        guard clock.mayTap(lookTakenAt: seen.at) else { abort("a tap on \(purpose) was aimed from a look older than the tap before it") }
        let zones = workshopForbiddenZones(seen.words, page: seen.page)
        let verdict = workshopTapVerdict(purpose, at: point, context: seen.context, page: seen.page, zones: zones)
        guard verdict.allowed else {
            let file = "workshop-refused-\(refusals.count + 1).png"
            keepPicture(seen.look.image, to: "\(outDir)/\(file)")
            refusals.append(["purpose": purpose.description, "point": [point.across, point.down], "why": verdict.why, "file": file])
            print(timePrefix(stamp()) + warning("a tap on \(purpose) at \(String(format: "%.3f, %.3f", point.across, point.down)) was refused: \(verdict.why) (\(file))."))
            return false
        }
        clock.tapped()
        tapUntilChanged(pointIn(seen.look.window, fx: point.across, fy: point.down), region: region, label: label, deadline: 1.0, in: seen.look.window, purpose: .survey)
        return true
    }

    /// The list dragged in the margin: `down`, to bring the cards below into sight.
    func drag(down: Bool, on seen: WorkshopLook) {
        stopIfAsked()
        let (from, to) = down ? (WorkshopLayout.dragFrom, WorkshopLayout.dragTo) : (WorkshopLayout.dragTo, WorkshopLayout.dragFrom)
        let zones = workshopForbiddenZones(seen.words, page: seen.page)
        for end in [from, to] {
            let verdict = workshopTapVerdict(.drag, at: (WorkshopLayout.dragAcross, end), context: seen.context, page: seen.page, zones: zones)
            guard verdict.allowed else { abort("a drag of the list was refused: \(verdict.why)") }
        }
        guard clock.mayTap(lookTakenAt: seen.at) else { abort("a drag was aimed from a look older than the tap before it") }
        clock.tapped()
        towercollect.drag(from: pointIn(seen.look.window, fx: WorkshopLayout.dragAcross, fy: from), to: pointIn(seen.look.window, fx: WorkshopLayout.dragAcross, fy: to),
                          settle: 0.1, slowing: true)
        _ = waitUntilStill("the Workshop's list", region: WorkshopLayout.listStillRegion, deadline: 1.5, in: seen.look.window)
    }

    func stopIfAsked() {
        guard stopRequested, !stopped else { return }
        stopped = true
        notes.append("stopped before the end (Escape or Ctrl-C)")
        finish()
        print("Stopped. What was read is in \(outDir)/workshop.json.")
        exit(0)
    }

    /// Ends the survey where it is: nothing more is tapped, what was read is written.
    func abort(_ why: String) -> Never {
        aborted = why
        write()
        fail("the Workshop survey stopped: \(why). Nothing more was tapped; what was read is in \(outDir)/workshop.json.")
    }

    func keep(_ seen: WorkshopLook, as name: String) -> String {
        keepPicture(seen.look.image, to: "\(outDir)/\(name)")
        return name
    }

    // MARK: The run

    func run() {
        print("Surveying the Workshop: every tab read through, each upgrade's info opened. Nothing is bought. Escape or Ctrl-C stops it.")
        // Where the game is, by the whole window read as well (a battle's signs are anywhere in it).
        guard let window = findWindow(owner: options.app), let image = picture(of: window) else { fail(noWindowText()) }
        clickWindow = window
        let startWords = mergedWords(workshopWords(image), recognise(image))
        let start = workshopScreen(startWords)
        writePNG(image, to: "\(outDir)/workshop-start.png")
        switch start {
        case .battle(let why): fail("the game shows a battle (\(why)). The Workshop survey runs outside one: go to the main menu or the Workshop, and start it again.")
        case .popUp: fail("a pop-up is open in the game: close it, and start the survey again.")
        case .other(let signature): fail("the game shows neither the main menu nor the Workshop (\(signature)): open one of them, and start the survey again.")
        case .mainMenu, .workshop: break
        }
        var seen = WorkshopLook(look: Look(window: window, image: image, words: startWords), at: Date(), screen: start, page: readWorkshopPage(startWords))
        if seen.screen == .mainMenu {
            startedOn = "main menu"
            tap(.navWorkshop, at: (WorkshopLayout.navWorkshopAcross, WorkshopLayout.navDown), on: seen, region: WorkshopLayout.headingRegion, label: "the Workshop")
            seen = look()
            for _ in 0..<3 where seen.screen != .workshop {
                pause(0.4)
                seen = look()
            }
            guard seen.screen == .workshop else { abort("the Workshop did not open from the main menu (the game shows \(seen.screen.name))") }
        } else {
            startedOn = "workshop"
        }
        keepExportCopy(.start)
        topBefore = seen.page.topBar
        let startTab = seen.page.tab
        print("Coins \(seen.page.topBar.coins ?? "?"), gems \(seen.page.topBar.gems.map(String.init) ?? "?"), stones \(seen.page.topBar.stones.map(String.init) ?? "?")"
            + "; on the \(startTab?.rawValue ?? "?") tab.")
        for tab in [WorkshopTab.attack, .defense, .utility] { seen = surveyCardTab(tab, from: seen) }
        seen = surveyUltimateTab(from: seen)
        // As it was: the multiplier (a cards tab has it), the tab, and the main menu.
        if let before = multiplierBefore, before != "x1" {
            seen = showTab(startTab.flatMap { $0 == .ultimate ? nil : $0 } ?? .attack, from: seen)
            seen = setMultiplier(before, from: seen)
            multiplierRestored = seen.page.multiplier == before
        }
        if let tab = startTab { seen = showTab(tab, from: seen) }
        seen = toTop(seen)
        topAfter = seen.page.topBar
        endedOn = "workshop"
        if startedOn == "main menu" {
            tap(.navHome, at: (WorkshopLayout.navHomeAcross, WorkshopLayout.navDown), on: seen, region: WorkshopLayout.headingRegion, label: "the main menu")
            let menu = look()
            endedOn = menu.screen == .mainMenu ? "main menu" : menu.screen.name
            _ = keep(menu, as: "workshop-end.png")
        } else {
            _ = keep(seen, as: "workshop-end.png")
        }
        keepExportCopy(.end)
        finish()
    }

    /// The record written, and what it holds said.
    func finish() {
        write()
        print("")
        for tab in WorkshopTab.allCases {
            guard let record = tabs[tab] else { continue }
            if tab == .ultimate {
                print(paint(tab.heading, .bold) + ": \(record.weapons.count) weapons, \(record.weapons.values.filter { $0.read != nil }.count) infos read")
            } else {
                print(paint(tab.heading, .bold) + ": \(record.upgrades.count) upgrades, \(record.upgrades.values.filter { $0.read != nil }.count) infos read"
                    + (record.notSeen.isEmpty ? "" : "; not read on the page (locked, or not read): \(record.notSeen.joined(separator: ", "))")
                    + (record.unmatched.isEmpty ? "" : "; not named: \(record.unmatched.keys.sorted().joined(separator: ", "))"))
            }
        }
        if let before = topBefore, let after = topAfter {
            let changes = topBarChanges(before, after)
            print(changes.isEmpty ? paint("Coins, gems and stones are as they were: \(before.coins ?? "?"), \(before.gems.map(String.init) ?? "?"), \(before.stones.map(String.init) ?? "?").", .green)
                                  : warning("the top bar changed: \(changes.joined(separator: ", "))."))
        }
        if let rises = export["spendRises"] as? [String], !rises.isEmpty { print(warning("the game's export counts more spent than before: \(rises.joined(separator: ", ")).")) }
        if !refusals.isEmpty { print(warning("\(refusals.count) tap\(refusals.count == 1 ? " was" : "s were") refused (see refusals in workshop.json).")) }
        print("Written to \(outDir)/workshop.json" + String(format: " (%.0f s).", Date().timeIntervalSince(began)))
    }

    func write() {
        var object: [String: Any] = [
            "kind": "workshopSurvey", "version": 1, "at": isoTime(began), "seconds": (Date().timeIntervalSince(began) * 10).rounded() / 10,
            "startedOn": startedOn, "table": ["source": table.source], "export": export, "refusals": refusals, "notes": notes,
            "stopped": stopped, "tabs": WorkshopTab.allCases.compactMap { tabs[$0]?.fields },
        ]
        object["aborted"] = aborted ?? NSNull()
        if let ended = endedOn { object["endedOn"] = ended }
        var top: [String: Any] = [:]
        if let before = topBefore { top["before"] = before.fields }
        if let after = topAfter { top["after"] = after.fields }
        if let before = topBefore, let after = topAfter {
            let changes = topBarChanges(before, after)
            top["unchanged"] = changes.isEmpty
            if !changes.isEmpty { top["changes"] = changes }
        }
        object["topBar"] = top
        var multiplier: [String: Any] = ["used": "x1"]
        if let before = multiplierBefore { multiplier["before"] = before }
        if let restored = multiplierRestored { multiplier["restored"] = restored }
        object["multiplier"] = multiplier
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
            FileManager.default.createFile(atPath: "\(outDir)/workshop.json", contents: data)
        }
    }

    /// A copy of the game's export, before and after; after, whether it was rewritten and counts
    /// anything more spent.
    let exportKeeper = ExportKeeper(folder: outDir)
    func keepExportCopy(_ why: ExportCopyReason) {
        let key = why == .start ? "copyBefore" : "copyAfter"
        switch exportKeeper.keep(why, battle: 0) {
        case .saved(let copy):
            export[key] = copy.file
            if why == .start, let parsed = readGameExport("\(outDir)/\(copy.file)") {
                export["exportedAt"] = copy.exportedAt
                export["ageSeconds"] = copy.ageSeconds
                if let version = parsed.gameVersion { export["gameVersion"] = version }
                if let active = parsed.roundActive { export["roundActive"] = active }
            }
            if why == .end, let before = export["copyBefore"] as? String {
                export["rewrittenDuringSurvey"] = true
                if let a = exportRoot("\(outDir)/\(before)"), let b = exportRoot("\(outDir)/\(copy.file)") {
                    let (spentBefore, spentAfter) = (ExportSpend(a), ExportSpend(b))
                    export["spendBefore"] = spentBefore.fields
                    export["spendAfter"] = spentAfter.fields
                    export["spendRises"] = exportSpendRises(spentBefore, spentAfter)
                }
            }
        case .unchanged(let file, _):
            export[key] = file
            if why == .end { export["rewrittenDuringSurvey"] = false }
        case .missing:
            notes.append("the game's export (tool_export.json) was not found: no copy was kept")
        case .failed(let text):
            notes.append(text)
        }
    }

    func exportRoot(_ path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    // MARK: Tabs, the multiplier, the list

    func showTab(_ tab: WorkshopTab, from seen: WorkshopLook) -> WorkshopLook {
        var seen = seen
        for _ in 0..<5 {
            guard seen.screen == .workshop else { abort("the Workshop is not showing (the game shows \(seen.screen.name))") }
            if seen.page.tab == tab, seen.page.choices == nil { return seen }
            if seen.page.choices != nil, let inUse = seen.page.multiplier, let at = seen.page.multiplierAt {
                // The choices' row is open over the heading: the one in use closes it.
                tap(.multiplierChoice(inUse), at: (at.across, seen.page.choicesDown ?? at.down), on: seen, region: WorkshopLayout.headingRegion, label: "the choices closed")
            } else {
                tap(.tab(tab), at: (tab.iconAcross, WorkshopLayout.tabIconsDown), on: seen, region: WorkshopLayout.headingRegion, label: "the \(tab.rawValue) tab")
            }
            seen = look()
        }
        abort("the \(tab.rawValue) tab would not open")
    }

    func setMultiplier(_ want: String, from seen: WorkshopLook) -> WorkshopLook {
        var seen = seen
        for _ in 0..<6 {
            guard seen.screen == .workshop else { abort("the Workshop is not showing (the game shows \(seen.screen.name))") }
            if seen.page.choices == nil, seen.page.multiplier == want { return seen }
            if let choices = seen.page.choices, let row = seen.page.choicesDown {
                let across = choices[want] ?? (seen.page.multiplier == want ? seen.page.multiplierAt?.across : nil) ?? WorkshopLayout.choiceAcross[want] ?? 0
                tap(.multiplierChoice(want), at: (across, row), on: seen, region: WorkshopLayout.headingRegion, label: "the multiplier \(want)")
            } else if let at = seen.page.multiplierAt {
                tap(.multiplierButton, at: at, on: seen, region: WorkshopLayout.headingRegion, label: "the multiplier's choices")
            } else {
                abort("the multiplier button was not read")
            }
            seen = look()
        }
        abort("the multiplier would not go to \(want)")
    }

    /// What of the list is in sight, to tell whether a drag moved it.
    func listNames(_ seen: WorkshopLook) -> [String] {
        seen.page.tab == .ultimate ? (seen.page.ultimate?.weapons.map(\.name) ?? []) + (seen.page.ultimate?.newWeaponDown != nil ? ["new"] : [])
                                   : seen.page.cards.map(\.name) + seen.page.unlocks.map(\.text)
    }

    /// The list at its top: dragged up until it does not move.
    func toTop(_ seen: WorkshopLook) -> WorkshopLook {
        var seen = seen
        for _ in 0..<10 {
            if seen.page.tab == .ultimate, seen.page.ultimate?.newWeaponDown != nil { return seen }
            if let tab = seen.page.tab?.upgradeTab,
               seen.page.cards.contains(where: { card in cardUpgrade(card.upgradeCard, tab: tab, table: table)?.key.index == 0 && card.whole }) {
                return seen
            }
            let names = listNames(seen)
            drag(down: false, on: seen)
            seen = look()
            if listNames(seen) == names { return seen }
        }
        return seen
    }

    // MARK: Attack, Defense, Utility

    func surveyCardTab(_ tab: WorkshopTab, from seen: WorkshopLook) -> WorkshopLook {
        guard let upgradeTab = tab.upgradeTab else { return seen }
        var seen = showTab(tab, from: seen)
        // The multiplier as it was, to be put back: it is the same on every cards tab.
        if multiplierBefore == nil { multiplierBefore = seen.page.multiplier ?? seen.page.choices.flatMap { _ in seen.page.multiplier } }
        seen = setMultiplier("x1", from: seen)
        seen = toTop(seen)
        var record = tabs[tab] ?? WorkshopTabRecord(tab: tab)
        record.multiplier = seen.page.multiplier
        print(paint(tab.heading, .bold))
        var lastNames: [String]? = nil
        // Twice where the first time passed cards over, waiting for one it might tap first (`nextCard`): they
        // are up the list by then, and were never gone back to.
        passes: for pass in 0..<2 {
        if pass > 0 {
            guard cardsPassedOver, firstTapDone else { break passes }
            seen = toTop(seen)
            lastNames = nil
        }
        cardsPassedOver = false
        for step in 1...20 {
            record.pictures.append(keep(seen, as: "workshop-\(tab.rawValue)-\(String(format: "%02d", pass * 20 + step)).png"))
            tabs[tab] = record
            // The whole cards in sight, each new one's info opened. Until the first tap has gone as
            // it should, only a card that cannot be bought is tapped.
            var pending = seen.page.cards.filter(\.whole)
            if let multiplier = seen.page.multiplier, multiplier != "x1" {
                seen = setMultiplier("x1", from: seen)
                pending = seen.page.cards.filter(\.whole)
            }
            while let card = nextCard(&pending, coins: seen.page.topBar.coinsValue) {
                let info = cardUpgrade(card.upgradeCard, tab: upgradeTab, table: table)
                let key = info.map { "\($0.key.index)" } ?? "name:" + upgradeNameKey(card.name)
                if var entry = record.upgrades[key] {
                    entry.sightings += 1
                    if entry.card.priceCoins == nil, !entry.card.maxed, card.priceCoins != nil || card.maxed { entry.card = card }
                    if entry.card.value.flatMap(cardValue) == nil, card.value.flatMap(cardValue) != nil { entry.card.value = card.value }
                    record.upgrades[key] = entry
                    continue
                }
                guard let named = info else { record.unmatched[card.name] = card; continue }
                // Opened from the newest look: the card's place in it.
                guard let now = seen.page.cards.first(where: { $0.name == card.name && $0.whole }) else { continue }
                let (entry, after) = openInfo(now, named, tab: tab, from: seen)
                record.upgrades[key] = entry
                tabs[tab] = record
                seen = after
            }
            tabs[tab] = record
            if let unlock = seen.page.unlocks.first {
                record.endedOn = unlock.text
                break
            }
            let names = listNames(seen)
            if names == lastNames { record.endedOn = "the list's end"; break }
            lastNames = names
            drag(down: true, on: seen)
            seen = look()
        }
        }
        let seenKeys = Set(record.upgrades.values.compactMap { $0.info?.key })
        record.notSeen = table.tab(upgradeTab).filter { !seenKeys.contains($0.key) }.map(\.name)
        tabs[tab] = record
        return seen
    }

    /// The next card to open: in order, but before the first tap has gone as it should, only one
    /// that cannot be bought (Max, or dearer than the coins). Nil when none is left (or none may be
    /// tapped yet: those are left for a later look).
    func nextCard(_ pending: inout [WorkshopCard], coins: Double?) -> WorkshopCard? {
        guard !pending.isEmpty else { return nil }
        if firstTapDone { return pending.removeFirst() }
        guard let index = pending.firstIndex(where: { $0.maxed || (coins != nil && ($0.priceCoins ?? 0) > coins!) }) else {
            // None here: the cards already in the record are passed over; the rest wait.
            cardsPassedOver = true
            pending.removeAll()
            return nil
        }
        return pending.remove(at: index)
    }

    /// A card's info opened, read, kept and closed; the page after, checked against the page before.
    func openInfo(_ card: WorkshopCard, _ info: UpgradeInfo, tab: WorkshopTab, from seen: WorkshopLook) -> (WorkshopUpgradeEntry, WorkshopLook) {
        var entry = WorkshopUpgradeEntry(info: info, card: card)
        let before = WorkshopSnapshot(page: seen.page, card: card.name)
        let first = !firstTapDone
        guard tap(.cardName(card.name), at: (card.nameAcross, card.nameDown), on: seen, region: WorkshopLayout.popUpRegion, label: "the info of \(card.name)") else {
            if first { abort("the first tap, on the name of \(card.name), was refused") }
            return (entry, look())
        }
        entry.tapped = true
        entry.firstTap = first
        var open = look()
        for _ in 0..<2 where open.screen != .popUp {
            pause(0.3)
            open = look()
        }
        guard let read = UpgradeInfoRead(open.words) else {
            if first { abort("a tap on the name of \(card.name) (a card that cannot be bought) opened no info: the game shows \(open.screen.name)") }
            if open.screen == .popUp { abort("a tap on the name of \(card.name) opened a pop-up that is not its info") }
            if open.screen != .workshop { abort("after a tap on the name of \(card.name) the game shows \(open.screen.name)") }
            notes.append("a tap on the name of \(card.name) opened no info")
            print(timePrefix(stamp()) + warning("a tap on the name of \(card.name) opened no info."))
            return (entry, open)
        }
        infoCount += 1
        entry.read = titleReadAgain(read, open, expected: info)
        entry.file = keep(open, as: "workshop-info-\(tab.rawValue)-\(String(format: "%02d", info.key.index))-\(slug(info.name)).png")
        entry.titleMatches = entry.read!.title.flatMap { upgradeNamed($0, in: table)?.key } == info.key
        let after = closePopUp(open, then: card.name, before: before)
        if first { firstTapDone = true }
        print("  ⓘ " + info.name.padding(toLength: 24, withPad: " ", startingAt: 0) + read.text.padding(toLength: 24, withPad: " ", startingAt: 0)
            + (card.value ?? "?").padding(toLength: 14, withPad: " ", startingAt: 0) + (card.maxed ? "Max" : card.price ?? "?")
            + (entry.titleMatches == false ? "  " + warning("its info says \(read.title ?? "no name")") : ""))
        return (entry, after)
    }

    /// An info whose name is not the card's has its name's band read again, the ways tried in turn:
    /// Critical Factor's came back "aacіor" once (2026-12-07 21:07). A reading that names the card's
    /// upgrade is taken; else the info is left as read, and the record says the names differ.
    func titleReadAgain(_ read: UpgradeInfoRead, _ open: WorkshopLook, expected info: UpgradeInfo) -> UpgradeInfoRead {
        guard read.title.flatMap({ upgradeNamed($0, in: table)?.key }) != info.key,
              let current = open.words.first(where: { firstMatch(#"^Current\s*Level$"#, in: latin($0.text.trimmingCharacters(in: .whitespaces))) != nil }) else {
            return read
        }
        // The name stands 0.21 to 0.26 above "Current Level", across the middle of the pop-up.
        let band = CGRect(x: 0.25, y: current.box.midY + 0.2, width: 0.5, height: 0.07)
        let shot = Shot(open.look.image)
        for way in closerWays + [Preparation(scale: 2, grey: true, invert: true)] {
            let words = recogniseParts(shot, as: way, regions: [band])
            if let name = words.first(where: { upgradeNamed($0.text, in: table)?.key == info.key }) {
                var mended = read
                mended.title = latin(name.text.trimmingCharacters(in: .whitespaces))
                return mended
            }
        }
        return read
    }

    /// The pop-up closed with a tap in the margin; then the page must read as before.
    func closePopUp(_ open: WorkshopLook, then card: String? = nil, weapon: String? = nil, before: WorkshopSnapshot) -> WorkshopLook {
        var open = open
        for _ in 0..<3 {
            guard tap(.closePopUp, at: WorkshopLayout.closeMargin, on: open, region: WorkshopLayout.popUpRegion, label: "the pop-up closed") else {
                abort("the tap to close the pop-up was refused")
            }
            var next = look()
            if next.screen == .workshop {
                var changes = snapshotChanges(before, WorkshopSnapshot(page: next.page, card: card, weapon: weapon))
                // A figure misread is read again (the game's glow changes a frame enough for "4.10M"
                // to come back "4.10N" now and then); one that is still different is not a misreading.
                for _ in 0..<4 where !changes.isEmpty {
                    pause(0.3)
                    next = look()
                    changes = snapshotChanges(before, WorkshopSnapshot(page: next.page, card: card, weapon: weapon))
                }
                if !changes.isEmpty { abort("after the info of \(card ?? weapon ?? "?") was opened and closed, \(changes.joined(separator: ", "))") }
                return next
            }
            guard next.screen == .popUp else { abort("after the pop-up was closed the game shows \(next.screen.name)") }
            open = next
        }
        abort("the pop-up would not close")
    }

    // MARK: Ultimate

    func surveyUltimateTab(from seen: WorkshopLook) -> WorkshopLook {
        var seen = showTab(.ultimate, from: seen)
        seen = toTop(seen)
        var record = tabs[.ultimate] ?? WorkshopTabRecord(tab: .ultimate)
        record.newWeaponStones = seen.page.ultimate?.newWeaponStones
        print(paint(WorkshopTab.ultimate.heading, .bold))
        var lastNames: [String]? = nil
        for step in 1...12 {
            record.pictures.append(keep(seen, as: "workshop-ultimate-\(String(format: "%02d", step)).png"))
            if record.newWeaponStones == nil { record.newWeaponStones = seen.page.ultimate?.newWeaponStones }
            tabs[.ultimate] = record
            for weapon in (seen.page.ultimate?.weapons ?? []).filter(\.whole) {
                if record.weapons[weapon.slot] != nil {
                    record.weapons[weapon.slot]!.take(weapon)
                    continue
                }
                guard let now = seen.page.ultimate?.weapons.first(where: { $0.slot == weapon.slot && $0.whole }) else { continue }
                let (entry, after) = openWeapon(now, from: seen)
                record.weapons[weapon.slot] = entry
                tabs[.ultimate] = record
                seen = after
            }
            tabs[.ultimate] = record
            let names = listNames(seen)
            if names == lastNames { record.endedOn = "the list's end"; break }
            lastNames = names
            drag(down: true, on: seen)
            seen = look()
        }
        tabs[.ultimate] = record
        return seen
    }

    func openWeapon(_ weapon: WeaponCard, from seen: WorkshopLook) -> (WorkshopWeaponEntry, WorkshopLook) {
        var entry = WorkshopWeaponEntry(card: weapon)
        let before = WorkshopSnapshot(page: seen.page, weapon: weapon.name)
        guard firstTapDone else { abort("no card's info was opened before the weapons': the first tap is kept for a card that cannot be bought") }
        guard tap(.weaponIcon(weapon.name), at: (weapon.iconAcross, weapon.iconDown), on: seen, region: WorkshopLayout.popUpRegion, label: "the info of \(weapon.name)") else {
            return (entry, look())
        }
        entry.tapped = true
        var open = look()
        for _ in 0..<2 where open.screen != .popUp {
            pause(0.3)
            open = look()
        }
        guard let read = UltimateInfoRead(open.words) else {
            if open.screen == .popUp { abort("a tap on the drawing of \(weapon.name) opened a pop-up that is not its info") }
            if open.screen != .workshop { abort("after a tap on the drawing of \(weapon.name) the game shows \(open.screen.name)") }
            notes.append("a tap on the drawing of \(weapon.name) opened no info")
            print(timePrefix(stamp()) + warning("a tap on the drawing of \(weapon.name) opened no info."))
            return (entry, open)
        }
        infoCount += 1
        entry.read = read
        entry.file = keep(open, as: "workshop-info-ultimate-\(String(format: "%02d", weapon.slot))-\(slug(ultimateWeaponNames[weapon.slot])).png")
        let after = closePopUp(open, weapon: weapon.name, before: before)
        print("  ⓘ " + ultimateWeaponNames[weapon.slot].padding(toLength: 20, withPad: " ", startingAt: 0)
            + weapon.stats.map { "\($0.label ?? "?") \($0.value ?? "?") [\($0.maxed ? "Max" : $0.costStones.map(String.init) ?? "?")]" }.joined(separator: " | "))
        return (entry, after)
    }
}

/// A name as a file's part: "Damage / Meter" → "damage-meter".
func slug(_ name: String) -> String {
    name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce(into: "") { text, c in if !(c == "-" && text.hasSuffix("-")) { text.append(c) } }
        .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
}
