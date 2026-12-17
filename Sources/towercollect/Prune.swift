// --prune: room made in finished runs, by taking away the pictures that only say again what the
// run's own files say.
//
// A run keeps a picture of every wave's panel under --save-all, and of its STATS count: about
// 0.7 MB each, and most of what a run's folder weighs (on 2026-12-14, 6.75 GB of the 11 GB under
// out/). Once a reading is complete the picture adds nothing to it: every figure is in
// readings.jsonl. What is taken away, in a run finished for long enough:
//
//   - a panel's picture (<time>.png) that a row of readings.jsonl names and calls complete;
//   - a STATS picture (<time>-stats.png) that a line of stats.csv names and calls complete,
//     but for every fiftieth wave's, which are kept for measuring the readers against. Only in a run
//     made with --save-all (or --keep-all): any other kept no picture of a complete count but its
//     samples, one for every fifty counts, and those are what the readers are measured by.
//
// What stays: every file that is not a picture; the picture of any reading that was not
// complete, and of any that no row names; every other kind of picture (peeks, perks, pop-ups,
// ROUND STATS, the Utility and survival screenshots); and any file out/labels.jsonl names, which
// a person has read by eye. A run pruned can no longer be read again whole (--reread, and the
// tests that hold the readers to every kept picture): that is the price of the room.

import Foundation

/// What would be taken from one run's folder.
struct PrunePlan: Equatable {
    var folder: String
    /// The pictures to take away, by name.
    var files: [String] = []
    var bytes: Int = 0
    /// The pictures that stay.
    var kept: Int = 0
}

/// How many waves apart the STATS pictures that are kept are (`--keep-stats-every`'s own default).
let pruneKeepsStatsEvery = 50

/// An age as --older-than takes it: "7d", "36h", "0d". Nil for anything else.
func pruneAge(_ text: String) -> TimeInterval? {
    guard let unit = text.last, let count = Double(text.dropLast()), count.isFinite, count >= 0 else { return nil }
    switch unit {
    case "d": return count * 86_400
    case "h": return count * 3_600
    default: return nil
    }
}

/// The names out/labels.jsonl says a person has read, by the run's folder they are in.
func labelledPictures(root: String) -> [String: Set<String>] {
    guard let text = textOfFile("\(root)/labels.jsonl") else { return [:] }
    var named: [String: Set<String>] = [:]
    for line in text.split(whereSeparator: \.isNewline) {
        guard let label = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let run = label["run"] as? String, let file = label["file"] as? String else { continue }
        named[(run as NSString).lastPathComponent, default: []].insert((file as NSString).lastPathComponent)
    }
    return named
}

/// Whether a run kept the picture of every count, by the options it was started with (run.json). Where they
/// are not known it is taken to have kept samples alone, and none of them is taken away. (The samples were
/// told by their waves until 2026-12-16, and are kept by the count of them: with a Wave Skip the fiftieth
/// is at no fiftieth wave, and a lean battle films few that are.)
func keptEveryCount(_ folder: String) -> Bool {
    guard let run = FileManager.default.contents(atPath: "\(folder)/run.json").flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
          let arguments = run["arguments"] as? [String] else { return false }
    return arguments.contains("--save-all") || arguments.contains("--keep-all")
}

/// What a run's folder can lose: read from its own readings.jsonl and stats.csv, which are what
/// say a picture's reading was complete. `labelled` are names that stay whatever they show.
func prunePlan(run folder: String, labelled: Set<String> = []) -> PrunePlan {
    var plan = PrunePlan(folder: folder)
    let files = FileManager.default
    guard let names = try? files.contentsOfDirectory(atPath: folder) else { return plan }
    // The panels' pictures of readings that were complete.
    var complete: Set<String> = []
    for line in (textOfFile("\(folder)/readings.jsonl") ?? "").split(whereSeparator: \.isNewline) {
        guard line.contains("\"file\""), let row = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              row["complete"] as? Bool == true, let file = row["file"] as? String else { continue }
        complete.insert((file as NSString).lastPathComponent)
    }
    // The STATS pictures of counts that were complete, but for every fiftieth wave's.
    let lines = (keptEveryCount(folder) ? textOfFile("\(folder)/stats.csv") ?? "" : "").split(whereSeparator: \.isNewline).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    if let header = lines.first, let fileAt = header.firstIndex(of: "file"), let waveAt = header.firstIndex(of: "wave"), let completeAt = header.firstIndex(of: "complete") {
        for line in lines.dropFirst() where line.count > max(fileAt, waveAt, completeAt) {
            guard line[completeAt] == "yes", let wave = Int(line[waveAt]), wave % pruneKeepsStatsEvery != 0, !line[fileAt].isEmpty else { continue }
            complete.insert((line[fileAt] as NSString).lastPathComponent)
        }
    }
    for name in names.sorted() where name.hasSuffix(".png") {
        let kind = rereadKind(name)
        guard kind == .panel || kind == .stats, complete.contains(name), !labelled.contains(name) else {
            plan.kept += 1
            continue
        }
        plan.files.append(name)
        plan.bytes += ((try? files.attributesOfItem(atPath: "\(folder)/\(name)"))?[.size] as? NSNumber)?.intValue ?? 0
    }
    return plan
}

/// When a run's folder was last written to, by the files a capture writes as it goes.
func runLastWritten(_ folder: String) -> Date? {
    ["readings.jsonl", "events.jsonl", "capture.log", "run.json"].compactMap {
        (try? FileManager.default.attributesOfItem(atPath: "\(folder)/\($0)"))?[.modificationDate] as? Date
    }.max()
}

/// The runs' folders under `path`: itself, when it is one; else each folder in it that is.
func prunableRuns(under path: String) -> [String] {
    let files = FileManager.default
    if files.fileExists(atPath: "\(path)/readings.jsonl") { return [path] }
    return ((try? files.contentsOfDirectory(atPath: path)) ?? []).sorted().map { "\(path)/\($0)" }.filter { files.fileExists(atPath: "\($0)/readings.jsonl") }
}

/// --prune: says what each finished run can lose and, unless it is a dry run, takes it away.
/// A run written to within `olderThan` is left as it is. Returns the plans of the runs that had
/// anything to lose.
@discardableResult
func prune(_ path: String, olderThan: TimeInterval, dryRun: Bool, now: Date = Date(), say: (String) -> Void = { print($0) }) -> [PrunePlan] {
    let root = (path as NSString).standardizingPath
    let folders = prunableRuns(under: root)
    guard !folders.isEmpty else {
        say("--prune found no run under \(root): a run's folder has readings.jsonl in it")
        return []
    }
    let labelled = labelledPictures(root: folders == [root] ? (root as NSString).deletingLastPathComponent : root)
    var plans: [PrunePlan] = [], left = 0
    for folder in folders {
        // (Ten minutes at the least, whatever was asked: a run being written is not touched.)
        guard let last = runLastWritten(folder), now.timeIntervalSince(last) >= max(600, olderThan) else { left += 1; continue }
        let plan = prunePlan(run: folder, labelled: labelled[(folder as NSString).lastPathComponent] ?? [])
        guard !plan.files.isEmpty else { continue }
        plans.append(plan)
        say(String(format: "%@  %5d pictures, %7.1f MB  (%d stay)", (folder as NSString).lastPathComponent, plan.files.count, Double(plan.bytes) / 1e6, plan.kept))
        if !dryRun { for name in plan.files { try? FileManager.default.removeItem(atPath: "\(folder)/\(name)") } }
    }
    let pictures = plans.reduce(0) { $0 + $1.files.count }, bytes = plans.reduce(0) { $0 + $1.bytes }
    say(String(format: "%@ %d pictures of complete readings in %d runs, %.2f GB.%@", dryRun ? "Would take away" : "Took away", pictures, plans.count, Double(bytes) / 1e9,
               left > 0 ? " \(left) run\(left == 1 ? "" : "s") written to too lately \(left == 1 ? "was" : "were") left as \(left == 1 ? "it is" : "they are")." : ""))
    if dryRun, pictures > 0 { say("Nothing was changed. Without --dry-run they are deleted: a run pruned cannot be read again whole (--reread).") }
    return plans
}
