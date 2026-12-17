// Learning from the vote. A character's drawing depends on where it lands on the pixel grid, so
// new drawings keep turning up, and a new character can (the O suffix was one). Under --reader auto
// each costs a slow vote for as long as it stays on the panel. So when the vote has read a
// screenshot completely, any drawing the matcher was unsure of is noted with the character the
// vote gave it, and once the same drawing has been given the same character at two sightings it
// becomes a template. A sighting is a cell of the panel at a wave of a run: another cell of the
// same reading counts (each cell is voted on by itself), another look at the same cell in the same
// wave does not. Drawings still waiting are kept in the learned file, so a later run can be the
// second sighting; one not seen again for two days decays: it is dropped, when a run starts and
// as a run goes on.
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
import Synchronization

/// The three sets of drawings.
enum GlyphSet: String, Codable, Sendable, CaseIterable {
    case values // the cyan of the Wave Info table and footer
    case title // the white of the title
    /// The cyan figures of the STATS tab, a lighter typeface: Total Enemies' counts, and the
    /// rest of the list with what it is written in besides digits ("$", "[", "]", "%", a time's
    /// "m" and "s", suffixes). One set for the whole tab: it is one list in one typeface.
    case stats
}

/// Where and when a vote named a drawing: a cell of the panel, at a wave, in a run.
struct Sighting: Codable, Hashable, Sendable {
    var run: String
    var wave: Int
    var cell: String
}

/// A drawing a vote has named and that waits for a second sighting, as the learned file keeps it.
/// `shapes` are the same character seen a pixel apart: one drawing, as far as waiting goes.
struct PendingGlyph: Codable, Sendable {
    var set: GlyphSet
    var character: String
    var shapes: [GlyphShape]
    var place: GlyphPlace
    var sightings: [Sighting]
    var tier: Int? = nil
    /// When it was last sighted.
    var seenAt: String
}

/// How long a drawing may wait for its second sighting before it is forgotten. A drawing named
/// once and never again is as likely a misreading as a new drawing, and the list of them only
/// grows: two days leave room for the next run or two to confirm it. (A week at first. By
/// 2026-12-09 the list held 901 drawings, about 830 of them the right character drawn a little
/// past the matcher's limit, each seen once in a week of runs.)
let pendingKeptSeconds: TimeInterval = 2 * 24 * 3600

/// Whether a waiting drawing last sighted at `seenAt` may still wait. One whose time cannot be
/// read has no claim to: it goes.
func isRecent(_ seenAt: String, now: Date = Date(), parser: ISO8601DateFormatter = ISO8601DateFormatter()) -> Bool {
    guard let seen = parser.date(from: seenAt) else { return false }
    return now.timeIntervalSince(seen) <= pendingKeptSeconds
}

/// The waiting drawings of `pending` that were sighted recently enough to keep.
func recentPending(_ pending: [PendingGlyph], now: Date = Date()) -> [PendingGlyph] {
    let parser = ISO8601DateFormatter()
    return pending.filter { isRecent($0.seenAt, now: now, parser: parser) }
}

/// Says how many waiting drawings decayed, if any did.
func sayDecayed(_ count: Int) {
    guard count > 0 else { return }
    print(paint("          · \(count) drawing\(count == 1 ? "" : "s") waiting for a second sighting \(count == 1 ? "was" : "were") not seen again within two days and \(count == 1 ? "was" : "were") dropped", .dim))
}

/// What the vote's name for one drawing came to.
enum Lesson: Equatable, Sendable {
    /// The matcher already reads this drawing as that character, surely.
    case known
    /// This very drawing is a template of that character already. It is only unsure because some
    /// other character's drawing is close to it, which learning it again cannot change.
    case alreadyTemplate
    /// Noted, and waiting for another sighting to name it the same.
    case waiting(newSighting: Bool)
    /// Named the same at two sightings (at these waves): it is a template from now on. `others`
    /// are the drawings that waited with it as the same one, a pixel apart.
    case promoted(waves: [Int], sightings: Int, others: [GlyphShape])
    /// The matcher takes this drawing for another character, closely. `retire` says the template
    /// it took it from is a learned one that votes have now contradicted at two waves.
    case disagreement(read: String, firstThisWave: Bool, retire: Bool)
}

/// What one set of drawings is waiting to learn, and what it has been contradicted on. It decides;
/// the templates themselves are changed by whoever asks (see `Lessons`).
struct GlyphLearner: Sendable {
    /// One drawing not yet learned: the characters votes have given it and where, and the shapes
    /// it has been seen as.
    struct Waiting: Sendable {
        var names: [String: Set<Sighting>] = [:]
        var shapes: [GlyphShape]
        var place: GlyphPlace
        var tier: Int?
        var seenAt: String
    }

    /// Drawings not yet learned, by the shape each was first seen as.
    private(set) var noted: [GlyphShape: Waiting] = [:]
    /// Which noted drawing a shape belongs to.
    private var home: [GlyphShape: GlyphShape] = [:]
    /// Every noted shape, packed for comparing.
    private var packed: [GlyphShape: PackedGlyph] = [:]
    /// Drawings the matcher read as something other than the vote did, and at which waves.
    private(set) var disputed: [GlyphShape: Set<Int>] = [:]
    /// Learned templates a vote has contradicted, and at which waves.
    private(set) var doubted: [GlyphShape: Set<Int>] = [:]
    /// The wave `disputed` was last cut back at: only the waves about now are asked of it.
    private var disputedCutAt: Int? = nil

    /// Drawings a vote has named and that wait for a second sighting. One that votes have given
    /// two different characters can never be learned, so it is not waiting.
    var waiting: Int { noted.values.reduce(0) { $0 + ($1.names.count == 1 ? 1 : 0) } }

    /// How many drawings of each character are waiting.
    var waitingCharacters: [String: Int] {
        var counts: [String: Int] = [:]
        for entry in noted.values where entry.names.count == 1 { counts[entry.names.keys.first!, default: 0] += 1 }
        return counts
    }

    /// The waiting drawings, as the learned file keeps them.
    /// Whether a waiting drawing can still be learned: votes have given it one character only.
    func canBeLearned(_ shape: GlyphShape) -> Bool {
        home[shape].flatMap { noted[$0]?.names.count } == 1
    }

    func pending(_ set: GlyphSet) -> [PendingGlyph] {
        noted.values.filter { $0.names.count == 1 }.map { entry in
            let (character, sightings) = entry.names.first!
            return PendingGlyph(set: set, character: character, shapes: entry.shapes, place: entry.place,
                                sightings: sightings.sorted { ($0.run, $0.wave, $0.cell) < ($1.run, $1.wave, $1.cell) }, tier: entry.tier, seenAt: entry.seenAt)
        }.sorted { ($0.seenAt, $0.character, $0.shapes.first?.ink.count ?? 0) < ($1.seenAt, $1.character, $1.shapes.first?.ink.count ?? 0) }
    }

    /// Takes up drawings an earlier run left waiting.
    mutating func load(_ pending: [PendingGlyph]) {
        for entry in pending {
            guard let key = entry.shapes.first, noted[key] == nil, !entry.sightings.isEmpty else { continue }
            noted[key] = Waiting(names: [entry.character: Set(entry.sightings)], shapes: entry.shapes, place: entry.place, tier: entry.tier, seenAt: entry.seenAt)
            for shape in entry.shapes {
                home[shape] = key
                packed[shape] = PackedGlyph(shape)
            }
        }
    }

    private mutating func forget(_ key: GlyphShape) {
        for shape in noted[key]?.shapes ?? [] {
            home[shape] = nil
            packed[shape] = nil
        }
        noted[key] = nil
    }

    /// Forgets the waiting drawings not sighted within `pendingKeptSeconds` of `now`, as loading
    /// the learned file does (`recentPending`), so a run that goes on for days lets them go too.
    /// A drawing given two names is not waiting and is left be. Gives how many were forgotten.
    @discardableResult
    mutating func decay(now: Date = Date()) -> Int {
        let parser = ISO8601DateFormatter()
        let old = noted.filter { $0.value.names.count == 1 && !isRecent($0.value.seenAt, now: now, parser: parser) }.map { $0.key }
        for key in old { forget(key) }
        return old.count
    }

    /// Stops waiting on what the templates have come to read: a drawing noted before one like it
    /// was learned is not taught again, and would otherwise wait for ever. `readsSurely` says
    /// whether the matcher now reads a shape as a character at a place.
    mutating func settle(_ readsSurely: (GlyphShape, String, GlyphPlace) -> Bool) {
        for (key, entry) in noted where entry.names.count == 1 {
            let character = entry.names.keys.first!
            if entry.shapes.allSatisfy({ readsSurely($0, character, entry.place) }) { forget(key) }
        }
    }

    /// Takes the vote's `character` for a drawing the matcher read as `match`, sighted at
    /// `sighting`. `templateIsLearned` says whether the template the matcher went by was a learned one.
    mutating func lesson(_ shape: GlyphShape, named character: String, at sighting: Sighting, place: GlyphPlace = .figure, tier: Int? = nil, seenAt: String = "",
                         match: GlyphMatch, templateIsLearned: Bool) -> Lesson {
        let wave = sighting.wave
        if match.character == character {
            // What the matcher reads is not waiting, whatever was noted before it could.
            if match.sure || match.distance == 0 {
                if let key = home[shape], noted[key]?.names.count == 1 { forget(key) }
                return match.sure ? .known : .alreadyTemplate
            }
        } else if match.distance <= glyphMaxDistance || match.sure {
            // `disputed` only says whether a disagreement is the first of its wave. It was kept
            // whole, every shape at every wave of a run, and grew for as long as the run went on.
            if disputedCutAt != wave {
                disputed = disputed.compactMapValues { waves in
                    let near = waves.filter { $0 >= wave - 1 }
                    return near.isEmpty ? nil : near
                }
                disputedCutAt = wave
            }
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
        // another to wait for: one noted in one cell is confirmed by any other. How far apart two
        // may be is the matcher's own limit for the character: looser for the closed sets (a
        // figure, the title) than for a suffix letter, which a letter not yet met may resemble.
        let key: GlyphShape
        if let known = home[shape] {
            key = known
        } else {
            let glyph = PackedGlyph(shape)
            let limit = place == .title || figureCharacters.contains(character) ? glyphLooseDistance : glyphMaxDistance
            let near = noted.first { entry in
                entry.value.names[character] != nil && entry.value.shapes.contains { glyph.isComparable(to: packed[$0]!) && slidDistance(glyph, packed[$0]!) <= limit }
            }?.key
            key = near ?? shape
            if near == nil { noted[shape] = Waiting(shapes: [], place: place, tier: tier, seenAt: seenAt) }
            noted[key]!.shapes.append(shape)
            home[shape] = key
            packed[shape] = glyph
        }
        // Several looks at one cell in one wave show the same glyph, so they are one sighting.
        let new = noted[key]!.names[character, default: []].insert(sighting).inserted
        // A drawing votes have given two characters can never be learned, so its sightings are
        // only there to tell a new one from a second look at the same wave. Those of earlier
        // waves are let go: a long run would otherwise keep one for every wave.
        if noted[key]!.names.count > 1 {
            noted[key]!.names[character] = noted[key]!.names[character]!.filter { $0.run == sighting.run && $0.wave == sighting.wave }
        }
        if new { noted[key]!.seenAt = seenAt }
        let entry = noted[key]!
        guard entry.names.count == 1, let sightings = entry.names[character], sightings.count >= 2 else { return .waiting(newSighting: new) }
        forget(key)
        return .promoted(waves: Set(sightings.map { $0.wave }).sorted(), sightings: sightings.count, others: entry.shapes.filter { $0 != shape })
    }
}

/// Guards what learning changes: the template indexes, the drawings learned and waiting, and
/// the learned file. The Wave Info reader and the STATS reader both learn, on their own threads.
let learningLock = NSRecursiveLock()

/// Takes a retired drawing out of the templates in use: as many copies as were learned, and no
/// more. (Every copy once went, a shipped one among them, until the program was next started.)
func takeOutOfUse(_ shape: GlyphShape, read character: String, copies: Int, from index: inout TemplateIndex) {
    let key = shape.width * 1000 + shape.rows
    for _ in 0..<copies {
        guard let at = index[key]?.firstIndex(where: { $0.shape == shape && $0.character == character }) else { return }
        index[key]!.remove(at: at)
    }
}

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
    private struct Seen: Hashable {
        let shape: GlyphShape
        let cell: String
    }
    private struct Asked: Hashable {
        let shape: GlyphShape
        let place: GlyphPlace
    }
    private var seen: Set<Seen> = []
    /// What the matcher made of each drawing, until the templates change.
    private var matches: [GlyphSet: [Asked: GlyphMatch]] = [:]
    private var grown: Set<GlyphSet> = []
    private var fresh: [String] = []
    private var notedNow: [String] = []
    private var disputedNow: [String] = []
    private var retiredNow: [String] = []

    /// The run a sighting is put down to. A folder of kept pictures read again is one run
    /// however often it is read: reading it twice is not seeing a drawing twice.
    var run: String = learning.runID

    init(tier: Int?, wave: Int) {
        self.tier = tier
        self.wave = wave
    }

    /// The same for glyphs already cut, with the place each stands in given: the rest of the
    /// STATS list is not laid out as a count is, and its glyphs are kept from the page they
    /// were on, which is gone by the time they are taught.
    mutating func teach(_ set: GlyphSet, shapes: [GlyphShape], _ truth: String, places: [GlyphPlace], cell: String) {
        let letters = truth.map(String.init)
        guard shapes.count == letters.count, places.count == letters.count else { return }
        for index in letters.indices { teach(set, shapes[index], letters[index], place: places[index], cell: cell) }
    }

    /// Teaches a set the glyphs of one value, which the reading says spell `truth`. `cell` names
    /// where on the panel the value stands.
    mutating func teach(_ set: GlyphSet, _ pixels: Pixels, _ run: GlyphRun, _ truth: String, cell: String) {
        // Glyphs that touch come out as one piece, and then there is no telling which is which.
        let letters = truth.map(String.init)
        guard run.pieces.count == letters.count else { return }
        for (index, piece) in run.pieces.enumerated() {
            let place: GlyphPlace = set == .title ? .title : glyphPlace(after: letters[..<index].joined(), last: index == letters.count - 1)
            teach(set, GlyphShape(pixels, piece, in: run, white: set == .title), letters[index], place: place, cell: cell)
        }
    }

    /// One glyph, which the reading says is `character`.
    private mutating func teach(_ set: GlyphSet, _ shape: GlyphShape, _ character: String, place: GlyphPlace, cell: String) {
        do {
            guard seen.insert(Seen(shape: shape, cell: cell)).inserted else { return }
            let asked = Asked(shape: shape, place: place)
            let match = matches[set]?[asked] ?? nearest(shape, in: templateIndex(set), at: place)
            matches[set, default: [:]][asked] = match
            let templateIsLearned = match.template.map { used in learned[set].contains { $0.shape == used && $0.character == match.character } } ?? false
            let sighting = Sighting(run: run, wave: wave, cell: cell)
            switch learning.learners[set]!.lesson(shape, named: character, at: sighting, place: place, tier: tier, seenAt: isoStamp(), match: match, templateIsLearned: templateIsLearned) {
            case .known, .alreadyTemplate:
                return
            case .waiting(let newSighting):
                // (Not a drawing given two characters: it is never learned, and to say it was
                // "noted for training" again at every wave says it is on its way.)
                if newSighting, learning.learners[set]!.canBeLearned(shape) { notedNow.append(character) }
            case .promoted(let waves, let sightings, let others):
                // The drawing itself, and of those that waited with it any the matcher still
                // cannot read from it.
                for (order, drawing) in ([shape] + others).enumerated() {
                    if order > 0 {
                        let read = nearest(drawing, in: templateIndex(set), at: place)
                        if read.character == character, read.sure { continue }
                    }
                    changeIndex(set) { $0[drawing.width * 1000 + drawing.rows, default: []].append(PackedGlyph(drawing, character: character)) }
                    learned[set].append(GlyphTemplate(character: character, shape: drawing, samples: sightings, learnedAt: isoStamp(), tier: tier, waves: waves))
                    fresh.append(character)
                }
                matches[set] = nil
                grown.insert(set)
            case .disagreement(let read, let firstThisWave, let retire):
                if firstThisWave { disputedNow.append("\(character) where the matcher reads \(read)") }
                guard retire, let used = match.template else { return }
                let gone = learned[set].filter { $0.shape == used && $0.character == read }
                learned[set].removeAll { $0.shape == used && $0.character == read }
                // Only what was learned goes. A shipped template of the same drawing and
                // character stays in use: it comes back with the next run in any case.
                changeIndex(set) { takeOutOfUse(used, read: read, copies: gone.count, from: &$0) }
                for template in gone {
                    learned.retired = (learned.retired ?? []) + [RetiredGlyph(set: set, template: template, retiredAt: isoStamp(), votedAs: character, wave: wave)]
                }
                retiredNow.append("\(read) (votes read it as \(character))")
                matches[set] = nil
            }
        }
    }

    /// Says what was noted, learned, contradicted, retired and let decay, and saves what changed.
    func report(what: String) {
        // What has waited too long goes first: a drawing noted now has only just been seen.
        let decayed = GlyphSet.allCases.reduce(0) { $0 + learning.learners[$1]!.decay() }
        for set in grown { settleWaiting(set) }
        sayDecayed(decayed)
        sayNoted(notedNow, wave: wave, what: what)
        if !disputedNow.isEmpty {
            learning.disputedCount += disputedNow.count
            print(paint("          · W\(wave) \(what): the vote read \(disputedNow.joined(separator: ", ")); nothing is learned from a disagreement", .yellow))
        }
        if !retiredNow.isEmpty {
            print(paint("          ! W\(wave) \(what): retired \(retiredNow.count) learned drawing\(retiredNow.count == 1 ? "" : "s") that votes contradicted twice: \(retiredNow.joined(separator: ", "))", .yellow))
        }
        guard !fresh.isEmpty || !retiredNow.isEmpty || !notedNow.isEmpty || decayed > 0 else { return }
        learnedCount += fresh.count
        saveLearned()
        guard !fresh.isEmpty else { return }
        let kind = what == "STATS" ? "STATS drawing" : "drawing"
        print(paint("          + the matcher learned \(fresh.count) new \(kind)\(fresh.count == 1 ? "" : "s"): \(fresh.joined(separator: " "))", .dim))
    }
}

/// The same text as `ISO8601DateFormatter`'s ("2026-12-11T12:00:00Z") by a value type, without
/// a formatter made for each glyph taught (some three hundred a reading).
private func isoStamp() -> String { Date().formatted(.iso8601) }

/// Stops a set waiting on drawings its templates now read. The learning lock must be held.
func settleWaiting(_ set: GlyphSet) {
    let index = templateIndex(set)
    learning.learners[set]!.settle { shape, character, place in
        let match = nearest(shape, in: index, at: place)
        return match.character == character && match.sure
    }
}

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
        for column in columnNames.indices { lessons.teach(.values, pixels, glyphs.table[index][column], values[column], cell: "\(name)/\(columnNames[column])") }
    }
    if let active = voted.activeEnemies, let rate = voted.spawnRate, !voted.unsettled.contains("spawn rate") { lessons.teach(.values, pixels, glyphs.footer[0], "\(active)(\(rate))", cell: "active enemies") }
    if voted.complete, glyphs.skipsShown {
        if let skips = voted.attackSkips { lessons.teach(.values, pixels, glyphs.footer[1], String(skips), cell: "attack skips") }
        if let skips = voted.healthSkips { lessons.teach(.values, pixels, glyphs.footer[2], String(skips), cell: "health skips") }
    }
    lessons.teach(.title, pixels, glyphs.title, "Tier\(tier)-Wave\(wave)", cell: "title")
    lessons.report(what: "WAVE INFO")
}

/// Teaches the matcher the STATS drawings it did not know, from a reading that passed every check.
/// The total and the twelve types are covered by the sum check. Summoned Enemies is not, but it is
/// the only row with a point and a suffix ("2.08K"), so it teaches too; like every drawing, one of
/// its glyphs is only kept once a second sighting has given it the same character.
func learnStats(_ pixels: Pixels, _ cells: [String: GlyphRun], _ reading: StatsReading, only: String? = nil) {
    guard learningEnabled, let wave = reading.wave else { return }
    learningLock.lock()
    defer { learningLock.unlock() }
    var lessons = Lessons(tier: reading.tier, wave: wave)
    for name in statNames where only == nil || name == only {
        guard let run = cells[name], let text = reading.texts[name] else { continue }
        lessons.teach(.stats, pixels, run, text, cell: name)
    }
    lessons.report(what: "STATS")
}

/// Teaches the matcher what a pass through the STATS list can vouch for (`StatsSweep.lessons`).
/// The drawings join the STATS set, which Total Enemies is read with too: that reader still
/// holds its counts to their total, and a learned drawing that complete readings contradict
/// twice is retired. Gives how many figures were taught from, and how many drawings became
/// templates.
@discardableResult
func learnMore(_ sweep: StatsSweep, run: String? = nil) -> (taught: Int, learned: Int) {
    guard learningEnabled else { return (0, 0) }
    if matcherAvailable { _ = glyphTemplates() }
    // The lessons are worked out from a copy of the drawings, outside the learning lock: a sweep's
    // are read on a lane while the game runs, and the driver's every look at the title waits on
    // that lock. Only the teaching holds it.
    let drawings = statsIndex
    let found = sweep.lessons { shapes, letters in contradicted(shapes, by: letters, in: drawings) }
    learningLock.lock()
    defer { learningLock.unlock() }
    var lessons = Lessons(tier: sweep.tier, wave: sweep.wave ?? 0)
    if let run = run { lessons.run = run }
    let before = learnedCount
    for lesson in found {
        lessons.teach(.stats, shapes: lesson.shapes, lesson.truth, places: lesson.truth.map { FigureFormat.place(of: String($0)) }, cell: lesson.cell)
    }
    lessons.report(what: "STATS list")
    return (found.count, learnedCount - before)
}

/// Drawings learned in this run, as another thread may ask.
var learnedSoFar: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learnedCount
}

/// Drawings the vote has named and that wait for a second sighting to name them the same.
var waitingDrawings: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learning.learners.values.reduce(0) { $0 + $1.waiting }
}

/// Which characters each set is still waiting on, for the closing summary: "values ( ) O×3; stats K".
/// Nil when nothing waits.
var waitingSummary: String? {
    learningLock.lock()
    defer { learningLock.unlock() }
    let parts: [String] = GlyphSet.allCases.compactMap { set in
        let counts = learning.learners[set]!.waitingCharacters
        guard !counts.isEmpty else { return nil }
        return set.rawValue + " " + counts.sorted { $0.key < $1.key }.map { $0.value == 1 ? $0.key : "\($0.key)×\($0.value)" }.joined(separator: " ")
    }
    return parts.isEmpty ? nil : parts.joined(separator: "; ")
}

/// Times in this run a complete vote read a drawing as one character where the matcher, closely,
/// reads another.
var disputedSoFar: Int {
    learningLock.lock()
    defer { learningLock.unlock() }
    return learning.disputedCount
}

/// Says which unknown drawings a vote has just put a name to. One is learned only when a second
/// sighting gives it the same name, so this is the step between "read by vote" and "learned".
func sayNoted(_ characters: [String], wave: Int, what: String) {
    guard !characters.isEmpty else { return }
    print(paint("          · W\(wave) \(what) noted for training: \(characters.joined(separator: " "))  (\(waitingDrawings) drawing\(waitingDrawings == 1 ? "" : "s") waiting for a second sighting)", .dim))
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
///
/// Its callers hold the learning lock, and so did the writing: half a megabyte of JSON, while the
/// driver's every look at the title (`titleKey`) waited on the same lock. Now what is to be
/// written is taken under the lock, and written on a queue of its own; when several are queued,
/// only the newest is written. `finishSavingLearned` waits for the last.
func saveLearned() {
    guard learningPersists else { return }
    let pending = GlyphSet.allCases.flatMap { learning.learners[$0]!.pending($0) }
    learned.pending = pending.isEmpty ? nil : pending
    let snapshot = learned
    let generation = learnedSaveGeneration.add(1, ordering: .relaxed).newValue
    learnedSaves.async {
        // A newer save is queued behind this one: it writes everything this would.
        guard learnedSaveGeneration.load(ordering: .relaxed) == generation else { return }
        var laps = Laps()
        defer { laps.lap("saveLearned") }
        let suspect = learningLock.withLock { learning.learnedFileSuspect }
        do {
            let aside = try writeLearned(snapshot, to: learnedPath, keepingOld: suspect != nil)
            learningLock.withLock {
                if let aside = aside { print(warning("the learned drawings in \(learnedPath) were kept as \(aside): \(suspect ?? "")."))}
                learning.learnedFileSuspect = nil
                learning.saveFailureSaid = false
            }
        } catch {
            learningLock.withLock {
                // Said once, not at every drawing: the run goes on with what it has learned in memory.
                guard !learning.saveFailureSaid else { return }
                learning.saveFailureSaid = true
                print(warning("could not save the learned drawings to \(learnedPath): \(error.localizedDescription). They will be lost when this run ends."))
            }
        }
    }
}

/// The queue the learned drawings are written on, one save at a time, and the number of the
/// newest save asked for.
private let learnedSaves = DispatchQueue(label: "learned drawings", qos: .utility)
private let learnedSaveGeneration = Atomic<Int>(0)

/// Waits until every save of the learned drawings asked for has been written: before the program ends.
func finishSavingLearned() { learnedSaves.sync {} }
