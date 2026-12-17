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

import ApplicationServices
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
    /// The upgrade's name, as written at the top ("Health"). (Recorded as `name`: an event's
    /// `title` is the modal's, which every line has.)
    var title: String?
    /// What it does: "Maximum Tower Health."
    var description: String?
    var level: Int?
    var maxLevel: Int?
    /// The OTHER DETAILS box's rows, as written: "Bonus from Death Wave", "x1.96". A figure with a
    /// lookalike is put right ("x5,47", "xб.16" on 2026-12-06 were x5.47 and x6.16); one that is
    /// still no figure a card writes goes to `misread`, as read.
    var details: [Detail] = []
    var misread: [Detail] = []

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
        // OTHER DETAILS: a row for each figure at the right (0.70 across), its label at the left in
        // a line or two, the figure level with their middle: "Damage absorbed this / round
        // (Berserker Card)  14.49B", then "Bonus damage for / Berserker card (Maxed)  ×8.00" under
        // Damage (2026-12-05). The cards behind the pop-up show through the dim around it, but
        // their figures stand further right (0.78), and their words further than a line and a half
        // from any of the box's figures: the rows end at a gap wider than one.
        if let heading = words.first(where: { firstMatch(#"^OTHER\s*DETAILS$"#, in: text($0)) != nil && $0.box.midY < current.box.midY }) {
            let below = words.filter { $0.box.midY < heading.box.midY - 0.015 }
            var figures: [Word] = []
            for word in below.filter({ $0.box.midX >= 0.6 && $0.box.midX < 0.76 }).sorted(by: { $0.box.midY > $1.box.midY }) {
                guard (figures.last ?? heading).box.midY - word.box.midY < 0.1 else { break }
                figures.append(word)
            }
            var labels: [[Word]] = Array(repeating: [], count: figures.count)
            for word in below where word.box.midX > 0.24 && word.box.midX < 0.6 {
                let nearest = figures.indices.min { abs(figures[$0].box.midY - word.box.midY) < abs(figures[$1].box.midY - word.box.midY) }
                if let row = nearest, abs(figures[row].box.midY - word.box.midY) <= 0.035 { labels[row].append(word) }
            }
            for (figure, label) in zip(figures, labels) where !label.isEmpty {
                // Top line first, and left to right on a line.
                let ordered = label.sorted { abs($0.box.midY - $1.box.midY) < 0.008 ? $0.box.minX < $1.box.minX : $0.box.midY > $1.box.midY }
                let row = Detail(label: ordered.map(text).joined(separator: " "), value: mendCardFigure(text(figure)))
                if cardValue(row.value) != nil { details.append(row) } else { misread.append(Detail(label: row.label, value: text(figure))) }
            }
        }
    }

    init(title: String?, description: String? = nil, level: Int?, maxLevel: Int?, details: [Detail] = [], misread: [Detail] = []) {
        self.title = title
        self.description = description
        self.level = level
        self.maxLevel = maxLevel
        self.details = details
        self.misread = misread
    }

    /// What is recorded of it.
    var fields: [String: Any] {
        var fields: [String: Any] = [:]
        if let title = title { fields["name"] = title }
        if let level = level { fields["level"] = level }
        if let maxLevel = maxLevel { fields["maxLevel"] = maxLevel }
        if let description = description { fields["description"] = description }
        if !details.isEmpty { fields["details"] = details.map { ["label": $0.label, "value": $0.value] } }
        if !misread.isEmpty { fields["detailsMisread"] = misread.map { ["label": $0.label, "value": $0.value] } }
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
    let table = towerStatsTable()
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
        if keepPicture(seen.image, to: "\(outDir)/\(file)") {
            fields["file"] = file
            driver.upgradeInfoKept.insert(key)
        }
    }
    if let upgrade = upgrade, let level = read.level, let state = driver.upgrades {
        let counted = state.levels.level(upgrade.key)
        if counted != level { fields["counted"] = counted }
        if !state.levels.shown(upgrade.key, level: level, maxLevel: upgrade.maxLevel) { fields["levelRefused"] = true }
    }
    recordEvent("upgradeInfo", fields)
    // What the schedule goes by (`readScheduledInfo`).
    if let upgrade = upgrade {
        driver.infoReadThisVisit.insert(upgrade.name)
        if upgrade.name == "Health" { driver.healthInfoWave = driver.wave }
    }
    print(timePrefix(stamp()) + paint("ⓘ \(read.title ?? "an upgrade")" + (driver.wave.map { " at wave \($0)" } ?? "") + ": " + read.text, .cyan)
          + (fields["counted"].map { paint("  (counted \($0))", .dim) } ?? ""))
    return upgrade
}

/// Closes an info pop-up by a tap outside it, and gives the look after: nil when it stays.
///
/// `panelBefore` is the panel's heading strip as it was before the pop-up opened (its part of the
/// window and what it looked like). Given, the tap is followed by a watch of the frames for the
/// strip to look as it did, which is the pop-up gone, with no look made: the look this gives back
/// then has the picture and no words. Without it, or when the strip does not come back in time,
/// each tap is followed by a fixed wait and a look of the whole window, as before (about half a
/// second each, of a pause the game stands still for).
func closeUpgradeInfo(_ seen: Look, panelBefore: (region: CGRect, signature: RegionSignature)? = nil) -> Look? {
    var now = seen
    if let before = panelBefore, seen.popUp?.popUp.name == upgradeInfoPopUp, let close = seen.popUpClose {
        // Closed is the strip gone from how it looked with the pop-up up, nearer how it looked
        // before than that, and still for two frames. (It had to come back within 3 of how it
        // looked before the pop-up opened, and six times in fifteen it did not, on the run of
        // 2026-12-05 20:05: what it looked like then may have caught the list still settling.)
        let open = regionSignature(seen.image, region: before.region)
        var still = StillWatch(frames: 2)
        var closest = 99.0, tappedAgain = false
        let tappedAt = Date()
        tap(close, wait: 0, purpose: .close)
        let back = waitUntil("the info pop-up closed", deadline: 1.2, in: seen.window) { image in
            guard let now = regionSignature(image, region: before.region) else { return false }
            let toBefore = now.distance(to: before.signature) ?? 99, toOpen = open.flatMap { now.distance(to: $0) } ?? 99
            closest = min(closest, toBefore)
            // The tap not taken: the strip still as it was with the pop-up up, 0.4 s on.
            if !tappedAgain, toOpen <= 1.5, Date().timeIntervalSince(tappedAt) > 0.4 {
                tappedAgain = true
                tap(close, wait: 0, purpose: .close)
            }
            return still.saw(now) && toOpen > 3 && toBefore < toOpen
        }
        if let image = back { return Look(window: seen.window, image: image, words: []) }
        timings.add("upgrade: info pop-up closed, the careful way", 0)
        FileHandle.standardError.write(String(format: "info pop-up: not seen closed on the frames (the strip came within %.1f of how it was)\n", closest).data(using: .utf8)!)
        // A look before any tap again: the X is a point on the panel, and a second tap there with
        // the pop-up already gone would land on whatever card is under it.
        if let after = look() { now = after }
    }
    for _ in 0..<3 where !stopRequested {
        guard now.popUp?.popUp.name == upgradeInfoPopUp else { return now }
        guard let close = now.popUpClose else { return nil }
        tap(close, wait: 0.4, purpose: .close)
        guard let after = look() else { continue }
        now = after
    }
    return now.popUp?.popUp.name == upgradeInfoPopUp ? nil : now
}

/// Before buying: opens the card's info by a tap on its name, reads it, logs it, and closes it.
/// The level it said, or nil (it did not open, or said none of this upgrade). `closed` is false
/// when the pop-up would not close: nothing more is to be tapped then. `why` says what opened it
/// ("before buying", or "survey" for the schedule and --info-survey).
func levelFromInfo(_ card: UpgradeCard, on seen: Look, _ info: UpgradeInfo, why: String = "before buying") -> (level: Int?, closed: Bool) {
    let result = readInfo(card, on: seen, info, why: why)
    return (result.read?.level, result.closed)
}

/// What the info said, without its level where that was not taken into the levels: below the workshop's, or
/// above the most there are. A level that was taken is the stat's from then on, so any other was refused.
/// (With no levels kept there is nothing to hold it to.)
func levelTaken(_ read: UpgradeInfoRead, _ info: UpgradeInfo, levels: RunLevels?) -> UpgradeInfoRead {
    guard let level = read.level, let levels = levels, levels.level(info.key) != level else { return read }
    var read = read
    read.level = nil
    return read
}

/// Opens a card's info, reads it, logs it, and closes it: what it said (nil when it did not open,
/// or said none of this upgrade), and whether it closed.
func readInfo(_ card: UpgradeCard, on seen: Look, _ info: UpgradeInfo, why: String) -> (read: UpgradeInfoRead?, closed: Bool) {
    let clock = TimedScope("upgrade: info pop-up"); defer { clock.end() }
    guard let across = card.nameAcross, let down = card.nameDown else { return (nil, true) }
    // The pop-up dims the whole panel (and its OTHER DETAILS box, when it has one, covers part of
    // the heading): the heading strip changing and then holding still is the pop-up up. It was a
    // fixed 0.4 s and up to three looks of the whole window.
    // The heading's strip, less the window's edges.
    let heading = panelHeadingRegion(seen.upgradePanel).insetBy(dx: 0.1, dy: 0)
    let before = picture(of: seen.window).flatMap { regionSignature($0, region: heading) }
    tapUntilChanged(pointIn(seen.window, fx: across, fy: down), region: heading, label: "the info pop-up", deadline: 0.8, in: seen.window, purpose: .info)
    var opened: Look? = nil
    for attempt in 0..<2 where !stopRequested {
        if attempt > 0 { pause(0.25) }
        guard let now = look() else { continue }
        if now.popUp?.popUp.name == upgradeInfoPopUp { opened = now; break }
    }
    guard var shown = opened else { return (nil, true) }
    // A figure of OTHER DETAILS still no figure after its lookalikes are put right: one more look
    // while the pop-up is up (the game is paused), taken if it reads them all.
    if let read = UpgradeInfoRead(shown.words), !read.misread.isEmpty, !stopRequested, let again = look(),
       again.popUp?.popUp.name == upgradeInfoPopUp, let reread = UpgradeInfoRead(again.words), reread.misread.isEmpty, reread.title == read.title {
        shown = again
    }
    var said: UpgradeInfoRead? = nil
    if let read = UpgradeInfoRead(shown.words), noteUpgradeInfo(shown, read, expected: info, why: why)?.key == info.key {
        // A level it refused (`RunLevels.shown`) is a misread, and is not bought by: the price says it.
        let read = levelTaken(read, info, levels: driver.upgrades?.levels)
        said = read
        noteInfoLevel(card, info, level: read.level, tab: seen.upgradePanel.tab)
    }
    return (said, closeUpgradeInfo(shown, panelBefore: before.map { (heading, $0) }) != nil)
}

// MARK: - On a schedule

/// Health's info is read again once this many waves have gone by since it was last read: its
/// OTHER DETAILS has the Death Wave bonus, which grows through a battle.
let healthInfoEveryWaves = 50

/// Whether Health's info is due: never read this battle, or `healthInfoEveryWaves` waves ago.
func healthInfoDue(lastRead: Int?, wave: Int?) -> Bool {
    guard let last = lastRead else { return true }
    guard let wave = wave else { return false }
    return wave - last >= healthInfoEveryWaves || wave < last
}

/// The info pop-ups read on a schedule, inside a pause the tool makes anyway (a visit to the
/// panel, the set-up): Health when it is due (`healthInfoDue`), and Damage once a visit, unless a
/// buy has read them. Two at the most. Each is `upgradeInfo` with `why` "survey".
func readScheduledInfo() {
    guard options.stats, !stopRequested, let table = towerStatsTable() else { return }
    var wanted: [String] = []
    if healthInfoDue(lastRead: driver.healthInfoWave, wave: driver.wave), !driver.infoReadThisVisit.contains("Health") { wanted.append("Health") }
    if !driver.infoReadThisVisit.contains("Damage") { wanted.append("Damage") }
    for name in wanted.prefix(2) where !stopRequested {
        guard let info = table.named(name), let found = findCard(info, table: table) else { continue }
        if !readInfo(found.card, on: found.look, info, why: "survey").closed { break }
    }
}

// MARK: - --info-survey

/// --info-survey: pauses the battle on screen, opens every in-run upgrade's info pop-up tab by tab,
/// records each (`upgradeInfo`, `why` "survey", every picture kept), and prints which have OTHER
/// DETAILS rows and what they are. Then sets the speed back. Run once per game version: about a
/// second and a half a pop-up, 70 to 90 seconds in all. Taps the tabs, the list, the cards'
/// names and outside the pop-ups; never a price.
func surveyInfo() {
    guard AXIsProcessTrusted() else { fail("--info-survey clicks in the game, which needs Accessibility permission for the app this runs from.") }
    clickMode = options.foregroundClicks ? .screen : .background
    guard let table = towerStatsTable() else { fail("the in-run upgrade table (in-run-upgrades.json) is missing: run ./capture once, or pnpm upgrades.") }
    let paused = pauseForWork("info survey")
    let speedBefore = paused.closed.flatMap { speedInStrip($0)?.value }
    var details: [(name: String, labels: [String])] = []
    var notFound: [String] = []
    tabs: for tab in UpgradeTab.allCases where !stopRequested {
        print(paint(tab.heading, .bold))
        for info in table.tab(tab) where !stopRequested {
            guard let found = findCard(info, table: table) else { notFound.append(info.name); continue }
            let result = readInfo(found.card, on: found.look, info, why: "survey")
            if let read = result.read, !read.details.isEmpty { details.append((info.name, read.details.map(\.label))) }
            if !result.closed { print(warning("the pop-up would not close: the survey stops here.")); break tabs }
        }
    }
    if !stopRequested, AfterPause.step(pause: paused.pause) == .setSpeedAgain {
        _ = closeModalQuick()
        _ = setSpeedQuick(speedBefore ?? options.gameSpeed)
    }
    print("")
    print(paint("Upgrades with OTHER DETAILS:", .bold) + (details.isEmpty ? " none" : ""))
    for entry in details { print("  " + entry.name.padding(toLength: 24, withPad: " ", startingAt: 0) + entry.labels.joined(separator: "; ")) }
    if !notFound.isEmpty { print("Not found on their tab (locked, or not read): " + notFound.joined(separator: ", ")) }
    print("Recorded in \(eventsPath).")
}
