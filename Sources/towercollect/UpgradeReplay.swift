// --upgrades-replay: a kept run played again against a preset, without the game.
//
// A run's exports (out/<run>/exports) say what the battle earned and how many free upgrades each
// tab had, wave by wave. The replay gives a preset that cash and those free levels and buys by the
// plan the tool itself makes (`planPurchases`), so two presets, or two ways of ordering one, can
// be set side by side on the same battle before either is tried in the game.
//
// What it does not know: the cash is taken as the run earned it, whatever is bought (a tower that
// dies sooner or kills slower would earn less), and free levels are shared evenly over a tab's
// stats, where the game draws one at random each time.

import Foundation

/// What a run's export said of the battle at one wave: all of it counted from the battle's start.
struct ReplayPoint: Sendable, Equatable {
    var wave: Int
    var earned: Double
    var seconds: Double
    var free: [UpgradeTab: Double]
}

/// A kept battle, as the replay needs it.
struct ReplayRun: Sendable {
    var tier: Int? = nil
    var cardPreset: String? = nil
    var kind = BattleKind.unknown
    var workshop: [UpgradeTab: [Int]] = [:]
    /// The stats free upgrades landed on: unlocked, not kept off them, and not at their highest.
    var eligible: Set<UpgradeKey> = []
    /// Every lab's level, for the interest reserve.
    var labs: [Int] = []
    /// By wave, rising.
    var points: [ReplayPoint] = []

    var lastWave: Int { points.last?.wave ?? 0 }
    func workshopLevel(_ key: UpgradeKey) -> Int {
        workshop[key.tab].flatMap { key.index < $0.count ? $0[key.index] : nil } ?? 0
    }

    /// What the exports say at `wave`: between two of them, in proportion; before the first, from
    /// nothing at wave 0.
    func at(_ wave: Int) -> ReplayPoint {
        var before = ReplayPoint(wave: 0, earned: 0, seconds: 0, free: [:])
        for point in points {
            if point.wave >= wave {
                let span = Double(point.wave - before.wave)
                let share = span > 0 ? Double(wave - before.wave) / span : 1
                var free: [UpgradeTab: Double] = [:]
                for tab in UpgradeTab.allCases {
                    let low = before.free[tab] ?? 0
                    free[tab] = low + ((point.free[tab] ?? low) - low) * share
                }
                return ReplayPoint(wave: wave, earned: before.earned + (point.earned - before.earned) * share,
                                   seconds: before.seconds + (point.seconds - before.seconds) * share, free: free)
            }
            before = point
        }
        return ReplayPoint(wave: wave, earned: before.earned, seconds: before.seconds, free: before.free)
    }
}

/// The battle at one wave of a replay.
struct ReplayCheckpoint: Sendable {
    var wave: Int
    /// Levels gained this battle, free and bought.
    var gained: [UpgradeKey: Int]
    var free: [UpgradeKey: Int]
    var spent: Double
    var cash: Double
    /// Enemy level-ups skipped so far, as the workshop levels alone would have it.
    var skippedHealth: Double
    var skippedAttack: Double
}

struct ReplayResult: Sendable {
    var checkpoints: [ReplayCheckpoint] = []
    /// The wave each stat reached the highest level the preset names for it.
    var finished: [UpgradeKey: Int] = [:]
    var visits = 0
    /// About how long the game would have stood paused for the visits, in seconds (`visitPause`).
    var paused = 0.0
}

/// How long a visit holds the game paused, in seconds, by the levels of each buy it makes: four to get
/// there and back, and a ninth for each tap. (From the 858 visits of the Tier 7 farms of 2026-12-14 and
/// 2026-12-17, at a level a tap: 4.3 s at two to five levels, 5.1 at 13, 7.8 at 35.) Since 2026-12-26 many
/// levels are bought at x10 and x100 (`buyStep`): fewer taps, and 0.6 s for each change of the
/// multiplier, which is an estimate and has not been timed.
func visitPause(buys: [Int]) -> Double {
    buys.reduce(4.0) { seconds, levels in
        let (taps, changes) = tapsToBuy(levels, steps: true)
        return seconds + Double(taps) / 9 + 0.6 * Double(changes)
    }
}

/// The waves a replay reports: a few on the way, and the last.
func replayCheckpoints(lastWave: Int) -> [Int] {
    let marks = [10, 25, 50, 100, 200, 300, 500, 1000, 2000, 3000, 5000].filter { $0 < lastWave }
    return Array(marks.suffix(7)) + (lastWave > 0 ? [lastWave] : [])
}

/// Plays `run` again, buying by `preset`.
///
/// Every wave the battle's cash and free levels arrive as the run had them. A synthetic export is
/// handed to the levels every `exportEvery` seconds of the run's clock, as the game writes one,
/// and a visit is made every `visitEvery` waves (the preset's `everyWaves` when that is more):
/// the plan is made from what the tool would then believe, each buy is held to what its card
/// would show (`levelsStillWanted`) and to the cash (`levelsWithinReserve`), as a visit holds it.
func replayPreset(_ preset: UpgradePreset, run: ReplayRun, table: UpgradeTable, checkpoints: [Int],
                  visitEvery: Int = 3, exportEvery: Double = 300) -> ReplayResult {
    var result = ReplayResult()
    let began = Date(timeIntervalSince1970: 0)
    var gained: [UpgradeKey: Int] = [:], free: [UpgradeKey: Int] = [:], owed: [UpgradeKey: Double] = [:]
    func room(_ info: UpgradeInfo) -> Int { info.maxLevel - run.workshopLevel(info.key) }
    func export(wave: Int, cash: Double, earned: Double, seconds: Double) -> GameExport {
        var export = GameExport(path: "", writtenAt: began.addingTimeInterval(seconds))
        export.wave = wave
        export.tier = run.tier
        export.roundActive = true
        export.cash = cash
        export.cashEarned = earned
        export.realTime = seconds
        export.researchLevels = run.labs
        export.workshop = run.workshop
        var levels = run.workshop
        for info in table.upgrades {
            guard var tab = levels[info.key.tab], info.key.index < tab.count else { continue }
            tab[info.key.index] += gained[info.key] ?? 0
            levels[info.key.tab] = tab
        }
        export.levels = levels
        return export
    }
    var levels = RunLevels(table: table, workshopFrom: export(wave: 0, cash: 0, earned: 0, seconds: 0), at: began)
    var cash = 0.0, spent = 0.0, skippedHealth = 0.0, skippedAttack = 0.0
    var turns = BracketTurns()
    var before = ReplayPoint(wave: 0, earned: 0, seconds: 0, free: [:])
    var exportAt = 0.0, lastVisit: Int? = nil
    let every = max(1, max(visitEvery, preset.everyWaves ?? 0))
    let healthSkip = table.named("Enemy Health Level Skip"), attackSkip = table.named("Enemy Attack Level Skip")
    let interestStat = table.interest.flatMap { table.named($0.upgrade) }
    // The highest level the preset names for each stat, in levels gained.
    var most: [UpgradeKey: Int] = [:]
    for entry in preset.buy {
        guard let info = table[entry.key] else { continue }
        let target = entry.target(workshop: run.workshopLevel(entry.key), maxLevel: info.maxLevel) - run.workshopLevel(entry.key)
        most[entry.key] = max(most[entry.key] ?? 0, target)
    }
    guard run.lastWave > 0 else { return result }
    for wave in 1...run.lastWave {
        let now = run.at(wave)
        cash += now.earned - before.earned
        // Free levels: each tab's, shared evenly over its stats that can still take one.
        for tab in UpgradeTab.allCases {
            let open = table.upgrades.filter { $0.key.tab == tab && run.eligible.contains($0.key) && (gained[$0.key] ?? 0) < room($0) }
            guard !open.isEmpty else { continue }
            let each = ((now.free[tab] ?? 0) - (before.free[tab] ?? 0)) / Double(open.count)
            for info in open {
                owed[info.key, default: 0] += each
                while owed[info.key, default: 0] >= 1, (gained[info.key] ?? 0) < room(info) {
                    owed[info.key, default: 0] -= 1
                    gained[info.key, default: 0] += 1
                    free[info.key, default: 0] += 1
                }
            }
        }
        before = now
        let moment = began.addingTimeInterval(now.seconds)
        if wave == 1 || now.seconds - exportAt >= exportEvery {
            levels.adopt(export(wave: wave, cash: cash, earned: now.earned, seconds: now.seconds), table: table)
            exportAt = now.seconds
        }
        if lastVisit.map({ wave - $0 >= every }) ?? true {
            let reserve = interestStat.flatMap { stat in table.interest.map { $0.reserve(level: run.workshopLevel(stat.key) + (gained[stat.key] ?? 0), labs: run.labs) } }
            let plan = planPurchases(preset, table: table, levels: levels, wave: wave, cash: cash, unavailable: table.keys(on: run.kind.disabledTab), interest: reserve, turns: turns)
            var bought: [Int] = []
            for buy in plan.buys {
                guard let info = table[buy.key] else { continue }
                // The card says the stat's level, free levels since the export and all.
                let has = gained[buy.key] ?? 0
                levels.saw(buy.key, gained: has)
                let wanted = levelsStillWanted(buy, levelNow: run.workshopLevel(buy.key) + has)
                let count = levelsWithinReserve(info, gained: has, wanted: wanted, cash: cash, held: plan.held,
                                                allowance: allowanceAtCard(buy, info, gained: has, wanted: wanted, cashRead: true))
                guard count > 0, let cost = info.cost(gained: has, levels: count) else { continue }
                cash -= cost
                spent += cost
                gained[buy.key, default: 0] += count
                // (After the export of the same wave, as in a battle: at its very time they were taken to be in it.)
                levels.bought(buy.key, levels: count, at: moment.addingTimeInterval(0.001))
                bought.append(count)
            }
            if !plan.buys.isEmpty {
                lastVisit = wave
                result.visits += 1
                result.paused += visitPause(buys: bought)
            }
            if !bought.isEmpty { turns = plan.turns }
        }
        // A level of either skip is 0.05% of a chance, and the first is there at level 0.
        if let skip = healthSkip, run.eligible.contains(skip.key) || run.workshopLevel(skip.key) > 0 {
            skippedHealth += 0.0005 * Double(run.workshopLevel(skip.key) + (gained[skip.key] ?? 0) + 1)
        }
        if let skip = attackSkip, run.eligible.contains(skip.key) || run.workshopLevel(skip.key) > 0 {
            skippedAttack += 0.0005 * Double(run.workshopLevel(skip.key) + (gained[skip.key] ?? 0) + 1)
        }
        for (key, target) in most where result.finished[key] == nil && (gained[key] ?? 0) >= target { result.finished[key] = wave }
        if checkpoints.contains(wave) {
            result.checkpoints.append(ReplayCheckpoint(wave: wave, gained: gained, free: free, spent: spent, cash: cash,
                                                       skippedHealth: skippedHealth, skippedAttack: skippedAttack))
        }
    }
    return result
}

/// A battle's exports of a run folder, as a replay takes them: the battle with the most, each
/// export written while its round was on.
func loadReplayRun(folder: String, table: UpgradeTable) -> (run: ReplayRun, battle: Int, exports: [GameExport])? {
    let exports = "\(folder)/exports"
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: exports)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
    var byBattle: [Int: [GameExport]] = [:]
    for name in names {
        guard name.hasPrefix("b"), let battle = Int(name.dropFirst().prefix { $0.isNumber }),
              let export = readGameExport("\(exports)/\(name)"), export.roundActive == true,
              let wave = export.wave, wave > 0, export.cashEarned != nil, export.realTime != nil else { continue }
        byBattle[battle, default: []].append(export)
    }
    guard let (battle, found) = byBattle.max(by: { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }) else { return nil }
    // By the battle's clock, and each wave once (the later export of a wave is the fuller).
    var kept: [GameExport] = []
    for export in found.sorted(by: { ($0.realTime ?? 0) < ($1.realTime ?? 0) }) {
        if let last = kept.last, last.wave == export.wave { kept.removeLast() }
        if let last = kept.last, (export.wave ?? 0) < (last.wave ?? 0) { continue }
        kept.append(export)
    }
    guard let first = kept.first, let last = kept.last else { return nil }
    var run = ReplayRun(tier: last.tier, cardPreset: last.cardPreset, kind: last.battleKind ?? .unknown, workshop: first.workshop, labs: last.researchLevels)
    for info in table.upgrades {
        let workshop = first.workshopLevel(info.key)
        let locked = last.lockedFromFree[info.key.tab].flatMap { info.key.index < $0.count ? $0[info.key.index] : nil } ?? false
        if !locked, workshop < info.maxLevel, (last.runLevel(info.key) ?? workshop) > workshop { run.eligible.insert(info.key) }
    }
    run.points = kept.map { export in
        var free: [UpgradeTab: Double] = [:]
        for tab in UpgradeTab.allCases { free[tab] = Double(export.freeThisRound[tab] ?? 0) }
        return ReplayPoint(wave: export.wave ?? 0, earned: export.cashEarned ?? 0, seconds: export.realTime ?? 0, free: free)
    }
    return (run, battle, kept)
}

/// What each level of a stat is worth, from TheTowerSDK's workshop table beside the tool
/// (node_modules, as `pnpm install` leaves it). Nil when it is not there.
private func workshopValues(_ stats: [String]) -> [String: [Int: Double]]? {
    let path = "\(packageFolder?.path ?? ".")/node_modules/@beardedunicorn/thetowersdk/dist/data/workshop/table.json"
    guard let data = FileManager.default.contents(atPath: path),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: [String: [String: Any]]] else { return nil }
    var values: [String: [Int: Double]] = [:]
    for stat in stats {
        guard let rows = root[stat] else { continue }
        var byLevel: [Int: Double] = [:]
        for (level, row) in rows {
            if let level = Int(level), let value = (row["value"] as? NSNumber)?.doubleValue { byLevel[level] = value }
        }
        values[stat] = byLevel
    }
    return values
}

/// --upgrades-replay <run folder> [preset]: what the preset would have bought in a kept run.
func showUpgradeReplay(folder: String, asked: String) {
    let table: UpgradeTable, presets: [String: UpgradePreset]
    do {
        table = try loadUpgradeTable()
        presets = try loadPresets(options.upgradePresets ?? upgradePresetsPath, table: table)
    } catch {
        fail("--upgrades-replay: \(error)")
    }
    guard let (run, battle, exports) = loadReplayRun(folder: folder, table: table) else {
        fail("--upgrades-replay: \(folder)/exports has no export of a battle under way that says the cash it earned.")
    }
    let chosen = choosePreset(asked, from: presets, cardPreset: run.cardPreset,
                              // A preset named is the one played, to set it beside the run's own.
                              kind: upgradesAskedAuto(asked) ? run.kind : .unknown)
    guard let preset = chosen.preset else { fail("--upgrades-replay: \(chosen.why)") }
    let checkpoints = replayCheckpoints(lastWave: run.lastWave)
    let result = replayPreset(preset, run: run, table: table, checkpoints: checkpoints, visitEvery: options.upgradeEvery)
    let last = run.points.last
    print("run: \(folder), battle \(battle): tier \(run.tier.map(String.init) ?? "?"), \(exports.count) exports to wave \(run.lastWave), $\(abbreviated(last?.earned ?? 0)) earned in \(ageText(last?.seconds ?? 0)), card preset \(run.cardPreset ?? "?")" + { if case .dissonant(let tab) = run.kind { return ", a Dissonant run without \(tab?.name ?? "a tab not known")" }; return "" }())
    print("preset \(preset.name) (\(chosen.why)) from \(options.upgradePresets ?? upgradePresetsPath): \(preset.buy.count) entries, free upgrades counted on for \(preset.freeHorizonWaves) waves"
          + (preset.bracketMinutes.map { ", turns of \($0) min of cash" } ?? ", a strict order") + "; \(result.visits) buying visits, about \(ageText(result.paused)) of the game paused")

    // The stats the preset names, in its order, each once.
    var stats: [UpgradeInfo] = []
    for entry in preset.buy {
        if let info = table[entry.key], !stats.contains(where: { $0.key == info.key }) { stats.append(info) }
    }
    func short(_ name: String) -> String {
        let words = name.replacingOccurrences(of: "Enemy ", with: "").replacingOccurrences(of: " Level", with: "").replacingOccurrences(of: " / ", with: "/")
        return String(words.prefix(11))
    }
    let values = workshopValues(["Health", "Max Recovery"])
    func buffer(_ gained: [UpgradeKey: Int]) -> Double? {
        guard let values = values, let health = table.named("Health"), let recovery = table.named("Max Recovery") else { return nil }
        func ratio(_ info: UpgradeInfo, _ stat: String) -> Double? {
            let base = run.workshopLevel(info.key)
            guard let from = values[stat]?[base], let to = values[stat]?[base + (gained[info.key] ?? 0)], from > 0 else { return nil }
            return to / from
        }
        guard let h = ratio(health, "Health"), let r = ratio(recovery, "Max Recovery") else { return nil }
        return h * r
    }
    func row(_ wave: Int, _ gained: [UpgradeKey: Int], spent: Double?, skipped: (Double, Double)?) -> String {
        "  " + padLeft(String(wave), 5) + stats.map { padLeft(String(gained[$0.key] ?? 0), 12) }.joined()
            + padLeft(spent.map { "$" + abbreviated($0) } ?? "", 11)
            + padLeft(buffer(gained).map { String(format: "x%.2f", $0) } ?? "", 8)
            + (skipped.map { padLeft(String(format: "%.1f", $0.0), 9) + padLeft(String(format: "%.1f", $0.1), 9) } ?? "")
    }
    let heading = "  " + padLeft("wave", 5) + stats.map { padLeft(short($0.name), 12) }.joined() + padLeft("spent", 11) + padLeft("buffer", 8)
    print("")
    print(paint("the preset, replayed: levels gained (free and bought), cash spent, Max Recovery x Health over the workshop's, enemy level-ups skipped", .bold))
    print(heading + padLeft("skipH", 9) + padLeft("skipA", 9))
    for point in result.checkpoints {
        print(row(point.wave, point.gained, spent: point.spent, skipped: (point.skippedHealth, point.skippedAttack)))
    }
    print("")
    print(paint("the run as it was, by its exports (the nearest at or after each wave)", .bold))
    print(heading)
    for wave in checkpoints {
        guard let export = exports.first(where: { ($0.wave ?? 0) >= wave }) ?? exports.last else { continue }
        var gained: [UpgradeKey: Int] = [:]
        for info in stats { gained[info.key] = max(0, (export.runLevel(info.key) ?? 0) - export.workshopLevel(info.key)) }
        print(row(export.wave ?? wave, gained, spent: nil, skipped: nil))
    }
    let done = stats.compactMap { info in result.finished[info.key].map { "\(info.name) W\($0)" } }
    if !done.isEmpty {
        print("")
        print("reached the highest level the preset names: " + done.joined(separator: ", "))
    }
    print("")
    print(paint("The cash is the run's own, whatever is bought, and free levels are shared evenly over each tab's stats. The skipped level-ups count the workshop's levels only (no labs, relics or Wave Skip).", .dim))
}
