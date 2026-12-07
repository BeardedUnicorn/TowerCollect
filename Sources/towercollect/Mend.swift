// --mend <dir>: a finished run's figures put right where the run's own records settle them.
//
// `auditRun` (Audit.swift) holds every figure against its witnesses. This writes what it found
// beside the run's files, which are never written to:
// - readings.mended.jsonl, stats-sections.mended.jsonl, events.mended.jsonl: the run's lines, the
//   changed ones with their figures mended and what was read kept beside them (`statsMoreMended`,
//   `sectionsMended`, a strip's `mended`, a card's `mendedFrom`). A file with nothing to change
//   is not written;
// - corrections.jsonl: a line a figure changed or only flagged: where it is, what was read, what
//   it was mended to, by which rule, and the evidence (the sweeps either side, the total).
// Deleting the four files undoes it.

import Foundation

/// How long a run's records must have stood untouched before they are mended: a run still being
/// written would be mended against sweeps it has not made yet.
let mendQuietSeconds = 600.0

private func sortedJSON(_ object: [String: Any]) -> String? {
    (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
}

/// Whether a run's records were written to in the last ten minutes.
func runMayBeLive(_ folder: String, now: Date = Date()) -> Bool {
    ["readings.jsonl", "stats-sections.jsonl", "events.jsonl"].contains { name in
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: "\(folder)/\(name)"))?[.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(changed) < mendQuietSeconds
    }
}

/// The files a run's audit would write, by name: every line of each file that changes, and the
/// corrections.
func mendedFiles(_ audit: RunAudit) -> [String: [String]] {
    var files: [String: [String]] = [:]
    for (file, original) in audit.original {
        let lines = audit.lines[file] ?? original, mended = audit.mended[file] ?? [:]
        let after = lines.enumerated().map { index, line in mended[index].flatMap(sortedJSON) ?? line }
        if after != original { files["\(file).mended.jsonl"] = after }
    }
    if !audit.findings.isEmpty {
        files["corrections.jsonl"] = audit.findings.sorted { ($0.file, $0.line, $0.path) < ($1.file, $1.line, $1.path) }.compactMap { sortedJSON($0.json) }
    }
    return files
}

/// --mend: a run's folder, or a folder of runs.
func mendCommand(_ path: String, dryRun: Bool) {
    let folders = runFolders(under: path)
    guard !folders.isEmpty else { fail("no readings.jsonl or stats-sections.jsonl in \(path), or in the folders under it.") }
    var totals: [String: AuditTally] = [:]
    var rules: [String: Int] = [:]
    var runs = 0, skipped = 0
    for folder in folders {
        let name = (folder as NSString).lastPathComponent
        if runMayBeLive(folder) {
            skipped += 1
            print(warning("\(name)  written to in the last ten minutes: it may still be running, and is left alone"))
            continue
        }
        guard let audit = auditRun(folder) else { continue }
        runs += 1
        for (family, tally) in audit.tallies { totals[family, default: AuditTally()].add(tally) }
        for finding in audit.findings { rules["\(finding.family)  \(finding.kind)  \(finding.rule)", default: 0] += 1 }
        let files = mendedFiles(audit)
        let mended = audit.findings.filter { $0.now != nil }.count
        var wrote: [String] = []
        if !dryRun {
            for (file, lines) in files {
                do {
                    try (lines.joined(separator: "\n") + "\n").write(toFile: "\(folder)/\(file)", atomically: true, encoding: .utf8)
                    wrote.append(file)
                } catch {
                    print(warning("could not write \(folder)/\(file): \(error.localizedDescription)"))
                }
            }
        }
        print("\(name)  \(mended) figure\(mended == 1 ? "" : "s") mended, \(audit.findings.count - mended) flagged"
            + (wrote.isEmpty ? "" : "  → " + wrote.sorted().joined(separator: ", ")))
    }
    print("")
    for line in auditTable(totals) { print(line) }
    print("")
    print(paint("What was found, by family, class and rule", .bold))
    for (rule, count) in rules.sorted(by: { $0.key < $1.key }) { print(String(format: "%8d  ", count) + rule) }
    print("")
    print("\(runs) run\(runs == 1 ? "" : "s")" + (skipped > 0 ? ", \(skipped) left alone" : "") + ". "
        + (dryRun ? "A dry run: nothing was written."
                  : "Written beside the originals as *.mended.jsonl and corrections.jsonl. The originals are as they were."))
}
