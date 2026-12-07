// Counts, family by family, how many of the figures every run recorded fail what the run's own
// records can hold them against (`Audit.swift`): the forms the game writes, a share's total, the
// sweep filmed with a screenshot, the readings either side.
//
// The runs are a player's own game and are not in the repository, so the test runs only when
// TOWER_FIXTURES_ROOT names the folder the runs' folders are in (or one run's folder):
//
//   TOWER_FIXTURES_ROOT=$PWD/out TOWER_ACCURACY_OUT=/tmp/field-accuracy \
//     swift test -c release -Xswiftc -enable-testing --filter FieldAccuracyTests
//
// TOWER_ACCURACY_OUT names a folder for report.txt, fields.csv (a line a run and family, and the
// totals) and suspects.jsonl (every figure found, mended or only flagged). Nothing is written to
// the runs' folders.
//
// What it counts is a floor: a figure that is a form the game writes and that no witness
// contradicts is not counted, right or wrong. `labels.jsonl` in the root, when there is one,
// measures the rest: a line a figure a person read off a kept picture,
//   {"run": "2026-12-06T15-45-58", "file": "readings", "line": 1500, "path": "statsMore/Coins/Coins Earned", "truth": "3.40B"}
// and the test says how many of them the record has right, and how many the mend puts right.

import Foundation
import Testing
@testable import towercollect

private let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

extension SharedStateTests {
@Suite struct FieldAccuracyTests {
    @Test(.enabled(if: root != nil, "set TOWER_FIXTURES_ROOT to the folder of run folders"))
    func everyFamilyOfFiguresIsHeldAgainstItsWitnesses() throws {
        let root = try #require(root)
        let manager = FileManager.default
        let out = ProcessInfo.processInfo.environment["TOWER_ACCURACY_OUT"]
        if let out { try manager.createDirectory(atPath: out, withIntermediateDirectories: true) }
        let folders = runFolders(under: root)
        try #require(!folders.isEmpty, "no run folders in \(root)")

        var report: [String] = []
        func say(_ line: String = "") { report.append(line); print(line) }
        var totals: [String: AuditTally] = [:]
        var csv = ["run,family,fields,malformed,unknownLabel,contradicted,suspect,certain,witnessed,flagged,witnessedFields"]
        var suspects: [String] = []
        var rules: [String: Int] = [:]
        var rows = 0, rowsWithSweep = 0
        var audits: [String: RunAudit] = [:]
        // Mends made again with the sweeps hidden, where the sweeps before and after show the same
        // figure and so say what it was: how often the text and the share alone are right.
        var blind: [String: (right: Int, wrong: Int)] = [:]
        var blindWrong: [String] = []
        func csvLine(_ run: String, _ family: String, _ tally: AuditTally) -> String {
            "\(run),\(family),\(tally.fields),\(tally.malformed),\(tally.unknownLabel),\(tally.contradicted),\(tally.suspect),\(tally.certain),\(tally.witnessed),\(tally.flagged),\(tally.witnessedFields)"
        }
        for folder in folders {
            guard let audit = auditRun(folder) else { continue }
            rows += audit.rows
            rowsWithSweep += audit.rowsWithSweep
            for family in auditFamilies {
                guard let tally = audit.tallies[family] else { continue }
                totals[family, default: AuditTally()].add(tally)
                csv.append(csvLine(audit.run, family, tally))
            }
            for finding in audit.findings {
                rules["\(finding.family)  \(finding.kind)  \(finding.rule)", default: 0] += 1
                if finding.family == "statsMore", let seen = finding.evidence["sweepBefore"], let next = finding.evidence["sweepAfter"],
                   FigureFormat.compact(seen) == FigureFormat.compact(next) {
                    let total = finding.evidence["totalEnemies"].flatMap { figureRange($0) }
                    if let alone = mendFigure(finding.was, FigureWitness(total: total)) {
                        let right = FigureFormat.compact(alone.now) == FigureFormat.compact(seen)
                        var count = blind["\(alone.kind)  \(alone.rule)"] ?? (0, 0)
                        if right { count.right += 1 } else { count.wrong += 1; blindWrong.append("\(finding.was) mended to \(alone.now) by \(alone.rule); both sweeps have \(seen)") }
                        blind["\(alone.kind)  \(alone.rule)"] = count
                    }
                }
                var fields = finding.json
                fields["run"] = audit.run
                if let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) { suspects.append(text) }
            }
            audits[audit.run] = audit
            print("audited \(audit.run): \(audit.findings.count) found")
        }
        for family in auditFamilies { if let tally = totals[family] { csv.append(csvLine("all", family, tally)) } }

        say("Runs: \(folders.count) under \(root)")
        say("Wave rows: \(rows), \(rowsWithSweep) with a sweep filmed beside them")
        say()
        for line in auditTable(totals) { say(line) }
        say()
        say("suspect = malformed + unknown + contradicted: a floor, not the error rate (see the file's head).")
        say()
        say("What was found, by family, class and rule:")
        for (rule, count) in rules.sorted(by: { $0.key < $1.key }) { say(String(format: "%8d  ", count) + rule) }

        say()
        say("Mends of statsMore made with the sweeps hidden, where the sweeps before and after agree on the figure:")
        for (rule, count) in blind.sorted(by: { $0.key < $1.key }) { say(String(format: "%8d right %5d wrong  ", count.right, count.wrong) + rule) }
        for line in blindWrong.prefix(40) { say("  ! " + line) }

        // The figures a person read off the kept pictures.
        if let text = try? String(contentsOfFile: "\(root)/labels.jsonl", encoding: .utf8) {
            var byFamily: [String: (labelled: Int, recordRight: Int, mendedRight: Int, mendedWrong: Int)] = [:]
            var wrong: [String] = []
            for line in text.split(separator: "\n") {
                guard let label = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let run = label["run"] as? String,
                      let file = label["file"] as? String, let number = label["line"] as? Int, let path = label["path"] as? String,
                      let truth = label["truth"] as? String, let audit = audits[run], let lines = audit.lines[file], lines.indices.contains(number),
                      let object = (try? JSONSerialization.jsonObject(with: Data(lines[number].utf8))) as? [String: Any] else { continue }
                let recorded = recordedValue(object, path: path)
                let finding = audit.findings.first { $0.file == file && $0.line == number && $0.path == path }
                let family = label["family"] as? String ?? finding?.family ?? String(path.split(separator: "/").first ?? "")
                var count = byFamily[family] ?? (0, 0, 0, 0)
                count.labelled += 1
                let same = { (a: String?, b: String) in a.map { FigureFormat.compact($0) == FigureFormat.compact(b) } ?? false }
                if same(recorded, truth) { count.recordRight += 1 }
                if let now = finding?.now {
                    if same(now, truth) { count.mendedRight += 1 } else { count.mendedWrong += 1; wrong.append("\(run) \(file):\(number) \(path): \(recorded ?? "-") mended to \(now), is \(truth)") }
                } else if !same(recorded, truth) {
                    wrong.append("\(run) \(file):\(number) \(path): \(recorded ?? "-") \(finding == nil ? "not found" : "flagged"), is \(truth)")
                }
                byFamily[family] = count
            }
            say()
            say("Against the figures read off the pictures by a person (labels.jsonl):")
            for (family, count) in byFamily.sorted(by: { $0.key < $1.key }) {
                say("  \(family): \(count.labelled) labelled, \(count.recordRight) right as recorded, \(count.mendedRight) mended right, \(count.mendedWrong) mended wrong")
                csv.append("labels,\(family),\(count.labelled),,,,\(count.labelled - count.recordRight),,\(count.mendedRight),\(count.mendedWrong),")
            }
            for line in wrong { say("  ! " + line) }
        }

        if let out {
            try (report.joined(separator: "\n") + "\n").write(toFile: "\(out)/report.txt", atomically: true, encoding: .utf8)
            try (csv.joined(separator: "\n") + "\n").write(toFile: "\(out)/fields.csv", atomically: true, encoding: .utf8)
            try (suspects.joined(separator: "\n") + "\n").write(toFile: "\(out)/suspects.jsonl", atomically: true, encoding: .utf8)
        }
        #expect(totals.values.reduce(0) { $0 + $1.fields } > 0)
    }

    /// The kept STATS pictures read again by the reader as it is now, and the rows beside the
    /// counts held to the forms, the catalog and their shares. The pictures kept are the ones a
    /// run could not read whole, so this is the reader on its worst pictures, not its error rate:
    /// it is for holding one version of the reader against another. Writes stats-pictures.txt.
    @Test(.enabled(if: root != nil, "set TOWER_FIXTURES_ROOT to the folder of run folders"))
    func theKeptStatsPicturesAreReadAgain() throws {
        let root = try #require(root)
        let out = ProcessInfo.processInfo.environment["TOWER_ACCURACY_OUT"]
        if let out { try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) }
        var lines: [String] = []
        var pictures = 0, complete = 0, rows = 0, malformed = 0, unknown = 0, shareWrong = 0, unread = 0
        for folder in runFolders(under: root) {
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix("-stats.png") }.sorted()
            lastStats = nil
            statsGap = UntypedGap()
            statsLayout = nil
            for file in files {
                guard let image = loadImage("\(folder)/\(file)") else { continue }
                let reading = readStats(image)
                pictures += 1
                if reading.complete { complete += 1; lastStats = reading }
                let total = reading.complete ? reading.texts["Total Enemies"].flatMap { figureRange($0) } : nil
                let names = reading.foldedMore
                unread += reading.moreUnread.count
                for (key, value) in reading.moreUnread.sorted(by: { $0.key < $1.key }) {
                    lines.append("\((folder as NSString).lastPathComponent)/\(file)  \(key) = \(value)  (kept apart: unread)")
                }
                for (key, value) in names.rows.sorted(by: { $0.key < $1.key }) {
                    rows += 1
                    let (section, label) = statsKeyParts(key)
                    let known = section == "?" ? !StatsNames.places(of: label).filter { $0.row == label }.isEmpty : StatsNames.rows(of: section).contains(label)
                    let suspect = figureSuspect(value, total: section == shareSection ? total : nil)
                    if !known { unknown += 1 }
                    if suspect != nil, isWrittenFigure(value) { shareWrong += 1 } else if suspect != nil { malformed += 1 }
                    if !known || suspect != nil {
                        lines.append("\((folder as NSString).lastPathComponent)/\(file)  \(key) = \(value)  (\(!known ? "unknown name" : suspect ?? ""))")
                    }
                }
            }
        }
        let summary = "STATS pictures read again: \(pictures), \(complete) complete. Rows beside the counts: \(rows); \(malformed) no form the game writes, "
            + "\(unknown) of unknown name, \(shareWrong) contradicted by their share. Kept apart as unread: \(unread)."
        print(summary)
        for line in lines { print("  " + line) }
        if let out { try (([summary] + lines).joined(separator: "\n") + "\n").write(toFile: "\(out)/stats-pictures.txt", atomically: true, encoding: .utf8) }
    }
}
}

/// The value a line holds at a finding's path: "statsMore/Coins/Coins Earned", "towerStrip/damage",
/// "sections/Coins/Coins Earned", "stats/Health/value".
private func recordedValue(_ object: [String: Any], path: String) -> String? {
    let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { return nil }
    switch parts[0] {
    case "statsMore":
        let more = object["statsMore"] as? [String: String] ?? [:], aside = object["statsMoreAside"] as? [String: String] ?? [:]
        return more[parts[1]] ?? aside[parts[1]]
    case "towerStrip": return (object["towerStrip"] as? [String: Any])?[parts[1]] as? String
    case "sections":
        let (section, label) = statsKeyParts(parts[1])
        return (object["sections"] as? [String: [String: String]])?[section]?[label]
    case "stats":
        let stat = String(parts[1].dropLast("/value".count))
        return (object["stats"] as? [String: [String: Any]])?[stat]?["value"] as? String
    default: return nil
    }
}
