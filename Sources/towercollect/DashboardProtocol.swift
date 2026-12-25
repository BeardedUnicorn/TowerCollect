// What the capture says to the dashboard and the dashboard says back.
//
// The dashboard is a program of its own (dashboard/, in Go, on Bubble Tea). This tool starts it,
// leaves it the terminal, and talks to it over a socket: one JSON object to a line, both ways.
// Everything the dashboard draws is worked out here, from `CaptureModel`, and sent ready to
// draw: text with the name of its colour, tables with their columns, series for the charts. The
// dashboard decides only what fits its window. The apps' copy of these shapes is
// remote/protocol/protocol.ts; `dashboardProtocolVersion` goes up when a field changes its meaning.
// (The terminal dashboard these frames were first made for, a program in Go, went on 2026-12-14.)

import Foundation

// 2: p only pauses (the game too, unless --no-stats) and "resume" (u) carries on; p no longer toggles,
// so a dashboard without u must not be paired with this tool.
// 3: the strip of runs at the top (`DashStatus.runs`), a row picked in a table (`DashShow.pick`,
// `DashTable.focus`), another battle or run shown (`DashStatus.scope`, the battle and run
// commands, and the hello said again for another run), a chart by something other than waves.
let dashboardProtocolVersion = 3

/// A piece of text, the name of its colour (the dashboard's palette: "text", "muted", "rule",
/// "accent", "good", "warn", "bad", "elite", "fleet", and the enemy types in lower case), and
/// whether it is bold. No colour is the ordinary text colour.
struct DashSpan: Codable, Sendable, Equatable {
    var t: String
    var c: String? = nil
    var b: Bool? = nil
}

func span(_ text: String, _ colour: String? = nil, bold: Bool = false) -> DashSpan {
    DashSpan(t: text, c: colour, b: bold ? true : nil)
}

/// The name of an enemy type's colour.
func typeColour(_ name: String) -> String {
    switch name {
    case "Basic", "Fast", "Tank", "Ranged", "Boss", "Protector": return name.lowercased()
    // WAVE INFO names the elites singly and STATS in the plural.
    case "Vampire", "Scatter", "Ray", "Vampires", "Scatters", "Rays": return "elite"
    case "Saboteur", "Commander", "Overcharge": return "fleet"
    default: return "boss"
    }
}

struct DashColumn: Codable, Sendable, Equatable {
    var title: String
    var w: Int
    var right = false
    /// The colour of the column's title, when it has one of its own.
    var c: String? = nil
    /// The panel width under which the column is left out.
    var min: Int? = nil
}

struct DashRow: Codable, Sendable, Equatable {
    /// One cell to a column.
    var cells: [DashSpan]
    /// What follows the last column, as wide as it is.
    var tail: [DashSpan]? = nil
}

/// A table. The dashboard shows as many rows as it has room for: the first of them ("head") or
/// the last ("tail").
struct DashTable: Codable, Sendable, Equatable {
    var cols: [DashColumn]
    var rows: [DashRow]
    var keep = "head"
    /// The heading of what follows the last column.
    var tailTitle: String? = nil
    /// Said in place of the rows when there are none.
    var empty: String? = nil
    /// The row that must stay in sight (the one picked) where the rows are too many to show.
    var focus: Int? = nil
}

struct DashSeries: Codable, Sendable, Equatable {
    var name: String
    var c: String
    /// [wave, value] pairs.
    var pts: [[Double]]
}

struct DashBar: Codable, Sendable, Equatable {
    var name: String
    var c: String
    var cur: Double
    var base: Double
}

struct DashStripRow: Codable, Sendable, Equatable {
    var label: String
    /// One state to a wave, from the strip's first wave: 0 by glyph, 1 by vote, 2 incomplete,
    /// 3 no reading, 4 skipped: never shown by the game, or passed over by the tool.
    var states: [Int]
}

struct DashSectionRow: Codable, Sendable, Equatable {
    var label: String
    var value: String
    /// A figure in none of the forms the list writes: it was misread.
    var odd: Bool? = nil
}

struct DashSection: Codable, Sendable, Equatable {
    var name: String
    var rows: [DashSectionRow]
}

/// A card equipped: its template's id ("dmg", the name of its picture), its name and rarity
/// ("common", "rare", "epic"), its level of `max`, its value and effect at that level, and its
/// mastery's name when the mastery is unlocked.
struct DashCard: Codable, Sendable, Equatable {
    var id: String
    var name: String
    var rarity: String
    var level: Int
    var max: Int
    var value: String
    var effect: String
    var mastery: String? = nil
}

/// One piece of a view, drawn under the one before it. `k` says which:
///   text      one line of spans
///   chart     a line chart of `series` by wave, with the waves it covers written under it
///   table     a table
///   bars      a bar to an entry with a mark at its baseline (the mix view)
///   strip     a cell to a wave, by how it was read
///   sections  the whole STATS list, set out in columns and pages
///   cards     the cards equipped, a tile to each (`cards`)
///   row       `children` side by side: the first `first` cells wide, the second in the rest
///             (left out when the rest is under `minRest`)
struct DashBlock: Codable, Sendable, Equatable {
    var k: String
    var spans: [DashSpan]? = nil
    var title: String? = nil
    var series: [DashSeries]? = nil
    var from: Int? = nil
    var to: Int? = nil
    /// The chart's y axis: "auto", "percent" (whole numbers) or "hidden".
    var y: String? = nil
    var zero: Bool? = nil
    var table: DashTable? = nil
    var bars: [DashBar]? = nil
    var note: String? = nil
    var strip: [DashStripRow]? = nil
    var sections: [DashSection]? = nil
    var cards: [DashCard]? = nil
    var wave: Int? = nil
    var pass: Int? = nil
    var children: [DashBlock]? = nil
    var first: Int? = nil
    var minRest: Int? = nil
    /// What a chart's `from` and `to` count, when not waves: "battle".
    var x: String? = nil

    static func text(_ spans: [DashSpan]) -> DashBlock { DashBlock(k: "text", spans: spans) }
    static func line(_ text: String, _ colour: String? = "muted") -> DashBlock { DashBlock(k: "text", spans: [span(text, colour)]) }
}

// MARK: - To the dashboard

struct DashViewName: Codable, Sendable, Equatable {
    var id: Int
    var long: String
    var mid: String
    var short: String
    var inner: Int
    /// What the , and . keys step through in it: "page", "type", "section", or "pick" (a row
    /// of its table, which Enter opens).
    var steps: String? = nil
    /// The names of the view's own graphs, where it has several.
    var innerNames: [String]? = nil
}

struct DashGroupName: Codable, Sendable, Equatable {
    var long: String
    var short: String
    var views: [DashViewName]
}

/// The first thing said: what the run is, and the views there are.
struct DashHello: Codable, Sendable, Equatable {
    var type = "hello"
    var v = dashboardProtocolVersion
    var folder: String
    var replaying: Bool
    var motion: Bool
    var logLimit: Int
    var groups: [DashGroupName]
    var captureNames: [String]
}

struct DashFooter: Codable, Sendable, Equatable {
    var head: String
    var count: DashSpan
    /// Shown after the count, each only where the one before it was and there is room.
    var readers: String
    var learned: DashSpan? = nil
    var disputed: String? = nil
    var waiting: String? = nil
    var gems: String? = nil
}

/// The header, the footer, and what the dashboard needs to know of the run's state.
struct DashStatus: Codable, Sendable, Equatable {
    var type = "status"
    var title: String
    var mark: String
    var word: String
    var tone: String
    var facts: [String]
    var folder: String
    /// "starting", "capturing", "paused", "stopping" or "stopped".
    var state: String
    /// 0, or 1 and 2 as the capture goes longer without a new wave.
    var quiet: Int
    var hasWaves: Bool
    var hasStats: Bool
    /// The view shown until one is chosen.
    var defaultView: Int
    var wave: Int? = nil
    var incomplete: Int
    var learned: Int
    var footer: DashFooter
    /// The run and the battle everything sent is of ("" is the run being captured and its
    /// battle in hand). When it changes, the dashboard lets go of what it was sent before.
    var scope = ""
    /// Every run there is, oldest first, for the strip at the top of the screen.
    var runs: [DashRunTab] = []
}

/// One run in the strip at the top: its name, whether it is the one being shown, and whether it
/// is the one being captured.
struct DashRunTab: Codable, Sendable, Equatable {
    var name: String
    var shown: Bool
    var live: Bool
}

/// A run's name in the strip, from its folder's: "out/2026-12-05T12-13-20" is "12-05 12:13".
/// A folder named otherwise (--out) keeps its name.
func runName(_ folder: String) -> String {
    let name = folder.split(separator: "/").last.map(String.init) ?? ""
    let parts = name.split(separator: "T")
    guard parts.count == 2, parts[0].count == 10, parts[1].count == 8, parts[0].allSatisfy({ $0.isNumber || $0 == "-" }),
          parts[1].allSatisfy({ $0.isNumber || $0 == "-" }) else { return name.isEmpty ? "this run" : name }
    return parts[0].dropFirst(5) + " " + parts[1].prefix(5).replacingOccurrences(of: "-", with: ":")
}

struct DashChance: Codable, Sendable, Equatable {
    var name: String
    var text: String
    var lit: Bool
    var zero: Bool
}

struct DashFactLine: Codable, Sendable, Equatable {
    var label: String
    var facts: [DashSpan]
}

struct DashThisWave: Codable, Sendable, Equatable {
    var chances: [DashChance]
    var elites: String
    var fleets: String
    var boss: Bool
    var speed: String
    var speedLit: Bool
    var rate: String
    var rateLit: Bool
    var skips: String
    var active: String? = nil
    var lines: [DashFactLine]
}

struct DashTotalRow: Codable, Sendable, Equatable {
    var name: String
    var count: String
    var share: String
    var gain: String
    /// What each of the last waves added of it, oldest first.
    var spark: [Double]
}

struct DashTotals: Codable, Sendable, Equatable {
    var note: String
    /// No STATS reading yet.
    var none: Bool
    var total: String
    var gain: String
    var ratio: String
    var rows: [DashTotalRow]
    var others: String
    var report: String? = nil
}

struct DashEvent: Codable, Sendable, Equatable {
    var wave: Int? = nil
    var text: String
    /// True for what is said of every wave (`LogLine.routine`); left out otherwise.
    var routine: Bool? = nil
    /// "change", "warning", "problem", "note" or "game".
    var kind: String
}

/// The panels that are always there.
struct DashPanels: Codable, Sendable, Equatable {
    var type = "panels"
    var modeNote: String
    var notes: [String]
    var thisWave: DashThisWave
    var totals: DashTotals
    /// The newest first.
    var events: [DashEvent]
    var lastWaves: DashTable
}

/// What the dashboard asked to be shown, as far as this side has a say in it.
struct DashShow: Codable, Sendable, Equatable {
    var view = 0
    var capture = 0
    var infoType = 0
    var trendSection = 0
    /// How many waves back from the newest the wave table is of, or -1 for none.
    var detail = -1
    /// The row picked, in a view with rows to pick from (0 is the first).
    var pick = 0
    /// Counted up by the dashboard with each asking, so it knows which of them an answer is to.
    var seq = 0
    /// A range of the battle's waves to draw, in place of all of them (the Mac app's graphs,
    /// sliced): its first wave and its last. Absent for the whole battle. In an answer it is the
    /// range that was drawn: held to the battle's waves, at least `sliceLeastWaves` wide, and
    /// absent where the view is not one by wave (`DashView.slices`) or the range was the whole battle.
    var from: Int? = nil
    var to: Int? = nil
}

/// The fewest waves a slice of a battle is drawn over: fewer, and a graph is a point or two.
let sliceLeastWaves = 20

/// The view under the tabs. `show` is what it is of: the dashboard takes its numbers from here.
struct DashViewFrame: Codable, Sendable, Equatable {
    var type = "view"
    var show: DashShow
    var blocks: [DashBlock]
}

/// Every row of one wave's WAVE INFO table.
struct DashDetail: Codable, Sendable, Equatable {
    var type = "detail"
    var back: Int
    var head: [DashSpan]
    var table: DashTable
}

struct DashLogLine: Codable, Sendable, Equatable {
    var id: Int
    /// "wave", "vote", "learned", "warning", "problem" or "note".
    var kind: String
    var text: String
    /// True for what is said of every wave (`LogLine.routine`); left out otherwise.
    var routine: Bool? = nil
}

struct DashLog: Codable, Sendable, Equatable {
    var type = "log"
    var lines: [DashLogLine]
}

// MARK: - From the dashboard

/// A line from the dashboard: "ready" with its protocol version and size, "cmd" with the name
/// of what a key asked for ("stop", "pause", "resume", "replayPause", "replayEnd"; "battleBefore",
/// "battleAfter", "runBefore", "runAfter", "home"; and "open", with the `show` whose row is
/// picked), or "show".
struct DashRequest: Codable, Sendable {
    var type: String
    var v: Int? = nil
    var w: Int? = nil
    var h: Int? = nil
    var name: String? = nil
    var show: DashShow? = nil
}

/// A message as its line of JSON. The keys are in order, so the same message is the same bytes.
func dashboardLine<Message: Encodable>(_ message: Message) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return ((try? encoder.encode(message)) ?? Data("{}".utf8)) + Data("\n".utf8)
}
