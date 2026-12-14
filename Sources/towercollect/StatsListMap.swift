// Where a look stands in the STATS list, from the list's own order.

import CoreGraphics
import Foundation

// MARK: - The map
//
// The STATS list is the catalog's sections in order (`statsCatalog`), each a heading over its
// rows. Rows are one pitch apart, and a heading takes 1.8 rows (on Tests/Fixtures/stats-utility.png
// the rows either side of "Counts" are 148 pixels apart, against rows 52.8 apart: one row and a
// heading). So the rows and headings one recognised look shows say where the whole list stands:
// which part of it is in view, how far any other row is, and whether an end is in view.
//
// Before this the tool only knew that the list had stopped when two looks showed the same labels:
// a sweep made a drag that moved nothing at the list's end, and another when the look after it
// caught the list springing back from being pulled past its end; a search for Total Enemies went
// one way to an end, confirmed it with two drags that moved nothing, and turned round.
//
// A row the game adds is not in the catalog: it is passed over in a look, and what lies beyond it
// stands a row further than the map says. Every drag made by the map is followed by a look.

enum StatsListMap {
    /// A heading (`row` nil) or a row of the list.
    struct Item: Hashable, Sendable {
        var section: String
        var row: String?
    }

    /// A heading's height, in rows.
    static let headingRows = 1.8

    /// Each heading's and row's middle, in rows down from the top of the list's first heading.
    static let places: [Item: Double] = {
        var places: [Item: Double] = [:]
        var at = 0.0
        for (section, rows) in statsCatalog {
            places[Item(section: section, row: nil)] = at + headingRows / 2
            at += headingRows
            for row in rows {
                places[Item(section: section, row: row)] = at + 0.5
                at += 1
            }
        }
        return places
    }()

    /// The list's first heading and its last row.
    static let first = Item(section: statsCatalog[0].section, row: nil)
    static let last = Item(section: statsCatalog[statsCatalog.count - 1].section, row: statsCatalog[statsCatalog.count - 1].rows.last)
    static let totalEnemies = Item(section: "Total Enemies", row: "Total Enemies")

    /// Rows from one item's middle down to another's (negative when `to` is above `from`).
    static func rows(from: Item, to: Item) -> Double? {
        guard let a = places[from], let b = places[to] else { return nil }
        return b - a
    }

    /// The headings and rows of the list a look's words show, by their names in the catalog, each
    /// with its middle as a fraction of the height from the top. A row goes by the heading over it
    /// on the same look; the rows above the first heading are the end of the section before it.
    /// A name seen twice on one look says nothing: one of the two is a misreading.
    static func items(_ words: [Word]) -> [(item: Item, y: Double)] {
        let lines = statsLinesPlaced(words)
        var found: [(item: Item, y: Double)] = []
        for heading in lines.headings {
            if let name = StatsNames.section(heading.text) { found.append((Item(section: name, row: nil), 1 - Double(heading.word.box.midY))) }
        }
        let above = lines.headings.first.flatMap { StatsNames.section($0.text) }.flatMap(StatsNames.before)
        for (row, label) in lines.rows {
            var name: (section: String, row: String)? = nil
            if let read = row.section {
                name = StatsNames.section(read).flatMap { section in StatsNames.row(row.label, in: section).map { (section, $0) } }
            } else if let section = above {
                name = StatsNames.row(row.label, in: section).map { (section, $0) }
            } else if lines.headings.isEmpty, let only = StatsNames.places(of: row.label).first, StatsNames.places(of: row.label).count == 1 {
                name = only
            }
            if let name = name { found.append((Item(section: name.section, row: name.row), 1 - Double(label.box.midY))) }
        }
        var seen: [Item: Int] = [:]
        for item in found { seen[item.item, default: 0] += 1 }
        return found.filter { seen[$0.item] == 1 }
    }

    /// Where a look stands in the list, by what it shows (`items`). `pitch` is the distance
    /// between rows as a fraction of the height, when known; otherwise it is measured off the
    /// look. Nil unless three items or more agree on it within half a row.
    static func place(_ words: [Word], pitch: Double? = nil) -> ListPlace? { place(items(words), pitch: pitch) }

    static func place(_ seen: [(item: Item, y: Double)], pitch given: Double?) -> ListPlace? {
        let known = seen.compactMap { s in places[s.item].map { (at: $0, y: s.y, item: s.item) } }
        guard known.count >= 3 else { return nil }
        var pitch = given
        if pitch == nil {
            var each: [Double] = []
            for i in known.indices {
                for j in known.indices where known[j].at - known[i].at >= 1 {
                    each.append((known[j].y - known[i].y) / (known[j].at - known[i].at))
                }
            }
            pitch = middle(each)
        }
        guard let pitch = pitch, pitch > 0.005, let origin = middle(known.map { $0.y - $0.at * pitch }) else { return nil }
        let agreeing = known.filter { abs($0.y - $0.at * pitch - origin) < pitch / 2 }
        guard agreeing.count >= 3 else { return nil }
        let mean = agreeing.map { $0.y - $0.at * pitch }.reduce(0, +) / Double(agreeing.count)
        return ListPlace(origin: mean, pitch: pitch, items: Set(agreeing.map { $0.item }))
    }

    /// Whether a drag has reached the end of the list it was dragged towards. It has when the two
    /// looks either side of it showed the same labels, or when it moved the list (`moved`, the
    /// way it was dragged, as a fraction of the height) under seven tenths of what this pass's
    /// earlier drags moved (`usual`; with none yet, of what it was `asked` to). A drag can fall
    /// short for another reason (the game took it for something else), so a short one counts
    /// for nothing when the map is sure the end is still out of view (`endOutOfView`).
    static func atEnd(moved: Double?, asked: Double, usual: Double?, same: Bool, endOutOfView: Bool) -> Bool {
        if same { return true }
        guard let moved = moved, !endOutOfView else { return false }
        return moved < 0.7 * (usual ?? asked)
    }

    /// The presses that carry the list `distance` (a fraction of the height) at an even `speed`
    /// (heights a second) while it is filmed: as few as fit `longest` each (the reach a Utility
    /// visit's drags have shown), in steps of a sixtieth of a second.
    static func sweepPresses(distance: Double, speed: Double, longest: Double = 1.2, step: Double = 1.0 / 60,
                             stops: [(name: String, at: Double)] = []) -> [FilmPress] {
        FilmCover.presses(distance: distance, speed: speed, longest: longest, step: step, stops: stops)
    }

    /// How far the list stands from where a film's stop wanted it, by the headings its picture shows
    /// (`statsHeadingsByInk`, each one's middle as a fraction of the height from the top): what it
    /// has still to go, as a fraction of the height (negative: it went past). `stop` is the heading
    /// the stop holds at `wanted`, `view` the part of the height the list shows in.
    ///
    /// A film's presses are sized by the map and the list is taken to follow them, with no look
    /// until the frames are read. It does not always: on the run of 2026-12-07 21:59 (701 waves,
    /// Tier 7 W2056 to W2936) Total Enemies' stop stood 0.08 to 0.37 of the height short on every
    /// one of the 42 pictures kept of a count left incomplete, never past, and from 0.19 short the
    /// section's last rows are under the list's foot ("summoned ?").
    ///
    /// The headings are told by how far apart they are: every one seen must be one the list has
    /// there, and every one the list has well inside the view must be seen. Nil when no place within
    /// `back` past and `on` short fits, or when two do: a correction made on a guess would put a
    /// list wrong that stood right.
    ///
    /// `back` was 0.1 until 2026-12-14: the stops of the runs of 2026-12-13 and 12-14 stood past by
    /// 1.8 rows (the Total Enemies row cut at the list's top) and by a whole section (Coins at the
    /// top, no count in view), and as many as 116 stops in a run went untold and uncorrected.
    static func stopMiss(headings seen: [Double], stop: Item, wanted: Double, pitch: Double, view: ClosedRange<Double> = 0.26...0.955,
                         back: Double = 0.6, on: Double = 0.45) -> Double? {
        guard let at = places[stop], pitch > 0, !seen.isEmpty else { return nil }
        let headings = places.filter { $0.key.row == nil }.map { ($0.value - at) * pitch }
        let near = pitch * 0.4
        var fits: [Double] = []
        for y in seen {
            for heading in headings {
                let miss = y - (wanted + heading)
                guard miss >= -back, miss <= on, !fits.contains(where: { abs($0 - miss) < near }) else { continue }
                let shown = headings.map { wanted + $0 + miss }
                let whole = shown.filter { $0 > view.lowerBound + pitch && $0 < view.upperBound - pitch }
                guard whole.allSatisfy({ place in seen.contains { abs($0 - place) < near } }),
                      seen.allSatisfy({ one in shown.contains { abs($0 - one) < near } }) else { continue }
                fits.append(miss)
            }
        }
        return fits.count == 1 ? fits[0] : nil
    }

    /// What a stop's miss is put right by: nil within `tolerance` (1.8 rows: the section under the
    /// heading is still in view whole, the survival sections' 22.2 rows with the least to spare),
    /// and never more than `most` at once. A correction takes 0.41 s. With every press begun by a
    /// short move (`FilmKind.shortFirst`) the stops of 17 films stood 0.02 short at Damage Taken
    /// and Utility and 0.01 past at Total Enemies in the middle, and 3 of 51 were further off than
    /// this (0.06, 0.11 and 0.20 short), on 2026-12-08 00:34. Before that every press lost its
    /// first step, 0.05 of the height, and every stop of 70 films was put right (23:55).
    static func stopCorrection(miss: Double?, pitch: Double, tolerance rows: Double = 1.8, most: Double = 0.45) -> Double? {
        stopCorrection(miss: miss, pitch: pitch, room: StopRoom(past: rows, short: rows), most: most)
    }

    /// The same, with the room the stop's span has on each side (`stopPlace`): a stop is left where
    /// it is while what it is for is still in view whole, whichever way it is off.
    static func stopCorrection(miss: Double?, pitch: Double, room: StopRoom, most: Double = 0.45) -> Double? {
        guard let miss = miss else { return nil }
        if miss >= 0, miss <= room.short * pitch { return nil }
        if miss < 0, -miss <= room.past * pitch { return nil }
        return max(-most, min(most, miss))
    }

    /// How far a stop may stand off its place, in rows, with what it is for still in view whole:
    /// `past` the list gone too far (its rows nearer the top), `short` not far enough.
    struct StopRoom: Equatable, Sendable {
        var past: Double
        var short: Double
    }

    /// The part of the window's height the list shows rows whole in: from the foot of the tabs
    /// (497 pixels of 1902) to the list's foot.
    static let view: ClosedRange<Double> = 0.262...listFoot

    /// Where a film's stop holds its heading, and the room it has either way: the span from the
    /// heading to the last row of `through` (the heading's own section when nil) put in the middle
    /// of the list's view, so that the spare rows are split between the two sides. (Until
    /// 2026-12-14 every stop held its heading at 0.31, the top of the view: Total Enemies had 8 rows
    /// to spare below it and none above, and a stop 1.3 rows past cut its first row.) A span taller
    /// than the view is held at its top, with no room either way.
    static func stopPlace(_ stop: Item, through: String? = nil, pitch: Double, view: ClosedRange<Double> = view,
                          margin: Double = 0.5) -> (at: Double, room: StopRoom)? {
        guard let heading = places[stop], pitch > 0 else { return nil }
        let last = through ?? stop.section
        guard let rows = statsCatalog.first(where: { $0.section == last })?.rows, let lastRow = rows.last,
              let end = places[Item(section: last, row: lastRow)], end > heading else { return nil }
        // In rows from the heading's middle: its top, and the foot of the span's last row.
        let top = -headingRows / 2, foot = end - heading + 0.5
        let spare = (view.upperBound - view.lowerBound) / pitch - (foot - top)
        let side = max(0, spare / 2)
        let room = max(0, side - margin)
        return (view.lowerBound + (side - top) * pitch, StopRoom(past: room, short: room))
    }

    /// The headings on the frames of a recorded pass that the catalog does not have and that only
    /// one frame shows: misreadings, of a heading the list's edge cut ("Lasil" for "Cash" on the
    /// live run of 2026-12-04, with two of Cash's rows written again under it). Every heading is
    /// on several frames, so one the game has added still counts.
    static func headingsSeenOnce(_ frames: [[Word]]) -> Set<String> {
        var count: [String: Int] = [:]
        for words in frames {
            for text in Set(statsLinesPlaced(words).headings.map { $0.text }) where StatsNames.section(text) == nil { count[text, default: 0] += 1 }
        }
        return Set(count.filter { $0.value == 1 }.keys)
    }

    /// Whether the frames of a recorded pass, in the order taken, cover the list: every two in a
    /// row show three labels or more in common (`listShift`), so no row went by between them, and
    /// the last shows the list's end, by the map or, where the map cannot place it, by the list
    /// standing still over the last two frames. Nil when they do; otherwise why not.
    static func recordingGap(_ frames: [[Word]], pitch: Double?) -> String? {
        let endSeen = frames.last.flatMap { place($0, pitch: pitch) }.map { $0.bottomInView || !$0.endBelow(listFoot) }
        return FilmCover.gap(frames.map(statsAnchors), minShared: 3, endSeen: endSeen)
    }
}

/// How a sweep goes down the list: filmed in one scroll without a stop (`speed` window heights a
/// second, the frames kept `spacing` of the list's view apart), or page by page. TOWER_SWEEP=pages
/// asks for pages, and TOWER_SWEEP=speed,spacing for other figures.
struct SweepRecording: Sendable, Equatable {
    var on = true
    /// 2.5 heights a second, the film 2.6 s (every pass covered the list on the live run of
    /// 2026-12-05, at a frame every 0.09 s). The frames were a third of the view apart, each row on
    /// about four of them; 0.55 of the view keeps four or five rows of each in the next (`listShift`
    /// wants three labels in common) and reads a third as many.
    var speed = 3.2
    var spacing = 0.55

    /// At home the list is filmed every wave with the game running, and the film is most of the
    /// wave's cycle: 3.2 heights a second (from 2.5, 2026-12-05).
    init(_ text: String?, speed: Double = 3.2, spacing: Double = 0.55) {
        (self.speed, self.spacing) = (speed, spacing)
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return }
        if text == "pages" {
            on = false
            return
        }
        let given = text.split(separator: ",").compactMap { Double($0) }
        guard given.count == 2, given[0] > 0, given[0] < 10, given[1] >= 0.1, given[1] <= 0.9 else { return }
        (self.speed, self.spacing) = (given[0], given[1])
    }

    /// The STATS list, filmed this way: presses from 0.9 down the window, up to 1.2 heights each
    /// (the reach the old loop's Utility visits showed).
    var kind: FilmKind {
        FilmKind(name: "STATS", region: statsListRegion, across: 0.5, from: 0.9, longest: 1.2, speed: speed, spacing: spacing, minShared: 3, shortFirst: true)
    }
}

let sweepRecording = SweepRecording(environment["TOWER_SWEEP"])

/// Where a look stands in the STATS list (`StatsListMap.place`).
struct ListPlace: Sendable, Equatable {
    /// Where the top of the list's first heading would be, as a fraction of the height from the
    /// top of the screenshot: above it (negative) unless the list is at its start.
    var origin: Double
    /// The distance between rows, as a fraction of the height.
    var pitch: Double
    /// What the look was placed by.
    var items: Set<StatsListMap.Item>

    /// Where an item's middle is, or would be, on the screen, as a fraction of the height from the top.
    func y(of item: StatsListMap.Item) -> Double? { StatsListMap.places[item].map { origin + $0 * pitch } }

    /// How far down the list is to be dragged to put `item`'s middle at `y` (negative: up).
    func distance(toPut item: StatsListMap.Item, at y: Double) -> Double? { self.y(of: item).map { y - $0 } }

    /// The list's first heading is on the look: the list is at its start.
    var topInView: Bool { items.contains(StatsListMap.first) }
    /// The list's last row is on the look.
    var bottomInView: Bool { items.contains(StatsListMap.last) }
    /// The list's start lies a row or more above `top` (where the list begins on the screen).
    func startAbove(_ top: Double) -> Bool { origin < top - pitch }
    /// The list's last row lies a row or more under `foot` (where the list ends on the screen).
    func endBelow(_ foot: Double) -> Bool { (y(of: StatsListMap.last) ?? .infinity) > foot + pitch }
}

/// How far the list moved between two looks: the middle of what each label seen once in both
/// moved by, as a fraction of the height (down is positive). Nil with fewer than three such.
func listShift(from before: [Word], to after: [Word]) -> Double? {
    FilmCover.shift(from: statsAnchors(before), to: statsAnchors(after), minShared: 3)
}

/// The STATS list's labels a look shows once each, with where each is (a fraction of the height
/// from the top): the anchors two looks of the list are matched by. The title and the tabs are
/// not the list's.
func statsAnchors(_ words: [Word]) -> [String: Double] {
    var seen: [String: [Double]] = [:]
    for word in words where word.box.minX > 0.15 && word.box.minX < 0.5 && word.box.midY > 0.03 && firstMatch(#"[A-Za-z]{3}"#, in: word.text) != nil
        && firstMatch(titlePattern, in: word.text.trimmingCharacters(in: .whitespaces)) == nil
        && firstMatch(#"^(WAVE\s*INFO|[S5]TAT[S5])$"#, in: word.text.trimmingCharacters(in: .whitespaces)) == nil {
        seen[word.text.trimmingCharacters(in: .whitespaces), default: []].append(Double(1 - word.box.midY))
    }
    return seen.filter { $0.value.count == 1 }.mapValues { $0[0] }
}

/// The middles of the headings on a picture of the whole window with the STATS list in view, as
/// fractions of the height from the top, by their ink alone: a heading is white and stands in the
/// middle of the list with nothing at the left, where every row has its label. No words are asked
/// of the recogniser, which the film's frames are waiting on (a read behind one of those took 220
/// to 290 ms on 2026-12-05); this is one pass over two strips of the picture.
///
/// A heading the list's top or foot cuts is left out: its middle is not where its ink's is.
func statsHeadingsByInk(_ pixels: Pixels, pitch: Double, view: ClosedRange<Double> = 0.26...0.955) -> [Double] {
    let (wide, tall) = (Double(pixels.width), Double(pixels.height))
    let top = max(0, Int(view.lowerBound * tall)), foot = min(pixels.height - 1, Int(view.upperBound * tall))
    guard foot > top, pitch > 0 else { return [] }
    func ink(_ y: Int, _ from: Double, _ to: Double) -> Bool {
        var count = 0
        for x in Int(from * wide)..<Int(to * wide) where pixels.isInk(x, y, white: true) {
            count += 1
            if count >= 2 { return true }
        }
        return false
    }
    // The middle of the list (a heading's letters), and the column every row's label begins in.
    let middle = (top...foot).map { ink($0, 0.47, 0.53) }, left = (top...foot).map { ink($0, 0.18, 0.235) }
    let row = pitch * tall, clear = Int(row / 4)
    var found: [Double] = []
    var start: Int? = nil, last = 0
    func close(_ from: Int, _ to: Int) {
        let height = Double(to - from + 1)
        guard height >= row * 0.3, height <= row, from > 0, to < middle.count - 1,
              !left[max(0, from - clear)...min(left.count - 1, to + clear)].contains(true) else { return }
        found.append((Double(top) + Double(from + to) / 2) / tall)
    }
    for index in middle.indices where middle[index] {
        if let from = start, index - last > 3 {
            close(from, last)
            start = index
        } else if start == nil {
            start = index
        }
        last = index
    }
    if let from = start { close(from, last) }
    return found
}
