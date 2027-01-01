// The causes of incomplete reads, each from the run it was found on.
//
// The two causes of the incomplete STATS reads of the runs of 2026-12-13 and 2026-12-14 (166 of 873
// counts): a count's title held to the wave of the trip that ended, not the wave the film was made
// at, and a film's stop standing past its place with the section's first rows out of view.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func fixture(_ name: String) -> String {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
}

/// The headings a picture of the list shows, with `stop`'s at `y`: their middles in the list's view.
private func headings(with stop: String, at y: Double, pitch: Double = 0.0277, from: Double = 0.275, to: Double = 0.94) -> [Double] {
    let own = StatsListMap.places[.init(section: stop, row: nil)]!
    return StatsListMap.places.filter { $0.key.row == nil }.map { y + ($0.value - own) * pitch }.filter { $0 >= from && $0 <= to }.sorted()
}

@Suite struct CentredStopTests {
    private let total = StatsListMap.Item(section: "Total Enemies", row: nil)
    private let pitch = 52.8 / 1902

    /// Total Enemies' heading and fourteen rows are 15.8 rows of the 25 the view shows: held in
    /// the middle, they have about four rows to spare each way, where at 0.31 they had none above.
    @Test func totalEnemiesIsHeldInTheMiddleOfTheView() throws {
        let place = try #require(StatsListMap.stopPlace(total, pitch: pitch))
        #expect(abs(place.at - 0.416) < 0.005)
        #expect(place.room.past > 3.5 && abs(place.room.past - place.room.short) < 1e-9)
        // Its span, top of the heading to foot of Summoned Enemies, is inside the view either way
        // by as much as the room says.
        let top = place.at - StatsListMap.headingRows / 2 * pitch
        let foot = place.at + (StatsListMap.headingRows / 2 + 14) * pitch
        #expect(top - place.room.past * pitch >= StatsListMap.view.lowerBound - 1e-9)
        #expect(foot + place.room.short * pitch <= StatsListMap.view.upperBound + 1e-9)
    }

    /// Every stop of a wave's film has its whole span in view, with the same room either side.
    @Test func everyStopOfAWavesFilmFitsItsSpan() throws {
        for item in waveFilmStops {
            let place = filmStopPlace(item, pitch: pitch)
            #expect(place.room.past >= 0.4, "\(item.section)")
            #expect(place.at > StatsListMap.view.lowerBound && place.at < 0.6, "\(item.section)")
        }
    }

    /// The stop of 2026-12-14 02:52 stood 1.8 rows past 0.31, its first row cut: held in the middle
    /// that is well within its room. One a section past is put right.
    @Test func aStopALittlePastIsLeftAndOneASectionPastIsPutRight() throws {
        let place = try #require(StatsListMap.stopPlace(total, pitch: pitch))
        #expect(StatsListMap.stopCorrection(miss: -1.8 * pitch, pitch: pitch, room: place.room) == nil)
        #expect(StatsListMap.stopCorrection(miss: 3.5 * pitch, pitch: pitch, room: place.room) == nil)
        #expect(StatsListMap.stopCorrection(miss: -0.44, pitch: pitch, room: place.room) == -0.44)
        #expect(StatsListMap.stopCorrection(miss: -0.6, pitch: pitch, room: place.room) == -0.45)
        #expect(StatsListMap.stopCorrection(miss: 0.2, pitch: pitch, room: place.room) == 0.2)
    }

    /// A stop past its place is told by its headings now as one short of it was: up to a whole
    /// section past, where the old search stopped at a tenth of the height.
    @Test func aStopFarPastIsToldByItsHeadings() throws {
        let wanted = try #require(StatsListMap.stopPlace(total, pitch: 0.0277)).at
        for off in [-0.05, -0.194, 0.0, 0.2] {
            let seen = headings(with: "Total Enemies", at: wanted + off)
            let miss = StatsListMap.stopMiss(headings: seen, stop: total, wanted: wanted, pitch: 0.0277)
            #expect(miss.map { abs($0 - off) < 1e-9 } ?? false, "off by \(off): \(String(describing: miss)) from \(seen)")
        }
        // A single heading in view fits two places a section apart: nothing is said, and the
        // stop's words place it (`aStopPastByASectionIsToldAndSaidSo`).
        let alone = headings(with: "Total Enemies", at: wanted - 0.3)
        #expect(alone.count == 1)
        #expect(StatsListMap.stopMiss(headings: alone, stop: total, wanted: wanted, pitch: 0.0277) == nil)
    }
}

@Suite struct IncompleteWhyTests {
    /// A reading that does not add up says why, in words the timings count it by.
    @Test func anIncompleteReadingSaysWhy() {
        var reading = StatsReading()
        reading.tier = 7
        for name in statNames { reading.texts[name] = "0" }
        reading.texts["Total Enemies"] = "100"
        reading.texts["Basic"] = "44"
        reading.texts["Scatters"] = "2"
        #expect(reading.whyKind == "title")
        reading.wave = 677
        #expect(reading.why == "gap unconfirmed: 54, 0 taken")
        #expect(reading.whyKind == "gap unconfirmed")
        reading.untypedAllowed = 54
        #expect(reading.complete && reading.why == nil)
        reading.texts["Basic"] = nil
        reading.outOfView = ["Total Enemies", "Basic"]
        #expect(reading.why == "out of view: Basic")
        reading.outOfView = []
        #expect(reading.why == "not read: Basic")
    }

    /// The wave on a count's title is what orders it after the last one, whatever wave it is put
    /// down as: a lean battle's count of the film at W727 goes down as W677's.
    @Test func aCountPutDownAsAnEarlierWaveIsOrderedByItsOwnTitle() {
        var last = StatsReading()
        (last.tier, last.wave, last.shownWave) = (7, 627, 677)
        var next = StatsReading()
        (next.tier, next.wave) = (7, 727)
        #expect(UntypedGap.sameBattle(next, as: last))
        next.shownWave = 727
        next.wave = 677
        #expect(UntypedGap.sameBattle(next, as: last))
        // A lower title is a new battle.
        next.shownWave = 20
        #expect(!UntypedGap.sameBattle(next, as: last))
    }
}

// The recogniser is the program's own: these run with the others that use it, one at a time.
extension SharedStateTests {
@Suite struct IncompleteReadsTests {
    private let pitch = 52.8 / 1902

    private func fresh() {
        lastStats = nil
        statsGap = UntypedGap()
        statsLayout = nil
        recogniser.replace()
    }

    /// The lean battle of 2026-12-14 01:04, its film at W727 put down as W677's: the last count
    /// was W627's (filmed at W677), with no Scatter yet; this one has two, and 56 untyped enemies.
    private func afterW627() {
        fresh()
        var last = StatsReading()
        (last.tier, last.wave, last.shownWave) = (7, 627, 677)
        let counts = ["61881", "41375", "7636", "7612", "5139", "51", "63", "3", "2", "0", "0", "0", "0", "5.68K"]
        for (name, count) in zip(statNames, counts) { last.texts[name] = count }
        #expect(last.complete)
        lastStats = last
    }

    /// Held to the trip's wave (677), the title on the picture (727) was taken as misread, and the
    /// gap could never be taken: every count of the lean battle after its first Scatter.
    @Test func aLeanCountHeldToItsTripsWaveIsIncomplete() throws {
        let image = try #require(loadImage(fixture("stats-lean-gap-w727.png")))
        afterW627()
        defer { fresh() }
        var reading = readStats(image, expecting: (7, 677))
        reading = readStats(image, expecting: (7, 677))
        #expect(!reading.complete)
        #expect(reading.whyKind == "title")
    }

    /// A count whose title was not read is put down as the wave that ended, and is held to the last one then.
    @Test func aCountWithNoTitleIsHeldToTheLastBeforeItIsTaken() {
        afterW627()
        defer { fresh() }
        func count(summoned: String) -> StatsReading {
            var read = StatsReading()
            read.texts = lastStats!.texts
            read.texts["Summoned Enemies"] = summoned
            putDown(&read, as: (7, 677), filmWave: 727)
            return read
        }
        #expect(statNames.last == "Summoned Enemies")
        let good = count(summoned: "5.79K"), fallen = count(summoned: "5.18K")
        #expect(good.complete && good.wave == 677 && good.shownWave == nil)
        // (It was complete, and the last count from then on.)
        #expect(!fallen.complete && fallen.why == "a count below the last reading's")
    }


    /// Held to the film's own wave it reads complete on the second look, as the run's second frame
    /// of the stop would give it.
    @Test func aLeanCountHeldToItsFilmsWaveIsComplete() throws {
        let image = try #require(loadImage(fixture("stats-lean-gap-w727.png")))
        afterW627()
        defer { fresh() }
        let first = readStats(image, expecting: (7, 727))
        #expect(first.whyKind == "gap unconfirmed")
        let second = readStats(image, expecting: (7, 727))
        #expect(second.complete, "\(second.why ?? "")")
        #expect(second.wave == 727 && second.texts["Total Enemies"] == "67581" && second.untypedAllowed == 56)
    }

    /// The stop of 2026-12-14 02:52, the Total Enemies row cut at the list's top: said so, and the
    /// stop is placed (past, by its headings or its words) for a correction.
    @Test func aStopPastByARowIsToldAndSaidSo() throws {
        let image = try #require(loadImage(fixture("stats-stop-past-row.png")))
        fresh()
        defer { fresh() }
        let reading = readStats(image)
        #expect(!reading.complete)
        #expect(reading.why?.hasPrefix("out of view: Total Enemies") ?? false, "\(reading.why ?? "")")
        let total = StatsListMap.Item(section: "Total Enemies", row: nil)
        let wanted = filmStopPlace(total, pitch: pitch)
        // Coins' heading at 1258 pixels of 1902: Total Enemies' 15.8 rows above it.
        let expected = 1258.0 / 1902 - 15.8 * pitch - wanted.at
        let miss = try #require(stopMissSeen(image, item: total, wanted: wanted.at, pitch: pitch))
        #expect(abs(miss - expected) < 0.01, "\(miss) against \(expected)")
        #expect(StatsListMap.stopCorrection(miss: miss, pitch: pitch, room: wanted.room) != nil)
    }

    /// The stop of 2026-12-13 19:39, a whole section past (Coins at the top): every row out of
    /// view, and the stop placed for a correction.
    @Test func aStopPastByASectionIsToldAndSaidSo() throws {
        let image = try #require(loadImage(fixture("stats-stop-past-section.png")))
        fresh()
        defer { fresh() }
        let reading = readStats(image)
        #expect(!reading.complete)
        #expect(reading.whyKind == "out of view", "\(reading.why ?? "")")
        let total = StatsListMap.Item(section: "Total Enemies", row: nil)
        let wanted = filmStopPlace(total, pitch: pitch)
        // Coins' heading at 548 pixels of 1902.
        let expected = 548.0 / 1902 - 15.8 * pitch - wanted.at
        let miss = try #require(stopMissSeen(image, item: total, wanted: wanted.at, pitch: pitch))
        #expect(abs(miss - expected) < 0.01, "\(miss) against \(expected)")
        #expect(StatsListMap.stopCorrection(miss: miss, pitch: pitch, room: wanted.room) == -0.45)
    }
}
}

// The incomplete WAVE INFO reads of the run of 2026-12-15 12:27 (839 of its first 1,159): the Boss
// was 5.51 times Basic by the perk "Boss health -72.4%, but boss speed +50%", and fifteen reads of
// the list of perks in twenty missed that perk, its last row. Each of them made every reading until
// the next incomplete.
extension SharedStateTests {
@Suite struct BossPerkReadTests {
    /// The end of the film of 13:28, the Boss health perk whole at the list's foot: read with the
    /// rows' icons in the picture its second line was not given at all.
    @Test(.enabled(if: (try? loadPerkCatalog()) != nil)) func theListsLastRowIsReadFromTheFilmsPartOfThePicture() throws {
        recogniser.replace()
        defer { recogniser.replace() }
        let image = try #require(loadImage(fixture("perks-last-row-trade-off.png")))
        let listed = perksListed(in: filmWords(image, regions: [perkFilmKind.region]), catalog: try loadPerkCatalog())
        #expect(listed.map { $0.match.perk?.index } == [3, 10, 8, 22, 24, 25, 48], "\(listed.map(\.match.raw))")
        #expect(bossHealthKept(in: listed.map(\.match.raw)).map { abs($0 - 0.276) < 1e-9 } == true)
    }

    private func look(_ rows: [(String, Double)], panel: Bool = true) -> Look {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let words = ((panel ? [("Perks", 0.113), ("Auto Pick Perks", 0.169), ("Selected Perks", 0.223)] : []) + rows).map { text, down in
            Word(text: text, box: CGRect(x: 0.5 - Double(text.count) * 0.006, y: 1 - down - 0.009, width: Double(text.count) * 0.012, height: 0.018))
        }
        return Look(window: GameWindow(id: 1, bounds: CGRect(x: 0, y: 0, width: 642, height: 951), pid: 1), image: context.makeImage()!, words: words)
    }

    /// The Wave Info lane's request (two waves running with the Boss alone amiss) makes the list due
    /// once, in the battle it was made in.
    @Test func theLanesRequestMakesTheListOfPerksDue() {
        let was = driver.perks, battles = driver.battles, perkList = options.perkList
        defer {
            _ = pipeline.wantsPerkList(in: -2)
            (driver.perks, driver.battles, options.perkList) = (was, battles, perkList)
        }
        (driver.perks, driver.battles, options.perkList) = (PerkWatch(), 2, true)
        answerPerkListRequest()
        #expect(!driver.perks.listDue)
        // One left over from the battle before is dropped, not answered.
        pipeline.askForPerkList(of: 1)
        answerPerkListRequest()
        #expect(!driver.perks.listDue)
        pipeline.askForPerkList(of: 2)
        answerPerkListRequest()
        #expect(driver.perks.listDue)
        // A list that would not close is not opened again for it.
        (driver.perks.listDue, driver.perks.listGivenUp) = (false, true)
        pipeline.askForPerkList(of: 2)
        answerPerkListRequest()
        #expect(!driver.perks.listDue)
    }

    /// The list read once with the Boss health perk and once without it: the perk stays the
    /// battle's, and its figure with it, until a new battle.
    @Test func aReadThatMissesTheBossPerkDoesNotForgetIt() throws {
        let was = driver.perks, folder = outDir
        outDir = NSTemporaryDirectory() + "boss-perk-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        defer {
            pictureWriter.drain()
            try? FileManager.default.removeItem(atPath: outDir)
            outDir = folder
            driver.perks = was
            bossPerkKept.withLock { $0 = BossPerk() }
        }
        driver.perks = PerkWatch()
        driver.perks.catalogAsked = true
        driver.perks.catalog = PerkCatalog(perks: [Perk(index: 7, pool: "standard", name: "Orbs +1", maxLevel: 2),
                                                   Perk(index: 5, pool: "standard", name: "Interest x1.50", maxLevel: 5),
                                                   Perk(index: 48, pool: "trade_off", name: "Boss Health -70%, but Boss Speed +50%", maxLevel: 1)])
        func read(_ rows: [(String, Double)]) -> PerkListRead? {
            withScriptedGame([look([], panel: false), look(rows), look([], panel: false)], answering: true) {
                readPerkList(from: look([], panel: false), opener: CGPoint(x: 321, y: 60), where: "battle") { !$0.words.contains { $0.text == "Perks" } }
            }.result
        }
        let first = try #require(read([("Orbs +1", 0.30), ("Boss health -72.4%, but boss", 0.38), ("speed +50%", 0.405)]))
        #expect(first.listed.map { $0.match.perk?.index } == [7, 48])
        #expect(bossPerkKept.withLock { $0.figure }.map { abs($0 - 0.276) < 1e-9 } == true)
        // A perk gained, and the Boss's row not read: two rows seen, as before.
        let second = try #require(read([("Interest x1.69", 0.30), ("Orbs +1", 0.39)]))
        #expect(second.listed.map { $0.match.perk?.index } == [5, 7, 48])
        #expect(second.new.map { $0.perk.match.perk?.index } == [5])
        #expect(driver.perks.carried == ["Boss Health -70%, but Boss Speed +50%"])
        #expect(bossPerkKept.withLock { $0.figure }.map { abs($0 - 0.276) < 1e-9 } == true)
        // Seen again, it is no longer one kept from before.
        _ = read([("Interest x1.69", 0.30), ("Orbs +1", 0.39), ("Boss health -72.4%, but boss", 0.47), ("speed +50%", 0.495)])
        #expect(driver.perks.carried.isEmpty && driver.perks.listed.count == 3)
        // A new battle has no perk yet. The figure is the account's, and stands until a list says another.
        driver.perks.newBattle()
        #expect(driver.perks.listed.isEmpty)
        #expect(bossPerkKept.withLock { $0.own } == nil)
        #expect(bossPerkKept.withLock { $0.figure }.map { abs($0 - 0.276) < 1e-9 } == true)
        _ = read([("Boss health -73.0%, but boss", 0.30), ("speed +50%", 0.325)])
        #expect(bossPerkKept.withLock { $0.figure }.map { abs($0 - 0.27) < 1e-9 } == true)
    }

    /// Runs `body` with the perk list on, a small catalog, and a folder of its own for the pictures.
    private func withPerks(_ body: () throws -> Void) throws {
        let was = driver.perks, folder = outDir, perkList = options.perkList, kept = bossPerkKept.withLock { $0 }
        outDir = NSTemporaryDirectory() + "perk-list-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        defer {
            pictureWriter.drain()
            try? FileManager.default.removeItem(atPath: outDir)
            (outDir, driver.perks, options.perkList) = (folder, was, perkList)
            bossPerkKept.withLock { $0 = kept }
        }
        (driver.perks, options.perkList) = (PerkWatch(), true)
        bossPerkKept.withLock { $0 = BossPerk() }
        driver.perks.catalogAsked = true
        driver.perks.catalog = PerkCatalog(perks: [Perk(index: 7, pool: "standard", name: "Orbs +1", maxLevel: 2)])
        try body()
    }
    private func read(_ looks: [Look]) -> PerkListRead? {
        withScriptedGame(looks, answering: true) {
            readPerkList(from: look([], panel: false), opener: CGPoint(x: 321, y: 60), where: "battle") { !$0.words.contains { $0.text == "Perks" } }
        }.result
    }

    /// 2027-01-01 01:45, wave 2112 of the run of 2026-12-31 11:50: one tap on the bar opened nothing,
    /// and the list was not opened again for the rest of that battle nor in the next. The Boss health
    /// perk of each was never listed, and 2,985 waves were written incomplete for it.
    @Test func aTapThatOpensNothingIsMadeAgainAndNotAtOnce() throws {
        try withPerks {
            let bare = look([], panel: false)
            driver.perks.listDue = true
            #expect(read([bare]) == nil)
            #expect(!driver.perks.listGivenUp)
            #expect(!perkListDue(now: Date()))
            #expect(perkListDue(now: Date().addingTimeInterval(11)))
            // The list opened: nothing is due, and the misses are forgotten.
            #expect(read([bare, look([("Orbs +1", 0.30)]), bare])?.listed.count == 1)
            #expect(!perkListDue(now: Date().addingTimeInterval(11)) && driver.perks.listMisses == 0)
        }
    }

    @Test func aBarThatOpensNothingThreeTimesIsLeftUntilTheNextPerk() throws {
        try withPerks {
            let bare = look([], panel: false), later = Date().addingTimeInterval(60)
            driver.perks.listDue = true
            for miss in 1...3 {
                #expect(perkListDue(now: later), "before miss \(miss)")
                #expect(read([bare]) == nil)
            }
            #expect(!perkListDue(now: later))
            // The next perk is given one try, not three.
            driver.perks.listDue = true
            #expect(perkListDue(now: Date()))
            _ = read([bare])
            #expect(!perkListDue(now: later) && !driver.perks.listGivenUp)
        }
    }

    /// A list that would not close is left alone for that battle, and not for the run.
    @Test func aNewBattleOpensTheListAgain() throws {
        try withPerks {
            driver.perks.listGivenUp = true
            _ = driver.perks.listMissed(at: .distantFuture)
            driver.perks.newBattle()
            driver.perks.listDue = true
            #expect(perkListDue() && driver.perks.listMisses == 0)
        }
    }

    /// Wave 4744 of 2026-12-31 11:50, the last of its battle: its row waited for a count until the
    /// next battle had begun, and was held then to a battle with no Boss health perk. Six battles of
    /// 2026-12-28 to 2026-12-31 lost their last row so.
    @Test func aBattlesLastReadingIsCompleteWhenItIsWrittenInTheNext() throws {
        try withPerks {
            let last = waveUnderTheBossPerk4744()
            #expect(!last.complete)
            bossPerkKept.withLock { $0.read(["Boss health - 73.5%, but boss speed +50%"]) }
            #expect(last.complete)
            driver.perks.newBattle()
            #expect(last.complete)
        }
    }

    /// With the perk's figure not known, the waves that misfit for it alone still say where Basic's
    /// health is. At wave 3955 of 2027-01-01 the last complete reading was 1,300 waves old, and the
    /// whole panel's "Q" was taken for a "q" to be near it.
    @Test func aReadingTheBossAloneMisfitsStillAnchorsTheSuffix() throws {
        try withPerks {
            defer { readerMemory.forget() }
            readerMemory.forget()
            var reading = waveUnderTheBossPerk4744()
            #expect(reading.bossAloneMisfits)
            rememberReading(reading)
            #expect(lastBasicHealth == panelAmount("11.99Q"))
            // The wave and the counters are still taken from a complete reading only.
            #expect(lastSeen == nil)
            // And one wrong somewhere else says nothing.
            readerMemory.forget()
            reading.enemies["Tank"]![1] = "51.96Q"
            rememberReading(reading)
            #expect(lastBasicHealth == nil)
        }
    }
}
}

/// Wave 4744 of the run of 2026-12-31 11:50 (Tier 7), as its row has it: the Boss under "Boss health
/// -73.5%" and "bosses have x8 health", 42.4 times Basic.
func waveUnderTheBossPerk4744() -> Reading {
    var reading = Reading()
    (reading.tier, reading.panelWave) = (7, 4744)
    (reading.activeEnemies, reading.spawnRate, reading.attackSkips, reading.healthSkips) = (43, 49, 1514, 1320)
    reading.enemies = [
        "Basic": ["36%", "11.99Q", "113.01B", "5.15", "1.83"], "Fast": ["21%", "11.99Q", "113.01B", "20.06", "1.83"],
        "Tank": ["20%", "59.96Q", "113.01B", "3.09", "8.89"], "Ranged": ["19%", "11.99Q", "339.05B", "6.17", "1.83"],
        "Boss": ["0%", "508.50Q", "113.01B", "3.09", "22.67"], "Protector": ["4%", "7.19Q", "113.01B", "2.06", "3.66"],
        "Vampire": ["33%", "23.98Q", "113.01B", "2.06", "348.80"], "Scatter": ["33%", "23.98Q", "56.50B", "3.09", "348.80"],
        "Ray": ["33%", "11.99Q", "226.03B", "2.06", "872.00"], "Saboteur": ["0%", "239.85Q", "0.00", "10.81", "1744.00"],
        "Commander": ["0%", "239.85Q", "0.00", "1.03", "1744.00"], "Overcharge": ["0%", "239.85Q", "464.77", "1.03", "1744.00"],
    ]
    return reading
}
