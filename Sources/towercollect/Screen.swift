// What the game is showing, as one answer, and the record of when that changed.

import CoreGraphics
import Foundation

// MARK: - Screens
//
// The driver once knew three things: the modal on WAVE INFO, the modal on STATS, and "neither".
// Everything else (the main menu, a pop-up, a screen never seen before) was "neither", and a
// battle's end was only inferred from a minute of it. Here a look is given one name. A screen
// with no name is kept as a picture, once, so it can be given one.

/// A pop-up of the game's that covers the battle screen and is closed by its X. The X is placed
/// from the pop-up's title: `closeAcross` of the window's width from the window's left edge, and
/// `closeUp` of its height above the title's middle. `titleAbove`, when given, is how high in the
/// window (Vision's terms: the top is 1) the title stands at the least: a word that reads the
/// same lower down is not the title. A new pop-up is a new row here.
struct PopUp: Sendable, Equatable {
    var name: String
    var title: String
    var closeAcross: CGFloat
    var closeUp: CGFloat
    var titleAbove: CGFloat? = nil

    /// The pop-up's title among a look's words.
    func title(in words: [Word]) -> Word? {
        words.first { firstMatch(title, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil && $0.box.midY >= (titleAbove ?? 0) }
    }
}

/// The name of the pop-up a tournament's heat bar opens.
let tournamentHeatPopUp = "Tournament Heat"

let knownPopUps = [
    // Opened by a click on the coins figure beside the Tier / Wave tile.
    PopUp(name: "All Coins Bonuses", title: #"^All\s*Coins\s*Bonuses$"#, closeAcross: 0.779, closeUp: 0.101),
    // Opened by the MORE STATS button of the GAME STATS box (title 0.166 down, the X 0.774
    // across on its line: the user's picture of 2026-12-03).
    PopUp(name: "Round Stats", title: #"^ROUND\s*STATS$"#, closeAcross: 0.774, closeUp: 0),
    // Opened by a tap on the perk bar at the top of the battle screen. It is told by its
    // "Selected Perks" heading, not its "Perks" title: the GAME STATS box has a PERKS button.
    // (Heading 0.223 down, the X 0.794 across and 0.113 down: probe of 2026-12-03.)
    PopUp(name: "Perks", title: #"^Selected\s*Perks$"#, closeAcross: 0.794, closeUp: 0.110),
    // Opened by a tap on the same bar in a tournament, where the bar is the heat's: "TOURNAMENT
    // HEAT" on its Heat tab and "OVERHEAT" on its Overheat tab, 0.131 down, with its X 0.827
    // across on the title's line (the runs of 2026-12-04 21:42 and 22:27). The tab under the
    // title is "Overheat" too, 0.269 down: the title is only a word above 0.8.
    PopUp(name: tournamentHeatPopUp, title: #"^(TOURNAMENT\s*HEAT|OVERHEAT)$"#, closeAcross: 0.827, closeUp: 0, titleAbove: 0.8),
    // Opened by a tap on an upgrade card's name (UpgradeInfoPopUp.swift). Its title is the
    // upgrade's name, so it is told by its "Current Level" line (0.437 across, 0.475 down). It has
    // no X: a tap outside it closes it, 0.296 across and 0.175 down, above its top left on the
    // battlefield (2026-12-05).
    PopUp(name: upgradeInfoPopUp, title: #"^Current\s*Level$"#, closeAcross: 0.296, closeUp: 0.30),
]

enum Modal: String, Sendable { case none, waveInfo, stats }

enum Screen: Equatable, Sendable {
    /// A battle: its screen, with the Tier / Wave modal open or not, and a known pop-up over it or not.
    case battle(modal: Modal, popUp: String?)
    /// The battle is over: the GAME STATS box, with RETRY and HOME, or a tournament's TOURNAMENT
    /// STATS box, with OK.
    case battleEnded
    /// The game's first screen, with the BATTLE button. A battle that was running has ended.
    case mainMenu
    /// Another screen out of a battle (HomeScreens.swift): a tab of the bottom bar, a page opened
    /// from the Battle tab, or a box over either. A run treats it as it treats a screen it does not
    /// know: the battle's menu opens some of these (the Cards screen) with a battle in hand.
    case home(HomeView)
    /// Words were read and none of them is known. The text is the screen's signature: its longest
    /// words, so the same screen gives the same one.
    case unknown(String)
    /// The recogniser failed, so nothing can be said.
    case unreadable

    var name: String {
        switch self {
        case .battle(let modal, let popUp):
            return popUp.map { "battle, \($0) pop-up" } ?? ["none": "battle", "waveInfo": "battle, WAVE INFO", "stats": "battle, STATS"][modal.rawValue]!
        case .battleEnded: return "battle ended (GAME STATS / TOURNAMENT STATS)"
        case .mainMenu: return "main menu"
        case .home(let view): return view.name
        case .unknown(let signature): return "unknown (\(signature))"
        case .unreadable: return "unreadable"
        }
    }
}

private func found(_ pattern: String, in words: [Word]) -> Word? {
    words.first { firstMatch(pattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
}

/// The speed a word of the speed control says: "x5.0", "×0.0". The recogniser now and then gives
/// a letter O for a zero (either case), a capital X, or a comma for the point ("X0,o"): on a
/// paused game the picture does not change, so a reading like that comes back on every look, and
/// a speed that cannot be read is a pause that cannot be told (2026-12-03: the game stood at
/// x0.0 for the tool, which went on as if it ran).
func speedValue(of text: String) -> Double? {
    var text = text.trimmingCharacters(in: .whitespaces)
    guard let first = text.first, "xX×".contains(first) else { return nil }
    text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0").replacingOccurrences(of: ",", with: ".")
    guard firstMatch(#"^\d+(?:\.\d+)?$"#, in: text) != nil else { return nil }
    return Double(text)
}

/// The game's speed among a look's words: "x5.0", inside the strip the speed control sits in.
func speedWord(in words: [Word]) -> (value: Double, word: Word)? {
    for candidate in words where speedStrip.contains(CGPoint(x: candidate.box.midX, y: candidate.box.midY)) {
        if let value = speedValue(of: candidate.text) { return (value, candidate) }
    }
    return nil
}

/// The part of the window the speed control and the Tier / Wave tile drop to when the upgrade
/// panel is folded away (no tab open: the open tab's icon tapped again), in the recogniser's
/// fractions: 0.76 to 0.96 down, the right half. The tab icons under it stay where they are.
/// (2026-12-07 16:51: folded, the speed stood at 0.846 down and the tile at 0.91, where they stand
/// at 0.505 and 0.567 with a tab open. Every capture from then waited for a battle that was on,
/// at wave 468: `speedStrip` is where the speed stands with a tab open.)
let foldedBand = CGRect(x: 0.5, y: 0.04, width: 0.5, height: 0.2)

/// Whether the words show the battle screen with its upgrade panel folded away: the speed
/// control low at the right, with the tile's "Wave N" under it. Both are asked for: with a tab
/// open the same part of the window holds cards, whose values are written as the speed is
/// ("x37.60"), but never a "Wave N". Not with a tab's heading in sight, nor on the box a battle
/// ends on (its "Wave 80" is written as the tile's is).
func panelFolded(_ words: [Word]) -> Bool {
    func down(_ word: Word) -> Double { 1 - Double(word.box.midY) }
    guard !isGameStats(words), found(#"^(ATTACK|DEFENSE|UTILITY)\s*UPGRADES$"#, in: words.map { Word(text: latin($0.text), box: $0.box) }) == nil else { return false }
    let speeds = words.filter { $0.box.midX > 0.5 && (0.78...0.88).contains(down($0)) && speedValue(of: $0.text) != nil }
    let tiles = words.filter { (0.86...0.95).contains(down($0)) && firstMatch(#"^Wave\s*\d+$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
    return speeds.contains { speed in tiles.contains { down($0) > down(speed) } }
}

/// The box a battle ends on. A battle's is GAME STATS, with RETRY and HOME. A tournament's is
/// TOURNAMENT STATS, with "Gold League", "Wave 771", "Killed By Tank", "currently at rank: 6",
/// More Stats, the coins earned, and OK; it has no RETRY (the run of 2026-12-05 02:07). Not
/// known as one, its "Wave 771" was taken for the tile and tapped for eight minutes.
enum EndBox: String, Sendable {
    case game = "GAME STATS"
    case tournament = "TOURNAMENT STATS"
}

/// Which box a battle ends on the words are of, if any.
func endBox(_ words: [Word]) -> EndBox? {
    if found(#"^GAME\s*STATS$"#, in: words) != nil, found(#"^RETRY$"#, in: words) != nil || found(#"^HOME$"#, in: words) != nil { return .game }
    if found(#"^TOURNAMENT\s*STATS$"#, in: words) != nil, found(#"^OK$"#, in: words) != nil || found(#"^MORE\s*STATS$"#, in: words) != nil { return .tournament }
    return nil
}

/// Whether the words are of a box a battle ends on: GAME STATS, or a tournament's TOURNAMENT STATS.
func isGameStats(_ words: [Word]) -> Bool { endBox(words) != nil }

/// The main menu's BATTLE button. The menu's heading says "BATTLE" too, at the top left: the
/// button is the one in the lower half (0.5 across and 0.815 down, screenshot of 2026-11-28).
func battleButton(in words: [Word]) -> Word? {
    words.filter { $0.box.midY < 0.5 && firstMatch(#"^BATTLE$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }.min { $0.box.midY < $1.box.midY }
}

/// The tier the main menu has picked: "Tier 11", in the middle of its Difficulty panel, between
/// the two arrows that change it. The arrows are not read as words: they stand `tierArrow` of
/// the window's width to either side of the word (0.39 and 0.613 across, screenshot of 2026-11-28).
func menuTier(in words: [Word]) -> (tier: Int, word: Word)? {
    for word in words where (0.4...0.6).contains(word.box.midX) {
        if let m = firstMatch(#"^Tier\s*(\d+)$"#, in: word.text.trimmingCharacters(in: .whitespaces)), let tier = Int(m[1]) { return (tier, word) }
    }
    return nil
}
let tierArrow: CGFloat = 0.112

/// Which arrow takes the menu from one tier towards another: right is up.
func tierStep(from tier: Int, to wanted: Int) -> CGFloat? {
    tier == wanted ? nil : (tier < wanted ? tierArrow : -tierArrow)
}

/// The GAME STATS box's RETRY button, which starts the same battle again.
func retryButton(in words: [Word]) -> Word? {
    isGameStats(words) ? found(#"^RETRY$"#, in: words) : nil
}

/// The OK of a TOURNAMENT STATS box, when the words are of one: the box's only way on.
func tournamentBoxOK(in words: [Word]) -> Word? {
    endBox(words) == .tournament ? found(#"^OK$"#, in: words) : nil
}

/// What the box a battle ends on says of it: its wave, its tier, and what ended it; and on a
/// tournament's, its league ("Gold"), the rank it holds, and the coins it earned, as written
/// ("2.98M", and "1.49M" more by an ad).
func gameStats(_ words: [Word]) -> [String: Any] {
    var said: [String: Any] = [:]
    if let m = found(#"^Wave\s*\d+$"#, in: words).flatMap({ firstMatch(#"(\d+)"#, in: $0.text) }), let wave = Int(m[1]) { said["wave"] = wave }
    if let m = found(#"^Tier\s*\d+\s*\+?$"#, in: words).flatMap({ firstMatch(#"(\d+)"#, in: $0.text) }), let tier = Int(m[1]) { said["tier"] = tier }
    // A tournament's league is written as a tier with a plus ("Tier 5+").
    if let league = words.lazy.compactMap({ tournamentTier($0.text) }).first { said["tournament"] = league }
    if let killed = found(#"^Killed\s*By\b"#, in: words) { said["killedBy"] = killed.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^Killed\s*By\s*"#, with: "", options: [.regularExpression, .caseInsensitive]) }
    if let m = words.lazy.compactMap({ firstMatch(#"^(\w+)\s*League$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }).first { said["league"] = m[1] }
    if let m = words.lazy.compactMap({ firstMatch(#"\brank\s*:?\s*(\d+)\s*$"#, in: $0.text) }).first, let rank = Int(m[1]) { said["rank"] = rank }
    // "currently at rank: ...": the game has not fetched the rank yet. After a tournament's first
    // battle it can stay so for longer than the driver waits (2026-12-11 21:28, a second entry).
    else if words.contains(where: { firstMatch(#"\brank\s*:?\s*(\.{2,}|…)\s*$"#, in: $0.text) != nil }) { said["rankShown"] = false }
    if let coins = figureUnder(#"^coins\s*earned$"#, in: words) { said["coinsEarned"] = coins }
    if let coins = figureUnder(#"^ad\s*coins\s*earned$"#, in: words) { said["adCoinsEarned"] = coins }
    return said
}

/// The figure written under a label of the end box: "2.98M" under "coins earned", where the coin
/// after it is read as "©" or "€". The nearest word below the label (within a twelfth of the
/// window down and a tenth across) that starts with a figure.
private func figureUnder(_ label: String, in words: [Word]) -> String? {
    guard let label = found(label, in: words) else { return nil }
    let below = words.filter { $0.box.midY < label.box.midY && label.box.midY - $0.box.midY < 0.08 && abs($0.box.midX - label.box.midX) < 0.1 }
    for word in below.sorted(by: { $0.box.midY > $1.box.midY }) {
        if let m = firstMatch(#"^\$?\s*(\d[\d.,]*\s*[A-Za-z]?)"#, in: word.text.trimmingCharacters(in: .whitespaces)) {
            return m[1].replacingOccurrences(of: " ", with: "")
        }
    }
    return nil
}

/// The Tier / Wave tile of the battle screen: "Wave 1541" with "Tier 7" on the line above it
/// (0.02 of the window up, a little to the left; a mark the tile draws beside the tier is read
/// with it, "Tier 7 *"). A "Wave N" with no tier over it is some other screen's.
func tileWave(in words: [Word]) -> Word? {
    words.first { wave in
        firstMatch(#"^Wave\s*\d+$"#, in: wave.text.trimmingCharacters(in: .whitespaces)) != nil && words.contains { tier in
            firstMatch(#"^Tier\s*\d+"#, in: tier.text.trimmingCharacters(in: .whitespaces)) != nil
                && tier.box.midY > wave.box.midY && tier.box.midY - wave.box.midY < 0.06 && abs(tier.box.midX - wave.box.midX) < 0.12
        }
    }
}

/// What shows that a screen with no modal over it is the battle screen, each on its own: the
/// Tier / Wave tile, the game's speed where its control stands (with a tab open, or with the
/// upgrade panel folded away), and a bar written "a / b" (the tower's health "29.09B / 29.09B",
/// the perk bar "1541 / 1556"). `classify` wants two of them.
enum BattleWitness: Equatable { case tile, speed, bar }

func battleWitnesses(_ words: [Word]) -> [BattleWitness] {
    var seen: [BattleWitness] = []
    if tileWave(in: words) != nil { seen.append(.tile) }
    if speedWord(in: words) != nil || panelFolded(words) { seen.append(.speed) }
    if words.contains(where: { firstMatch(#"^\d[\d.,]*\s*[A-Za-z]?\s*/\s*\d[\d.,]*\s*[A-Za-z]?$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) { seen.append(.bar) }
    return seen
}

/// The main menu, as it was screenshotted on 2026-11-28: "BATTLE" (the heading and the button),
/// with "Total Coin Bonus" and "Highest Wave: 721" in the panel between them.
func isMainMenu(_ words: [Word]) -> Bool {
    found(#"^BATTLE$"#, in: words) != nil && (found(#"^Highest\s*Wave\b"#, in: words) != nil || found(#"^Total\s*Coin\s*Bonus$"#, in: words) != nil)
}

/// What a screen's words say it is. `recogniserFailed` is for a look with no words at all.
func classify(_ words: [Word], recogniserFailed: Bool = false) -> Screen {
    if words.isEmpty, recogniserFailed { return .unreadable }
    let title = found(titlePattern, in: words)
    // A screen out of a battle, first: some of them were taken for a battle by the checks below (the
    // Workshop's "×82" badge where the speed is, Battle History's "Wave 605", the Perks box's tabs).
    // The main menu stays the main menu, as the driver knows it (its BATTLE and Highest Wave).
    if title == nil, !isGameStats(words), let home = homeView(words), home != .tab(.battle) || !isMainMenu(words) { return .home(home) }
    let modal: Modal = title == nil ? .none : (found(#"^Chance\b"#, in: words) != nil ? .waveInfo : .stats)
    if let popUp = knownPopUps.first(where: { $0.title(in: words) != nil }) { return .battle(modal: modal, popUp: popUp.name) }
    if title != nil { return .battle(modal: modal, popUp: nil) }
    // The box a battle ends on, as it was screenshotted on 2026-12-01: "GAME STATS" over
    // "Wave 80", "Tier 13", "Killed By Boss", and the RETRY and HOME buttons. It has to be told
    // before the battle screen is: its "Wave 80" is written just as the tile's is, and it was
    // taken for the tile, clicked, and the run never ended. A tournament's TOURNAMENT STATS box
    // (2026-12-05) went the same way until it was known.
    if isGameStats(words) { return .battleEnded }
    // The main menu, as it was screenshotted on 2026-11-28: "BATTLE" (the heading and the
    // button), with "Total Coin Bonus" and "Highest Wave: 721" in the panel between them.
    if isMainMenu(words) { return .mainMenu }
    // The battle screen with nothing over it, by two things that show it and not by one. Until
    // 2026-12-14 a "Wave N" anywhere, or a figure written like a speed where the speed stands, was
    // enough, and a screen not known here that had either was taken for the battle and its word
    // tapped as the tile (Battle History's "Wave 605", the end boxes' "Wave 80" before they were
    // known, the Workshop's "×82"). A screen with one of them is not known, and nothing on it is tapped.
    if battleWitnesses(words).count >= 2 { return .battle(modal: .none, popUp: nil) }
    let long = Set(words.map { $0.text.trimmingCharacters(in: .whitespaces).uppercased() }.filter { firstMatch(#"^[A-Z][A-Z ]{3,}$"#, in: $0) != nil })
    return .unknown(long.sorted { ($0.count, $1) > ($1.count, $0) }.prefix(6).joined(separator: "|"))
}

/// The ad-gem button's word: "CLAIM", with the count before it when the two are read as one.
let claimPattern = #"^(?:\D{0,2}\s*\d+\s+)?CLAIM$"#

extension Look {
    var screen: Screen { classify(words, recogniserFailed: recogniser.failure != nil) }
    /// A known pop-up that is open, with its title.
    var popUp: (popUp: PopUp, title: Word)? {
        for popUp in knownPopUps { if let title = popUp.title(in: words) { return (popUp, title) } }
        return nil
    }
    /// Where the open pop-up's X is.
    var popUpClose: CGPoint? {
        guard let open = popUp else { return nil }
        if open.popUp.name == "Perks" {
            // The Perks panel's X is on the line of its own title, at the panel's top. It is not
            // placed from the "Selected Perks" heading: with a perk to choose ("Choose a New
            // Perk", Auto Pick Perks off) the choices stand above that heading and push it down
            // the panel, and a point placed from it is on a perk. On 2026-12-04 the tool took two
            // perks that way. With no title to place it from, there is no X to click.
            guard let title = perksPanelTitle else { return nil }
            return point(title, right: open.popUp.closeAcross - title.box.midX, up: 0)
        }
        return point(open.title, right: open.popUp.closeAcross - open.title.box.midX, up: open.popUp.closeUp)
    }
    /// The "Perks" title of the Perks panel: those letters as the panel writes them (the GAME
    /// STATS box's button is "PERKS"), in the middle, in the top fifth of the window and above
    /// the panel's Auto Pick Perks box.
    var perksPanelTitle: Word? {
        guard let box = words.first(where: { firstMatch(#"^Auto\s*Pick\s*Perks$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) else { return nil }
        return words.first { $0.text.trimmingCharacters(in: .whitespaces) == "Perks" && abs($0.box.midX - 0.5) < 0.1 && $0.box.midY > 0.8 && $0.box.midY > box.box.midY }
    }
    /// Whether the Perks panel is offering perks to choose from.
    var perkChoiceOpen: Bool { word(#"^Choose\s*a\s*New\s*Perk$"#) != nil }

    /// The ad-gem button: "CLAIM" under a gem and a count, at the window's left edge. On the main
    /// menu it is the tile at the top left (0.086 across, 0.187 down, screenshot of 2026-11-28);
    /// in a battle it is on the same side. Other "CLAIM"s (missions, a reward box) are elsewhere.
    var claim: (word: Word, gems: Int?)? {
        guard let word = words.first(where: {
            $0.box.midX < 0.3 && firstMatch(claimPattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil
        }) else { return nil }
        if let m = firstMatch(#"(\d+)\s+CLAIM$"#, in: word.text) { return (word, Int(m[1])) }
        // The count is on the line above the word.
        let above = words.first {
            $0.box.midY > word.box.midY && $0.box.midY - word.box.midY < 0.06 && abs($0.box.midX - word.box.midX) < 0.08
                && firstMatch(#"^\D{0,2}\s*\d+$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil
        }
        return (word, above.flatMap { firstMatch(#"(\d+)$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) }.flatMap { Int($0[1]) })
    }

    /// The gems the player has, as the screen's counter shows them, when it can be told. In a
    /// battle the top left lists cash, coins and gems: gems is the first figure there with no "$"
    /// and no suffix. On the main menu it is the whole number in the bar along the top. It is
    /// only used to check a claim, and a claim it cannot check is recorded as unconfirmed.
    var gemsShown: Int? {
        func whole(_ word: Word) -> Int? {
            firstMatch(#"^[^\d$]?\s*(\d{1,9})$"#, in: word.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")).flatMap { Int($0[1]) }
        }
        // (A word's box measures up from the bottom: the top of the window is at 1.)
        switch screen {
        case .mainMenu:
            return words.filter { $0.box.midY > 0.9 && (0.3...0.6).contains($0.box.midX) }.compactMap(whole).first
        case .battle(modal: .none, popUp: nil):
            return words.filter { $0.box.midY > 0.8 && $0.box.midX < 0.3 }.sorted { $0.box.midY > $1.box.midY }.compactMap(whole).first
        default:
            return nil
        }
    }
}

// MARK: - Events
//
// What happened in a run that is not a wave's reading: the screen changed, a gem was claimed,
// STATS was filmed. One JSON object a line, in events.jsonl beside the readings.

var eventsPath: String { "\(outDir)/events.jsonl" }

/// An event as its line. `at` is when, `kind` what; `title` is the wave the driver was on.
func eventLine(_ kind: String, _ fields: [String: Any], at: String, title: String?) -> String {
    var object = fields
    object["at"] = at
    object["kind"] = kind
    if let title = title { object["title"] = title }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

/// Writes an event. Only the thread that works the game calls this. `at` and `title` are for an
/// event recorded a little after what it tells of (a sweep whose frames were read meanwhile):
/// when and at which wave that was.
func recordEvent(_ kind: String, _ fields: [String: Any] = [:], at: String? = nil, title: String? = nil) {
    guard !outDir.isEmpty else { return }
    // Which battle of the run it happened in, where the event does not say.
    var fields = fields
    if fields["battle"] == nil { fields["battle"] = driver.battles }
    let title = title ?? titleNow()
    append(eventLine(kind, fields, at: at ?? captureStamp().name, title: title), to: eventsPath)
    // A battle's account is whole once the game has given it (ROUND STATS, a rank found later) or the
    // next battle has begun: the run's summary.json is written again then (Summary.swift).
    if ["roundStats", "tournamentRank", "battleStarted"].contains(kind) { summaryClock.tick(outDir, now: true) }
    // The dashboard shows the ones that are news. (A start after a crash is printed as a
    // warning, which is an event there already.)
    guard outputView == .dashboard else { return }
    // The phone is told the ones that are news to it (RemoteProtocol.swift).
    remoteFacts.withLock { tellTournament(kind, fields, into: &$0) }
    if let told = remoteEvent(kind, fields, title: title) { onMain { remoteLink?.tell(told) } }
    var all = fields
    if let title = title { all["title"] = title }
    // Every event is counted (the upgrades bought, the pauses, the battles); the news is also said.
    let facts = EventFacts(kind: kind, fields: all, at: Date())
    onMain { dashboardModel.take(facts) }
    guard kind != "relaunched" else { return }
    if let shown = gameEvent(kind, all) { onMain { dashboardModel.record(shown) } }
}

/// The title the game is at now, as the driver keeps titles ("Tier7-Wave1030"): the modal's last,
/// or in a lean battle the tile's wave since the last film (Collection.swift).
func titleNow() -> String? {
    // (None while the title kept is the battle before's: `Driver.titleIsLastBattles`.)
    guard !driver.titleIsLastBattles else { return nil }
    guard let key = lastPanelKey, let now = driver.spineWave, now > (driver.wave ?? now) else { return lastPanelKey }
    return key.replacingOccurrences(of: #"Wave\d+$"#, with: "Wave\(now)", options: .regularExpression)
}

/// What an event says of a tournament battle, for a phone: that it is one, the heat's next step and
/// its conditions, the rank. A new battle forgets the last one's.
func tellTournament(_ kind: String, _ fields: [String: Any], into facts: inout RemoteFacts) {
    switch kind {
    case "battleStarted":
        facts.tournament = false
        (facts.heatNextWave, facts.heatConditions, facts.heatChange, facts.rank) = (nil, nil, nil, nil)
    case "tournament":
        facts.tournament = true
    case "heatBar":
        if let next = fields["next"] as? Int { facts.heatNextWave = next }
    case "tournamentHeat":
        if let heat = fields["heat"] as? [[String: Any]] { facts.heatConditions = heat.count }
        let changed = (fields["changed"] as? [[String: Any]] ?? []).compactMap { change -> String? in
            guard let name = change["name"] as? String else { return nil }
            let level = change["level"] as? Int
            return name + (level.map { " \($0)" } ?? "") + ((change["was"] as? Int).map { " (was \($0))" } ?? "")
        }
        if !changed.isEmpty { facts.heatChange = changed.joined(separator: ", ") }
    case "battleEnded":
        if let league = fields["league"] as? String, !league.isEmpty {
            facts.tournament = true
            facts.league = league
        }
        if let rank = fields["rank"] as? Int { facts.rank = rank }
    case "tournamentRank":
        if let rank = fields["rank"] as? Int { facts.rank = rank }
    default:
        break
    }
}

/// A look showed `screen`. When that is not what the last one showed, the change is recorded; a
/// screen with no name is also kept as a picture, once for each signature and twenty a run at most.
func sawScreen(_ screen: Screen, image: CGImage? = nil) {
    guard screen != driver.screenSeen else { return }
    let before = driver.screenSeen
    driver.screenSeen = screen
    if screen != .mainMenu {
        driver.menuLooks = 0
        driver.battleLeftSince = nil
    }
    // The battle is over: the next one's max health is its own, and no change from this one's; and what the bar
    // shows before the next one's first wave is no wave's.
    if screen == .battleEnded || screen == .mainMenu { healthTrack = HealthTrack(endedOn: currentTrip) }
    var fields: [String: Any] = ["to": screen.name]
    if let before = before { fields["from"] = before.name }
    if case .unknown(let signature) = screen, let image = image, !driver.unknownSaved.contains(signature), driver.unknownSaved.count < 20 {
        driver.unknownSaved.insert(signature)
        let file = "unknown-\(captureStamp().name).png"
        if keepPicture(image, to: "\(outDir)/\(file)") { fields["file"] = file }
        print(timePrefix(stamp()) + warning("A screen the capture does not know is showing. It taps nothing there and waits. (A picture was kept.)"))
    }
    recordEvent("screen", fields)
}
