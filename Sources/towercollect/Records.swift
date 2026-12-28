// What is written: the CSV and JSONL lines, and which reading of a wave is the one recorded.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Vision

// MARK: - Output

func csvField(_ value: String) -> String {
    value.contains(",") || value.contains("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
}

let csvHeader = (["capturedAt", "file", "tier", "panelWave", "headerWave", "stale", "complete"]
    + enemyNames.map { "\($0.lowercased())Chance" }
    + ["basicHealth", "basicAttack", "rangedAttack", "basicSpeed", "basicMass", "activeEnemies", "spawnRate", "attackSkips", "healthSkips", "battle"])
    .joined(separator: ",")

/// `battle` is which battle of the run the row is of (the last column, so the others keep their places).
func csvLine(_ reading: Reading, capturedAt: String, file: String, battle: Int? = nil) -> String {
    func text(_ value: Int?) -> String { value.map(String.init) ?? "" }
    func cell(_ name: String, _ index: Int) -> String {
        guard let values = reading.enemies[name], values.count > index else { return "" }
        return values[index]
    }
    let fields = [capturedAt, file, text(reading.tier), text(reading.panelWave), text(reading.headerWave),
                  reading.stale ? "yes" : "no", reading.complete ? "yes" : "no"]
        + enemyNames.map { cell($0, 0) }
        + [cell("Basic", 1), cell("Basic", 2), cell("Ranged", 2), cell("Basic", 3), cell("Basic", 4),
           text(reading.activeEnemies), text(reading.spawnRate), text(reading.attackSkips), text(reading.healthSkips), text(battle)]
    return fields.map(csvField).joined(separator: ",")
}

func jsonLine(_ reading: Reading, capturedAt: String, file: String, stats: StatsReading? = nil, more: [String: Any] = [:]) -> String {
    var enemies: [String: [String: String]] = [:]
    for (name, values) in reading.enemies {
        var row: [String: String] = [:]
        for (index, value) in values.enumerated() where index < columnNames.count { row[columnNames[index]] = value }
        enemies[name] = row
    }
    var object: [String: Any] = ["capturedAt": capturedAt, "file": file, "stale": reading.stale, "complete": reading.complete, "enemies": enemies,
                                 "rowsFoundByPosition": reading.rowsFoundByPosition, "rowsReadAgain": reading.rowsReadAgain,
                                 "unsettled": reading.unsettled, "reader": reading.reader]
    if let stats = stats {
        object["stats"] = stats.texts
        // "layout": by glyph, with the recogniser failing (see StatsLayout).
        object["statsReader"] = stats.fromLayout ? "layout" : stats.byGlyph ? "glyph" : "vote"
        // The count is the last one read before the wave ended. (Runs made while the tool dwelt
        // on WAVE INFO have no such mark: their count was read as the wave began.)
        object["statsAt"] = "end"
        // The wave on the count's own title, where that is not the row's: a lean battle's count
        // is filmed at the next sample, many waves on.
        if let shown = stats.shownWave, shown != reading.panelWave { object["statsWave"] = shown }
        // The other sections on the same screenshot, as text and unchecked.
        // Their names are folded onto the game's own (StatsNames.swift); `statsMoreRaw` keeps what was read.
        if !stats.more.isEmpty {
            let names = stats.foldedMore
            namesTally.withLock { $0.add(names) }
            object["statsMore"] = names.rows
            for (name, value) in nameFields(names, raw: "statsMoreRaw", flagged: "statsMoreFlagged", aside: "statsMoreAside") { object[name] = value }
        }
        // Rows whose figure was no form the game writes, as read: not among `statsMore`.
        if !stats.moreUnread.isEmpty { object["statsMoreUnread"] = stats.moreUnread }
    }
    for (name, value) in more { object[name] = value }
    object["tier"] = reading.tier
    object["panelWave"] = reading.panelWave
    object["headerWave"] = reading.headerWave
    object["activeEnemies"] = reading.activeEnemies
    object["spawnRate"] = reading.spawnRate
    object["attackSkips"] = reading.attackSkips
    object["healthSkips"] = reading.healthSkips
    // The panel had no skip counters to read (since 2026-12-17): absent, not 0 read.
    if reading.skipsNotShown { object["skipCountersShown"] = false }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

/// A file's text, or nil when there is no file. A byte that is not UTF-8 (a line cut by a
/// crash, a stray byte in the log) becomes "�" there, and the rest of the file is still read:
/// read strictly, the whole file was dropped for that one byte.
func textOfFile(_ path: String) -> String? {
    FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
}

/// Adds a line to the end of a file, making the file if it is not there.
///
/// A file that is there and cannot be opened is left alone: it was once made anew with the one
/// line, and everything it held was gone. A write that fails (a full disk) is said once for the
/// file and the run carries on: the calls used before raised an exception Swift cannot catch,
/// which ended the program with its waiting rows unwritten.
func append(_ line: String, to path: String) {
    let data = Data((line + "\n").utf8)
    do {
        guard FileManager.default.fileExists(atPath: path) else {
            guard FileManager.default.createFile(atPath: path, contents: data) else { throw CocoaError(.fileWriteUnknown) }
            return
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { throw CocoaError(.fileWriteNoPermission) }
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    } catch {
        let first = failedWrites.withLock { $0.insert(path).inserted }
        if first { print(warning("A file of the run could not be written (\(error.localizedDescription)). What was to be written there is lost.")) }
    }
}

/// The files a write has failed for, so each is said once.
private let failedWrites = Mutex<Set<String>>([])

func describe(_ reading: Reading) -> String {
    guard reading.panelOpen else { return warning("Wave Info panel not found in the capture") }
    func chance(_ name: String) -> String { reading.enemies[name]?.first ?? "?" }
    // A zero chance is dimmed so the rows that matter stand out.
    func value(_ text: String, width: Int = 0) -> String {
        let padded = padLeft(text, width)
        return text == "0%" ? paint(padded, .dim) : padded
    }
    let separator = paint(" │ ", .dim)
    let ordinary = [("Basic", "Basic"), ("Fast", "Fast"), ("Tank", "Tank"), ("Ranged", "Ranged"), ("Prot", "Protector")]
        .map { paint($0.0, .dim) + " " + value(chance($0.1), width: 4) }.joined(separator: "  ")
    // The elite and fleet chances are part of what counts as a change, so they are shown too. The
    // three in each group are normally equal and are then shown once.
    func group(_ label: String, _ names: [String]) -> String {
        let chances = names.map(chance)
        let shown = Set(chances).count == 1 ? value(chances[0], width: 5) : chances.map { value($0) }.joined(separator: " / ")
        return paint(label, .dim) + " " + shown
    }
    let speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    var line = paint("T\(reading.tier!)", .bold, .cyan) + " " + paint("W" + padLeft(String(reading.panelWave!), 5), .bold)
    line += separator + ordinary
    for entry in chanceGroups { line += separator + group(entry.label, entry.names) }
    line += separator + paint("speed", .dim) + " " + padLeft(speed, 5)
    line += separator + paint("rate", .dim) + " " + padLeft(reading.spawnRate.map(String.init) ?? "?", 2)
    // Which reader gave this reading. Under --reader auto, "vote" marks one the matcher passed on.
    line += separator + (reading.reader == "match" ? paint("glyph", .dim) : paint("vote ", readerKind == "auto" ? .yellow : .dim))
    if !reading.complete { line += "  " + paint("✗ incomplete read", .bold, .red) }
    if reading.stale { line += "  " + paint("⚠ panel is stale: header shows \(reading.headerWave!)", .magenta) }
    return line
}



/// Writes one reading to the CSV and JSONL, with its wave's STATS reading if there is one, and
/// decides whether its screenshot is kept.
///
/// A screenshot arrives as a picture in memory, and its file is written here, only if it is kept.
/// (One that arrives as a file already written, with no picture, is deleted here if it is not.)
func record(_ reading: Reading, capturedAt: String, path: String, stats taken: StatsReading? = nil, visit: Double? = nil, image: CGImage? = nil,
            statsAt: String? = nil, waveSeconds: Double? = nil, readerSeconds: Double? = nil, skippedBefore: Int? = nil, unseenBefore: Int? = nil, passedOver: Int? = nil, passedLast: Int? = nil,
            health: WaveHealth? = nil, cash: [String: Any]? = nil, strip: [String: Any]? = nil, context: RowContext = RowContext(), stopped: Bool = false) {
    count += 1
    let changed = reading.panelOpen && reading.signature != lastSignature
    let sample = options.keepEvery > 0 && (count - 1) % options.keepEvery == 0
    // Keep a changed reading and the one before it, so each step has a before and an after.
    // An incomplete read is kept too: the screenshot is then the only record.
    let keep = options.keepAll || changed || sample || (reading.panelOpen && !reading.complete)
    if changed, lastSignature != nil {
        if let before = previousUnkept, let picture = before.image { writePNG(picture, to: before.path) }
        previousUnkept = nil
    }
    if let stale = previousUnkept, stale.image == nil { try? FileManager.default.removeItem(atPath: stale.path) }
    previousUnkept = keep ? nil : (path, image)
    if keep {
        if let image = image {
            writePNG(options.cropKept ? panelOnly(image, reading) ?? image : image, to: path)
        } else if options.cropKept {
            cropToPanel(path, reading)
        }
    }
    if reading.panelOpen { lastSignature = reading.signature }

    let name = (path as NSString).lastPathComponent
    let battle = rowBattle(reading, context: context)
    // As a tournament ends, the title of its last wave says the farm's tier (2026-12-08 23:55 and
    // 2026-12-18 20:07): the row keeps the tier of the rows before it, which the tile said too.
    let tierRead = reading.tier
    var reading = reading
    if context.tournament, let tier = context.tournamentTier, tier != reading.tier, let last = lastRowContext, last.context.tournament,
       last.context.battle == context.battle, last.tier == tier { reading.tier = tier }
    if reading.panelOpen { lastRowContext = (context, reading.tier) }
    let driverBattle = battle.flatMap { battlesApart(row: $0, driver: context.battle, wave: reading.panelWave, at: capturedAt) }
    append(csvLine(reading, capturedAt: capturedAt, file: name, battle: battle), to: csvPath)
    // How the capture went for this wave: the delay from its screenshot to this row, the time the
    // driver spent on its visit to STATS, and the drawings learned so far. Hundredths are enough.
    var about: [String: Any] = ["learned": learnedSoFar]
    let delay = shotDate(name).map { (Date().timeIntervalSince($0) * 100).rounded() / 100 }
    if let delay = delay { about["readSeconds"] = delay }
    if let visit = visit { about["tabVisitSeconds"] = (visit * 100).rounded() / 100 }
    // When the count was taken and how long the wave lasted: the count is read on the film made as
    // the wave turns (Home.swift), so it holds the first second or two of the next wave.
    if let statsAt = statsAt { about["statsCapturedAt"] = statsAt }
    // The run ended while the wave was under way: its count is part of the wave, not its end.
    if stopped, taken != nil { about["statsAt"] = "stop" }
    if let seconds = waveSeconds { about["waveSeconds"] = (seconds * 100).rounded() / 100 }
    if let seconds = readerSeconds { about["readerSeconds"] = (seconds * 1000).rounded() / 1000 }
    // Wave numbers the title jumped over to reach this wave: the game never showed them (its
    // Wave Skip card). A gap in the rows beyond this is a wave that was shown and has no row.
    if let skipped = skippedBefore, skipped > 0 { about["wavesSkippedBefore"] = skipped }
    // Wave numbers the title was found past when the driver came back to it: skipped, or played
    // while it was away.
    if let unseen = unseenBefore, unseen > 0 { about["wavesUnseenBefore"] = unseen }
    // Waves after this one that the tool passed over (`WavePass`): the row covers them too. Its
    // count and its cash are as the last of them ended, and its length is all of theirs.
    if let passed = passedOver, passed > 0 { about["wavesPassedOver"] = passed }
    if let battle = battle { about["battle"] = battle }
    if let driverBattle = driverBattle { about["driverBattle"] = driverBattle }
    if reading.tier != tierRead { about["tierRead"] = tierRead }
    // What the row is of: a tournament (whose bar is the heat's), and the speed the game ran at.
    if context.tournament { about["tournament"] = true }
    if let heat = reading.heatBarWave { about["heatBarWave"] = heat }
    if let speed = context.gameSpeed { about["gameSpeed"] = speed }
    if let multiplier = context.coinMultiplier { about["coinMultiplier"] = multiplier }
    // The tower's health, on the waves a look was made with the modal closed (HealthBar.swift).
    if let health = health { about["health"] = health.fields }
    // The cash and the coins at the wave's last reading of the top left, and the coins gained
    // since the row before (Cash.swift).
    if let cash = cash { about["cash"] = cash }
    // The tower's damage and regeneration the battle screen showed this wave (Cash.swift).
    if let strip = strip { about["towerStrip"] = strip }
    // The STATS tab's Utility section for this wave, when the driver visited it (Utility.swift).
    for (name, value) in utilityFields(for: reading, capturedAt: capturedAt) { about[name] = value }
    // Damage Taken, Bonus Health Gained, Health Regenerated and Damage Blocked (Survival.swift).
    for (name, value) in survivalFields(for: reading, capturedAt: capturedAt) { about[name] = value }
    append(jsonLine(reading, capturedAt: capturedAt, file: name, stats: taken, more: about), to: jsonPath)
    guard reading.panelOpen else {
        print(timePrefix(capturedAt) + describe(reading))
        return
    }
    // The dashboard times the waves by when each was screenshotted, not when it was read.
    var wave = waveRecord(reading)
    if let taken = stampDate(capturedAt) { wave.at = taken }
    wave.readSeconds = delay
    wave.visitSeconds = visit
    wave.learned = learnedSoFar
    wave.seconds = waveSeconds
    wave.skippedBefore = skippedBefore
    wave.unseenBefore = unseenBefore
    wave.passedOver = passedOver
    wave.tournament = context.tournament
    takeCash(cash, into: &wave)
    var counts = taken.map(statsRecord)
    counts?.passedOver = passedOver ?? 0
    counts?.passedLast = passedLast
    emit(wave: wave, stats: counts, capturedAt: capturedAt, stale: reading.stale ? reading.headerWave : nil, learned: learnedSoFar, waiting: waitingDrawings, disputed: disputedSoFar)
}

/// Which battle of the run a row is of: a wave lower than the last row's is a new battle's, and so
/// is the first row of a battle the driver counted after it saw the last one end, whatever its wave.
/// (On 2026-12-16 13:21 a battle ended at wave 1 and the next was first read at wave 2: no wave
/// fell, and the two were written as one.)
func rowBattle(_ reading: Reading, context: RowContext = RowContext()) -> Int? {
    guard reading.panelOpen, let wave = reading.panelWave else { return nil }
    let counted = context.begunAfterEnd && (lastRowContext?.context.battle).map { last in context.battle.map { $0 > last } ?? false } ?? false
    if let last = lastRowWave, wave < last || counted {
        battlesWritten += 1
        // stats.csv counts its battles by a lower wave alone (`tripFinished`). A battle counted here with no wave
        // lower is one it cannot see: it is told, and its lines from here on say the battle the rows say. (Until
        // 2026-12-27 they stayed one behind to the run's end, and `--repair` put them right afterwards.)
        if wave >= last { statsBattle = max(statsBattle, battlesWritten) }
    }
    lastRowWave = wave
    rowsWritten += 1
    return battlesWritten
}

/// The driver's battle where it is not the row's, said once each time they part. The two count a
/// new battle each their own way: a row by a lower wave on the panel, the driver by a lower title
/// (`newWave`) or the RETRY it clicked. Events, sweeps and export copies take the driver's. On
/// 2026-12-06 they went apart for a whole battle: the driver did not yet count one it had not
/// started, and every event of the second said battle 1.
func battlesApart(row: Int, driver: Int?, wave: Int?, at: String) -> Int? {
    guard let driver = driver, driver != row else {
        battlesApartSaid = nil
        return nil
    }
    if battlesApartSaid?.row != row || battlesApartSaid?.driver != driver {
        battlesApartSaid = (row, driver)
        print(timePrefix(at) + warning("The rows count battle \(row)\(wave.map { " from wave \($0)" } ?? "") and the capture counts battle \(driver): the events go by the capture's, and each row says both."))
    }
    return driver
}

/// A reading as the dashboard and the log take it: the chances as numbers, and the few other
/// values they show.
func waveRecord(_ reading: Reading) -> WaveRecord {
    var record = WaveRecord(tier: reading.tier ?? 0, wave: reading.panelWave ?? 0)
    for name in enemyNames {
        if let text = reading.enemies[name]?.first, text.hasSuffix("%"), let value = Double(text.dropLast()) { record.chances[name] = value }
    }
    record.speed = reading.enemies["Basic"].flatMap { $0.count > 3 ? $0[3] : nil } ?? "?"
    record.health = reading.enemies["Basic"].flatMap { $0.count > 1 ? $0[1] : nil }
    record.attack = reading.enemies["Basic"].flatMap { $0.count > 2 ? $0[2] : nil }
    record.spawnRate = reading.spawnRate
    record.attackSkips = reading.attackSkips
    record.healthSkips = reading.healthSkips
    record.skipsShown = !reading.skipsNotShown
    record.activeEnemies = reading.activeEnemies
    record.table = reading.enemies
    record.complete = reading.complete
    record.reader = reading.reader == "match" ? "glyph" : "vote"
    if reading.stale { record.stale = reading.headerWave ?? reading.panelWave }
    return record
}

func statsRecord(_ stats: StatsReading) -> StatsRecord {
    var record = StatsRecord(wave: stats.wave ?? 0, complete: stats.complete, byGlyph: stats.byGlyph, atEnd: true)
    for (name, text) in stats.texts { record.take(name, text) }
    record.more = stats.foldedMore.rows
    return record
}

// One reading per wave, written in order.
//
// The state below belongs to whoever records: the capture thread when it reads its own
// screenshots, the writer lane (Pipeline.swift) where the tool drives the game. Never both in one run.

/// A reading on its way to the files. `trip` is the visit to STATS made for its wave: the row
/// waits until that visit's reading has arrived, so the two are written together.
struct Row: Sendable {
    var reading: Reading
    var capturedAt: String
    var path: String
    var trip: Int?
    /// The screenshot, when it is still only in memory.
    var image: CGImage? = nil
    var queuedAt = Date()
    /// How long the reader took over it.
    var readerSeconds: Double? = nil
    /// Wave numbers the title jumped over to reach this wave (see `Driver.startNextTrip`).
    var skippedBefore: Int? = nil
    var unseenBefore: Int? = nil
    var context = RowContext()
}

/// A row waits this long for its STATS reading, from when its trip ended (or, before that, from
/// when it was queued), then is written without one.
let longestWaitForStats = 90.0
/// A lean battle's row waits for its trip to end, at the next film many waves on, at most this long.
/// (It was held to the 90 seconds above from when it was queued, and nearly every lean count came
/// after its row had gone: a `lateStats` line, which the summary and the dashboard do not read.)
let longestWaitForLeanTrip = 1800.0

func flushHeld() {
    if let held = heldIncomplete { queue(held) }
    heldIncomplete = nil
}

/// One reading per wave: the first complete read of each wave is written, and every later look at
/// the same wave is discarded. A wave that never reads completely is written as incomplete.
func recordOncePerWave(_ reading: Reading, capturedAt: String, path: String, trip: Int? = nil, image: CGImage? = nil, readerSeconds: Double? = nil,
                       skippedBefore: Int? = nil, unseenBefore: Int? = nil, context: RowContext = RowContext()) {
    guard reading.panelOpen, let tier = reading.tier, let wave = reading.panelWave else {
        try? FileManager.default.removeItem(atPath: path)
        return
    }
    // A boss wave, for Demon Mode's timing (DemonMode.swift); taken by the driver with the counts.
    if options.stats, (waveRecord(reading).chances["Boss"] ?? 0) > 0 { bossSightings.withLock { $0.append(wave) } }
    // And what one hit of the wave's Basic enemies is, for a tower that one would end.
    if options.stats, let attack = waveRecord(reading).attack.flatMap(panelAmount) { attackSightings.withLock { $0.append(AttackSighting(wave: wave, attack: attack)) } }
    // Another wave, or the same tier and wave of another battle: a battle that ended at wave 1 is followed by
    // one whose first row is wave 1 too. (By the tier and the wave alone until 2026-12-27, that row was a second
    // look at a wave already written: it was dropped and its picture deleted. Seen in the code; no run kept
    // shows it.)
    let otherBattle = context.battle != nil && watchedBattle != nil && context.battle != watchedBattle
    if watchedWave == nil || watchedWave!.tier != tier || watchedWave!.wave != wave || otherBattle {
        flushHeld()
        watchedWave = (tier, wave)
        watchedWaveWritten = false
    }
    if let battle = context.battle { watchedBattle = battle }
    let row = Row(reading: reading, capturedAt: capturedAt, path: path, trip: trip, image: image, readerSeconds: readerSeconds, skippedBefore: skippedBefore, unseenBefore: unseenBefore, context: context)
    if watchedWaveWritten {
        try? FileManager.default.removeItem(atPath: path)
    } else if reading.complete {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = nil
        queue(row)
        watchedWaveWritten = true
    } else {
        if let held = heldIncomplete { try? FileManager.default.removeItem(atPath: held.path) }
        heldIncomplete = row
    }
}

/// A settled reading joins the rows waiting to be written.
func queue(_ row: Row) {
    waitingRows.append(row)
    // A row that waits for its wave to end is shown on the dashboard now; the same wave comes
    // again, with its count, when the row is written.
    if row.trip != nil, outputView == .dashboard {
        var wave = waveRecord(row.reading)
        if let taken = stampDate(row.capturedAt) { wave.at = taken }
        wave.tournament = row.context.tournament
        onMain { dashboardModel.record(wave) }
    }
    writeReadyRows()
}

/// Writes the rows at the front that have their STATS reading, or will never have one. Rows are
/// only ever written from the front, so the files stay in wave order whatever order the readers
/// finish in. `force` writes everything: the run is ending.
func writeReadyRows(force: Bool = false) {
    while let first = waitingRows.first {
        let ended = first.trip.flatMap { tripEndedAt[$0] }
        let waited = Date().timeIntervalSince(ended ?? first.queuedAt)
        let ready = force || first.trip == nil || (finishedTrips.contains(first.trip!) && !visitsUnderWay.contains(first.trip!))
            || waited > (first.context.lean && ended == nil ? longestWaitForLeanTrip : longestWaitForStats)
        guard ready else { return }
        waitingRows.removeFirst()
        var stats: StatsReading? = nil
        var statsAt: String? = nil
        if let tier = first.reading.tier, let wave = first.reading.panelWave {
            let key = "\(tier)|\(wave)"
            // A wave lower than the last row's begins a new battle. The counts still waiting
            // from before this row's trip are the last battle's: one of them is for a wave this
            // battle will come to (same tier, same number), and was once written with it.
            if let trip = first.trip, let last = lastRowWave, wave < last {
                for (waiting, meta) in statsMeta where meta.trip < trip {
                    statsByWave[waiting] = nil
                    statsMeta[waiting] = nil
                }
            }
            stats = statsByWave.removeValue(forKey: key)
            statsAt = statsMeta.removeValue(forKey: key)?.at
            // Readings for waves already written will never be asked for.
            statsByWave = statsByWave.filter { $0.value.tier != tier || ($0.value.wave ?? 0) > wave }
            statsMeta = statsMeta.filter { statsByWave[$0.key] != nil }
        }
        let visit = first.trip.flatMap { visitSeconds[$0] }
        let seconds = first.trip.flatMap { tripSeconds[$0] }
        let passed = first.trip.flatMap { tripPassedOver[$0] }
        let passedLast = first.trip.flatMap { tripPassedLast[$0] }
        if let trip = first.trip {
            visitSeconds = visitSeconds.filter { $0.key > trip }
            tripSeconds = tripSeconds.filter { $0.key > trip }
            tripPassedOver = tripPassedOver.filter { $0.key > trip }
            tripPassedLast = tripPassedLast.filter { $0.key > trip }
            tripEndedAt = tripEndedAt.filter { $0.key > trip }
        }
        record(first.reading, capturedAt: first.capturedAt, path: first.path, stats: stats, visit: visit, image: first.image,
               statsAt: stats == nil ? nil : statsAt, waveSeconds: seconds, readerSeconds: first.readerSeconds, skippedBefore: first.skippedBefore,
               unseenBefore: first.unseenBefore, passedOver: passed, passedLast: passedLast, health: first.trip.flatMap { healthLog.take($0) }, cash: first.trip.flatMap { cashLog.take($0) },
               strip: first.trip.flatMap { stripLog.take($0) }, context: first.context, stopped: first.trip.map { stoppedTrips.contains($0) } ?? false)
        // Written before its wave's count came (the wait ran out): the count is still on its
        // way through the STATS lane, and is written as a line of its own when it arrives.
        if stats == nil, !force, let trip = first.trip, !finishedTrips.contains(trip), let tier = first.reading.tier, let wave = first.reading.panelWave {
            rowsWithoutStats[trip] = (battlesWritten, tier, wave)
            rowsWithoutStats = rowsWithoutStats.filter { $0.key > trip - 2000 }
        }
    }
}

/// A STATS reading that came after its wave's row was written, as a line of readings.jsonl of
/// its own: `"kind": "lateStats"`, with the battle, tier and wave of the row it belongs to and
/// the fields the row would have carried. (It was once dropped: on 2026-12-03 the STATS lane
/// fell minutes behind on a Mac that had slowed, and 123 rows went without counts that stats.csv
/// has.) It has no `panelWave`, so whoever reads the rows by that does not take it for one.
func lateStatsLine(_ stats: StatsReading, battle: Int, tier: Int, wave: Int, statsAt: String, waveSeconds: Double?, passedOver: Int? = nil, confirmedBy: String? = nil) -> String {
    var object: [String: Any] = ["kind": "lateStats", "battle": battle, "tier": tier, "wave": wave, "stats": stats.texts,
                                 "statsReader": stats.fromLayout ? "layout" : stats.byGlyph ? "glyph" : "vote", "statsAt": "end", "statsCapturedAt": statsAt]
    if let shown = stats.shownWave, shown != wave { object["statsWave"] = shown }
    if let by = confirmedBy { object["confirmedBy"] = by }
    // Folded onto the game's own names, as a row's are (`jsonLine`).
    if !stats.more.isEmpty {
        let names = stats.foldedMore
        namesTally.withLock { $0.add(names) }
        object["statsMore"] = names.rows
        for (name, value) in nameFields(names, raw: "statsMoreRaw", flagged: "statsMoreFlagged", aside: "statsMoreAside") { object[name] = value }
    }
    if !stats.moreUnread.isEmpty { object["statsMoreUnread"] = stats.moreUnread }
    if let seconds = waveSeconds { object["waveSeconds"] = (seconds * 100).rounded() / 100 }
    if let passed = passedOver, passed > 0 { object["wavesPassedOver"] = passed }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}


/// One of a wave's STATS screenshots has been read. Every one is read; the one kept is the last
/// that read completely (the count as the wave ended), or the last of all if none did. The
/// screenshot of a reading that is not kept, or is replaced, is deleted.
func statsRead(_ stats: StatsReading, trip: Int, capturedAt: String, name: String, path: String?, crop: CGRect? = nil, image: CGImage? = nil) {
    // A screenshot still only in memory has no file to delete: letting go of it is enough.
    if let kept = tripStats[trip], kept.stats.complete, !stats.complete {
        if let path = path, image == nil { try? FileManager.default.removeItem(atPath: path) }
        return
    }
    if let old = tripStats[trip], let path = old.path, old.image == nil { try? FileManager.default.removeItem(atPath: path) }
    tripStats[trip] = (stats, capturedAt, name, path, crop, image)
}

/// How many STATS screenshots a run keeps because a row beside the counts went unread.
let statsUnreadKeptAtMost = 200

/// Whether a complete reading's screenshot is kept all the same, cut down to the list: every
/// `every`th wave's (a sample of the readings that passed, which nothing else keeps a picture of:
/// until 2026-12-07 the only STATS pictures a run kept were of the readings that failed, and how
/// often a reading that passed was wrong could not be measured), and one with a row that went
/// unread (`StatsReading.moreUnread`), up to `statsUnreadKeptAtMost` a run.
func statsSampleDue(wave: Int, every: Int, unread: Bool, keptUnread: Int) -> Bool {
    (every > 0 && wave % every == 0) || (unread && keptUnread < statsUnreadKeptAtMost)
}

/// A wave is over. Its kept STATS reading is written to stats.csv and waits for the wave's row;
/// its screenshot stays when every one is kept, when it did not read completely (it is then
/// the only record), and when it is one of the sample (`statsSampleDue`).
func tripFinished(_ trip: Int, seconds: Double? = nil) {
    if let seconds = seconds { tripSeconds[trip] = seconds }
    if let kept = tripStats.removeValue(forKey: trip) {
        if let path = kept.path {
            statsWaves += 1
            let unread = !kept.stats.moreUnread.isEmpty
            let sampled = kept.stats.complete && !options.keepAll && statsSampleDue(wave: statsWaves, every: options.keepStatsEvery, unread: unread, keptUnread: statsKeptUnread)
            if sampled, unread { statsKeptUnread += 1 }
            if options.keepAll || !kept.stats.complete || sampled {
                // A sampled screenshot is always cut down to the list: it is there to be read by a person.
                let crop = options.cropKept || sampled
                if let image = kept.image {
                    writePNG(crop ? kept.crop.flatMap { cropped(image, to: $0) } ?? image : image, to: path)
                } else if crop, let box = kept.crop {
                    cropFile(path, to: box)
                }
            } else if kept.image == nil {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
        if !FileManager.default.fileExists(atPath: statsCsvPath) { append(statsCsvHeader, to: statsCsvPath) }
        // A wave lower than the last count's is a new battle's, as with the rows.
        if let wave = kept.stats.wave {
            if let last = lastStatsWave, wave < last { statsBattle += 1 }
            lastStatsWave = wave
        }
        append(statsCsvLine(kept.stats, capturedAt: kept.capturedAt, file: kept.name, battle: statsBattle), to: statsCsvPath)
        // The screenshot's name begins with when it was taken, to the millisecond.
        let at = kept.name.hasSuffix("-stats.png") ? String(kept.name.dropLast("-stats.png".count)) : kept.capturedAt
        unconfirmedCount = kept.stats.complete ? nil : (kept.stats, at, seconds ?? tripSeconds[trip])
        if kept.stats.complete, let tier = kept.stats.tier, let wave = kept.stats.wave {
            if let late = rowsWithoutStats[trip], late.tier == tier, late.wave == wave {
                // Its row has gone out without it.
                append(lateStatsLine(kept.stats, battle: late.battle, tier: tier, wave: wave, statsAt: at, waveSeconds: seconds ?? tripSeconds[trip],
                                     passedOver: tripPassedOver[trip]), to: jsonPath)
                if !lateStatsSaid {
                    lateStatsSaid = true
                    print(timePrefix(kept.capturedAt) + warning("STATS is being read later than its waves are written (W\(wave)'s count came after its row). "
                        + "Such counts are written as lines of their own."))
                }
            } else {
                statsByWave["\(tier)|\(wave)"] = kept.stats
                statsMeta["\(tier)|\(wave)"] = (trip, at)
            }
        } else {
            // A complete reading goes out with its wave; an incomplete one is reported here.
            emitIncomplete(stats: statsRecord(kept.stats), detail: stripColor(describe(kept.stats)).trimmingCharacters(in: .whitespaces))
        }
    }
    rowsWithoutStats[trip] = nil
    finishedTrips.insert(trip)
    writeReadyRows()
}

/// How long a wave lasted, said by the driver as the wave ends, and how many waves after it were
/// passed over before the next was filmed (the length is theirs too). It comes straight to the
/// writer: it once came behind the wave's STATS screenshots, and a row written before they were read
/// went without it.
func tripLasted(_ trip: Int, seconds: Double, passedOver: Int = 0, through: Int? = nil) {
    tripSeconds[trip] = seconds
    tripEndedAt[trip] = Date()
    if passedOver > 0 { tripPassedOver[trip] = passedOver }
    if passedOver > 0, let through = through { tripPassedLast[trip] = through }
}

/// The battle has ended and its ROUND STATS says how many enemies it had (`total`, of the battle
/// ending at `wave`). The last count kept, if it did not read completely and says the same of the
/// same wave, was right: it is written for its row as a `lateStats` line with
/// `"confirmedBy": "roundStats"`. (The last count of the battle of 2026-12-04 08:21, 176618, was
/// what ROUND STATS said, and was left out of its row: the Scatters' splits it stood above its
/// type rows by had grown on that last look, and a new gap waits for a second look.)
func confirmLastCount(total: Double, wave: Int?) {
    defer { unconfirmedCount = nil }
    guard let count = unconfirmedCount, count.stats.value("Total Enemies") == total, let tier = count.stats.tier,
          let counted = count.stats.wave, wave.map({ $0 == counted }) ?? true else { return }
    // The battle is over, so no other reading of its last wave comes: its row, held for one, is
    // written first, so the line that confirms its count comes after it (`readRun` looks back).
    flushHeld()
    writeReadyRows()
    append(lateStatsLine(count.stats, battle: max(1, battlesWritten), tier: tier, wave: counted, statsAt: count.at, waveSeconds: count.seconds,
                         confirmedBy: "roundStats"), to: jsonPath)
}

/// The run is ending: every wave still under way is over.
func finishEveryTrip() {
    stoppedTrips.formUnion(tripStats.keys)
    for trip in tripStats.keys.sorted() { tripFinished(trip) }
}

/// One reading for a wave, and whether it is the wave's last. (What a test hands the writer.)
func statsArrived(_ stats: StatsReading, trip: Int, final: Bool) {
    statsRead(stats, trip: trip, capturedAt: "", name: "", path: nil)
    if final { tripFinished(trip) }
}

/// The driver has left STATS for WAVE INFO, and come back after so many seconds.
func visitBegan(_ trip: Int) { visitsUnderWay.insert(trip) }
func visitEnded(_ trip: Int, seconds: Double) {
    visitsUnderWay.remove(trip)
    visitSeconds[trip, default: 0] += seconds
    writeReadyRows()
}

