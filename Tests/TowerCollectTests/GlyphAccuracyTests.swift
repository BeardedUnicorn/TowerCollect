// Measures the stored drawings (glyph-templates.json, and the learned file beside it) against
// every saved screenshot of every run, and says how often the matcher is right, unsure or wrong.
//
// The screenshots are a player's own game and are not in the repository, so the test runs only
// when TOWER_FIXTURES_ROOT names the folder the runs' folders are in (or one run's folder):
//
//   TOWER_FIXTURES_ROOT=$PWD/out swift test -c release -Xswiftc -enable-testing --filter GlyphAccuracyTests
//
// TOWER_TEMPLATES names the templates file to measure (the learned file is looked for beside it).
// TOWER_ACCURACY_OUT names a folder for report.txt, disputed.csv, disputed.txt and panels.csv.
// TOWER_ACCURACY_SKIP leaves parts out: "stats" (the STATS screenshots, which the recogniser has
// to find the rows of, and so take longest) and "panels" (the whole-panel reading).
//
// Nothing is written to the runs' folders or to the templates.
//
// What a drawing "is" comes from the run's own readings, which the reader wrote: a drawing the
// templates read as its recorded character proves little when the template was cut from that very
// screenshot. So each drawing is also read with its own template taken away ("held out"), which
// is how a drawing the matcher has never met would fare; and every drawing the templates read,
// surely, as another character than the record gives is listed for a person to look at.
//
// The records are not all right: a run read by the recogniser's vote has a 3 written down as a 5
// now and then, and a Cyrillic letter for a Latin one. The same pixels cannot be two characters,
// so where one drawing was recorded under two, the records that most of its sightings outvote are
// counted as the record's mistakes ("outvoted"), not the matcher's. Only a drawing read surely as
// another character than most of its own sightings give fails the test.

import Foundation
import Testing
@testable import towercollect

private let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

/// One drawing at one kind of place in a value.
private struct Drawn: Hashable {
    let shape: GlyphShape
    let place: GlyphPlace
}

/// What the runs' readings call a drawing, how often, and in which runs.
private struct Sightings {
    var labels: [String: Int] = [:]
    var runs: Set<String> = []
}

/// Glyphs counted by how the matcher read them, each as often as the screenshots show it.
private struct Tally {
    var right = 0, wrong = 0, unsure = 0
    /// Read surely as the character most sightings of the same drawing give, where this record gave another.
    var outvoted = 0
    var total: Int { right + wrong + unsure + outvoted }
    mutating func add(_ match: GlyphMatch, label: String, count: Int, settled: String?) {
        if !match.sure { unsure += count } else if match.character == label { right += count } else if match.character == settled { outvoted += count } else { wrong += count }
    }
}

private func share(_ part: Int, of whole: Int) -> String {
    whole == 0 ? "-" : String(format: "%.3f%%", Double(part) * 100 / Double(whole))
}

/// A drawing as rows of # and ., cut to the rows it inks.
private func picture(_ shape: GlyphShape) -> [String] {
    let rows = (0..<shape.rows).map { row in String((0..<shape.width).map { shape.ink[row * shape.width + $0] != 0 ? "#" : "." }) }
    guard let first = rows.firstIndex(where: { $0.contains("#") }), let last = rows.lastIndex(where: { $0.contains("#") }) else { return [] }
    return Array(rows[first...last])
}

extension SharedStateTests {
@Suite struct GlyphAccuracyTests {
    @Test(.enabled(if: root != nil, "set TOWER_FIXTURES_ROOT to the folder of run folders"))
    func theDrawingsReadEveryScreenshotAsItWasRecorded() throws {
        let root = try #require(root)
        let manager = FileManager.default
        let skip = Set((ProcessInfo.processInfo.environment["TOWER_ACCURACY_SKIP"] ?? "").split(separator: ",").map(String.init))
        let out = ProcessInfo.processInfo.environment["TOWER_ACCURACY_OUT"]
        if let out { try manager.createDirectory(atPath: out, withIntermediateDirectories: true) }

        var report: [String] = []
        func say(_ line: String = "") {
            report.append(line)
            print(line)
        }

        let isRun = { (path: String) in ["readings.jsonl", "reread.jsonl", "stats.csv", "reread-stats.csv"].contains { manager.fileExists(atPath: "\(path)/\($0)") } }
        let folders = isRun(root) ? [root] : ((try? manager.contentsOfDirectory(atPath: root)) ?? []).sorted().map { "\(root)/\($0)" }.filter(isRun)
        try #require(!folders.isEmpty, "no run folders in \(root)")

        // The drawings under test: the templates file and the learned file beside it.
        let data = try #require(manager.contents(atPath: templatesPath), "\(templatesPath) is missing")
        let shipped = try JSONDecoder().decode(GlyphTemplates.self, from: data)
        let learnedFile = readLearned(from: learnedPath).templates
        say("Templates: \(templatesPath)")
        for set in GlyphSet.allCases { say("  \(set.rawValue): \(shipped[set].count) drawings, \(learnedFile[set].count) learned") }
        say("Runs: \(folders.count) under \(root)")
        say()

        // 1. Every glyph of every screenshot, by the character its run's reading gives it.
        var seen: [GlyphSet: [Drawn: Sightings]] = [.values: [:], .title: [:], .stats: [:]]
        var panels = FolderCount(), stats = FolderCount()
        for path in folders {
            let run = (path as NSString).lastPathComponent
            func note(_ set: GlyphSet, _ character: String, _ shape: GlyphShape, _ place: GlyphPlace) {
                let key = Drawn(shape: shape, place: place)
                seen[set]![key, default: Sightings()].labels[character, default: 0] += 1
                if seen[set]![key]!.runs.count < 4 { seen[set]![key]!.runs.insert(run) }
            }
            if let count = collectPanelDrawings(from: path, note: note) {
                panels.used += count.used; panels.notFound += count.notFound; panels.cells += count.cells; panels.miscounted += count.miscounted
            }
            if !skip.contains("stats"), let count = collectStatsDrawings(from: path, note: note) {
                stats.used += count.used; stats.cells += count.cells; stats.miscounted += count.miscounted
            }
            print("gathered \(run)")
        }
        say("Wave Info: \(panels.used) screenshots used, \(panels.notFound) with no panel found, \(panels.cells) values, \(panels.miscounted) not cut into as many glyphs as characters")
        say("STATS: \(stats.used) screenshots used, \(stats.cells) counts, \(stats.miscounted) not cut into as many glyphs as characters")
        say()

        // 2. Each distinct drawing read by the templates, and read again with itself held out.
        var disputedCsv = ["set,kind,place,recorded,times,matched,distance,margin,limit,width,rows,runs,picture"]
        var disputedArt: [String] = []
        var wrongWhenSure = 0
        for set in GlyphSet.allCases {
            let templates = shipped[set] + learnedFile[set]
            let index = indexed(templates)
            var full = Tally(), held = Tally()
            var byCharacter: [String: (full: Tally, held: Tally)] = [:]
            var confusion: [String: Int] = [:], heldConfusion: [String: Int] = [:]
            var twoNames = 0, inTemplates = 0
            var worstDistance: Float = 0, leastMargin: Float = .infinity
            let known = Set(templates.map { $0.shape })
            let drawings = seen[set]!.sorted { a, b in a.key.shape.ink.lexicographicallyPrecedes(b.key.shape.ink) }
            for (drawn, sightings) in drawings {
                let match = nearest(drawn.shape, in: index, at: drawn.place)
                var apart = match
                let key = drawn.shape.width * 1000 + drawn.shape.rows
                if known.contains(drawn.shape) {
                    inTemplates += 1
                    var without = index
                    without[key]?.removeAll { $0.shape == drawn.shape }
                    apart = nearest(drawn.shape, in: without, at: drawn.place)
                }
                if sightings.labels.count > 1 { twoNames += 1 }
                let settled = settledLabel(sightings.labels, least: 1)
                for (label, count) in sightings.labels {
                    full.add(match, label: label, count: count, settled: settled)
                    held.add(apart, label: label, count: count, settled: settled)
                    byCharacter[label, default: (Tally(), Tally())].full.add(match, label: label, count: count, settled: settled)
                    byCharacter[label]!.held.add(apart, label: label, count: count, settled: settled)
                    if match.sure, match.character == label {
                        worstDistance = max(worstDistance, match.distance)
                        leastMargin = min(leastMargin, match.margin)
                    }
                    func dispute(_ kind: String, _ found: GlyphMatch) {
                        let id = "\(set.rawValue)-\(disputedArt.count + 1)"
                        disputedCsv.append([set.rawValue, kind, drawn.place.rawValue, label, String(count), found.character, String(found.distance), String(found.margin),
                                            String(found.limit), String(drawn.shape.width), String(drawn.shape.rows), sightings.runs.sorted().joined(separator: " "), id].joined(separator: ","))
                        let theirs = found.template.map(picture) ?? []
                        let own = picture(drawn.shape)
                        var art = ["\(id)  \(kind)  recorded \"\(label)\" ×\(count)  matched \"\(found.character)\"  distance \(found.distance)  margin \(found.margin)  \(drawn.place.rawValue)  all labels \(sightings.labels)  runs \(sightings.runs.sorted())"]
                        for row in 0..<max(own.count, theirs.count) {
                            let left = row < own.count ? own[row] : String(repeating: " ", count: drawn.shape.width)
                            art.append("  \(left)    \(row < theirs.count ? theirs[row] : "")")
                        }
                        disputedArt.append(art.joined(separator: "\n"))
                    }
                    if match.sure, match.character != label {
                        confusion["\(label)→\(match.character)", default: 0] += count
                        dispute(match.character == settled ? "record-outvoted" : "templates", match)
                    } else if apart.sure, apart.character != label {
                        heldConfusion["\(label)→\(apart.character)", default: 0] += count
                        dispute(apart.character == settled ? "record-outvoted" : "held-out", apart)
                    }
                }
            }
            wrongWhenSure += full.wrong

            // 3. Each template against what the screenshots call its drawing.
            var labels: [GlyphShape: [String: Int]] = [:]
            for (drawn, sightings) in seen[set]! { for (label, count) in sightings.labels { labels[drawn.shape, default: [:]][label, default: 0] += count } }
            var confirmed = 0, contradicted: [String] = [], mixed = 0, unseen: [String: Int] = [:]
            for template in templates {
                guard let found = labels[template.shape] else { unseen[template.character, default: 0] += 1; continue }
                let own = found[template.character] ?? 0, others = found.values.reduce(0, +) - own
                if others == 0 { confirmed += 1 } else if own > others { mixed += 1 } else { contradicted.append("\"\(template.character)\" \(template.shape.width)x\(template.shape.rows) seen as \(found)") }
            }

            say("== \(set.rawValue) ==")
            say("  glyphs in the screenshots: \(full.total), in \(drawings.count) distinct drawings (\(inTemplates) of them are templates; \(twoNames) carry two characters in the records)")
            say("  read with the templates:    sure and as recorded \(full.right) (\(share(full.right, of: full.total))), unsure \(full.unsure) (\(share(full.unsure, of: full.total))), record outvoted \(full.outvoted), SURE AND NOT AS MOST SIGHTINGS \(full.wrong) (\(share(full.wrong, of: full.total)))")
            say("  own template held out:      sure and as recorded \(held.right) (\(share(held.right, of: held.total))), unsure \(held.unsure) (\(share(held.unsure, of: held.total))), record outvoted \(held.outvoted), SURE AND NOT AS MOST SIGHTINGS \(held.wrong) (\(share(held.wrong, of: held.total)))")
            say("  when sure and right: largest distance \(worstDistance), least margin \(leastMargin)")
            say("  taken for another character (recorded→matched ×glyphs): " + (confusion.isEmpty ? "none" : confusion.sorted { $0.value > $1.value }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")))
            say("  the same, own template held out: " + (heldConfusion.isEmpty ? "none" : heldConfusion.sorted { $0.value > $1.value }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")))
            say("  templates: \(templates.count); every sighting agrees \(confirmed), most sightings agree \(mixed), most sightings disagree \(contradicted.count), never seen in these screenshots \(unseen.values.reduce(0, +))")
            for line in contradicted.sorted() { say("    contradicted: \(line)") }
            if !unseen.isEmpty { say("    never seen: " + unseen.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " ")) }
            say("  by character (glyphs: right / unsure / wrong, outvoted records apart; held out: right / unsure / wrong):")
            for (character, tally) in byCharacter.sorted(by: { $0.key < $1.key }) {
                say("    \(character)  \(tally.full.total): \(tally.full.right) / \(tally.full.unsure) / \(tally.full.wrong);  held out: \(tally.held.right) / \(tally.held.unsure) / \(tally.held.wrong)")
            }
            say()
        }

        // 4. Whole panels, as a run reads them: cut, spelled, repaired and checked.
        var panelCsv = ["run,file,recordedBy,field,recorded,matched"]
        if !skip.contains("panels") {
            var read: [String: Int] = [:], complete: [String: Int] = [:], differing: [String: Int] = [:]
            for path in folders {
                guard let text = try? String(contentsOfFile: "\(path)/readings.jsonl", encoding: .utf8) else { continue }
                let run = (path as NSString).lastPathComponent
                // Each run, and each battle of a run, is read as a run reads it: carrying on from
                // nothing of the one before.
                var battle: Int? = nil
                readerMemory.forget()
                for line in text.split(whereSeparator: \.isNewline) { autoreleasepool {
                    guard let row = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], row["complete"] as? Bool == true,
                          let file = row["file"] as? String, let image = loadImage("\(path)/\((file as NSString).lastPathComponent)"),
                          let enemies = row["enemies"] as? [String: [String: String]] else { return }
                    if let rowBattle = row["battle"] as? Int, rowBattle != battle {
                        if battle != nil { readerMemory.forget() }
                        battle = rowBattle
                    }
                    let by = row["reader"] as? String ?? "vote"
                    read[by, default: 0] += 1
                    let reading = matchPanel(image)
                    rememberReading(reading)
                    guard reading.complete else { return }
                    complete[by, default: 0] += 1
                    var differences: [(String, String, String)] = []
                    func compare(_ field: String, _ recorded: Int?, _ matched: Int?) {
                        if recorded != matched { differences.append((field, recorded.map(String.init) ?? "", matched.map(String.init) ?? "")) }
                    }
                    compare("tier", row["tier"] as? Int, reading.tier)
                    compare("panelWave", row["panelWave"] as? Int, reading.panelWave)
                    compare("spawnRate", row["spawnRate"] as? Int, reading.spawnRate)
                    compare("attackSkips", row["attackSkips"] as? Int, reading.attackSkips)
                    compare("healthSkips", row["healthSkips"] as? Int, reading.healthSkips)
                    for name in enemyNames {
                        for (column, key) in columnNames.enumerated() {
                            let recorded = enemies[name]?[key] ?? "", matched = reading.enemies[name]?[column] ?? ""
                            if recorded != matched { differences.append(("\(name) \(key)", recorded, matched)) }
                        }
                    }
                    if !differences.isEmpty { differing[by, default: 0] += 1 }
                    for (field, recorded, matched) in differences { panelCsv.append([run, (file as NSString).lastPathComponent, by, field, recorded, matched].joined(separator: ",")) }
                } }
                print("read \(run)")
            }
            say("== whole panels (matchPanel against readings.jsonl, by the reader that recorded each) ==")
            for by in read.keys.sorted() {
                let all = read[by]!, done = complete[by] ?? 0, off = differing[by] ?? 0
                say("  recorded by \(by): \(all) screenshots, read completely \(done) (\(share(done, of: all))), of those NOT AS RECORDED \(off) (\(share(off, of: done)))")
            }
            say()
        }

        if let out {
            try report.joined(separator: "\n").write(toFile: "\(out)/report.txt", atomically: true, encoding: .utf8)
            try disputedCsv.joined(separator: "\n").write(toFile: "\(out)/disputed.csv", atomically: true, encoding: .utf8)
            try disputedArt.joined(separator: "\n\n").write(toFile: "\(out)/disputed.txt", atomically: true, encoding: .utf8)
            try panelCsv.joined(separator: "\n").write(toFile: "\(out)/panels.csv", atomically: true, encoding: .utf8)
        }
        #expect(panels.used + stats.used > 0, "no complete reading under \(root) has its screenshot")
        // A drawing the templates read surely as another character than most of its sightings
        // give is a wrong template, or a record wrong every time: each is listed for a person.
        #expect(wrongWhenSure == 0, "\(wrongWhenSure) glyphs were read surely as another character than most of their sightings give: see disputed.txt")
    }
}
}
