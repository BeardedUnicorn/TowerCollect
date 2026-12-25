// The cards a Dissonant run is played with, put into the game's own card preset before it starts.
//
// A Dissonant run goes without a tab of upgrades, and which cards are worth a slot goes by which tab:
// with Attack disabled the Damage card does nothing. The player has one card preset for all four
// kinds (DISSONANT), so the tool makes it up for the kind about to start, at the main menu, from the
// list the run's upgrade preset has ("cards" in upgrade-presets.json). The battle after it that is
// not Dissonant goes back to the preset that was in use before.
//
// What the Cards screen shows (Tests/Fixtures/screens/cards.png, 2026-12-14): the presets' buttons,
// the one in use with a green edge; ACTIVE with the slots taken ("17/17") and a row of the cards in
// use; INVENTORY, five cards to a row in the order of the game's catalog, each with its name at its
// top and, when it is in use, a green tick over its bottom right corner. A tap on a card there puts
// it in the preset in use or takes it out, at once and with nothing asked (learned the same day).
// Only the list scrolls: the presets, the slots and the heading stay where they are (looked through
// to its end on 2026-12-15: cards-top, cards-middle, cards-end). It holds the cards the player has
// and no other, so a row gone by unread would pass for cards not owned; and it coasts on after a
// drag, for a second or more. So each stop of the list must share a card with the one before.
//
// So what a tap does depends on which preset is in use, and the presets are the player's work. Every
// tap here is made from a look just taken that shows the right preset's button green, and is
// followed by a look that must show the card's tick changed. A card whose tick did not change is not
// tapped again: a second tap would undo a first that was only slow. Taps stay under the INVENTORY
// heading: BUY NEW CARD, over it, spends gems, and so does Unlock New Slot at the end of ACTIVE.
//
// Since 2026-12-24 a usual preset may name its cards too, and `--cards-set` puts them in when asked
// (`setCards(of:)`): the same taps under the same rule, and the preset that was in use taken again.
//
// First done on the game on 2026-12-15 (`--dissonant-cards attack`): seven cards out and seven in, in
// 78 seconds; the game's next export had the set as asked and the other four presets as they were.

import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - The Cards screen

/// A card in the INVENTORY list whose name is in sight.
struct InventoryCard: Equatable, Sendable {
    /// Its name in the catalog, and its place there (which is its place in the list).
    var name: String
    var place: Int
    /// The middle of its name, in fractions of the window from its top left.
    var across: Double
    var down: Double
    /// Whether it has a tick; nil where the tick's place is under the bottom bar.
    var inUse: Bool?
}

struct CardsScreen: Equatable, Sendable {
    /// The preset whose button has the green edge.
    var preset: String?
    /// The slots taken and the slots there are ("17/17").
    var slots: (taken: Int, of: Int)?
    /// The cards in sight, in the list's order.
    var cards: [InventoryCard]

    static func == (a: CardsScreen, b: CardsScreen) -> Bool {
        a.preset == b.preset && a.slots?.taken == b.slots?.taken && a.slots?.of == b.slots?.of && a.cards == b.cards
    }
}

/// Where things are in the INVENTORY list, in fractions of the window (cards.png, 642 x 951).
enum CardPlace {
    static let columns = [0.116, 0.308, 0.499, 0.690, 0.882]
    /// From a card's name to the middle of its picture, where it is tapped, and to its tick.
    static let pictureBelow = 0.055
    static let tick = (across: 0.078, below: 0.138)
    /// The bottom bar's top: nothing under it is the list's.
    static let barTop = 0.915
    /// The highest a name is whole: above it the list's top edge cuts it (cards-end's sixth row).
    static let nameTop = 0.560
    /// Between two columns: a drag there takes hold of the list and of no card.
    static let gutter = 0.404
    /// A row of the list, and how far it is dragged at a time. A name and its tick are in sight
    /// together for a little over a row, so less than one a time leaves room for the coasting.
    static let row = 0.177
    static let drag = 0.11
}

/// How much of a tick's place is green: about a quarter where there is a tick, and none where
/// there is not (measured on the ten cards of cards.png: 0.26 to 0.27, and 0.00).
func tickShare(_ pixels: Pixels, across: Double, down: Double) -> Double {
    let (w, h) = (Double(pixels.width), Double(pixels.height))
    let x0 = max(0, Int((across - 0.03) * w)), x1 = min(pixels.width, Int((across + 0.03) * w))
    let y0 = max(0, Int((down - 0.018) * h)), y1 = min(pixels.height, Int((down + 0.018) * h))
    guard x1 > x0, y1 > y0 else { return 0 }
    var green = 0
    for y in y0..<y1 {
        for x in x0..<x1 {
            let i = (y * pixels.width + x) * 4
            let r = Int(pixels.data[i]), g = Int(pixels.data[i + 1]), b = Int(pixels.data[i + 2])
            if g > 120, g - r > 40, g - b > 40 { green += 1 }
        }
    }
    return Double(green) / Double((x1 - x0) * (y1 - y0))
}

/// The card a name read off the screen is: the catalog's own, or the one a letter or two off it.
/// Nil when none is near, or two are.
func cardNamed(_ text: String, in catalog: CardCatalog) -> (name: String, place: Int)? {
    func letters(_ text: String) -> String { latin(text).lowercased().filter(\.isLetter) }
    let said = letters(text)
    guard said.count >= 4 else { return nil }
    let order = catalog.cards.sorted { $0.index < $1.index }
    let near = order.enumerated().map { (place: $0.offset, name: $0.element.name, off: editDistance(said, letters($0.element.name))) }
        .sorted { ($0.off, $0.place) < ($1.off, $1.place) }
    guard let best = near.first, best.off <= max(1, letters(best.name).count / 6), near.count < 2 || near[1].off > best.off else { return nil }
    return (best.name, best.place)
}

/// The Cards screen, when the words are of it and its INVENTORY heading is in sight.
func readCardsScreen(_ words: [Word], _ image: CGImage, catalog: CardCatalog) -> CardsScreen? {
    func said(_ word: Word) -> String { word.text.trimmingCharacters(in: .whitespaces) }
    guard cardsHeading(in: words) != nil, let inventory = words.first(where: { said($0) == "INVENTORY" }), let pixels = Pixels(image) else { return nil }
    let top = Double(1 - inventory.box.midY)
    let chosen = cardPresetButtons(in: words).filter { cardPresetChosen($0, in: image) }
    var slots: (taken: Int, of: Int)? = nil
    for word in words where abs(word.box.midX - 0.5) < 0.06 && Double(1 - word.box.midY) < top {
        if let m = firstMatch(#"^(\d{1,2})\s*/\s*(\d{1,2})$"#, in: said(word)), let taken = Int(m[1]), let of = Int(m[2]), of > 0, taken <= of { slots = (taken, of) }
    }
    var cards: [InventoryCard] = []
    for across in CardPlace.columns {
        let column = words.filter { abs(Double($0.box.midX) - across) < 0.06 && Double(1 - $0.box.midY) > max(top + 0.015, CardPlace.nameTop) && Double(1 - $0.box.midY) < CardPlace.barTop }
            .sorted { $0.box.midY > $1.box.midY }
        // A long name is two lines, a hundredth of the window apart ("Recovery Package", "Chance").
        var names: [[Word]] = []
        for word in column {
            if let last = names.last?.last, last.box.midY - word.box.midY < 0.018 { names[names.count - 1].append(word) } else { names.append([word]) }
        }
        for lines in names {
            guard let card = cardNamed(lines.map(said).joined(separator: " "), in: catalog) else { continue }
            let down = lines.map { Double(1 - $0.box.midY) }.reduce(0, +) / Double(lines.count)
            // A tick has to be in sight whole: one under the bottom bar would read as none. And a place
            // that is neither a tick nor plainly none is taken for neither.
            var inUse: Bool? = nil
            if down + CardPlace.tick.below + 0.018 < CardPlace.barTop {
                let share = tickShare(pixels, across: across + CardPlace.tick.across, down: down + CardPlace.tick.below)
                inUse = share > 0.12 ? true : share < 0.02 ? false : nil
            }
            cards.append(InventoryCard(name: card.name, place: card.place, across: across, down: down, inUse: inUse))
        }
    }
    return CardsScreen(preset: chosen.count == 1 ? said(chosen[0]) : nil, slots: slots, cards: cards.sorted { $0.place < $1.place })
}

// MARK: - What is to be changed

/// What is to be put in and taken out, from what is in use: the first of `wanted` that the player has, as
/// many as there are slots. `missing` are those passed over for want of the card.
func cardChanges(wanted: [String], inUse: [String: Bool], slots: Int) -> (out: [String], put: [String], missing: [String]) {
    var set: [String] = [], missing: [String] = []
    for card in wanted where set.count < slots {
        if inUse[card] == nil { missing.append(card) } else { set.append(card) }
    }
    let out = inUse.filter { $0.value && !set.contains($0.key) }.map(\.key).sorted()
    return (out, set.filter { inUse[$0] == false }, missing)
}

/// How setting the cards came out.
struct CardLoadout: Equatable, Sendable {
    /// Every card asked for is in, by a last reading of the whole list, and no other.
    var done = false
    var put: [String] = []
    var out: [String] = []
    /// Cards asked for that the player has not got, or that were not found; others took their slots.
    var missing: [String] = []
    /// Why it is not done.
    var why: String? = nil
}

// MARK: - Working the screen

/// The list dragged `by` of the window's height, and watched until it has stopped: `down` brings
/// later cards up.
func scrollInventory(_ window: GameWindow, down: Bool, by: Double = CardPlace.drag) {
    let low = 0.85, high = low - by
    drag(from: pointIn(window, fx: CardPlace.gutter, fy: down ? low : high), to: pointIn(window, fx: CardPlace.gutter, fy: down ? high : low), settle: 0, slowing: true)
    // (A test's game has come to rest already.)
    guard scriptedGame == nil else { return }
    if waitUntilStill("the card list", region: CGRect(x: 0, y: 1 - CardPlace.barTop, width: 1, height: CardPlace.barTop - CardPlace.nameTop), frames: 3, deadline: 2.5, in: window) == nil { pause(0.3) }
}

/// Whether the list stands as it did: the same cards, each where it was.
private func unmoved(_ a: [InventoryCard], _ b: [InventoryCard]) -> Bool {
    a.map(\.name) == b.map(\.name) && zip(a, b).allSatisfy { abs($0.down - $1.down) < 0.008 }
}

/// With the Cards screen showing: every card in the list and whether it is in use, read from the
/// top of the list to its end. Nil when the screen could not be read, when another preset is in
/// use, or when a row may have gone by unread: the ticks counted must be the slots taken ("17/17").
func surveyCards(preset: String, catalog: CardCatalog) -> (inUse: [String: Bool], slots: Int)? {
    var inUse: [String: Bool] = [:], named: Set<String> = []
    var slots: (taken: Int, of: Int)? = nil
    var before: [InventoryCard] = [], unread = 0, atTop = false, backs = 0, stands = 0
    // Seven rows of cards, two thirds of a row at a time: to the top, down to the end, and some to spare.
    for _ in 0..<50 where !stopRequested {
        guard let seen = look(), let screen = readCardsScreen(seen.words, seen.image, catalog: catalog), !screen.cards.isEmpty, let current = screen.preset else {
            unread += 1
            guard unread < 4 else { return nil }
            pause(0.4)
            continue
        }
        guard presetNameKey(current) == presetNameKey(preset) else { return nil }
        unread = 0
        if let said = screen.slots { slots = said }
        let cards = screen.cards
        if !atTop {
            guard unmoved(cards, before) else {
                before = cards
                // (Two rows at a time on the way up: nothing is read there.)
                scrollInventory(seen.window, down: false, by: 0.28)
                continue
            }
            (atTop, before) = (true, [])
        }
        if !before.isEmpty {
            if unmoved(cards, before) {
                // The end, or a drag the game did not take: dragged once more to tell them apart.
                stands += 1
                if stands < 2 { scrollInventory(seen.window, down: true); continue }
                guard let slots = slots, named.isSubset(of: inUse.keys), inUse.values.filter({ $0 }).count == slots.taken else { return nil }
                return (inUse, slots.of)
            }
            stands = 0
            if !cards.contains(where: { card in before.contains { $0.name == card.name } }) {
                // It coasted past what was in sight: back a little, until the two stops share a card.
                backs += 1
                guard backs < 12 else { return nil }
                scrollInventory(seen.window, down: false, by: 0.06)
                continue
            }
        }
        for card in cards {
            named.insert(card.name)
            if let said = card.inUse { inUse[card.name] = said }
        }
        before = cards
        scrollInventory(seen.window, down: true)
    }
    return nil
}

/// What a try at one card came to. `seen` is whether it is in use, where that was all that was asked.
enum CardTap: Equatable { case set, unmoved, notFound, lost, seen(Bool) }

/// Brings a card into sight, and taps it once if its tick is not as wanted. `lost` is a screen that
/// could not be read, or one with another preset in use: nothing more is tapped then. With `wanted` nil
/// nothing is tapped at all: the card is found, and whether it is in use is given.
func setCard(_ name: String, inUse wanted: Bool?, preset: String, catalog: CardCatalog) -> CardTap {
    guard let place = cardNamed(name, in: catalog)?.place else { return .notFound }
    var tapped = false, after = 0, unread = 0, ends = 0
    var step = CardPlace.drag, lastWay: Bool? = nil
    var before: [InventoryCard] = []
    for _ in 0..<30 where !stopRequested {
        guard let seen = look(), let screen = readCardsScreen(seen.words, seen.image, catalog: catalog), !screen.cards.isEmpty, let current = screen.preset else {
            unread += 1
            guard unread < 4 else { return .lost }
            pause(0.4)
            continue
        }
        guard presetNameKey(current) == presetNameKey(preset) else { return .lost }
        let card = screen.cards.first { $0.name == name }
        if let card = card, let inUse = card.inUse {
            guard let wanted = wanted else { return .seen(inUse) }
            if inUse == wanted { return .set }
            if tapped {
                // The game may still be drawing the tick. Looked at again, never tapped again.
                after += 1
                guard after < 3 else { return .unmoved }
                pause(0.5)
                continue
            }
            tapped = true
            tap(pointIn(seen.window, fx: card.across, fy: card.down + CardPlace.pictureBelow), wait: 0.6, purpose: .card)
            continue
        }
        // Not in sight, or its tick is under the bar: the list is moved towards it. One that does
        // not move (twice, for a drag the game did not take) is at its end.
        if unmoved(screen.cards, before) {
            ends += 1
            guard ends < 2 else { return .notFound }
        }
        before = screen.cards
        // Past it and back again: half as far each time the way turns.
        let way = card != nil || place > (screen.cards.first?.place ?? 0)
        if let last = lastWay, last != way { step = max(0.03, step / 2) }
        lastWay = way
        scrollInventory(seen.window, down: way, by: step)
    }
    return stopRequested ? .lost : .notFound
}

/// With the Cards screen showing and the set's preset in use: takes out what is not wanted, puts in
/// what is, and reads the whole list again to say whether it is so. (Out first: with every slot
/// taken a card cannot be put in.) A card that would not go in (one not owned stands in the list
/// too) is passed over, and once more the next in line is put in its place.
func equipCards(_ set: CardSet, catalog: CardCatalog) -> CardLoadout {
    var result = CardLoadout()
    var refused: Set<String> = []
    let place = { (name: String) in cardNamed(name, in: catalog)?.place ?? 0 }
    for round in 0..<3 {
        guard let now = surveyCards(preset: set.preset, catalog: catalog) else {
            result.why = round == 0 ? "the cards could not be read with \(set.preset) in use" : "the cards could not be read again once they were set"
            return result
        }
        // (One whose tick came late is in after all.)
        refused = refused.filter { now.inUse[$0] == false }
        let changes = cardChanges(wanted: set.equip.filter { !refused.contains($0) }, inUse: now.inUse, slots: now.slots)
        result.missing = changes.missing + refused.sorted()
        guard !changes.out.isEmpty || !changes.put.isEmpty else {
            result.done = true
            return result
        }
        guard round < 2 else {
            result.why = [changes.put.isEmpty ? nil : "\(changes.put.joined(separator: ", ")) would not go in", changes.out.isEmpty ? nil : "\(changes.out.joined(separator: ", ")) would not come out"]
                .compactMap { $0 }.joined(separator: "; ")
            return result
        }
        // In the list's order, so that it is gone through once each way: the last survey left it at its end.
        let steps = changes.out.sorted { place($0) > place($1) }.map { ($0, false) } + changes.put.sorted { place($0) < place($1) }.map { ($0, true) }
        for (name, wanted) in steps {
            switch setCard(name, inUse: wanted, preset: set.preset, catalog: catalog) {
            case .set:
                if wanted { result.put.append(name) } else { result.out.append(name) }
            case .unmoved:
                if wanted { refused.insert(name) }
            case .notFound, .seen:
                // The next reading of the list says what is wrong.
                continue
            case .lost:
                result.why = "the Cards screen was lost at \(name)"
                return result
            }
        }
    }
    return result
}

// MARK: - The preset to go back to

/// The card preset in use before a Dissonant run's was (or a tournament's, since 2026-12-23), kept in a file: the
/// battle that goes back to it may be started by another start of the tool.
struct CardsBefore: Codable, Equatable {
    var from: String
    /// The Dissonant run's preset. With another in use the player has changed it since.
    var to: String
    /// What had it, where it was not a Dissonant run.
    var after: String? = nil
}

/// Where a test keeps it instead.
nonisolated(unsafe) var cardsBeforeInATest: String? = nil
/// Nil against a test's game that names none: the player's own file is never read or taken away by one.
private var cardsBeforePath: String? {
    cardsBeforeInATest ?? (scriptedGame == nil ? NSHomeDirectory() + "/Library/Application Support/towercollect/cards-before.json" : nil)
}

func cardsBefore() -> CardsBefore? {
    cardsBeforePath.flatMap { FileManager.default.contents(atPath: $0) }.flatMap { try? JSONDecoder().decode(CardsBefore.self, from: $0) }
}

/// Keeps it, or with nil forgets it: gone back to, or the player has chosen a preset.
func keepCardsBefore(_ before: CardsBefore?) {
    guard let cardsBeforePath = cardsBeforePath else { return }
    guard let before = before else { try? FileManager.default.removeItem(atPath: cardsBeforePath); return }
    let folder = (cardsBeforePath as NSString).deletingLastPathComponent
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try? JSONEncoder().encode(before).write(to: URL(fileURLWithPath: cardsBeforePath), options: .atomic)
}

// MARK: - Before a battle the tool starts

/// At the main menu, before a battle is started: the cards for it. A Dissonant run (`dissonant` is
/// --dissonant's word: a tab, or "keep") has its preset made up for the tab it goes without; any
/// other battle goes back to the preset that was in use before one. True when the game was taken
/// anywhere, so that the main menu is looked at again before BATTLE is tapped.
///
/// A battle is started whatever comes of it: a run on cards that are not quite the ones asked for is
/// worth more than a night with none. What went wrong is said, and kept as an event (`cardsSet`).
func prepareCards(dissonant kind: String?) -> Bool {
    guard !observeOnly, !stopRequested else { return false }
    // A card the last battle swapped is put back first, whatever comes next (CardSwap.swift).
    let undone = undoCardSwap()
    guard let kind = kind else { return goBackToCards() || undone }
    return setDissonantCards(kind).moved || undone
}

/// The cards for a Dissonant run of a kind, set from the main menu, and said. `moved` is whether the
/// game was taken anywhere, and `result` how the cards came out: nil when none were to be set.
func setDissonantCards(_ kind: String) -> (moved: Bool, result: CardLoadout?) {
    let presets: [String: UpgradePreset]
    do {
        presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable())
    } catch {
        print(timePrefix(stamp()) + warning("cards: not set for the Dissonant run: \(error)"))
        return (false, nil)
    }
    // None of them says which cards: the player's presets are left alone.
    guard presets.values.contains(where: { $0.cards != nil }) else { return (false, nil) }
    guard let catalog = cardCatalog else {
        print(timePrefix(stamp()) + warning("cards: not set for the Dissonant run: \(cardCatalogPath) is missing (./capture writes it)"))
        return (false, nil)
    }
    // "As the game has it": which tab that is, only the game's box says.
    let asked = DissonantTab(rawValue: kind), without = asked ?? dissonantTabInBox()
    let moved = asked == nil
    guard let tab = without else {
        print(timePrefix(stamp()) + warning("cards: not set: the tab the game's Dissonant Run box has disabled could not be read"))
        return (moved, nil)
    }
    guard let set = presets.values.first(where: { $0.dissonant == tab })?.cards else {
        print(timePrefix(stamp()) + paint("cards: left as they are: no upgrade preset says which a Dissonant run without \(tab.name) is played with", .dim))
        return (moved, nil)
    }
    let began = Date()
    let result = setCards(set, catalog: catalog)
    var fields: [String: Any] = ["preset": set.preset, "disabled": tab.name, "done": result.done, "put": result.put, "out": result.out,
                                 "missing": result.missing, "seconds": (Date().timeIntervalSince(began) * 10).rounded() / 10]
    if let why = result.why { fields["why"] = why }
    recordEvent("cardsSet", fields)
    let changed = [result.put.isEmpty ? nil : "in: \(result.put.joined(separator: ", "))", result.out.isEmpty ? nil : "out: \(result.out.joined(separator: ", "))"].compactMap { $0 }
    if result.done {
        print(timePrefix(stamp()) + paint("cards: \(set.preset) is set for a Dissonant run without \(tab.name)" + (changed.isEmpty ? ", as it was" : " (\(changed.joined(separator: "; ")))"), .cyan)
              + (result.missing.isEmpty ? "" : paint("; not had: \(result.missing.joined(separator: ", "))", .dim)))
    } else {
        print(timePrefix(stamp()) + warning("cards: \(set.preset) is not all it should be for a Dissonant run without \(tab.name): \(result.why ?? "it could not be set"). A run is started all the same."))
    }
    return (true, result)
}

/// --dissonant-cards TAB: sets the cards of a Dissonant run without that tab, and ends: no battle is
/// started. For trying a list out, and for putting a preset back as a list has it. The game is left
/// on its Battle tab, with the run's card preset in use.
func dissonantCardsOnce(_ kind: String) -> Never {
    guard AXIsProcessTrusted() else { fail("--dissonant-cards taps in the game, which needs Accessibility permission for the app this runs from.") }
    guard setWindowLocation != nil else { fail("--dissonant-cards cannot click in the background on this Mac.") }
    clickMode = .background
    let home = goToHomeTab(.battle)
    // (A battle left for the main menu has RESUME BATTLE there: its cards are not changed.)
    guard let seen = home.look, battleButton(in: seen.words) != nil else {
        fail("--dissonant-cards: the main menu with no battle in hand was not reached" + (home.why.map { ": \($0)" } ?? "") + ". Nothing was changed.")
    }
    guard let result = setDissonantCards(kind).result else { fail("--dissonant-cards: no cards were set.") }
    exit(result.done ? 0 : 1)
}

// MARK: - A usual preset's cards, when asked

/// From the main menu: the cards an upgrade preset names put into the game's card preset it names,
/// and the card preset that was in use taken again, so that the next battle is played with the
/// cards it would have been. Nothing is kept to go back to: this is no Dissonant run's set-up, and
/// one that is waiting to be gone back from is left waiting. Nil when the preset names no cards or
/// the catalog is missing. (Since 2026-12-24: the Rush and Push decks had drifted from the notes
/// written for them, with nothing but a hand to set them by.)
func setCards(of preset: UpgradePreset, catalog: CardCatalog? = cardCatalog) -> CardLoadout? {
    guard let set = preset.cards else { return nil }
    guard let catalog = catalog else {
        print(timePrefix(stamp()) + warning("cards: not set: \(cardCatalogPath) is missing (./capture writes it)"))
        return nil
    }
    let cards = goToHomeTab(.cards)
    defer { _ = goToHomeTab(.battle) }
    guard let seen = cards.look else { return CardLoadout(why: "the Cards screen was not reached: " + (cards.why ?? "")) }
    let inUse = readCardsScreen(seen.words, seen.image, catalog: catalog)?.preset
    let switched = tapCardPreset(set.preset)
    guard switched == .switched || switched == .already else { return CardLoadout(why: cardSwitchSaid(switched, set.preset).message) }
    let result = equipCards(set, catalog: catalog)
    let changed = [result.put.isEmpty ? nil : "in: \(result.put.joined(separator: ", "))", result.out.isEmpty ? nil : "out: \(result.out.joined(separator: ", "))"].compactMap { $0 }
    if result.done {
        print(timePrefix(stamp()) + paint("cards: \(set.preset) has the cards of the upgrade preset \(preset.name)" + (changed.isEmpty ? ", as it had" : " (\(changed.joined(separator: "; ")))"), .cyan)
              + (result.missing.isEmpty ? "" : paint("; not had: \(result.missing.joined(separator: ", "))", .dim)))
    } else {
        print(timePrefix(stamp()) + warning("cards: \(set.preset) is not all the upgrade preset \(preset.name) asks for: \(result.why ?? "it could not be set")"
                                            + (changed.isEmpty ? "" : " (\(changed.joined(separator: "; ")))")))
    }
    // Back to the preset the player had in use. The presets' buttons stand still while the list
    // under them scrolls, so they are tapped from where the list was left.
    if switched == .switched {
        if let inUse = inUse, presetNameKey(inUse) != presetNameKey(set.preset) {
            let said = cardSwitchSaid(tapCardPreset(inUse), inUse)
            print(timePrefix(stamp()) + (said.done ? paint("cards: " + (said.message ?? inUse), .dim)
                                                   : warning("cards: not put back to \(inUse): \(said.message ?? "it could not be"). The game is on \(set.preset).")))
        } else {
            print(timePrefix(stamp()) + warning("cards: the preset in use before was not read: the game is left on \(set.preset)."))
        }
    }
    return result
}

/// --cards-set PRESET: sets the cards an upgrade preset names, and ends: no battle is started.
func cardsSetOnce(_ name: String) -> Never {
    guard AXIsProcessTrusted() else { fail("--cards-set taps in the game, which needs Accessibility permission for the app this runs from.") }
    guard setWindowLocation != nil else { fail("--cards-set cannot click in the background on this Mac.") }
    let presets: [String: UpgradePreset]
    do { presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: loadUpgradeTable()) } catch { fail("--cards-set: \(error)") }
    guard let preset = presets.values.first(where: { presetNameKey($0.name) == presetNameKey(name) }) else {
        fail("--cards-set: there is no upgrade preset called \(name) (there are: \(presets.keys.sorted().joined(separator: ", ")))")
    }
    guard preset.cards != nil else { fail("--cards-set: the preset \(preset.name) says nothing of cards (\"cards\" in upgrade-presets.json). Nothing was changed.") }
    clickMode = .background
    let home = goToHomeTab(.battle)
    // (A battle left for the main menu has RESUME BATTLE there: its cards are not changed.)
    guard let seen = home.look, battleButton(in: seen.words) != nil else {
        fail("--cards-set: the main menu with no battle in hand was not reached" + (home.why.map { ": \($0)" } ?? "") + ". Nothing was changed.")
    }
    exit(setCards(of: preset)?.done == true ? 0 : 1)
}

/// From the main menu: the Cards tab, the set's preset taken, its cards made the set's, and back.
private func setCards(_ set: CardSet, catalog: CardCatalog) -> CardLoadout {
    let cards = goToHomeTab(.cards)
    defer { _ = goToHomeTab(.battle) }
    guard let seen = cards.look else { return CardLoadout(why: "the Cards screen was not reached: " + (cards.why ?? "")) }
    let inUse = readCardsScreen(seen.words, seen.image, catalog: catalog)?.preset
    let switched = tapCardPreset(set.preset)
    guard switched == .switched || switched == .already else { return CardLoadout(why: cardSwitchSaid(switched, set.preset).message) }
    if switched == .switched {
        recordEvent("cardPreset", ["to": set.preset, "by": "Dissonant run"])
        // Kept as soon as it is so: a tool ended in the middle of the cards still knows the way back.
        if let inUse = inUse { keepCardsBefore(CardsBefore(from: inUse, to: set.preset)) }
    }
    remoteFacts.withLock { $0.cardPreset = set.preset }
    return equipCards(set, catalog: catalog)
}

/// Back to the card preset in use before a Dissonant run's, when there was one and the player has not
/// chosen another since. True when the game was taken to the Cards screen.
private func goBackToCards() -> Bool {
    guard let before = cardsBefore() else { return false }
    let cards = goToHomeTab(.cards)
    defer { _ = goToHomeTab(.battle) }
    guard let seen = cards.look else {
        print(timePrefix(stamp()) + warning("cards: not put back to \(before.from): " + (cards.why ?? "the Cards screen was not reached")))
        return true
    }
    let buttons = cardPresetButtons(in: seen.words).filter { cardPresetChosen($0, in: seen.image) }
    if buttons.count == 1, presetNameKey(buttons[0].text) != presetNameKey(before.to) {
        // Changed by hand since: the player's choice stands.
        keepCardsBefore(nil)
        return true
    }
    let outcome = tapCardPreset(before.from), said = cardSwitchSaid(outcome, before.from)
    if said.done {
        keepCardsBefore(nil)
        remoteFacts.withLock { $0.cardPreset = before.from }
        recordEvent("cardPreset", ["to": before.from, "by": "after \(before.after ?? "a Dissonant run")"])
    }
    print(timePrefix(stamp()) + paint("cards: " + (said.message ?? before.from), said.done ? .dim : .yellow))
    return true
}
