// Copies of the game's export (tool_export.json), kept in the run's folder under exports/: one
// when a battle starts, one each time the game rewrites the file, one when the battle ends. A
// run then carries the account it was played with: the cards and their presets, the workshop,
// the labs, and every stat's in-run level. The game's file is only read; nothing else of the
// game's is. Where the file is looked for and how a rewrite is noticed are Upgrades.swift's
// (`findGameExport`, `modifiedAt`).

import CryptoKit
import Foundation

/// Why a copy was taken.
enum ExportCopyReason: String, Sendable {
    case start, rewrite, end
}

/// One copy kept, as `exportSaved` in events.jsonl says it.
struct ExportCopy: Sendable, Equatable {
    var why: ExportCopyReason
    var battle: Int
    /// The copy, from the run's folder ("exports/b1-2026-12-03T03-13-52-481-start.json").
    var file: String
    /// When the export says it was written (its `ExportedAt`), else when its file was.
    var exportedAt: String
    /// How old the export was when it was copied, by its file's time.
    var ageSeconds: Int
    var cardPreset: String?
    var bytes: Int
    /// Whether the battle the export is of is a Dissonant run: the tab it goes without
    /// ("Utility"), "" for a usual battle, and nil where the export does not say (an older
    /// game's, or one written with no battle on).
    var dissonant: String? = nil

    var fields: [String: Any] {
        var fields: [String: Any] = ["why": why.rawValue, "battle": battle, "file": file, "exportedAt": exportedAt,
                                     "ageSeconds": ageSeconds, "bytes": bytes]
        if let preset = cardPreset { fields["cardPreset"] = preset }
        if let tab = dissonant { fields["dissonant"] = tab.isEmpty ? false as Any : tab }
        return fields
    }
}

/// What became of one try at a copy.
enum ExportCopyOutcome: Sendable, Equatable {
    case saved(ExportCopy)
    /// The export's bytes are those of the last copy kept (`file`): nothing new is stored.
    case unchanged(file: String, ageSeconds: Int)
    /// No export was found. `first` once a run, for it to be said once.
    case missing(first: Bool)
    /// The file could not be read as JSON (the game may be part-way through writing it), or the
    /// copy could not be written. The next look tries again.
    case failed(String)
}

/// Keeps the copies. It belongs to the thread that works the game.
final class ExportKeeper: @unchecked Sendable {
    /// The run's folder; the copies go in `exports/` under it.
    let folder: String
    /// Finds the export when its path is not known yet.
    let find: () -> String?
    private(set) var path: String?
    /// The file's time when it was last copied (or found unchanged).
    private(set) var seenModified: Date? = nil
    private var lastHash: String? = nil
    private var lastFile: String? = nil
    private var missingSaid = false
    private var searchedAt: Date? = nil

    init(folder: String, path: String? = nil, find: @escaping () -> String? = { findGameExport() }) {
        self.folder = folder
        self.path = path
        self.find = find
    }

    /// The export's path, looked for again at most once a minute while it is not known.
    private func located(now: Date, search: Bool) -> String? {
        if let path = path { return path }
        guard search || searchedAt.map({ now.timeIntervalSince($0) >= 60 }) ?? true else { return nil }
        searchedAt = now
        path = find()
        return path
    }

    /// Between a battle's start and end: copies the export if it has been written since the last
    /// copy. One `stat` when it has not, so it can be asked on every look. Nil when there is
    /// nothing to say.
    func poll(battle: Int, now: Date = Date()) -> ExportCopyOutcome? {
        guard let path = located(now: now, search: false), let at = modifiedAt(path), at != seenModified else { return nil }
        let outcome = keep(.rewrite, battle: battle, now: now)
        if case .unchanged = outcome { return nil }
        return outcome
    }

    /// Copies the export as it is now.
    func keep(_ why: ExportCopyReason, battle: Int, now: Date = Date()) -> ExportCopyOutcome {
        guard let path = located(now: now, search: why != .rewrite), let modified = modifiedAt(path) else {
            let first = !missingSaid
            missingSaid = true
            return .missing(first: first)
        }
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failed(exportReadRefused(path) ? exportRefusedText : "The game's export could not be read")
        }
        let age = max(0, Int(now.timeIntervalSince(modified).rounded()))
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if hash == lastHash, let file = lastFile {
            seenModified = modified
            return .unchanged(file: file, ageSeconds: age)
        }
        let export = parseGameExport(root, path: path, writtenAt: modified)
        // Found in a battle, and written with no round on: the game wrote it at the main menu before the battle
        // (as the capture set the perks there, on 2026-12-28), and no look fell between that and the battle's
        // start. It is the export as it stood before the battle, which is what a start copy is, and is kept as
        // one. Until 2026-12-28 it was kept as a rewrite of the battle: out/2026-12-28T01-03-02 has
        // "b2-…-rewrite.json" under a Tier 15 battle's first wave, saying Tier 7 and wave 0.
        let why = why == .rewrite && export.roundActive == false ? ExportCopyReason.start : why
        let file = "exports/b\(battle)-\(exportCopyStamp(now))-\(why.rawValue).json"
        do {
            try FileManager.default.createDirectory(atPath: "\(folder)/exports", withIntermediateDirectories: true)
            try data.write(to: URL(fileURLWithPath: "\(folder)/\(file)"))
        } catch {
            return .failed("A copy of the game's export could not be written: \(error.localizedDescription)")
        }
        seenModified = modified
        lastHash = hash
        lastFile = file
        // For a phone: the game's card presets and the one in use, whether or not the run buys
        // upgrades (which is where they were told from before).
        // Whether the battle in hand is a Dissonant run, and the tab it goes without: the export's
        // word stands for a battle the tool started and for one it only met.
        if export.saysDissonance, export.roundActive != false {
            remoteFacts.withLock { $0.dissonant = export.dissonant?.name }
        }
        if !export.cardPresetNames.isEmpty {
            remoteFacts.withLock {
                $0.cardPresets = export.cardPresetNames
                if let preset = export.withCardsNow().cardPreset { $0.cardPreset = preset }
            }
        }
        if !export.workshopPresetNames.isEmpty {
            remoteFacts.withLock {
                $0.workshopPresets = export.workshopPresetsSaved
                if let preset = export.workshopPreset { $0.workshopPreset = preset }
            }
        }
        if let build = export.gameVersion { gameBuild = build }
        // The account's tournaments, and the league a tournament battle in hand is of.
        if let tournaments = export.tournaments {
            remoteFacts.withLock {
                $0.tournaments = tournaments
                if $0.league == nil || !$0.tournament { $0.league = tournaments.league }
            }
        }
        return .saved(ExportCopy(why: why, battle: battle, file: file, exportedAt: export.exportedAt ?? isoTime(modified),
                                 ageSeconds: age, cardPreset: export.cardPreset, bytes: data.count,
                                 dissonant: export.battleKindSaid))
    }
}

/// A time as the copies' names carry it, to the millisecond ("2026-12-03T03-13-52-481").
func exportCopyStamp(_ date: Date) -> String {
    "\(stamp(date))-\(String(format: "%03d", Int(date.timeIntervalSince1970 * 1000) % 1000))"
}

/// A time as the export writes its own ("2026-12-04T01:30:20.821Z").
func isoTime(_ date: Date) -> String {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return iso.string(from: date)
}

/// The run's keeper, made when the first copy is asked for. The capture thread's.
nonisolated(unsafe) private var exportKeeper: ExportKeeper? = nil
private func runExportKeeper() -> ExportKeeper {
    if let keeper = exportKeeper { return keeper }
    // --upgrades has looked for the export already: the same path serves both.
    let keeper = ExportKeeper(folder: outDir, path: driver.upgrades?.exportPath, find: { driver.upgrades?.exportPath ?? findGameExport() })
    exportKeeper = keeper
    return keeper
}

/// Says an outcome in the log and writes it to events.jsonl: `exportSaved` for a copy,
/// `exportUnchanged` when a battle's start or end found the bytes already kept, `exportMissing`
/// once when there is no export. A failure is tried again at the next look, and said once.
nonisolated(unsafe) private var exportFailureSaid = false
private func report(_ outcome: ExportCopyOutcome, why: ExportCopyReason, battle: Int, cards: StartCopyCards = .ifOfThisBattle) {
    switch outcome {
    case .saved(let copy):
        exportFailureSaid = false
        print(timePrefix(stamp()) + // (Short since 2026-12-24: it is said every five minutes. The file, its age and its size are in the `exportSaved` event.)
        paint("⇩ Game export saved (battle \(copy.battle))", .dim))
        recordEvent("exportSaved", copy.fields)
        // The copy, parsed once for both that ask (it was parsed twice: 380 kB each time).
        guard let export = readGameExport("\(outDir)/\(copy.file)") else { break }
        // The labs are the account's, whichever battle the copy is of (MissileBarrage.swift).
        noteBarrageLab(export)
        // And so are the Vault's automations and the order of the life saves (LifeSaves.swift).
        noteLifeSaves(export, ageSeconds: copy.ageSeconds)
        // A start copy is the export as it stood before the battle: of the cards it says only what
        // `startCopySaysCards` lets by. (One found in the battle and kept as its start copy says the cards the
        // battle has: the copy taken as the capture left the main menu has all that was written before the cards
        // were set there, and this one was written after it.)
        if why != .start || startCopySaysCards(export, cards, wave: driver.waveNow) {
            // Whether the card preset in use has Second Wind and Demon Mode (DemonMode.swift).
            noteCardsInUse(export, ageSeconds: copy.ageSeconds)
            // And whether the cards to be swapped after Demon Mode can be (CardSwap.swift).
            if copy.ageSeconds <= Int(exportStaleAfter) { driver.cardSwap.note(export, catalog: cardCatalog) }
        }
        // A rewrite of the battle under way lists the perks it has taken: the bar's count is
        // set beside it. (With --upgrades the export has been read already; this is then a no-op.)
        if copy.why == .rewrite, exportBelongs(export, battleBegan: nil, tier: nil, wave: driver.waveNow) {
            reconcilePerks(with: export)
        }
    case .unchanged(let file, let age):
        recordEvent("exportUnchanged", ["why": why.rawValue, "battle": battle, "file": file, "ageSeconds": age])
        // A battle begun by RETRY has the cards of the one before, and the copy kept at its end seconds ago says
        // them: noted for this battle too. (Nothing was, the bytes being the same, and the cards had been let go
        // as the battle began: for up to five minutes Demon Mode was not known to be in the preset or not, and a
        // lean farm filmed every wave until the game's next export. Until 2026-12-27.)
        if why == .start, case .asBefore = cards, let export = readGameExport("\(outDir)/\(file)") {
            noteCardsInUse(export, ageSeconds: age)
            if age <= Int(exportStaleAfter) { driver.cardSwap.note(export, catalog: cardCatalog) }
        }
    case .missing(let first):
        guard first else { return }
        print(timePrefix(stamp()) + warning("The game's export was not found: no copies of it are kept until it is."))
        recordEvent("exportMissing", ["why": why.rawValue, "battle": battle])
    case .failed(let text):
        guard !exportFailureSaid else { return }
        exportFailureSaid = true
        print(timePrefix(stamp()) + warning("\(text). It is tried again at the next look."))
    }
}

/// What a battle's start copy may say of the cards the battle has. The game writes no export as a
/// battle starts, so the copy is of what came before it, and the cards change only between
/// battles: at the main menu, by the player or by the capture.
enum StartCopyCards: Sendable {
    /// Started by RETRY on the box the last battle ended on: the cards are that battle's.
    case asBefore
    /// A battle the capture set up or met: the copy counts when it is of that battle.
    case ifOfThisBattle
    /// Started from the main menu, a moment ago: no export has been written since.
    case notKnown
}

/// Whether a start copy is gone by for the cards in use (Demon Mode's watch, the card swap). Until
/// 2026-12-25 it always was, when under six minutes old. An export written at the main menu or
/// in the battle before then said the card preset before the one the battle was started with, and
/// the watch was off until the game next wrote one: in out/2026-12-24T18-42-05 it said Farm with
/// the battle on Rush, Second Wind fired at 18:44:13, and the watch came on at 18:44:58 (the same
/// in the runs of 2026-12-23 11:39 and 2026-12-24 19:24). With the cards not known the watch is
/// on, as it is with no export at all, and the screen decides.
func startCopySaysCards(_ export: GameExport, _ cards: StartCopyCards, wave: Int?) -> Bool {
    switch cards {
    case .asBefore: return true
    case .notKnown: return false
    case .ifOfThisBattle: return wave != nil && exportBelongs(export, battleBegan: nil, tier: nil, wave: wave)
    }
}

/// A battle has started or ended: the export is copied as it stands. Only the thread that works
/// the game calls this. It never stops a capture: whatever goes wrong is said and passed over.
/// `cards` is for a start copy (`StartCopyCards`).
func keepExport(_ why: ExportCopyReason, cards: StartCopyCards = .ifOfThisBattle) {
    guard !outDir.isEmpty else { return }
    report(runExportKeeper().keep(why, battle: driver.battles), why: why, battle: driver.battles, cards: cards)
}

/// On every look: a copy when the game has rewritten its export.
func keepExportIfRewritten() {
    guard !outDir.isEmpty, let outcome = runExportKeeper().poll(battle: driver.battles) else { return }
    report(outcome, why: .rewrite, battle: driver.battles)
}
