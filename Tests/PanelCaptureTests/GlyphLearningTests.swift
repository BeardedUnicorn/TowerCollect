// The matcher's comparison of drawings, what it learns from the vote, and the learned file.
// Everything here is drawn by hand: no screenshot is needed.

import Foundation
import Testing
@testable import tower_panel_capture

/// A glyph in a window twelve pixels wide and twenty-four rows tall: `art` (# for ink) set down
/// with its first row `top` rows below the window's top and its first column `left` pixels in.
private func drawing(_ art: [String], top: Int = 6, left: Int = 1) -> GlyphShape {
    let width = 12, rows = 24
    var ink = [UInt8](repeating: 0, count: width * rows)
    for (y, line) in art.enumerated() {
        for (x, mark) in line.enumerated() where mark == "#" { ink[(top + y) * width + left + x] = 1 }
    }
    return GlyphShape(width: width, rows: rows, ink: ink)
}

private let ring = [
    ".########.",
    "##########",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "##########",
    ".########.",
]
private let bar = [
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
    "....##....",
]
/// The ring with its left side squared off: a few pixels from the ring, as B is from 8.
private let squared = [
    "#########.",
    "##########",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "###....###",
    "##########",
    "#########.",
]
/// The ring with a tenth of its ink gone, in places a slide cannot make up.
private let worn = [
    ".########.",
    "####.#####",
    "###....###",
    "#.#....###",
    "###....#.#",
    "###....###",
    "#.#....###",
    "###....#.#",
    "#####.####",
    ".###.####.",
]

private func templates(_ list: [(String, GlyphShape)]) -> TemplateIndex {
    indexed(list.map { GlyphTemplate(character: $0.0, shape: $0.1, samples: 2) })
}

@Suite struct SharedDrawingTests {
    @Test func aDrawingReadsARowHigherOrLowerAndAPixelAcross() {
        let known = templates([("0", drawing(ring)), ("1", drawing(bar))])
        for (top, left) in [(5, 1), (7, 1), (6, 0), (6, 2), (7, 2)] {
            let match = nearest(drawing(ring, top: top, left: left), in: known, at: .figure)
            #expect(match.character == "0", "top \(top) left \(left)")
            #expect(match.distance == 0, "top \(top) left \(left)")
            #expect(match.sure, "top \(top) left \(left)")
        }
    }

    @Test func whereTheInkSitsInItsWindowStillCounts() {
        // A point and a ring of the same pixels would differ only in height above the line.
        let known = templates([("0", drawing(ring)), ("1", drawing(bar))])
        let match = nearest(drawing(ring, top: 12), in: known, at: .figure)
        #expect(!match.sure)
    }

    @Test func aPlaceWeighsOnlyWhatItCanHold() {
        let known = templates([("8", drawing(ring)), ("B", drawing(squared)), ("1", drawing(bar))])
        // With no place given the two are too alike to choose between.
        #expect(!nearest(drawing(squared), in: known).sure)
        // Among the figures it can only be the 8; ending a value, only the B.
        let figure = nearest(drawing(squared), in: known, at: .figure)
        #expect(figure.character == "8")
        #expect(figure.sure)
        let ending = nearest(drawing(squared), in: known, at: .ending)
        #expect(ending.character == "B")
        #expect(ending.distance == 0)
        #expect(ending.sure)
    }

    @Test func aSuffixOnlyEndsAValueAfterItsTwoDecimals() {
        #expect(glyphPlace(after: "28.39", last: true) == .ending)
        #expect(glyphPlace(after: "1.33", last: true) == .ending)
        #expect(glyphPlace(after: "28.39", last: false) == .figure)
        #expect(glyphPlace(after: "1000.0", last: true) == .figure)
        #expect(glyphPlace(after: "8", last: true) == .figure)
        #expect(glyphPlace(after: "12(34", last: true) == .figure)
        #expect(glyphPlace(after: ".39", last: true) == .figure)
        #expect(glyphPlace(after: "", last: true) == .figure)
    }

    @Test func aLetterIsHeldToTheStrictLimitAndAFigureIsNot() {
        // The same worn drawing, a tenth off its template: read as a digit, not as a suffix.
        let digits = templates([("0", drawing(ring))] + (1...9).map { (String($0), drawing(bar)) })
        let asDigit = nearest(drawing(worn), in: digits, at: .figure)
        #expect(asDigit.character == "0")
        #expect(asDigit.distance > glyphMaxDistance && asDigit.distance <= glyphLooseDistance)
        #expect(asDigit.sure)
        let asSuffix = nearest(drawing(worn), in: templates([("Q", drawing(ring)), ("K", drawing(bar))]), at: .ending)
        #expect(asSuffix.character == "Q")
        #expect(!asSuffix.sure)
    }

    @Test func theLooseLimitWaitsUntilEveryDigitHasADrawing() {
        // A matcher that has only met a 0 and a 1 would take a worn 6 for whichever is nearer.
        let few = templates([("0", drawing(ring)), ("1", drawing(bar))])
        let match = nearest(drawing(worn), in: few, at: .figure)
        #expect(match.character == "0")
        #expect(!match.sure)
        #expect(!hasEveryDigit(few, rows: 24))
        let all = templates([("0", drawing(ring))] + (1...9).map { (String($0), drawing(bar)) })
        #expect(hasEveryDigit(all, rows: 24))
        // Drawings cut at another window size do not count for this one.
        #expect(!hasEveryDigit(all, rows: 40))
    }

    @Test func aPieceCutInTwoIsHeldToTheStrictLimit() {
        let known = templates([("0", drawing(ring)), ("1", drawing(bar))])
        #expect(!nearest(drawing(worn), in: known, at: .figure, exactSizeOnly: true).sure)
        #expect(!nearest(drawing(ring, top: 7), in: known, at: .figure, exactSizeOnly: true).sure)
    }
}

@Suite struct GlyphLearnerTests {
    private let unknown = GlyphMatch(character: "?", distance: .infinity, margin: 0)

    @Test func aDrawingIsLearnedAtItsSecondWave() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        #expect(learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: true))
        // Another look at the same wave is the same sighting.
        #expect(learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: false))
        #expect(learner.waiting == 1)
        #expect(learner.lesson(shape, named: "0", wave: 5, match: unknown, templateIsLearned: false) == .promoted(waves: [4, 5]))
        #expect(learner.waiting == 0)
    }

    @Test func theSameDrawingARowLowerAtAnotherWaveIsTheSecondSighting() {
        var learner = GlyphLearner()
        #expect(learner.lesson(drawing(ring), named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: true))
        // In the same wave it is the same sighting, wherever it sits.
        #expect(learner.lesson(drawing(ring, top: 7), named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: false))
        #expect(learner.waiting == 1)
        #expect(learner.lesson(drawing(ring, top: 5, left: 2), named: "0", wave: 5, match: unknown, templateIsLearned: false) == .promoted(waves: [4, 5]))
        // A different drawing is not.
        #expect(learner.lesson(drawing(bar), named: "0", wave: 6, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: true))
    }

    @Test func aDrawingGivenTwoNamesIsNeverLearnedAndDoesNotWait() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        _ = learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false)
        _ = learner.lesson(shape, named: "8", wave: 5, match: unknown, templateIsLearned: false)
        #expect(learner.lesson(shape, named: "0", wave: 6, match: unknown, templateIsLearned: false) == .waiting(firstThisWave: true))
        #expect(learner.waiting == 0)
    }

    @Test func whatTheMatcherReadsSurelyIsNotLearned() {
        var learner = GlyphLearner()
        let sure = GlyphMatch(character: "0", distance: 0.02, margin: 0.4)
        #expect(learner.lesson(drawing(ring), named: "0", wave: 4, match: sure, templateIsLearned: false) == .known)
        #expect(learner.waiting == 0)
    }

    @Test func aDrawingThatIsAlreadyATemplateIsNotLearnedAgain() {
        // Its own template matches it exactly, but another character's is too near for it to be
        // sure. Learning it again would add the same template at every second wave.
        var learner = GlyphLearner()
        let shape = drawing(ring)
        let crowded = GlyphMatch(character: "8", distance: 0, margin: 0.03, template: shape)
        for wave in 4...9 {
            #expect(learner.lesson(shape, named: "8", wave: wave, match: crowded, templateIsLearned: true) == .alreadyTemplate)
        }
        #expect(learner.waiting == 0)
    }

    @Test func aDisagreementIsSaidOnceAWaveAndTeachesNothing() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        let other = GlyphMatch(character: "8", distance: 0.03, margin: 0.2, template: drawing(squared))
        #expect(learner.lesson(shape, named: "6", wave: 4, match: other, templateIsLearned: false) == .disagreement(read: "8", firstThisWave: true, retire: false))
        #expect(learner.lesson(shape, named: "6", wave: 4, match: other, templateIsLearned: false) == .disagreement(read: "8", firstThisWave: false, retire: false))
        // A shipped template is never retired, however often it is contradicted.
        #expect(learner.lesson(shape, named: "6", wave: 5, match: other, templateIsLearned: false) == .disagreement(read: "8", firstThisWave: true, retire: false))
        #expect(learner.waiting == 0)
    }

    @Test func aLearnedTemplateIsRetiredWhenTwoWavesContradictIt() {
        var learner = GlyphLearner()
        let template = drawing(squared)
        let other = GlyphMatch(character: "8", distance: 0.03, margin: 0.2, template: template)
        #expect(learner.lesson(drawing(ring), named: "6", wave: 4, match: other, templateIsLearned: true) == .disagreement(read: "8", firstThisWave: true, retire: false))
        #expect(learner.lesson(drawing(ring), named: "6", wave: 4, match: other, templateIsLearned: true) == .disagreement(read: "8", firstThisWave: false, retire: false))
        // Another drawing, another wave, the same template.
        #expect(learner.lesson(drawing(ring, top: 7), named: "6", wave: 5, match: other, templateIsLearned: true) == .disagreement(read: "8", firstThisWave: true, retire: true))
    }

    @Test func aFarMatchToAnotherCharacterIsAnUnknownDrawingNotADisagreement() {
        var learner = GlyphLearner()
        let far = GlyphMatch(character: "8", distance: 0.3, margin: 0.01, template: drawing(squared))
        #expect(learner.lesson(drawing(ring), named: "6", wave: 4, match: far, templateIsLearned: false) == .waiting(firstThisWave: true))
    }
}

@Suite struct LearnedFileTests {
    private func scratch() throws -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("glyph-learning-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("glyph-templates.learned.json").path
    }

    @Test func anEntryThatIsNotADrawingIsLeftOutAndCounted() throws {
        // The second has a digit that is not hexadecimal; the third is a digit short.
        let json = #"{"values":[{"character":"1","samples":2,"shape":{"ink":"f00f","rows":4,"width":4}},{"character":"2","samples":2,"shape":{"ink":"f0zf","rows":4,"width":4}},{"character":"3","samples":2,"shape":{"ink":"f00","rows":4,"width":4}}]}"#
        let found = try JSONDecoder().decode(GlyphTemplates.self, from: Data(json.utf8))
        #expect(found.values.map { $0.character } == ["1"])
        #expect(found.rejected == 2)
    }

    @Test func aLearnedFileFromBeforeStillLoadsAndAShippedTemplateIsWrittenAsBefore() throws {
        let json = #"{"stats":[],"title":[],"values":[{"character":"1","samples":2,"shape":{"ink":"f00f","rows":4,"width":4}}]}"#
        let found = try JSONDecoder().decode(GlyphTemplates.self, from: Data(json.utf8))
        #expect(found.values.count == 1 && found.rejected == 0 && found.retired == nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(data: try encoder.encode(found), encoding: .utf8) == json)
    }

    @Test func whereADrawingWasLearnedAndWhatWasRetiredSurviveTheFile() throws {
        let path = try scratch()
        var learned = GlyphTemplates()
        learned.stats = [GlyphTemplate(character: "5", shape: drawing(ring), samples: 2, learnedAt: "2026-11-30T08:00:00Z", tier: 1, waves: [40, 41])]
        learned.retired = [RetiredGlyph(set: .values, template: GlyphTemplate(character: "8", shape: drawing(squared), samples: 2), retiredAt: "2026-11-30T09:00:00Z", votedAs: "6", wave: 77)]
        try writeLearned(learned, to: path, keepingOld: false)
        let back = readLearned(from: path)
        #expect(back.suspect == nil)
        #expect(back.templates.stats.first?.waves == [40, 41])
        #expect(back.templates.stats.first?.tier == 1)
        #expect(back.templates.retired?.first?.votedAs == "6")
        #expect(back.templates.retired?.first?.set == .values)
    }

    @Test func aLearnedFileThatCannotBeReadIsKeptNotWrittenOver() throws {
        let path = try scratch()
        let broken = Data(#"{"values":[{"character":"1","sam"#.utf8)
        try broken.write(to: URL(fileURLWithPath: path))
        let found = readLearned(from: path)
        #expect(found.suspect != nil)
        #expect(found.templates.values.isEmpty)
        // Reading it changed nothing on disk.
        #expect(FileManager.default.contents(atPath: path) == broken)
        let aside = try #require(try writeLearned(GlyphTemplates(values: [GlyphTemplate(character: "1", shape: drawing(bar), samples: 2)]), to: path, keepingOld: true))
        #expect(FileManager.default.contents(atPath: aside) == broken)
        #expect(readLearned(from: path).templates.values.count == 1)
    }

    @Test func aLearnedFileWithEntriesLeftOutIsKeptToo() throws {
        let path = try scratch()
        try Data(#"{"values":[{"character":"2","samples":2,"shape":{"ink":"f0zf","rows":4,"width":4}}]}"#.utf8).write(to: URL(fileURLWithPath: path))
        #expect(readLearned(from: path).suspect != nil)
    }

    @Test func noLearnedFileIsNothingLearned() throws {
        let found = readLearned(from: try scratch())
        #expect(found.suspect == nil)
        #expect(found.templates.values.isEmpty && found.templates.stats.isEmpty)
    }
}
