// --prune: the pictures of complete readings are what a finished run can lose, and nothing else.

import Foundation
import Testing
@testable import towercollect

@Suite struct PruneTests {
    /// A run's folder with pictures of every kind, a moment old unless `age` says older.
    private func madeRun(_ root: String, _ name: String, age: TimeInterval = 0, arguments: [String]? = ["--remote", "a.sock", "--save-all"]) throws -> String {
        let folder = "\(root)/\(name)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func file(_ name: String, _ text: String = "picture") throws { try text.write(toFile: "\(folder)/\(name)", atomically: true, encoding: .utf8) }
        let rows = [
            #"{"file":"2026-12-01T10-00-01-000.png","complete":true,"panelWave":1}"#,
            #"{"file":"2026-12-01T10-00-09-000.png","complete":false,"panelWave":2}"#,
            #"{"file":"2026-12-01T10-00-17-000.png","complete":true,"panelWave":3}"#,
            #"{"kind":"lateStats","wave":3}"#,
        ]
        try file("readings.jsonl", rows.joined(separator: "\n"))
        try file("stats.csv", ["capturedAt,file,tier,wave,complete,TotalEnemies",
                               "a,2026-12-01T10-00-02-000-stats.png,7,1,yes,40", "b,2026-12-01T10-00-10-000-stats.png,7,2,no,",
                               "c,2026-12-01T10-06-00-000-stats.png,7,50,yes,2000", "d,2026-12-01T10-00-18-000-stats.png,7,3,yes,120"].joined(separator: "\n"))
        for picture in ["2026-12-01T10-00-01-000.png", "2026-12-01T10-00-09-000.png", "2026-12-01T10-00-17-000.png", "2026-12-01T10-00-30-000.png",
                        "2026-12-01T10-00-02-000-stats.png", "2026-12-01T10-00-10-000-stats.png", "2026-12-01T10-06-00-000-stats.png", "2026-12-01T10-00-18-000-stats.png",
                        "2026-12-01T10-00-03-000-utility.png", "peek-2026-12-01T10-00-04-000.png", "perks-2026-12-01T10-00-05-000.png", "round-stats-2026-12-01T10-09-00-000.png"] {
            try file(picture)
        }
        try file("events.jsonl", "{}")
        if let arguments = arguments { try file("run.json", #"{"arguments":["\#(arguments.joined(separator: "\",\""))"]}"#) }
        if age > 0 {
            for each in try FileManager.default.contentsOfDirectory(atPath: folder) {
                try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: "\(folder)/\(each)")
            }
        }
        return folder
    }

    @Test func onlyThePicturesOfCompleteReadingsGo() throws {
        let root = NSTemporaryDirectory() + "tc-prune-\(UUID().uuidString.prefix(8))"
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folder = try madeRun(root, "2026-12-01T10-00-00")
        let plan = prunePlan(run: folder)
        // Two complete panels and two complete counts: not the incomplete ones, the picture no row
        // names, the fiftieth wave's count, or any other kind of picture.
        #expect(plan.files == ["2026-12-01T10-00-01-000.png", "2026-12-01T10-00-02-000-stats.png", "2026-12-01T10-00-17-000.png", "2026-12-01T10-00-18-000-stats.png"])
        #expect(plan.kept == 8 && plan.bytes == 4 * "picture".utf8.count)
        // A picture a person has read by eye stays.
        #expect(prunePlan(run: folder, labelled: ["2026-12-01T10-00-17-000.png"]).files.count == 3)
    }

    /// A run that keeps every fiftieth count's picture keeps it by the count, whatever wave it is of.
    @Test func theSamplesOfARunThatKeptNoOthersStay() throws {
        let root = NSTemporaryDirectory() + "tc-prune-\(UUID().uuidString.prefix(8))"
        defer { try? FileManager.default.removeItem(atPath: root) }
        for (name, arguments) in [("2026-12-01T10-00-00", ["--remote", "a.sock"]), ("2026-12-01T11-00-00", nil)] as [(String, [String]?)] {
            let plan = prunePlan(run: try madeRun(root, name, arguments: arguments))
            #expect(plan.files == ["2026-12-01T10-00-01-000.png", "2026-12-01T10-00-17-000.png"])
        }
    }


    @Test func aRunIsPrunedOnlyWhenItHasBeenFinishedLongEnough() throws {
        let root = NSTemporaryDirectory() + "tc-prune-\(UUID().uuidString.prefix(8))"
        defer { try? FileManager.default.removeItem(atPath: root) }
        let old = try madeRun(root, "2026-12-01T10-00-00", age: 9 * 86_400), recent = try madeRun(root, "2026-12-08T10-00-00", age: 2 * 86_400), live = try madeRun(root, "2026-12-14T10-00-00")
        try #"{"run":"2026-12-01T10-00-00","file":"2026-12-01T10-00-01-000.png","line":1,"path":"x","truth":"1"}"#.write(toFile: "\(root)/labels.jsonl", atomically: true, encoding: .utf8)
        func pictures(_ folder: String) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".png") }.count }
        var said: [String] = []
        // A dry run says what would go and changes nothing.
        let planned = prune(root, olderThan: 7 * 86_400, dryRun: true) { said.append($0) }
        #expect(planned.map { ($0.folder as NSString).lastPathComponent } == ["2026-12-01T10-00-00"] && planned[0].files.count == 3)
        #expect(pictures(old) == 12 && said.last == "Nothing was changed. Without --dry-run they are deleted: a run pruned cannot be read again whole (--reread).")
        #expect(said.contains { $0.hasPrefix("Would take away 3 pictures of complete readings in 1 runs") && $0.contains("2 runs written to too lately were left as they are") })
        // For real: the old run loses its three, and the others nothing. Every other file is there.
        prune(root, olderThan: 7 * 86_400, dryRun: false) { _ in }
        #expect(pictures(old) == 9 && pictures(recent) == 12 && pictures(live) == 12)
        #expect(FileManager.default.fileExists(atPath: "\(old)/readings.jsonl") && FileManager.default.fileExists(atPath: "\(old)/2026-12-01T10-00-01-000.png"))
        // However little is asked, a run written to in the last ten minutes is left.
        prune(root, olderThan: 0, dryRun: false) { _ in }
        #expect(pictures(recent) == 8 && pictures(live) == 12)
        // One run's folder named by itself, and a folder with no run in it.
        #expect(prune(old, olderThan: 0, dryRun: true) { _ in }.isEmpty)
        #expect(prune(NSTemporaryDirectory() + "tc-none-\(UUID().uuidString)", olderThan: 0, dryRun: true) { _ in }.isEmpty)
    }

    @Test func anAgeIsDaysOrHours() {
        #expect(pruneAge("7d") == 7 * 86_400 && pruneAge("36h") == 36 * 3_600 && pruneAge("0d") == 0)
        #expect(pruneAge("7") == nil && pruneAge("d") == nil && pruneAge("-1d") == nil && pruneAge("1w") == nil)
        #expect(throws: OptionError.self) { _ = try parseOptions(["--older-than", "7d"]) }
        #expect((try? parseOptions(["--prune", "out", "--older-than", "36h", "--dry-run"]))?.pruneOlderThan == 36 * 3_600)
    }
}
