// Every run there is: the folders under out/, read quickly and joined into runs.
//
// A run is what one sitting made. Most are one folder, out/<start time>/. But `./capture` starts
// the tool again after a crash, and the tool then writes a new folder though the battle it was
// in carries on; and a player who stops the tool and starts it again in the middle of a battle
// has two folders of one battle too. Those folders are one run here: the strip at the top of
// the dashboard names runs, the All runs view sets them side by side, and a run opened is read
// from all its folders.
//
// A folder is read once, off the main thread, into a `FolderDigest`: its battles in figures,
// without the waves. The digests are kept in ~/Library/Caches/towercollect/, keyed by the sizes
// and dates of the folder's files, so a folder that has not changed is not read again. (The
// run's own folders are only ever read: nothing is written into them.)

import CryptoKit
import Foundation

/// One folder of out/ in figures: when it was started, whether it was a start after a crash,
/// and its battles.
struct FolderDigest: Codable, Sendable, Equatable {
    /// The folder's name ("2026-12-05T12-13-20").
    var name: String
    var started: Date
    /// The game's name the run was made of, as run.json says.
    var app: String? = nil
    /// How many times `./capture` had started the tool again when this folder began (0: it was
    /// started by hand).
    var relaunch = 0
    /// The folder this one says it carries on from, when it says.
    var continues: String? = nil
    /// The last row or event.
    var lastAt: Date
    /// Whether the folder saw its first battle begin (a battle met part way did not).
    var startSeen = false
    var battles: [BattleSummary] = []
    /// The game's build it was made on, and how it collected (run.json's `collect`: auto, full or
    /// lean; none before 2026-12-12, when every wave was filmed), for the coverage (Collection.swift).
    var gameVersion: Int? = nil
    var collect: String? = nil
    /// How its health.csv was read for its battles' health by the wave (`healthReading`): nil in a digest
    /// kept before 2026-12-21, whose battles have no health, or the next battle's at their end.
    var healthReadAs: Int? = nil
    /// How its export copies were read for its battles' kinds (`kindReading`): nil in a digest kept
    /// before 2026-12-25, where a start copy from before a battle could say its kind.
    var kindReadAs: Int? = nil
}

/// A run: one folder, or several that carry on from one another.
struct RunSummary: Sendable, Identifiable, Equatable {
    /// Its first folder's name.
    var id: String
    /// Its folders' names, the oldest first.
    var folders: [String]
    var started: Date
    var lastAt: Date
    var battles: [BattleSummary]
    /// How many times the tool was started again within it.
    var restarts: Int
    /// The run being captured now.
    var live = false

    var totals: RunTotals { RunTotals(of: battles) }
}

/// Which run and which battle of it the dashboard is being shown, and how the keys change that.
struct ShownScope: Equatable {
    /// The run's id, or nil for the one the dashboard opened on (the capture's, or --replay's).
    var run: String? = nil
    /// The battle of that run, or nil for its battle in hand (1 is its first).
    var battle: Int? = nil

    /// As the dashboard is told it: when this changes, what it was sent before is of something else.
    var text: String { (run ?? "") + (battle.map { "#\($0)" } ?? "") }

    /// What a key asked for. `battles` is how many the run being shown has; `runs` is every run,
    /// the oldest first, and `home` the id of the one the dashboard opened on.
    mutating func apply(_ command: String, show: DashShow?, battles: Int, runs: [RunSummary], home: String?) {
        func go(to index: Int) {
            guard runs.indices.contains(index) else { return }
            run = runs[index].id == home ? nil : runs[index].id
            battle = nil
        }
        let here = runs.firstIndex { $0.id == (run ?? home) }
        switch command {
        case "battleBefore":
            let now = battle ?? battles
            if now > 1 { battle = now - 1 }
        case "battleAfter":
            // Past the newest it is the battle in hand again, which goes on as the run does.
            if let now = battle { battle = now + 1 >= battles ? nil : now + 1 }
        case "runBefore":
            if let here = here { go(to: here - 1) }
        case "runAfter":
            if let here = here { go(to: here + 1) }
        case "open":
            // The row picked: both lists have the newest first.
            guard let show = show, let view = DashView(rawValue: show.view) else { return }
            if view == .battles, battles > 0 {
                let id = battles - min(max(0, show.pick), battles - 1)
                battle = id == battles ? nil : id
            } else if view == .runs, !runs.isEmpty {
                go(to: runs.count - 1 - min(max(0, show.pick), runs.count - 1))
            }
        case "home":
            run = nil
            battle = nil
        default:
            break
        }
    }

    /// A battle the run no longer has (or never had) is its battle in hand.
    mutating func settle(battles: Int) {
        if let now = battle, now < 1 || now >= battles { battle = nil }
    }
}

/// What the views are told of the runs: all of them, the oldest first, which one is being
/// shown, and whether folders are still being read.
struct RunsKnown: Sendable {
    var runs: [RunSummary] = []
    var shown: String? = nil
    var reading = false
}

// MARK: - Joining folders into runs

/// The longest a player may take to start the tool again in the middle of a battle for the two
/// folders to be one run. (After a crash `./capture` takes seconds; by hand it has taken ten.
/// Longer than half an hour and it is another sitting, even of the same battle.)
let runJoinGapSeconds = 1800.0
/// How much longer than the gap the next folder's battle must have run already, by the game's own
/// clock, to be the battle before it whatever the gap. (The clock may have been read a minute after
/// the folder's last row, on ROUND STATS.)
let runClockMarginSeconds = 120.0
/// How soon after a folder's last line a start after a crash must come to carry it on.
/// (`./capture` starts the tool again in two seconds after a crash, and waits up to five minutes
/// before a start after a recognition outage: seven minutes covers that wait and the start.)
let runRelaunchGapSeconds = 420.0

extension BattleSummary {
    /// Whether a folder whose first battle is `next` carries this battle on: the same tier, not
    /// ended, met part way at a wave no lower than this one had reached. (Equal is the wave the
    /// tool was on when it stopped, read again.)
    func carriesOn(into next: BattleSummary, startSeen: Bool) -> Bool {
        tier == next.tier && endedAt == nil && !startSeen && next.firstWave > 1 && next.firstWave >= lastWave
    }

    /// How long the battle had run already when its first row was written, by the game's own clock
    /// (its Real Time, which stands still while the game is paused: the wall's is never less).
    var clockAtFirstRow: Double? { realTime.flatMap(gameDuration).map { $0 - seconds } }

    /// The same battle's later part, from the next folder, is added to this one.
    mutating func absorb(_ later: BattleSummary) {
        rows += later.rows - (later.firstWave == lastWave ? 1 : 0)
        lastWave = max(lastWave, later.lastWave)
        recorded(at: later.began)
        gaps += later.gaps
        lastAt = max(lastAt, later.lastAt)
        skipped += later.skipped
        enemies = later.enemies ?? enemies
        endedAt = later.endedAt
        endedBy = later.endedBy
        if kindSaid != true { (dissonant, kindSaid) = (later.dissonant, later.kindSaid) }
        cardPreset = later.cardPreset ?? cardPreset
        tournament = tournament || later.tournament
        league = later.league ?? league
        rank = later.rank ?? rank
        for point in later.course { chart(point) }
        for point in later.health ?? [] { health(at: point) }
        gems += later.gems
        upgradeLevels += later.upgradeLevels
        upgradeCost += later.upgradeCost
        if later.figuresFrom != nil {
            coins = later.coins ?? coins
            cells = later.cells ?? cells
            coinsPerHourGame = later.coinsPerHourGame ?? coinsPerHourGame
            cellsPerHourGame = later.cellsPerHourGame ?? cellsPerHourGame
            gameTime = later.gameTime ?? gameTime
            realTime = later.realTime ?? realTime
            figuresFrom = max(figuresFrom ?? .rows, later.figuresFrom ?? .rows)
        }
    }
}

/// The folders as runs, the oldest first. `live` is the folder being captured now, whose
/// battles are not in its digest (they are the model's); `liveJoins` is whether it carries on
/// the run before it, once that is known.
///
/// A folder joins the run before it when
///   - it says which folder it carries on from (`continues`), or
///   - it was started again after a crash (`relaunch` one more than the run's), for the same
///     game, within five minutes of the run's last line, or
///   - its first battle is the run's last one carried on (`carriesOn`), within half an hour, or
///     later when the game's clock says it began before the run's last line: only one battle is
///     fought at a time, so it is the same one. (The game's account of a battle is of all of it, so
///     a battle in two runs had its first coins counted twice.)
/// A folder with no rows is part of a run only by the first two; alone it is nothing to show.
func stitchRuns(_ digests: [FolderDigest], live: String? = nil, liveJoins: Bool? = nil) -> [RunSummary] {
    var runs: [RunSummary] = []
    /// The newest run's count of starts after a crash, its game, and whether its newest folder saw
    /// its last battle begin.
    var relaunch = 0, app: String? = nil
    for digest in digests.sorted(by: { ($0.started, $0.name) < ($1.started, $1.name) }) {
        let isLive = digest.name == live
        var joins = false
        if let last = runs.last {
            if isLive, let known = liveJoins {
                joins = known
            } else if let from = digest.continues {
                joins = last.folders.contains(from)
            } else if digest.relaunch > 0, digest.relaunch == relaunch + 1, digest.app == app {
                let gap = digest.started.timeIntervalSince(last.lastAt)
                joins = gap > -5 && gap <= runRelaunchGapSeconds
            }
            if !joins, !isLive || liveJoins == nil, digest.continues == nil, let before = last.battles.last, let first = digest.battles.first {
                let gap = first.began.timeIntervalSince(before.lastAt)
                let began = (first.clockAtFirstRow ?? 0) > gap + runClockMarginSeconds
                joins = before.carriesOn(into: first, startSeen: digest.startSeen) && gap > 0 && (gap <= runJoinGapSeconds || began)
            }
        }
        if joins {
            var run = runs.removeLast()
            run.folders.append(digest.name)
            run.lastAt = max(run.lastAt, digest.lastAt)
            run.restarts += 1
            run.live = run.live || isLive
            var battles = digest.battles
            if let before = run.battles.last, let first = battles.first, before.carriesOn(into: first, startSeen: digest.startSeen) {
                run.battles[run.battles.count - 1].absorb(first)
                battles.removeFirst()
            }
            for battle in battles {
                var battle = battle
                battle.id = run.battles.count + 1
                run.battles.append(battle)
            }
            runs.append(run)
            relaunch = max(relaunch, digest.relaunch)
        } else if !digest.battles.isEmpty || isLive {
            runs.append(RunSummary(id: digest.name, folders: [digest.name], started: digest.started, lastAt: digest.lastAt, battles: digest.battles,
                                   restarts: 0, live: isLive))
            relaunch = digest.relaunch
            app = digest.app
        }
    }
    return runs
}

// MARK: - Reading a folder quickly

private func jsonLines(_ path: String, having pieces: [String]? = nil) -> [[String: Any]] {
    guard let data = FileManager.default.contents(atPath: path) else { return [] }
    return data.split(separator: 10).compactMap { line in
        if let pieces = pieces {
            // Most of events.jsonl is the screen changing: only the lines that count are parsed.
            let text = String(decoding: line, as: UTF8.self)
            guard pieces.contains(where: { text.contains($0) }) else { return nil }
        }
        return (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
    }
}

/// How health.csv is read by the wave now: raised when it comes to be read otherwise, so that a digest kept has that
/// one file read again, and not its folder whole. (2: a battle's health ends with it, since 2026-12-21.)
let healthReading = 2

/// How the export copies' lines are read for a battle's kind now: raised when they come to be read
/// otherwise, so that a digest kept has those lines read again, and not its folder whole. (1: a
/// start copy written before the battle began says nothing of it, since 2026-12-25.)
let kindReading = 1

/// What a copy of the game's export says of the kind of battle it was kept in: whether it is a
/// Dissonant run, and the tab it goes without. The first word stands (`BattleSummary.take`).
/// `copiesRead` counts the copies opened for a battle whose lines do not say.
private func takeKind(_ object: [String: Any], _ facts: EventFacts, in path: String, of battle: inout BattleSummary, copiesRead: inout Int) {
    guard battle.kindSaid != true, !battle.startCopyIsFromBefore(facts) else { return }
    if object["dissonant"] == nil {
        // A copy kept before the event said the battle's kind (2026-12-13): the copy
        // itself says it. One is read for a battle, and the digest is kept.
        // (Three at the most: an older game's export never says, and each is 380 kB.)
        guard copiesRead < 3, let file = object["file"] as? String else { return }
        copiesRead += 1
        guard let said = readGameExport("\(path)/\(file)")?.battleKindSaid else { return }
        (battle.dissonant, battle.kindSaid) = (said.isEmpty ? nil : said, true)
    } else {
        battle.take(facts)
    }
}

/// Each battle's kind again, off the folder's export copies alone: for a digest kept with them
/// read otherwise (`kindReading`).
func kindsRead(_ path: String, of battles: [BattleSummary]) -> [BattleSummary] {
    var battles = battles
    for index in battles.indices { (battles[index].dissonant, battles[index].kindSaid) = (nil, nil) }
    var copiesRead: [Int: Int] = [:]
    for object in jsonLines("\(path)/events.jsonl", having: [#""kind":"exportSaved""#]) where object["kind"] as? String == "exportSaved" {
        let facts = EventFacts(kind: "exportSaved", fields: object)
        guard let at = facts.at, let index = battles.lastIndex(where: { $0.began <= at }) ?? battles.indices.first else { continue }
        takeKind(object, facts, in: path, of: &battles[index], copiesRead: &copiesRead[index, default: 0])
    }
    return battles
}

/// When each battle that ended in a folder did, as the tool stamped it.
private func endStamps(_ path: String) -> [String] {
    jsonLines("\(path)/events.jsonl", having: [#""kind":"battleEnded""#]).filter { $0["kind"] as? String == "battleEnded" }.compactMap { $0["at"] as? String }.sorted()
}

/// Each battle's health by the wave, off the folder's health.csv: the readings not marked suspect.
/// A line is a battle's by its time, as a pass through STATS is: one after a battle's last row, at a
/// lower wave than it reached, is the next battle's. The file can have forty thousand lines, so a
/// time is compared as it is written (the stamps sort as the times do) and not made a date of.
///
/// A battle's health ends with it. The box it ends on covers the bar, and the next look at one is at the next battle's,
/// with the tile still at the old wave for some ten seconds: battle 1 of 2026-12-06 15:45 ended at wave
/// 3,478 with 137.86B, and had 1.82B there. So 24 of the 50 that had ended by 2026-12-21 ended.
func healthByWave(_ path: String, of battles: [BattleSummary]) -> [BattleSummary] {
    var battles = battles
    for index in battles.indices { battles[index].health = nil }
    guard !battles.isEmpty, let data = FileManager.default.contents(atPath: "\(path)/health.csv") else { return battles }
    let began = battles.map { stamp($0.began) }, lastAt = battles.map { stamp($0.lastAt) }
    let ends = endStamps(path)
    // (Its own end is before the next battle's first row: one after it is that battle's.)
    let ended = battles.indices.map { index in ends.first { $0 >= began[index] && (index + 1 == battles.count || $0 < began[index + 1]) } }
    var here = 0
    for line in data.split(separator: 10) {
        // capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect
        let fields = line.split(separator: 44, maxSplits: 8, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        guard fields.count == 9, fields[8].isEmpty, let wave = Int(fields[2]), let current = Double(fields[5]), let total = Double(fields[6]), total > 0 else { continue }
        let at = String(fields[0].prefix(19))
        while here + 1 < battles.count, began[here + 1] <= at { here += 1 }
        let index = here + 1 < battles.count && at >= lastAt[here] && wave < battles[here].lastWave ? here + 1 : here
        if index == here, let over = ended[here], String(fields[0]) > over { continue }
        // (A wave far past the battle's last is another battle's, or a misread tile. Rows can be fifty waves apart.)
        guard wave <= max(battles[index].lastWave, battles[index].endedAt ?? 0) + courseStep else { continue }
        battles[index].health(at: BattleSummary.HealthPoint(wave: wave, total: total, current: current, lowest: current))
    }
    return battles
}

/// A folder of out/ as its digest, or nil for a folder that is no run's (no run.json, rows or
/// events). The battles are counted as a run read back counts them: a wave lower than the row
/// before's, or another tier, begins the next; events and passes are placed by their times.
func digestFolder(_ path: String) -> FolderDigest? {
    let name = (path as NSString).lastPathComponent
    let files = FileManager.default
    let run = files.contents(atPath: "\(path)/run.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    guard run != nil || files.fileExists(atPath: "\(path)/readings.jsonl") || files.fileExists(atPath: "\(path)/events.jsonl") else { return nil }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let started = (run?["startedAt"] as? String).flatMap({ iso.date(from: $0) }) ?? stampDate(name) else { return nil }
    var digest = FolderDigest(name: name, started: started, app: run?["app"] as? String, lastAt: started)
    digest.gameVersion = run?["gameVersion"] as? Int
    digest.collect = run?["collect"] as? String
    if let relaunch = run?["relaunch"] as? [String: Any], let count = relaunch["count"] as? Int { digest.relaunch = count }
    // Which folder it carries on: said when it was started (after a crash), or when its first
    // wave showed it (started again by hand, in the file `continues`).
    digest.continues = run?["continues"] as? String
        ?? (try? String(contentsOfFile: "\(path)/continues", encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }

    // The rows: each battle's waves, its last count and its coins.
    var battles: [BattleSummary] = []
    var lastWave: (tier: Int, wave: Int, tournament: Bool, number: Int)? = nil
    var rowCoins: [Int: String] = [:]
    for object in jsonLines("\(path)/readings.jsonl") {
        let late = object["kind"] as? String == "lateStats"
        if late {
            // A count that came after its wave's row: the battle in hand's, as its row was.
            guard !battles.isEmpty else { continue }
        } else {
            guard var tier = object["tier"] as? Int, let wave = object["panelWave"] as? Int,
                  let at = (object["capturedAt"] as? String).flatMap(stampDate) else { continue }
            // A tournament is one battle on one tier, whatever tier a wave of it was read as.
            let tournament = object["tournament"] as? Bool ?? false
            if let last = lastWave, last.tournament, tournament, wave >= last.wave { tier = last.tier }
            let again = lastWave.map { $0.tier == tier && $0.wave == wave } ?? false
            // A battle that ended on its first waves is followed by one at no lower a wave: the rows' own count of
            // the battles tells them apart (`rowBattle`; wave 1 and wave 2 of 2026-12-16 13:21 were shown as one).
            let number = object["battle"] as? Int ?? lastWave?.number ?? 1
            if lastWave.map({ wave < $0.wave || tier != $0.tier || number > $0.number }) ?? true {
                battles.append(BattleSummary(id: battles.count + 1, tier: tier, firstWave: wave, lastWave: wave, began: at, lastAt: at))
            }
            let index = battles.count - 1
            battles[index].lastWave = max(battles[index].lastWave, wave)
            if tournament { battles[index].tournament = true }
            battles[index].recorded(at: at)
            if !again {
                battles[index].rows += 1
                if object["battle"] != nil { battles[index].skipped += object["wavesSkippedBefore"] as? Int ?? 0 }
            }
            lastWave = (tier, wave, tournament, number)
            digest.lastAt = max(digest.lastAt, at)
        }
        let index = battles.count - 1
        if let texts = object["stats"] as? [String: String], let total = texts["Total Enemies"] {
            var reading = StatsRecord(wave: 0)
            reading.take("Total Enemies", total)
            if let shown = reading.shown("Total Enemies") { battles[index].enemies = shown }
            if let coins = (object["statsMore"] as? [String: String])?.first(where: { $0.key.hasSuffix("/Coins Earned") })?.value {
                battles[index].take(report: ["Coins Earned": coins], from: .rows)
                rowCoins[index] = coins
            }
        }
    }

    /// The battle something that happened at `at` is of: the last one begun by then.
    func battle(at: Date) -> Int? { battles.isEmpty ? nil : max(0, (battles.lastIndex { $0.began <= at } ?? 0)) }

    // The passes through the whole list: each battle's Battle Report as its last pass had it.
    for object in jsonLines("\(path)/stats-sections.jsonl", having: ["Battle Report"]) {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp), var index = battle(at: at),
              let report = (object["sections"] as? [String: [String: String]])?["Battle Report"] else { continue }
        // A pass made after a battle's last row, at a lower wave than it reached, is the next battle's.
        if index + 1 < battles.count, at >= battles[index].lastAt, let wave = titleWave(object["title"] as? String), wave < battles[index].lastWave { index += 1 }
        battles[index].take(report: report, from: .sweep)
        if let wave = titleWave(object["title"] as? String) { battles[index].chart(wave: wave, report: report) }
    }
    // A row read after a battle's last pass has the newer coins.
    for (index, coins) in rowCoins { battles[index].take(report: ["Coins Earned": coins], from: .rows) }

    // The events: how each battle ended, the game's account of it, its gems and upgrades.
    var copiesRead: [Int: Int] = [:]
    let counted = ["battleEnded", "battleStarted", "roundStats", "relaunched", "adGems", "floatingGem", "upgradeBought", "tournament", "tournamentRank", "exportSaved", "gameExport", "upgradePreset"]
    for object in jsonLines("\(path)/events.jsonl", having: counted.map { "\"kind\":\"\($0)\"" }) {
        guard let kind = object["kind"] as? String else { continue }
        let facts = EventFacts(kind: kind, fields: object)
        if let at = facts.at { digest.lastAt = max(digest.lastAt, at) }
        // The card preset in use, as the export or the choice of upgrades by it says: the newest word stands.
        // The game changes the preset only between battles, so a word after a battle's last row is
        // the next battle's (its start copy and its choice of upgrades come before its first row).
        if let cards = object["cardPreset"] as? String, !cards.isEmpty, let at = facts.at, var index = battle(at: at) {
            if index + 1 < battles.count, at >= battles[index].lastAt { index += 1 }
            battles[index].cardPreset = cards
        }
        switch kind {
        case "gameExport", "upgradePreset": continue
        case "relaunched": digest.relaunch = max(digest.relaunch, facts.int("count") ?? 0)
        case "battleStarted":
            if let at = facts.at, let first = battles.first, at <= first.began { digest.startSeen = true }
            if battles.isEmpty { digest.startSeen = true }
        case "exportSaved":
            guard let at = facts.at, let index = battle(at: at) else { continue }
            takeKind(object, facts, in: path, of: &battles[index], copiesRead: &copiesRead[index, default: 0])
        default:
            guard let at = facts.at, let index = battle(at: at) else { continue }
            battles[index].take(facts)
        }
    }
    (digest.battles, digest.healthReadAs, digest.kindReadAs) = (healthByWave(path, of: battles), healthReading, kindReading)
    return digest
}

/// Every folder's digest under `root` but `live`, from the library's cache where a folder has not
/// changed (and read, and the cache written again, where it has). Off the main thread: a folder not
/// in the cache is read whole.
func folderDigests(under root: String, except live: String?, cacheFolder: String? = NSHomeDirectory() + "/Library/Caches/towercollect") -> [FolderDigest] {
    let standard = (root as NSString).standardizingPath
    let cachePath = cacheFolder.map { folder in
        "\(folder)/run-index-\(SHA256.hash(data: Data(standard.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()).json"
    }
    return readFolders(under: standard, live: live, liveDigest: nil, cachePath: cachePath) { _ in }
}

// MARK: - The library

/// The digests kept from one start of the tool to the next, by folder name, each with what its
/// files measured when it was read.
private struct DigestCache: Codable {
    /// Raised when a folder comes to be read otherwise, so that all are read again.
    /// (7: a battle's course has the cells earned at each of its points. 8: the runs were repaired on
    /// 2026-12-22, some to files of the same length.)
    var version = 8
    var folders: [String: Entry] = [:]
    struct Entry: Codable {
        var print: String
        var digest: FolderDigest
    }
}

/// A folder's files as a line of sizes and dates: when it changes, the folder is read again.
private func fingerprint(_ path: String) -> String {
    ["run.json", "readings.jsonl", "events.jsonl", "stats-sections.jsonl", "continues"].map { file -> String in
        let attributes = try? FileManager.default.attributesOfItem(atPath: "\(path)/\(file)")
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? -1
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(size)@\(Int(date))"
    }.joined(separator: " ")
}

/// Every folder under `root` as its digest: from the cache where the folder's files are as they
/// were, read otherwise (and `each` told what there is so far). The folder being captured is
/// not read: its digest is the one given. The cache is written again when anything was read.
///
/// (`folderDigests` is the same, for whoever wants the folders in figures without a library.)
private func readFolders(under root: String, live: String?, liveDigest: FolderDigest?, cachePath: String?, each: ([FolderDigest]) -> Void) -> [FolderDigest] {
    var cache = cachePath.flatMap { FileManager.default.contents(atPath: $0) }.flatMap { try? JSONDecoder().decode(DigestCache.self, from: $0) } ?? DigestCache()
    if cache.version != DigestCache().version { cache = DigestCache() }
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { $0 != live && !$0.hasPrefix(".") }.sorted().reversed()
    var found: [FolderDigest] = liveDigest.map { [$0] } ?? []
    var kept = DigestCache()
    var read = 0
    for name in names {
        let path = "\(root)/\(name)"
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { continue }
        let print = fingerprint(path)
        if let entry = cache.folders[name], entry.print == print {
            // A digest kept before 2026-12-21 has no health, or the next battle's at a battle's end: its one file is
            // read for it (and when its battles ended), and not the folder whole, as a new `version` would have it (half a gigabyte, beside a capture).
            var entry = entry
            if entry.digest.healthReadAs != healthReading {
                (entry.digest.battles, entry.digest.healthReadAs) = (healthByWave(path, of: entry.digest.battles), healthReading)
                read += 1
            }
            // And one kept before 2026-12-25 may have a battle's kind from a start copy written before it: its
            // export copies' lines are read again, where a battle was seen from its start (no other can have).
            if entry.digest.kindReadAs != kindReading {
                if entry.digest.battles.contains(where: { $0.firstWave <= 10 }) { entry.digest.battles = kindsRead(path, of: entry.digest.battles) }
                entry.digest.kindReadAs = kindReading
                read += 1
            }
            found.append(entry.digest)
            kept.folders[name] = entry
            continue
        }
        guard let digest = digestFolder(path) else { continue }
        found.append(digest)
        kept.folders[name] = DigestCache.Entry(print: print, digest: digest)
        read += 1
        each(found)
    }
    if let cachePath = cachePath, read > 0 || kept.folders.count != cache.folders.count, let data = try? JSONEncoder().encode(kept) {
        try? FileManager.default.createDirectory(atPath: (cachePath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: cachePath), options: .atomic)
    }
    return found
}

/// Every run under one out/ folder. It is asked on the main thread; the folders are read on
/// another, and `changed` is called on the main thread as they come in.
@MainActor
final class RunLibrary {
    /// The folder the runs' folders are in.
    let root: String
    /// The folder being captured now, by name, when there is a capture.
    let live: String?
    /// Whether the folder being captured carries on the run before it: nil until it is known
    /// (it is known at once after a crash, and at the first wave otherwise).
    var liveJoins: Bool? = nil { didSet { if liveJoins != oldValue { restitch() } } }
    private(set) var digests: [FolderDigest] = []
    private(set) var runs: [RunSummary] = []
    private(set) var reading = false
    var changed: (() -> Void)? = nil
    /// Where the digests are kept. Nil keeps none (the tests).
    private let cachePath: String?

    /// `cacheFolder` is where the digests are kept from one start to the next; nil keeps none.
    /// `liveContinues` and `liveRelaunch` are what the folder being captured said of itself when
    /// it began (run.json): the folder it carries on, and how many starts after a crash there have been.
    init(root: String, live: String? = nil, liveContinues: String? = nil, liveRelaunch: Int = 0,
         cacheFolder: String? = NSHomeDirectory() + "/Library/Caches/towercollect") {
        self.root = (root as NSString).standardizingPath
        self.live = live
        if let folder = cacheFolder {
            let hash = SHA256.hash(data: Data(self.root.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
            cachePath = "\(folder)/run-index-\(hash).json"
        } else {
            cachePath = nil
        }
        if let live = live {
            // The folder being captured is in the list from the start, before any is read.
            digests = [FolderDigest(name: live, started: stampDate(live) ?? Date(), relaunch: liveRelaunch, continues: liveContinues, lastAt: Date())]
            restitch()
        }
    }

    private func restitch() { runs = stitchRuns(digests, live: live, liveJoins: liveJoins) }

    // MARK: A run opened to be looked at

    /// The run that has been opened, read back from its folders into a model of its own. One at
    /// a time: opening another, or closing, lets the last one go.
    private var openedRun: (id: String, model: CaptureModel)? = nil
    private var opening = 0
    /// Whether the opened run is still being read.
    private(set) var filling = false

    func opened(_ id: String) -> CaptureModel? { openedRun?.id == id ? openedRun?.model : nil }

    private func emptyModel(for run: RunSummary) -> CaptureModel {
        let model = CaptureModel()
        model.folder = "\(root)/\(run.id)"
        model.replaying = true
        model.browsing = true
        model.logLimit = 100_000
        model.notes = ["reading the run's " + (run.folders.count == 1 ? "folder" : "\(run.folders.count) folders") + "…"]
        return model
    }

    /// The model of a run, by its id: the one already open, or a new one that fills as its
    /// folders are read (on another thread) and played into it (here, a few hundred waves at
    /// a time, so a capture's own records are not kept waiting). Nil for a run that is not known.
    func open(_ id: String) -> CaptureModel? {
        if let model = opened(id) { return model }
        guard let run = runs.first(where: { $0.id == id }) else { return nil }
        opening += 1
        let token = opening
        openedRun = (id, emptyModel(for: run))
        filling = true
        let paths = run.folders.map { "\(root)/\($0)" }
        DispatchQueue.global(qos: .userInitiated).async {
            let steps = replaySteps(folders: paths)
            let log = paths.flatMap { textOfFile("\($0)/capture.log")?.split(whereSeparator: \.isNewline).map(String.init) ?? [] }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.fill(steps, log, from: 0, token: token) } }
        }
        return openedRun?.model
    }

    private func fill(_ steps: [ReplayStep], _ log: [String], from: Int, token: Int) {
        guard token == opening, let model = openedRun?.model else { return }
        if from == 0 {
            for line in log { model.log(line) }
            if let first = steps.first { model.startedAt = first.wave.at }
        }
        let to = min(steps.count, from + 400)
        for step in steps[from..<to] { model.replay(step) }
        if to < steps.count {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.fill(steps, log, from: to, token: token) } }
        } else {
            filling = false
            if steps.isEmpty { model.notes = ["the run's folders have no rows to show"] }
        }
        changed?()
    }

    /// The same, read and played at once on this thread (--browse before its first drawing, and
    /// the tests).
    func openNow(_ id: String) -> CaptureModel? {
        guard let run = runs.first(where: { $0.id == id }) else { return nil }
        opening += 1
        let model = emptyModel(for: run)
        let paths = run.folders.map { "\(root)/\($0)" }
        for path in paths {
            for line in textOfFile("\(path)/capture.log")?.split(whereSeparator: \.isNewline) ?? [] { model.log(String(line)) }
        }
        let steps = replaySteps(folders: paths)
        if let first = steps.first { model.startedAt = first.wave.at }
        for step in steps { model.replay(step) }
        openedRun = (id, model)
        filling = false
        return model
    }

    /// Lets the opened run go.
    func close() {
        guard openedRun != nil else { return }
        openedRun = nil
        opening += 1
        filling = false
    }

    /// The run a folder is part of.
    func run(of folder: String) -> RunSummary? { runs.first { $0.folders.contains(folder) } }
    var liveRun: RunSummary? { runs.first { $0.live } }

    /// Reads the folders that have changed since they were last read, on another thread.
    func refresh() {
        guard !reading else { return }
        reading = true
        let root = self.root, live = self.live, cachePath = self.cachePath
        let liveDigest = digests.first { $0.name == live }
        DispatchQueue.global(qos: .utility).async {
            // The newest folders are read first, and shown as they come in.
            let all = readFolders(under: root, live: live, liveDigest: liveDigest, cachePath: cachePath) { soFar in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.take(soFar, done: false) } }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.take(all, done: true) } }
        }
    }

    /// The same on this thread, at once (--browse and --render before their first drawing, and
    /// the tests).
    func readNow() {
        take(readFolders(under: root, live: live, liveDigest: digests.first { $0.name == live }, cachePath: cachePath) { _ in }, done: true)
    }

    private func take(_ found: [FolderDigest], done: Bool) {
        digests = found
        if done { reading = false }
        restitch()
        changed?()
    }

    /// The runs as the views are told them. The run being captured has its battles from the
    /// model, which has them to the wave; the rest are as their folders were read.
    func known(shown: String?, liveBattles: [BattleSummary]?) -> RunsKnown {
        var list = runs
        if let battles = liveBattles, let index = list.firstIndex(where: { $0.live }) {
            list[index].battles = battles
            list[index].lastAt = max(list[index].lastAt, battles.last?.lastAt ?? list[index].lastAt)
        }
        return RunsKnown(runs: list, shown: shown ?? list.first { $0.live }?.id, reading: reading)
    }
}

/// The runs there are, while a dashboard is up.
@MainActor var runLibrary: RunLibrary? = nil

/// --browse: the dashboard's model filled, at once, with the newest run there is (or the run
/// `given` is a folder of), and the library of the runs beside it. `given` may also be the
/// folder the runs are in; with none it is out/ beside the tool. Nil when there is no run.
@MainActor func openForBrowsing(_ given: String?, outFolder: String) -> RunSummary? {
    let files = FileManager.default
    let path = given.map { ($0 as NSString).standardizingPath }
    let isRun = path.map { files.fileExists(atPath: "\($0)/readings.jsonl") || files.fileExists(atPath: "\($0)/run.json") } ?? false
    let root = isRun ? (path! as NSString).deletingLastPathComponent : path ?? outFolder
    let library = RunLibrary(root: root.isEmpty ? "." : root)
    library.changed = { modelChanged() }
    library.readNow()
    guard let run = isRun ? library.run(of: (path! as NSString).lastPathComponent) : library.runs.last else { return nil }
    runLibrary = library
    let model = dashboardModel
    model.folder = "\(library.root)/\(run.id)"
    model.replaying = true
    model.browsing = true
    model.logLimit = 100_000
    let folders = run.folders.map { "\(library.root)/\($0)" }
    for folder in folders {
        for line in textOfFile("\(folder)/capture.log")?.split(whereSeparator: \.isNewline) ?? [] { model.log(String(line)) }
    }
    let steps = replaySteps(folders: folders)
    if let first = steps.first { model.startedAt = first.wave.at }
    for step in steps { model.replay(step) }
    model.runsKnown = library.known(shown: run.id, liveBattles: nil)
    return run
}

/// Starts the library of the runs beside `folder` (a run's own folder) and has it read them.
/// `live` is whether that folder is being captured now. A capture that carries on the run
/// before it has that run's earlier folders played into the dashboard's model: at once when the
/// folder says so (it was started again after a crash), and at its first wave when that wave
/// shows it (it was started again by hand, in the middle of a battle).
@MainActor func openRunLibrary(beside folder: String, live: Bool) {
    let path = (folder as NSString).standardizingPath, name = (path as NSString).lastPathComponent
    let said = live ? FileManager.default.contents(atPath: "\(path)/run.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } : nil
    let library = RunLibrary(root: (path as NSString).deletingLastPathComponent, live: live ? name : nil, liveContinues: said?["continues"] as? String,
                             liveRelaunch: (said?["relaunch"] as? [String: Any])?["count"] as? Int ?? 0)
    library.changed = { modelChanged() }
    runLibrary = library
    guard live else { return library.refresh() }
    if said?["continues"] != nil {
        library.readNow()
        if let run = library.liveRun, run.folders.count > 1 {
            dashboardModel.preload(replaySteps(folders: run.folders.filter { $0 != name }.map { "\(library.root)/\($0)" }))
            library.liveJoins = true
        }
    } else {
        library.refresh()
    }
    dashboardModel.beforeFirstWave = { wave in carryOnTheRunBefore(with: wave) }
}

/// A capture's first wave, before it is recorded. A folder not yet known to carry a run on
/// does so when its first wave is the last run's last battle met again (`carriesOn`, within
/// half an hour): the folder then says so in a file of its own, `continues`, and the run's
/// earlier folders are played into the model. Either way the wave carries the battle in hand
/// on or begins the run's next.
@MainActor func carryOnTheRunBefore(with wave: WaveRecord) {
    guard let library = runLibrary, let live = library.live else { return }
    let model = dashboardModel
    if library.liveJoins == nil {
        // The folders must have been read to tell; they are read here if they are still being read.
        if library.reading { library.readNow() }
        let next = BattleSummary(id: 0, tier: wave.tier, firstWave: wave.wave, lastWave: wave.wave, began: wave.at, lastAt: wave.at)
        if let earlier = library.runs.last(where: { !$0.live }), let before = earlier.battles.last, let last = earlier.folders.last,
           before.carriesOn(into: next, startSeen: model.sawBattleStart),
           wave.at.timeIntervalSince(before.lastAt) > 0, wave.at.timeIntervalSince(before.lastAt) <= runJoinGapSeconds {
            try? last.write(toFile: "\(library.root)/\(live)/continues", atomically: true, encoding: .utf8)
            model.preload(replaySteps(folders: earlier.folders.map { "\(library.root)/\($0)" }))
            library.liveJoins = true
        } else {
            library.liveJoins = false
        }
    }
    if library.liveJoins == true { model.joinSeam(tier: wave.tier, wave: wave.wave, startSeen: model.sawBattleStart) }
}

/// What the run a start after a crash carries on had already done, of what the options ask for
/// once: `./capture` starts the tool again with the options of the first start.
struct DoneBefore: Equatable {
    /// The tool had started a battle itself (BATTLE, a Dissonant run, a tournament, RETRY): the
    /// battle --tier or --dissonant asks for is in hand, or over.
    var battleStarted = false
    /// A tournament had been entered: its ticket is used, or was bought.
    var tournamentEntered = false
    /// A Dissonant run had been started: it is in hand, or over, and is not made again.
    var dissonantStarted = false
    /// The wave the battle last known of was to be ended at (EndWave.swift).
    var endWave: EndWaveBefore? = nil
}

/// What the run `folder` carries on had done: read from the events of the folder before it, and
/// of the folder that one carried on, and so on back to the run's first. Nil where no folder is
/// carried on: what was done is then not known.
func doneBefore(_ folder: String, now: Date = Date()) -> DoneBefore? {
    guard var before = folderCarriedOn(by: folder, now: now) else { return nil }
    let root = ((folder as NSString).standardizingPath as NSString).deletingLastPathComponent
    var done = DoneBefore()
    // (From the newest folder back to the first that says anything of an end wave or of a battle's beginning or end.)
    var last: (tier: Int?, wave: Int?) = (nil, nil), endWaveKnown = false
    for _ in 0..<100 {
        if !endWaveKnown {
            let found = endWaveLeft(in: "\(root)/\(before)/events.jsonl")
            if last.wave == nil { last = found.last }
            if found.said { (done.endWave, endWaveKnown) = (found.wave.map { EndWaveBefore(wave: $0, tier: last.tier, reached: last.wave) }, true) }
        }
        for event in jsonLines("\(root)/\(before)/events.jsonl", having: ["\"battleStarted\"", "\"tournamentEntry\""]) {
            switch event["kind"] as? String {
            case "battleStarted":
                // (One the tool only saw begin was the player's: the battle asked for is still to come. Counted
                // until 2026-12-27, it let a battle queued by --tier go at the next start.)
                if event["by"] as? String == "seen" { break }
                done.battleStarted = true
                if event["by"] as? String == "Tournament" { done.tournamentEntered = true }
                if event["by"] as? String == "Dissonant Run" { done.dissonantStarted = true }
            case "tournamentEntry":
                // (BATTLE tapped and no battle seen: a ticket may be used, or bought, and is not risked again.)
                if event["entered"] as? Bool == true || event["pressed"] as? Bool == true { done.tournamentEntered = true }
            default: break
            }
        }
        guard let run = FileManager.default.contents(atPath: "\(root)/\(before)/run.json").flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let earlier = run["continues"] as? String, earlier < before else { break }
        before = earlier
    }
    return done
}

/// What a folder's events leave of an end wave: whether they say anything of one, or of a battle that began or ended;
/// the wave set for the battle they end in, if any; and the last title since.
private func endWaveLeft(in path: String) -> (said: Bool, wave: Int?, last: (tier: Int?, wave: Int?)) {
    var said = false, wave: Int? = nil, last: (tier: Int?, wave: Int?) = (nil, nil)
    for event in jsonLines(path, having: ["\"title\"", "\"endWaveSet\"", "\"endWaveNotDone\"", "\"battleStarted\"", "\"battleEnded\""]) {
        switch event["kind"] as? String {
        case "endWaveSet": (said, wave) = (true, (event["endWave"] as? NSNumber)?.intValue)
        case "battleStarted", "battleEnded": (said, wave, last) = (true, nil, (nil, nil))
        case "endWaveNotDone": (said, wave) = (true, nil)
        default: break
        }
        guard let kind = event["kind"] as? String, kind != "battleStarted", kind != "battleEnded" else { continue }
        let title = titleTierWave(event["title"] as? String)
        if title.wave != nil { last = title }
    }
    return (said, wave, last)
}

/// When the run `folder` is of began: the start of the first of the folders it carries on, by its name. The
/// folder's own where it carries none on.
func runBegan(_ folder: String, now: Date = Date()) -> Date {
    let path = (folder as NSString).standardizingPath, root = (path as NSString).deletingLastPathComponent
    var first = (path as NSString).lastPathComponent
    if var before = folderCarriedOn(by: folder, now: now) {
        for _ in 0..<100 {
            first = before
            guard let run = FileManager.default.contents(atPath: "\(root)/\(before)/run.json").flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
                  let earlier = run["continues"] as? String, earlier < before else { break }
            before = earlier
        }
    }
    return stampDate(first) ?? now
}

/// The speed the run `folder` carries on had slowed the game from for Demon Mode's watch, where it had not set
/// it back: its last `demonModeSpeed` went to x1. Nil where it had, or where no folder is carried on.
func slowedForDemonBefore(_ folder: String, now: Date = Date()) -> Double? {
    guard let before = folderCarriedOn(by: folder, now: now) else { return nil }
    let root = ((folder as NSString).standardizingPath as NSString).deletingLastPathComponent
    guard let last = jsonLines("\(root)/\(before)/events.jsonl", having: ["\"demonModeSpeed\""]).last(where: { $0["kind"] as? String == "demonModeSpeed" }),
          let to = (last["to"] as? NSNumber)?.doubleValue, abs(to - demonWaitSpeed) < 0.001,
          let from = (last["from"] as? NSNumber)?.doubleValue, from > demonWaitSpeed else { return nil }
    return from
}

/// The folder a start of the tool after a crash carries on: the newest of the folders beside
/// its own, when that one was last written to within seven minutes (`runRelaunchGapSeconds`).
/// `./capture` starts the tool again within seconds of a crash, and within five minutes of a
/// recognition outage, so the folder before is the run it was in.
func folderCarriedOn(by folder: String, now: Date = Date()) -> String? {
    let path = (folder as NSString).standardizingPath, name = (path as NSString).lastPathComponent, root = (path as NSString).deletingLastPathComponent
    let files = FileManager.default
    let before = ((try? files.contentsOfDirectory(atPath: root)) ?? []).filter { $0 < name && !$0.hasPrefix(".") }.sorted().last {
        files.fileExists(atPath: "\(root)/\($0)/run.json") || files.fileExists(atPath: "\(root)/\($0)/events.jsonl")
    }
    guard let before = before else { return nil }
    let written = ["run.json", "readings.jsonl", "events.jsonl", "capture.log"].compactMap {
        (try? files.attributesOfItem(atPath: "\(root)/\(before)/\($0)"))?[.modificationDate] as? Date
    }.max()
    guard let last = written, now.timeIntervalSince(last) > -5, now.timeIntervalSince(last) <= runRelaunchGapSeconds else { return nil }
    return before
}
