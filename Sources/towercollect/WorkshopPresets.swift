// The Workshop preset switched, asked for from the phone or the Mac app (since 2026-12-17).
//
// Since v29 the Workshop keeps presets of its levels, as the Cards screen keeps presets of cards. v29's
// notes say switching between them is free; the game does not. On 2026-12-17 a tap on Dissonant, with
// Farm in use and 132.14B coins, opened "NOT ENOUGH COINS: You need 1.09B more coins to switch
// presets", and nothing was spent only because the coins fell short. How the price is worked out, and
// whether the game asks before it spends, is not known. They are a row of buttons under WORKSHOP and Respec,
// one to a preset with its name in it, the one in use with a green edge and the others a blue one
// (workshop.png, 2026-12-07: Farm green, Dissonant blue). The game's export names them and says which
// is in use (`WorkshopPresetName`, `CurrentWorkshopPreset`), and keeps every preset's levels.
//
// The page is the most dangerous the tool taps on: nearly every figure on it spends coins. So a
// preset's button is tapped only through the Workshop's guard (`workshopTapVerdict`, `.preset`): on
// the page with nothing over it, on the button of that name read on the look the tap is aimed from.
// The row is a zone of its own, out of reach of every other tap, and the top bar and Respec over it
// are out of reach of this one.
//
// The player chose (2026-12-17) that it changes only with no battle in hand, as the cards do: the
// main menu is looked at first, and with RESUME BATTLE there nothing is tapped. Asked for during a
// battle, it is kept and taken at the main menu before the next battle the tool starts.
//
// Not yet done on the game: a switch that went through. No picture of the page with another preset
// in use is kept, so the green edge is known on one button only. That try ended on the coins' box,
// which is not the Workshop: the tool tapped nothing more, and gave up "the Workshop could not be read". Every tap is made only when exactly one button shows the
// green edge, so a look that cannot tell which is in use taps nothing.

import ApplicationServices
import CoreGraphics
import Foundation
import Synchronization

/// How a try at a Workshop preset came out.
enum WorkshopSwitch: Equatable, Sendable {
    case switched, already
    /// The game stayed on the preset it had after two taps.
    case refused
    /// No preset of that name on the page: what it does show.
    case unknown([String])
    case unread
    /// The main menu says RESUME BATTLE: nothing was tapped.
    case battleInHand
    /// Not one button, or more than one, shows the edge of the one in use: nothing was tapped.
    case unsure([String])
    /// The guard refused the tap, and why.
    case guarded(String)
}

/// Whether a Workshop preset's button has the green edge of the one in use. The edge is where the
/// Cards screen's is, over the word's middle: on workshop.png Farm's runs 0.127 to 0.131 down, green
/// (146, 227, 99), over its name at 0.154; Dissonant's is blue (97, 181, 220).
func workshopPresetChosen(_ button: WorkshopPresetButton, in image: CGImage) -> Bool {
    cardPresetChosen(Word(text: button.name, box: button.box), in: image)
}

/// The one preset a look shows in use, or nil when not exactly one shows the green edge.
func workshopPresetInUse(_ page: WorkshopPageView, in image: CGImage) -> WorkshopPresetButton? {
    let chosen = page.presets.filter { workshopPresetChosen($0, in: image) }
    return chosen.count == 1 ? chosen[0] : nil
}

/// What a Workshop look decides, with the look's words, picture and the taps made so far. Pure, for
/// the tests: `.tap` is the button to tap, anything else the end.
enum WorkshopPresetStep: Equatable {
    case tap(WorkshopPresetButton)
    case done(WorkshopSwitch)
    case wait
}

func workshopPresetStep(_ name: String, words: [Word], image: CGImage, taps: Int) -> WorkshopPresetStep {
    let page = readWorkshopPage(words)
    guard page.isWorkshop else { return .wait }
    let shown = page.presets.map(\.name)
    guard let button = page.presets.first(where: { presetNameKey($0.name) == presetNameKey(name) }) else { return .done(.unknown(shown)) }
    guard let inUse = workshopPresetInUse(page, in: image) else { return taps == 0 ? .done(.unsure(shown)) : .wait }
    if inUse.name == button.name { return .done(taps == 0 ? .already : .switched) }
    guard taps < 2 else { return .done(.refused) }
    let verdict = workshopTapVerdict(.preset(button.name), at: (button.across, button.down), context: workshopScreen(words).tapContext,
                                     page: page, zones: workshopForbiddenZones(words, page: page))
    guard verdict.allowed else { return .done(.guarded(verdict.why)) }
    return .tap(button)
}

/// With the Workshop showing: taps a preset until its edge is green.
func tapWorkshopPreset(_ name: String) -> WorkshopSwitch {
    var taps = 0, waits = 0
    var clock = WorkshopTapClock()
    while !stopRequested, waits < 6 {
        let taken = Date()
        guard let seen = look() else { waits += 1; pause(0.5); continue }
        // The page's own list, for a phone that has none from an export yet.
        let shown = readWorkshopPage(seen.words).presets.map(\.name)
        if shown.count >= 2 { remoteFacts.withLock { if $0.workshopPresets.isEmpty { $0.workshopPresets = shown } } }
        switch workshopPresetStep(name, words: seen.words, image: seen.image, taps: taps) {
        case .done(let outcome):
            return outcome
        case .wait:
            waits += 1
            pause(0.5)
        case .tap(let button):
            guard clock.mayTap(lookTakenAt: taken) else { waits += 1; continue }
            taps += 1
            clock.tapped()
            tap(pointIn(seen.window, fx: button.across, fy: button.down), wait: 0.9, purpose: .menu)
        }
    }
    return .unread
}

/// What a Workshop switch came to, in words: whether it was done, and what to say of it.
func workshopSwitchSaid(_ outcome: WorkshopSwitch, _ name: String) -> DriverOutcome {
    switch outcome {
    case .switched: return .did("The game is on the Workshop preset \(name)")
    case .already: return .did("The game was already on the Workshop preset \(name)")
    case .refused: return .failed("The Workshop stayed on the preset it had")
    case .unknown(let shown): return .failed("The Workshop has no preset named \(name)" + (shown.isEmpty ? "" : " (it has \(shown.joined(separator: ", ")))"))
    case .unread: return .failed("The Workshop could not be read")
    case .battleInHand: return .failed("The main menu says RESUME BATTLE: the Workshop preset changes only between battles")
    case .unsure(let shown): return .failed("Which Workshop preset is in use could not be told" + (shown.isEmpty ? "" : " (of \(shown.joined(separator: ", ")))") + ". Nothing was tapped")
    case .guarded(let why): return .failed("The tap on \(name) was refused: \(why)")
    }
}

/// From any screen out of a battle: the main menu, with no battle in hand; the Workshop, the preset,
/// and back to the Battle tab. Nil with why, when the main menu or the Workshop was not reached.
func workshopSwitchAtHome(_ name: String) -> (outcome: WorkshopSwitch?, why: String?) {
    guard let seen = look() else { return (nil, "The game's window was not found") }
    // As for the cards: the bar's tabs are tapped by place, and to the game's own window.
    clickMode = options.foregroundClicks ? .screen : .background
    clickWindow = seen.window
    let menu = goToHomeTab(.battle)
    guard let atMenu = menu.look else { return (nil, "The main menu was not reached: " + (menu.why ?? "")) }
    guard !battleInHand(atMenu.words) else { return (.battleInHand, nil) }
    let workshop = goToHomeTab(.workshop)
    guard workshop.look != nil else {
        _ = goToHomeTab(.battle)
        return (nil, "The Workshop was not reached: " + (workshop.why ?? ""))
    }
    let outcome = tapWorkshopPreset(name)
    _ = goToHomeTab(.battle)
    return (outcome, nil)
}

/// The same for a run: the phone is told the preset in use, the change is kept as an event, one
/// waiting for the main menu is forgotten, and the upgrades bought next go by the levels of the
/// preset taken. `outcome` is nil when the Workshop was not reached.
func switchWorkshopPresetAtHome(_ name: String) -> (said: DriverOutcome, outcome: WorkshopSwitch?) {
    let tried = workshopSwitchAtHome(name)
    guard let outcome = tried.outcome else { return (.failed(tried.why ?? "The Workshop did not open"), nil) }
    if outcome == .switched || outcome == .already {
        remoteFacts.withLock {
            $0.workshopPreset = name
            $0.workshopPresetNext = nil
        }
        driver.nextWorkshop = nil
        workshopSwitched.withLock { $0 = WorkshopSwitched(name: name, at: Date()) }
    }
    if outcome == .switched { recordEvent("workshopPreset", ["to": name, "by": "remote"]) }
    return (workshopSwitchSaid(outcome, name), outcome)
}

/// The Workshop preset waiting for the main menu, taken there: before the next battle the tool
/// starts, and when a run stops on the box a battle ended on. What it came to, in words.
func takeWorkshopNext() -> String? {
    guard let name = driver.nextWorkshop else { return nil }
    driver.nextWorkshop = nil
    remoteFacts.withLock { $0.workshopPresetNext = nil }
    let said = switchWorkshopPresetAtHome(name).said
    print(timePrefix(stamp()) + paint(said.message ?? "The Workshop preset \(name) was \(said.done ? "set" : "not set")", said.done ? .dim : .yellow))
    if !said.done { presetNotSet("Workshop", name, said) }
    return said.message ?? name
}

// MARK: - The levels a switch leaves

/// The last switch the tool made, and when. The game writes its export every five minutes: until it
/// writes one after the switch, what it says of the Workshop is the preset before.
struct WorkshopSwitched: Sendable, Equatable {
    var name: String
    var at: Date
}

let workshopSwitched = Mutex<WorkshopSwitched?>(nil)

/// The presets the agent set in the game just before it started this capture, as it says them
/// (TOWER_PRESETS_SET: `{"cards":"Push","workshop":"Dissonant","at":1798430000000}`, the time in milliseconds).
/// The agent switches them with a tool of its own, which has ended by now, and what that tool knew went with it:
/// this capture would read the card preset and the Workshop's levels from an export written before the switch,
/// for up to five minutes (until 2026-12-27). Taken as if this process had made the switch then. Said again to a
/// tool that `./capture` starts later, when the export has long been written since: its time says so.
func takePresetsSetBefore(_ said: String?) {
    guard let data = said?.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let at = (object["at"] as? NSNumber)?.doubleValue, at > 0 else { return }
    let when = Date(timeIntervalSince1970: at / 1000)
    if let cards = object["cards"] as? String, !cards.isEmpty { noteCardPreset(cards, at: when) }
    if let workshop = object["workshop"] as? String, !workshop.isEmpty {
        workshopSwitched.withLock { $0 = WorkshopSwitched(name: workshop, at: when) }
        remoteFacts.withLock { $0.workshopPreset = workshop }
    }
}

/// The Workshop's levels as they are now: the export's own, or, for an export written before the
/// tool's last switch, the levels the export keeps for the preset switched to. `fromPreset` names
/// that preset when they were.
func workshopLevelsNow(_ export: GameExport) -> (levels: [UpgradeTab: [Int]], fromPreset: String?) {
    guard let switched = workshopSwitched.withLock({ $0 }), export.writtenAt < switched.at,
          presetNameKey(export.workshopPreset ?? "") != presetNameKey(switched.name),
          let levels = export.workshopLevels(ofPreset: switched.name) else { return (export.workshop, nil) }
    return (levels, switched.name)
}

extension GameExport {
    /// The export with the Workshop's levels as they are now (`workshopLevelsNow`): what the upgrades
    /// bought in a battle go by. `fromPreset` names the preset when its levels stood in.
    func withWorkshopNow() -> (export: GameExport, fromPreset: String?) {
        let now = workshopLevelsNow(self)
        guard let preset = now.fromPreset else { return (self, nil) }
        var export = self
        export.workshop = now.levels
        export.workshopPreset = preset
        return (export, preset)
    }
}

// MARK: - --workshop-preset

/// --workshop-preset NAME: switches the game's Workshop preset with no capture running, and ends. The
/// agent runs it for the phone when no capture is attached. One line of JSON is printed: whether it
/// was done, what to say, and the presets the Workshop shows.
func workshopPresetOnce(_ name: String) -> Never {
    func answer(_ done: Bool, _ message: String, current: String? = nil) -> Never {
        var object: [String: Any] = ["done": done, "message": message, "presets": remoteFacts.withLock { $0.workshopPresets }]
        if let current = current { object["workshopPreset"] = current }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        print(String(data: data, encoding: .utf8) ?? "{}")
        exit(done ? 0 : 1)
    }
    guard AXIsProcessTrusted() else { answer(false, "TowerCollect has no Accessibility permission on the Mac: it cannot tap in the game") }
    guard setWindowLocation != nil else { answer(false, "TowerCollect cannot tap in the background on this Mac") }
    clickMode = .background
    guard let first = look() else { answer(false, "The game's window was not found: is the game open on the Mac?") }
    if case .battle(_, nil) = first.screen { answer(false, "A battle is in progress: the Workshop preset changes only between battles") }
    let tried = workshopSwitchAtHome(name)
    guard let outcome = tried.outcome else { answer(false, tried.why ?? "The Workshop did not open") }
    let said = workshopSwitchSaid(outcome, name)
    answer(said.done, said.message ?? name, current: said.done ? name : nil)
}
