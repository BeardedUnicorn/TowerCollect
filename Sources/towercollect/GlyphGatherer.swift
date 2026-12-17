// Gathering drawings from finished runs. A run folder keeps screenshots beside the readings that
// say what each one shows, so every glyph in them can be cut out and named without reading
// anything again. --build-templates and --build-stats-templates do that for one folder and write
// a set of the templates file afresh; --gather-templates does it for every run folder at once and
// only adds: a drawing goes into the templates file when the runs give it one name, it was seen
// often enough, and the matcher cannot already read it. Nothing the file has is taken out.

import CoreGraphics
import Foundation

/// What one folder gave: screenshots used, screenshots with no panel found, values looked at, and
/// values left out because their glyphs did not come apart into as many pieces as characters.
struct FolderCount: Sendable {
    var used = 0, notFound = 0, miscounted = 0, cells = 0
}

/// Cuts every Wave Info glyph out of a folder's screenshots and hands each to `note` with the
/// character its reading (reread.jsonl, else readings.jsonl) gives it. Only complete readings
/// whose screenshot is still there are used. Nil when the folder has no readings.
func collectPanelDrawings(from folder: String, note: (GlyphSet, String, GlyphShape, GlyphPlace) -> Void) -> FolderCount? {
    let source = ["reread.jsonl", "readings.jsonl"].map { "\(folder)/\($0)" }.first { FileManager.default.fileExists(atPath: $0) }
    guard let path = source, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    var count = FolderCount()
    // One screenshot at a time, each let go before the next: a folder holds thousands, and every
    // run's folder is gone through.
    for line in text.split(separator: "\n") { autoreleasepool {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], object["complete"] as? Bool == true,
              let file = object["file"] as? String, let enemies = object["enemies"] as? [String: [String: String]],
              let tier = object["tier"] as? Int, let wave = object["panelWave"] as? Int,
              let image = loadImage("\(folder)/\((file as NSString).lastPathComponent)"), let pixels = Pixels(image) else { return }
        guard let glyphs = panelGlyphs(pixels) else { count.notFound += 1; return }
        count.used += 1
        func learnRun(_ run: GlyphRun, _ truth: String, white: Bool) {
            count.cells += 1
            let letters = truth.map(String.init)
            guard run.pieces.count == letters.count else {
                count.miscounted += 1
                if environment["TOWER_MATCH_DEBUG"] != nil { print("miscounted \(truth) pieces \(run.pieces.map { $0.width })") }
                return
            }
            for (index, piece) in run.pieces.enumerated() {
                let place: GlyphPlace = white ? .title : glyphPlace(after: letters[..<index].joined(), last: index == letters.count - 1)
                note(white ? .title : .values, letters[index], GlyphShape(pixels, piece, in: run, white: white), place)
            }
        }
        for (index, name) in enemyNames.enumerated() {
            for (column, key) in columnNames.enumerated() {
                if let truth = enemies[name]?[key] { learnRun(glyphs.table[index][column], truth, white: false) }
            }
        }
        if let active = object["activeEnemies"] as? Int, let rate = object["spawnRate"] as? Int { learnRun(glyphs.footer[0], "\(active)(\(rate))", white: false) }
        if glyphs.skipsShown, let skips = object["attackSkips"] as? Int { learnRun(glyphs.footer[1], String(skips), white: false) }
        if glyphs.skipsShown, let skips = object["healthSkips"] as? Int { learnRun(glyphs.footer[2], String(skips), white: false) }
        learnRun(glyphs.title, "Tier\(tier)-Wave\(wave)", white: true)
    } }
    return count
}

/// Cuts every STATS count out of a folder's STATS screenshots and hands each glyph to `note` with
/// the character its stats.csv (else reread-stats.csv) gives it. Only complete readings are used.
/// Nil when the folder has no such file, or the file has no header.
func collectStatsDrawings(from folder: String, note: (GlyphSet, String, GlyphShape, GlyphPlace) -> Void) -> FolderCount? {
    let source = ["stats.csv", "reread-stats.csv"].map { "\(folder)/\($0)" }.first { FileManager.default.fileExists(atPath: $0) }
    guard let path = source, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    let lines = text.split(whereSeparator: { $0.isNewline }).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    guard let header = lines.first, let fileColumn = header.firstIndex(of: "file"), let completeColumn = header.firstIndex(of: "complete") else { return nil }
    var count = FolderCount()
    for line in lines.dropFirst() where line.count == header.count && line[completeColumn] == "yes" { autoreleasepool {
        guard let image = loadImage("\(folder)/\(line[fileColumn])"), let pixels = Pixels(image) else { return }
        let cells = statsCells(pixels, words: recognise(image))
        count.used += 1
        for name in statNames {
            guard let column = header.firstIndex(of: name.replacingOccurrences(of: " ", with: "")), let run = cells[name] else { continue }
            let letters = line[column].map(String.init)
            count.cells += 1
            guard run.pieces.count == letters.count else { count.miscounted += 1; continue }
            for (index, piece) in run.pieces.enumerated() {
                note(.stats, letters[index], GlyphShape(pixels, piece, in: run, white: false), glyphPlace(after: letters[..<index].joined(), last: index == letters.count - 1))
            }
        }
    } }
    return count
}

/// One drawing as the runs showed it: how often each character was given to it, where in a value
/// it stood, and which runs it was seen in.
struct GatheredDrawing: Sendable {
    var names: [String: Int] = [:]
    var place: GlyphPlace
    var runs: Set<String> = []
}

/// What became of one set's gathered drawings.
struct GatherReport: Sendable {
    /// Drawings the templates already read as the character the runs give them.
    var known = 0
    /// Drawings added, by character.
    var added: [String: Int] = [:]
    /// Drawings seen too few times to trust the one name they were given.
    var tooFew: [String: Int] = [:]
    /// Drawings the runs gave two characters: never added.
    var twoNames: [String] = []
    /// Drawings the templates take, closely, for another character than the runs give: not added.
    var disagreements: [String] = []
    var addedCount: Int { added.values.reduce(0, +) }
}

/// Which of the gathered drawings of one set are to be added to `existing`, and what became of the
/// rest. A drawing is added when the runs gave it one character, at `minimum` sightings or more,
/// and the templates (with what has been added before it) do not already read it surely. The most
/// seen are weighed first, so a drawing a pixel from one just added is read from that one.
func gathered(_ tally: [GlyphShape: GatheredDrawing], existing: [GlyphTemplate], minimum: Int) -> (added: [GlyphTemplate], report: GatherReport) {
    var index = indexed(existing)
    var report = GatherReport()
    var added: [GlyphTemplate] = []
    let candidates = tally.map { (shape: $0.key, drawing: $0.value, total: $0.value.names.values.reduce(0, +)) }.sorted { a, b in
        if a.total != b.total { return a.total > b.total }
        return a.shape.ink.lexicographicallyPrecedes(b.shape.ink)
    }
    for candidate in candidates {
        let match = nearest(candidate.shape, in: index, at: candidate.drawing.place)
        let names = candidate.drawing.names
        if names[match.character] != nil, match.sure || match.distance == 0 {
            report.known += 1
            continue
        }
        let spelled = names.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " ")
        let where_ = candidate.drawing.runs.sorted().joined(separator: ", ")
        guard names.count == 1, let character = names.keys.first else {
            report.twoNames.append("\(spelled)  (\(where_))")
            continue
        }
        // Close to a drawing of its own character, yet unsure because another character's is
        // near as well, is not a disagreement: its own drawing is what settles it.
        if match.character != character, match.distance <= glyphMaxDistance || match.sure {
            report.disagreements.append("\(spelled) where the templates read \(match.character)  (\(where_))")
            continue
        }
        guard candidate.total >= minimum else {
            report.tooFew[character, default: 0] += 1
            continue
        }
        index[candidate.shape.width * 1000 + candidate.shape.rows, default: []].append(PackedGlyph(candidate.shape, character: character))
        added.append(GlyphTemplate(character: character, shape: candidate.shape, samples: candidate.total))
        report.added[character, default: 0] += 1
    }
    return (added, report)
}

/// The order the templates file keeps its drawings in.
func templateOrder(_ a: GlyphTemplate, _ b: GlyphTemplate) -> Bool {
    if a.character != b.character { return a.character < b.character }
    if a.samples != b.samples { return a.samples > b.samples }
    return a.shape.ink.lexicographicallyPrecedes(b.shape.ink)
}

/// How many values a drawing must have been seen in to be added: twice for a Wave Info value,
/// whose label a wrong reading could have given; once for the title (seen once a screenshot) and
/// for STATS, whose readings add up.
func gatherMinimum(_ set: GlyphSet) -> Int { set == .values ? 2 : 1 }

/// --gather-templates: adds to the templates file every drawing the run folders under `folder`
/// (or `folder` itself, if it is one) show that the file cannot already read. The drawings of the
/// learned file are written into the templates file too; the learned file itself is left alone.
func gatherTemplates(from folder: String) {
    let manager = FileManager.default
    let isRun = { (path: String) in ["readings.jsonl", "reread.jsonl", "stats.csv", "reread-stats.csv"].contains { manager.fileExists(atPath: "\(path)/\($0)") } }
    var folders = isRun(folder) ? [folder] : []
    if folders.isEmpty {
        folders = ((try? manager.contentsOfDirectory(atPath: folder)) ?? []).sorted().map { "\(folder)/\($0)" }.filter {
            var directory: ObjCBool = false
            return manager.fileExists(atPath: $0, isDirectory: &directory) && directory.boolValue
        }
    }
    guard !folders.isEmpty else { fail("no run folders in \(folder)") }

    var shipped = GlyphTemplates()
    if let data = manager.contents(atPath: templatesPath) {
        guard let found = try? JSONDecoder().decode(GlyphTemplates.self, from: data) else { fail("\(templatesPath) could not be read.") }
        guard found.rejected == 0 else { fail("\(found.rejected) entries of \(templatesPath) are not drawings. Nothing was written.") }
        shipped = found
    }
    let earlier = readLearned(from: learnedPath)
    if let suspect = earlier.suspect { print(warning("\(learnedPath): \(suspect). What could be read of it is used.")) }

    var tally: [GlyphSet: [GlyphShape: GatheredDrawing]] = [.values: [:], .title: [:], .stats: [:]]
    var skipped = 0
    for path in folders {
        let run = (path as NSString).lastPathComponent
        func note(_ set: GlyphSet, _ character: String, _ shape: GlyphShape, _ place: GlyphPlace) {
            tally[set]![shape, default: GatheredDrawing(place: place)].names[character, default: 0] += 1
            tally[set]![shape]!.runs.insert(run)
        }
        let panel = collectPanelDrawings(from: path, note: note)
        let stats = collectStatsDrawings(from: path, note: note)
        guard (panel?.used ?? 0) + (stats?.used ?? 0) + (panel?.notFound ?? 0) > 0 else {
            skipped += 1
            print(paint("\(run)  nothing to use", .dim))
            continue
        }
        var parts: [String] = []
        if let panel, panel.used + panel.notFound > 0 {
            parts.append("\(panel.used) Wave Info screenshots (\(panel.notFound) with no panel found), \(panel.cells) values, \(panel.miscounted) miscounted")
        }
        if let stats, stats.used > 0 { parts.append("\(stats.used) STATS screenshots, \(stats.cells) counts, \(stats.miscounted) miscounted") }
        print("\(run)  " + parts.joined(separator: "; "))
    }

    var merged = GlyphTemplates()
    var before: [GlyphSet: Int] = [:], folded: [GlyphSet: Int] = [:], reports: [GlyphSet: GatherReport] = [:]
    struct Drawn: Hashable {
        let character: String
        let shape: GlyphShape
    }
    for set in GlyphSet.allCases {
        // What the file has, then what the learned file has that it does not, without the notes
        // on where it was learned: a drawing in the templates file carries none.
        var existing = shipped[set]
        var have = Set(existing.map { Drawn(character: $0.character, shape: $0.shape) })
        before[set] = existing.count
        for template in earlier.templates[set] where have.insert(Drawn(character: template.character, shape: template.shape)).inserted {
            existing.append(GlyphTemplate(character: template.character, shape: template.shape, samples: template.samples))
        }
        folded[set] = existing.count - before[set]!
        let result = gathered(tally[set]!, existing: existing, minimum: gatherMinimum(set))
        reports[set] = result.report
        merged[set] = (existing + result.added).sorted(by: templateOrder)
        // Nothing the file or the learned file had may be missing from what is written.
        let written = Set(merged[set].map { Drawn(character: $0.character, shape: $0.shape) })
        guard have.isSubset(of: written) else { fail("the gathered \(set.rawValue) set lost drawings it had. Nothing was written.") }
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(merged), let check = try? JSONDecoder().decode(GlyphTemplates.self, from: data), check.rejected == 0,
          GlyphSet.allCases.allSatisfy({ check[$0].count == merged[$0].count }) else { fail("could not encode the templates. Nothing was written.") }
    do { try data.write(to: URL(fileURLWithPath: templatesPath), options: .atomic) } catch { fail("could not write \(templatesPath): \(error.localizedDescription)") }

    func counts(_ byCharacter: [String: Int]) -> String {
        byCharacter.isEmpty ? "none" : byCharacter.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " ")
    }
    print("")
    print(paint("Read \(folders.count - skipped) run folders (\(skipped) had nothing to use).", .bold))
    for set in GlyphSet.allCases {
        let report = reports[set]!
        print(paint("\(set.rawValue): \(before[set]!) drawings, \(folded[set]!) from the learned file, \(report.addedCount) gathered: \(merged[set].count) now.", .bold))
        print("  seen in the runs: \(tally[set]!.count) drawings, \(report.known) already read")
        print("  added: " + counts(report.added))
        print("  left out, seen fewer than \(gatherMinimum(set)) times: " + counts(report.tooFew))
        print("  left out, given two characters: \(report.twoNames.count)")
        for line in report.twoNames.sorted() { print(paint("    \(line)", .dim)) }
        print("  left out, the templates read another character: \(report.disagreements.count)")
        for line in report.disagreements.sorted() { print(paint("    \(line)", .dim)) }
    }
    print("Wrote \(templatesPath). \(learnedPath) was not changed.")
}
