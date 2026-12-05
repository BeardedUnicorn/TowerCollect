// An upgrade's info pop-up, and the level it says.
//
// A tap on the name of a card in the upgrade panel opens it (probe of 2026-12-05 at 02:45): a box
// in the middle of the window with the upgrade's name (0.237 down), what it does in a line or two,
// and "Current Level" and "Max Level" with their figures at the right (0.475 and 0.510 down, the
// figures 0.62 across). Some upgrades have a second box under it, OTHER DETAILS, with a row for
// each bonus: "Bonus from Death Wave  ×1.96" under Health. It has no X and does not pause the game.
// A tap outside it closes it: above its top left, on the battlefield.
//
// The Current Level is the stat's level in the battle, the workshop's and the battle's together,
// as the game's export writes it (Critical Chance 79 in both, 2026-12-05). A card's price says
// the same only as nearly as prices are written: far into a battle neighbouring levels cost the
// same "$1.31M". So before buying a stat, the tool opens its info, takes the level from it, logs
// it, and closes it. The pop-up was once found open at the start of a battle, over the speed
// control: the set-up could not see the speed under it and ended the run. It is now known
// wherever the tool closes pop-ups, and read before it is closed.

import CoreGraphics
import Foundation

/// The name of the upgrade info pop-up among the known pop-ups.
let upgradeInfoPopUp = "Upgrade Info"

/// What an upgrade's info pop-up says.
struct UpgradeInfoRead: Equatable, Sendable {
    struct Detail: Equatable, Sendable {
        var label: String
        var value: String
    }
    /// The upgrade's name, as written at the top ("Health").
    var title: String?
    /// What it does: "Maximum Tower Health."
    var description: String?
    var level: Int?
    var maxLevel: Int?
    /// The OTHER DETAILS box's rows, as written: "Bonus from Death Wave", "x1.96".
    var details: [Detail] = []

    /// The pop-up's words: nil when its "Current Level" is not among them.
    init?(_ words: [Word]) {
        func text(_ word: Word) -> String { latin(word.text.trimmingCharacters(in: .whitespaces)) }
        func label(_ pattern: String) -> Word? {
            words.first { firstMatch(pattern, in: text($0)) != nil && abs($0.box.midX - 0.44) < 0.15 }
        }
        /// The whole number at the right of a label, on its line.
        func figure(right of: Word) -> Int? {
            words.filter { abs($0.box.midY - of.box.midY) < 0.012 && $0.box.midX > of.box.maxX && $0.box.midX < 0.8 }
                .sorted { $0.box.midX < $1.box.midX }
                .lazy.compactMap { firstMatch(#"^(\d[\d,]*)$"#, in: text($0)) }.first
                .flatMap { Int($0[1].replacingOccurrences(of: ",", with: "")) }
        }
        guard let current = label(#"^Current\s*Level$"#) else { return nil }
        level = figure(right: current)
        if let max = label(#"^Max\s*Level$"#), max.box.midY < current.box.midY { maxLevel = figure(right: max) }
        // The name: the highest word in the middle, between a sixth and a third of the window above
        // the Current Level (the line or two under it say what it does).
        let middle = words.filter { abs($0.box.midX - 0.5) < 0.06 }
        let name = middle.filter { $0.box.midY - current.box.midY > 0.15 && $0.box.midY - current.box.midY < 0.32 }.max { $0.box.midY < $1.box.midY }
        title = name.map(text)
        let top = name?.box.midY ?? current.box.midY + 0.2
        let lines = words.filter { abs($0.box.midX - 0.5) < 0.12 && $0.box.midY > current.box.midY + 0.04 && $0.box.midY < top - 0.03 }
            .sorted { $0.box.midY > $1.box.midY }.map(text)
        description = lines.isEmpty ? nil : lines.joined(separator: " ")
        // OTHER DETAILS: its rows run down from its heading, a label at the left and a figure at the
        // right of each, a line apart. The cards behind the pop-up show through the dim around it,
        // but none of their lines is a label with a figure inside the box's width: the rows end at
        // the first line that is not one.
        if let heading = words.first(where: { firstMatch(#"^OTHER\s*DETAILS$"#, in: text($0)) != nil && $0.box.midY < current.box.midY }) {
            let inBox = words.filter { $0.box.midY < heading.box.midY - 0.015 && $0.box.midX > 0.24 && $0.box.midX < 0.76 }
                .sorted { $0.box.midY > $1.box.midY }
            var rows: [[Word]] = []
            for word in inBox {
                if let last = rows.last?.first, abs(last.box.midY - word.box.midY) < 0.012 { rows[rows.count - 1].append(word) } else { rows.append([word]) }
            }
            var above = heading.box.midY
            for row in rows {
                guard above - row[0].box.midY < 0.075 else { break }
                let left = row.filter { $0.box.midX < 0.6 }.sorted { $0.box.minX < $1.box.minX }
                let right = row.filter { $0.box.midX >= 0.6 }.sorted { $0.box.minX < $1.box.minX }
                guard !left.isEmpty, !right.isEmpty else { break }
                details.append(Detail(label: left.map(text).joined(separator: " "), value: right.map(text).joined(separator: " ")))
                above = row[0].box.midY
            }
        }
    }

    init(title: String?, description: String? = nil, level: Int?, maxLevel: Int?, details: [Detail] = []) {
        self.title = title
        self.description = description
        self.level = level
        self.maxLevel = maxLevel
        self.details = details
    }

    /// What is recorded of it.
    var fields: [String: Any] {
        var fields: [String: Any] = [:]
        if let title = title { fields["title"] = title }
        if let level = level { fields["level"] = level }
        if let maxLevel = maxLevel { fields["maxLevel"] = maxLevel }
        if let description = description { fields["description"] = description }
        if !details.isEmpty { fields["details"] = details.map { ["label": $0.label, "value": $0.value] } }
        return fields
    }

    /// The log's words for it: "level 2009 of 6000 (Bonus from Death Wave x1.96)".
    var text: String {
        (level.map { "level \($0)" } ?? "level not read") + (maxLevel.map { " of \($0)" } ?? "")
            + (details.isEmpty ? "" : " (" + details.map { "\($0.label) \($0.value)" }.joined(separator: ", ") + ")")
    }
}

/// The upgrade an info pop-up's name is, among the table's: the name as the game writes it, or
/// one a letter or two off it (as `cardUpgrade` takes a card's). Nil when it is none, or two alike.
func upgradeNamed(_ title: String, in table: UpgradeTable) -> UpgradeInfo? {
    if let info = table.named(title) { return info }
    let read = upgradeNameKey(title)
    guard read.count >= 4 else { return nil }
    let near = table.upgrades.map { info in
        (info, min(editDistance(read, upgradeNameKey(info.name)), editDistance(read, upgradeNameKey(info.stat))))
    }.filter { $0.1 <= 2 }.sorted { $0.1 < $1.1 }
    guard let best = near.first, near.dropFirst().first?.1 != best.1 else { return nil }
    return best.0
}

/// An info pop-up the tool has read: logged (`upgradeInfo`, with the wave), the first of each
/// upgrade in a run kept as a picture, and its level taken into the battle's levels when its name
/// is the upgrade's. `expected` is the upgrade whose card was tapped; `why` says what opened it.
@discardableResult
func noteUpgradeInfo(_ seen: Look, _ read: UpgradeInfoRead, expected: UpgradeInfo? = nil, why: String) -> UpgradeInfo? {
    let table = driver.upgrades?.table
    let named = read.title.flatMap { title in table.flatMap { upgradeNamed(title, in: $0) } }
    // The card tapped and the pop-up that opened must agree, or the level is not the stat's.
    let upgrade = expected.map { expected in named?.key == expected.key ? expected : nil } ?? named
    var fields = read.fields
    fields["why"] = why
    if let wave = driver.wave { fields["wave"] = wave }
    if let upgrade = upgrade { fields["stat"] = upgrade.name }
    if let expected = expected, upgrade == nil { fields["expected"] = expected.name }
    let key = upgradeNameKey(read.title ?? "")
    if !driver.upgradeInfoKept.contains(key) {
        let file = "upgrade-info-\(captureStamp().name).png"
        if writePNG(seen.image, to: "\(outDir)/\(file)") {
            fields["file"] = file
            driver.upgradeInfoKept.insert(key)
        }
    }
    if let upgrade = upgrade, let level = read.level, let state = driver.upgrades {
        let counted = state.levels.level(upgrade.key)
        if counted != level { fields["counted"] = counted }
        state.levels.shown(upgrade.key, level: level)
    }
    recordEvent("upgradeInfo", fields)
    print(timePrefix(stamp()) + paint("ⓘ \(read.title ?? "an upgrade")" + (driver.wave.map { " at wave \($0)" } ?? "") + ": " + read.text, .cyan)
          + (fields["counted"].map { paint("  (counted \($0))", .dim) } ?? ""))
    return upgrade
}

/// Closes an info pop-up by a tap outside it, and gives the look after: nil when it stays.
func closeUpgradeInfo(_ seen: Look) -> Look? {
    var now = seen
    for _ in 0..<3 where !stopRequested {
        guard now.popUp?.popUp.name == upgradeInfoPopUp else { return now }
        guard let close = now.popUpClose else { return nil }
        tap(close, wait: 0.4)
        guard let after = look() else { continue }
        now = after
    }
    return now.popUp?.popUp.name == upgradeInfoPopUp ? nil : now
}

/// Before buying: opens the card's info by a tap on its name, reads it, logs it, and closes it.
/// The level it said, or nil (it did not open, or said none of this upgrade). `closed` is false
/// when the pop-up would not close: nothing more is to be tapped then.
func levelFromInfo(_ card: UpgradeCard, on seen: Look, _ info: UpgradeInfo) -> (level: Int?, closed: Bool) {
    guard let across = card.nameAcross, let down = card.nameDown else { return (nil, true) }
    tap(pointIn(seen.window, fx: across, fy: down), wait: 0.4)
    var opened: Look? = nil
    for attempt in 0..<3 where !stopRequested {
        if attempt > 0 { pause(0.25) }
        guard let now = look() else { continue }
        if now.popUp?.popUp.name == upgradeInfoPopUp { opened = now; break }
    }
    guard let shown = opened else { return (nil, true) }
    var level: Int? = nil
    if let read = UpgradeInfoRead(shown.words), noteUpgradeInfo(shown, read, expected: info, why: "before buying")?.key == info.key { level = read.level }
    return (level, closeUpgradeInfo(shown) != nil)
}
