// The matcher's comparison of drawings, what it learns from the vote, and the learned file.
// Everything here is drawn by hand: no screenshot is needed.

import Foundation
import Testing
@testable import towercollect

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

private extension GlyphLearner {
    /// A lesson from the one cell these tests look at, in the one run.
    mutating func lesson(_ shape: GlyphShape, named character: String, wave: Int, match: GlyphMatch, templateIsLearned: Bool) -> Lesson {
        lesson(shape, named: character, at: Sighting(run: "a", wave: wave, cell: "Basic/health"), match: match, templateIsLearned: templateIsLearned)
    }
}

@Suite struct GlyphLearnerTests {
    private let unknown = GlyphMatch(character: "?", distance: .infinity, margin: 0)

    @Test func aDrawingIsLearnedAtItsSecondWave() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        #expect(learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
        // Another look at the same wave is the same sighting.
        #expect(learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(newSighting: false))
        #expect(learner.waiting == 1)
        #expect(learner.lesson(shape, named: "0", wave: 5, match: unknown, templateIsLearned: false) == .promoted(waves: [4, 5], sightings: 2, others: []))
        #expect(learner.waiting == 0)
    }

    @Test func theSameDrawingARowLowerAtAnotherWaveIsTheSecondSighting() {
        var learner = GlyphLearner()
        #expect(learner.lesson(drawing(ring), named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
        // In the same wave it is the same sighting, wherever it sits.
        #expect(learner.lesson(drawing(ring, top: 7), named: "0", wave: 4, match: unknown, templateIsLearned: false) == .waiting(newSighting: false))
        #expect(learner.waiting == 1)
        #expect(learner.lesson(drawing(ring, top: 5, left: 2), named: "0", wave: 5, match: unknown, templateIsLearned: false) == .promoted(waves: [4, 5], sightings: 2, others: [drawing(ring), drawing(ring, top: 7)]))
        // A different drawing is not.
        #expect(learner.lesson(drawing(bar), named: "0", wave: 6, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
    }

    @Test func aDrawingGivenTwoNamesIsNeverLearnedAndDoesNotWait() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        _ = learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false)
        _ = learner.lesson(shape, named: "8", wave: 5, match: unknown, templateIsLearned: false)
        #expect(learner.lesson(shape, named: "0", wave: 6, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
        #expect(learner.waiting == 0)
    }

    @Test func aDrawingGivenTwoNamesKeepsOnlyTheWaveItIsOn() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        _ = learner.lesson(shape, named: "0", wave: 4, match: unknown, templateIsLearned: false)
        _ = learner.lesson(shape, named: "8", wave: 5, match: unknown, templateIsLearned: false)
        // A run of any length: each wave is a new sighting, a second look at it is not, and what
        // is kept does not grow with the waves.
        for wave in 6..<400 {
            #expect(learner.lesson(shape, named: "0", wave: wave, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
            #expect(learner.lesson(shape, named: "0", wave: wave, match: unknown, templateIsLearned: false) == .waiting(newSighting: false))
        }
        #expect(learner.noted[shape]?.names["0"]?.count == 1)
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

    @Test func disagreementsOfWavesLongGoneAreLetGo() {
        var learner = GlyphLearner()
        let other = GlyphMatch(character: "8", distance: 0.03, margin: 0.2, template: drawing(squared))
        _ = learner.lesson(drawing(ring), named: "6", wave: 4, match: other, templateIsLearned: false)
        _ = learner.lesson(drawing(bar), named: "6", wave: 5, match: other, templateIsLearned: false)
        #expect(learner.disputed.count == 2)
        _ = learner.lesson(drawing(bar), named: "6", wave: 9, match: other, templateIsLearned: false)
        #expect(learner.disputed.count == 1 && learner.disputed[drawing(bar)] == [9])
        // The wave before is still asked of.
        #expect(learner.lesson(drawing(bar), named: "6", wave: 9, match: other, templateIsLearned: false) == .disagreement(read: "8", firstThisWave: false, retire: false))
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
        #expect(learner.lesson(drawing(ring), named: "6", wave: 4, match: far, templateIsLearned: false) == .waiting(newSighting: true))
    }
}

@Suite struct RetiringTests {
    /// A drawing learned and since shipped is in the templates twice. Retiring the learned one
    /// once took the shipped one out of use too, until the program was next started.
    @Test func retiringALearnedDrawingLeavesAShippedCopyInUse() {
        let shape = drawing(squared)
        var index = templates([("8", shape), ("8", shape), ("0", drawing(ring))])
        takeOutOfUse(shape, read: "8", copies: 1, from: &index)
        #expect(index.values.flatMap { $0 }.filter { $0.shape == shape && $0.character == "8" }.count == 1)
        #expect(index.values.flatMap { $0 }.contains { $0.character == "0" })
        // No more copies are taken than were learned, and none of another character.
        takeOutOfUse(shape, read: "8", copies: 3, from: &index)
        #expect(!index.values.flatMap { $0 }.contains { $0.character == "8" })
        #expect(index.values.flatMap { $0 }.contains { $0.character == "0" })
    }

    /// A drawing given two characters can never be learned, so its sightings are not said as
    /// "noted for training".
    @Test func aDrawingWithTwoNamesCannotBeLearned() {
        var learner = GlyphLearner()
        let unknown = GlyphMatch(character: "?", distance: .infinity, margin: 0)
        _ = learner.lesson(drawing(ring), named: "0", wave: 4, match: unknown, templateIsLearned: false)
        #expect(learner.canBeLearned(drawing(ring)))
        _ = learner.lesson(drawing(ring), named: "8", wave: 5, match: unknown, templateIsLearned: false)
        #expect(!learner.canBeLearned(drawing(ring)))
        // One never seen is not waiting at all.
        #expect(!learner.canBeLearned(drawing(bar)))
    }
}

@Suite struct SightingTests {
    private let unknown = GlyphMatch(character: "?", distance: .infinity, margin: 0)
    private func at(_ wave: Int, _ cell: String, run: String = "a") -> Sighting { Sighting(run: run, wave: wave, cell: cell) }

    @Test func anotherCellOfTheSameReadingIsASecondSightingAndTheSameCellIsNot() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        #expect(learner.lesson(shape, named: "0", at: at(4, "Basic/health"), match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
        #expect(learner.lesson(shape, named: "0", at: at(4, "Basic/health"), match: unknown, templateIsLearned: false) == .waiting(newSighting: false))
        #expect(learner.lesson(shape, named: "0", at: at(4, "Fast/attack"), match: unknown, templateIsLearned: false) == .promoted(waves: [4], sightings: 2, others: []))
    }

    @Test func aLaterRunIsTheSecondSightingOfWhatAnEarlierOneLeftWaiting() {
        var earlier = GlyphLearner()
        _ = earlier.lesson(drawing(ring), named: "0", at: at(4, "Basic/health"), place: .figure, tier: 1, seenAt: "2026-11-30T08:00:00Z", match: unknown, templateIsLearned: false)
        let kept = earlier.pending(.values)
        #expect(kept.count == 1 && kept[0].character == "0" && kept[0].tier == 1)
        var later = GlyphLearner()
        later.load(kept)
        #expect(later.waiting == 1)
        // The same wave and cell, a pixel across, in another run.
        #expect(later.lesson(drawing(ring, left: 2), named: "0", at: at(4, "Basic/health", run: "b"), match: unknown, templateIsLearned: false)
            == .promoted(waves: [4], sightings: 2, others: [drawing(ring)]))
        #expect(later.waiting == 0)
    }

    @Test func aFigureATenthOffIsTheSameDrawingAndASuffixLetterIsNot() {
        // `worn` is further from `ring` than the strict limit and within the loose one.
        var figures = GlyphLearner()
        _ = figures.lesson(drawing(ring), named: "0", at: at(4, "Basic/health"), place: .figure, match: unknown, templateIsLearned: false)
        #expect(figures.lesson(drawing(worn), named: "0", at: at(5, "Basic/health"), place: .figure, match: unknown, templateIsLearned: false)
            == .promoted(waves: [4, 5], sightings: 2, others: [drawing(ring)]))
        var letters = GlyphLearner()
        _ = letters.lesson(drawing(ring), named: "Q", at: at(4, "Basic/health"), place: .ending, match: unknown, templateIsLearned: false)
        #expect(letters.lesson(drawing(worn), named: "Q", at: at(5, "Basic/health"), place: .ending, match: unknown, templateIsLearned: false) == .waiting(newSighting: true))
        #expect(letters.waiting == 2)
    }

    @Test func aDrawingStopsWaitingOnceTheTemplatesReadIt() {
        var learner = GlyphLearner()
        _ = learner.lesson(drawing(worn), named: "0", at: at(4, "Basic/health"), place: .figure, match: unknown, templateIsLearned: false)
        _ = learner.lesson(drawing(bar), named: "1", at: at(4, "Basic/health"), place: .figure, match: unknown, templateIsLearned: false)
        #expect(learner.waiting == 2)
        // A ring is learned from elsewhere: the worn one is now read from it. The bar is not read
        // from anything: every other digit's drawing sits too low in its window to be it.
        let known = templates([("0", drawing(ring))] + (1...9).map { (String($0), drawing(squared, top: 12)) })
        learner.settle { shape, character, place in
            let match = nearest(shape, in: known, at: place)
            return match.character == character && match.sure
        }
        #expect(learner.waitingCharacters == ["1": 1])
    }

    @Test func whatTheMatcherNowReadsIsNoLongerWaiting() {
        var learner = GlyphLearner()
        let shape = drawing(ring)
        _ = learner.lesson(shape, named: "0", at: at(4, "Basic/health"), match: unknown, templateIsLearned: false)
        #expect(learner.waiting == 1)
        let sure = GlyphMatch(character: "0", distance: 0.02, margin: 0.4)
        #expect(learner.lesson(shape, named: "0", at: at(5, "Basic/health"), match: sure, templateIsLearned: false) == .known)
        #expect(learner.waiting == 0)
    }

    @Test func aDrawingGivenTwoNamesIsNotKeptForTheNextRun() {
        var learner = GlyphLearner()
        _ = learner.lesson(drawing(ring), named: "0", at: at(4, "Basic/health"), match: unknown, templateIsLearned: false)
        _ = learner.lesson(drawing(ring), named: "8", at: at(5, "Basic/health"), match: unknown, templateIsLearned: false)
        #expect(learner.pending(.values).isEmpty)
    }

    @Test func aDrawingNotSeenForTwoDaysIsForgotten() {
        let now = ISO8601DateFormatter().date(from: "2026-11-30T08:00:00Z")!
        func entry(_ seenAt: String) -> PendingGlyph {
            PendingGlyph(set: .values, character: "0", shapes: [drawing(ring)], place: .figure, sightings: [at(4, "Basic/health")], seenAt: seenAt)
        }
        let kept = recentPending([entry("2026-11-29T08:00:00Z"), entry("2026-11-28T08:00:00Z"), entry("2026-11-27T08:00:00Z"),
                                  entry("2026-10-01T08:00:00Z"), entry("no date")], now: now)
        #expect(kept.map { $0.seenAt } == ["2026-11-29T08:00:00Z", "2026-11-28T08:00:00Z"])
    }

    @Test func aWaitingDrawingDecaysAsARunGoesOn() {
        let now = ISO8601DateFormatter().date(from: "2026-11-30T08:00:00Z")!
        var learner = GlyphLearner()
        _ = learner.lesson(drawing(ring), named: "0", at: at(4, "Basic/health"), place: .figure, seenAt: "2026-11-22T08:00:00Z", match: unknown, templateIsLearned: false)
        _ = learner.lesson(drawing(bar), named: "1", at: at(9, "Basic/health"), place: .figure, seenAt: "2026-11-29T08:00:00Z", match: unknown, templateIsLearned: false)
        // Given two names, long ago: not waiting, so not counted as decayed.
        _ = learner.lesson(drawing(squared), named: "8", at: at(4, "Fast/attack"), place: .figure, seenAt: "2026-11-01T08:00:00Z", match: unknown, templateIsLearned: false)
        _ = learner.lesson(drawing(squared), named: "B", at: at(5, "Fast/attack"), place: .figure, seenAt: "2026-11-01T08:00:00Z", match: unknown, templateIsLearned: false)
        #expect(learner.waiting == 2)
        #expect(learner.decay(now: now) == 1)
        #expect(learner.waiting == 1)
        #expect(learner.pending(.values).map { $0.character } == ["1"])
        // What decayed starts afresh: seen again, it waits for a second sighting once more.
        #expect(learner.lesson(drawing(ring), named: "0", at: at(20, "Basic/health"), place: .figure, seenAt: "2026-11-30T08:00:00Z", match: unknown, templateIsLearned: false)
            == .waiting(newSighting: true))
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
        #expect(found.values.count == 1 && found.rejected == 0 && found.retired == nil && found.pending == nil)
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

    @Test func whatIsWaitingSurvivesTheFile() throws {
        let path = try scratch()
        var learned = GlyphTemplates()
        learned.pending = [PendingGlyph(set: .stats, character: "K", shapes: [drawing(ring), drawing(ring, top: 7)], place: .ending,
                                        sightings: [Sighting(run: "2026-11-30T08:00:00Z", wave: 40, cell: "Summoned Enemies")], tier: 1, seenAt: "2026-11-30T08:00:05Z")]
        try writeLearned(learned, to: path, keepingOld: false)
        let back = try #require(readLearned(from: path).templates.pending?.first)
        #expect(back.set == .stats && back.character == "K" && back.place == .ending && back.tier == 1)
        #expect(back.shapes == [drawing(ring), drawing(ring, top: 7)])
        #expect(back.sightings == [Sighting(run: "2026-11-30T08:00:00Z", wave: 40, cell: "Summoned Enemies")])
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

    /// The file with one of its entries under `key` spoiled: `field` given a value it cannot have.
    private func spoiled(_ learned: GlyphTemplates, _ key: String, _ field: String) throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(learned)) as? [String: Any])
        var list = try #require(object[key] as? [[String: Any]])
        list[0][field] = "nowhere"
        object[key] = list
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func oneWaitingEntryThatCannotBeReadDoesNotCostTheRest() throws {
        var learned = GlyphTemplates()
        func waiting(_ character: String) -> PendingGlyph {
            PendingGlyph(set: .values, character: character, shapes: [drawing(ring)], place: .figure,
                         sightings: [Sighting(run: "2026-11-30T08:00:00Z", wave: 40, cell: "Basic/health")], tier: 1, seenAt: "2026-11-30T08:00:05Z")
        }
        learned.pending = [waiting("0"), waiting("8")]
        let found = try JSONDecoder().decode(GlyphTemplates.self, from: try spoiled(learned, "pending", "place"))
        #expect(found.pending?.map { $0.character } == ["8"])
        #expect(found.rejected == 1)
    }

    @Test func oneRetiredEntryThatCannotBeReadDoesNotCostTheRest() throws {
        var learned = GlyphTemplates()
        func retired(_ character: String) -> RetiredGlyph {
            RetiredGlyph(set: .values, template: GlyphTemplate(character: character, shape: drawing(squared), samples: 2), retiredAt: "2026-11-30T09:00:00Z", votedAs: "6", wave: 77)
        }
        learned.retired = [retired("8"), retired("B")]
        let path = try scratch()
        try spoiled(learned, "retired", "set").write(to: URL(fileURLWithPath: path))
        let found = readLearned(from: path)
        #expect(found.templates.retired?.map { $0.template.character } == ["B"])
        // Entries were left out, so the file is not one to write over.
        #expect(found.suspect != nil)
    }

    @Test func aDrawingOfAnImpossibleSizeIsLeftOutNotACrash() throws {
        let json = #"{"values":[{"character":"1","samples":2,"shape":{"ink":"f00f","rows":4,"width":4}},{"character":"2","samples":2,"shape":{"ink":"","rows":4,"width":4611686018427387904}}]}"#
        let found = try JSONDecoder().decode(GlyphTemplates.self, from: Data(json.utf8))
        #expect(found.values.map { $0.character } == ["1"])
        #expect(found.rejected == 1)
    }

    @Test func noLearnedFileIsNothingLearned() throws {
        let found = readLearned(from: try scratch())
        #expect(found.suspect == nil)
        #expect(found.templates.values.isEmpty && found.templates.stats.isEmpty)
    }
}

@Suite struct GatherTests {
    private func seen(_ names: [String: Int], place: GlyphPlace = .figure, runs: Set<String> = ["a"]) -> GatheredDrawing {
        GatheredDrawing(names: names, place: place, runs: runs)
    }
    private let has = [GlyphTemplate(character: "0", shape: drawing(ring), samples: 2)]

    @Test func aDrawingTheTemplatesReadIsNotAddedAgain() {
        let result = gathered([drawing(ring): seen(["0": 5]), drawing(ring, top: 7): seen(["0": 3])], existing: has, minimum: 2)
        #expect(result.added.isEmpty)
        #expect(result.report.known == 2)
    }

    @Test func aValueSeenOnceIsLeftOutAndSeenTwiceIsAdded() {
        let once = gathered([drawing(bar): seen(["1": 1])], existing: has, minimum: 2)
        #expect(once.added.isEmpty)
        #expect(once.report.tooFew == ["1": 1])
        let twice = gathered([drawing(bar): seen(["1": 2], runs: ["a", "b"])], existing: has, minimum: 2)
        #expect(twice.added.map { $0.character } == ["1"])
        #expect(twice.added.first?.shape == drawing(bar))
        #expect(twice.added.first?.samples == 2)
    }

    @Test func aTitleOrStatsDrawingSeenOnceIsAdded() {
        let result = gathered([drawing(bar): seen(["1": 1], place: .title)], existing: [], minimum: gatherMinimum(.title))
        #expect(result.report.added == ["1": 1])
        #expect(gatherMinimum(.stats) == 1)
        #expect(gatherMinimum(.values) == 2)
    }

    @Test func aDrawingGivenTwoCharactersIsNeverAdded() {
        let result = gathered([drawing(bar): seen(["1": 30, "7": 1])], existing: has, minimum: 2)
        #expect(result.added.isEmpty)
        #expect(result.report.twoNames.count == 1)
    }

    @Test func aDrawingTheTemplatesReadAsAnotherCharacterIsNotAdded() {
        let result = gathered([drawing(ring): seen(["8": 9])], existing: has, minimum: 2)
        #expect(result.added.isEmpty)
        #expect(result.report.disagreements.count == 1)
    }

    @Test func aDrawingAPixelFromOneJustAddedIsReadFromIt() {
        // The same bar a row lower: the more seen of the two is added, and reads the other.
        let result = gathered([drawing(bar): seen(["1": 4]), drawing(bar, top: 7): seen(["1": 2])], existing: [], minimum: 2)
        #expect(result.added.count == 1)
        #expect(result.added.first?.samples == 4)
        #expect(result.report.known == 1)
    }

    @Test func aDrawingNearItsOwnCharacterAndAnotherIsAdded() {
        // The worn ring is close to the ring ("0") and to the squared ring ("8"): read as neither
        // surely, so the drawing itself is what the templates need.
        let both = has + [GlyphTemplate(character: "8", shape: drawing(squared), samples: 2)]
        let shape = drawing(worn)
        let match = nearest(shape, in: indexed(both), at: .figure)
        #expect(!match.sure)
        let result = gathered([shape: seen([match.character: 4])], existing: both, minimum: 2)
        #expect(result.added.count == 1)
        #expect(result.report.disagreements.isEmpty)
    }
}
