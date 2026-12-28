// The copies of the game's export kept in a run's folder (ExportCopies.swift).

import Foundation
import Testing
@testable import towercollect

@Suite struct ExportCopiesTests {
    /// A folder for a run and a stand-in for the game's export, both gone when the test is.
    final class Bench {
        let root = NSTemporaryDirectory() + "towercollect-export-tests-" + UUID().uuidString
        var run: String { "\(root)/run" }
        var export: String { "\(root)/game/tool_export.json" }
        init() {
            try? FileManager.default.createDirectory(atPath: run, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(atPath: "\(root)/game", withIntermediateDirectories: true)
        }
        deinit { try? FileManager.default.removeItem(atPath: root) }

        /// The game writes its export: `wave` makes the bytes differ, `at` is the file's time.
        func write(wave: Int, at: Date, preset: Int = 1) {
            let text = #"{"ExportedAt":"2026-12-04T01:30:20.821Z","CurrentWave":\#(wave),"CurrentPreset":\#(preset),"PresetName":["Push","Farm"]}"#
            FileManager.default.createFile(atPath: export, contents: Data(text.utf8))
            try? FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: export)
        }
        var copies: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: "\(run)/exports")) ?? []).sorted() }
    }

    let began = Date(timeIntervalSince1970: 1_800_000_000)

    private func saved(_ outcome: ExportCopyOutcome?) -> ExportCopy? {
        if case .saved(let copy)? = outcome { return copy }
        return nil
    }

    @Test func aCopyIsKeptAtTheStartOnEachRewriteAndAtTheEnd() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        bench.write(wave: 0, at: began.addingTimeInterval(-90))
        let start = try #require(saved(keeper.keep(.start, battle: 1, now: began)))
        #expect(start.why == .start)
        #expect(start.ageSeconds == 90)
        #expect(start.file.hasPrefix("exports/b1-") && start.file.hasSuffix("-start.json"))

        // Nothing written since: a look costs nothing and keeps nothing.
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(10)) == nil)

        bench.write(wave: 40, at: began.addingTimeInterval(210))
        let rewrite = try #require(saved(keeper.poll(battle: 1, now: began.addingTimeInterval(211))))
        #expect(rewrite.why == .rewrite)
        #expect(rewrite.ageSeconds == 1)
        #expect(rewrite.file.hasSuffix("-rewrite.json"))

        bench.write(wave: 80, at: began.addingTimeInterval(500))
        let end = try #require(saved(keeper.keep(.end, battle: 1, now: began.addingTimeInterval(520))))
        #expect(end.why == .end)
        #expect(end.file.hasSuffix("-end.json"))

        // The next battle's copies say so in their names, and sort after the first's.
        bench.write(wave: 1, at: began.addingTimeInterval(530))
        let next = try #require(saved(keeper.keep(.start, battle: 2, now: began.addingTimeInterval(531))))
        #expect(next.file.hasPrefix("exports/b2-"))
        #expect(bench.copies.count == 4)
        #expect(bench.copies == [start, rewrite, end, next].map { String($0.file.dropFirst("exports/".count)) })
    }

    // 2026-12-28: the game wrote its export at the main menu while the perks were set, 21 s before BATTLE, and the
    // first look of the Tier 15 battle kept it as that battle's rewrite: Tier 7, wave 0, no round on.
    @Test func anExportWrittenWithNoRoundOnAndFoundInABattleIsKeptAsItsStartCopy() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        func write(_ fields: String, at: Date) {
            FileManager.default.createFile(atPath: bench.export, contents: Data("{\(fields)}".utf8))
            try? FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: bench.export)
        }
        write(#""CurrentTier":7,"CurrentWave":4700,"RoundActiveBool":true"#, at: began)
        #expect(saved(keeper.keep(.end, battle: 1, now: began.addingTimeInterval(1)))?.why == .end)
        // At the main menu, after the copy taken as the capture left for the next battle.
        #expect(saved(keeper.keep(.start, battle: 2, now: began.addingTimeInterval(20))) == nil)
        write(#""CurrentTier":7,"CurrentWave":0,"RoundActiveBool":false"#, at: began.addingTimeInterval(40))
        let found = try #require(saved(keeper.poll(battle: 2, now: began.addingTimeInterval(103))))
        #expect(found.why == .start && found.ageSeconds == 63)
        #expect(found.file.hasPrefix("exports/b2-") && found.file.hasSuffix("-start.json"))
        #expect(found.fields["why"] as? String == "start")
        // The battle's own, five minutes on, is a rewrite as ever.
        write(#""CurrentTier":15,"CurrentWave":13,"RoundActiveBool":true"#, at: began.addingTimeInterval(240))
        #expect(saved(keeper.poll(battle: 2, now: began.addingTimeInterval(241)))?.why == .rewrite)
    }

    @Test func theCopyHasTheExportsOwnBytesAndTheOriginalIsLeftAlone() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        bench.write(wave: 7, at: began)
        let original = try #require(FileManager.default.contents(atPath: bench.export))
        let copy = try #require(saved(keeper.keep(.start, battle: 1, now: began)))
        #expect(FileManager.default.contents(atPath: "\(bench.run)/\(copy.file)") == original)
        #expect(copy.bytes == original.count)
        #expect(FileManager.default.contents(atPath: bench.export) == original)
        #expect(modifiedAt(bench.export) == began)
    }

    @Test func anExportWithTheSameBytesIsNotStoredTwice() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        bench.write(wave: 7, at: began)
        let first = try #require(saved(keeper.keep(.start, battle: 1, now: began)))
        // The battle ends with the export as it was: the end is answered by the copy there is.
        #expect(keeper.keep(.end, battle: 1, now: began.addingTimeInterval(30)) == .unchanged(file: first.file, ageSeconds: 30))
        // Written again with the same bytes (a new time on the file): still nothing new.
        bench.write(wave: 7, at: began.addingTimeInterval(300))
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(301)) == nil)
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(302)) == nil)
        #expect(bench.copies.count == 1)
    }

    @Test func aMissingExportIsPassedOverAndSaidOnce() {
        let bench = Bench()
        var searches = 0
        let keeper = ExportKeeper(folder: bench.run, find: { searches += 1; return nil })
        #expect(keeper.keep(.start, battle: 1, now: began) == .missing(first: true))
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(1)) == nil)
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(2)) == nil)
        #expect(keeper.keep(.end, battle: 1, now: began.addingTimeInterval(3)) == .missing(first: false))
        // The looks between did not search again: that is once a minute at most.
        #expect(searches == 2)
        #expect(bench.copies.isEmpty)
    }

    @Test func anExportThatAppearsLaterIsFoundAndKept() throws {
        let bench = Bench()
        var there = false
        let keeper = ExportKeeper(folder: bench.run, find: { there ? bench.export : nil })
        #expect(keeper.keep(.start, battle: 1, now: began) == .missing(first: true))
        bench.write(wave: 12, at: began.addingTimeInterval(100))
        there = true
        #expect(keeper.poll(battle: 1, now: began.addingTimeInterval(30)) == nil)
        let copy = try #require(saved(keeper.poll(battle: 1, now: began.addingTimeInterval(101))))
        #expect(copy.why == .rewrite)
    }

    @Test func anExportHalfWrittenIsTriedAgainAtTheNextLook() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        FileManager.default.createFile(atPath: bench.export, contents: Data(#"{"CurrentWave":4"#.utf8))
        guard case .failed = keeper.keep(.start, battle: 1, now: began) else { Issue.record("a half-written export was kept"); return }
        #expect(bench.copies.isEmpty)
        bench.write(wave: 4, at: began.addingTimeInterval(1))
        #expect(saved(keeper.poll(battle: 1, now: began.addingTimeInterval(2))) != nil)
    }

    @Test func theEventSaysTheBattlesKindWhenTheExportDoes() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        func kept(_ text: String, _ after: Double) throws -> [String: Any] {
            FileManager.default.createFile(atPath: bench.export, contents: Data(text.utf8))
            try? FileManager.default.setAttributes([.modificationDate: began.addingTimeInterval(after - 30)], ofItemAtPath: bench.export)
            return try #require(saved(keeper.keep(.rewrite, battle: 1, now: began.addingTimeInterval(after)))).fields
        }
        #expect(try kept(#"{"CurrentWave":1,"RoundActiveBool":true,"DissonanceActive":true,"DissonanceSelected":3}"#, 0)["dissonant"] as? String == "Utility")
        #expect(try kept(#"{"CurrentWave":2,"RoundActiveBool":true,"DissonanceActive":false,"DissonanceSelected":3}"#, 60)["dissonant"] as? Bool == false)
        // With no battle on, the word is of the battle before; an older game's export has none.
        #expect(try kept(#"{"CurrentWave":3,"RoundActiveBool":false,"DissonanceActive":true,"DissonanceSelected":3}"#, 120)["dissonant"] == nil)
        #expect(try kept(#"{"CurrentWave":4,"RoundActiveBool":true}"#, 180)["dissonant"] == nil)
    }

    @Test func theEventLineSaysWhatWasKept() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        bench.write(wave: 7, at: began.addingTimeInterval(-42))
        let copy = try #require(saved(keeper.keep(.start, battle: 3, now: began)))
        let line = eventLine("exportSaved", copy.fields, at: "2026-12-03T03-13-52-481", title: "Tier7-Wave1")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["at", "kind", "title", "why", "battle", "file", "exportedAt", "ageSeconds", "cardPreset", "bytes"])
        #expect(object["kind"] as? String == "exportSaved")
        #expect(object["at"] as? String == "2026-12-03T03-13-52-481")
        #expect(object["title"] as? String == "Tier7-Wave1")
        #expect(object["why"] as? String == "start")
        #expect(object["battle"] as? Int == 3)
        #expect(object["file"] as? String == copy.file)
        #expect(object["exportedAt"] as? String == "2026-12-04T01:30:20.821Z")
        #expect(object["ageSeconds"] as? Int == 42)
        #expect(object["cardPreset"] as? String == "Farm")
        #expect(object["bytes"] as? Int == copy.bytes)
        #expect(!line.contains("\n"))
    }

    @Test func anExportWithNoTimeOfItsOwnIsDatedByItsFile() throws {
        let bench = Bench()
        let keeper = ExportKeeper(folder: bench.run, path: bench.export)
        FileManager.default.createFile(atPath: bench.export, contents: Data(#"{"CurrentWave":4}"#.utf8))
        try FileManager.default.setAttributes([.modificationDate: began], ofItemAtPath: bench.export)
        let copy = try #require(saved(keeper.keep(.start, battle: 1, now: began)))
        #expect(copy.exportedAt == isoTime(began))
        #expect(copy.cardPreset == nil)
        #expect(copy.fields["cardPreset"] == nil)
    }
}

/// A file that is there but may not be read is told from one that is not there, or half written.
@Test func anExportMacOSRefusesIsToldApart() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("refused-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("tool_export.json").path
    try Data("{\"half".utf8).write(to: URL(fileURLWithPath: path))
    #expect(!exportReadRefused(path))
    #expect(!exportReadRefused(folder.appendingPathComponent("none.json").path))
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
    #expect(modifiedAt(path) != nil && exportReadRefused(path))
}

/// --catalog-json: the card presets and the one in use, and the tournaments, from an export; and
/// which it is when there is none, or macOS refuses it.
@Test func theCatalogIsReadFromTheExport() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("tool_export.json").path
    let export: [String: Any] = ["PresetName": ["Push", "Farm", "Tournament"], "CurrentPreset": 1, "VersionNumber": 1320, "LeagueID": 2, "HighestLeague": 2]
    try JSONSerialization.data(withJSONObject: export).write(to: URL(fileURLWithPath: path))
    let said = exportCatalog(path: path)
    #expect(said.found && !said.refused && said.cardPresets == ["Push", "Farm", "Tournament"] && said.cardPreset == "Farm" && said.gameVersion == 1320)
    #expect(said.tournament?.league != nil && said.ageSeconds != nil)
    #expect(exportCatalog(path: nil) == ExportCatalog())
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
    let refused = exportCatalog(path: path)
    #expect(!refused.found && refused.refused && refused.cardPresets.isEmpty)
}

/// Whether a battle is on is said as the export says it, and left out where it does not: the agent
/// takes a tower for idle only on an export that says so.
@Test func theCatalogSaysWhetherABattleIsOnOnlyWhereTheExportDoes() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("tool_export.json").path
    for (said, expected) in [(true, true), (false, false), (nil, nil)] as [(Bool?, Bool?)] {
        var export: [String: Any] = ["PresetName": ["Farm"], "CurrentPreset": 0, "VersionNumber": 1320]
        if let said { export["RoundActiveBool"] = said }
        try JSONSerialization.data(withJSONObject: export).write(to: URL(fileURLWithPath: path))
        #expect(exportCatalog(path: path).roundActive == expected)
    }
}

/// Whether the tool can enter a tournament is the build's own, and is said whatever the export is:
/// the agent has it from here when no capture has run since it started.
@Test func theCatalogSaysATournamentCanBeEnteredWithOrWithoutAnExport() throws {
    #expect(exportCatalog(path: nil).tournamentEntry == tournamentEntryKnown)
    let said = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(exportCatalog(path: nil))) as? [String: Any])
    #expect(said["found"] as? Bool == false && said["tournamentEntry"] as? Bool == true)
}
