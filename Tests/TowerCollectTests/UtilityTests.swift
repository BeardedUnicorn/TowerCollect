// The STATS tab's Utility section: reading its six rows, the checks they are held to, the rules
// of the driver's visit, and what a wave's row says of it.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words as the recogniser gives them: a label at the left of a row, its figure at the right.
/// `y` is measured from the top, as a fraction of the height.
private func rowWords(_ label: String, _ value: String?, y: Double) -> [Word] {
    [Word(text: label, box: CGRect(x: 0.19, y: 1 - y - 0.008, width: 0.25, height: 0.016))]
        + (value.map { [Word(text: $0, box: CGRect(x: 0.78, y: 1 - y - 0.008, width: 0.05, height: 0.016))] } ?? [])
}

private func heading(_ text: String, y: Double) -> Word { Word(text: text, box: CGRect(x: 0.4, y: 1 - y - 0.01, width: 0.2, height: 0.02)) }

private func reading(_ wave: Int, _ counts: [Int], tier: Int = 6) -> UtilityReading {
    var reading = UtilityReading()
    (reading.tier, reading.wave) = (tier, wave)
    for (name, count) in zip(utilityNames, counts) { reading.texts[name] = String(count) }
    return reading
}

@Suite struct UtilityRuleTests {
    @Test func aLabelIsOneOfTheSixNamesOrNone() {
        #expect(utilityIndex("Recovery Packages") == 0)
        #expect(utilityIndex(" enemy health levels skipped ") == 5)
        // A letter or two out, as the recogniser has it now and then.
        #expect(utilityIndex("Free Atlack Upgrade") == 1)
        #expect(utilityIndex("Enemy Attack Leveis Skipped") == 4)
        // A row cut by the list's edge, as the sweeps of 2026-12-03 read it: not taken.
        #expect(utilityIndex("Rocovory Dackagos") == nil)
        #expect(utilityIndex("Waves Skipped") == nil)
        #expect(utilityIndex("Free Upgrade") == nil)
    }

    @Test func theSixRowsAreFoundByNameAndByWhereTheyStand() throws {
        var words = [Word(text: "Tier 6 - Wave 86", box: CGRect(x: 0.3, y: 0.82, width: 0.4, height: 0.03)),
                     Word(text: "WAVE INFO", box: CGRect(x: 0.2, y: 0.77, width: 0.2, height: 0.02)), Word(text: "STATS", box: CGRect(x: 0.6, y: 0.77, width: 0.1, height: 0.02))]
        // Health Regenerated has a "Recovery Packages" of its own, further up.
        words += [heading("Health Regenerated", y: 0.27)] + rowWords("Recovery Packages", "2.73B", y: 0.30)
        words += [heading("Utility", y: 0.40)]
        let values = ["46", "53", "59", "56", "0", "2"]
        for (index, name) in utilityNames.enumerated() where index != 2 { words += rowWords(name, values[index], y: 0.44 + 0.028 * Double(index)) }
        let places = try #require(utilityRowsPlaced(words))
        #expect(places.found == 5)
        #expect(abs(places.firstRowY - 0.44) < 0.001 && abs(places.pitch - 0.028) < 0.0005)
        // All six, the one whose label was missed placed between its neighbours.
        #expect(places.rows.map { $0.row.label } == utilityNames)
        #expect(places.rows.map { $0.row.value } == ["46", "53", nil, "56", "0", "2"])
        #expect(abs(Double(1 - places.rows[2].label.box.midY) - 0.496) < 0.001)
        // One label alone places nothing: it may be the other section's.
        #expect(utilityRowsPlaced(rowWords("Recovery Packages", "2.73B", y: 0.30)) == nil)
    }

    @Test func aRowUnderTheTabsOrOffTheFootIsNotPlaced() throws {
        var words = [Word(text: "WAVE INFO", box: CGRect(x: 0.2, y: 0.77, width: 0.2, height: 0.02))]
        // Only the last two rows show, at the top of the list: the four above are behind the tabs.
        words += rowWords(utilityNames[4], "0", y: 0.27) + rowWords(utilityNames[5], "2", y: 0.298)
        let places = try #require(utilityRowsPlaced(words))
        #expect(places.rows.map { $0.row.label } == [utilityNames[4], utilityNames[5]])
        // Where the first row would be, for the driver to steer by.
        #expect(abs(places.firstRowY - (0.27 - 4 * 0.028)) < 0.001)
    }

    @Test func aCountIsAWholeNumberOrAnAbbreviatedOne() {
        #expect(utilityCount("131") == "131")
        #expect(utilityCount("1.09K") == "1.09K")
        #expect(utilityCount("2.73B") == "2.73B")
        #expect(utilityCount("12 [3.4%]") == nil)
        #expect(utilityCount("$5") == nil)
        #expect(utilityCount("l3I") == nil)
        #expect(utilityCount(nil) == nil)
    }

    @Test func aCountNeverFallsWithinABattle() {
        var watch = UtilityWatch()
        var first = reading(86, [46, 53, 59, 56, 0, 2])
        watch.check(&first)
        #expect(first.complete)
        // One count below the last: left out and named, the rest kept.
        var second = reading(87, [46, 54, 39, 56, 0, 2])
        second.voteRows = ["Free Defense Upgrade"]
        watch.check(&second)
        #expect(second.texts["Free Defense Upgrade"] == nil)
        #expect(second.suspect == ["Free Defense Upgrade: 39 after 59"])
        #expect(second.texts["Free Attack Upgrade"] == "54" && !second.complete && second.voteRows.isEmpty)
        // The count it is held to is still the last one accepted.
        var third = reading(88, [47, 54, 60, 56, 0, 2])
        watch.check(&third)
        #expect(third.complete && third.texts["Free Defense Upgrade"] == "60")
    }

    @Test func aNewBattleStartsTheCountsAgain() {
        var watch = UtilityWatch()
        var late = reading(3340, [1737, 2368, 2544, 1708, 717, 706])
        watch.check(&late)
        var early = reading(2, [0, 1, 0, 1, 0, 0])
        watch.check(&early)
        #expect(early.complete && early.texts["Recovery Packages"] == "0")
        // Another tier is another battle too.
        var other = reading(5, [0, 0, 0, 0, 0, 0], tier: 7)
        watch.check(&other)
        #expect(other.complete)
    }

    @Test func aCountThatStaysBelowThreeTimesShowsTheHigherOneWasMisread() {
        var watch = UtilityWatch()
        var first = reading(10, [5, 5, 5, 5, 0, 0])
        watch.check(&first)
        // "7" read as "71".
        var misread = reading(11, [71, 5, 5, 5, 0, 0])
        watch.check(&misread)
        #expect(misread.complete)
        var counts: [String?] = []
        for (wave, packages) in [(12, 7), (13, 8), (14, 8), (15, 9)] {
            var next = reading(wave, [packages, 5, 5, 5, 0, 0])
            watch.check(&next)
            counts.append(next.texts["Recovery Packages"])
            if wave == 14 { #expect(next.suspect.first?.contains("taken after three readings below 71") == true) }
        }
        #expect(counts == [nil, nil, "8", "9"])
    }

    @Test func anAbbreviatedCountIsHeldToItsLastDigit() {
        var watch = UtilityWatch()
        var first = reading(900, [0, 0, 0, 0, 0, 0])
        first.texts["Recovery Packages"] = "1.09K"
        watch.check(&first)
        // 1.09K is anything from 1085 to 1095: a whole number in that range has not fallen.
        var second = reading(901, [0, 0, 0, 0, 0, 0])
        second.texts["Recovery Packages"] = "1.10K"
        watch.check(&second)
        #expect(second.complete)
        var third = reading(902, [0, 0, 0, 0, 0, 0])
        third.texts["Recovery Packages"] = "1.02K"
        watch.check(&third)
        #expect(third.suspect == ["Recovery Packages: 1.02K after 1.10K"])
    }

    @Test func theSkipCountsAreHeldBesideTheWaveInfoModals() {
        let utility = ["Enemy Attack Levels Skipped": "131", "Enemy Health Levels Skipped": "140", "Recovery Packages": "700"]
        #expect(utilitySkipDifference(utility, attackSkips: 131, healthSkips: 140).isEmpty)
        // As the sweep of 2026-12-03 at wave 832 had it: 45 beside the modal's 44.
        #expect(utilitySkipDifference(utility, attackSkips: 130, healthSkips: 140) == ["attack": 1])
        #expect(utilitySkipDifference(utility, attackSkips: 133, healthSkips: 139) == ["attack": -2, "health": 1])
        // Nothing to hold a count beside is no difference.
        #expect(utilitySkipDifference(utility, attackSkips: nil, healthSkips: nil).isEmpty)
        #expect(utilitySkipDifference(["Recovery Packages": "700"], attackSkips: 5, healthSkips: 5).isEmpty)
        // An abbreviated count is held to its last digit.
        #expect(utilitySkipDifference(["Enemy Attack Levels Skipped": "1.09K"], attackSkips: 1093, healthSkips: nil).isEmpty)
        #expect(utilitySkipDifference(["Enemy Attack Levels Skipped": "1.09K"], attackSkips: 1120, healthSkips: nil) == ["attack": -30])
    }

    /// A visit is begun only when the longest of the last three fits: the average of visits of
    /// 3.5, 5.2 and 6.7 seconds is under five, and a visit of 6.7 does not fit where five does.
    @Test func aVisitIsTakenToNeedWhatTheLongestOfTheLastThreeDid() {
        let state = UtilityState()
        #expect(state.expectedTrip == 2.0)
        state.lastTrips = [5.2, 6.7, 4.4]
        #expect(state.expectedTrip == 6.7)
        #expect(!UtilityPlan.worthLeaving(age: 1.0, lastWave: 8.0, roundTrip: state.expectedTrip, speed: 5))
        state.lastTrips = [3.1, 3.3, 3.0]
        #expect(state.expectedTrip == 3.3)
        #expect(UtilityPlan.worthLeaving(age: 1.0, lastWave: 8.0, roundTrip: state.expectedTrip, speed: 5))
        state.reset()
        #expect(state.lastTrips.isEmpty && state.returnCheck == nil)
    }

    @Test func aVisitIsOnlyMadeWhenTheWaveLeavesTimeForIt() {
        // An eight-second wave, just begun, and a visit of three seconds: time enough.
        #expect(UtilityPlan.worthLeaving(age: 0.9, lastWave: 8.05, roundTrip: 3.2, speed: 5))
        // The wave is already old, or the last one was short (a skipped wave, a faster game).
        #expect(!UtilityPlan.worthLeaving(age: 4.0, lastWave: 8.05, roundTrip: 3.2, speed: 5))
        #expect(!UtilityPlan.worthLeaving(age: 0.9, lastWave: 5.2, roundTrip: 3.2, speed: 5))
        // With no wave timed yet it goes by the game's speed: 35 seconds of wave and cooldown.
        #expect(UtilityPlan.worthLeaving(age: 0.9, lastWave: nil, roundTrip: 3.2, speed: 5))
        #expect(!UtilityPlan.worthLeaving(age: 0.9, lastWave: nil, roundTrip: 3.2, speed: 7.5))
    }

    @Test func theDistanceIsCoveredInAsFewDragsAsTheListAllows() {
        #expect(UtilityPlan.drags(1.31, longest: 0.668) == 2)
        #expect(UtilityPlan.drags(1.34, longest: 0.668) == 3)
        #expect(UtilityPlan.drags(0.668, longest: 0.668) == 1)
        #expect(UtilityPlan.drags(0, longest: 0.668) == 0)
    }

    /// Each way is one drag unless the tenth figure says otherwise, and the way there is timed
    /// apart from the way back only when its own four figures are given.
    @Test func theDragsAreTimedAsTheEnvironmentAsks() {
        let usual = UtilityDrag(nil)
        // The way back is held half a second, so that the list does not coast on after the lift.
        #expect(usual.oneDrag && usual.back == .init(steps: 16, step: 0.015, hold: 0.5, settle: 0.15) && usual.there.hold == 0.2 && usual.between == 0.3)
        // The four figures there were before: the way there has them too, held 0.2 seconds at the most.
        let four = UtilityDrag("10,0.02,0.25,0.1")
        #expect(four.back == .init(steps: 10, step: 0.02, hold: 0.25, settle: 0.1) && four.there == .init(steps: 10, step: 0.02, hold: 0.2, settle: 0.1))
        #expect(four.between == 0.3 && four.oneDrag)
        let ten = UtilityDrag("16,0.015,0.3,0.15,8,0.01,0.05,0.1,0.2,0")
        #expect(ten.there == .init(steps: 8, step: 0.01, hold: 0.05, settle: 0.1) && ten.between == 0.2 && !ten.oneDrag)
        // Figures that make no drag are not taken.
        #expect(UtilityDrag("1,0.015,0.3,0.15").back == usual.back && UtilityDrag("a,b").back == usual.back)
    }

    /// The return is judged by the first reading of the list at rest after the way back, complete
    /// or not; the list of 2026-12-04 kept Total Enemies at 0.335 with rows 0.0277 apart.
    @Test func aReturnIsJudgedWhereTheListCameToRest() throws {
        let (homeY, pitch) = (0.335, 0.0277)
        func verdict(_ rest: ListRest?, movesNow: Int = 7, waited: Double = 1) -> UtilityPlan.ReturnVerdict {
            UtilityPlan.returnVerdict(rest: rest, homeY: homeY, pitch: pitch, moves: 7, movesNow: movesNow, waited: waited)
        }
        // Nothing at rest yet: the last rest was before the way back.
        #expect(verdict(nil) == .wait)
        #expect(verdict(ListRest(y: 0.2, complete: true, moves: 6)) == .wait)
        func rested(_ rest: ListRest) -> (off: Double, correct: Bool)? {
            guard case let .rested(off, correct) = verdict(rest) else { return nil }
            return (off, correct)
        }
        // Coasted two and a half rows on, Total Enemies cut by the list's top: dragged back.
        let cut = try #require(rested(ListRest(y: homeY - 2.5 * pitch, complete: false, moves: 7)))
        #expect(abs(cut.off + 2.5 * pitch) < 1e-12 && cut.correct)
        // Within a row: learned from, and left.
        let near = try #require(rested(ListRest(y: homeY + 0.4 * pitch, complete: true, moves: 7)))
        #expect(abs(near.off - 0.4 * pitch) < 1e-12 && !near.correct)
        // Nowhere a drag back could leave it: not dragged.
        let far = try #require(rested(ListRest(y: homeY + 0.35, complete: false, moves: 7)))
        #expect(abs(far.off - 0.35) < 1e-12 && !far.correct)
        // Dragged again since (a nudge, a sweep): nothing will say.
        #expect(verdict(ListRest(y: homeY, complete: true, moves: 7), movesNow: 8) == .moved)
        // Two readings at rest that say nothing: found the slow way. Time away from STATS (a
        // gem looked for) is not counted against it, short of ten seconds with no reading at all.
        #expect(verdict(ListRest(y: nil, complete: false, moves: 7, blind: 1), waited: 5) == .wait)
        #expect(verdict(ListRest(y: nil, complete: false, moves: 7, blind: 2), waited: 1) == .lost)
        #expect(verdict(nil, waited: 4.5) == .wait)
        #expect(verdict(nil, waited: 10) == .lost)
        #expect(verdict(ListRest(y: homeY, complete: true, moves: 6), waited: 10.5) == .lost)
    }

    /// A list a row off its place still shows thirteen of the section's labels, and half of
    /// the first, which the recogniser reads all the same: where the rows stand is told by the
    /// thirteen.
    @Test func whereTheRowsStandIsToldByTheRowsUnderTheFirst() throws {
        let pitch = 0.0277, home = 0.262
        func labels(off: Double, from first: Int = 0) -> [(name: String, word: Word)] {
            statNames.enumerated().filter { $0.offset >= first }.map { index, name in
                (name, Word(text: name, box: CGRect(x: 0.18, y: 1 - (home + off + Double(index) * pitch) - 0.008, width: 0.2, height: 0.016)))
            }
        }
        #expect(abs(try #require(statsRowsStand(labels(off: 0), pitch: pitch)) - home) < 1e-9)
        #expect(abs(try #require(statsRowsStand(labels(off: -0.03), pitch: pitch)) - (home - 0.03)) < 1e-9)
        // The first rows scrolled out of sight: the rest still say.
        #expect(abs(try #require(statsRowsStand(labels(off: -0.1, from: 4), pitch: pitch)) - (home - 0.1)) < 1e-9)
        // Too few rows to go by.
        #expect(statsRowsStand(labels(off: 0, from: 9), pitch: pitch) == nil)
    }

    /// The list of 2026-12-04, come to rest with Total Enemies cut in two: its top at 0.262 of
    /// the height, rows 0.0277 apart, and the row's middle at 0.2655.
    @Test func aRowCutByTheListsTopIsBroughtAWholeRowUnderIt() throws {
        let down = try #require(UtilityPlan.nudge(stands: 0.2655, listTop: 0.262, pitch: 0.0277))
        #expect(abs(down - 0.0242) < 1e-4)
        // A row that shows whole is left where it is, however the reading fell short.
        #expect(UtilityPlan.nudge(stands: 0.262 + 0.6 * 0.0277, listTop: 0.262, pitch: 0.0277) == nil)
        #expect(UtilityPlan.nudge(stands: 0.31, listTop: 0.262, pitch: 0.0277) == nil)
        // Rows out of sight above the top: still one drag, up to three tenths of the height.
        #expect(abs(try #require(UtilityPlan.nudge(stands: 0.1, listTop: 0.262, pitch: 0.0277)) - 0.1897) < 1e-4)
        #expect(UtilityPlan.nudge(stands: -0.1, listTop: 0.262, pitch: 0.0277) == nil)
    }

    @Test func howFarTheListMovedIsReadOffItsLabels() throws {
        func look(_ offset: Double) -> [Word] {
            var words = [Word(text: "Tier 6 - Wave 86", box: CGRect(x: 0.3, y: 0.82, width: 0.4, height: 0.03)), Word(text: "WAVE INFO", box: CGRect(x: 0.2, y: 0.77, width: 0.2, height: 0.02))]
            // "Death Wave" is in two sections: a label seen twice says nothing.
            for (index, name) in ["Projectiles Count", "Land Mines Spawned", "Thunder Bot Stuns", "Death Wave", "Waves Skipped", "Death Wave"].enumerated() {
                words += rowWords(name, "12", y: 0.3 + 0.028 * Double(index) + offset)
            }
            return words
        }
        let shift = try #require(listShift(from: look(0), to: look(0.21)))
        #expect(abs(shift - 0.21) < 0.0001)
        #expect(listShift(from: look(0), to: [heading("Coins", y: 0.5)]) == nil)
    }

    @Test func visitsThatRunOverWavesAreMadeLessOften() {
        let state = UtilityState()
        for _ in 0..<17 { #expect(!state.noted(overran: false)) }
        #expect(!state.noted(overran: true))
        #expect(!state.noted(overran: true))
        #expect(state.noted(overran: true))
        #expect(state.every == 2 && state.overruns == 3 && state.visits == 20)
        // The count starts again at the new pace, and stops at every eighth wave.
        for _ in 0..<3 { _ = state.noted(overran: true) }
        for _ in 0..<3 { _ = state.noted(overran: true) }
        #expect(state.every == 8)
        for _ in 0..<3 { #expect(!state.noted(overran: true)) }
        #expect(state.every == 8)
        // Twenty visits running that kept within their wave, and they are made more often again.
        for _ in 0..<19 { #expect(!state.noted(overran: false)) }
        #expect(state.noted(overran: false))
        #expect(state.every == 4)
    }

    @Test func theOptionSaysHowOftenOrNever() throws {
        #expect(try parseOptions(["--stats"]).utilityEvery == 1)
        #expect(try parseOptions(["--stats", "--utility-every", "4"]).utilityEvery == 4)
        #expect(try parseOptions(["--stats", "--utility-every", "0"]).utilityEvery == 0)
        #expect((try? parseOptions(["--utility-every", "2"])) == nil)
        #expect((try? parseOptions(["--stats", "--utility-every", "often"])) == nil)
    }

    @Test func aLineOfTheCsvHasTheSixCountsInTheListsOrder() {
        var read = reading(86, [46, 53, 59, 56, 0, 2])
        read.voteRows = ["Recovery Packages"]
        #expect(utilityCsvHeader == "capturedAt,file,tier,wave,complete,RecoveryPackages,FreeAttackUpgrade,FreeDefenseUpgrade,FreeUtilityUpgrade,EnemyAttackLevelsSkipped,EnemyHealthLevelsSkipped,reader,suspect")
        #expect(utilityCsvLine(read, capturedAt: "2026-12-03T03-24-50-313", file: "") == "2026-12-03T03-24-50-313,,6,86,yes,46,53,59,56,0,2,vote,")
        read.texts["Free Attack Upgrade"] = nil
        read.suspect = ["Free Attack Upgrade: 3 after 53"]
        #expect(utilityCsvLine(read, capturedAt: "x", file: "x-utility.png") == "x,x-utility.png,6,86,no,46,,59,56,0,2,vote,Free Attack Upgrade: 3 after 53")
    }
}

extension SharedStateTests {
@Suite struct UtilityTests {
    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("towercollect-tests-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        options = Options()
        outDir = folder
        watchedWave = nil
        watchedWaveWritten = false
        heldIncomplete = nil
        waitingRows = []
        finishedTrips = []
        statsByWave = [:]
        statsMeta = [:]
        tripSeconds = [:]
        battlesWritten = 1
        lastRowWave = nil
        rowsWritten = 0
        tripStats = [:]
        visitsUnderWay = []
        visitSeconds = [:]
        lastSignature = nil
        previousUnkept = nil
        count = 0
        utilityState.reset()
        survivalState.reset()
    }

    func wave(_ number: Int, attack: Int = 0, health: Int = 0) -> Reading {
        var reading = waveThree()
        reading.tier = 6
        reading.panelWave = number
        (reading.attackSkips, reading.healthSkips) = (attack, health)
        return reading
    }

    func rows() -> [[String: Any]] {
        guard let text = try? String(contentsOfFile: jsonPath, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) ?? [:] }
    }

    /// The Utility section as the survey of 2026-12-01 showed it (Tier 2, wave 2), with what is
    /// outside the modal blacked out. No sweep keeps its screenshots, so this is the only real
    /// one there is: its counts are single digits.
    private var screenshot: CGImage? {
        loadImage(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/stats-utility.png").path)
    }

    /// Three incomplete readings of the list as it stands set the nudge off; readings across a drag
    /// do not, and a screenshot of a list that may still be coasting counts for nothing. (The
    /// count is the STATS lane's own: the test runs with the others that use the program's state.)
    @Test func theNudgeCountsReadingsOfTheListAsItStands() throws {
        var cut = StatsReading()
        cut.rowsStand = 0.265
        (statsOffLooks, statsOffMoves) = (0, nil)
        statsOff.withLock { $0 = nil }
        defer {
            (statsOffLooks, statsOffMoves) = (0, nil)
            statsOff.withLock { $0 = nil }
        }
        noteStatsOff(cut, moves: 3)
        noteStatsOff(cut, moves: 3)
        noteStatsOff(cut, moves: nil)
        noteStatsOff(cut, moves: 4)
        noteStatsOff(cut, moves: 4)
        #expect(statsOff.withLock { $0 } == nil)
        noteStatsOff(cut, moves: 4)
        let off = try #require(statsOff.withLock { $0 })
        #expect(off.stands == 0.265 && off.moves == 4)
    }

    /// What the lane keeps of the list at rest: a reading that says where the row is, and how many
    /// since the last drag said nothing; one that says nothing does not undo one that said.
    @Test func theListAtRestIsKeptSinceTheLastDrag() throws {
        utilityState.rest.withLock { $0 = nil }
        defer { utilityState.rest.withLock { $0 = nil } }
        var cut = StatsReading()
        cut.rowsStand = 0.265
        let blind = StatsReading()
        noteStatsRest(blind, homeY: nil, moves: nil)
        #expect(utilityState.rest.withLock { $0 } == nil)
        noteStatsRest(blind, homeY: nil, moves: 5)
        noteStatsRest(blind, homeY: nil, moves: 5)
        #expect(utilityState.rest.withLock { $0 } == ListRest(y: nil, complete: false, moves: 5, blind: 2))
        noteStatsRest(blind, homeY: nil, moves: 6)
        noteStatsRest(cut, homeY: nil, moves: 6)
        noteStatsRest(blind, homeY: nil, moves: 6)
        #expect(utilityState.rest.withLock { $0 } == ListRest(y: 0.265, complete: false, moves: 6, blind: 2))
    }

    @Test func theSixRowsAreReadFromARealScreenshot() throws {
        recogniser.replace()
        let image = try #require(screenshot)
        let read = readUtility(image)
        #expect(read.tier == 2 && read.wave == 2)
        #expect(read.texts == ["Recovery Packages": "0", "Free Attack Upgrade": "1", "Free Defense Upgrade": "0", "Free Utility Upgrade": "1",
                               "Enemy Attack Levels Skipped": "0", "Enemy Health Levels Skipped": "0"])
        #expect(read.complete && read.suspect.isEmpty && read.found == 6)
        // Under Utility, Counts: Second Wind and Demon Mode, read the same way.
        #expect(read.counts == ["Second Wind": "0", "Demon Mode": "0"])
        // The first row is 628 pixels down a screenshot of 1902, and rows are 52.7 apart.
        let first = try #require(read.firstRowY)
        #expect(abs(first - 628.0 / 1902) < 0.004)
        // The title the driver read off the screenshot is the wave the counts are for.
        #expect(readUtility(image, title: "Tier2-Wave3").wave == 3)
    }

    /// The list and its title cut out before they are read, as the readers do: the same rows and
    /// title as a read of the whole window, each where the whole read put it.
    @Test func theListCutOutFirstReadsAsTheWholeWindowDoes() throws {
        recogniser.replace()
        let image = try #require(screenshot)
        let whole = recognise(Shot(image), as: preparations[0])
        let part = recogniseParts(Shot(image), as: preparations[0], regions: [statsReadRegion, statsTitleRegion])
        for text in utilityNames + ["Tier 2 - Wave 2", "Utility", "Counts"] {
            let inWhole = try #require(whole.first { $0.text == text }, "\(text) in the whole read")
            let inPart = try #require(part.first { $0.text == text }, "\(text) in the cut-out read")
            // Across, the recogniser's box for a word moves by a few pixels with the picture it is
            // shown (the heading's by six); down, which is what places the rows, it holds.
            #expect(abs(inWhole.box.midX - inPart.box.midX) < 0.008 && abs(inWhole.box.midY - inPart.box.midY) < 0.004, "\(text): \(inWhole.box) and \(inPart.box)")
        }
        // Nothing outside the parts is read.
        #expect(part.allSatisfy { $0.box.minY >= statsReadRegion.minY - 0.001 && $0.box.maxY <= statsTitleRegion.maxY + 0.001 })
    }

    @Test func aScreenshotWithoutTheSectionGivesNoCounts() throws {
        recogniser.replace { _, _, _, _ in rowWords("Projectiles Count", "44", y: 0.5) + rowWords("Land Mines Spawned", "15", y: 0.53) }
        defer { recogniser.replace() }
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let read = readUtility(try #require(context.makeImage()), title: "Tier6-Wave86")
        #expect(read.texts.isEmpty && !read.complete && read.found == 0 && read.firstRowY == nil)
        #expect(read.suspect == ["the Utility section was not in view"])
    }

    @Test func aWavesRowCarriesItsUtilityCounts() {
        recordOncePerWave(wave(86, attack: 0, health: 2), capturedAt: "2026-12-03T03-24-48", path: "\(outDir)/w86.png", trip: 1)
        var read = reading(86, [46, 53, 59, 56, 0, 2])
        read.voteRows = ["Recovery Packages"]
        utilityRead(read, name: "2026-12-03T03-24-50-313-utility.png")
        utilityVisited(tier: 6, wave: 86, seconds: 3.1234, overran: false)
        tripFinished(1, seconds: 8.05)
        let row = rows().first ?? [:]
        #expect(row["utility"] as? [String: String] == ["Recovery Packages": "46", "Free Attack Upgrade": "53", "Free Defense Upgrade": "59", "Free Utility Upgrade": "56",
                                                         "Enemy Attack Levels Skipped": "0", "Enemy Health Levels Skipped": "2"])
        #expect(row["utilityCapturedAt"] as? String == "2026-12-03T03-24-50-313")
        #expect(row["utilityReader"] as? String == "vote")
        #expect(row["utilityComplete"] as? Bool == true)
        #expect(row["utilityVisitSeconds"] as? Double == 3.12)
        #expect(row["utilitySuspect"] == nil && row["utilitySkipsDiffer"] == nil && row["utilityOverran"] == nil)
        // And a line of utility.csv.
        let csv = (try? String(contentsOfFile: utilityCsvPath, encoding: .utf8))?.split(whereSeparator: \.isNewline).map(String.init) ?? []
        #expect(csv == [utilityCsvHeader, "2026-12-03T03-24-50-313,,6,86,yes,46,53,59,56,0,2,vote,"])
    }

    @Test func aRowSaysWhatWasDoubtedAndWhereTheSkipCountsDiffer() {
        recordOncePerWave(wave(87, attack: 1, health: 2), capturedAt: "2026-12-03T03-24-56", path: "\(outDir)/w87.png", trip: 1)
        var read = reading(87, [46, 54, 59, 56, 0, 3])
        read.texts["Free Defense Upgrade"] = nil
        read.suspect = ["Free Defense Upgrade: 39 after 59"]
        utilityRead(read, name: "2026-12-03T03-24-58-100-utility.png")
        utilityVisited(tier: 6, wave: 87, seconds: 9.5, overran: true)
        tripFinished(1)
        let row = rows().first ?? [:]
        #expect((row["utility"] as? [String: String])?["Free Defense Upgrade"] == nil)
        #expect((row["utility"] as? [String: String])?.count == 5)
        #expect(row["utilityComplete"] as? Bool == false)
        #expect(row["utilitySuspect"] as? [String] == ["Free Defense Upgrade: 39 after 59"])
        #expect(row["utilitySkipsDiffer"] as? [String: Int] == ["attack": -1, "health": 1])
        #expect(row["utilityOverran"] as? Bool == true)
        #expect(utilityState.differed == 1)
    }

    @Test func aWaveThatWasNotVisitedHasNoUtilityFields() {
        recordOncePerWave(wave(86), capturedAt: "2026-12-03T03-24-48", path: "\(outDir)/w86.png", trip: 1)
        utilityRead(reading(86, [46, 53, 59, 56, 0, 0]), name: "2026-12-03T03-24-50-313-utility.png")
        tripFinished(1)
        recordOncePerWave(wave(87), capturedAt: "2026-12-03T03-24-56", path: "\(outDir)/w87.png", trip: 2)
        tripFinished(2)
        #expect(rows().map { $0["utility"] != nil } == [true, false])
        #expect(rows().last?.keys.contains { $0.hasPrefix("utility") } == false)
    }

    @Test func aReadingLeftByAnEarlierBattleIsNotThisWaves() {
        // Wave 5 of the last battle was read and never written; this battle's wave 5 was not visited.
        utilityRead(reading(5, [3, 3, 3, 3, 0, 0]), name: "2026-12-03T03-00-00-000-utility.png")
        recordOncePerWave(wave(5), capturedAt: "2026-12-03T09-00-00", path: "\(outDir)/w5.png", trip: 1)
        tripFinished(1)
        #expect(rows().first?["utility"] == nil)
    }

    @Test func theRunsVisitsAreAccountedForAtItsEnd() {
        #expect(utilityAccount(ran: 600).isEmpty)
        utilityRead(reading(86, [46, 53, 59, 56, 0, 2]), name: "2026-12-03T03-24-50-313-utility.png")
        _ = utilityState.noted(overran: true)
        utilityState.secondsInAll = 3
        let lines = utilityAccount(ran: 600)
        #expect(lines.count == 2)
        #expect(lines[0].hasPrefix("Utility: 1 wave read, 1 completely") && lines[0].contains("A visit took 3.0s on average (0% of the run away from Total Enemies)."))
        #expect(lines[1].contains("1 visit ran over the end of the wave"))
    }

    /// A run whose waves were all too short to leave says so: the tournaments of 2026-12-05 had no
    /// Utility row and no closing line.
    @Test func wavesTooShortAreAccountedForWithNoVisit() {
        #expect(utilityAccount(ran: 600).isEmpty)
        utilityState.declined = 28
        let lines = utilityAccount(ran: 600)
        #expect(lines.count == 2 && lines[0].hasPrefix("Utility: 0 waves read") && lines[1].contains("28 waves were too short to leave"))
    }
}
}
