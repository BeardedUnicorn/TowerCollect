// --gems: when a free gem is due, and the look at the battle screen that claims it.

import CoreGraphics
import Foundation

// MARK: - Gems
//
// The game gives two free gems during a battle, and the modal the driver keeps open covers both:
// - the ad gem: a CLAIM button at the left edge. With the No Ads purchase a click claims it.
// - the floating gem: a block that moves around the tower and is tapped.
// So the driver has to close the modal to see either, which costs seconds of readings. It does
// that only when one is due by the game's own rules, and says what each look cost.
//
// The figures are the game's, from the wiki's "Gems" page (read 2026-12-01) and the SDK's
// knowledge of `currency.gem` (src/knowledge/compartments/economy.ts): none is measured here.
// No source says how long either gem stays on screen. The pictures of 2026-12-01 show the
// floating gem still circling more than a minute on, and one already there at wave 14 of a
// battle just begun: it waits. So each is looked for at the first chance, and after that by the
// rules. How the floating gem is found is in FloatingGem.swift.

struct GemRules: Sendable {
    /// "A new one becomes available roughly every 10 minutes of play."
    var adGemSeconds = 600.0
    var adGemsPerClaim = 6
    var adClaimsPerDay = 60
    /// The Vault's Ad Gems Stacking lets up to five build up, each claimed by its own click.
    var adStackMost = 5
    var floatingGems = 2
    var floatingPerRun = 10
    /// "The first block of a run can appear from wave 10 if at least 11 minutes have passed
    /// since you last tapped one."
    var floatingFirstWave = 10
    var floatingFirstSeconds = 660.0
    /// "After that, a new block needs at least 30 minutes and 400 waves since the last one."
    var floatingGapSeconds = 1800.0
    var floatingGapWaves = 400
    /// Not the game's: how long a floating gem seen in a picture, and then not found when the
    /// modal was closed for it, is not acted on again (`GemWatch.sight`).
    var falseSightingQuiet = 120.0
}

/// What the driver knows of the gems it has taken, and from that when to look again.
struct GemWatch: Sendable {
    var rules = GemRules()
    private(set) var claims: (day: String, count: Int)? = nil
    private(set) var lastClaimAt: Date? = nil
    private(set) var lastLookAt: Date? = nil
    /// Looks in a row that found no button.
    private(set) var misses = 0
    private(set) var floatingTaken = 0
    private(set) var lastFloating: (at: Date, wave: Int)? = nil
    private(set) var lastFloatingLookAt: Date? = nil
    private(set) var floatingMisses = 0
    /// Whether the next floating gem is its battle's first, which has its own rule.
    private(set) var firstOfRun = true
    /// What pictures taken for something else saw with the modal out of the way (the health
    /// look, which clicks nothing but the X and the tile): the loop's next look takes it.
    private(set) var sighted: (ad: Bool, floating: Bool, at: Date)? = nil
    /// A floating gem seen and then not found is a picture the finder got wrong: what it sees is
    /// not acted on again before this.
    private(set) var ignoreFloatingSightingsUntil: Date? = nil

    /// The day the daily limit counts by: it starts again at 00:00 UTC.
    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    func claimsToday(_ now: Date) -> Int { claims.map { $0.day == Self.day(now) ? $0.count : 0 } ?? 0 }

    /// Whether to look for the ad gem's button now. The first look is made straight away: when
    /// the last claim was is not known. After a claim the next is ten minutes on. A look that
    /// found nothing is made again after a minute, then two, four, eight, and ten from then on
    /// (the day's limit may have been reached by hand, which the script cannot see).
    func adGemDue(at now: Date) -> Bool {
        guard claimsToday(now) < rules.adClaimsPerDay else { return false }
        guard let looked = lastLookAt else { return true }
        if misses > 0 { return now.timeIntervalSince(looked) >= min(rules.adGemSeconds, 60 * pow(2, Double(misses - 1))) }
        return now.timeIntervalSince(lastClaimAt ?? looked) >= rules.adGemSeconds
    }

    /// When the next look for the ad gem's button falls due, by the same rule: now when one is
    /// due already, nil when the day's claims are used up.
    func adGemNext(after now: Date) -> Date? {
        guard claimsToday(now) < rules.adClaimsPerDay else { return nil }
        guard let looked = lastLookAt else { return now }
        if misses > 0 { return looked.addingTimeInterval(min(rules.adGemSeconds, 60 * pow(2, Double(misses - 1)))) }
        return (lastClaimAt ?? looked).addingTimeInterval(rules.adGemSeconds)
    }

    /// Whether to look for a floating gem now. Never before wave 10, nor after the run's ten. The
    /// first look is made straight away (one may be waiting). After a tap the next is by the
    /// game's rule: a battle's first, eleven minutes after the last tap; any other, thirty
    /// minutes and four hundred waves after it. A look that found none is made again as the ad
    /// gem's is: after a minute, then two, four, eight, and ten.
    func floatingGemDue(at now: Date, wave: Int) -> Bool {
        guard floatingTaken < rules.floatingPerRun, wave >= rules.floatingFirstWave else { return false }
        guard let looked = lastFloatingLookAt else { return true }
        if floatingMisses > 0 { return now.timeIntervalSince(looked) >= min(rules.adGemSeconds, 60 * pow(2, Double(floatingMisses - 1))) }
        guard let last = lastFloating else { return true }
        if firstOfRun { return now.timeIntervalSince(last.at) >= rules.floatingFirstSeconds }
        return now.timeIntervalSince(last.at) >= rules.floatingGapSeconds && wave - last.wave >= rules.floatingGapWaves
    }

    /// Whether a floating gem can be on the screen at all, by the game's limits that do not
    /// depend on time: not before wave 10, and ten a run. (The gaps in time between them are left
    /// to the timer: a gem in sight is taken whatever they say.)
    func floatingGemPossible(wave: Int) -> Bool { floatingTaken < rules.floatingPerRun && wave >= rules.floatingFirstWave }

    /// Whether to close the modal for the gems now: one is due by the timer, or one was seen.
    func peekDue(at now: Date, wave: Int?) -> Bool {
        sighted != nil || adGemDue(at: now) || wave.map { floatingGemDue(at: now, wave: $0) } ?? false
    }

    /// Whether a floating gem found in a picture is to be acted on.
    func floatingSightingsHeard(at now: Date) -> Bool { ignoreFloatingSightingsUntil.map { now >= $0 } ?? true }

    /// Pictures taken for something else showed a gem: the loop's next look takes it. Kept until
    /// that look, and added to by any seen meanwhile.
    mutating func sight(ad: Bool, floating: Bool, at now: Date) {
        let floating = floating && floatingSightingsHeard(at: now)
        guard ad || floating else { return }
        sighted = (ad || (sighted?.ad ?? false), floating || (sighted?.floating ?? false), sighted?.at ?? now)
    }
    /// The look that takes what was seen has been made.
    mutating func clearSighting() { sighted = nil }
    /// A floating gem was searched for because it was seen, and was not found.
    mutating func floatingSightingMissed(at now: Date) { ignoreFloatingSightingsUntil = now.addingTimeInterval(rules.falseSightingQuiet) }

    /// A look was made for the button, and `claimed` of them were claimed.
    mutating func looked(at now: Date, claimed: Int) {
        lastLookAt = now
        guard claimed > 0 else { misses += 1; return }
        misses = 0
        lastClaimAt = now
        claims = (Self.day(now), claimsToday(now) + claimed)
    }
    /// A look was made for the floating gem, and it was tapped or not.
    mutating func floatingLooked(at now: Date, wave: Int, tapped: Bool) {
        lastFloatingLookAt = now
        guard tapped else { floatingMisses += 1; return }
        floatingMisses = 0
        floatingTaken += 1
        firstOfRun = false
        lastFloating = (now, wave)
    }
    /// A new battle: the floating gem's ten are counted for each run, and its first has its own rule.
    mutating func newBattle() {
        floatingTaken = 0
        firstOfRun = true
    }
}

/// What clicking the button did, from the looks either side of it.
enum ClaimOutcome: Equatable { case claimed, nothing }

/// Whether a click on CLAIM took a gem: the button has gone, or (with more stacked, the button
/// stays) the gem counter has risen.
func claimOutcome(buttonAfter: Bool, gemsBefore: Int?, gemsAfter: Int?) -> ClaimOutcome {
    if !buttonAfter { return .claimed }
    if let before = gemsBefore, let after = gemsAfter, after > before { return .claimed }
    return .nothing
}

/// Clicks the ad gem's button while a look shows it, and says how many were claimed. The look
/// must be of the battle screen with nothing over it: the button is only ever clicked there.
/// (The main menu has the same tile. It is left alone: the player asked for that.)
func claimAdGems(from first: Look) -> (claimed: Int, clicks: Int, before: Int?, after: Int?, last: Look) {
    var seen = first, claimed = 0, clicks = 0
    let before = first.gemsShown
    while let claim = seen.claim, claimed < driver.gems.rules.adStackMost, clicks - claimed < 3, !stopRequested {
        let shown = seen.gemsShown
        // (A fixed second: the button and the counter stand over the battle, whose rain and sparks
        // move there too, so a change of their pixels does not tell the claim has been taken.)
        tap(seen.point(claim.word), wait: 1.0)
        clicks += 1
        guard let after = look() else { break }
        if claimOutcome(buttonAfter: after.claim != nil, gemsBefore: shown, gemsAfter: after.gemsShown) == .claimed { claimed += 1 }
        seen = after
    }
    return (claimed, clicks, before, seen.gemsShown, seen)
}

/// Writes and says what a look for the ad gem came to. `seenDuring`: what the modal was closed
/// for, when it was not for the gems (`takeGems`).
private func reportClaim(_ result: (claimed: Int, clicks: Int, before: Int?, after: Int?, last: Look), where place: String, seconds: Double, file: String?, seenDuring: String?) {
    let gems = driver.gems.rules.adGemsPerClaim * result.claimed
    // The counter is the check: it should stand higher by six for each claim.
    let confirmed = result.before.flatMap { before in result.after.map { $0 - before == gems } }
    var fields: [String: Any] = ["where": place, "claimed": result.claimed, "clicks": result.clicks, "seconds": (seconds * 100).rounded() / 100,
                                 "claimsToday": driver.gems.claimsToday(Date())]
    if let before = result.before { fields["gemsBefore"] = before }
    if let after = result.after { fields["gemsAfter"] = after }
    if let confirmed = confirmed { fields["confirmed"] = confirmed }
    if let file = file { fields["file"] = file }
    if let during = seenDuring { fields["seenDuring"] = during }
    recordEvent(result.clicks == 0 ? "gemLook" : "adGems", fields)
    guard result.clicks > 0 else { return }
    let check = confirmed.map { $0 ? "the gem counter went \(result.before!) → \(result.after!)" : "but the gem counter went \(result.before!) → \(result.after!), not up by \(gems)" }
        ?? "the gem counter could not be read to check it"
    let how = seenDuring.map { " Seen during the \($0)." } ?? " \(String(format: "%.1f", seconds))s away from STATS."
    print(timePrefix(stamp()) + (result.claimed > 0
        ? paint("◆ ad gem claimed\(result.claimed > 1 ? " ×\(result.claimed)" : "") (+\(gems) gems)", .bold, .magenta) + paint(": \(check).\(how)", .dim)
        : warning("the ad gem's CLAIM button was clicked \(result.clicks) time\(result.clicks == 1 ? "" : "s") and stayed: \(check).")))
}

/// Closes the modal, looks at the battle screen for the ad gem's button, claims what is there,
/// and goes back to STATS. Made when the timer says a gem is due, or when pictures taken for
/// something else showed one (`GemWatch.sighted`). The look's screenshot is kept as
/// peek-<time>.png: they are the only pictures a run has of the battle itself.
func peekForGems() {
    let clock = TimedScope("gem look"); defer { clock.end() }
    let began = Date()
    // What the health look saw. Taken here, or not at all: the next sighting asks again.
    let sighted = driver.gems.sighted
    driver.gems.clearSighting()
    closeModalQuick()
    var over = false
    defer {
        // (Not when the battle has ended: there is no modal to open, and the loop ends the run.)
        if !stopRequested, !over { backToStats() }
        nothingKnownSince = nil
    }
    /// A look that could not be made counts as one that found nothing, for whichever gem was
    /// due: without that it stays due, and the modal would be closed again on every look. A gem
    /// that was not due is left as it was. (It once was counted too: a look that met the box a
    /// battle ended on put the floating gem down as missed, and the next battle looked for it
    /// a minute on, nine minutes after the last was tapped, where the game's rule is eleven.)
    let adDue = driver.gems.adGemDue(at: began)
    let floatingDue = driver.wave.map { driver.gems.floatingGemDue(at: began, wave: $0) } ?? false
    func nothingFound() {
        if adDue { driver.gems.looked(at: Date(), claimed: 0) }
        if floatingDue, let wave = driver.wave { driver.gems.floatingLooked(at: Date(), wave: wave, tapped: false) }
    }
    guard !stopRequested, let seen = look() else { nothingFound(); return }
    let screen = seen.screen
    sawScreen(screen, image: seen.image)
    guard screen == .battle(modal: .none, popUp: nil) else {
        // Not the bare battle screen: nothing is clicked.
        over = screen == .battleEnded || screen == .mainMenu
        nothingFound()
        recordEvent("gemLook", ["where": "battle", "claimed": 0, "clicks": 0, "screen": screen.name])
        return
    }
    // A peek made for what the health look saw, and for nothing the timer asked, says so.
    let forSighting = sighted != nil && !adDue && !floatingDue
    takeGems(from: seen, adDue: adDue, floatingDue: floatingDue, floatingSeen: sighted?.floating ?? false,
             seenDuring: forSighting ? "health look" : nil, began: began)
}

/// --gems: the modal has been closed for something else (an upgrade visit, the perks, a sweep, a
/// stall check, a wake), and `seen` is the look that found it closed. A gem it shows is taken
/// now, due or not: the modal is out of the way already, and the visit opens it again after.
/// (The timer only says when to close the modal for a gem. It was all the driver went by, and a
/// gem in plain sight at such a moment was left there until the timer came round.) Nothing is
/// clicked when the look shows no gem, and the timer is left as it was.
func takeGemsInSight(_ seen: Look?, during: String) {
    guard options.gems, !stopRequested, recogniser.failure == nil, let seen = seen,
          seen.screen == .battle(modal: .none, popUp: nil) else { return }
    let floating = floatingGemShown(in: [seen.image], atLeast: 1)
    guard seen.claim != nil || floating else { return }
    takeGems(from: seen, adDue: false, floatingDue: false, floatingSeen: floating, seenDuring: during, began: Date())
}

/// Takes the gems a look of the bare battle screen offers.
/// - The floating gem is searched for (`tapFloatingGem`) when it is due, or when it was seen:
///   in this look, or by the health look. The timer hears of the search when the gem was due
///   or found; a search that was neither leaves it as it was, and what was seen is not acted on
///   again for a while (`GemWatch.floatingSightingMissed`).
/// - The ad gem's button is clicked when the ad gem is due or the button shows.
/// `seenDuring` is written with what is recorded when the gems were not what the modal was closed for.
@discardableResult
func takeGems(from seen: Look, adDue: Bool, floatingDue: Bool, floatingSeen: Bool, seenDuring: String?, began: Date) -> Look {
    let file = "peek-\(captureStamp().name).png"
    let kept = keepPicture(seen.image, to: "\(outDir)/\(file)")
    var now = seen
    if let wave = driver.wave, floatingDue || (floatingSeen && driver.gems.floatingGemPossible(wave: wave)) {
        let result = tapFloatingGem()
        var fields: [String: Any] = ["found": result.found, "taps": result.taps, "wave": wave]
        if kept { fields["file"] = file }
        if let during = seenDuring { fields["seenDuring"] = during }
        var tapped = false
        if result.taps > 0 {
            // The counter moves once the gem's animation is over. (Not watched for by its pixels:
            // the counter stands over the battle, whose rain and sparks move there too.)
            pause(1.2)
            if let after = look() {
                let before = seen.gemsShown, shown = after.gemsShown
                if let before = before { fields["gemsBefore"] = before }
                if let shown = shown { fields["gemsAfter"] = shown }
                // The ad gem is still unclaimed here, so a rise is the floating gem's.
                let confirmed = before.flatMap { before in shown.map { $0 - before == driver.gems.rules.floatingGems } }
                if let confirmed = confirmed { fields["confirmed"] = confirmed }
                tapped = confirmed ?? result.gone
                let check = confirmed.map { $0 ? "the gem counter went \(before!) → \(shown!)" : "but the gem counter went \(before!) → \(shown!), not up by \(driver.gems.rules.floatingGems)" }
                    ?? "the gem counter could not be read to check it"
                let how = seenDuring.map { " Seen during the \($0)." } ?? ""
                // Missed: the pictures the taps were aimed from are kept, with where each aimed,
                // so the next miss can be looked into (one was a Boss taken for the gem).
                if !tapped, !result.aimed.isEmpty {
                    let stamp = captureStamp().name
                    var files: [String] = []
                    for (index, aim) in result.aimed.enumerated() {
                        let name = "gem-miss-\(stamp)-\(index + 1).png"
                        if keepPicture(aim.image, to: "\(outDir)/\(name)") { files.append(name) }
                    }
                    fields["missFiles"] = files
                    fields["aimedAt"] = result.aimed.map { ["x": ($0.block.x * 1000).rounded() / 1000, "y": ($0.block.y * 1000).rounded() / 1000, "glow": $0.block.glow] }
                }
                print(timePrefix(stamp()) + (tapped
                    ? paint("◆ floating gem tapped (+\(driver.gems.rules.floatingGems) gems)", .bold, .magenta) + paint(": \(check).\(how)", .dim)
                    : warning("the floating gem was tapped \(result.taps) time\(result.taps == 1 ? "" : "s") and not taken: \(check).")))
                now = after
            }
        }
        if floatingDue || result.found { driver.gems.floatingLooked(at: Date(), wave: wave, tapped: tapped) }
        if !floatingDue, !result.found { driver.gems.floatingSightingMissed(at: Date()) }
        recordEvent("floatingGem", fields)
    }
    guard now.screen == .battle(modal: .none, popUp: nil) else { return now }
    if adDue || now.claim != nil {
        let result = claimAdGems(from: now)
        if adDue || result.clicks > 0 { driver.gems.looked(at: Date(), claimed: result.claimed) }
        reportClaim(result, where: "battle", seconds: Date().timeIntervalSince(began), file: kept ? file : nil, seenDuring: seenDuring)
        now = result.last
    }
    return now
}

/// Whether pictures of the battle screen show the floating gem, in `atLeast` of them, where the
/// game's limits allow one and a picture got wrong lately is not being heard out (`GemWatch`).
func floatingGemShown(in pictures: [CGImage], atLeast: Int) -> Bool {
    guard let wave = driver.wave, driver.gems.floatingGemPossible(wave: wave), driver.gems.floatingSightingsHeard(at: Date()) else { return false }
    var found = 0
    for picture in pictures {
        guard let pixels = Pixels(picture), findFloatingGem(pixels) != nil else { continue }
        found += 1
        if found >= atLeast { return true }
    }
    return false
}

/// Where the ad gem's CLAIM button sits on the battle screen, as a region for the recogniser
/// (Vision's: from the bottom left). In the peek of 2026-12-04 06:30 (a window 1284 wide) the
/// button was 0.11 to 0.30 across and 0.39 to 0.46 down; the strip is the left 35% from 0.30 to
/// 0.55 down, for a button placed a little otherwise.
let claimStrip = CGRect(x: 0, y: 0.45, width: 0.35, height: 0.25)

/// Whether the words read in `claimStrip` include the button's CLAIM.
func claimInStrip(_ words: [Word]) -> Bool {
    words.contains { firstMatch(claimPattern, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }
}

/// --gems: pictures of the battle screen with the modal out of the way, taken by the health look
/// (which clicks only the X and the tile, and reads no words). A gem they show is noted
/// (`GemWatch.sight`), and the loop's next look closes the modal to take it (`peekForGems`).
/// Nothing is clicked here: the health look goes back to STATS by the tile as it always does.
/// - The ad gem's button: the words in its strip of the last picture.
/// - The floating gem: by its pixels, in two of the pictures at least (one alone may be a
///   picture of something else purple).
func noteGemsInSight(_ pictures: [CGImage]) {
    guard options.gems, !stopRequested, recogniser.failure == nil, let last = pictures.last else { return }
    let now = Date()
    // The day's claims used up by the script's own count: the game's count is as high at least.
    let ad = driver.gems.sighted?.ad != true && driver.gems.claimsToday(now) < driver.gems.rules.adClaimsPerDay
        && claimInStrip(recognise(last, region: claimStrip))
    let floating = driver.gems.sighted?.floating != true && floatingGemShown(in: pictures, atLeast: 2)
    guard ad || floating else { return }
    driver.gems.sight(ad: ad, floating: floating, at: now)
    var fields: [String: Any] = ["ad": ad, "floating": floating]
    if let wave = driver.wave { fields["wave"] = wave }
    recordEvent("gemSighted", fields)
}

/// Finds the floating gem in the game's pictures and taps it, up to three times. It moves, so
/// it is found twice a moment apart and tapped where it will be when the tap lands. `gone` is
/// whether, after a tap, a full second of pictures showed none. (Five pictures in a row was
/// once enough, a fifth of a second: on 2026-12-02 a gem hidden that long by what passed over
/// it was put down as taken after one tap that had missed, and it was still there a minute on.)
func tapFloatingGem() -> (found: Bool, taps: Int, gone: Bool, aimed: [(image: CGImage, block: GemBlock)]) {
    var found = false, taps = 0, missing = 0
    /// The picture each tap was aimed from, and the block it found there.
    var aimed: [(image: CGImage, block: GemBlock)] = []
    var unseenSince: Date? = nil
    var last: (block: GemBlock, at: Date)? = nil
    var limit = Date().addingTimeInterval(2.5)
    while Date() < limit, taps < 3, !stopRequested {
        guard let window = findWindow(owner: options.app), let image = picture(of: window), let pixels = Pixels(image) else { pause(0.05); continue }
        let at = Date()
        guard let block = findFloatingGem(pixels) else {
            // Something passing over it hides it for a picture or two.
            missing += 1
            if let since = unseenSince { if taps > 0, Date().timeIntervalSince(since) >= 1 { return (found, taps, true, aimed) } } else { unseenSince = Date() }
            pause(0.04)
            continue
        }
        found = true
        missing = 0
        unseenSince = nil
        guard let before = last, at.timeIntervalSince(before.at) < 0.4, at > before.at else {
            last = (block, at)
            pause(0.04)
            continue
        }
        // Where it will be an eighth of a second on: about what a click takes to land.
        let lead = 0.125 / at.timeIntervalSince(before.at)
        clickWindow = window
        tap(pointIn(window, fx: block.x + (block.x - before.block.x) * lead, fy: block.y + (block.y - before.block.y) * lead), wait: 0.35)
        aimed.append((image, block))
        taps += 1
        last = nil
        unseenSince = nil
        limit = Date().addingTimeInterval(2.5)
    }
    return (found, taps, false, aimed)
}

/// --battle-watch: a picture of the game every two seconds, with the words read from it, and no
/// clicks. For the reference pictures the script has none of: the battle screen with the ad
/// gem's button, the floating gem on its way round, the screen a battle ends on.
func watchBattle() {
    let folder = "\(outDir)/watch"
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    print("Watching the game: a picture every two seconds into \(folder). Nothing is clicked. Ctrl-C to stop.")
    print("Close the Tier / Wave modal in the game: it covers the battle.")
    var last: Screen? = nil
    while !stopRequested {
        let started = Date()
        autoreleasepool {
            guard let seen = look() else { print(noWindowText()); return }
            let name = captureStamp().name
            writePNG(seen.image, to: "\(folder)/\(name).png")
            // Each word with where its middle is: across, and down from the top, as fractions.
            let lines = seen.words.map { String(format: "%.3f\t%.3f\t%@", $0.box.midX, 1 - $0.box.midY, $0.text) }
            try? lines.joined(separator: "\n").write(toFile: "\(folder)/\(name).txt", atomically: true, encoding: .utf8)
            let screen = seen.screen
            var line = timePrefix(name) + screen.name
            if let claim = seen.claim { line += String(format: "  CLAIM at %.3f, %.3f", claim.word.box.midX, 1 - claim.word.box.midY) + (claim.gems.map { " (\($0) gems)" } ?? "") }
            if let gems = seen.gemsShown { line += "  gems \(gems)" }
            if screen != last || seen.claim != nil { print(line) }
            last = screen
        }
        while !stopRequested, Date().timeIntervalSince(started) < 2 { Thread.sleep(forTimeInterval: 0.1) }
    }
    print("Stopped. The pictures are in \(folder).")
}
