// The rules a finished run's figures are mended by (Audit.swift), on figures the runs of
// 2026-12-05 to 2026-12-07 really recorded.

import Foundation
import Testing
@testable import towercollect

@Suite struct MendTests {
    // MARK: Certain: no digit changed, one form possible

    @Test func aSuffixLookalikeAndStrayMarksAreMendedOnTheTextAlone() {
        #expect(mendFigure("5.73฿") == Mended(now: "5.73B", rule: "suffix-lookalike", kind: "certain"))
        #expect(mendFigure("3.30М") == Mended(now: "3.30M", rule: "suffix-lookalike", kind: "certain"))
        #expect(mendFigure("2787 [1.4%]]") == Mended(now: "2787 [1.4%]", rule: "stray-mark", kind: "certain"))
        #expect(mendFigure("7681 [1.9%]|")?.now == "7681 [1.9%]")
        #expect(mendFigure("961.39M .")?.now == "961.39M")
    }

    @Test func aTimesHoursReadAsALetterAreSettledByTheTimesEitherSide() {
        func mended(_ text: String, _ before: String, _ after: String) -> String? { mendFigure(text, FigureWitness(before: before, after: after))?.now }
        #expect(mended("Th 1m 35s", "7h 1m 3s", "7h 2m 7s") == "7h 1m 35s")
        #expect(mended("1d Oh 26m 42s", "1d 0h 26m 10s", "1d 0h 27m 14s") == "1d 0h 26m 42s")
        #expect(mended("Th 33m 125", "7h 32m 40s", "7h 33m 44s") == "7h 33m 12s")
        // Not where the times either side say another hour, and never by itself.
        #expect(mended("Th 1m 35s", "1h 1m 3s", "1h 2m 7s") == nil && mendFigure("Th 1m 35s") == nil)
    }

    @Test func aTimesSecondsReadAsAFiveOrAnO() {
        #expect(mendFigure("6h 59m 445") == Mended(now: "6h 59m 44s", rule: "time-s-as-5", kind: "certain"))
        #expect(mendFigure("Os")?.now == "0s")
        #expect(mendFigure("3m Os")?.now == "3m 0s")
        // Seconds are under sixty: "6h 59m 785" is not 78 seconds.
        #expect(mendFigure("6h 59m 785") == nil)
    }

    @Test func aFigureAlreadyWrittenRightIsLeft() {
        for figure in ["0", "98", "0.00", "1.12K", "$28.40K", "20m 43s", "10 [11.8%]", "9.66K [4.4%]"] { #expect(mendFigure(figure) == nil) }
    }

    // MARK: Witnessed: a digit or a point changed, and something to say which

    @Test func aLostPointOrADigitIsNotMendedOnTheTextAlone() {
        // "25102M" was 351.08M, "122R" 1.32B, "005 55M" 905.55M: the text alone gets each wrong.
        for figure in ["25102M", "122R", "005 55M", "2 08฿", "1910.470]"] { #expect(mendFigure(figure) == nil) }
    }

    @Test func theShareSettlesWhatTheBracketAndThePercentSignWere() {
        func mended(_ text: String, total: Double) -> String? { mendFigure(text, FigureWitness(total: total...total))?.now }
        #expect(mended("9119 [14.10]", total: 64833) == "9119 [14.1%]")
        #expect(mended("1910.470]", total: 4750) == "19 [0.4%]")
        #expect(mended("15.29K |5.2%]", total: 293955) == "15.29K [5.2%]")
        #expect(mended("2 10.2%]", total: 1114) == "2 [0.2%]")
        // A digit read as its lookalike, where no reading with the digits as read fits the share:
        // exchanged only with the sweeps either side to allow it as well.
        #expect(mended("51945 [14.20]", total: 224965) == nil)
        #expect(mended("18 [13.8%]", total: 566) == nil)
        #expect(mendFigure("51945 [14.20]", FigureWitness(total: 224965...224965, before: "31902 [14.2%]", after: "31990 [14.2%]"))?.now == "31945 [14.2%]")
        #expect(mendFigure("18 [13.8%]", FigureWitness(total: 566...566, before: "78 [13.8%]", after: "85 [14.4%]", takeBefore: true))
                == Mended(now: "78 [13.8%]", rule: "share-checksum", kind: "witnessed"))
    }

    @Test func aShareTheTotalContradictsAndNothingSettlesIsLeft() {
        let total = 11269.0...11269.0
        // A 1 read as a 7: one digit exchanged, and one reading the share allows.
        #expect(figureSuspect("7142 [10.1%]", total: total) != nil)
        #expect(mendFigure("7142 [10.1%]", FigureWitness(total: total)) == nil)
        #expect(mendFigure("7142 [10.1%]", FigureWitness(total: total, before: "1140 [10.1%]", after: "1150 [10.2%]"))?.now == "1142 [10.1%]")
        // No lookalike of a 9 fits.
        #expect(figureSuspect("9142 [10.1%]", total: total) != nil)
        #expect(mendFigure("9142 [10.1%]", FigureWitness(total: total)) == nil)
        #expect(figureSuspect("1138 [10.1%]", total: total) == nil)
        // A count with its share lost is no row of Killed With Effect Active; a bare zero is.
        #expect(figureSuspect("7142", total: total) != nil)
        #expect(figureSuspect("0", total: total) == nil)
    }

    @Test func theSweepFilmedWithTheScreenshotSettlesTheRest() {
        // A point put back, where it falls between the sweep before and the one after.
        #expect(mendFigure("38192M", FigureWitness(before: "381.92M", after: "382.17M", takeBefore: true))
                == Mended(now: "381.92M", rule: "between-neighbours", kind: "witnessed"))
        #expect(mendFigure("912R", FigureWitness(before: "9.12B", after: "9.13B", takeBefore: true))?.now == "9.12B")
        // Digits misread too: no reading of the text fits, and the sweep's own figure stands in.
        #expect(mendFigure("25102M", FigureWitness(before: "351.08M", after: "351.60M", takeBefore: true))
                == Mended(now: "351.08M", rule: "sweep-witness", kind: "witnessed"))
        // A digit is not exchanged for its lookalike on the strength of a bracket alone.
        #expect(mendFigure("24332M", FigureWitness(before: "243.35M", after: "244.98M", takeBefore: true))?.rule == "sweep-witness")
        // Well formed, and a thousand times off what the list showed: its point and suffix were lost.
        #expect(mendFigure("7040", FigureWitness(before: "7.94B", after: "7.95B", takeBefore: true))?.now == "7.94B")
        // Well formed and a little off: the game moved on between the sweep and the screenshot.
        #expect(mendFigure("7.73M", FigureWitness(before: "7.95M", after: "9.83M", takeBefore: true)) == nil)
    }

    @Test func aSweepsFigureIsHeldToTheSweepsEitherSide() {
        #expect(mendFigure("Sh 34m 8s", FigureWitness(before: "5h 33m 36s", after: "5h 34m 40s"))?.now == "5h 34m 8s")
        #expect(mendFigure("29m 1/s", FigureWitness(before: "28m 45s", after: "29m 49s"))?.now == "29m 17s")
        #expect(mendFigure("1716k", FigureWitness(before: "17.16K", after: "17.16K"))?.now == "17.16K")
        #expect(mendFigure("2.470", FigureWitness(before: "2.47Q", after: "2.48Q"))?.now == "2.47Q")
        #expect(mendFigure("", FigureWitness(before: "0", after: "0")) == Mended(now: "0", rule: "neighbours-agree", kind: "witnessed"))
        // Nothing between the neighbours, and they differ: left.
        #expect(mendFigure("TM", FigureWitness(before: "14.28M", after: "15.03M")) == nil)
    }

    // MARK: The parts

    @Test func aShareIsItsCountOverTheTotalRoundedToItsLastDecimal() {
        #expect(shareAgrees(count: "3032", share: 1.4, total: 217320...217320))
        #expect(!shareAgrees(count: "3032", share: 1.5, total: 217320...217320))
        // An abbreviated count is held to its last digit.
        #expect(shareAgrees(count: "9.66K", share: 4.4, total: 217320...217320))
        #expect(!shareAgrees(count: "1.33K", share: 5.4, total: 135090...135090))
    }

    @Test func aFigureIsARangeOfWhatItCanStandFor() {
        #expect(figureRange("45301") == 45301...45301)
        #expect(figureRange("9.66K") == 9650...9670)
        #expect(figureRange("$1.66B") == 1.65e9...1.67e9)
        #expect(figureRange("3032 [1.4%]") == 3032...3032)
        #expect(figureRange("1h 9m 13s") == 4153...4153)
        #expect(figureRange("3 40R") == nil)
    }

    @Test func aStampIsSeconds() throws {
        let first = try #require(stampSeconds("2026-12-06T20-10-08-146")), second = try #require(stampSeconds("2026-12-07T00-00-00"))
        #expect(abs(second - first - (3 * 3600 + 49 * 60 + 51.854)) < 0.001)
        #expect(stampSeconds("2026-12-06") == nil)
    }

    @Test func theStripWritesThreeDigitsAndTwoDecimals() {
        for figure in ["279.14M", "1.16B", "7", "920"] { #expect(isStripFigure(figure, perSecond: false)) }
        for figure in ["119/s", "0.21/s", "2.73K/s"] { #expect(isStripFigure(figure, perSecond: true)) }
        for figure in ["1.168", "1168", "3.088", "12B"] { #expect(!isStripFigure(figure, perSecond: false)) }
        #expect(!isStripFigure("119", perSecond: true))
    }

    @Test func aKeptPictureIsReadAgainByWhatItsNameSaysItIs() {
        #expect(rereadKind("2026-12-06T15-46-05-666.png") == .panel)
        #expect(rereadKind("2026-12-06T15-46-05.png") == .panel)
        #expect(rereadKind("2026-12-06T23-12-56-311-stats.png") == .stats)
        #expect(rereadKind("2026-12-06T15-56-49-368-survival.png") == .survival)
        #expect(rereadKind("2026-12-06T15-56-49-368-utility.png") == .utility)
        for other in ["perks-2026-12-06T16-48-06-630.png", "round-stats-2026-12-06T23-21-41-088-2.png", "upgrade-info-2026-12-06T15-46-26-616.png",
                      "coin-bonuses-2026-12-06T15-46-06-997.png", "perk-bar-2026-12-06T16-48-05-000.png", "demon-2026-12-06T16-48-05-000.png"] {
            #expect(rereadKind(other) == .other)
        }
    }

    @Test func aCardsSuffixReadAsASmallCyrillicLetterIsItsSuffix() {
        #expect(cardValue("403.80м")?.number == 403_800_000)
        #expect(cardValue("78.11฿")?.number == 78_110_000_000)
        // The s suffix (10^21) before a unit; alone, an s is seconds.
        #expect(cardValue("1.25s/sec")?.number == 1.25e21 && cardValue("1.25s/sec")?.unit == "/sec")
        #expect(cardValue("5.55s")?.number == 5.55 && cardValue("5.55s")?.unit == "s")
        // Seconds are not the s suffix.
        #expect(cardValue("5.55 sec") == CardValue(number: 5.55, unit: "s"))
    }

    @Test func aSampleOfTheStatsScreenshotsThatPassedIsKept() {
        #expect(statsSampleDue(wave: 50, every: 50, unread: false, keptUnread: 0))
        #expect(!statsSampleDue(wave: 51, every: 50, unread: false, keptUnread: 0))
        #expect(!statsSampleDue(wave: 50, every: 0, unread: false, keptUnread: 0))
        // One with a row unread is kept whatever the wave, until the run has its share of them.
        #expect(statsSampleDue(wave: 51, every: 50, unread: true, keptUnread: 199))
        #expect(!statsSampleDue(wave: 51, every: 50, unread: true, keptUnread: 200))
    }

    @Test func theRowsBesideTheCountsAreKeptOnlyAsFiguresTheGameWrites() {
        func row(_ section: String?, _ label: String, _ value: String, by: FigureReader = .vote, cut: Bool = false, doubted: Bool = false) -> ReadRow {
            ReadRow(row: StatsRow(section: section, label: label, value: value, doubted: doubted), by: by, cut: cut)
        }
        let settled = settledMore([
            row("Killed With Effect Active", "Spotlight", "35056 [13.0%]"),
            row("Killed With Effect Active", "Golden Tower", "38701 [14.30]"),   // mended by its share
            row("Killed With Effect Active", "Orbs", "71606 [20.5%]"),           // its share is not its count
            row("Coins", "Coins Earned", "3 40R"),                               // no form, and nothing to settle it
            row("Coins", "Golden Tower", "5.73฿"),                               // the suffix's lookalike
            row("Total Enemies", "an", "42424", by: .glyph),                     // no row's name
            row(nil, "Death Wave", "13.38K [5.0%]", cut: true),                  // cut by the list's edge
            row("Coins", "Death Wave", "1.12M", doubted: true),                  // the recogniser doubted it
            row("Coins", "Spotlight", "9.70B", by: .glyph),
        ], total: 270392...270392)
        #expect(settled.more == ["Killed With Effect Active/Spotlight": "35056 [13.0%]", "Killed With Effect Active/Golden Tower": "38701 [14.3%]",
                                 "Coins/Golden Tower": "5.73B", "Coins/Spotlight": "9.70B"])
        #expect(settled.unread == ["Killed With Effect Active/Orbs": "71606 [20.5%]", "Coins/Coins Earned": "3 40R", "Total Enemies/an": "42424",
                                   "Coins/Death Wave": "1.12M"])
    }

    // MARK: A run's files

    @Test func aRunIsMendedBesideItsOwnFiles() throws {
        let folder = NSTemporaryDirectory() + "mend-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func sweep(_ at: String, _ earned: String) -> String {
            #"{"at":"\#(at)","battle":1,"kind":"statsSweep","title":"Tier7-Wave12","sections":{"Coins":{"Coins Earned":"\#(earned)"},"Battle Report":{"Game Time":"1m 445"}}}"#
        }
        let sweeps = [sweep("2026-12-06T20-10-06-100", "3.40B"), sweep("2026-12-06T20-10-14-100", "3.41B")]
        let row = #"{"battle":1,"panelWave":11,"statsCapturedAt":"2026-12-06T20-10-08-146","stats":{"Total Enemies":"217320"},"#
            + #""statsMore":{"Coins/Coins Earned":"3 40R","Killed With Effect Active/Orbs":"45301 [20.80]","Killed With Effect Active/Spotlioht":"27149 [12.5%]"},"#
            + #""towerStrip":{"capturedAt":"2026-12-06T20-10-01-007","damage":"279.14M","regen":"2.73K/s"}}"#
        try (sweeps.joined(separator: "\n") + "\n").write(toFile: "\(folder)/stats-sections.jsonl", atomically: true, encoding: .utf8)
        try (row + "\n").write(toFile: "\(folder)/readings.jsonl", atomically: true, encoding: .utf8)

        let audit = try #require(auditRun(folder))
        let files = mendedFiles(audit)
        let mended = try #require(files["readings.mended.jsonl"]?.first.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] })
        let more = try #require(mended["statsMore"] as? [String: String])
        #expect(more["Coins/Coins Earned"] == "3.40B")
        #expect(more["Killed With Effect Active/Orbs"] == "45301 [20.8%]")
        // "Spotlioht" folds onto Spotlight, whose share holds.
        #expect(more["Killed With Effect Active/Spotlight"] == "27149 [12.5%]")
        #expect((mended["statsMoreMended"] as? [String: String])?["Coins/Coins Earned"] == "3 40R")
        let time = try #require(files["stats-sections.mended.jsonl"]?.first.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] })
        #expect((time["sections"] as? [String: [String: String]])?["Battle Report"]?["Game Time"] == "1m 44s")
        let corrections = try #require(files["corrections.jsonl"])
        #expect(corrections.count == 4)
        #expect(corrections.contains { $0.contains(#""rule":"between-neighbours""#) && $0.contains(#""was":"3 40R""#) })
        // The run's own files are as they were.
        #expect(try String(contentsOfFile: "\(folder)/readings.jsonl", encoding: .utf8) == row + "\n")
        #expect(audit.tallies["statsMore"]?.malformed == 2)
    }
}
