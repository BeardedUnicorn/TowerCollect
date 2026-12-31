// What the capture says to the Mac agent (remote/agent) and the agent says back.
//
// The agent keeps a phone's companion app in step with the run by way of a database (remote/):
// this tool never touches the network itself. It connects to the agent's Unix socket and talks
// as it does to the dashboard, one JSON object to a line. Two kinds of thing go out:
//
//   - the run in plain figures (`RemoteStatus`), what it can choose between (`RemoteCatalog`),
//     the events that are news, and what became of each command;
//   - the dashboard's own frames (hello, status, panels, view, detail), for the agent's two
//     viewers: the phone's, whose frames go as they are (the app draws the views the terminal
//     does, from the same frames), and the agent's own screen in its terminal, whose frames go
//     inside {"type":"terminal","frame":…} and with the run's log besides.
//
// What comes back is the dashboard's requests ("ready", "show", "cmd"), a command carrying the
// id the phone gave it, and a request of the agent's screen saying so (`viewer: "terminal"`). The TypeScript copy of these shapes is remote/protocol/protocol.ts;
// `remoteProtocolVersion` goes up when a field changes its meaning.

import Foundation
import Synchronization

/// 2: the agent's own screen is a viewer of its own (`viewer: "terminal"`, `RemoteTerminalFrame`).
let remoteProtocolVersion = 2

/// Where the agent listens unless --remote names another place.
var defaultRemoteSocket: String { NSHomeDirectory() + "/Library/Application Support/towercollect/remote.sock" }

/// The first line: what this program is.
struct RemoteHello: Codable, Sendable, Equatable {
    var type = "remoteHello"
    var v = remoteProtocolVersion
    var pid: Int32
    /// "capture", "replay" or "browse".
    var mode: String
    var folder: String
    /// Which build of the tool it is (`ToolBuild`): the Mac app says it beside its own and the agent's.
    var version: String? = nil
    var commit: String? = nil
}

/// The run in hand, in plain figures. (The agent adds when it was last told.)
struct RemoteStatus: Codable, Sendable, Equatable {
    var v = remoteProtocolVersion
    var mode: String
    /// "starting", "capturing", "paused", "stopping" or "stopped".
    var state: String
    var folder: String
    /// Milliseconds since 1970, as the app counts time.
    var startedAt: Double? = nil
    var tier: Int? = nil
    var wave: Int? = nil
    var battle: Int
    var cashText: String? = nil
    var coinsText: String? = nil
    var coinsPerHour: Double? = nil
    var wavesPerHour: Double? = nil
    var gameSpeed: Double? = nil
    /// The fastest the battle in hand goes, once the game has said (`speedTopNow`; since 2026-12-27): with the
    /// speed perk it is no half (x6.1), and the apps' steppers end at it. Absent while it is not known.
    var gameSpeedTop: Double? = nil
    var autoRestart = false
    var cardPreset: String? = nil
    /// A card preset asked for during a battle: taken at the main menu before the next battle.
    var cardPresetNext: String? = nil
    /// The Workshop preset in use, and one asked for during a battle, taken as the card preset is.
    var workshopPreset: String? = nil
    var workshopPresetNext: String? = nil
    /// A battle asked for waits for the battle in hand to end (`startWaits`; since 2026-12-28): true while one
    /// does, and absent otherwise. The agent's queue hands nothing over in the place of one it did not give.
    var startNext: Bool? = nil
    /// The tab the Dissonant run in hand goes without ("on" when not known), or nil for a usual battle.
    var dissonant: String? = nil
    /// The wave that run is ended at (EndWave.swift; since 2026-12-30). Absent: it goes on until the tower falls.
    var endWave: Int? = nil
    var upgradePreset: String? = nil
    /// Why that upgrade preset, or none ("the card preset in use is Farm"), in the tool's own words; and how
    /// the setting of a preset's perks last went (since 2026-12-25).
    var upgradePresetWhy: String? = nil
    var perksSet: RemotePerksSet? = nil
    var gemsGained: Int? = nil
    /// What the battle in hand has earned so far: its coins as the game writes them
    /// ("544.82M") and as a number, and its cells.
    var coinsEarnedText: String? = nil
    var coinsEarned: Double? = nil
    var cellsEarned: Double? = nil
    var tournament = false
    /// In a tournament battle: its league ("Gold", from the game's export), the wave the heat next
    /// steps up at, how many conditions the heat has and the last change of them ("Knockback
    /// Resistance 50 → 55"), and the rank once the end box gives it.
    var league: String? = nil
    var heatNextWave: Int? = nil
    var heatConditions: Int? = nil
    var heatChange: String? = nil
    var rank: Int? = nil
    /// How much the battle is filmed: "full" or "lean" (Collection.swift), and why; and what was
    /// asked ("auto", "full" or "lean"), which the Every wave switch shows.
    var collect: String? = nil
    var collectWhy: String? = nil
    var collectAsked: String? = nil
    var recogniserFailing = false
    var relaunches = 0
    var quiet = 0
    /// Whether the tool drives the game: not under --no-stats, a replay or a browse.
    var driving = false
    /// What the run does in the game besides reading it, each switched from the phone
    /// (setCollect): takes the ad gem and floating gems, taps Demon Mode after Second Wind,
    /// buys upgrades.
    var gems = false
    var demon = false
    var buying = false
}

/// How the perks of an upgrade preset were last set at the main menu (`setPerks(of:)`): whose they were,
/// whether the bans and the ranking were all as asked after, and why not.
struct RemotePerksSet: Codable, Sendable, Equatable {
    var preset: String
    var done: Bool
    var why: String? = nil
    /// How many of the preset's bans and ranks the game has room for, as the PERKS box showed (since 2026-12-27;
    /// `PerkLoadout.banSlots`). Absent for a list the preset leaves out, and from a tool before that.
    var banSlots: Int? = nil
    var rankSlots: Int? = nil
}

/// The perks an upgrade preset is played with: those never offered, and the order Auto Pick takes them in.
/// (A list with each preset's name in it, not a table by name: the phones' database refuses some names as keys.)
struct RemotePerks: Codable, Sendable, Equatable {
    var preset: String
    var ban: [String] = []
    var rank: [String] = []
}

struct RemoteStatusLine: Codable, Sendable, Equatable {
    var type = "remoteStatus"
    var status: RemoteStatus
}

/// What a command may choose between, as far as the tool knows.
struct RemoteCatalog: Codable, Sendable, Equatable {
    var type = "catalog"
    var cardPresets: [String] = []
    var cardPreset: String? = nil
    /// The Workshop presets with levels kept, and the one in use (`GameExport.workshopPresetsSaved`).
    var workshopPresets: [String] = []
    var workshopPreset: String? = nil
    var upgradePresets: [String] = []
    /// The perks of each upgrade preset that says any, by the preset's name (since 2026-12-25). Here and not
    /// in the status: the names are long, and the status is sent with every wave.
    var upgradePresetPerks: [RemotePerks] = []
    var tier: Int? = nil
    /// The account's tournaments, from the game's export.
    var tournament: RemoteTournament? = nil
    /// Whether this build can enter a tournament from the main menu (`tournamentEntryKnown`).
    var tournamentEntry = tournamentEntryKnown
}

/// The account's tournaments as the game's export says them: its league and its highest, the
/// tournament now (its number, and whether a run has been entered in it), and the last results.
struct RemoteTournament: Codable, Sendable, Equatable {
    var league: String? = nil
    var highestLeague: String? = nil
    var number: Int? = nil
    var joined: Bool? = nil
    var results: [Result] = []

    struct Result: Codable, Sendable, Equatable {
        var number: Int
        /// When it was held ("2026-12-09T00:00:00.000Z").
        var date: String
        var league: String? = nil
        var wave: Int
        var rank: Int
    }
}

/// The leagues by the game's LeagueID, lowest first (TheTowerSDK: Copper to Mythic).
let tournamentLeagues = ["Copper", "Silver", "Gold", "Platinum", "Champion", "Legend", "Mythic"]
func leagueName(_ id: Int?) -> String? { id.flatMap { tournamentLeagues.indices.contains($0) ? tournamentLeagues[$0] : nil } }

/// An event that is news to a phone: a battle begun or ended, a tier picked, a preset changed.
struct RemoteEvent: Codable, Sendable, Equatable {
    var at: Double
    var kind: String
    var title: String
    var battle: Int? = nil
    var wave: Int? = nil
    var tier: Int? = nil
    /// Why, where the event has a reason the agent acts on: a `relaunched`'s "recognition" or "crash".
    var reason: String? = nil
    /// How long, in seconds, where it is of a stretch of time: the sleep a `slept` tells of.
    var seconds: Double? = nil
    /// What started a battle, for a `battleStarted`: "BATTLE", "RETRY", "Tournament", "Dissonant Run", or "seen" for one
    /// the capture only saw begin. The agent's queue goes by it (since 2026-12-24; until then it read it out of the title).
    var by: String? = nil
}

/// The tool's heartbeat, every `remoteBeatSeconds`: that the thread the link is on is going
/// (the line itself says that), and how long since the capture thread last showed it was
/// (`loopAge`, in seconds; left out where there is no capture thread to speak of: a replay, a
/// viewer of past runs, a capture not yet begun).
struct RemoteBeat: Codable, Sendable, Equatable {
    var type = "beat"
    var loopAge: Double? = nil
}

let remoteBeatSeconds: TimeInterval = 10

struct RemoteEventLine: Codable, Sendable, Equatable {
    var type = "event"
    var event: RemoteEvent
}

/// What became of a command: "accepted", "running", "done" or "failed", and why.
struct RemoteReply: Codable, Sendable, Equatable {
    var type = "reply"
    var id: String
    var state: String
    var message: String? = nil
}

/// A command's arguments, as the phone gave them.
struct RemoteArgs: Codable, Sendable, Equatable {
    var speed: Double? = nil
    var on: Bool? = nil
    var name: String? = nil
    /// setCollect: "gems", "demon" or "upgrades".
    var what: String? = nil
    var tier: Int? = nil
    /// startRun: a Dissonant run, and the tab to disable ("keep": as the game has it). Absent: a usual battle.
    var dissonant: String? = nil
    /// start: "battle", "dissonant" or "inHand" (what the battle asked for is), and with a battle
    /// in hand "next" (the asked one after it, the default) or "now" (it is ended first).
    var kind: String? = nil
    var when: String? = nil
    /// start a tournament: the most gems a ticket may cost when the free one is used (0 or absent: the free ticket only).
    var ticketGems: Int? = nil
    /// start: the upgrade preset the battle asked for is bought by and has its perks set from, or "auto" for the
    /// card preset's own (since 2026-12-27). Absent: as the run stands.
    var upgrades: String? = nil
    /// start of a Dissonant run: the wave it is ended at. setEndWave: the same for the run in hand, or absent for none
    /// (since 2026-12-30).
    var endWave: Int? = nil
}

/// A line from the agent: the dashboard's "ready", "show" and "cmd", a command with its id and
/// arguments when it is one of the phone's.
struct RemoteRequest: Codable, Sendable {
    var type: String
    var v: Int? = nil
    var name: String? = nil
    var show: DashShow? = nil
    var id: String? = nil
    var args: RemoteArgs? = nil
    /// With a command the capture thread is to do: the time (in milliseconds since 1970, by this
    /// Mac's clock) past which the agent has given it up. It is not done after that.
    var notAfter: Double? = nil
    /// Whose request it is: "terminal" for the agent's own screen; none is the phone's.
    var viewer: String? = nil
}

/// The agent's viewers: the phone's (Graphs, and the Live screen's frames), and the agent's own
/// screen in its terminal.
enum RemoteViewerName: Int, CaseIterable, Sendable {
    case phone = 0
    case terminal = 1

    /// Whose a request is, by its `viewer`.
    init(asked: String?) { self = asked == "terminal" ? .terminal : .phone }
}

/// A frame for the agent's own screen: the line the dashboard would be sent, inside.
struct RemoteTerminalFrame<Frame: Encodable>: Encodable {
    var type = "terminal"
    var frame: Frame
}

// MARK: - What the capture thread knows and the model does not

/// The perks of the presets that say any, as the apps are told them.
func remotePerks(of presets: [String: UpgradePreset]) -> [RemotePerks] {
    presets.keys.sorted().compactMap { name in presets[name]?.perks.map { RemotePerks(preset: name, ban: $0.ban, rank: $0.rank) } }
}

/// What the thread that works the game hands over for a phone to be told: the presets in use
/// and to choose from, and what the run was asked to do. The capture thread writes, the main
/// thread reads.
struct RemoteFacts: Sendable, Equatable {
    /// The fastest the battle in hand goes, where the game has said (`tellSpeedTop`).
    var gameSpeedTop: Double? = nil
    var cardPreset: String? = nil
    /// The card preset waiting for the main menu (`driver.nextCards`).
    var cardPresetNext: String? = nil
    var cardPresets: [String] = []
    var workshopPreset: String? = nil
    /// The Workshop preset waiting for the main menu (`driver.nextWorkshop`).
    var workshopPresetNext: String? = nil
    /// A battle asked for waits for the battle in hand to end (`tellStartNext`).
    var startNext = false
    var workshopPresets: [String] = []
    var upgradePreset: String? = nil
    var upgradePresetWhy: String? = nil
    var upgradePresets: [String] = []
    var upgradePresetPerks: [RemotePerks] = []
    /// The last setting of a preset's perks (`setPerks(of:)`).
    var perksSet: RemotePerksSet? = nil
    var autoRestart = false
    var tournament = false
    /// A tournament battle's league, heat and rank (`RemoteStatus`), and the account's tournaments (`RemoteCatalog`).
    var league: String? = nil
    var heatNextWave: Int? = nil
    var heatConditions: Int? = nil
    var heatChange: String? = nil
    var rank: Int? = nil
    var tournaments: RemoteTournament? = nil
    /// Full or lean collection for the battle in hand, and why (Collection.swift); and what was asked
    /// (auto, full or lean): the Every wave switch is on when full was asked, not when auto chose it.
    var collect: String? = nil
    var collectWhy: String? = nil
    var collectAsked: String? = nil
    var driving = false
    /// Which battle of the run is in hand (`driver.battles`).
    var battle = 1
    /// The tab the Dissonant run in hand goes without ("on" when it is not known), or nil for a usual battle.
    var dissonant: String? = nil
    /// The wave that run is ended at (`driver.endWave`).
    var endWave: Int? = nil
    /// Gems taken, Demon Mode tapped, upgrades bought: as the run was started, and as the phone has switched them since.
    var gems = false
    var demon = false
    var buying = false
}

let remoteFacts = Mutex(RemoteFacts())

/// The events a phone is told of, by their kind in events.jsonl.
let remoteEventKinds: Set<String> = ["battleStarted", "battleEnded", "tierPicked", "upgradePreset", "relaunched", "playerPause", "tournament", "tournamentRank", "cardPreset", "workshopPreset", "startCheck",
                                     "batteryLow", "tournamentHeld", "slept", "presetNotSet", "tierNotAsAsked", "battleNotStarted", "waitingForBattle", "endWaveNotDone"]

/// The least sleep of the Mac a phone is told of, in seconds: with the lid closed, the farm stands.
let sleepWorthTelling = 300.0

/// An event as a phone is told it, or nil for one that is not news to it. `title` is the wave
/// the driver was on ("Tier7-Wave743").
func remoteEvent(_ kind: String, _ fields: [String: Any], title: String?, at: Date = Date()) -> RemoteEvent? {
    guard remoteEventKinds.contains(kind) else { return nil }
    // (The checks before a run are news only where one found something: StartCheck.swift.)
    if kind == "startCheck", (fields["warnings"] as? [String] ?? []).isEmpty { return nil }
    let asleep = kind == "slept" ? (fields["seconds"] as? NSNumber)?.doubleValue ?? 0 : nil
    if let asleep = asleep, asleep < sleepWorthTelling { return nil }
    var said: String
    switch kind {
    case "battleStarted":
        // (What started it is the event's `by`: the title only says it, and nothing reads it there.)
        switch fields["by"] as? String {
        case "seen"?: said = "A new battle began"
        case "Tournament"?: said = "A tournament battle was started"
        case "Dissonant Run"?: said = "A Dissonant run was started"
        case let by?: said = "A battle was started by \(by)"
        case nil: said = "A battle was started"
        }
    case "battleEnded":
        let league = (fields["league"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        said = (league.map { "The \($0) League battle ended" } ?? "The battle ended") + ((fields["wave"] as? Int).map { " at wave \($0)" } ?? "")
        // (Ended for its end wave, nothing killed it. The box may say a wave more than the title did.)
        if let set = fields["endWave"] as? Int { said += ": it was to end at wave \(set)" }
        else if let by = fields["killedBy"] as? String, !by.isEmpty { said += ", killed by \(by)" }
        if let rank = fields["rank"] as? Int { said += ": rank \(rank)" }
    case "tournamentRank": said = (fields["rank"] as? Int).map { "The tournament rank is \($0)" } ?? "The tournament rank could not be read"
    case "tierPicked": said = "The main menu was set to Tier \((fields["tier"] as? Int).map(String.init) ?? "?")"
    case "upgradePreset":
        let to = fields["to"] as? String ?? ""
        said = to.isEmpty ? "No upgrade preset to buy by" : "Buying by upgrade preset \(to)"
    case "relaunched":
        let reason = fields["reason"] as? String
        said = reason == "recognition" ? "The capture was started again after text recognition stopped"
            : reason == "stalled" ? "The capture was started again after it stopped answering" : "The capture was started again after it stopped"
    case "playerPause": said = "The game was paused and set going again"
    case "startCheck":
        let first = (fields["warnings"] as? [String])?.first ?? ""
        said = first.split(separator: ":").first.map(String.init) ?? first
    case "batteryLow": said = "The Mac is on battery at \((fields["charge"] as? Int).map(String.init) ?? "?")%: plug it in, or text recognition may stop"
    case "tournamentHeld": said = "The tournament waits: the Mac is on battery at \((fields["charge"] as? Int).map(String.init) ?? "?")%. Plug it in"
    case "presetNotSet":
        said = "The \(fields["what"] as? String ?? "card") preset \(fields["preset"] as? String ?? "?") was not set, and the one in use stays"
        if let why = fields["why"] as? String, !why.isEmpty { said += ". \(why)" }
    case "slept": said = "The Mac slept for \(ageText(asleep ?? 0)), and the game stood still. With its lid closed it sleeps"
    case "tierNotAsAsked":
        said = "The battle is on Tier \((fields["tier"] as? Int).map(String.init) ?? "?"), not the Tier \((fields["asked"] as? Int).map(String.init) ?? "?") asked for"
    case "battleNotStarted":
        let why = fields["why"] as? String ?? ""
        said = "The next battle was not started" + (why.isEmpty ? "" : ": \(why)")
    case "waitingForBattle": said = "No battle is showing in the game: the capture waits for one"
    case "endWaveNotDone":
        said = "The Dissonant run could not be ended at wave \((fields["endWave"] as? Int).map(String.init) ?? "?"), and goes on"
    case "tournament": said = "The battle is a tournament's"
    case "cardPreset": said = "The card preset was changed" + ((fields["to"] as? String).map { " to \($0)" } ?? "")
    case "workshopPreset": said = "The Workshop preset was changed" + ((fields["to"] as? String).map { " to \($0)" } ?? "")
    default: said = kind
    }
    var tier: Int? = fields["tier"] as? Int, wave: Int? = fields["wave"] as? Int
    // "Tier7-Wave743": the tier and the wave the driver was on. Not for a battle's start: the driver is still on
    // the battle before it, and the agent's queue goes by the tier said (since 2026-12-24).
    if let title = title, kind != "battleStarted" {
        let numbers = title.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        if numbers.count == 2 {
            tier = tier ?? numbers[0]
            wave = wave ?? numbers[1]
        }
    }
    return RemoteEvent(at: (at.timeIntervalSince1970 * 1000).rounded(), kind: kind, title: said, battle: fields["battle"] as? Int, wave: wave, tier: tier,
                       reason: kind == "relaunched" ? fields["reason"] as? String : nil, seconds: asleep,
                       by: kind == "battleStarted" ? fields["by"] as? String : nil)
}

extension CaptureModel {
    /// The run in plain figures. `facts` is what the capture thread handed over.
    func remoteStatus(facts: RemoteFacts) -> RemoteStatus {
        let state: String
        switch status {
        case .starting: state = "starting"
        case .capturing: state = "capturing"
        case .paused: state = "paused"
        case .stopping: state = "stopping"
        case .stopped: state = "stopped"
        }
        var said = RemoteStatus(mode: browsing ? "browse" : replaying ? "replay" : "capture", state: state, folder: folder, battle: battle)
        said.startedAt = (startedAt.timeIntervalSince1970 * 1000).rounded()
        said.tier = latest?.tier
        said.wave = latest?.wave
        said.cashText = hud.cashText
        said.coinsText = hud.coinsText
        said.coinsPerHour = coinsPerHour.map { $0.rounded() }
        said.wavesPerHour = wavesPerHour.map { ($0 * 10).rounded() / 10 }
        said.gameSpeed = gameSpeed
        said.gameSpeedTop = facts.gameSpeedTop
        said.autoRestart = facts.autoRestart
        said.cardPreset = facts.cardPreset
        said.cardPresetNext = facts.cardPresetNext
        said.workshopPreset = facts.workshopPreset
        said.workshopPresetNext = facts.workshopPresetNext
        if facts.startNext, !replaying { said.startNext = true }
        said.dissonant = facts.dissonant
        said.endWave = facts.endWave
        // The battle in hand's own account, as the Battles page has it.
        if let summary = battles.indices.contains(battle - 1) ? battles[battle - 1] : battles.last {
            said.coinsEarnedText = summary.coins
            said.coinsEarned = summary.coinsAmount
            said.cellsEarned = summary.cellsAmount
        }
        said.upgradePreset = facts.upgradePreset
        said.upgradePresetWhy = facts.upgradePresetWhy
        said.perksSet = facts.perksSet
        said.gemsGained = replaying ? nil : gemsGained
        said.tournament = facts.tournament
        if facts.tournament {
            said.league = facts.league
            said.heatNextWave = facts.heatNextWave
            said.heatConditions = facts.heatConditions
            said.heatChange = facts.heatChange
            said.rank = facts.rank
        }
        if facts.driving, !replaying {
            said.collect = facts.collect
            said.collectWhy = facts.collectWhy
            said.collectAsked = facts.collectAsked
        }
        said.recogniserFailing = next.recogniserFailing
        said.relaunches = next.relaunches
        said.quiet = replaying ? 0 : quiet.level
        said.driving = facts.driving && !replaying
        said.gems = said.driving && facts.gems
        said.demon = said.driving && facts.demon
        said.buying = said.driving && facts.buying
        return said
    }
}

// MARK: - --history-json

/// One battle as the app is told it: the summary's own fields, its dates in milliseconds.
struct RemoteBattle: Codable, Sendable, Equatable {
    var id: Int
    var tier: Int
    var firstWave: Int
    var lastWave: Int
    var rows: Int
    var skipped: Int
    var began: Double
    var lastAt: Double
    var enemies: String? = nil
    var coins: String? = nil
    /// `coins` and `cells` as numbers: the game's notation is read here and nowhere else.
    var coinsValue: Double? = nil
    var cellsValue: Double? = nil
    var endedAt: Int? = nil
    var endedBy: String? = nil
    /// A tournament battle (absent for any other), its league and its rank.
    var tournament: Bool? = nil
    var league: String? = nil
    var rank: Int? = nil
    /// A Dissonant run: the tab it goes without ("Utility"). Absent for any other battle.
    var dissonant: String? = nil
    var gems: Int
    var upgradeLevels: Int
    var upgradeCost: Double
    var cells: String? = nil
    var coinsPerHourGame: String? = nil
    var cellsPerHourGame: String? = nil
    var gameTime: String? = nil
    var realTime: String? = nil
    /// The stretches with nothing recorded, each its start and its end, in milliseconds. Absent when there is none.
    var gaps: [[Double]]? = nil
    /// The card preset it was played with. Absent where nothing said.
    var cardPreset: String? = nil
    /// Its course, a point in every fifty waves and at the last pass: the wave, the coins earned by
    /// it, and the seconds it had run by the game's Real Time. Absent for a battle with no pass.
    /// (A fourth figure where the pass said it: the cells earned by the wave.)
    var course: [[Double]]? = nil
    /// The tower's health by the wave, a point in every fifty: the wave, the total (maximum) and the
    /// current health as last read there, and the least it was in those waves. Absent where none was read.
    var health: [[Double]]? = nil

    init(_ battle: BattleSummary) {
        id = battle.id
        tier = battle.tier
        firstWave = battle.firstWave
        lastWave = battle.lastWave
        rows = battle.rows
        skipped = battle.skipped
        began = (battle.began.timeIntervalSince1970 * 1000).rounded()
        lastAt = (battle.lastAt.timeIntervalSince1970 * 1000).rounded()
        enemies = battle.enemies
        coins = battle.coins
        coinsValue = battle.coinsAmount
        cellsValue = battle.cellsAmount
        endedAt = battle.endedAt
        endedBy = battle.endedBy
        if battle.tournament {
            tournament = true
            league = battle.league
            rank = battle.rank
        }
        dissonant = battle.dissonant
        gems = battle.gems
        upgradeLevels = battle.upgradeLevels
        upgradeCost = battle.upgradeCost
        cells = battle.cells
        coinsPerHourGame = battle.coinsPerHourGame
        cellsPerHourGame = battle.cellsPerHourGame
        gameTime = battle.gameTime
        realTime = battle.realTime
        if !battle.gaps.isEmpty {
            gaps = battle.gaps.map { [($0.from.timeIntervalSince1970 * 1000).rounded(), ($0.to.timeIntervalSince1970 * 1000).rounded()] }
        }
        cardPreset = battle.cardPreset
        // (A fourth figure, the cells, where the point has them: an app that reads three is as before.)
        if !battle.course.isEmpty { course = battle.course.map { [Double($0.wave), $0.coins, $0.seconds] + ($0.cells.map { [$0] } ?? []) } }
        if let points = battle.health { health = points.map { [Double($0.wave), $0.total, $0.current, $0.lowest] } }
    }
}

extension BattleSummary {
    /// A battle stopped as it began: one wave read of it and nothing earned. It is nothing to list.
    var isEmpty: Bool { rows <= 1 && (coinsAmount ?? 0) == 0 }
}

/// One run as the app is told it.
struct RemoteRun: Codable, Sendable, Equatable {
    var id: String
    var folders: [String]
    var started: Double
    var lastAt: Double
    var battles: [RemoteBattle]
    var restarts: Int
    var live: Bool

    init(_ run: RunSummary) {
        id = run.id
        folders = run.folders
        started = (run.started.timeIntervalSince1970 * 1000).rounded()
        lastAt = (run.lastAt.timeIntervalSince1970 * 1000).rounded()
        battles = run.battles.map(RemoteBattle.init)
        restarts = run.restarts
        live = run.live
    }
}

/// The runs as the app's history lists them: without the battles that are nothing to list, or the
/// runs that have no other. (One of the last few minutes may be a battle that has just begun.)
func runsToList(_ runs: [RunSummary], now: Date = Date()) -> [RunSummary] {
    runs.compactMap { run in
        var run = run
        run.battles.removeAll { $0.isEmpty && now.timeIntervalSince($0.lastAt) > unrecordedSeconds }
        return run.battles.isEmpty ? nil : run
    }
}

// MARK: - --catalog-json

/// What the game's latest export says that the phone and the Mac app choose by: the card presets
/// and the one in use, and the account's tournaments. The agent asks it when it starts, when the
/// Mac app opens, and now and then with no capture attached (a capture sends its own as it reads
/// the export), so the presets are there before any battle. With no export found, or one macOS
/// refuses this process (another app's data: the Mac app's Setup), it says which.
struct ExportCatalog: Encodable, Equatable {
    var found = false
    var refused = false
    var path: String? = nil
    var ageSeconds: Int? = nil
    var cardPresets: [String] = []
    var cardPreset: String? = nil
    var workshopPresets: [String] = []
    var workshopPreset: String? = nil
    var tournament: RemoteTournament? = nil
    /// Whether this build can enter a tournament from the main menu: the build's own, and no
    /// export's, so it is said without one too. (Until 2026-12-15 only a capture said it, and an
    /// agent started again with none since had Start refuse every tournament.)
    var tournamentEntry = tournamentEntryKnown
    var gameVersion: Int? = nil
    /// Whether a battle was on as the export was written, where it says: the agent tells the player
    /// of a tower that stands idle by it (since 2026-12-17).
    var roundActive: Bool? = nil
}

func exportCatalog(path: String?, now: Date = Date()) -> ExportCatalog {
    var said = ExportCatalog()
    guard let path = path else { return said }
    said.path = path
    guard let export = readGameExport(path) else {
        said.refused = exportReadRefused(path)
        return said
    }
    said.found = true
    said.ageSeconds = modifiedAt(path).map { max(0, Int(now.timeIntervalSince($0).rounded())) }
    said.cardPresets = export.cardPresetNames
    said.cardPreset = export.cardPreset
    said.workshopPresets = export.workshopPresetsSaved
    said.workshopPreset = export.workshopPreset
    said.tournament = export.tournaments
    said.gameVersion = export.gameVersion
    said.roundActive = export.roundActive
    return said
}

/// --catalog-json: `exportCatalog` of the export the tool would read, as one line of JSON.
func catalogJSON() -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var data = (try? encoder.encode(exportCatalog(path: findGameExport()))) ?? Data("{}".utf8)
    data.append(Data("\n".utf8))
    return data
}

/// --history-json: every run under a folder of runs, the oldest first, as one line of JSON.
@MainActor func historyJSON(under root: String) -> Data {
    let library = RunLibrary(root: root)
    library.readNow()
    return dashboardLine(runsToList(library.runs).map(RemoteRun.init))
}
