// What a finished run's own records say about how well it was read, and what can be put right
// in them without the pictures.
//
// Most of a run's pictures are not kept, so a figure misread cannot be read again. But a run
// carries witnesses to its own figures:
// - the forms the game writes a figure in (`FigureFormat`, `hudFigure`, `cardValue`);
// - a share: "3032 [1.4%]" is 3032 of the Total Enemies read, glyph by glyph, off the same
//   screenshot, and the game rounds the share to its last decimal;
// - the sweep of the whole list filmed with the screenshot, read almost wholly by glyph, a second
//   or so before it, and the sweep after that one;
// - the same figure a wave before and a wave after.
//
// `auditRun` holds every figure against these. It counts what fails, and where exactly one
// figure passes it says so. A mend is one of three kinds:
// - "certain": no digit is changed and there is one form the text can be (a baht sign for a B,
//   a bracket read twice, a time's "s" read as a 5);
// - "witnessed": a digit or a point is changed or put in, and a witness picks the figure. Text
//   alone is not enough for these: of 489 figures mended by rule that a sweep could be held
//   against (2026-12-07), 83 were wrong, because digits were misread too ("122R" was 1.32B);
// - "flag": nothing passes, or more than one figure does. Reported, not changed.
//
// A mend puts right the marks around a figure, its point and its suffix. It does not vouch for
// the digits as read: a share holds a count of thousands only to a few dozen either way. Made
// with the sweeps hidden and held against them afterwards, 129 mends of 136 were the sweeps'
// figure, and the 7 that were not had a digit misread as well ("1330 [1.270]" for 1336).
//
// Nothing here writes to a run: `Mend.swift` writes what this finds beside the run's own files,
// and FieldAccuracyTests counts it.

import Foundation

// MARK: - Figures as numbers

/// A stamp ("2026-12-06T20-10-08-146", with or without its milliseconds) as seconds.
func stampSeconds(_ stamp: String) -> Double? {
    let parts = stamp.split(whereSeparator: { $0 == "-" || $0 == "T" }).compactMap { Double($0) }
    guard parts.count >= 6 else { return nil }
    // Days from the civil date (Howard Hinnant's algorithm): no calendar, no time zone.
    var year = parts[0]
    let month = parts[1], day = parts[2]
    if month <= 2 { year -= 1 }
    let era = (year >= 0 ? year : year - 399) / 400
    let era0 = era.rounded(.towardZero)
    let yearOfEra = year - era0 * 400
    let dayOfYear = ((153 * (month + (month > 2 ? -3 : 9)) + 2) / 5).rounded(.down) + day - 1
    let dayOfEra = yearOfEra * 365 + (yearOfEra / 4).rounded(.down) - (yearOfEra / 100).rounded(.down) + dayOfYear
    let days = era0 * 146097 + dayOfEra - 719468
    return days * 86400 + parts[3] * 3600 + parts[4] * 60 + parts[5] + (parts.count > 6 ? parts[6] / 1000 : 0)
}

/// What a written figure can stand for: "9.66K" is 9650 to 9670, "45301" just that, "20m 43s"
/// its seconds, "3032 [1.4%]" its count. Nil for a text that is no form the list writes.
func figureRange(_ text: String) -> ClosedRange<Double>? {
    let compact = FigureFormat.compact(text)
    guard let format = FigureFormat.of(compact) else { return nil }
    var body = compact
    switch format {
    case .time:
        var seconds = 0.0, digits = ""
        for character in compact {
            if character.isNumber { digits.append(character); continue }
            let unit: Double = character == "d" ? 86400 : character == "h" ? 3600 : character == "m" ? 60 : 1
            seconds += (Double(digits) ?? 0) * unit
            digits = ""
        }
        return seconds...seconds
    case .share: body = String(compact[..<(compact.firstIndex(of: "[") ?? compact.endIndex)])
    case .cash: body = String(compact.dropFirst())
    default: break
    }
    guard let value = panelAmount(body) else { return nil }
    let unit = lastDigit(of: body)
    return (value - unit)...(value + unit)
}

/// A share's two parts: "9.66K [4.4%]" is ("9.66K", 4.4, to one decimal).
func shareParts(_ text: String) -> (count: String, share: Double, decimals: Int)? {
    guard let m = firstMatch(#"^(.+)\[(\d+)(?:\.(\d+))?%\]$"#, in: FigureFormat.compact(text), caseSensitive: true),
          let share = Double(m[3].isEmpty ? m[2] : "\(m[2]).\(m[3])") else { return nil }
    return (m[1], share, m[3].count)
}

/// Whether a count is the share of the total the game wrote beside it. The game rounds the share
/// to its last decimal: over 62,459 whole-number rows of 18 runs the share was within 0.05 of
/// count / total in all but 15, and those 15 were misread (2026-12-07).
func shareAgrees(count: String, share: Double, decimals: Int = 1, total: ClosedRange<Double>) -> Bool {
    guard total.lowerBound > 0, let value = panelAmount(count) else { return false }
    let unit = lastDigit(of: count)
    let low = 100 * (value - unit) / total.upperBound, high = 100 * (value + unit) / total.lowerBound
    let slack = 0.5 * pow(10, -Double(decimals)) + 1e-6
    return high >= share - slack && low <= share + slack
}

/// Whether a figure with a share in it agrees with the total. A figure with no share has nothing
/// to disagree with.
func shareHolds(_ text: String, total: ClosedRange<Double>) -> Bool {
    guard let parts = shareParts(text) else { return true }
    return shareAgrees(count: parts.count, share: parts.share, decimals: parts.decimals, total: total)
}

// MARK: - Mending a figure

/// Marks the recogniser leaves after a figure: a bracket read twice, the list's edge as a bar.
private let strayAfter = Set("]|.,:;'`’‘·•)}")

/// The letters the recogniser gives for the game's own, where only one reading is possible: the
/// baht sign and the Cyrillic letters for the suffixes (`latin`), and the lookalikes of digits.
private func plainLetters(_ text: String) -> String {
    let digits: [Character: Character] = ["З": "3", "з": "3", "Б": "6", "б": "6", "฿": "B"]
    return latin(String(text.map { digits[$0] ?? $0 }))
}

/// A figure put right where the text allows one reading and no digit is changed: the suffix's
/// lookalike ("5.73฿"), marks after the figure ("2787 [1.4%]]", "961.39M ."), and a time whose
/// "s" was read as a 5 ("6h 59m 445") or whose zero as an O ("Os"). Nil when the text is a
/// figure already, or is not one after this.
func mendFigureCertain(_ text: String) -> (text: String, rule: String)? {
    guard !isWrittenFigure(text) else { return nil }
    let compact = FigureFormat.compact(plainLetters(text))
    if FigureFormat.of(compact) != nil { return (FigureFormat.spaced(compact), "suffix-lookalike") }
    var trimmed = compact
    while let last = trimmed.last, strayAfter.contains(last) {
        trimmed.removeLast()
        if FigureFormat.of(trimmed) != nil, !hasLeadingZero(trimmed) { return (FigureFormat.spaced(trimmed), "stray-mark") }
    }
    // A time ends in its seconds, of one or two digits: a third that is a 5 is the "s".
    if let m = firstMatch(#"^((?:\d+[dhm])*)(\d{1,2})5$"#, in: compact, caseSensitive: true), !m[1].isEmpty, (Int(m[2]) ?? 60) < 60 {
        return (FigureFormat.spaced(m[1] + m[2] + "s"), "time-s-as-5")
    }
    if let m = firstMatch(#"^((?:\d+[dhm])*)[OoD]s$"#, in: compact, caseSensitive: true) {
        return (FigureFormat.spaced(m[1] + "0s"), "time-zero-as-O")
    }
    return nil
}

/// "005.55M": the game writes no figure with a zero before its first digit.
private func hasLeadingZero(_ compact: String) -> Bool { firstMatch(#"^\$?0\d"#, in: compact) != nil }

/// An amount's possible readings: itself, with its suffix's lookalike put right ("342R", "1.168"),
/// and with a point put back before its last two digits ("25102M", "208B").
private func amountSpellings(_ amount: String) -> [String] {
    var found = [amount]
    if let last = amount.last, "RPp".contains(last) { found.append(String(amount.dropLast()) + "B") }
    if let last = amount.last, last == "k" { found.append(String(amount.dropLast()) + "K") }
    // A third decimal is the suffix: the panel's rule (`repairNumber`), with the case left open.
    if let m = firstMatch(#"^(\$?\d+\.\d{2})([8059])$"#, in: amount) {
        for suffix in ["8": ["B"], "0": ["O", "Q", "q"], "5": ["s", "S"], "9": ["q"]][m[2]] ?? [] { found.append(m[1] + suffix) }
    }
    for spelling in found {
        guard let m = firstMatch(#"^(\$?)(\d+)(\d{2})([KMBTqQsSOND])$"#, in: spelling, caseSensitive: true) else { continue }
        found.append("\(m[1])\(m[2]).\(m[3])\(m[4])")
    }
    return found
}

/// Every spelling with one digit exchanged for a lookalike (`lookalikeDigits`). One, not the two
/// the panel's cells allow: a share pins a count to within a half of its last decimal, and of
/// "51945 [14.2%]" against 224,965 enemies both 31945 and 31943 pass.
func oneDigitExchanged(_ text: String) -> [String] {
    let characters = Array(text)
    var found: [String] = []
    for (index, character) in characters.enumerated() {
        for other in lookalikeDigits[character] ?? [] {
            var next = characters
            next[index] = other
            found.append(String(next))
        }
    }
    return found
}

/// Every figure a misread text could have been, as the list writes them. More than text alone
/// can choose between: a witness has to (`mendFigure`).
/// - the suffix's lookalikes and a lost point (`amountSpellings`);
/// - a share whose bracket came back as a bar or a 1 and whose "%" as "70" or "0"
///   ("1910.470]" for "19 [0.4%]", "51945 [14.20]");
/// - one digit exchanged for its lookalike (`oneDigitExchanged`), in the count.
///
/// `plain` are the readings that change no digit for another; `exchanged` those that do.
func figureCandidates(_ text: String) -> (plain: [String], exchanged: [String]) {
    var base = FigureFormat.compact(plainLetters(text))
    var bases = [base]
    // A letter where the form has a digit: "Sh 34m 8s", "29m 1/s", "I", "324U1 [14.2%]".
    let digits: [Character: Character] = ["Z": "2", "S": "5", "/": "7", "I": "1", "l": "1", "U": "0"]
    if base.contains(where: { digits[$0] != nil }) {
        // The suffix S is a letter in its own right: it is kept where it ends an amount.
        let characters = Array(base)
        let swapped = String(characters.enumerated().map { index, character -> Character in
            if character == "S", index == characters.count - 1 || characters[index + 1] == "[", index >= 3, characters[index - 3] == "." { return character }
            return digits[character] ?? character
        })
        base = swapped
        bases.append(swapped)
    }
    while let last = base.last, strayAfter.contains(last) { base.removeLast(); bases.append(base) }
    // A time: "Th 1m 35s" for 7h, "1d Oh 26m 42s" for 0h, and the "s" at its end as a 5 with either ("Th 33m 125").
    // (T and O are suffixes too, but no suffix stands before a unit.)
    let timed = Array(base)
    if timed.contains(where: { "dhm".contains($0) }) {
        var time = String(timed.enumerated().map { index, character -> Character in
            guard index + 1 < timed.count, "dhms".contains(timed[index + 1]) else { return character }
            return character == "T" ? "7" : character == "O" || character == "o" || character == "D" ? "0" : character
        })
        bases.append(time)
        if let m = firstMatch(#"^((?:\d+[dhm])+)(\d{1,2})5$"#, in: time, caseSensitive: true) { time = m[1] + m[2] + "s"; bases.append(time) }
    }
    var spellings: [String] = []
    for base in bases {
        spellings += amountSpellings(base)
        let characters = Array(base)
        for (index, character) in characters.enumerated() where "[|({lI1".contains(character) && index > 0 {
            let left = String(characters[..<index]), right = String(characters[(index + 1)...])
            guard let m = firstMatch(#"^(\d+\.\d)(?:%|70|/0|0|96)?[\]|)}]*$"#, in: right) else { continue }
            for amount in amountSpellings(left) { spellings.append("\(amount)[\(m[1])%]") }
        }
    }
    var plain: [String] = [], exchanged: [String] = []
    func formed(_ spelling: String) -> String? {
        FigureFormat.of(spelling) != nil && !hasLeadingZero(spelling) ? FigureFormat.spaced(spelling) : nil
    }
    for spelling in spellings { if let figure = formed(spelling), !plain.contains(figure) { plain.append(figure) } }
    for spelling in spellings {
        let bracket = spelling.firstIndex(of: "[") ?? spelling.endIndex
        for other in oneDigitExchanged(String(spelling[..<bracket])) {
            if let figure = formed(other + spelling[bracket...]), !plain.contains(figure), !exchanged.contains(figure) { exchanged.append(figure) }
        }
    }
    return (plain, exchanged)
}

/// What a figure can be held against.
struct FigureWitness {
    /// Total Enemies off the same screenshot, for a row that writes a share of it.
    var total: ClosedRange<Double>? = nil
    /// The same row as read just before and just after (the sweep filmed with the screenshot and
    /// the next one; or the sweeps or waves either side).
    var before: String? = nil
    var after: String? = nil
    /// Whether the reading before stands in for a figure nothing else settles: true for a row
    /// held against the sweep filmed with it, which shows the list a second earlier.
    var takeBefore = false
}

struct Mended: Equatable {
    var now: String
    var rule: String
    /// "certain" or "witnessed".
    var kind: String
}

/// The figure a text is mended to, when its witnesses settle one. Nil when the text stands as it
/// is, or nothing settles it (ask `figureSuspect` which).
func mendFigure(_ was: String, _ witness: FigureWitness = FigureWitness()) -> Mended? {
    // A row that writes a share writes one, or a bare "0".
    let holds = { (figure: String) -> Bool in
        guard let total = witness.total else { return true }
        return shareParts(figure) != nil ? shareHolds(figure, total: total) : FigureFormat.compact(figure) == "0"
    }
    let before = witness.before.flatMap { figureRange($0) }, after = witness.after.flatMap { figureRange($0) }
    // What the readings either side allow, when both are there.
    var between: ClosedRange<Double>? = nil
    if let before = before, let after = after { between = min(before.lowerBound, after.lowerBound)...max(before.upperBound, after.upperBound) }
    let within = { (figure: String) -> Bool in
        guard let between = between else { return true }
        return figureRange(figure).map { $0.upperBound >= between.lowerBound && $0.lowerBound <= between.upperBound } ?? false
    }
    let sweepStands = witness.takeBefore && before != nil && witness.before.map(holds) == true
    if isWrittenFigure(was) {
        if holds(was) {
            // Well formed and its share right, but nowhere near what the list showed a moment before
            // and a wave after ("7040" where both sweeps have 7.94B): the figure lost its point and suffix.
            guard sweepStands, let between = between, let here = figureRange(was), let seen = witness.before,
                  here.upperBound * 3 < between.lowerBound || here.lowerBound > between.upperBound * 3 else { return nil }
            return Mended(now: seen, rule: "sweep-witness", kind: "witnessed")
        }
        // Well formed, and wrong by its own share: one lookalike digit puts it right, or the sweep does.
        // A digit is exchanged only with the readings either side to hold it to as well: the share
        // alone made "0.11K [0.2%]" into 0.17K where both sweeps had 6.11K [6.2%].
        if between != nil, let parts = shareParts(was) {
            let tail = FigureFormat.compact(was).dropFirst(parts.count.count)
            let right = oneDigitExchanged(parts.count).map { FigureFormat.spaced($0 + tail) }.filter { isWrittenFigure($0) && holds($0) && within($0) }
            if right.count == 1 { return Mended(now: right[0], rule: "share-checksum", kind: "witnessed") }
        }
        return sweepStands ? witness.before.map { Mended(now: $0, rule: "sweep-witness", kind: "witnessed") } : nil
    }
    if let certain = mendFigureCertain(was), holds(certain.text), within(certain.text) { return Mended(now: certain.text, rule: certain.rule, kind: "certain") }
    let candidates = figureCandidates(was)
    if witness.total != nil || between != nil {
        // A reading that changes no digit, and that every witness there is allows.
        let rule = witness.total != nil ? "share-checksum" : "between-neighbours"
        let right = candidates.plain.filter { holds($0) && within($0) }
        if right.count == 1 { return Mended(now: right[0], rule: rule, kind: "witnessed") }
        // Failing any, one with a digit exchanged for its lookalike: only where a share pins it
        // and the readings either side allow it.
        if right.isEmpty, witness.total != nil, between != nil {
            let exchanged = candidates.exchanged.filter { shareParts($0) != nil && holds($0) && within($0) }
            if exchanged.count == 1 { return Mended(now: exchanged[0], rule: rule, kind: "witnessed") }
        }
    }
    if sweepStands, let seen = witness.before { return Mended(now: seen, rule: "sweep-witness", kind: "witnessed") }
    // The same figure before and after: what stood between them was that figure.
    if let seen = witness.before, let next = witness.after, before != nil, FigureFormat.compact(seen) == FigureFormat.compact(next) {
        return Mended(now: seen, rule: "neighbours-agree", kind: "witnessed")
    }
    return nil
}

/// Why a figure is suspect, if it is: no form the list writes, or a share its total contradicts.
func figureSuspect(_ text: String, total: ClosedRange<Double>? = nil) -> String? {
    if !isWrittenFigure(text) { return "no form the game writes" }
    guard let total = total else { return nil }
    if shareParts(text) == nil { return FigureFormat.compact(text) == "0" ? nil : "a count with no share beside it" }
    return shareHolds(text, total: total) ? nil : "its share is not its count over Total Enemies"
}

/// A figure of the strip beside the tile, as the game writes it there: whole ("119/s"), with two
/// decimals ("0.21/s"), or with two decimals and a suffix ("279.14M"). Never more than three
/// digits before the point, a suffix with no decimals, or a third decimal ("1.168" for 1.16B).
func isStripFigure(_ text: String, perSecond: Bool) -> Bool {
    var body = text
    if perSecond {
        guard text.hasSuffix("/s") else { return false }
        body = String(text.dropLast(2))
    }
    return firstMatch(#"^(0|[1-9]\d{0,2})(\.\d{2}[KMBTqQsSOND]?)?$"#, in: body, caseSensitive: true) != nil
}

// MARK: - A run's records

/// One thing found in a run: a figure mended (`now`), or one only flagged.
struct AuditFinding {
    /// "readings", "stats-sections" or "events": the file, without ".jsonl".
    var file: String
    /// The line in that file, from 0.
    var line: Int
    var family: String
    var battle: Int?
    var wave: Int?
    var at: String?
    /// Where in the line: "statsMore/Coins/Coins Earned", "towerStrip/damage".
    var path: String
    var was: String
    var now: String? = nil
    var rule: String
    /// "certain", "witnessed" or "flag".
    var kind: String
    var evidence: [String: String] = [:]

    var json: [String: Any] {
        var fields: [String: Any] = ["file": "\(file).jsonl", "line": line, "family": family, "path": path, "was": was, "rule": rule, "class": kind]
        if let battle = battle { fields["battle"] = battle }
        if let wave = wave { fields["wave"] = wave }
        if let at = at { fields["at"] = at }
        if let now = now { fields["now"] = now }
        if !evidence.isEmpty { fields["evidence"] = evidence }
        return fields
    }
}

/// How one family of fields fared.
struct AuditTally: Sendable {
    var fields = 0
    /// No form the game writes.
    var malformed = 0
    /// A name that is no row of the catalog.
    var unknownLabel = 0
    /// Well formed, and contradicted by a witness: its share, or the readings either side.
    var contradicted = 0
    var certain = 0
    var witnessed = 0
    var flagged = 0
    /// Fields a witness could be held against.
    var witnessedFields = 0

    var suspect: Int { malformed + unknownLabel + contradicted }

    mutating func add(_ other: AuditTally) {
        fields += other.fields; malformed += other.malformed; unknownLabel += other.unknownLabel; contradicted += other.contradicted
        certain += other.certain; witnessed += other.witnessed; flagged += other.flagged; witnessedFields += other.witnessedFields
    }
}

/// The families, in the order they are reported.
let auditFamilies = ["statsMore", "sweep", "sweepTime", "towerStrip", "cash", "towerStats", "upgradeInfo", "roundStats"]

struct RunAudit {
    var run: String
    var tallies: [String: AuditTally] = [:]
    var findings: [AuditFinding] = []
    /// The lines that change, by file and line number, as they are after mending.
    var mended: [String: [Int: [String: Any]]] = [:]
    /// Each file's lines as the run wrote them, and with their names folded (`foldReadingLine`).
    var original: [String: [String]] = [:]
    var lines: [String: [String]] = [:]
    /// Wave rows with a sweep filmed beside them to hold them against.
    var rowsWithSweep = 0, rows = 0
}

private func jsonObject(_ line: String) -> [String: Any]? {
    line.data(using: .utf8).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
}

private func fileLines(_ path: String) -> [String] {
    (textOfFile(path) ?? "").split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
}

/// Whether a name is one of its section's rows, as the catalog spells it. A row whose heading
/// was off the screenshot ("?/Orbs") is known when some section has it.
private func knownRow(_ key: String) -> (known: Bool, section: String?) {
    let (section, label) = statsKeyParts(key)
    if section == "?" {
        let places = StatsNames.places(of: label).filter { $0.row == label }
        return (!places.isEmpty, places.count == 1 ? places[0].section : nil)
    }
    return (StatsNames.rows(of: section).contains(label), section)
}

/// Holds one run's records against their witnesses. Nil when the folder is no run. `lines` are the
/// files' lines where they are in memory and not as they are written (Repair.swift).
func auditRun(_ folder: String, lines given: [String: [String]]? = nil) -> RunAudit? {
    var readings = given?["readings"] ?? fileLines("\(folder)/readings.jsonl"), sweepLines = given?["stats-sections"] ?? fileLines("\(folder)/stats-sections.jsonl")
    let events = given?["events"] ?? fileLines("\(folder)/events.jsonl")
    guard !readings.isEmpty || !sweepLines.isEmpty || !events.isEmpty else { return nil }
    var audit = RunAudit(run: (folder as NSString).lastPathComponent)
    audit.original = ["readings": readings, "stats-sections": sweepLines, "events": events]
    // Names first, as --fold-names folds them: a figure is held against the row of its own name.
    var names = NameTally()
    readings = readings.map { foldReadingLine($0, tally: &names) ?? $0 }
    sweepLines = sweepLines.map { foldSweepLine($0, tally: &names) ?? $0 }
    audit.lines = ["readings": readings, "stats-sections": sweepLines, "events": events]
    var ranges: [String: ClosedRange<Double>?] = [:]
    func range(_ text: String) -> ClosedRange<Double>? {
        if let known = ranges[text] { return known }
        let found = figureRange(text)
        ranges[text] = found
        return found
    }
    func count(_ family: String, _ change: (inout AuditTally) -> Void) { change(&audit.tallies[family, default: AuditTally()]) }
    func note(_ finding: AuditFinding) {
        audit.findings.append(finding)
        count(finding.family) { tally in
            switch finding.kind {
            case "certain": tally.certain += 1
            case "witnessed": tally.witnessed += 1
            default: tally.flagged += 1
            }
        }
    }

    // The sweeps, in the order they were made.
    struct Sweep { var line: Int; var at: Double; var stamp: String; var battle: Int; var wave: Int?; var sections: [String: [String: String]]; var object: [String: Any] }
    var sweeps: [Sweep] = []
    for (index, line) in sweepLines.enumerated() {
        // (A row the recogniser gave no figure for is written as null: it is left out, not the sweep.)
        guard let object = jsonObject(line), let read = object["sections"] as? [String: [String: Any]], let stamp = object["at"] as? String,
              let at = stampSeconds(stamp) else { continue }
        let sections = read.mapValues { rows in rows.compactMapValues { $0 as? String } }
        let wave = (object["title"] as? String).flatMap { firstMatch(#"Wave\s*(\d+)"#, in: $0) }.flatMap { Int($0[1]) }
        sweeps.append(Sweep(line: index, at: at, stamp: stamp, battle: object["battle"] as? Int ?? 1, wave: wave, sections: sections, object: object))
    }
    sweeps.sort { $0.at < $1.at }

    // 1. The sweeps' own figures, each between the sweeps either side of it in its battle.
    for (index, sweep) in sweeps.enumerated() {
        let before = index > 0 && sweeps[index - 1].battle == sweep.battle ? sweeps[index - 1] : nil
        let after = index + 1 < sweeps.count && sweeps[index + 1].battle == sweep.battle ? sweeps[index + 1] : nil
        var object = sweep.object, sections = sweep.sections, changed: [String: String] = [:]
        for (section, rows) in sweep.sections {
            for (label, value) in rows {
                let isTime = section == "Battle Report" && label.hasSuffix("Time")
                let family = isTime ? "sweepTime" : "sweep"
                let earlier = before?.sections[section]?[label], later = after?.sections[section]?[label]
                count(family) { $0.fields += 1; if earlier != nil, later != nil { $0.witnessedFields += 1 } }
                var finding = AuditFinding(file: "stats-sections", line: sweep.line, family: family, battle: sweep.battle, wave: sweep.wave, at: sweep.stamp,
                                           path: "sections/\(section)/\(label)", was: value, rule: "", kind: "flag")
                if let earlier = earlier { finding.evidence["before"] = earlier }
                if let later = later { finding.evidence["after"] = later }
                if !isWrittenFigure(value) {
                    // "NaN" is the game's own text for a rate with nothing under it yet.
                    if value == "NaN" { continue }
                    count(family) { $0.malformed += 1 }
                    if let mend = mendFigure(value, FigureWitness(before: earlier, after: later)) {
                        finding.now = mend.now; finding.rule = mend.rule; finding.kind = mend.kind
                        sections[section]?[label] = mend.now
                        changed["\(section)/\(label)"] = value
                    } else {
                        finding.rule = "no form the game writes"
                    }
                    note(finding)
                } else if let here = range(value), let low = earlier.flatMap(range), let high = later.flatMap(range) {
                    // Far from both neighbours, which agree with each other.
                    let near = { (a: Double, b: Double) in max(a, b) <= max(1.25 * min(a, b), min(a, b) + 10) }
                    let far = { (a: Double, b: Double) in max(a, b) > 3 * min(a, b) + 10 }
                    guard near(low.lowerBound, high.upperBound), far(here.lowerBound, low.lowerBound), far(here.upperBound, high.upperBound) else { continue }
                    count(family) { $0.contradicted += 1 }
                    finding.rule = "far from the sweeps before and after, which agree"
                    note(finding)
                }
            }
        }
        if !changed.isEmpty {
            object["sections"] = sections
            object["sectionsMended"] = changed
            audit.mended["stats-sections", default: [:]][sweep.line] = object
        }
    }

    // 2. The wave rows.
    struct Strip { var line: Int; var battle: Int; var text: String }
    var strips: [String: [Strip]] = ["damage": [], "regen": []]
    var rowObjects: [Int: [String: Any]] = [:]
    for (index, line) in readings.enumerated() {
        guard let object = jsonObject(line) else { continue }
        audit.rows += 1
        let battle = object["battle"] as? Int ?? 1, wave = object["panelWave"] as? Int
        var row = object, rowChanged = false
        if let strip = object["towerStrip"] as? [String: Any] {
            for name in ["damage", "regen"] { if let text = strip[name] as? String { strips[name]?.append(Strip(line: index, battle: battle, text: text)) } }
        }
        if let more = object["statsMore"] as? [String: String] {
            let stamp = object["statsCapturedAt"] as? String
            let total = (object["stats"] as? [String: String])?["Total Enemies"].flatMap(range)
            // The sweep filmed with this screenshot: the last one begun in the four seconds before it
            // (two seconds before, on 12,891 of 15,195 rows of 18 runs).
            var filmed: Int? = nil
            if let taken = stamp.flatMap(stampSeconds) {
                var low = 0, high = sweeps.count
                while low < high { let middle = (low + high) / 2; if sweeps[middle].at <= taken + 1 { low = middle + 1 } else { high = middle } }
                // (By its time alone: on the run of 2026-12-05 23:51 the sweeps' own count of the
                // battles stood at 1 through 2,234 rows of battle 2.)
                if low > 0, sweeps[low - 1].at >= taken - 4 { filmed = low - 1 }
            }
            if filmed != nil { audit.rowsWithSweep += 1 }
            let next = filmed.flatMap { $0 + 1 < sweeps.count && sweeps[$0 + 1].battle == sweeps[$0].battle ? $0 + 1 : nil }
            var rows = more, aside = object["statsMoreAside"] as? [String: String] ?? [:], changed: [String: String] = [:]
            for (key, value) in more {
                let (known, section) = knownRow(key)
                let label = statsKeyParts(key).label
                let earlier = filmed.flatMap { index in section.flatMap { sweeps[index].sections[$0]?[label] } }
                let later = next.flatMap { index in section.flatMap { sweeps[index].sections[$0]?[label] } }
                let share = section == shareSection ? total : nil
                count("statsMore") { $0.fields += 1; if earlier != nil || share != nil { $0.witnessedFields += 1 } }
                var finding = AuditFinding(file: "readings", line: index, family: "statsMore", battle: battle, wave: wave, at: stamp,
                                           path: "statsMore/\(key)", was: value, rule: "", kind: "flag")
                if let earlier = earlier { finding.evidence["sweepBefore"] = earlier }
                if let later = later { finding.evidence["sweepAfter"] = later }
                if share != nil, let total = (object["stats"] as? [String: String])?["Total Enemies"] { finding.evidence["totalEnemies"] = total }
                guard known else {
                    // A row cut by the list's edge: its name is no row's, and its figure is as cut.
                    count("statsMore") { $0.unknownLabel += 1; if !isWrittenFigure(value) { $0.malformed += 1 } }
                    finding.rule = "unknown-label"
                    rows[key] = nil
                    aside[key] = value
                    rowChanged = true
                    note(finding)
                    continue
                }
                if value == "NaN" { continue }
                let suspect = figureSuspect(value, total: share)
                if suspect != nil { count("statsMore") { if isWrittenFigure(value) { $0.contradicted += 1 } else { $0.malformed += 1 } } }
                if let mend = mendFigure(value, FigureWitness(total: share, before: earlier, after: later, takeBefore: true)) {
                    finding.now = mend.now; finding.rule = mend.rule; finding.kind = mend.kind
                    rows[key] = mend.now
                    changed[key] = value
                    rowChanged = true
                    note(finding)
                } else if let suspect = suspect {
                    finding.rule = suspect
                    note(finding)
                } else if let here = range(value), let low = earlier.flatMap(range), let high = later.flatMap(range) {
                    // Well formed, and outside what the list showed a second before and a wave after.
                    let floor = min(low.lowerBound, high.lowerBound), ceiling = max(low.upperBound, high.upperBound)
                    let slack = max(2, 0.05 * ceiling)
                    guard here.upperBound < floor - slack || here.lowerBound > ceiling + slack else { continue }
                    count("statsMore") { $0.contradicted += 1 }
                    finding.rule = "outside the sweeps before and after"
                    note(finding)
                }
            }
            if rowChanged {
                row["statsMore"] = rows
                if !aside.isEmpty { row["statsMoreAside"] = aside }
                if !changed.isEmpty { row["statsMoreMended"] = changed }
            }
        }
        if rowChanged { rowObjects[index] = row }
    }

    // 3. The strip beside the tile: a figure between two waves that agree with each other.
    for name in ["damage", "regen"] {
        let all = strips[name] ?? []
        for (index, strip) in all.enumerated() {
            count("towerStrip") { $0.fields += 1 }
            let formed = isStripFigure(strip.text, perSecond: name == "regen")
            let before = index > 0 && all[index - 1].battle == strip.battle ? all[index - 1].text : nil
            let after = index + 1 < all.count && all[index + 1].battle == strip.battle ? all[index + 1].text : nil
            // Not where the waves beyond those two have this one's figure: misread at every other wave, the
            // good ones between would each be put wrong (waves 899 to 903 of 2026-12-11 18:27, "111.13M" and "111.13").
            let beyond = index > 1 && index + 2 < all.count && all[index - 2].text == strip.text && all[index + 2].text == strip.text
            let agreed = before != nil && before == after && before != strip.text && !beyond ? before : nil
            if before != nil, after != nil { count("towerStrip") { $0.witnessedFields += 1 } }
            guard !formed || agreed != nil else { continue }
            var finding = AuditFinding(file: "readings", line: strip.line, family: "towerStrip", battle: strip.battle, wave: nil, at: nil,
                                       path: "towerStrip/\(name)", was: strip.text, rule: "", kind: "flag")
            if let before = before { finding.evidence["before"] = before }
            if let after = after { finding.evidence["after"] = after }
            let object = rowObjects[strip.line] ?? jsonObject(readings[strip.line]) ?? [:]
            finding.wave = object["panelWave"] as? Int
            finding.at = (object["towerStrip"] as? [String: Any])?["capturedAt"] as? String
            if let agreed = agreed {
                let apart = StatsNames.editDistance(Array(strip.text), Array(agreed))
                let far = { () -> Bool in
                    guard let here = panelAmount(strip.text.replacingOccurrences(of: "/s", with: "")), let there = panelAmount(agreed.replacingOccurrences(of: "/s", with: "")) else { return true }
                    return max(here, there) > 3 * min(here, there)
                }()
                // A wave's figure that is its neighbours' but for a character, or nowhere near them.
                guard !formed || apart <= 1 || far else { continue }
                count("towerStrip") { if formed { $0.contradicted += 1 } else { $0.malformed += 1 } }
                if !formed || apart <= 1 {
                    finding.now = agreed; finding.rule = "neighbours-agree"; finding.kind = "witnessed"
                    var row = object, fields = object["towerStrip"] as? [String: Any] ?? [:]
                    fields[name] = agreed
                    if let value = panelAmount(agreed.replacingOccurrences(of: "/s", with: "")) { fields["\(name)Value"] = value }
                    var mended = fields["mended"] as? [String: String] ?? [:]
                    mended[name] = strip.text
                    fields["mended"] = mended
                    row["towerStrip"] = fields
                    rowObjects[strip.line] = row
                } else {
                    finding.rule = "far from the waves before and after, which agree"
                }
            } else {
                count("towerStrip") { $0.malformed += 1 }
                finding.rule = "no form the game writes"
                // The strip writes two decimals: a third that is an 8 is the B ("3.088", wave after wave).
                let body = name == "regen" ? String(strip.text.dropLast(2)) : strip.text
                if let m = firstMatch(#"^(\d{1,3}\.\d{2})8$"#, in: body), name == "damage" || strip.text.hasSuffix("/s") {
                    let mended = m[1] + "B" + (name == "regen" ? "/s" : "")
                    finding.now = mended; finding.rule = "suffix-as-digit"; finding.kind = "certain"
                    var row = object, fields = object["towerStrip"] as? [String: Any] ?? [:]
                    fields[name] = mended
                    if let value = panelAmount(m[1] + "B") { fields["\(name)Value"] = value }
                    var was = fields["mended"] as? [String: String] ?? [:]
                    was[name] = strip.text
                    fields["mended"] = was
                    row["towerStrip"] = fields
                    rowObjects[strip.line] = row
                }
            }
            note(finding)
        }
    }
    if !rowObjects.isEmpty { audit.mended["readings"] = rowObjects }

    // 4. The cash and the coins: what the capture itself set aside.
    let cash = fileLines("\(folder)/cash.csv").dropFirst()
    if !cash.isEmpty {
        var tally = AuditTally()
        tally.fields = cash.count * 2
        for line in cash {
            // The last column, quoted when it has a comma: why a figure was set aside.
            let why = line.hasSuffix("\"") ? String(line.split(separator: "\"").last ?? "") : String(line.split(separator: ",", omittingEmptySubsequences: false).last ?? "")
            for part in why.split(separator: ";") where !part.contains("the first reading") && !part.trimmingCharacters(in: .whitespaces).isEmpty { tally.contradicted += 1; tally.flagged += 1 }
        }
        audit.tallies["cash"] = tally
    }

    // 5. The events: the cards' figures, the info pop-ups, ROUND STATS.
    var cards: [String: [(line: Int, battle: Int, value: String, number: Double?, at: String?)]] = [:]
    var eventObjects: [Int: [String: Any]] = [:]
    for (index, line) in events.enumerated() {
        guard line.contains("\"towerStats\"") || line.contains("\"upgradeInfo\"") || line.contains("\"roundStats\""), let object = jsonObject(line), let kind = object["kind"] as? String else { continue }
        let battle = object["battle"] as? Int ?? 1, at = object["at"] as? String, wave = object["wave"] as? Int
        switch kind {
        case "towerStats":
            for (stat, fields) in object["stats"] as? [String: [String: Any]] ?? [:] {
                guard let value = fields["value"] as? String else { continue }
                cards[stat, default: []].append((index, battle, value, fields["number"] as? Double, fields["at"] as? String))
            }
        case "upgradeInfo":
            count("upgradeInfo") { $0.fields += 1 + ((object["details"] as? [[String: Any]])?.count ?? 0) }
            if let level = object["level"] as? Int, let most = object["maxLevel"] as? Int, level > most {
                count("upgradeInfo") { $0.contradicted += 1 }
                note(AuditFinding(file: "events", line: index, family: "upgradeInfo", battle: battle, wave: wave, at: at, path: "level", was: String(level),
                                  rule: "above the stat's Max Level", kind: "flag", evidence: ["maxLevel": String(most), "stat": object["stat"] as? String ?? ""]))
            }
            for (label, value) in object["detailsMisread"] as? [String: String] ?? [:] {
                count("upgradeInfo") { $0.malformed += 1 }
                note(AuditFinding(file: "events", line: index, family: "upgradeInfo", battle: battle, wave: wave, at: at, path: "detailsMisread/\(label)", was: value,
                                  rule: "no form the game writes", kind: "flag"))
            }
        case "roundStats":
            let rows = (object["sections"] as? [String: [String: Any]])?.values.reduce(0) { $0 + $1.count } ?? object["rows"] as? Int ?? 0
            count("roundStats") { $0.fields += rows }
            for (key, value) in object["misread"] as? [String: String] ?? [:] {
                count("roundStats") { $0.malformed += 1 }
                note(AuditFinding(file: "events", line: index, family: "roundStats", battle: battle, wave: wave, at: at, path: "misread/\(key)", was: value,
                                  rule: "a suffix read as a digit, and no glyph to spell it", kind: "flag"))
            }
        default: break
        }
    }
    for (stat, sightings) in cards {
        for (index, sighting) in sightings.enumerated() {
            count("towerStats") { $0.fields += 1 }
            guard sighting.number == nil else { continue }
            count("towerStats") { $0.malformed += 1 }
            var finding = AuditFinding(file: "events", line: sighting.line, family: "towerStats", battle: sighting.battle, wave: nil, at: sighting.at,
                                       path: "stats/\(stat)/value", was: sighting.value, rule: "no form the game writes", kind: "flag")
            let neighbours = [index - 1, index + 1].filter { sightings.indices.contains($0) && sightings[$0].battle == sighting.battle && sightings[$0].number != nil }.map { sightings[$0] }
            for (name, neighbour) in zip(["before", "after"], neighbours) { finding.evidence[name] = neighbour.value }
            var mend: (text: String, value: CardValue, rule: String, kind: String)? = nil
            if let value = cardValue(sighting.value) {
                // The reader of the day could not parse it; today's can ("78.11฿", "5.55 sec").
                mend = (mendCardFigure(sighting.value), value, "todays-parser", "certain")
            } else if neighbours.count == 2, let low = neighbours.map({ $0.number! }).min(), let high = neighbours.map({ $0.number! }).max() {
                // A point lost or read as a space ("69 50m", "Z. .45"): the spelling that lies
                // between the same card before and after.
                let bare = mendCardFigure(sighting.value)
                let spellings = Set([bare.replacingOccurrences(of: " ", with: ""), bare.replacingOccurrences(of: " ", with: "."),
                                     bare.replacingOccurrences(of: #"[\s.]+"#, with: ".", options: .regularExpression)])
                let within = spellings.compactMap { spelling in cardValue(spelling).map { (spelling, $0) } }.filter { $0.1.number >= low * 0.999 && $0.1.number <= high * 1.001 }
                if Set(within.map { $0.1.number }).count == 1, let only = within.first { mend = (only.0, only.1, "between-neighbours", "witnessed") }
            }
            if let mend = mend {
                finding.now = mend.text; finding.rule = mend.rule; finding.kind = mend.kind
                var object = eventObjects[sighting.line] ?? jsonObject(events[sighting.line]) ?? [:]
                var stats = object["stats"] as? [String: [String: Any]] ?? [:]
                stats[stat]?["value"] = mend.text
                stats[stat]?["number"] = mend.value.number
                stats[stat]?["unit"] = mend.value.unit
                stats[stat]?["mendedFrom"] = sighting.value
                object["stats"] = stats
                eventObjects[sighting.line] = object
            }
            note(finding)
        }
    }
    if !eventObjects.isEmpty { audit.mended["events"] = eventObjects }
    return audit
}

/// The run folders under a path: the path itself when it is one.
func runFolders(under path: String) -> [String] {
    let manager = FileManager.default
    let isRun = { (folder: String) in manager.fileExists(atPath: "\(folder)/readings.jsonl") || manager.fileExists(atPath: "\(folder)/stats-sections.jsonl") }
    if isRun(path) { return [path] }
    return ((try? manager.contentsOfDirectory(atPath: path)) ?? []).sorted().map { "\(path)/\($0)" }.filter(isRun)
}

/// One line a family: how many fields, how many suspect, and what became of them.
func auditTable(_ tallies: [String: AuditTally]) -> [String] {
    func cell(_ text: String, _ width: Int) -> String { String(repeating: " ", count: max(0, width - text.count)) + text }
    var lines = ["family        " + ["fields", "malformed", "unknown", "contradicted", "suspect", "rate", "certain", "witnessed", "flagged"].map { cell($0, 13) }.joined()]
    for family in auditFamilies {
        guard let tally = tallies[family] else { continue }
        let rate = tally.fields == 0 ? "-" : String(format: "%.3f%%", 100 * Double(tally.suspect) / Double(tally.fields))
        lines.append(family.padding(toLength: 14, withPad: " ", startingAt: 0)
            + [String(tally.fields), String(tally.malformed), String(tally.unknownLabel), String(tally.contradicted), String(tally.suspect), rate,
               String(tally.certain), String(tally.witnessed), String(tally.flagged)].map { cell($0, 13) }.joined())
    }
    return lines
}
