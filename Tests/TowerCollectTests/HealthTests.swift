// The tower's health bar: what its text is taken for, the checks a reading passes before it is
// believed, a wave's lowest, and what is written.
//
// The last suite reads real screenshots, and runs only when TOWER_FIXTURES_ROOT names the folder
// the runs' folders are in (their peek-*.png are the pictures of the battle screen):
//
//   TOWER_FIXTURES_ROOT=$PWD/out swift test --filter HealthFramesTests

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private func read(_ current: String, _ max: String, corroborated: Bool = true, reader: String = "glyph") -> HealthRead {
    HealthRead(current: current, max: max, reader: reader, corroborated: corroborated)
}

@Suite struct HealthTextTests {
    @Test func theBarsTextIsCurrentThenMax() throws {
        let parts = try #require(parseHealth("49.77B / 3.04B"))
        #expect(parts.current == "49.77B" && parts.max == "3.04B")
        #expect(parseHealth("1.34T/81.79B")?.max == "81.79B")
        #expect(parseHealth("850/900")?.current == "850")
    }

    @Test func otherTextIsNotAHealthReading() {
        #expect(parseHealth("x192.13") == nil)
        #expect(parseHealth("49.77B") == nil)
        #expect(parseHealth("49.77b/3.04B") == nil)
        #expect(parseHealth("1375/1403/2") == nil)
        #expect(parseHealth("") == nil)
    }

    @Test func theLooksWordsGiveTheBarOnlyFromItsOwnStrip() {
        // (A word's box measures up from the bottom: the bar is 0.58 down, so 0.42 up.)
        let bar = Word(text: "49.77B / 3.04B", box: CGRect(x: 0.2, y: 0.41, width: 0.2, height: 0.02))
        let progress = Word(text: "1375 / 1403", box: CGRect(x: 0.42, y: 0.925, width: 0.16, height: 0.02))
        #expect(healthWord(in: [progress, bar]) == "49.77B/3.04B")
        #expect(healthWord(in: [progress]) == nil)
    }
}

@Suite struct HealthCheckTests {
    @Test func overhealIsNotAMisread() {
        // Recovery Packages heal past max: "49.77B / 3.04B" is what the game writes.
        var track = HealthTrack()
        let taken = track.take(read("49.77B", "3.04B"), wave: 1375, at: "t1")
        #expect(taken.sample.suspect.isEmpty)
        #expect(taken.sample.currentValue == 49.77e9 && taken.sample.maxValue == 3.04e9)
        #expect(taken.change == nil)
    }

    @Test func currentAHundredTimesMaxIsSuspect() {
        // A suffix read one step too high.
        var track = HealthTrack()
        _ = track.take(read("49.77B", "3.04B"), wave: 10, at: "t1")
        let taken = track.take(read("49.77T", "3.04B"), wave: 11, at: "t2")
        #expect(taken.sample.suspect == ["current is over 100 times max"])
    }

    @Test func aChangeTwoReadersAgreeOnIsBelievedAtOnce() throws {
        var track = HealthTrack()
        _ = track.take(read("5.00B", "3.04B"), wave: 10, at: "t1")
        let taken = track.take(read("900.00M", "912.00M"), wave: 14, at: "t2")
        #expect(taken.sample.suspect.isEmpty)
        let change = try #require(taken.change)
        #expect(change == MaxHealthChange(wave: 14, from: "3.04B", to: "912.00M", ratio: 0.3, fromAt: "t1"))
    }

    @Test func aOneLookJumpThatRevertsIsAMisreadAndNoChange() {
        var track = HealthTrack()
        _ = track.take(read("5.00B", "3.04B"), wave: 10, at: "t1")
        let jump = track.take(read("5.00B", "8.04B", corroborated: false), wave: 10, at: "t2")
        #expect(jump.sample.suspect == ["max changed on one look, by one reader"])
        #expect(jump.change == nil)
        let back = track.take(read("5.01B", "3.04B", corroborated: false), wave: 10, at: "t3")
        #expect(back.sample.suspect.isEmpty && back.change == nil)
        #expect(track.accepted?.text == "3.04B")
    }

    @Test func aChangeOneReaderGivesIsBelievedWhenSeenAgain() throws {
        var track = HealthTrack()
        _ = track.take(read("5.00B", "3.04B"), wave: 10, at: "t1")
        #expect(track.take(read("5.00B", "3.10B", corroborated: false, reader: "vote"), wave: 11, at: "t2").change == nil)
        let again = track.take(read("5.02B", "3.10B", corroborated: false, reader: "vote"), wave: 11, at: "t3")
        let change = try #require(again.change)
        #expect(change.from == "3.04B" && change.to == "3.10B" && change.ratio == 1.02 && change.fromAt == "t1")
        #expect(again.sample.suspect.isEmpty)
    }

    @Test func aChangeTwoPicturesRunningShowIsBelievedThoughOnlyTheGlyphsReadIt() throws {
        var track = HealthTrack()
        var first = read("5.00B", "3.04B", corroborated: false)
        first.seenTwice = true
        #expect(track.take(first, wave: 10, at: "t1").sample.suspect.isEmpty)
        var next = read("5.10B", "3.10B", corroborated: false)
        next.seenTwice = true
        let taken = track.take(next, wave: 11, at: "t2")
        #expect(taken.sample.suspect.isEmpty)
        #expect(try #require(taken.change).ratio == 1.02)
    }

    @Test func aCreepOfAThousandthAWaveIsNoEventUntilItComesToAHundredth() throws {
        // As the live game showed it on 2026-12-03: 18.13B, 18.14B, 18.15B, ... a wave or two apart.
        var track = HealthTrack()
        var changes: [MaxHealthChange] = []
        for (index, max) in ["18.13B", "18.14B", "18.15B", "18.17B", "18.18B", "18.20B", "18.25B", "18.32B", "18.33B"].enumerated() {
            let taken = track.take(read("290.00B", max), wave: 2877 + index, at: "t\(index)")
            #expect(taken.sample.suspect.isEmpty)
            if let change = taken.change { changes.append(change) }
        }
        // 18.32B is the first a hundredth above 18.13B; the step before it was seen at t6.
        #expect(changes == [MaxHealthChange(wave: 2884, from: "18.13B", to: "18.32B", ratio: 1.01, fromAt: "t6")])
        // A trade-off perk after the creep is still its own ratio, to within the creep.
        let perk = try #require(track.take(read("5.00B", "5.50B"), wave: 2890, at: "t9").change)
        #expect(perk.from == "18.32B" && perk.ratio == 0.3)
    }

    @Test func aFigureIsAnExactNumber() {
        #expect(healthAmount("264.02B")?.stringValue == "264020000000")
        #expect(healthAmount("850")?.stringValue == "850" && healthAmount("1.34T")?.stringValue == "1340000000000")
        #expect(healthAmount("5.93q")?.stringValue == "5930000000000000")
        #expect(healthAmount("x1.5") == nil && healthAmount("6.04k") == nil)
    }

    @Test func theFirstMaxOfABattleIsNoChangeAndALowerWaveBeginsANewBattle() {
        var track = HealthTrack()
        #expect(track.take(read("5.00B", "3.04B"), wave: 900, at: "t1").change == nil)
        // The next battle starts from the workshop's health again.
        #expect(track.take(read("700.00M", "672.36M"), wave: 3, at: "t2").change == nil)
        #expect(track.accepted?.text == "672.36M")
    }
}

@Suite struct HealthLookTests {
    @Test func theXIsPlacedFromTheTitleAndTheTileIsOnlyTakenFromTheBareBattle() {
        var places = HealthPlaces()
        // The modal: its title 0.167 down. The tile's "Wave 1375" is not in sight behind it.
        places.take([Word(text: "Tier 7 - Wave 1375", box: CGRect(x: 0.3, y: 0.823, width: 0.4, height: 0.02))])
        #expect(places.close.map { abs($0.x - 0.835) < 1e-9 && abs($0.y - 0.155) < 1e-9 } == true)
        #expect(places.tile == nil)
        // The battle screen: the tile at 0.61 across, 0.567 down.
        places.take([Word(text: "Tier 7", box: CGRect(x: 0.52, y: 0.444, width: 0.06, height: 0.014)), Word(text: "Wave 1375", box: CGRect(x: 0.53, y: 0.423, width: 0.16, height: 0.02))])
        #expect(places.tile.map { abs($0.x - 0.61) < 1e-9 && abs($0.y - 0.567) < 1e-9 } == true)
        // The box a battle ends on says "Wave 80" too, where its buttons are: that is no tile.
        let before = places
        places.take([Word(text: "GAME STATS", box: CGRect(x: 0.3, y: 0.7, width: 0.4, height: 0.03)), Word(text: "Wave 80", box: CGRect(x: 0.4, y: 0.6, width: 0.2, height: 0.02)),
                     Word(text: "RETRY", box: CGRect(x: 0.2, y: 0.3, width: 0.2, height: 0.03)), Word(text: "HOME", box: CGRect(x: 0.6, y: 0.3, width: 0.2, height: 0.03))])
        #expect(places == before)
    }

    @Test func theTileIsNotClickedWithTheTowerDead() {
        // The last look of the tier 11 battle of 2026-12-03, at wave 858.
        #expect(!tileMayBeClicked(after: read("0", "3.01B")))
        #expect(tileMayBeClicked(after: read("8.46B", "3.01B")))
    }

    @Test func threeLooksRunningThatGoWrongEndThemAndAGoodOneStartsTheCountAgain() {
        var watch = HealthLookWatch()
        // (read, back) of each look, and whether it was the one that ended them.
        let looks: [(Bool, Bool)] = [(true, true), (false, false), (true, false), (true, true), (false, false), (false, false), (true, false)]
        var ended: [Bool] = []
        for (read, back) in looks.dropLast() { ended.append(watch.took(0.5, read: read, back: back)) }
        #expect(ended == [false, false, false, false, false, false])
        #expect(!watch.off)
        let last = watch.took(0.9, read: true, back: false)
        #expect(last)
        #expect(watch.off && watch.made == 7)
    }
}

@Suite struct WaveHealthTests {
    private func sample(_ current: String, _ max: String = "3.04B", at: String, suspect: [String] = []) -> HealthSample {
        HealthSample(current: current, max: max, currentValue: panelAmount(current)!, maxValue: panelAmount(max)!, at: at, reader: "glyph", suspect: suspect)
    }

    @Test func aWavesMinIsItsLowestCurrentAndItsFiguresAreTheLastRead() {
        var wave = WaveHealth()
        wave.take(sample("5.00B", at: "t1"))
        wave.take(sample("812.50M", at: "t2"))
        wave.take(sample("2.10B", "3.10B", at: "t3"))
        let fields = wave.fields
        #expect(fields["current"] as? String == "2.10B")
        #expect(fields["max"] as? String == "3.10B")
        #expect(fields["min"] as? String == "812.50M")
        #expect((fields["minValue"] as? NSNumber)?.stringValue == "812500000")
        #expect((fields["currentValue"] as? NSNumber)?.stringValue == "2100000000")
        #expect((fields["maxValue"] as? NSNumber)?.stringValue == "3100000000")
        #expect(fields["capturedAt"] as? String == "t3")
        #expect(fields["reader"] as? String == "glyph")
        #expect(fields["looks"] as? Int == 3)
        #expect(fields["suspect"] == nil)
    }

    @Test func aSuspectReadingGivesNoFigureAndIsListed() throws {
        var wave = WaveHealth()
        wave.take(sample("5.00B", at: "t1"))
        wave.take(sample("1.00K", "8.04B", at: "t2", suspect: ["max changed on one look, by one reader"]))
        let fields = wave.fields
        #expect(fields["min"] as? String == "5.00B")
        #expect(fields["max"] as? String == "3.04B")
        #expect(fields["looks"] as? Int == 2)
        let suspect = try #require(fields["suspect"] as? [[String: String]])
        #expect(suspect == [["current": "1.00K", "max": "8.04B", "capturedAt": "t2", "reader": "glyph", "why": "max changed on one look, by one reader"]])
    }

    @Test func aWaveWithOnlySuspectReadingsWritesNoFigures() {
        var wave = WaveHealth()
        wave.take(sample("5.00B", at: "t1", suspect: ["max read once, by one reader"]))
        #expect(wave.fields["current"] == nil && wave.fields["max"] == nil && wave.fields["min"] == nil)
        #expect(wave.fields["looks"] as? Int == 1)
    }

    @Test func theLogGivesATripItsReadingsOnceAndForgetsThoseBefore() {
        let log = HealthLog()
        log.note(sample("5.00B", at: "t1"), trip: 4)
        log.note(sample("4.00B", at: "t2"), trip: 6)
        log.note(sample("3.00B", at: "t3"), trip: 6)
        #expect(log.take(5) == nil)
        #expect(log.take(6)?.fields["min"] as? String == "3.00B")
        #expect(log.take(6) == nil)
        #expect(log.take(4) == nil)
    }
}

@Suite struct HealthWrittenTests {
    @Test func aMaxHealthChangeIsAnEventLikeTheOthers() throws {
        let change = MaxHealthChange(wave: 1375, from: "3.04B", to: "912.00M", ratio: 0.3, fromAt: "2026-12-02T20-22-41-120")
        let line = eventLine("maxHealthChanged", change.fields, at: "2026-12-02T20-32-45-906", title: "Tier7-Wave1375")
        let object = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["at", "kind", "title", "wave", "from", "to", "ratio", "fromAt"])
        #expect(object["at"] as? String == "2026-12-02T20-32-45-906" && object["kind"] as? String == "maxHealthChanged" && object["title"] as? String == "Tier7-Wave1375")
        #expect(object["wave"] as? Int == 1375 && object["from"] as? String == "3.04B" && object["to"] as? String == "912.00M")
        #expect(object["ratio"] as? Double == 0.3 && object["fromAt"] as? String == "2026-12-02T20-22-41-120")
        // The ratio is written as the short number it is.
        #expect(line.contains(#""ratio":0.3,"#), "\(line)")
    }

    @Test func aReadingIsALineOfHealthCsv() {
        #expect(healthCsvHeader == "capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect")
        let sample = HealthSample(current: "49.77B", max: "3.04B", currentValue: 49.77e9, maxValue: 3.04e9, at: "2026-12-02T20-32-45-906", reader: "glyph")
        #expect(healthCsvLine(sample, tier: 7, wave: 1375) == "2026-12-02T20-32-45-906,7,1375,49.77B,3.04B,49770000000,3040000000,glyph,")
        var poor = sample
        poor.suspect = ["max changed on one look, by one reader"]
        #expect(healthCsvLine(poor, tier: nil, wave: nil).hasSuffix(#"glyph,"max changed on one look, by one reader""#))
    }
}

extension SharedStateTests.WriterTests {
    @Test func aWavesRowCarriesItsHealthAndAWaveWithNoLookHasNone() throws {
        func sample(_ current: String, at: String) -> HealthSample {
            HealthSample(current: current, max: "3.04B", currentValue: panelAmount(current)!, maxValue: 3.04e9, at: at, reader: "glyph")
        }
        healthLog.note(sample("49.77B", at: "2026-12-02T20-32-45-906"), trip: 1)
        healthLog.note(sample("51.20B", at: "2026-12-02T20-32-46-410"), trip: 1)
        see(wave(3), trip: 1)
        see(wave(4), trip: 2)
        tripFinished(1)
        tripFinished(2)
        let text = try String(contentsOfFile: jsonPath, encoding: .utf8)
        let rows = try text.split(whereSeparator: \.isNewline).map { try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
        #expect(rows.count == 2)
        let health = try #require(rows[0]["health"] as? [String: Any])
        #expect(health["current"] as? String == "51.20B")
        #expect(health["max"] as? String == "3.04B")
        #expect(health["min"] as? String == "49.77B")
        #expect(health["capturedAt"] as? String == "2026-12-02T20-32-46-410")
        #expect(health["reader"] as? String == "glyph")
        #expect(health["looks"] as? Int == 2)
        #expect(rows[1]["health"] == nil)
    }
}

// MARK: - The readers, on a picture

/// A picture the size of the game's window, black, with the bar's text set in the stored
/// drawings where the game sets it.
private func picture(spelling text: String, with templates: [GlyphTemplate]) -> CGImage? {
    let width = 1284, height = 1902
    var data = [UInt8](repeating: 0, count: width * height * 4)
    for index in stride(from: 3, to: data.count, by: 4) { data[index] = 255 }
    // The drawings of the size the game uses most, the commonest of each character.
    let rows = Dictionary(grouping: templates, by: { $0.shape.rows }).max { $0.value.count < $1.value.count }?.key ?? 0
    var x = 260
    let top = Int(healthStripDown.lowerBound * Double(height)) + 4
    for character in text {
        if character == " " { x += 12; continue }
        guard let template = templates.filter({ $0.character == String(character) && $0.shape.rows == rows }).max(by: { $0.samples < $1.samples }) else { return nil }
        for row in 0..<template.shape.rows {
            for column in 0..<template.shape.width where template.shape.ink[row * template.shape.width + column] != 0 {
                let at = ((top + row) * width + x + column) * 4
                data[at] = 255; data[at + 1] = 255; data[at + 2] = 255
            }
        }
        x += template.shape.width + 3
    }
    guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

@Suite struct HealthGlyphTests {
    private let templates = loadHealthTemplates(healthTemplatesPath)

    @Test func theStoredDrawingsCoverTheDigitsThePointTheSlashAndTheSuffixesSeen() {
        let characters = Set(templates.map { $0.character })
        #expect(characters.isSuperset(of: Set("0123456789./BM".map { String($0) })), "health-glyphs.json is missing or thin: make it with --health-learn out")
    }

    @Test func aBarSetInTheStoredDrawingsIsReadBackByGlyph() throws {
        let index = indexed(templates)
        for text in ["49.77B / 3.04B", "2.25B / 672.36M", "108.95B / 6.10B"] {
            let image = try #require(picture(spelling: text, with: templates))
            let glyphs = try #require(healthGlyphs(image))
            let spelled = spellHealth(glyphs, with: index)
            #expect(spelled.text == text.replacingOccurrences(of: " ", with: "") && spelled.sure)
            // With no words from a look and no vote, the glyphs alone give it, uncorroborated.
            let read = try #require(readHealth(image, words: [], templates: index, mayVote: false))
            #expect(read.reader == "glyph" && !read.corroborated)
            let word = Word(text: text, box: CGRect(x: 0.2, y: 0.41, width: 0.2, height: 0.02))
            #expect(readHealth(image, words: [word], templates: index, mayVote: false)?.corroborated == true)
        }
    }

    @Test func aPictureWithNoBarGivesNoReading() throws {
        let image = try #require(picture(spelling: "", with: templates))
        #expect(healthGlyphs(image) == nil)
        #expect(readHealth(image, words: [], templates: indexed(templates), mayVote: false) == nil)
    }
}

private let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

@Suite struct HealthFramesTests {
    /// Every kept picture of the battle screen, read by glyph alone. The bar is on all of them.
    @Test(.enabled(if: root != nil, "set TOWER_FIXTURES_ROOT to the folder of run folders"))
    func theKeptPicturesOfTheBattleAreReadByGlyph() throws {
        let folder = try #require(root)
        var pictures: [String] = []
        if let walker = FileManager.default.enumerator(atPath: folder) {
            for case let name as String in walker where (name as NSString).lastPathComponent.hasPrefix("peek-") && name.hasSuffix(".png") { pictures.append("\(folder)/\(name)") }
        }
        try #require(!pictures.isEmpty, "no peek-*.png under \(folder)")
        let index = healthTemplates
        // TOWER_HEALTH_COMPARE names a second file of drawings (one made from other runs than
        // these pictures): what it reads must be what the first reads, where it is sure.
        let other = ProcessInfo.processInfo.environment["TOWER_HEALTH_COMPARE"].map { indexed(loadHealthTemplates($0)) }
        var sure = 0, seconds = 0.0, otherSure = 0
        var notSure: [String] = []
        for path in pictures.sorted() {
            // Decoded first, as a capture's screenshot is: the time is the reader's, not the PNG's.
            guard let file = loadImage(path), let context = CGContext(data: nil, width: file.width, height: file.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.draw(file, in: CGRect(x: 0, y: 0, width: file.width, height: file.height))
            guard let image = context.makeImage() else { continue }
            let began = Date()
            let read = readHealth(image, words: [], templates: index, mayVote: false)
            seconds += Date().timeIntervalSince(began)
            if let other = other, let second = readHealth(image, words: [], templates: other, mayVote: false) {
                otherSure += 1
                #expect(second == read, "\(path): \(second.current) / \(second.max) by the second file's drawings")
            }
            if let read = read {
                sure += 1
                // What every picture kept so far shows: both figures are numbers, and current is not below a tenth of max
                // nor over a hundred times it.
                let current = try #require(panelAmount(read.current)), max = try #require(panelAmount(read.max))
                #expect(max > 0 && current <= max * healthOverhealLimit, "\(path): \(read.current) / \(read.max)")
            } else {
                notSure.append((path as NSString).lastPathComponent)
            }
            // The picture this reader was first tried on: wave 1375 of tier 7, with Health at 3.04B on the upgrade panel under it.
            if path.hasSuffix("peek-2026-12-02T20-32-45-906.png") {
                #expect(read?.current == "49.77B" && read?.max == "3.04B")
            }
        }
        print("health by glyph: \(sure) of \(pictures.count) read, \(String(format: "%.2f", seconds / Double(pictures.count) * 1000)) ms a picture; not read: \(notSure.prefix(12))")
        if other != nil { print("health by the second file's drawings: \(otherSure) of \(pictures.count) read") }
        #expect(Double(sure) >= Double(pictures.count) * 0.95)
    }
}
