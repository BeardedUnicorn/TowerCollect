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

    init(kind: String, fields: [String: Any], at: Date? = nil) {
        self.kind = kind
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
struct BattleSummary: Sendable, Identifiable {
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
    var gems = 0
    var upgradeLevels = 0
    var upgradeCost = 0.0

    var seconds: Double { max(0, lastAt.timeIntervalSince(began)) }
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

// MARK: - The model's part

extension CaptureModel {
    /// An event of the run, counted. (What the EVENTS panel says of it is `record(_: GameEvent)`.)
    func take(_ facts: EventFacts) {
        switch facts.kind {
        case "upgradePreset":
            upgrades.preset = facts.texts["to"].flatMap { $0.isEmpty ? nil : $0 }
            upgrades.presetWhy = facts.texts["why"]
            upgrades.cardPreset = facts.texts["cardPreset"].flatMap { $0.isEmpty ? nil : $0 }
        case "upgradeBought":
            guard let stat = facts.texts["stat"] else { return }
            let levels = facts.int("levels") ?? 0, cost = facts.numbers["cost"] ?? 0
            let index = upgrades.rows.firstIndex { $0.stat == stat } ?? {
                upgrades.rows.append(UpgradeRow(stat: stat))
                return upgrades.rows.count - 1
            }()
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
            if !battles.isEmpty {
                battles[battles.count - 1].upgradeLevels += levels
                battles[battles.count - 1].upgradeCost += cost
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
            let gained = gemsGained(facts)
            if (facts.int("claimed") ?? 0) > 0 || gained > 0 {
                gemLog.adClaims += max(1, facts.int("claimed") ?? 1)
                gemLog.adGems += gained
                noteGems(gained, facts, "ad gem")
            }
        case "floatingGem":
            if facts.flags["found"] == false {
                gemLog.floatingMisses += 1
            } else {
                let gained = gemsGained(facts)
                gemLog.floatingTaken += 1
                gemLog.floatingGems += gained
                noteGems(gained, facts, "floating gem")
            }
        case "battleEnded":
            guard !battles.isEmpty else { return }
            battles[battles.count - 1].endedAt = facts.int("wave") ?? battles[battles.count - 1].lastWave
            battles[battles.count - 1].endedBy = facts.texts["killedBy"].flatMap { $0.isEmpty ? nil : $0 } ?? facts.texts["by"]
        case "relaunched":
            relaunches = max(relaunches, facts.int("count") ?? 0)
        default:
            break
        }
    }

    private func gemsGained(_ facts: EventFacts) -> Int {
        guard let before = facts.int("gemsBefore"), let after = facts.int("gemsAfter") else { return 0 }
        return max(0, after - before)
    }

    private func noteGems(_ gained: Int, _ facts: EventFacts, _ what: String) {
        gemLog.recent.append((facts.wave, facts.at, (gained > 0 ? "+\(gained) " : "") + what + (facts.int("gemsAfter").map { " (\($0) now)" } ?? "")))
        if gemLog.recent.count > 40 { gemLog.recent.removeFirst(gemLog.recent.count - 40) }
        if gained > 0, !battles.isEmpty { battles[battles.count - 1].gems += gained }
    }

    /// A wave has been recorded (or given again with its count): the battle it is of takes it.
    func noteBattle(_ wave: WaveRecord, fresh: Bool) {
        if fresh || battles.isEmpty {
            battles.append(BattleSummary(id: battles.count + 1, tier: wave.tier, firstWave: wave.wave, lastWave: wave.wave, began: wave.at, lastAt: wave.at))
        }
        let index = battles.count - 1
        battles[index].lastWave = max(battles[index].lastWave, wave.wave)
        battles[index].lastAt = max(battles[index].lastAt, wave.at)
        battles[index].rows = waves.count
        battles[index].skipped = waves.reduce(0) { $0 + ($1.skippedBefore ?? 0) }
    }

    /// A count has been recorded: the battle keeps its newest total and coins.
    func noteBattle(_ reading: StatsRecord) {
        guard !battles.isEmpty, reading.complete else { return }
        if let total = reading.shown("Total Enemies") { battles[battles.count - 1].enemies = total }
        if let coins = reading.more.first(where: { $0.key.hasSuffix("/Coins Earned") })?.value { battles[battles.count - 1].coins = coins }
    }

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

    /// The share of the run the tool has held the game paused.
    var pausedShare: Double? {
        let ran = replaying ? (waves.last.map { $0.at.timeIntervalSince(battles.first?.began ?? $0.at) } ?? 0) : now.timeIntervalSince(startedAt)
        return ran > 60 && pauses.seconds > 0 ? pauses.seconds / ran : nil
    }

    /// Wave numbers of this battle the game never showed, by the rows.
    var skippedThisBattle: Int { waves.reduce(0) { $0 + ($1.skippedBefore ?? 0) } }
    /// Wave numbers that went by while the tool was away from the title: skipped, or played unseen.
    var unseenThisBattle: Int { waves.reduce(0) { $0 + ($1.unseenBefore ?? 0) } }

    /// Waves of this battle the game showed that have no row: a gap between two rows beyond
    /// what the later one says the title jumped. Only rows that say are counted (a run made
    /// before they did cannot tell a skipped wave from a lost one).
    var unreadThisBattle: Int {
        zip(waves, waves.dropFirst()).reduce(0) { sum, pair in
            guard let skipped = pair.1.skippedBefore, pair.1.wave > pair.0.wave else { return sum }
            return sum + max(0, pair.1.wave - pair.0.wave - 1 - skipped - (pair.1.unseenBefore ?? 0))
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
