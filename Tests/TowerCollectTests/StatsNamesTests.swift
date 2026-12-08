// Folding the STATS list's names onto the catalog: the misreadings are ones the runs of
// 2026-11-27 to 2026-12-03 wrote.

import Foundation
import Testing
@testable import towercollect

@Suite struct StatsNamesTests {
    @Test func theCatalogIsTheListTheSweepsSaw() {
        #expect(statsCatalog.count == 16)
        #expect(statsCatalog.reduce(0) { $0 + $1.rows.count } == 144)
        // The two rows game build 1320 (v30) added, where the --stats-survey of 2026-12-07 met them.
        #expect(StatsNames.rows(of: "Damage").firstIndex(of: "Smite") == StatsNames.rows(of: "Damage").firstIndex(of: "Chain Lightning").map { $0 + 1 })
        #expect(StatsNames.rows(of: "Damage Blocked").last == "The Dome")
        #expect(StatsNames.row("Smite", in: "Damage") == "Smite")
        #expect(StatsNames.row("The Dome", in: "Damage Blocked") == "The Dome")
        #expect(Array(statsCatalog[11].rows) == statNames)
        // Every name is found as itself, and no two rows of a section are one name once the
        // lookalikes are made one.
        for entry in statsCatalog {
            #expect(StatsNames.section(entry.section) == entry.section)
            #expect(Set(entry.rows.map { String(StatsNames.likeness($0)) }).count == entry.rows.count)
            for row in entry.rows { #expect(StatsNames.row(row, in: entry.section) == row) }
        }
    }

    @Test(arguments: [
        ("Coins", "Loins / Kill", "Coins / Kill"), ("Coins", "Snotlight", "Spotlight"), ("Coins", "otner com bonases", "Other Coin Bonuses"),
        ("Coins", "Uther Loin Bonuses", "Other Coin Bonuses"), ("Total Enemies", "Kanged", "Ranged"), ("Total Enemies", "kanged", "Ranged"),
        ("Total Enemies", "BosS", "Boss"), ("Currencies", "uems", "Gems"), ("Currencies", "Ad lems", "Ad Gems"), ("Damage", "tlectrons", "Electrons"),
        ("Killed With Effect Active", "Urbs", "Orbs"), ("Killed With Effect Active", "urbs", "Orbs"), ("Killed With Effect Active", "Oros", "Orbs"),
        ("Killed With Effect Active", "Uros", "Orbs"), ("Killed With Effect Active", "oros", "Orbs"), ("Killed With Effect Active", "uros", "Orbs"),
        ("Killed With Effect Active", "ej Orbs", "Orbs"), ("Utility", "Rernverv Parkages", "Recovery Packages"), ("Counts", "Waves Skinned", "Waves Skipped"),
    ])
    func aMisreadRowFoldsToItsRealName(section: String, read: String, real: String) {
        #expect(StatsNames.row(read, in: section) == real)
    }

    @Test func aMisreadHeadingFoldsToItsRealName() {
        #expect(StatsNames.section("otal tnemie!") == "Total Enemies")
        #expect(StatsNames.section("total tnemie!") == "Total Enemies")
        #expect(StatsNames.section("counts") == "Counts")
        #expect(StatsNames.section("CIICIII") == nil)
    }

    @Test func whatIsNoNameIsLeftAlone() {
        for junk in ["CTEnUAABAN DIBA", "IIUJELLLED LUUIIL", "ICL", "Jaatle 111", "The Tower", "Tier 2 - Wave 3", "UUICI", "LaA."] {
            for entry in statsCatalog { #expect(StatsNames.row(junk, in: entry.section) == nil, "\(junk) in \(entry.section)") }
            #expect(StatsNames.section(junk) == nil)
        }
        let folded = foldStatsNames(["Coins/CTEnUAABAN DIBA": "BI071C7", "Coins/Coins Earned": "1.66B"])
        #expect(folded.rows == ["Coins/CTEnUAABAN DIBA": "BI071C7", "Coins/Coins Earned": "1.66B"])
        #expect(folded.unmatched == ["Coins/CTEnUAABAN DIBA"])
        #expect(folded.renamed.isEmpty)
    }

    /// Midway between two real rows is neither.
    @Test func twoRealRowsAreNeverMerged() {
        #expect(StatsNames.row("Coils Earned", in: "Battle Report") == nil)
        #expect(StatsNames.row("Coils Per Hour", in: "Battle Report") == nil)
        #expect(StatsNames.row("Coins / Kale", in: "Coins") == nil)
        // A real row is never moved to another, however near.
        for entry in statsCatalog {
            let read = Dictionary(uniqueKeysWithValues: entry.rows.enumerated().map { ("\(entry.section)/\($1)", "\($0)") })
            #expect(foldStatsNames(read).rows == read)
        }
    }

    @Test func repeatedRowNamesStayInTheirOwnSections() {
        let read = ["Coins/Urbs": "0", "Damage/Urbs": "148.74q", "Enemies Hit By/Urbs": "36.55K", "Coins/Death Wave": "67.47M", "Damage/Death Wave": "154.78T",
                    "Cash/Golden Tower": "$366.28M", "Coins/Golden Tower": "828.42M", "Utility/Recoverv Packages": "827", "Health Regenerated/Recoverv Packages": "117.24B"]
        let folded = foldStatsNames(read)
        #expect(folded.rows == ["Coins/Orbs": "0", "Damage/Orbs": "148.74q", "Enemies Hit By/Orbs": "36.55K", "Coins/Death Wave": "67.47M", "Damage/Death Wave": "154.78T",
                                "Cash/Golden Tower": "$366.28M", "Coins/Golden Tower": "828.42M", "Utility/Recovery Packages": "827",
                                "Health Regenerated/Recovery Packages": "117.24B"])
        #expect(folded.renamed["Damage/Urbs"] == "Damage/Orbs")
        #expect(folded.renamed.count == 5)
    }

    // MARK: A row with its heading off the screenshot

    @Test func aShareMarksKilledWithEffectActive() {
        let folded = foldStatsNames(["?/Orbs": "28779 [17.8%]"])
        #expect(folded.rows == ["Killed With Effect Active/Orbs": "28779 [17.8%]"])
        #expect(folded.renamed == ["?/Orbs": "Killed With Effect Active/Orbs"])
        #expect(foldStatsNames(["?/ej Orbs": "23166 [17.8%]"]).rows == ["Killed With Effect Active/Orbs": "23166 [17.8%]"])
    }

    /// As a wave's reading has it: the checked Total Enemies rows, Coins below them, and one
    /// row above with no heading. The section just above Total Enemies has an Orbs row.
    @Test func theListsOrderPlacesARowAboveTotalEnemies() {
        let coins = ["Coins/Coins Earned": "379", "Coins/Coins / Kill": "315", "Coins/Other Coin Bonuses": "367"]
        for name in ["Orbs", "Urbs", "uros", "Oros"] {
            let folded = foldStatsNames(coins.merging(["?/\(name)": "0"]) { first, _ in first }, counted: ["Total Enemies": "83359", "Basic": "54831"])
            #expect(folded.rows == coins.merging(["Killed With Effect Active/Orbs": "0"]) { first, _ in first })
            #expect(folded.renamed == ["?/\(name)": "Killed With Effect Active/Orbs"])
        }
    }

    @Test func aRowThatCouldBeOfSeveralSectionsKeepsItsQuestionMark() {
        // Nothing says which of five sections this Orbs is in. Its spelling is still put right.
        #expect(foldStatsNames(["?/Orbs": "0"]).rows == ["?/Orbs": "0"])
        let folded = foldStatsNames(["?/Urbs": "0"])
        #expect(folded.rows == ["?/Orbs": "0"])
        #expect(folded.unplaced == ["?/Urbs"])
        // The order says Damage (just above Damage Taken), the share says otherwise: no section.
        #expect(foldStatsNames(["?/Orbs": "12 [3.0%]", "Damage Taken/Tower": "5"]).rows["?/Orbs"] == "12 [3.0%]")
        #expect(foldStatsNames(["?/Orbs": "148.74q", "Damage Taken/Tower": "5"]).rows["Damage/Orbs"] == "148.74q")
        // A row only one section has needs no more evidence.
        #expect(foldStatsNames(["?/kanged": "52588"]).rows == ["Total Enemies/Ranged": "52588"])
        #expect(foldStatsNames(["?/Coins Earned": "1.5M"], counted: ["Basic": "22"]).rows == ["?/Coins Earned": "1.5M"])
    }

    // MARK: Headings

    @Test func aGarbledHeadingIsKnownByItsRows() {
        let rows = ["Amplify Bot": "15 [2.0%]", "Black Hole": "O", "Death Penalty": "0", "Death Wave": "181 [23.8%]", "Golden Bot": "23 [3.0%]",
                    "Golden Tower": "69 [9.1%]", "Orbs": "O", "Spotlight": "46 [6.1%]"]
        let read = Dictionary(uniqueKeysWithValues: rows.map { ("NIttea vItn cттect active/\($0)", $1) })
        let folded = foldStatsNames(read)
        #expect(folded.rows == Dictionary(uniqueKeysWithValues: rows.map { ("Killed With Effect Active/\($0)", $1) }))
        #expect(folded.renamed.count == 8)
        // Three rows that two sections share say nothing.
        let few = ["Xyzzy/Golden Bot": "1", "Xyzzy/Black Hole": "0", "Xyzzy/Orbs": "0"]
        #expect(foldStatsNames(few).rows == few)
    }

    /// The whole Total Enemies section under a misread heading, beside the checked counts: the
    /// copies that agree are dropped, and one that does not is set aside as read and flagged.
    @Test func aMisreadCopyOfTheCheckedCountsIsHeldAgainstThem() {
        let folded = foldStatsNames(["otal tnemie!/Basic": "54831", "otal tnemie!/Boss": "67", "otal tnemie!/Fast": "10472", "Total Enemies/Kanged": "7318"],
                                    counted: ["Basic": "54831", "Boss": "61", "Ranged": "7318"])
        #expect(folded.rows == ["Total Enemies/Fast": "10472"])
        #expect(folded.flagged == ["otal tnemie!/Boss"])
        #expect(folded.aside == ["otal tnemie!/Boss": "67"])
        #expect(folded.renamed == ["otal tnemie!/Basic": "Total Enemies/Basic", "otal tnemie!/Fast": "Total Enemies/Fast", "Total Enemies/Kanged": "Total Enemies/Ranged"])
    }

    // MARK: A sweep's line

    /// As one line of stats-sections.jsonl had it.
    @Test func aSweepsDuplicatesAreDroppedOrFlagged() {
        let sweep: [String: [String: String]] = [
            "Coins": ["Other Coin Bonuses": "1.56B", "otner com bonases": "T.<9D", "Coins Earned": "1.66B", "vampires": "140"],
            "Currencies": ["Gems": "51", "uems": "51", "ICL": "FOr"],
            "Damage": ["Electrons": "0", "tlectrons": "0"],
            "Health Regenerated": ["Lifesteal": "0", "tlectrons": "0"],
            "Total Enemies": ["Vampires": "35", "BOSS": "132"],
            "counts": ["Nuke": "0"],
        ]
        let (sections, names) = foldStatsSections(sweep)
        #expect(sections == [
            "Coins": ["Other Coin Bonuses": "1.56B", "Coins Earned": "1.66B"],
            "Currencies": ["Gems": "51", "ICL": "FOr"],
            "Damage": ["Electrons": "0"],
            "Health Regenerated": ["Lifesteal": "0"],
            "Total Enemies": ["Vampires": "35", "Boss": "132"],
            "Counts": ["Nuke": "0"],
        ])
        #expect(names.flagged == ["Coins/otner com bonases", "Coins/vampires"])
        #expect(names.aside == ["Coins/otner com bonases": "T.<9D", "Coins/vampires": "140"])
        // Unmatched, but its section was not read whole: it stays among the rows.
        #expect(names.unmatched == ["Currencies/ICL"])
        #expect(names.badFigures == ["Coins/otner com bonases"])
        #expect(names.renamed == ["Currencies/uems": "Currencies/Gems", "Damage/tlectrons": "Damage/Electrons", "Health Regenerated/tlectrons": "Damage/Electrons",
                                  "Total Enemies/BOSS": "Total Enemies/Boss", "counts/Nuke": "Counts/Nuke"])
    }

    /// Rows under the wrong heading (the heading between was missed) go where they belong, and
    /// one that two sections have goes with its neighbours.
    @Test func rowsUnderTheWrongHeadingAreMoved() {
        let (sections, names) = foldStatsSections(["Cash": ["Cash Earned": "$1", "Ad Gems": "6", "Medals": "0", "Cells Earned": "1.54K"]])
        #expect(sections == ["Cash": ["Cash Earned": "$1"], "Currencies": ["Ad Gems": "6", "Medals": "0", "Cells Earned": "1.54K"]])
        #expect(names.renamed["Cash/Cells Earned"] == "Currencies/Cells Earned")
    }

    // MARK: Mending a run's lines

    @Test func aReadingsLineIsFoldedAndKeepsWhatWasRead() throws {
        let line = #"{"complete":true,"stats":{"Basic":"54831","Total Enemies":"83359"},"statsMore":{"?/Urbs":"504[/1.10]","Coins/Coins Earned":"1.00M","Coins/Loins / Kill":"3.23B"},"tier":7}"#
        var tally = NameTally()
        let mended = try #require(foldReadingLine(line, tally: &tally))
        let object = try #require(JSONSerialization.jsonObject(with: Data(mended.utf8)) as? [String: Any])
        #expect(object["statsMore"] as? [String: String] == ["Killed With Effect Active/Orbs": "504[/1.10]", "Coins/Coins Earned": "1.00M", "Coins/Coins / Kill": "3.23B"])
        #expect(object["statsMoreRaw"] as? [String: String] == ["?/Urbs": "Killed With Effect Active/Orbs", "Coins/Loins / Kill": "Coins/Coins / Kill"])
        #expect(object["tier"] as? Int == 7)
        #expect(tally.folded == 2)
        #expect(tally.misread == 2)
        #expect(tally.badFigures == 1)
        // Folded once, it needs no more; and a line with nothing misread is left as it is.
        #expect(foldReadingLine(mended, tally: &tally) == nil)
        #expect(foldReadingLine(#"{"statsMore":{"Coins/Coins Earned":"1.00M"},"tier":7}"#, tally: &tally) == nil)
        #expect(foldReadingLine(#"{"tier":7}"#, tally: &tally) == nil)
    }

    @Test func aRunIsMendedBesideItsOriginals() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-names-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let readings = #"{"stats":{"Basic":"1"},"statsMore":{"?/Orbs":"0","Coins/Snotlight":"388.00M"},"tier":7}"# + "\n" + #"{"tier":7}"# + "\n"
        let sweeps = #"{"kind":"statsSweep","sections":{"Currencies":{"Gems":"51","uems":"38"}}}"# + "\n"
        try readings.write(toFile: "\(folder)/readings.jsonl", atomically: true, encoding: .utf8)
        try sweeps.write(toFile: "\(folder)/stats-sections.jsonl", atomically: true, encoding: .utf8)

        let dry = try #require(foldRun(folder, dryRun: true))
        #expect(dry.changed == 2)
        #expect(dry.tally.folded == 2)
        #expect(dry.tally.flagged == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["readings.jsonl", "stats-sections.jsonl"])

        let run = try #require(foldRun(folder, dryRun: false))
        #expect(run.written.count == 2)
        #expect(try String(contentsOfFile: "\(folder)/readings.jsonl", encoding: .utf8) == readings)
        #expect(try String(contentsOfFile: "\(folder)/stats-sections.jsonl", encoding: .utf8) == sweeps)
        let folded = try String(contentsOfFile: "\(folder)/readings.folded.jsonl", encoding: .utf8).split(separator: "\n")
        #expect(folded.count == 2)
        #expect(folded[0].contains(#""Coins\/Spotlight":"388.00M""#))
        #expect(folded[1] == #"{"tier":7}"#)
        let sweep = try String(contentsOfFile: "\(folder)/stats-sections.folded.jsonl", encoding: .utf8)
        #expect(sweep.contains(#""sectionsFlagged":["Currencies\/uems"]"#))
        #expect(sweep.contains(#""sectionsAside":{"Currencies\/uems":"38"}"#))
        #expect(!sweep.contains(#""sections":{"Currencies":{"Gems":"51","uems""#))
    }

    // The run of 2026-12-04: rows cut at a page's edge were read again under garbled names and
    // stayed among the real ones. Under a heading whose every row was read, a name the catalog
    // does not have is set aside; under one read in part it stays, as before.
    @Test func aStrayUnderASectionReadWholeIsSetAside() throws {
        let rows = StatsNames.rows(of: "Total Enemies")
        var whole = Dictionary(uniqueKeysWithValues: rows.map { ("Total Enemies/\($0)", "1") })
        whole["Total Enemies/opotlight"] = "886 [8.4%]"
        let folded = foldStatsNames(whole)
        #expect(folded.unmatched == ["Total Enemies/opotlight"])
        #expect(folded.aside == ["Total Enemies/opotlight": "886 [8.4%]"])
        #expect(folded.rows["Total Enemies/opotlight"] == nil && folded.rows.count == rows.count)
        let part = foldStatsNames(["Total Enemies/Basic": "1", "Total Enemies/opotlight": "886 [8.4%]"])
        #expect(part.rows["Total Enemies/opotlight"] == "886 [8.4%]" && part.aside.isEmpty)
    }

    @Test func theClosingLineCountsWhatWasFolded() {
        var tally = NameTally()
        #expect(tally.line == nil)
        tally.add(foldStatsNames(["?/Urbs": "1 [1.0%]", "Coins/CUII": "JI2"]))
        #expect(tally.line == "STATS names folded onto the game's own: 1. Left as read: 1 unmatched, 0 with no section.")
    }
}
