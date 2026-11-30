// Learning from the vote. A character's drawing depends on where it lands on the pixel grid, so
// new drawings keep turning up, and a new character can (the O suffix was one). Under --reader auto
// each costs a slow vote for as long as it stays on the panel. So when the vote has read a
// screenshot completely, any drawing the matcher was unsure of is noted with the character the
// vote gave it, and once the same drawing has been given the same character at two different waves
// it becomes a template.
//
// Each tab has its own set of drawings (the Wave Info values, the title, the STATS counts), and
// within a set every row reads from the same drawings: nothing here is kept by row.
//
// The vote can also contradict a drawing the matcher already has. That is said, and counted. If
// the drawing is one that was learned (not one shipped in the templates file) and the vote
// contradicts it at two different waves, it is retired: taken out of use and kept in the learned
// file's "retired" list, with what it was and what the votes said.

import CoreGraphics
import Foundation

/// The three sets of drawings.
enum GlyphSet: String, Codable, Sendable, CaseIterable {
    case values // the cyan of the Wave Info table and footer
    case title // the white of the title
    case stats // the cyan counts of the STATS tab, a lighter typeface
}

/// What the vote's name for one drawing came to.
enum Lesson: Equatable, Sendable {
    /// The matcher already reads this drawing as that character, surely.
    case known
    /// This very drawing is a template of that character already. It is only unsure because some
    /// other character's drawing is close to it, which learning it again cannot change.
    case alreadyTemplate
    /// Noted, and waiting for another wave to name it the same.
    case waiting(firstThisWave: Bool)
    /// Named the same at two waves (these): it is a template from now on.
    case promoted(waves: [Int])
    /// The matcher takes this drawing for another character, closely. `retire` says the template
    /// it took it from is a learned one that votes have now contradicted at two waves.
    case disagreement(read: String, firstThisWave: Bool, retire: Bool)
}

/// What one set of drawings is waiting to learn, and what it has been contradicted on. It decides;
/// the templates themselves are changed by whoever asks (see `Lessons`).
struct GlyphLearner: Sendable {
    /// Drawings not yet learned: the characters votes have given each, and at which waves.
    private(set) var noted: [GlyphShape: [String: Set<Int>]] = [:]
    /// The same drawings, packed for comparing.
    private var packed: [GlyphShape: PackedGlyph] = [:]
    /// Drawings the matcher read as something other than the vote did, and at which waves.
    private(set) var disputed: [GlyphShape: Set<Int>] = [:]
    /// Learned templates a vote has contradicted, and at which waves.
    private(set) var doubted: [GlyphShape: Set<Int>] = [:]

    /// Drawings a vote has named once and that wait for a second wave. One that votes have given
    /// two different characters can never be learned, so it is not waiting.
    var waiting: Int { noted.values.reduce(0) { $0 + ($1.count == 1 ? 1 : 0) } }

    /// Takes the vote's `character` for a drawing the matcher read as `match`, at `wave`.
    /// `templateIsLearned` says whether the template the matcher went by was a learned one.
    mutating func lesson(_ shape: GlyphShape, named character: String, wave: Int, match: GlyphMatch, templateIsLearned: Bool) -> Lesson {
        if match.character == character {
            if match.sure { return .known }
            if match.distance == 0 { return .alreadyTemplate }
        } else if match.distance <= glyphMaxDistance || match.sure {
            let first = disputed[shape, default: []].insert(wave).inserted
            var retire = false
            if templateIsLearned, let template = match.template {
                doubted[template, default: []].insert(wave)
                if doubted[template]!.count >= 2 {
                    doubted[template] = nil
                    retire = true
                }
            }
            return .disagreement(read: match.character, firstThisWave: first, retire: retire)
        }
        // The same character a pixel higher, lower or across is the same drawing seen again, not
        // another to wait for: one noted in one row is confirmed by any other row, at another wave.
        var key = shape
        if noted[shape] == nil {
            let glyph = PackedGlyph(shape)
            if let near = noted.first(where: { $0.value[character] != nil && glyph.isComparable(to: packed[$0.key]!) && slidDistance(glyph, packed[$0.key]!) <= glyphMaxDistance })?.key {
                key = near
            } else {
                packed[shape] = glyph
            }
        }
        // Several looks fall in one wave and show the same panel, so they are one sighting.
        let first = noted[key, default: [:]][character, default: []].insert(wave).inserted
        guard let votes = noted[key], votes.count == 1, let waves = votes[character], waves.count >= 2 else { return .waiting(firstThisWave: first) }
        noted[key] = nil
        packed[key] = nil
        return .promoted(waves: waves.sorted())
    }
}

/// Guards what learning changes: the template indexes, the drawings learned and waiting, and
/// the learned file. The Wave Info reader and the STATS reader both learn, on their own threads.
let learningLock = NSRecursiveLock()

/// One set's templates as they stand. The learning lock must be held.
func templateIndex(_ set: GlyphSet) -> TemplateIndex {
    switch set {
    case .values: return loadedTemplates?.values ?? [:]
    case .title: return loadedTemplates?.title ?? [:]
    case .stats: return statsIndex
    }
}

private func changeIndex(_ set: GlyphSet, _ change: (inout TemplateIndex) -> Void) {
    switch set {
    case .values, .title:
        var both = loadedTemplates ?? ([:], [:])
        if set == .values { change(&both.values) } else { change(&both.title) }
        loadedTemplates = both
    case .stats:
        var index = statsIndex
        change(&index)
        statsIndex = index
    }
}

/// What one complete reading teaches. The learning lock must be held from the first `teach` to
/// `report`.
struct Lessons {
    let tier: Int?
    let wave: Int
    private var seen: Set<GlyphShape> = []
    private var fresh: [String] = []
    private var notedNow: [String] = []
    private var disputedNow: [String] = []
    private var retiredNow: [String] = []

    init(tier: Int?, wave: Int) {
        self.tier = tier
        self.wave = wave
    }

    /// Teaches a set the glyphs of one value, which the reading says spell `truth`.
    mutating func teach(_ set: GlyphSet, _ pixels: Pixels, _ run: GlyphRun, _ truth: String) {
        // Glyphs that touch come out as one piece, and then there is no telling which is which.
        let letters = truth.map(String.init)
        guard run.pieces.count == letters.count else { return }
        for (index, piece) in run.pieces.enumerated() {
            let character = letters[index]
            let shape = GlyphShape(pixels, piece, in: run, white: set == .title)
            guard seen.insert(shape).inserted else { continue }
            let place: GlyphPlace = set == .title ? .title : glyphPlace(after: letters[..<index].joined(), last: index == letters.count - 1)
            let match = nearest(shape, in: templateIndex(set), at: place)
            let templateIsLearned = match.template.map { used in learned[set].contains { $0.shape == used && $0.character == match.character } } ?? false
            switch learning.learners[set]!.lesson(shape, named: character, wave: wave, match: match, templateIsLearned: templateIsLearned) {
            case .known, .alreadyTemplate:
                continue
            case .waiting(let firstThisWave):
                if firstThisWave { notedNow.append(character) }
            case .promoted(let waves):
                changeIndex(set) { $0[shape.width * 1000 + shape.rows, default: []].append(PackedGlyph(shape, character: character)) }
                learned[set].append(GlyphTemplate(character: character, shape: shape, samples: waves.count, learnedAt: isoStamp(), tier: tier, waves: waves))
                fresh.append(character)
            case .disagreement(let read, let firstThisWave, let retire):
                if firstThisWave { disputedNow.append("\(character) where the matcher reads \(read)") }
                guard retire, let used = match.template else { continue }
                changeIndex(set) { index in
                    let key = used.width * 1000 + used.rows
                    index[key]?.removeAll { $0.shape == used && $0.character == read }
                }
                let gone = learned[set].filter { $0.shape == used && $0.character == read }
                learned[set].removeAll { $0.shape == used && $0.character == read }
                for template in gone {
                    learned.retired = (learned.retired ?? []) + [RetiredGlyph(set: set, template: template, retiredAt: isoStamp(), votedAs: character, wave: wave)]
                }
                retiredNow.append("\(read) (votes read it as \(character))")
            }
        }
    }

    /// Says what was noted, learned, contradicted and retired, and saves what changed.
    func report(what: String) {
        sayNoted(notedNow, wave: wave, what: what)
        if !disputedNow.isEmpty {
            learning.disputedCount += disputedNow.count
            print(paint("          · W\(wave) \(what): the vote read \(disputedNow.joined(separator: ", ")); nothing is learned from a disagreement", .yellow))
        }
        if !retiredNow.isEmpty {
            print(paint("          ! W\(wave) \(what): retired \(retiredNow.count) learned drawing\(retiredNow.count == 1 ? "" : "s") that votes contradicted twice: \(retiredNow.joined(separator: ", "))", .yellow))
        }
        guard !fresh.isEmpty || !retiredNow.isEmpty else { return }
        learnedCount += fresh.count
        saveLearned()
        guard !fresh.isEmpty else { return }
        let kind = what == "STATS" ? "STATS drawing" : "drawing"
        print(paint("          + the matcher learned \(fresh.count) new \(kind)\(fresh.count == 1 ? "" : "s"): \(fresh.joined(separator: " "))", .dim))
    }
}

private func isoStamp() -> String { ISO8601DateFormatter().string(from: Date()) }

/// Teaches the matcher the Wave Info drawings it did not know, from a vote whose title and table
/// passed every check. The footer teaches only what the vote settled there: the two skip counters
/// only when the whole reading is complete, which is when they have been held to the reading
/// before. A footer the vote could not read costs nothing: its digits are the table's digits,
/// in the same set, and are read from the drawings the table taught.
func learnFromVote(_ image: CGImage, _ voted: Reading) {
    guard learningEnabled, voted.tableStands, let tier = voted.tier, let wave = voted.panelWave,
          let pixels = Pixels(image), let glyphs = panelGlyphs(pixels) else { return }
    _ = glyphTemplates()
    learningLock.lock()
    defer { learningLock.unlock() }
    var lessons = Lessons(tier: tier, wave: wave)
    for (index, name) in enemyNames.enumerated() {
        guard let values = voted.enemies[name], values.count == columnNames.count else { continue }
        for column in columnNames.indices { lessons.teach(.values, pixels, glyphs.table[index][column], values[column]) }
    }
    if let active = voted.activeEnemies, let rate = voted.spawnRate, !voted.unsettled.contains("spawn rate") { lessons.teach(.values, pixels, glyphs.footer[0], "\(active)(\(rate))") }
    if voted.complete {
        if let skips = voted.attackSkips { lessons.teach(.values, pixels, glyphs.footer[1], String(skips)) }
        if let skips = voted.healthSkips { lessons.teach(.values, pixels, glyphs.footer[2], String(skips)) }
    }
    lessons.teach(.title, pixels, glyphs.title, "Tier\(tier)-Wave\(wave)")
    lessons.report(what: "WAVE INFO")
}

/// Teaches the matcher the STATS drawings it did not know, from a reading that passed every check.
/// The total and the twelve types are covered by the sum check. Summoned Enemies is not, but it is
/// the only row with a point and a suffix ("2.08K"), so it teaches too; like every drawing, one of
/// its glyphs is only kept once two different waves have given it the same character.
func learnStats(_ pixels: Pixels, _ cells: [String: GlyphRun], _ reading: StatsReading, only: String? = nil) {
    guard learningEnabled, let wave = reading.wave else { return }
    learningLock.lock()
    defer { learningLock.unlock() }
    var lessons = Lessons(tier: reading.tier, wave: wave)
    for name in statNames where only == nil || name == only {
        guard let run = cells[name], let text = reading.texts[name] else { continue }
        lessons.teach(.stats, pixels, run, text)
    }
    lessons.report(what: "STATS")
}

/// Drawings learned in this run, as another thread may ask.
var learnedSoFar: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learnedCount
}

/// Drawings the vote has named once and that wait for a second wave to name them the same.
var waitingDrawings: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learning.learners.values.reduce(0) { $0 + $1.waiting }
}

/// Times in this run a complete vote read a drawing as one character where the matcher, closely,
/// reads another.
var disputedSoFar: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learning.disputedCount
}

/// Says which unknown drawings a vote has just put a name to. One is learned only when a second
/// wave gives it the same name, so this is the step between "read by vote" and "learned".
func sayNoted(_ characters: [String], wave: Int, what: String) {
    guard !characters.isEmpty else { return }
    print(paint("          · W\(wave) \(what) noted for training: \(characters.joined(separator: " "))  (\(waitingDrawings) drawing\(waitingDrawings == 1 ? "" : "s") waiting for a second wave)", .dim))
}

// MARK: - The learned file

/// The drawings learned in earlier runs, from the file beside the templates. `suspect` says why
/// the file as it stands must not be written over: it could not be read at all, or some of its
/// entries are not drawings. Nothing is changed on disk here.
func readLearned(from path: String) -> (templates: GlyphTemplates, suspect: String?) {
    guard let data = FileManager.default.contents(atPath: path) else { return (GlyphTemplates(), nil) }
    guard let found = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else { return (GlyphTemplates(), "it could not be read") }
    return (found, found.rejected > 0 ? "\(found.rejected) of its entries are not drawings" : nil)
}

/// Writes the learned drawings to `path`, whole or not at all. With `keepingOld`, the file that is
/// there is first moved aside (its new path is returned), and if it cannot be moved nothing is
/// written.
@discardableResult
func writeLearned(_ templates: GlyphTemplates, to path: String, keepingOld: Bool) throws -> String? {
    var aside: String? = nil
    if keepingOld, FileManager.default.fileExists(atPath: path) {
        let stamp = isoStamp().replacingOccurrences(of: ":", with: "-")
        aside = "\(path).kept-\(stamp)"
        try FileManager.default.moveItem(atPath: path, toPath: aside!)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(templates).write(to: URL(fileURLWithPath: path), options: .atomic)
    return aside
}

/// Writes the drawings learned so far beside the templates, while capturing. A learned file that
/// could not be read whole is kept, under another name, the first time this writes.
func saveLearned() {
    guard learningPersists else { return }
    do {
        if let aside = try writeLearned(learned, to: learnedPath, keepingOld: learning.learnedFileSuspect != nil) {
            print(warning("the learned drawings in \(learnedPath) were kept as \(aside): \(learning.learnedFileSuspect ?? "")."))
        }
        learning.learnedFileSuspect = nil
        learning.saveFailureSaid = false
    } catch {
        // Said once, not at every drawing: the run goes on with what it has learned in memory.
        guard !learning.saveFailureSaid else { return }
        learning.saveFailureSaid = true
        print(warning("could not save the learned drawings to \(learnedPath): \(error.localizedDescription). They will be lost when this run ends."))
    }
}
