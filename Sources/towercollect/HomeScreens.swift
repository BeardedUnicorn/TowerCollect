// The game's screens out of a battle, and the way from any of them to a tab of the bottom bar.
//
// Learned by a survey of every page on 2026-12-14 (Tests/Fixtures/screens: the words of each, as
// the recogniser reads them, and half-size pictures of some). The game was at its main menu with
// no battle in hand; every tab, every button of the Battle tab and every box they open was visited.
//
//   - The six tabs (Battle, Workshop, Cards, Modules, Labs, Shop) share a bar along the top: the
//     coins at the left (with no "$": a battle's cash has one), the gems and the stones on the same
//     line. Under it, at the top left, the tab's heading: BATTLE, WORKSHOP, CARDS, MODULES, LAB,
//     STORE. Under everything, the bottom bar of six icons with no words.
//   - The pages the Battle tab's buttons open (TOURNAMENT, EVENT - …, GUILD, DAILY MISSIONS,
//     THEMES, INBOX, BATTLE HISTORY, MILESTONES) have the same top bar and a heading, but no bottom
//     bar: a strip along the bottom says "Tap To Return To Game". A tap on it goes back one step (from
//     a news article to the news list, from the list to the Battle tab).
//   - Boxes open over a tab or a page (SETTINGS and the boxes it opens, PERKS, RANKING, CURRENCIES,
//     POWER STONES PACKS, the info boxes, …). Each has its title in the middle near its top and a
//     white X at its top right, on the title's line or a little above; boxes opened from a box stack,
//     and an X goes back to the box under it. UPDATE NOTES has an OK and no X.
//   - Some of these were taken for a battle before: the Workshop's "×82" badge and the event's
//     "×2" boost stand where the speed control does, and Battle History's rows say "Wave 605" as the
//     tile does. The home checks come first now (`classify`).
//   - Taps that do things are never made here. The survey learned one the hard way: on the Cards
//     screen a tap on a card in INVENTORY takes it out of the preset in use, or puts it in.

import CoreGraphics
import Foundation

/// The bottom bar's tabs, left to right.
enum HomeTab: String, CaseIterable, Sendable {
    case battle, workshop, cards, modules, labs, shop

    /// The middle of the tab's icon, across the window (2026-12-14: 642 points wide).
    var across: Double {
        switch self {
        case .battle: return 0.076
        case .workshop: return 0.245
        case .cards: return 0.415
        case .modules: return 0.586
        case .labs: return 0.755
        case .shop: return 0.925
        }
    }
    /// The heading at the top left when the tab is showing.
    var heading: String {
        switch self {
        case .battle: return #"^BATTLE$"#
        case .workshop: return #"^WORKSHOP$"#
        case .cards: return #"^CARDS$"#
        case .modules: return #"^MODULES$"#
        case .labs: return #"^LABS?$"#
        case .shop: return #"^STORE$"#
        }
    }
    var name: String { self == .shop ? "Shop" : rawValue.capitalized }
    /// The bottom bar's line, down the window.
    static let barDown = 0.957
}

/// A screen out of a battle that is not the main menu as the driver knows it.
enum HomeView: Equatable, Sendable {
    /// A tab of the bottom bar.
    case tab(HomeTab)
    /// A page with "Tap To Return To Game" along its bottom, by its heading ("TOURNAMENT").
    case page(String)
    /// A box over a tab or a page, by its title.
    case box(String)

    var name: String {
        switch self {
        case .tab(let tab): return "the \(tab.name) tab"
        case .page(let heading): return heading.isEmpty ? "a page with Tap To Return To Game" : "the \(heading) page"
        case .box(let title): return "the \(title) box"
        }
    }
}

/// A box the survey met, told by its title in the middle of the window (and, where the title alone
/// is said elsewhere too, another word of its own). Titles stand from 0.65 to 0.9 up the window, as
/// high as the box is tall; `above` is for a title that a page also has as a heading lower down
/// (the Shop's POWER STONES PACKS at 0.66, the Guild Store's CURRENCIES at 0.74).
struct HomeBox: Sendable {
    var name: String
    var title: String
    var also: String? = nil
    var above: CGFloat = 0.55
    /// A word that says the box is something else: a battle's pop-up with the same heading.
    var unless: String? = nil
}

let homeBoxes = [
    HomeBox(name: "Settings", title: #"^SETTINGS$"#),
    HomeBox(name: "Stats", title: #"^STATS$"#, also: #"^Currency\s*Spend\s*Log$"#),
    HomeBox(name: "Currency Spend Log", title: #"^CURRENCY\s*SPEND\s*LOG$"#),
    HomeBox(name: "Toggles", title: #"^TOGGLES$"#),
    HomeBox(name: "Notifications", title: #"^NOTIFICATIONS$"#),
    HomeBox(name: "Encyclopedia", title: #"^ENCYCLOPEDIA$"#),
    HomeBox(name: "Language", title: #"^LANGUAGE$"#),
    HomeBox(name: "Update Notes", title: #"^UPDATE\s*NOTES$"#),
    HomeBox(name: "Ranking", title: #"^RANKING$"#),
    // The battle has a Perks panel too, told by its "Selected Perks"; this one has tabs.
    HomeBox(name: "Perks", title: #"^PERKS$"#, also: #"^(Ban|First)\s*Perks$"#),
    HomeBox(name: "Battle Heat", title: #"^BATTLE\s*HEAT$"#),
    HomeBox(name: "Currencies", title: #"^CURRENCIES$"#, above: 0.78),
    HomeBox(name: "Power Stones Packs", title: #"^POWER\s*STONES\s*PACKS$"#, above: 0.8),
    HomeBox(name: "Dissonant Boosts", title: #"^Dissonant\s*Boosts$"#),
    HomeBox(name: "Card Chances", title: #"^Card\s*Chances$"#),
    HomeBox(name: "Tournaments Info", title: #"^TOURNAMENTS\s*INFO$"#),
    HomeBox(name: "Tournament History", title: #"^HISTORY$"#, also: #"^TOURNAMENT$"#),
    HomeBox(name: "Modules History", title: #"^HISTORY$"#, also: #"^You can view up to the last"#),
    HomeBox(name: "Modules Information", title: #"^INFORMATION$"#, also: #"^MODULES$"#),
    HomeBox(name: "Event Information", title: #"^EVENT\s*INFORMATION\b"#),
    HomeBox(name: "Guild Info", title: #"^GUILD\s*INFO$"#),
    HomeBox(name: "Labs", title: #"^LABS$"#),
    // The battle's ROUND STATS has the same first heading: its own title says it is that pop-up.
    HomeBox(name: "Battle Report", title: #"^Battle\s*Report$"#, unless: #"^ROUND\s*STATS$"#),
    HomeBox(name: "Battle History Info", title: #"^Battle\s*History\s*Info$"#),
]

private func trimmed(_ word: Word) -> String { word.text.trimmingCharacters(in: .whitespaces) }
private func matching(_ pattern: String, in words: [Word], _ test: (Word) -> Bool = { _ in true }) -> Word? {
    words.first { firstMatch(pattern, in: trimmed($0)) != nil && test($0) }
}

/// The top bar of a screen out of a battle: the coins at the top left, written with a suffix and no
/// "$" ("C 7.96B", "© 7,96฿"), and the gems or the stones on the same line further right. (A
/// battle's top left is its cash, "$30.30M"; its coins are a line lower.)
func homeTopBar(_ words: [Word]) -> Bool {
    let line = words.filter { $0.box.midY > 0.92 && $0.box.midY < 0.96 }
    guard let coins = line.first(where: { $0.box.midX < 0.2 }), !coins.text.contains("$"),
          firstMatch(#"\d[\d.,]*\s*\S$"#, in: trimmed(coins)) != nil else { return false }
    return line.contains { (0.35...0.75).contains($0.box.midX) && firstMatch(#"\d"#, in: $0.text) != nil }
}

/// The heading at the top left, under the top bar: "WORKSHOP", "EVENT - TOWER'S WORKSHOP".
func homeHeading(_ words: [Word]) -> Word? {
    words.filter { $0.box.minX < 0.3 && (0.885...0.915).contains($0.box.midY) && firstMatch(#"[A-Za-z]{3}"#, in: $0.text) != nil }
        .min { $0.box.minX < $1.box.minX }
}

/// The "Tap To Return To Game" strip along a page's bottom (read whole, or only its "To Game").
func returnStrip(_ words: [Word]) -> Word? {
    matching(#"(?i)^(Tap\s*To\s*Return\s*)?To\s*Game$"#, in: words) { $0.box.midY < 0.1 }
}

/// The box among the words, by its title in the middle of the upper window.
func homeBox(_ words: [Word]) -> HomeBox? {
    homeBoxes.first { box in
        matching(box.title, in: words, { abs($0.box.midX - 0.5) < 0.15 && $0.box.midY > box.above }) != nil
            && (box.also.map { matching($0, in: words) != nil } ?? true)
            && (box.unless.map { matching($0, in: words) == nil } ?? true)
    }
}

/// What a screen out of a battle is, when the words say so. Nil for a battle, the box a battle ends
/// on, and anything not known here. A box comes first: the tab or page under it still shows.
func homeView(_ words: [Word]) -> HomeView? {
    if let box = homeBox(words) { return .box(box.name) }
    if returnStrip(words) != nil { return .page(homeHeading(words).map(trimmed) ?? "") }
    guard homeTopBar(words), let heading = homeHeading(words) else { return nil }
    return HomeTab.allCases.first { firstMatch($0.heading, in: trimmed(heading)) != nil }.map(HomeView.tab)
}

// MARK: - A box's X, by its pixels

/// Where an open box's X is, as fractions of the picture (across, down), or nil. The X is white,
/// about 0.04 of the width across and 0.027 of the height down, about half of its square filled,
/// inside the box's top right (0.73 to 0.9 across, 0.05 to 0.35 down on every box of the survey).
/// Letters are narrower, and the icons down the Battle tab's right edge are further right. Found by
/// its look, not by its box's title, so a box never seen before is closed the same way.
func boxCloseMark(_ image: CGImage) -> CGPoint? {
    guard let pixels = Pixels(image) else { return nil }
    let (w, h) = (pixels.width, pixels.height)
    let x0 = Int(0.55 * Double(w)), x1 = Int(0.93 * Double(w)), y0 = Int(0.03 * Double(h)), y1 = Int(0.5 * Double(h))
    let (cols, rows) = (x1 - x0, y1 - y0)
    guard cols > 0, rows > 0 else { return nil }
    func white(_ x: Int, _ y: Int) -> Bool {
        let i = (y * w + x) * 4
        return min(pixels.data[i], pixels.data[i + 1], pixels.data[i + 2]) >= 225
    }
    var seen = [Bool](repeating: false, count: cols * rows)
    var found: [CGRect] = []
    var stack: [(Int, Int)] = []
    for y in y0..<y1 {
        for x in x0..<x1 where !seen[(y - y0) * cols + (x - x0)] && white(x, y) {
            seen[(y - y0) * cols + (x - x0)] = true
            stack.append((x, y))
            var (minX, maxX, minY, maxY, count) = (x, x, y, y, 0)
            while let (cx, cy) = stack.popLast() {
                count += 1
                (minX, maxX, minY, maxY) = (min(minX, cx), max(maxX, cx), min(minY, cy), max(maxY, cy))
                for (nx, ny) in [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
                where nx >= x0 && nx < x1 && ny >= y0 && ny < y1 && !seen[(ny - y0) * cols + (nx - x0)] && white(nx, ny) {
                    seen[(ny - y0) * cols + (nx - x0)] = true
                    stack.append((nx, ny))
                }
            }
            let wide = Double(maxX - minX + 1) / Double(w), tall = Double(maxY - minY + 1) / Double(h)
            let fill = Double(count) / Double((maxX - minX + 1) * (maxY - minY + 1))
            let midX = Double(minX + maxX) / 2 / Double(w)
            if (0.033...0.05).contains(wide), (0.02...0.036).contains(tall), (0.45...0.66).contains(fill), (0.7...0.9).contains(midX) {
                found.append(CGRect(x: Double(minX) / Double(w), y: Double(minY) / Double(h), width: wide, height: tall))
            }
        }
    }
    // The top one: a box opened from a box is the one in front, and its X is no lower.
    return found.min { $0.minY < $1.minY }.map { CGPoint(x: $0.midX, y: $0.midY) }
}

// MARK: - The way to a tab

/// The next move towards a tab, from what a look shows.
enum HomeStep: Equatable, Sendable {
    /// The tab asked for is showing, with nothing over it.
    case arrived
    /// A tap at a point of the window (fractions across and down from its top left), and why.
    case tap(across: Double, down: Double, why: String)
    /// Nothing is tapped: why.
    case refuse(String)
    /// A screen that may still be coming: look again.
    case wait
}

/// The step from a screen towards `wanted`. `closeMark` is an open box's X (`boxCloseMark`). Taps
/// only ways about: the X of a box, the OK of the update notes, HOME on the box a battle ends on,
/// a page's "Tap To Return To Game", and the bottom bar.
func homeStep(to wanted: HomeTab, screen: Screen, words: [Word], closeMark: CGPoint?) -> HomeStep {
    func at(_ word: Word, _ why: String) -> HomeStep { .tap(across: Double(word.box.midX), down: Double(1 - word.box.midY), why: why) }
    func bar(_ from: String) -> HomeStep { .tap(across: wanted.across, down: HomeTab.barDown, why: "the \(wanted.name) tab, from \(from)") }
    switch screen {
    case .battle:
        return .refuse("a battle is showing")
    case .battleEnded:
        guard endBox(words) == .game else { return .refuse("a tournament's end box is showing: it is the player's to close") }
        // GAME STATS with its HOME not read on this look: looked at again.
        guard let home = homeButton(in: words) else { return .wait }
        return at(home, "HOME, on the box the battle ended on")
    case .mainMenu, .home, .unknown, .unreadable:
        break
    }
    if let mark = closeMark { return .tap(across: Double(mark.x), down: Double(mark.y), why: "the X of \(screen.name)") }
    switch screen {
    case .mainMenu:
        return wanted == .battle ? .arrived : bar("the Battle tab")
    case .home(.tab(let tab)):
        return tab == wanted ? .arrived : bar("the \(tab.name) tab")
    case .home(.page(let heading)):
        guard let strip = returnStrip(words) else { return .wait }
        return at(strip, "Tap To Return To Game, on " + (heading.isEmpty ? "a page" : "the \(heading) page"))
    case .home(.box(let title)):
        if title == "Update Notes", let ok = matching(#"^OK$"#, in: words, { $0.box.midY < 0.2 && abs($0.box.midX - 0.5) < 0.15 }) {
            return at(ok, "OK, on the Update Notes box")
        }
        // No X in sight: over a page, its strip (under every box, and back one step at worst).
        if let strip = returnStrip(words) { return at(strip, "Tap To Return To Game, under the \(title) box (no X seen)") }
        return .wait
    default:
        return .wait
    }
}

/// From any screen out of a battle to a tab of the bottom bar: a look, a step, a tap, until the tab
/// shows. A known battle pop-up over the box a battle ended on (ROUND STATS) is closed first, as it
/// always was. Gives the look at the tab, or why it was not reached; a picture of what showed in
/// its place is kept when there is a folder for it.
func goToHomeTab(_ wanted: HomeTab, taps limit: Int = 10) -> (look: Look?, why: String?) {
    var taps = 0, waits = 0, popUps = 0, refused = 0
    var last: Look? = nil
    while !stopRequested {
        guard let seen = look() else { waits += 1; if waits > 6 { break }; pause(0.4); continue }
        last = seen
        let screen = seen.screen
        if case .battle(_, .some) = screen, popUps < 3, closePopUp(seen) { popUps += 1; continue }
        // A box's X is looked for only out of a battle: a battle's own boxes are closed above.
        let mark: CGPoint?
        if case .battle = screen { mark = nil } else { mark = boxCloseMark(seen.image) }
        // The Cards screen is known by its own words too, as it was before the tabs were.
        if wanted == .cards, mark == nil, cardsHeading(in: seen.words) != nil { return (seen, nil) }
        let step = homeStep(to: wanted, screen: screen, words: seen.words, closeMark: mark)
        // A refusal is believed on two looks running. On 2026-12-16 13:25 one look, just as ROUND STATS was
        // closed over GAME STATS, was enough: the game was left on that box, and why was not said.
        if case .refuse = step { refused += 1 } else { refused = 0 }
        switch step {
        case .arrived:
            return (seen, nil)
        case .refuse(let why):
            guard refused >= 2 else { pause(0.6); continue }
            return (nil, kept(seen, why))
        case .wait:
            waits += 1
            guard waits <= 4 else { return (nil, kept(last, "\(screen.name) is showing, and there is no known way from it to the \(wanted.name) tab")) }
            pause(0.6)
        case .tap(let across, let down, let why):
            guard taps < limit else { return (nil, kept(last, "the \(wanted.name) tab was not reached in \(limit) taps: \(screen.name) is showing")) }
            taps += 1
            waits = 0
            if environment["TOWER_DRIVE_DEBUG"] != nil { FileHandle.standardError.write("home: \(why)\n".data(using: .utf8)!) }
            tap(pointIn(seen.window, fx: across, fy: down), wait: 0.9, purpose: .menu)
        }
    }
    return (nil, stopRequested ? "stopped" : kept(last, "the game's window could not be read"))
}

/// The reason, after keeping the picture of what showed, when there is a folder to keep it in.
private func kept(_ seen: Look?, _ why: String) -> String {
    if let seen = seen, !outDir.isEmpty, FileManager.default.fileExists(atPath: outDir) {
        _ = keepPicture(seen.image, to: "\(outDir)/home-not-reached-\(captureStamp().name).png")
    }
    return why
}
