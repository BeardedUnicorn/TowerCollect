// What the dashboard keeps beside the waves and their counts: the run's battles, the upgrades
// bought, the gems, the pauses, and what the driver will do next. All of it comes from
// events.jsonl (a capture hands each event over as it records it; a replay reads the file), so a
// run played back shows what the capture showed.

import Foundation

// MARK: - An event, as far as the dashboard counts it

/// A line of events.jsonl with its fields sorted by kind of value, so it can cross threads.
/// (`GameEvent` is the line of text the EVENTS panel shows for it, when it is news.)
struct EventFacts: Sendable {
    var kind: String
    var wave: Int?
    var at: Date?
    var numbers: [String: Double] = [:]
    var texts: [String: String] = [:]
    var flags: [String: Bool] = [:]
    /// The Battle Report rows of an event that carries the STATS list (ROUND STATS, read when a
    /// battle ends): the game's own account of the battle.
    var report: [String: String] = [:]

    init(kind: String, fields: [String: Any], at: Date? = nil) {
        self.kind = kind
        report = (fields["sections"] as? [String: [String: String]])?["Battle Report"] ?? [:]
        self.at = at ?? (fields["at"] as? String).flatMap { shotDate($0) ?? stampDate($0) }
        wave = fields["wave"] as? Int ?? titleWave(fields["title"] as? String)
        for (name, value) in fields {
            if let flag = value as? Bool, value is NSNumber, CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() { flags[name] = flag }
            else if let number = value as? NSNumber { numbers[name] = number.doubleValue }
            else if let text = value as? String { texts[name] = text }
        }
    }

    func int(_ name: String) -> Int? { numbers[name].map { Int($0) } }
}

// MARK: - Battles

/// One battle of the run, for the Battles page: a run made with --auto-restart has several.
struct BattleSummary: Sendable, Identifiable, Codable, Equatable {
    var id: Int
    var tier: Int
    var firstWave: Int
    var lastWave: Int
    /// Waves with a row, and wave numbers the game never showed (its Wave Skip card).
    var rows = 0
    var skipped = 0
    var began: Date
    var lastAt: Date
    /// The last total the STATS tab gave, and the coins earned, as written.
    var enemies: String? = nil
    var coins: String? = nil
    /// How it ended, when it has: the wave, and what killed the tower.
    var endedAt: Int? = nil
    var endedBy: String? = nil
    /// A tournament battle: its league as its end box named it ("Gold"), and its rank there.
    var tournament = false
    var league: String? = nil
    var rank: Int? = nil
    /// A Dissonant run: the upgrade tab it goes without ("Utility"). Nil for a usual battle, and
    /// for one no copy of the game's export has spoken of (`kindSaid` tells the two apart).
    var dissonant: String? = nil
    var kindSaid: Bool? = nil
    /// The copies of the game's export kept in this battle, the oldest first, by their paths: the
    /// Cards and Perks view reads the newest. Nil where none was.
    var exports: [String]? = nil
    var gems = 0
    var upgradeLevels = 0
    var upgradeCost = 0.0
    /// The game's own account of the battle (its Battle Report), as written: the cells, its
    /// per-hour figures (of game time), and how long the battle has run by the game's clock and
    /// by the wall's. `coins` above is of the same account when `figuresFrom` says so.
    var cells: String? = nil
    var coinsPerHourGame: String? = nil
    var cellsPerHourGame: String? = nil
    var gameTime: String? = nil
    var realTime: String? = nil
    /// Where those figures and the coins were last taken from. A better source is never
    /// overwritten by a worse one.
    var figuresFrom: FiguresFrom? = nil
    /// The stretches of the battle with nothing recorded: the Mac asleep, the game left paused, or
    /// the tool stopped and started again.
    var gaps: [Gap] = []
    /// The card preset it was played with ("Farm"), as the game's export, or the tool's choice of
    /// its upgrades by it, last said. Nil where nothing said.
    var cardPreset: String? = nil
    /// The battle's course: what it had earned, and how long it had run by the game's own clock,
    /// at the first pass through STATS in every `courseStep` waves, and at the last pass. It is
    /// what lets a battle in hand be set beside others where they stood at the same wave.
    var course: [CoursePoint] = []

    struct CoursePoint: Sendable, Codable, Equatable {
        var wave: Int
        /// Coins Earned and Real Time (in seconds), as the Battle Report had them at the wave.
        var coins: Double
        var seconds: Double
        /// Cells Earned, from the same report, where it said (a pass that did not, and a point
        /// kept before 2026-12-14, has none). It is what lets a battle's cells be set on the days
        /// they were earned: they come mostly late in a battle, and are not earned evenly.
        var cells: Double? = nil
    }

    /// A pass's Battle Report, made at `wave`, is put on the course. A pass that says no coins or
    /// no time, or comes out of order, is left out.
    mutating func chart(wave: Int, report: [String: String]) {
        guard let coins = report["Coins Earned"].flatMap(figureAmount), let seconds = report["Real Time"].flatMap(gameDuration), seconds > 0 else { return }
        chart(CoursePoint(wave: wave, coins: coins, seconds: seconds, cells: report["Cells Earned"].flatMap(figureAmount)))
    }

    mutating func chart(_ point: CoursePoint) {
        guard let last = course.last else { course = [point]; return }
        guard point.wave >= last.wave else { return }
        // Every point but the last is the first of its stretch of waves. The last may be only the
        // newest pass of a stretch that has its first already: the next pass takes its place.
        let newestOnly = course.count >= 2 && course[course.count - 2].wave / courseStep == last.wave / courseStep
        if newestOnly || point.wave == last.wave { course[course.count - 1] = point } else { course.append(point) }
    }

    /// The tower's health by the wave: a point for every `courseStep` waves, off the folder's
    /// health.csv (`healthByWave`). Nil where the file says nothing of it, and for the battle in hand.
    var health: [HealthPoint]? = nil

    /// The health bar over one stretch of waves, at the last of them it was read in.
    struct HealthPoint: Sendable, Codable, Equatable {
        var wave: Int
        /// The maximum and the current health as last read in the stretch. Current is mostly some
        /// sixteen times the maximum (Recovery Packages heal past it).
        var total: Double
        var current: Double
        /// The least the current health was read as in the stretch.
        var lowest: Double
    }

    /// A reading of the bar (or a later part's point) is put on the battle's health by the wave. One
    /// of an earlier stretch than the last is out of order, and left out.
    mutating func health(at point: HealthPoint) {
        guard let last = health?.last else { health = [point]; return }
        if point.wave / courseStep == last.wave / courseStep {
            health![health!.count - 1] = HealthPoint(wave: max(point.wave, last.wave), total: point.total, current: point.current, lowest: min(point.lowest, last.lowest))
        } else if point.wave > last.wave {
            health!.append(point)
        }
    }

    struct Gap: Sendable, Codable, Equatable {
        var from: Date
        var to: Date
    }

    var seconds: Double { max(0, lastAt.timeIntervalSince(began)) }

    /// The battle was recorded up to `at`: what went by since it last was is a gap, when it is a long time.
    mutating func recorded(at: Date) {
        if at.timeIntervalSince(lastAt) > unrecordedSeconds { gaps.append(Gap(from: lastAt, to: at)) }
        lastAt = max(lastAt, at)
    }

    /// The Battle Report's rows are taken. ROUND STATS is the last word: nothing read after it
    /// takes its place. Before it the newest reading stands, and since a battle's coins only
    /// rise, a row read beside a count is newer than a pass when its coins are no fewer.
    mutating func take(report: [String: String], from source: FiguresFrom) {
        guard source == .roundStats || figuresFrom != .roundStats else { return }
        func said(_ name: String) -> String? { report[name].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : reportFigure(name, $0) } }
        if source == .rows, let have = coinsAmount, let given = said("Coins Earned").flatMap(figureAmount), given < have { return }
        guard said("Coins Earned") != nil || said("Cells Earned") != nil || said("Real Time") != nil else { return }
        coins = said("Coins Earned") ?? coins
        cells = said("Cells Earned") ?? cells
        coinsPerHourGame = said("Coins Per Hour") ?? coinsPerHourGame
        cellsPerHourGame = said("Cells Per Hour") ?? cellsPerHourGame
        gameTime = said("Game Time") ?? gameTime
        realTime = said("Real Time") ?? realTime
        figuresFrom = max(figuresFrom ?? .rows, source)
    }

    /// An event of the battle, counted: what it bought, the gems it gained, how it ended, and
    /// the game's account of it.
    mutating func take(_ facts: EventFacts) {
        switch facts.kind {
        case "upgradeBought":
            guard facts.texts["stat"] != nil else { return }
            upgradeLevels += facts.int("levels") ?? 0
            upgradeCost += facts.numbers["cost"] ?? 0
        case "adGems", "floatingGem":
            if facts.flags["found"] != false { gems += Tallies.gemsGained(facts) }
        case "battleEnded":
            endedAt = facts.int("wave") ?? lastWave
            endedBy = facts.texts["killedBy"].flatMap { $0.isEmpty ? nil : $0 } ?? facts.texts["by"]
            if let league = facts.texts["league"], !league.isEmpty { (tournament, self.league) = (true, league) }
            if let rank = facts.int("rank") { (tournament, self.rank) = (true, rank) }
        case "tournament":
            // Said at the set-up's first look, before the tournament's first wave: the battle in hand is then
            // still the one before it, which has ended. (Its farm was told as a tournament in History. The
            // tournament's own waves say it of it.)
            if endedAt == nil { tournament = true }
        case "tournamentRank":
            if let rank = facts.int("rank") { self.rank = rank }
        case "exportSaved":
            // The game's export, copied in this battle, says whether it is a Dissonant run. The
            // first word stands: a copy made as the next battle starts comes before that
            // battle's first wave, and is not of this one. Nor is this battle's own start copy,
            // when the export was written before it began (`startCopyIsFromBefore`).
            guard kindSaid != true, !startCopyIsFromBefore(facts) else { return }
            if let tab = facts.texts["dissonant"] { (dissonant, kindSaid) = (tab, true) }
            else if facts.flags["dissonant"] == false { (dissonant, kindSaid) = (nil, true) }
        case "roundStats":
            // The game's account of the battle that has just ended: the last word on its coins.
            take(report: facts.report, from: .roundStats)
        default:
            break
        }
    }

    /// Whether a copy of the export is this battle's start copy of an export written before the
    /// battle began: what it says is of the main menu or of the battle before. The game writes no
    /// export as a battle starts, and the copy's line comes after the battle's first row, so it
    /// was this battle's first word: the Dissonant run of 2026-12-19 13:19 (Attack, Tier 6, eight
    /// hours) was listed as a usual battle on a start copy 211 s old that said "dissonant": false,
    /// with a hundred copies after it that said Attack. Only for a battle seen from its start: one
    /// met part way began before its first row, and an export from before that row is its own.
    func startCopyIsFromBefore(_ facts: EventFacts) -> Bool {
        guard facts.texts["why"] == "start", firstWave <= 10, let at = facts.at, let age = facts.numbers["ageSeconds"] else { return false }
        return at.addingTimeInterval(-age) < began
    }

    /// The wave the battle got to: where it ended, or the last wave read.
    var waveReached: Int { max(endedAt ?? 0, lastWave) }
    var coinsAmount: Double? { coins.flatMap(figureAmount) }
    var cellsAmount: Double? { cells.flatMap(figureAmount) }
    var enemiesAmount: Double? { enemies.flatMap { figureAmount($0.replacingOccurrences(of: ",", with: "")) } }
    /// How long the battle ran: by the game's own Real Time when it gave one (which counts the
    /// part before the tool joined it, as its coins do), else from the first row to the last.
    var ranSeconds: Double { realTime.flatMap(gameDuration) ?? seconds }
    /// The waves that time was spent on: all the battle reached by the game's clock, and only
    /// the ones between the first row and the last by the wall's.
    var ranWaves: Int { realTime.flatMap(gameDuration) != nil ? waveReached : max(0, lastWave - firstWave) }
    /// Coins and cells an hour of real time. Under a minute gives no rate.
    var coinsPerHour: Double? { ranSeconds >= 60 ? coinsAmount.map { $0 / ranSeconds * 3600 } : nil }
    var cellsPerHour: Double? { ranSeconds >= 60 ? cellsAmount.map { $0 / ranSeconds * 3600 } : nil }
}

/// The longest a battle goes without a row and is still being recorded: its waves take seconds, and
/// the tool is away from them for a minute or two at most.
let unrecordedSeconds = 300.0
/// How many waves apart the points of a battle's course are kept (`BattleSummary.course`).
let courseStep = 50

/// A figure of the Battle Report as the game writes it, where what was read can only be one:
/// "530.26k" is 530.26K, "2.19฿" is 2.19B, "6h14m 32s" wants its space, and a time that is a bare
/// "335" is 33s, its letter read as a digit. Anything else is left as it was read.
func reportFigure(_ name: String, _ text: String) -> String {
    let compact = FigureFormat.compact(text)
    // (No time is written without its unit.)
    if name.hasSuffix(" Time"), let m = firstMatch(#"^(\d{1,2})5$"#, in: compact), let seconds = Int(m[1]), seconds < 60 { return "\(seconds)s" }
    if let format = FigureFormat.of(compact) { return format == .time ? FigureFormat.spaced(compact) : text }
    if let mended = mendFigureCertain(text) { return mended.text }
    // The game has no suffix in a small k.
    if compact.hasSuffix("k"), isWrittenFigure(compact.dropLast() + "K") { return compact.dropLast() + "K" }
    return text
}

/// Where a battle's coins, cells and times came from, the least sure first: the Coins Earned row
/// read beside a wave's count, a pass through the whole STATS list, and ROUND STATS, the game's
/// account when the battle has ended.
enum FiguresFrom: Int, Sendable, Comparable, Codable {
    case rows, sweep, roundStats
    static func < (a: FiguresFrom, b: FiguresFrom) -> Bool { a.rawValue < b.rawValue }
}

/// A time as the Battle Report writes one ("4h 24m 53s", "20m 46s", "1d 2h 3m 4s"), in seconds.
func gameDuration(_ text: String) -> Double? {
    var seconds = 0.0, parts = 0
    for part in text.split(separator: " ") {
        guard let unit = part.last, let amount = Double(part.dropLast()) else { return nil }
        switch unit {
        case "d": seconds += amount * 86400
        case "h": seconds += amount * 3600
        case "m": seconds += amount * 60
        case "s": seconds += amount
        default: return nil
        }
        parts += 1
    }
    return parts > 0 ? seconds : nil
}

// MARK: - A run's totals

/// A run in figures, from its battles: what the Run totals view and the list of every run say.
/// Coins and cells are had only for the battles whose figures were read, so each total says how
/// many battles it is of.
struct RunTotals: Sendable {
    var battles = 0
    var tiers: [Int] = []
    /// Rows written, waves the battles got to (summed), and wave numbers the game never showed.
    var wavesRead = 0
    var wavesReached = 0
    var skipped = 0
    var seconds = 0.0
    var coins = 0.0
    var coinsBattles = 0
    var cells = 0.0
    var cellsBattles = 0
    var gems = 0
    var upgradeLevels = 0
    var upgradeCost = 0.0
    var enemies = 0.0
    var enemiesBattles = 0
    /// Per hour of real time, over the battles that have the figure.
    var coinsPerHour: Double? = nil
    var cellsPerHour: Double? = nil
    var wavesPerHour: Double? = nil
    /// The best battle by each measure: its number in the run and the figure.
    var bestWave: (battle: Int, value: Double)? = nil
    var bestCoins: (battle: Int, value: Double)? = nil
    var bestCoinsPerHour: (battle: Int, value: Double)? = nil
    var bestCells: (battle: Int, value: Double)? = nil
    var longest: (battle: Int, value: Double)? = nil
    var bestEnemies: (battle: Int, value: Double)? = nil

    init(of list: [BattleSummary]) {
        battles = list.count
        var coinSeconds = 0.0, cellSeconds = 0.0, waveSeconds = 0.0, timedWaves = 0
        func better(_ best: inout (battle: Int, value: Double)?, _ battle: Int, _ value: Double?) {
            guard let value = value, value > (best?.value ?? -.infinity) else { return }
            best = (battle, value)
        }
        for battle in list {
            if !tiers.contains(battle.tier) { tiers.append(battle.tier) }
            wavesRead += battle.rows
            wavesReached += battle.waveReached
            skipped += battle.skipped
            seconds += battle.ranSeconds
            gems += battle.gems
            upgradeLevels += battle.upgradeLevels
            upgradeCost += battle.upgradeCost
            if let amount = battle.coinsAmount {
                coins += amount
                coinsBattles += 1
                coinSeconds += battle.ranSeconds
            }
            if let amount = battle.cellsAmount {
                cells += amount
                cellsBattles += 1
                cellSeconds += battle.ranSeconds
            }
            if let amount = battle.enemiesAmount {
                enemies += amount
                enemiesBattles += 1
            }
            if battle.ranWaves > 0, battle.ranSeconds >= 60 {
                timedWaves += battle.ranWaves
                waveSeconds += battle.ranSeconds
            }
            better(&bestWave, battle.id, Double(battle.waveReached))
            better(&bestCoins, battle.id, battle.coinsAmount)
            better(&bestCoinsPerHour, battle.id, battle.coinsPerHour)
            better(&bestCells, battle.id, battle.cellsAmount)
            better(&longest, battle.id, battle.ranSeconds)
            better(&bestEnemies, battle.id, battle.enemiesAmount)
        }
        if coinSeconds >= 60 { coinsPerHour = coins / coinSeconds * 3600 }
        if cellSeconds >= 60 { cellsPerHour = cells / cellSeconds * 3600 }
        if waveSeconds >= 60 { wavesPerHour = Double(timedWaves) / waveSeconds * 3600 }
    }

    /// A total with how many of the run's battles it is of, when that is not all of them:
    /// "1.20B (4 of 5 battles)".
    func covered(_ text: String, _ have: Int) -> String {
        have == battles || battles < 2 ? text : "\(text) (\(have) of \(battles) battles)"
    }
}

// MARK: - Upgrades

/// What the run has bought of one upgrade.
struct UpgradeRow: Sendable, Identifiable {
    var id: String { stat }
    var stat: String
    var levels = 0
    var cost = 0.0
    /// The level it stands at after the last purchase, and the wave of that purchase.
    var level: Int? = nil
    var wave: Int? = nil
    /// What the last visit said of it when it bought fewer than planned.
    var note: String? = nil
}

/// The in-run upgrades as the run has gone (--upgrades).
struct UpgradeTally: Sendable {
    var preset: String? = nil
    var presetWhy: String? = nil
    var cardPreset: String? = nil
    /// Each upgrade bought, in the order of its first purchase.
    var rows: [UpgradeRow] = []
    var visits = 0
    var levels = 0
    var cost = 0.0
    /// The cash the panel showed after the last purchase, and at which wave.
    var cash: Double? = nil
    var cashWave: Int? = nil
    /// The entry the preset's list stopped at for want of cash.
    var waiting: String? = nil
    /// The last visits, newest last: the wave, the levels, the cost, the seconds.
    var recent: [(wave: Int?, levels: Int, cost: Double, seconds: Double, why: String)] = []

    var isEmpty: Bool { preset == nil && presetWhy == nil && visits == 0 && rows.isEmpty }
}

// MARK: - Gems

struct GemTally: Sendable {
    /// Looks made for the ad gem, and how many found one to claim.
    var looks = 0
    var adClaims = 0
    var adGems = 0
    /// Floating gems tapped, and looks that found none.
    var floatingTaken = 0
    var floatingGems = 0
    var floatingMisses = 0
    /// The last gains, newest last.
    var recent: [(wave: Int?, at: Date?, text: String)] = []
}

// MARK: - Pauses

/// The time the tool held the game paused, by what it was paused for.
struct PauseTally: Sendable {
    var sweeps = 0
    var sweepSeconds = 0.0
    var visits = 0
    var visitSeconds = 0.0
    var seconds: Double { sweepSeconds + visitSeconds }
}

// MARK: - What comes next

/// What the driver will do next and when, and what it knows that no event carries: the cash the
/// game's export last gave, the folder's size, the disk's room. The capture thread hands a new
/// one over when anything in it has changed.
struct NextDue: Sendable, Equatable {
    /// The wave the next sweep of the whole STATS list falls due at.
    var sweepWave: Int? = nil
    var adGemAt: Date? = nil
    var exportAt: Date? = nil
    /// The cash the game's export gave, and when it was written.
    var exportCash: Double? = nil
    var exportWrittenAt: Date? = nil
    /// Megabytes the run's folder holds, and gigabytes free on its disk.
    var folderMB: Double? = nil
    var freeGB: Double? = nil
    var recogniserFailing = false
    var relaunches = 0
}

// MARK: - What is counted from the events

/// The upgrades bought, the gems gained and the time the game was held paused, counted from the
/// events: once for the whole run and once for each battle of it.
struct Tallies: Sendable {
    var upgrades = UpgradeTally()
    var gemLog = GemTally()
    var pauses = PauseTally()
    /// The game's own count of the waves its Wave Skip card skipped, as the last sweep read it.
    var gameSkipped: String? = nil

    mutating func take(_ facts: EventFacts) {
        switch facts.kind {
        case "upgradePreset":
            upgrades.preset = facts.texts["to"].flatMap { $0.isEmpty ? nil : $0 }
            upgrades.presetWhy = facts.texts["why"]
            upgrades.cardPreset = facts.texts["cardPreset"].flatMap { $0.isEmpty ? nil : $0 }
        case "upgradeBought":
            guard let stat = facts.texts["stat"] else { return }
            let levels = facts.int("levels") ?? 0, cost = facts.numbers["cost"] ?? 0
            let index: Int
            if let found = upgrades.rows.firstIndex(where: { $0.stat == stat }) {
                index = found
            } else {
                upgrades.rows.append(UpgradeRow(stat: stat))
                index = upgrades.rows.count - 1
            }
            upgrades.rows[index].levels += levels
            upgrades.rows[index].cost += cost
            if let level = facts.int("level") { upgrades.rows[index].level = level }
            upgrades.rows[index].wave = facts.wave ?? upgrades.rows[index].wave
            upgrades.rows[index].note = facts.texts["note"]
            upgrades.levels += levels
            upgrades.cost += cost
            if let cash = facts.numbers["cashAfter"] {
                upgrades.cash = cash
                upgrades.cashWave = facts.wave
            }
        case "upgradeVisit":
            upgrades.visits += 1
            if let preset = facts.texts["preset"], !preset.isEmpty { upgrades.preset = preset }
            if let card = facts.texts["cardPreset"], !card.isEmpty { upgrades.cardPreset = card }
            upgrades.waiting = facts.texts["waiting"].flatMap { $0.isEmpty ? nil : $0 }
            let seconds = facts.numbers["seconds"] ?? 0
            upgrades.recent.append((facts.wave, facts.int("levels") ?? 0, facts.numbers["cost"] ?? 0, seconds, facts.texts["why"] ?? ""))
            if upgrades.recent.count > 40 { upgrades.recent.removeFirst(upgrades.recent.count - 40) }
            if facts.flags["paused"] == true {
                pauses.visits += 1
                // The part the game stood still for (`pausedSeconds`); a run made before that
                // was recorded gives the whole visit.
                pauses.visitSeconds += facts.numbers["pausedSeconds"] ?? seconds
            }
        case "upgradeCheck":
            // A look at the cash by the preset's everyWaves that found nothing to buy: no visit.
            upgrades.waiting = facts.texts["waiting"].flatMap { $0.isEmpty ? nil : $0 }
            if let cash = facts.numbers["cash"] {
                upgrades.cash = cash
                upgrades.cashWave = facts.wave
            }
        case "statsSweep":
            if facts.flags["paused"] == true {
                pauses.sweeps += 1
                pauses.sweepSeconds += facts.numbers["pausedSeconds"] ?? facts.numbers["seconds"] ?? 0
            }
            if let skipped = facts.texts["wavesSkipped"] { gameSkipped = skipped }
        case "gemLook":
            gemLog.looks += 1
        case "adGems":
            gemLog.looks += 1
            let gained = Tallies.gemsGained(facts)
            if (facts.int("claimed") ?? 0) > 0 || gained > 0 {
                gemLog.adClaims += max(1, facts.int("claimed") ?? 1)
                gemLog.adGems += gained
                noteGems(gained, facts, "ad gem")
            }
        case "floatingGem":
            if facts.flags["found"] == false {
                gemLog.floatingMisses += 1
            } else {
                let gained = Tallies.gemsGained(facts)
                gemLog.floatingTaken += 1
                gemLog.floatingGems += gained
                noteGems(gained, facts, "floating gem")
            }
        default:
            break
        }
    }

    static func gemsGained(_ facts: EventFacts) -> Int {
        gemsPaid(facts.kind, claimed: facts.int("claimed"), before: facts.int("gemsBefore"), after: facts.int("gemsAfter")) ?? 0
    }

    private mutating func noteGems(_ gained: Int, _ facts: EventFacts, _ what: String) {
        gemLog.recent.append((facts.wave, facts.at, (gained > 0 ? "+\(gained) " : "") + what + (facts.int("gemsAfter").map { " (\($0) now)" } ?? "")))
        if gemLog.recent.count > 40 { gemLog.recent.removeFirst(gemLog.recent.count - 40) }
    }
}

// MARK: - The model's part

extension CaptureModel {
    /// An event of the run, counted. (What the EVENTS panel says of it is `record(_: GameEvent)`.)
    func take(_ facts: EventFacts) {
        precondition(lens == nil, "nothing is counted while an earlier battle is being shown")
        // The run's own count, and the battle in hand's.
        runTallies.take(facts)
        battleTallies[battleTallies.count - 1].take(facts)
        // (Of this start of the tool's own: not one the run's earlier folders saw, played in before
        // its first wave. Taken for its own, every start after a crash began another battle.)
        if facts.kind == "battleStarted", !replaying, waves.isEmpty || beforeFirstWave != nil { sawBattleStart = true }
        if !battles.isEmpty { battles[battles.count - 1].take(facts) }
        if facts.kind == "exportSaved", let path = facts.texts["path"] ?? facts.texts["file"].map({ folder.isEmpty ? $0 : "\(folder)/\($0)" }) {
            // A copy taken as a battle starts comes before that battle's first wave: it waits for
            // the wave, which says whether it is of a new battle or of the one carried on. So does
            // any copy but the end's once the battle in hand has ended (a rewrite in the next
            // battle's set-up is of the next battle).
            if aheadOfNextBattle(facts) { exportsAhead.append(path) }
            else { battles[battles.count - 1].exports = (battles[battles.count - 1].exports ?? []) + [path] }
        }
        // The card preset in use, as an export or the choice of upgrades says it: the newest word
        // stands. The game changes it only between battles, so a word once a battle has ended is
        // the next battle's.
        if ["exportSaved", "gameExport", "upgradePreset"].contains(facts.kind), let cards = facts.texts["cardPreset"], !cards.isEmpty {
            if battles.isEmpty || facts.texts["why"] == "start" || battles[battles.count - 1].endedAt != nil { cardsAhead = cards }
            else { battles[battles.count - 1].cardPreset = cards }
        }
        if facts.kind == "relaunched" { relaunches = max(relaunches, facts.int("count") ?? 0) }
    }

    /// Whether an export copy waits for the next first wave: a start copy, any copy with no battle
    /// yet, and any but the end's once the battle in hand has ended.
    private func aheadOfNextBattle(_ facts: EventFacts) -> Bool {
        let why = facts.texts["why"]
        return why == "start" || battles.isEmpty || (battles[battles.count - 1].endedAt != nil && why != "end")
    }

    /// A wave has been recorded (or given again with its count): the battle it is of takes it.
    func noteBattle(_ wave: WaveRecord, fresh: Bool) {
        if fresh || battles.isEmpty {
            battles.append(BattleSummary(id: battles.count + 1, tier: wave.tier, firstWave: wave.wave, lastWave: wave.wave, began: wave.at, lastAt: wave.at))
        }
        let index = battles.count - 1
        if !exportsAhead.isEmpty {
            battles[index].exports = (battles[index].exports ?? []) + exportsAhead
            exportsAhead = []
        }
        if let cards = cardsAhead {
            battles[index].cardPreset = cards
            cardsAhead = nil
        }
        battles[index].lastWave = max(battles[index].lastWave, wave.wave)
        if wave.tournament { battles[index].tournament = true }
        battles[index].recorded(at: wave.at)
        battles[index].rows = waves.count
        battles[index].skipped = waves.reduce(0) { $0 + ($1.skippedBefore ?? 0) }
    }

    /// A count has been recorded: the battle keeps its newest total and coins.
    func noteBattle(_ reading: StatsRecord) {
        guard !battles.isEmpty, reading.complete else { return }
        if let total = reading.shown("Total Enemies") { battles[battles.count - 1].enemies = total }
        if let coins = reading.more.first(where: { $0.key.hasSuffix("/Coins Earned") })?.value {
            battles[battles.count - 1].take(report: ["Coins Earned": coins], from: .rows)
        }
    }

    /// A pass through the whole list has been recorded: the battle takes its Battle Report.
    func noteBattle(_ sweep: SweepRecord) {
        guard !battles.isEmpty, let rows = sweep.sections.first(where: { $0.name == "Battle Report" })?.rows else { return }
        let report = Dictionary(rows.map { ($0.label, $0.value) }) { first, _ in first }
        battles[battles.count - 1].take(report: report, from: .sweep)
        if let wave = sweep.wave { battles[battles.count - 1].chart(wave: wave, report: report) }
    }

    /// The run so far in figures.
    var totals: RunTotals { RunTotals(of: battles) }

    // MARK: Rates

    /// The battle's waves over the last `window` seconds of it: the first and the last, when
    /// they are far enough apart to take a rate from.
    private func recentSpan(_ window: TimeInterval) -> (first: WaveRecord, last: WaveRecord)? {
        guard let last = waves.last else { return nil }
        guard let first = waves.first(where: { last.at.timeIntervalSince($0.at) <= window }), last.at.timeIntervalSince(first.at) >= 30,
              last.wave > first.wave else { return nil }
        return (first, last)
    }

    /// Waves an hour of real time, over the last ten minutes.
    var wavesPerHour: Double? {
        recentSpan(600).map { Double($0.last.wave - $0.first.wave) / $0.last.at.timeIntervalSince($0.first.at) * 3600 }
    }

    /// The row every count carries the battle's coins in, when the run kept one.
    var coinsKey: String? { moreKeys.first { $0.hasSuffix("/Coins Earned") } }

    /// Coins an hour of real time, from the coins read with each count, over the last ten
    /// minutes. The game's own figure (Coins Per Hour, on a sweep) is per hour of game time.
    var coinsPerHour: Double? {
        guard let key = coinsKey, let span = recentSpan(600) else { return nil }
        let series = moreSeries(key).filter { $0.wave >= span.first.wave && $0.wave <= span.last.wave }
        guard let first = series.first, let last = series.last, last.wave > first.wave, last.value >= first.value,
              let began = waves.last(where: { $0.wave <= first.wave })?.at, let ended = waves.last(where: { $0.wave <= last.wave })?.at,
              ended.timeIntervalSince(began) >= 30 else { return nil }
        return (last.value - first.value) / ended.timeIntervalSince(began) * 3600
    }

    /// The share of the run the tool has held the game paused; or, an earlier battle being shown, of that
    /// battle (whose pauses `pauses` then are).
    var pausedShare: Double? {
        if !showsBattleInHand {
            let ran = shownIndex < battles.count ? battles[shownIndex].seconds : 0
            return ran > 60 && pauses.seconds > 0 ? min(1, pauses.seconds / ran) : nil
        }
        let ran = replaying ? (waves.last.map { $0.at.timeIntervalSince(battles.first?.began ?? $0.at) } ?? 0) : now.timeIntervalSince(startedAt)
        return ran > 60 && pauses.seconds > 0 ? pauses.seconds / ran : nil
    }

    /// Wave numbers of this battle the game never showed, by the rows.
    var skippedThisBattle: Int { waves.reduce(0) { $0 + ($1.skippedBefore ?? 0) } }
    /// Wave numbers that went by while the tool was away from the title: skipped, or played unseen.
    var unseenThisBattle: Int { waves.reduce(0) { $0 + ($1.unseenBefore ?? 0) } }
    /// Waves of this battle the tool passed over (`WavePass`).
    var passedOverThisBattle: Int { waves.reduce(0) { $0 + ($1.passedOver ?? 0) } }

    /// Waves of this battle the game showed that have no row: a gap between two rows beyond
    /// what the later one says the title jumped and the earlier one that the tool passed over. Only rows that say are counted (a run made
    /// before they did cannot tell a skipped wave from a lost one).
    var unreadThisBattle: Int {
        zip(waves, waves.dropFirst()).reduce(0) { sum, pair in
            guard let skipped = pair.1.skippedBefore, pair.1.wave > pair.0.wave else { return sum }
            return sum + max(0, pair.1.wave - pair.0.wave - 1 - skipped - (pair.1.unseenBefore ?? 0) - (pair.0.passedOver ?? 0))
        }
    }

    // MARK: Rows of the STATS list that are known

    /// A sweep's rows are counted for the run: a name most sweeps of the run have is a row of
    /// the list, and one that few have is a misreading ("Cash Farned").
    func learnRows(of sweep: SweepRecord) {
        sweepsInRun += 1
        for section in sweep.sections { for row in section.rows { knownRows["\(section.name)/\(row.label)", default: 0] += 1 } }
    }

    /// Whether a row read beside the counts ("Coins/Spotlight") is one the sweeps know. Before
    /// the run's first sweep nothing is known, and every row stands. A row whose heading was off
    /// the screenshot ("?/Orbs") stands when any section has a row of that name.
    func isKnownRow(_ key: String) -> Bool {
        guard sweepsInRun > 0 else { return true }
        let enough = max(1, (sweepsInRun + 1) / 2)
        if key.hasPrefix("?/") {
            let label = String(key.dropFirst(1))
            return knownRows.contains { $0.key.hasSuffix(label) && $0.value >= enough }
        }
        // A section no sweep has seen has nothing to be held to.
        let section = key.split(separator: "/").first.map(String.init) ?? ""
        guard knownRows.keys.contains(where: { $0.hasPrefix(section + "/") }) else { return true }
        return (knownRows[key] ?? 0) >= enough
    }

    // MARK: Sweeps over time

    /// The sections the battle's sweeps have, in the order the Battle stats view shows them.
    var trendSections: [String] { latestSweep?.sections.map { $0.name } ?? [] }

    /// One section's rows across the battle's sweeps: as first written, at the pass before the
    /// last, and now, with what it gained between those two and how fast.
    func trend(section: String) -> [(label: String, first: String, before: String, now: String, gained: Double?, perHour: Double?)] {
        guard let last = latestSweep, let rows = last.sections.first(where: { $0.name == section })?.rows else { return [] }
        let earlier = sweeps.dropLast()
        return rows.map { row in
            let first = sweeps.first?.value(section, row.label) ?? ""
            let before = earlier.last?.value(section, row.label) ?? ""
            var gained: Double? = nil, perHour: Double? = nil
            if let then = figureAmount(before), let now = figureAmount(row.value), now >= then {
                gained = now - then
                if let from = earlier.last?.at, let to = sweeps.last?.at, to.timeIntervalSince(from) > 30 { perHour = (now - then) / to.timeIntervalSince(from) * 3600 }
            }
            return (row.label, sweeps.count > 1 ? first : "", before, row.value, gained, perHour)
        }
    }
}
