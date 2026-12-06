// The upgrade panel's lists, filmed (ListFilm.swift).
//
// A visit found each card it bought by searching: the cards showing say which way it is, the list
// is dragged a fifth of the window at most (a drag must begin and end inside the list), and the
// panel is read after each drag. 0.94 s a card on the run of 2026-12-05 20:05, and 4.8 s at the
// worst. A tab filmed from its top to its end says where every card stands, and what every card
// shows (the tower's stats, TowerStats.swift), in a second or so: after that a card is one drag
// away, of the length the map says, and one look.
//
// How the cards are found is an experiment, measured on live runs: TOWER_UPGRADE_FILM=search is
// the search as it was; =map films each tab once at the set-up (in place of the pass that read
// the three tabs a fifth of the window at a time) and drags straight to each card by that map;
// =film also films each tab a visit opens, the first time, so that every card's stat is read
// on every visit.

import CoreGraphics
import Foundation

enum UpgradeFinding: String, Sendable {
    case search, map, film
}

let upgradeFinding = UpgradeFinding(rawValue: environment["TOWER_UPGRADE_FILM"]?.lowercased() ?? "") ?? .map

/// The upgrade list as it is filmed: presses at the panel's left edge (where nothing is a button),
/// from 0.92 down to no higher than 0.72, the list's own height.
let upgradeRecording = SweepRecording(environment["TOWER_UPGRADE_SWEEP"], speed: 1.0, spacing: 0.4)
let upgradeFilmKind = FilmKind(name: "the upgrade list", region: upgradeListRegion, across: listDragAcross, from: 0.92,
                               longest: 0.2, speed: upgradeRecording.speed, spacing: upgradeRecording.spacing, minShared: 2)

/// Where each card of a tab stands in its list: the line of its price, down from the window's top,
/// as it stands with the list at its top. By the card's place in the tab (`UpgradeKey.index`).
struct UpgradeListMap: Sendable, Equatable {
    var tab: UpgradeTab
    var places: [Int: Double]

    /// How far the list stands scrolled from its top (later cards up: positive), by the cards a
    /// look shows, each with its place and how far down it is. Nil when none is in the map.
    func offset(showing: [(index: Int, down: Double)]) -> Double? {
        let each = showing.compactMap { card in places[card.index].map { $0 - card.down } }
        return each.isEmpty ? nil : middle(each)
    }

    /// How far the list must be dragged (later cards up: positive) for the card at `index` to stand
    /// `at` down the window, from the cards showing. Nil when the map has not seen that card, or
    /// none of those showing.
    func distance(to index: Int, showing: [(index: Int, down: Double)], at: Double) -> Double? {
        guard let place = places[index], let offset = offset(showing: showing) else { return nil }
        return place - offset - at
    }

    /// The map from a film's frames, in the order taken: each frame's cards (their place and how
    /// far down), and how far the list moved between frames by the cards two in a row both show.
    /// Each card's place is where it stood on the first frame, the list at its top, less what the
    /// list had moved by the frame it was seen on.
    static func from(_ frames: [[(index: Int, down: Double)]], tab: UpgradeTab, minShared: Int = 2) -> UpgradeListMap? {
        guard !frames.isEmpty else { return nil }
        var offset = 0.0
        var seen: [Int: [Double]] = [:]
        var before: [String: Double]? = nil
        for cards in frames {
            let anchors = Dictionary(cards.map { (String($0.index), $0.down) }, uniquingKeysWith: { a, _ in a })
            if let last = before {
                guard let moved = FilmCover.shift(from: last, to: anchors, minShared: minShared) else { return nil }
                offset -= moved
            }
            for card in cards { seen[card.index, default: []].append(card.down + offset) }
            before = anchors
        }
        let places = seen.compactMapValues { middle($0) }
        return places.isEmpty ? nil : UpgradeListMap(tab: tab, places: places)
    }
}

/// A tab's cards, each with its place in the tab and how far down it stands.
func cardsPlaced(_ panel: UpgradePanelView, tab: UpgradeTab, table: UpgradeTable) -> [(index: Int, down: Double)] {
    panel.cards.compactMap { card in cardUpgrade(card, tab: tab, table: table).map { ($0.key.index, card.down) } }
}

/// Where the card wanted is brought: low in the list, so that the row under it is in view too.
let upgradeCardTargetDown = 0.80

/// Films a tab's list from its top to its end, with the panel already on the tab (`now`): every
/// card's place goes into the tab's map (`driver.upgradeMaps`) and every card's stat into the
/// battle's (`noteTowerStats`). The list is left at its end. Nil when no film could be made or its
/// frames do not cover the list.
@discardableResult
func filmUpgradeTab(_ tab: UpgradeTab, from now: (look: Look, panel: UpgradePanelView), table: UpgradeTable) -> UpgradeListMap? {
    let clock = TimedScope("upgrade: a tab filmed"); defer { clock.end() }
    let window = now.look.window, kind = upgradeFilmKind
    let reader = FilmFrameReader<UpgradePanelView>("upgrade frames") { image, known in
        let words = known ?? filmWords(image, regions: [upgradePanelRegion])
        return (words, readUpgradePanel(words))
    }
    // To the top first, unless the tab's first card shows.
    let first = table.tab(tab).map(\.key.index).min() ?? 0
    if cardsPlaced(now.panel, tab: tab, table: table).contains(where: { $0.index <= first + 1 }) {
        reader.add(now.look.image, words: now.look.words, tag: "top")
    } else {
        guard let top = flingList(kind, in: window, towardsTop: true) ?? picture(of: window) else { return nil }
        reader.add(top, tag: "top")
    }
    // The tab's rows, two cards to a row, a tenth of the window apart; past the end by a little.
    let rows = Double((table.tab(tab).count + 1) / 2)
    let distance = max(0.2, rows * 0.105 - kind.view + 0.15)
    let presses = FilmCover.presses(distance: distance, speed: kind.speed, longest: kind.longest)
    guard filmList(kind, in: window, presses: presses, reader: reader) else { return nil }
    let frames = reader.all()
    // Every card's stat, on this thread: the battle's log is the driver's.
    for frame in frames where frame.read.tab == tab { noteTowerStats(frame.read) }
    let placed = frames.filter { $0.read.tab == tab }.map { cardsPlaced($0.read, tab: tab, table: table) }
    guard let map = UpgradeListMap.from(placed, tab: tab, minShared: kind.minShared) else {
        timings.add("upgrade: a tab's film dropped", 0)
        return nil
    }
    driver.upgradeMaps[tab] = map
    return map
}

/// Drags the upgrade list `distance` (later cards up: positive) in presses of a fifth of the
/// window at most, each easing out so the list is nearly still at its lift, and watches it come to
/// rest. One press is `scrollUpgradeList`.
func scrollUpgradeListBy(_ window: GameWindow, _ distance: Double) {
    guard abs(distance) > 0.01 else { return }
    let count = max(1, Int((abs(distance) / 0.2 - 1e-9).rounded(.up))), each = abs(distance) / Double(count)
    let low = 0.92
    for index in 0..<count where !stopRequested {
        let high = low - each
        let from = distance > 0 ? low : high, to = distance > 0 ? high : low
        drag(from: pointIn(window, fx: listDragAcross, fy: from), to: pointIn(window, fx: listDragAcross, fy: to),
             settle: 0, steps: 6, step: 0.02, hold: index < count - 1 ? 0.03 : 0.08, slowing: true)
    }
    if waitUntilStill("the upgrade list", region: upgradeListRegion, frames: 2, deadline: 0.6, in: window) == nil { pause(0.05) }
}

/// A card by the tab's map: one drag of the length the map says, and a look. Nil when the map
/// has not seen it, the look cannot be placed in it, or the card is not where the map said (the
/// search goes on from the look made: `now` is set to it).
func cardByMap(_ info: UpgradeInfo, table: UpgradeTable, now: inout (look: Look, panel: UpgradePanelView)) -> (look: Look, card: UpgradeCard)? {
    guard upgradeFinding != .search, let map = driver.upgradeMaps[info.key.tab],
          let distance = map.distance(to: info.key.index, showing: cardsPlaced(now.panel, tab: info.key.tab, table: table), at: upgradeCardTargetDown) else { return nil }
    let clock = TimedScope("upgrade: a card by the map"); defer { clock.end() }
    scrollUpgradeListBy(now.look.window, distance)
    guard let again = panelLook() else { return nil }
    now = again
    if let card = again.panel.cards.first(where: { cardUpgrade($0, tab: info.key.tab, table: table)?.key == info.key }) { return (again.look, card) }
    timings.add("upgrade: the map missed a card", 0)
    return nil
}
