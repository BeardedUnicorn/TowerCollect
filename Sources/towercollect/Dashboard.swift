// The live dashboard: what is being read, drawn with SwiftTUI and SwiftTUICharts.
//
// Motion (SwiftTUIEffects, SwiftTUITransitions) is kept to saying that something happened: a
// chance that changed, a new wave, a reading that failed, a panel arriving or leaving. Nothing
// moves over a figure that is being read. --no-motion, NO_COLOR and a reduced-motion setting turn
// all of it off (SWIFTTUI_REDUCE_MOTION).
//
// The library owns the main thread and the terminal while it runs. The capture loop runs on its
// own thread and hands records to `dashboardModel` (see Output.swift); this file only draws.

import Foundation
import SwiftTUICLI
import SwiftTUICharts
import SwiftTUIEffects
import SwiftTUIRuntime
import SwiftTUITransitions
import SwiftTUIViews

@MainActor let dashboardModel = CaptureModel()

// MARK: - Colours

enum Palette {
    static let basic = Color(hexRGB: 0xFF5F5F)
    static let fast = Color(hexRGB: 0xFFD75F)
    static let tank = Color(hexRGB: 0xFF8700)
    static let ranged = Color(hexRGB: 0x5FD7D7)
    static let boss = Color(hexRGB: 0xD787D7)
    static let protector = Color(hexRGB: 0x87D787)
    static let text = Color(hexRGB: 0xD7DCE2)
    static let muted = Color(hexRGB: 0x8A93A0)
    static let rule = Color(hexRGB: 0x4E5866)
    static let accent = Color(hexRGB: 0x5FAFFF)
    static let good = Color(hexRGB: 0x5FD787)
    // What needs attention has colours of its own: these two were once Fast's and Basic's, and
    // a row of Basic read as a row of errors.
    static let warn = Color(hexRGB: 0xFFFF87)
    static let bad = Color(hexRGB: 0xFF3355)
    static let elite = Color(hexRGB: 0xAF87FF)
    static let fleet = Color(hexRGB: 0xD7AF87)

    static func type(_ name: String) -> Color {
        switch name {
        case "Basic": return basic
        case "Fast": return fast
        case "Tank": return tank
        case "Ranged": return ranged
        case "Boss": return boss
        case "Protector": return protector
        // WAVE INFO names the elites singly and STATS in the plural.
        case "Vampire", "Scatter", "Ray", "Vampires", "Scatters", "Rays": return elite
        case "Saboteur", "Commander", "Overcharge": return fleet
        default: return boss
        }
    }

    /// Charts take one of five tones, not a colour. Each type keeps the same tone in every chart;
    /// Tank is the ambient tint, which the charts here set to Tank's orange.
    static func tone(_ name: String) -> BannerTone {
        switch name {
        case "Basic": return .critical
        case "Fast": return .warning
        case "Ranged": return .info
        case "Tank": return .automatic
        default: return .success
        }
    }
}

// MARK: - The views

/// The views under the tab bar, in the order of their keys. Everything that goes through the
/// views (the tabs, the keys, the help, --render, the layout test) goes through this list, so a
/// view added here is in all of them.
enum DashView: Int, CaseIterable {
    case perWave, perRate, byType, mix, hundreds
    case chances, rareChances, waveInfo, skips
    case coins, upgrades, gems
    case battleStats, trends, battles
    case capture

    /// Its name on a wide terminal, a middling one and a narrow one.
    var names: (long: String, mid: String, short: String) {
        switch self {
        case .perWave: return ("Enemies per wave", "Per wave", "Wave")
        case .perRate: return ("Per spawn rate", "Per rate", "Rate")
        case .byType: return ("By type", "By type", "Type")
        case .mix: return ("Mix: panel vs seen", "Mix", "Mix")
        case .hundreds: return ("By the hundred", "By 100", "100s")
        case .chances: return ("Chances", "Chances", "Chance")
        case .rareChances: return ("Elites and fleets", "Elites", "Elite")
        case .waveInfo: return ("Values by type", "Values", "Value")
        case .skips: return ("Skips and active", "Skips", "Skips")
        case .coins: return ("Coins", "Coins", "Coins")
        case .upgrades: return ("Upgrades", "Upgrades", "Buys")
        case .gems: return ("Gems", "Gems", "Gems")
        case .battleStats: return ("Battle stats", "Stats", "Stats")
        case .trends: return ("Between passes", "Passes", "Pass")
        case .battles: return ("Battles of the run", "Battles", "Runs")
        case .capture: return ("Capture", "Capture", "Capt")
        }
    }

    /// The group of views it is one of: the groups have the keys, and the arrows go through
    /// every view in turn.
    var group: DashGroup {
        switch self {
        case .perWave, .perRate, .byType, .mix, .hundreds: return .enemies
        case .chances, .rareChances, .waveInfo, .skips: return .waveInfo
        case .coins, .upgrades, .gems: return .economy
        case .battleStats, .trends, .battles: return .battle
        case .capture: return .capture
        }
    }

    /// Whether it is drawn from what the STATS tab shows, which only --stats reads.
    var needsStats: Bool { [.perWave, .perRate, .mix, .byType, .hundreds, .coins, .battleStats, .trends].contains(self) }

    /// The key that chooses it: its group's.
    var key: Character { group.key }

    /// How many graphs it has of its own, which the left and right arrows go through.
    var inner: Int { self == .capture ? captureViewNames.count : 1 }
}

/// The groups the views are in. A group's key shows its first view, and pressed again its next.
enum DashGroup: Int, CaseIterable {
    case enemies, waveInfo, economy, battle, capture

    var names: (long: String, short: String) {
        switch self {
        case .enemies: return ("Enemies", "Enemy")
        case .waveInfo: return ("Wave Info", "Info")
        case .economy: return ("Economy", "Econ")
        case .battle: return ("Battle", "Battle")
        case .capture: return ("Capture", "Capt")
        }
    }

    /// The key that chooses it: 1 to 5.
    var key: Character { Character(String(rawValue + 1)) }

    var views: [DashView] { DashView.allCases.filter { $0.group == self } }
}

/// The Capture view's graphs, about how the reading went.
let captureViewNames = ["how each wave was read", "seconds per wave", "time away at WAVE INFO", "read delay", "learning", "waves, pauses and disk"]

// MARK: - Text helpers

private func fit(_ text: String, _ width: Int, right: Bool = false) -> String {
    if text.count > width { return width > 1 ? String(text.prefix(width - 1)) + "…" : String(text.prefix(width)) }
    let gap = String(repeating: " ", count: width - text.count)
    return right ? gap + text : text + gap
}

private func elapsed(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

/// A section's heading on a rule: "─ THIS WAVE ───────".
private struct Rule: View {
    var title: String
    var width: Int
    /// Something the reader should not miss about the section, written after its title.
    var note: String = ""
    var body: some View {
        HStack(spacing: 0) {
            Text("─ ").foregroundStyle(Palette.rule)
            Text(title).bold().foregroundStyle(Palette.accent)
            if !note.isEmpty { Text(" · " + note).bold().foregroundStyle(Palette.warn) }
            Text(" " + String(repeating: "─", count: max(0, width - title.count - 3 - (note.isEmpty ? 0 : note.count + 3)))).foregroundStyle(Palette.rule)
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
    }
}

// MARK: - The dashboard

struct DashboardView: View {
    @Environment(CaptureModel.self) private var model
    @Environment(\.terminalSize) private var terminalSize
    /// A size to draw at when there is no terminal (the offline render).
    var fixedSize: CellSize? = nil

    private var size: CellSize { fixedSize ?? terminalSize }
    private var width: Int { max(60, size.width) }
    private var wide: Bool { width >= 110 }
    private var leftWidth: Int { wide ? min(60, width - 63) : width }
    private var rightWidth: Int { wide ? width - leftWidth - 1 : width }
    /// Rows for the events and the last waves, and for the graph, from what the terminal has.
    ///
    /// The header, the two top panels, the graph's tabs, the rule over the bottom panels and the
    /// footer are fixed; everything under that is shared out, so a tall terminal is filled. The log
    /// has about two fifths of it, the events and last waves a fifth, the graph the rest. A short
    /// terminal gives the log a three-row strip, and a very short one none unless `l` asks for it.
    private var logOn: Bool { !model.waves.isEmpty && model.logFilter != .off && (size.height >= 34 || model.logFilterChosen) }
    private var spare: Int { max(10, size.height - (wide ? 12 : 20)) }
    private var logRows: Int { !logOn ? 0 : size.height < 40 ? 3 : max(5, (spare - 1) * 2 / 5) }
    private var bottomRows: Int { logOn ? max(4, min(12, (spare - 1) / 5)) : max(3, min(12, spare * 36 / 100)) }
    /// The narrow layout stacks LAST WAVES under EVENTS where there is the height for both.
    private var stackedWaves: Bool { !wide && size.height >= 44 }
    private var graphRows: Int { max(7, spare - bottomRows - (logOn ? logRows + 1 : 0) - (stackedWaves ? bottomRows + 1 : 0)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.waves.isEmpty {
                setUp
            } else if wide {
                HStack(alignment: .top, spacing: 1) {
                    thisWave
                    totals
                }
                .transition(.unfold)
            } else {
                thisWave.transition(.unfold)
                totals.transition(.unfold)
            }
            if !model.waves.isEmpty {
                graphTabs
                Group {
                    if model.showHelp {
                        help.transition(.wipe(from: .top))
                    } else if model.showDetail {
                        detail.transition(.wipe(from: .top))
                    } else {
                        graph.id(model.graph * 10 + model.captureView).transition(.crossfade)
                    }
                }
                .frame(width: width, height: graphRows, alignment: .topLeading)
                if wide {
                    HStack(alignment: .top, spacing: 1) {
                        events
                        lastWaves
                    }
                } else {
                    events
                    if stackedWaves { lastWaves }
                }
                if logOn { logPanel.transition(.slideIn(from: .bottom)) }
            } else if model.showHelp {
                help
            }
            footer
        }
        .foregroundStyle(Palette.text)
        .tint(Palette.tank)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // What a key changes is animated briefly; the first wave arriving a little longer.
        .animation(.easeInOut(duration: .milliseconds(180)), value: model.graph * 10 + model.captureView)
        .animation(.easeInOut(duration: .milliseconds(180)), value: model.showHelp)
        .animation(.easeInOut(duration: .milliseconds(180)), value: model.showDetail)
        .animation(.easeInOut(duration: .milliseconds(220)), value: logOn)
        .animation(.easeInOut(duration: .milliseconds(350)), value: model.waves.isEmpty)
        .focusable()
        .onKeyPress { press in keyPressed(press) }
        // The work has ended: the screen is left once this update has been drawn.
        .onChange(of: model.finished, initial: true) { if model.finished { onMain { finishAfterDashboard(screenRestored: false) } } }
        .task {
            while !Task.isCancelled {
                // Every five seconds, not every one: each redraw wraps the library's wake handler
                // deeper (see `runUnderDashboard`), and nothing here needs the second.
                try? await Task.sleep(for: .seconds(5))
                model.now = Date()
            }
        }
    }

    // MARK: Keys

    /// The views (`DashView`). The last is the Capture view, which has graphs of its own about
    /// how the reading went: the left and right arrows move through them.
    private let viewCount = DashView.allCases.count
    private let captureNames = captureViewNames
    private var view: DashView { DashView(rawValue: model.graph) ?? .capture }

    private func keyPressed(_ press: KeyPress) -> KeyPressResult {
        // Any key puts the help away; q still stops.
        if model.showHelp {
            model.showHelp = false
            if case .character(let character) = press.key, character == "q" || (character == "c" && press.modifiers.contains(.ctrl)) { stop() }
            return .handled
        }
        switch press.key {
        case .character(let character):
            if character == "q" || (character == "c" && press.modifiers.contains(.ctrl)) {
                stop()
                return .handled
            }
            if let group = DashGroup.allCases.first(where: { $0.key == character }) {
                // A group's key shows its first view; pressed again, the next of its views.
                let views = group.views
                if view.group == group, group == .capture {
                    model.captureView = (model.captureView + 1) % captureNames.count
                } else if view.group == group, let index = views.firstIndex(of: view) {
                    model.graph = views[(index + 1) % views.count].rawValue
                } else {
                    model.graph = views[0].rawValue
                    if group == .capture { model.captureView = 0 }
                }
                model.showDetail = false
                return .handled
            }
            switch character {
            case "?":
                model.showHelp = true
                return .handled
            case "l":
                // Everything, then only the votes and the training, then off.
                model.logFilter = model.logFilter == .all ? .readers : model.logFilter == .readers ? .off : .all
                model.logFilterChosen = true
                model.logScroll = 0
                return .handled
            case "d":
                model.showDetail.toggle()
                model.detailBack = 0
                return .handled
            // In a wave's table these step through the waves; in the Battle stats view, its pages.
            case ",":
                if model.showDetail { model.detailBack = min(model.waves.count - 1, model.detailBack + 1) }
                else if view == .battleStats { model.sweepPage = max(0, min(model.sweepPage, sweepPageCount - 1) - 1) }
                else if view == .waveInfo { model.infoType = (model.infoType + enemyNames.count - 1) % enemyNames.count }
                else if view == .trends { model.trendSection = max(0, min(model.trendSection, model.trendSections.count - 1) - 1) }
                return .handled
            case ".":
                if model.showDetail { model.detailBack = max(0, model.detailBack - 1) }
                else if view == .battleStats { model.sweepPage = min(max(0, sweepPageCount - 1), model.sweepPage + 1) }
                else if view == .waveInfo { model.infoType = (model.infoType + 1) % enemyNames.count }
                else if view == .trends { model.trendSection = min(max(0, model.trendSections.count - 1), model.trendSection + 1) }
                return .handled
            case "p":
                // Pausing is for a capture; a replay has the space bar.
                guard !model.replaying, model.status == .capturing || model.status == .paused else { return .handled }
                model.status = togglePause() ? .paused : .capturing
                return .handled
            case "e":
                if model.replaying { replayToEnd.store(true, ordering: .relaxed) }
                return .handled
            default:
                break
            }
        case .space:
            if model.replaying { replayPaused.store(!replayPaused.load(ordering: .relaxed), ordering: .relaxed) }
            return .handled
        case .escape:
            model.showDetail = false
            return .handled
        case .arrowUp:
            scrollLog(by: 1)
            return .handled
        case .arrowDown:
            scrollLog(by: -1)
            return .handled
        case .pageUp:
            scrollLog(by: max(1, logRows - 1))
            return .handled
        case .pageDown:
            scrollLog(by: -max(1, logRows - 1))
            return .handled
        case .home:
            scrollLog(by: model.shownLog.count)
            return .handled
        case .end:
            model.logScroll = 0
            return .handled
        case .tab:
            model.graph = (model.graph + 1) % viewCount
            model.showDetail = false
            return .handled
        case .arrowRight:
            // Inside the Capture view the arrows go through its graphs before moving on.
            if model.graph == viewCount - 1, model.captureView < captureNames.count - 1 {
                model.captureView += 1
            } else {
                model.graph = (model.graph + 1) % viewCount
                if model.graph == viewCount - 1 { model.captureView = 0 }
            }
            model.showDetail = false
            return .handled
        case .arrowLeft:
            if model.graph == viewCount - 1, model.captureView > 0 {
                model.captureView -= 1
            } else {
                model.graph = (model.graph + viewCount - 1) % viewCount
                if model.graph == viewCount - 1 { model.captureView = captureNames.count - 1 }
            }
            model.showDetail = false
            return .handled
        default:
            break
        }
        return .ignored
    }

    /// Moves the log panel back (up) or forward through the lines it keeps.
    private func scrollLog(by lines: Int) {
        model.logScroll = min(max(0, model.shownLog.count - logRows), max(0, model.logScroll + lines))
    }

    /// The first press asks the capture loop to finish its look; the dashboard closes when the loop
    /// says it has. A second press closes it at once.
    private func stop() {
        if model.status == .stopping || model.status == .stopped {
            onMain { finishAfterDashboard(screenRestored: false) }
        } else {
            requestStop()
            model.status = .stopping
        }
    }

    // MARK: Header and footer

    private var header: some View {
        let latest = model.latest
        let quiet = model.quiet
        let (mark, word, colour): (String, String, Color) = {
            switch model.status {
            case .starting: return ("○", "getting ready", Palette.warn)
            case .capturing:
                if model.replaying { return ("●", "replaying", Palette.good) }
                // A capture that has stopped seeing new waves says so, where "capturing" would mislead.
                if quiet.level == 2 { return ("●", "stalled: no new wave for " + elapsed(quiet.seconds), Palette.bad) }
                if quiet.level == 1 { return ("●", "capturing · no new wave for " + elapsed(quiet.seconds), Palette.warn) }
                return ("●", "capturing", Palette.good)
            case .paused: return ("‖", "paused · p carries on", Palette.warn)
            case .stopping:
                return ("◐", model.readingBehind > 0 ? "stopping: reading the last \(model.readingBehind)…" : "stopping after this look…", Palette.warn)
            case .stopped: return ("■", "stopped", Palette.muted)
            }
        }()
        var facts: [String] = []
        if let speed = model.gameSpeed { facts.append("x\(speed)") }
        if let pace = model.recentPace { facts.append(String(format: "%.1f s/wave", pace)) }
        if let waves = model.wavesPerHour { facts.append(String(format: "%.0f waves/h", waves)) }
        // Coins an hour of real time, from the coins read with every count.
        if let coins = model.coinsPerHour { facts.append("\(abbreviated(coins)) coins/h") }
        if model.battles.count > 1 { facts.append("battle \(model.battles.count)") }
        if !model.replaying { facts.append(elapsed(model.now.timeIntervalSince(model.startedAt))) }
        // The readers work apart from the capture: say when they have fallen behind it.
        if model.readingBehind > 1, model.status == .capturing { facts.append("reading \(model.readingBehind) behind") }
        return HStack(spacing: 0) {
            Text(latest.map { " Tier \($0.tier) · Wave \($0.wave) " } ?? " TowerCollect ").bold().foregroundStyle(Palette.accent)
                .feedbackEffect(.shine, trigger: latest?.wave)
            Text("  \(mark) \(word)").bold().foregroundStyle(colour)
                .feedbackEffect(.shake, trigger: quiet.level)
            Text("   " + facts.joined(separator: "   ")).foregroundStyle(Palette.text)
            Spacer(minLength: 1)
            Text(model.folder.split(separator: "/").suffix(2).joined(separator: "/") + " ").foregroundStyle(Palette.muted)
        }
        .lineLimit(1)
        .frame(width: width)
    }

    private var footer: some View {
        let incomplete = model.incompleteWaves + model.incompleteStats
        // Several incomplete readings in a row are a fault to look at; one now and then is not.
        let streak = model.incompleteRun > 1
        var readers = "wave info \(model.waveByGlyph) glyph \(model.waveByVote) vote"
        if model.statsByGlyph + model.statsByVote > 0 { readers += " · stats \(model.statsByGlyph) glyph \(model.statsByVote) vote" }
        // The keys are always shown; on a narrow terminal the counts give way to them.
        let keys = "? keys · ← → view · l log · q stop "
        let head = model.battle > 1 ? " battle \(model.battle) · \(model.waves.count) waves (\(model.wavesBefore + model.waves.count) in the run) · " : " \(model.waves.count) waves · "
        let count = "\(incomplete) incomplete" + (streak ? " (the last \(model.incompleteRun) in a row)" : "")
        var room = width - keys.count - head.count - count.count - 1
        let readersShown = room >= readers.count + 3 ? " · " + readers : ""
        room -= readersShown.count
        let learnedText = "learned \(model.learned)"
        let showLearned = (model.learned > 0 || model.waiting > 0 || model.disputed > 0) && room >= learnedText.count + 3
        room -= showLearned ? learnedText.count + 3 : 0
        // A vote that contradicts a drawing the matcher has is worth more room than one that waits.
        let disputedText = " · \(model.disputed) disputed by a vote"
        let showDisputed = showLearned && model.disputed > 0 && room >= disputedText.count
        room -= showDisputed ? disputedText.count : 0
        let waitingText = " · \(model.waiting) waiting for a second sighting"
        let waitingShown = showLearned && model.waiting > 0 && room >= waitingText.count
        room -= waitingShown ? waitingText.count : 0
        // Gems the run has claimed, where the counts leave room.
        let gemsText = " · ◆ +\(model.gemsGained) gems" + (model.gemsNow.map { " (\($0))" } ?? "")
        let showGems = model.gemsGained > 0 && room >= gemsText.count
        return HStack(spacing: 0) {
            Text(head).foregroundStyle(Palette.muted)
            Text(count)
                .foregroundStyle(streak ? Palette.bad : incomplete > 0 ? Palette.warn : Palette.muted).bold(streak)
                .feedbackEffect(.shake, trigger: incomplete)
            Text(readersShown).foregroundStyle(Palette.muted)
            if showLearned {
                Text(" · ").foregroundStyle(Palette.muted)
                Text(learnedText).foregroundStyle(model.learned > 0 ? Palette.good : Palette.muted)
                    .feedbackEffect(.shine, trigger: model.learned)
                if showDisputed { Text(disputedText).foregroundStyle(Palette.warn) }
                if waitingShown { Text(waitingText).foregroundStyle(Palette.muted) }
            }
            if showGems { Text(gemsText).foregroundStyle(Palette.accent) }
            Spacer(minLength: 1)
            Text(keys).foregroundStyle(Palette.muted)
        }
        .lineLimit(1)
        .frame(width: width)
    }

    /// Every key, over the graph until any key is pressed.
    private var help: some View {
        let keys: [(String, String)] = [
            ("1 to 5", "choose a group of views (" + DashGroup.allCases.map { $0.names.long.lowercased() }.joined(separator: ", ")
                + "); the same key again goes to the group's next view"),
            ("← →, Tab", "the view before and the view after, through every group"),
            ("d", "every row of a wave's table;  ,  and  .  step to older and newer waves; Esc closes"),
            (",  .", "Battle stats: the page before and after. Values by type: another enemy. Between passes: another section"),
            ("l", "the log panel: everything, only votes and training, off"),
            ("↑ ↓ PgUp PgDn Home End", "scroll the log panel"),
            ("p", "pause the capture: no looking and no clicking, so the game can be used; p again carries on"),
            ("space, e", "in a replay: pause, and jump to the end"),
            ("q or Ctrl-C", "stop. What has been screenshotted is read and written first; again to leave at once"),
            ("?", "these keys"),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 0) {
                    Text(" " + fit(entry.0, 24)).bold().foregroundStyle(Palette.accent)
                    Text(entry.1)
                }
                .lineLimit(1)
            }
            Text(" Everything said is also in \(model.folder)/capture.log. Any key closes this.").foregroundStyle(Palette.muted).lineLimit(1)
        }
    }

    /// Every row of the WAVE INFO table for one wave: the newest, or one stepped back to.
    @ViewBuilder private var detail: some View {
        if model.waves.isEmpty {
            EmptyView()
        } else {
            let wave = model.waves[max(0, model.waves.count - 1 - model.detailBack)]
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(" Tier \(wave.tier), wave \(wave.wave)").bold()
                    Text("  read by \(wave.reader)").foregroundStyle(wave.reader == "vote" ? Palette.warn : Palette.muted)
                    if !wave.complete { Text("  ✗ incomplete").bold().foregroundStyle(Palette.bad) }
                    if let header = wave.stale { Text("  ⚠ stale: the header showed wave \(header)").foregroundStyle(Palette.warn) }
                    Text("   active \(wave.activeEnemies.map(String.init) ?? "?") · spawn rate \(wave.spawnRate.map(String.init) ?? "?")"
                        + " · skips: attack \(wave.attackSkips.map(String.init) ?? "?"), health \(wave.healthSkips.map(String.init) ?? "?")").foregroundStyle(Palette.muted)
                    Spacer(minLength: 1)
                    Text(",  older · .  newer · d closes ").foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .frame(width: width)
                Text(fit("", 13) + columnNames.map { fit($0.capitalized, 11, right: true) }.joined()).foregroundStyle(Palette.muted).lineLimit(1)
                ForEach(enemyNames, id: \.self) { name in
                    HStack(spacing: 0) {
                        Text(" " + fit(name, 12)).foregroundStyle(Palette.type(name))
                        Text((wave.table[name] ?? []).map { fit($0, 11, right: true) }.joined())
                    }
                    .lineLimit(1)
                }
            }
        }
    }

    // MARK: Set-up

    private var setUp: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule(title: "GETTING READY", width: width)
            if !model.modeNote.isEmpty { Text("  " + model.modeNote).foregroundStyle(Palette.muted).lineLimit(1) }
            ForEach(Array(model.notes.enumerated()), id: \.offset) { _, note in
                Text("  " + note)
                    .foregroundStyle(note.hasPrefix("✓") || note.hasPrefix("●") ? Palette.good
                        : note.hasPrefix("!") ? Palette.warn : note.hasPrefix("✗") ? Palette.bad : Palette.text)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
            Text("  waiting for the first wave…").foregroundStyle(Palette.muted)
                .ambientEffect(.radar, isActive: model.waves.isEmpty && !model.finished)
        }
    }

    // MARK: This wave

    /// How long until `date`, in a few words: "3m 10s", or "due" once it has come.
    private func until(_ date: Date) -> String {
        let seconds = date.timeIntervalSince(model.now)
        return seconds <= 0 ? "due" : "in " + ageText(seconds)
    }

    /// The wave's own figures in three lines, and under them three on the run: what the driver
    /// will do next, what has become of the waves, and the upgrades (or the disk).
    ///
    /// The chances were five bars, half the panel, for figures that stand for hundreds of waves
    /// at a time. They are one line now, lit when one changes (the EVENTS panel says the step).
    private var thisWave: some View {
        let wave = model.latest
        let shown = ordinaryTypes.filter { $0 != "Protector" || (wave?.chances["Protector"] ?? 0) > 0 }
        func text(_ name: String) -> String { wave?.chances[name].map { percent($0) + "%" } ?? "?" }
        // Whole names where they fit the panel, initials where they do not.
        let whole = shown.reduce(1) { $0 + $1.count + 1 + text($1).count + 4 } <= leftWidth
        func group(_ names: [String]) -> String {
            let values = names.map { wave?.chances[$0].map { percent($0) + "%" } ?? "?" }
            return Set(values).count == 1 ? values[0] : values.joined(separator: "/")
        }
        let elites = group(eliteTypes), fleets = group(fleetTypes)
        // Which skip is which is said: "3/1" alone was not.
        let skips = "atk \(wave?.attackSkips.map(String.init) ?? "?") · hp \(wave?.healthSkips.map(String.init) ?? "?")"
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "THIS WAVE", width: leftWidth)
            HStack(spacing: 0) {
                Text(" ")
                ForEach(shown, id: \.self) { name in
                    let lit = model.changedNow.contains(name)
                    Text((whole ? name : String(name.prefix(1))) + " ").foregroundStyle(Palette.type(name)).bold(lit)
                    Text(text(name)).foregroundStyle(wave?.chances[name] == 0 ? Palette.muted : Palette.text).bold(lit)
                    Text(lit ? " ▲  " : "    ").foregroundStyle(Palette.warn)
                }
            }
            .lineLimit(1)
            .feedbackEffect(.shine, trigger: shown.map(text).joined())
            HStack(spacing: 0) {
                Text(" elites ").foregroundStyle(Palette.muted)
                Text(fit(elites, 6)).foregroundStyle(elites == "0%" ? Palette.muted : Palette.elite).bold(elites != "0%")
                Text("fleets ").foregroundStyle(Palette.muted)
                Text(fit(fleets, 6)).foregroundStyle(fleets == "0%" ? Palette.muted : Palette.fleet).bold(fleets != "0%")
                Text("boss ").foregroundStyle(Palette.muted)
                Text((wave?.chances["Boss"] ?? 0) > 0 ? "this wave" : "—").foregroundStyle((wave?.chances["Boss"] ?? 0) > 0 ? Palette.boss : Palette.muted)
            }
            .lineLimit(1)
            HStack(spacing: 0) {
                Text(" speed ").foregroundStyle(Palette.muted)
                Text(fit(wave?.speed ?? "?", 6)).bold(model.changedNow.contains("speed"))
                Text("rate ").foregroundStyle(Palette.muted)
                Text(fit(wave?.spawnRate.map(String.init) ?? "?", 4)).bold(model.changedNow.contains("rate"))
                    .foregroundStyle(model.changedNow.contains("rate") ? Palette.warn : Palette.text)
                Text("skips ").foregroundStyle(Palette.muted)
                Text(skips)
                if let active = wave?.activeEnemies { Text("  active ").foregroundStyle(Palette.muted); Text(String(active)) }
            }
            .lineLimit(1)
            runLine(" next   ", nextFacts)
            runLine(" waves  ", waveFacts)
            runLine(model.upgrades.isEmpty ? " disk   " : " buys   ", model.upgrades.isEmpty ? diskFacts : buyFacts)
        }
        .frame(width: leftWidth, alignment: .topLeading)
    }

    /// One of the three lines on the run: a label, and its facts lit or plain.
    private func runLine(_ label: String, _ facts: [(text: String, colour: Color)]) -> some View {
        HStack(spacing: 0) {
            Text(label).foregroundStyle(Palette.accent)
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 { Text(" · ").foregroundStyle(Palette.rule) }
                Text(fact.text).foregroundStyle(fact.colour)
            }
        }
        .lineLimit(1)
        .frame(width: leftWidth, alignment: .leading)
    }

    /// What the driver will do next, and when.
    private var nextFacts: [(text: String, colour: Color)] {
        var facts: [(String, Color)] = []
        if model.next.recogniserFailing { facts.append(("text recognition is failing", Palette.bad)) }
        if let at = model.next.sweepAt { facts.append(("sweep " + until(at), Palette.text)) }
        if let at = model.next.adGemAt { facts.append(("gem look " + until(at), Palette.text)) }
        if let at = model.next.exportAt { facts.append(("export " + until(at), Palette.text)) }
        if facts.isEmpty { facts.append((model.replaying ? "a replay: nothing is to come" : "nothing is due (sweeps, gems and upgrades are off)", Palette.muted)) }
        return facts
    }

    /// What has become of the battle's waves: read, skipped by the game, shown and not read.
    private var waveFacts: [(text: String, colour: Color)] {
        var facts: [(String, Color)] = [("\(model.waves.count) read", Palette.text)]
        let skipped = model.skippedThisBattle
        if skipped > 0 || model.gameSkipped != nil {
            facts.append(("\(skipped) skipped by the game" + (model.gameSkipped.map { " (it says \($0))" } ?? ""), Palette.muted))
        }
        let unread = model.unreadThisBattle
        if unread > 0 { facts.append(("\(unread) shown and not read", Palette.warn)) }
        if let share = model.pausedShare { facts.append((String(format: "paused %.0f%% of the run", 100 * share), share > 0.2 ? Palette.warn : Palette.muted)) }
        return facts
    }

    private var buyFacts: [(text: String, colour: Color)] {
        var facts: [(String, Color)] = [(model.upgrades.preset ?? "no preset", model.upgrades.preset == nil ? Palette.warn : Palette.text)]
        if let cash = model.upgrades.cash ?? model.next.exportCash { facts.append(("$" + abbreviated(cash), Palette.good)) }
        if model.upgrades.levels > 0 { facts.append(("+\(model.upgrades.levels) levels", Palette.text)) }
        if let waiting = model.upgrades.waiting { facts.append(("next: " + waiting, Palette.muted)) }
        return facts
    }

    private var diskFacts: [(text: String, colour: Color)] {
        var facts: [(String, Color)] = []
        if let free = model.next.freeGB { facts.append((String(format: "%.1f GB free", free), free < lowDiskGigabytes ? Palette.bad : Palette.text)) }
        if let folder = model.next.folderMB { facts.append((String(format: "this run %.0f MB", folder), Palette.muted)) }
        if model.gemsGained > 0 { facts.append(("◆ +\(model.gemsGained) gems", Palette.accent)) }
        if facts.isEmpty { facts.append((model.replaying ? "a replay: the run's files are only read" : "not measured yet", Palette.muted)) }
        return facts
    }

    // MARK: Total enemies

    private var totals: some View {
        let stats = model.latestStats
        let gain = model.lastGain
        let sparkWidth = max(6, rightWidth - 38)
        func recent(_ name: String) -> [Double] {
            buckets(model.gains.suffix(sparkWidth * 4).map { ($0.wave, $0.parts[name] ?? 0) }, into: sparkWidth).map { $0.value }
        }
        var ratio = ""
        if let gain = gain, let rate = gain.spawnRate, rate > 0 { ratio = String(format: "%.2f per rate unit", gain.total / Double(rate)) }
        if let run = model.overallRatio { ratio += String(format: " (run %.2f)", run) }
        var others: [String] = []
        for name in rarerStatRows {
            if let count = stats?.counts[name], count > 0 || name == "Boss" { others.append("\(name) \(stats?.shown(name) ?? "?")") }
        }
        // (A whole-number count of summoned enemies was once left out: only an abbreviated one was shown.)
        if let summoned = stats?.shown("Summoned Enemies") { others.append("summoned \(summoned)") }
        // The battle so far, from the last pass through the whole STATS list. There is a row
        // for it beside THIS WAVE on a wide terminal; a narrow one has the Battle stats view.
        let report: String? = !wide ? nil : model.latestSweep.flatMap { sweep in
            func row(_ label: String) -> String? { sweep.value("Battle Report", label) }
            var parts: [String] = []
            if let coins = row("Coins Earned") { parts.append("coins \(coins)" + (row("Coins Per Hour").map { " (\($0)/h)" } ?? "")) }
            if let cells = row("Cells Earned") { parts.append("cells \(cells)" + (row("Cells Per Hour").map { " (\($0)/h)" } ?? "")) }
            if let time = row("Game Time") { parts.append("game time \(time)") }
            return parts.isEmpty ? nil : " " + parts.joined(separator: " · ") + (sweep.wave.map { " · at wave \($0)" } ?? "")
        }
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "TOTAL ENEMIES", width: rightWidth, note: model.totalsAsOf.map { "as of wave \($0)" } ?? "")
            if stats == nil {
                Text(" no STATS reading yet (run with --stats to count enemies as they are added)").foregroundStyle(Palette.muted).lineLimit(1)
            } else {
                HStack(spacing: 0) {
                    // An abbreviated count is shown as the game wrote it: it has no more digits to give.
                    Text(" " + fit(stats?.shown("Total Enemies") ?? "?", 10) + " ").bold()
                    Text(fit(gain.map { "+" + grouped($0.total) + " in wave \($0.wave)" } ?? "", 22)).foregroundStyle(Palette.good).bold()
                    Text(ratio).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                ForEach(mainTypes, id: \.self) { name in
                    HStack(spacing: 0) {
                        Text(" " + fit(name, 7)).foregroundStyle(Palette.type(name))
                        Text(fit(stats?.shown(name) ?? "?", 10, right: true))
                        Text(fit(model.share(name).map { String(format: "%.1f%%", $0) } ?? "", 8, right: true)).foregroundStyle(Palette.muted)
                        Text(fit(gain?.parts[name].map { "+" + grouped($0) } ?? "", 7, right: true)).foregroundStyle(Palette.good)
                        Text("  ")
                        Sparkline(values: recent(name), tone: .automatic, label: { EmptyView() }, summary: { EmptyView() })
                            .tint(Palette.type(name))
                    }
                    .lineLimit(1)
                }
                Text(" " + others.joined(separator: " · ")).foregroundStyle(Palette.muted).lineLimit(1)
                if let report = report { Text(report).foregroundStyle(Palette.muted).lineLimit(1) }
            }
        }
        .frame(width: rightWidth, alignment: .topLeading)
    }

    // MARK: Graphs

    /// The tab bar's pieces: every group with its key, then the views of the group that is
    /// showing. The longest names the width has room for are used; where even the short ones do
    /// not fit, only the view that is showing is named, with its place among the group's.
    private var tabNames: (groups: [String], views: [String]) {
        let group = view.group, views = group.views
        func needed(_ groups: [String], _ names: [String]) -> Int {
            2 + groups.reduce(0) { $0 + $1.count + 5 } + 3 + names.reduce(0) { $0 + $1.count + 3 } + 2
        }
        let groupSets = [DashGroup.allCases.map { $0.names.long }, DashGroup.allCases.map { $0.names.short }]
        let viewSets = [views.map { $0.names.long }, views.map { $0.names.mid }, views.map { $0.names.short }]
        for groups in groupSets {
            for names in viewSets where needed(groups, names) <= width { return (groups, names) }
        }
        let place = views.count > 1 ? " \((views.firstIndex(of: view) ?? 0) + 1)/\(views.count)" : ""
        return (groupSets[1], views.map { $0 == view ? $0.names.short + place : "" })
    }

    private var graphTabs: some View {
        let names = tabNames
        let group = view.group, views = group.views
        return HStack(spacing: 0) {
            Text("─").foregroundStyle(Palette.rule)
            ForEach(DashGroup.allCases, id: \.rawValue) { each in
                if each == group {
                    Text(" ")
                    Text(" \(each.key) \(names.groups[each.rawValue]) ").bold().reverse().foregroundStyle(Palette.accent)
                } else {
                    Text("  \(each.key) ").foregroundStyle(Palette.accent)
                    Text(names.groups[each.rawValue]).foregroundStyle(Palette.muted)
                }
            }
            Text("  │").foregroundStyle(Palette.rule)
            ForEach(Array(views.enumerated()), id: \.offset) { index, each in
                if each == view {
                    Text("  " + names.views[index]).bold().foregroundStyle(Palette.accent)
                } else if !names.views[index].isEmpty {
                    Text("  " + names.views[index]).foregroundStyle(Palette.muted)
                }
            }
            if view == .capture { Text("  \(model.captureView + 1)/\(captureNames.count)").foregroundStyle(Palette.muted) }
            Spacer(minLength: 1)
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
    }

    @ViewBuilder private var graph: some View {
        let waiting = Text(model.stats.isEmpty && view.needsStats ? "  this view needs the enemy counts from the STATS tab: run with --stats"
            : "  not enough readings yet").foregroundStyle(Palette.muted)
        switch view {
        case .perWave:
            let series = buckets(model.gains.map { ($0.wave, $0.total) }, into: width - 10)
            if series.count < 2 { waiting } else {
                lined(from: series.first!.wave, to: model.gains.last!.wave) {
                  LineChart("Enemies added per wave (STATS: Total Enemies, one wave to the next)",
                            series: [LineChartSeries("enemies added", points: series.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .automatic)],
                            height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .tint(Palette.accent)
                }
            }
        case .perRate:
            let series = buckets(model.ratios, into: width - 10)
            if series.count < 2 { waiting } else {
                // The running mean keeps the y range sensible and is the figure the coin model wants.
                let running: [LineChartPoint] = {
                    var sum = 0.0
                    return series.enumerated().map { index, point in
                        sum += point.value
                        return LineChartPoint(x: Double(point.wave), y: sum / Double(index + 1))
                    }
                }()
                lined(from: series.first!.wave, to: model.ratios.last!.wave) {
                  LineChart("Enemies added per wave, per unit of the panel's spawn rate (the coin model's ratio)",
                          series: [LineChartSeries("each wave", points: series.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .info),
                                   LineChartSeries("run so far", points: running, tone: .warning)],
                          height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                }
            }
        case .mix:
            let mix = model.mix()
            if mix.isEmpty { waiting } else {
                VStack(alignment: .leading, spacing: 0) {
                    ComparisonChart("Share of the ordinary enemies added over the last \(min(50, model.gains.count)) waves (bar) against the panel's chance (◆), in percent",
                                    entries: mix.map {
                                        ComparisonEntry($0.name, current: ($0.seen * 10).rounded() / 10, baseline: ($0.panel * 10).rounded() / 10,
                                                        total: 100, tone: Palette.tone($0.name))
                                    },
                                    barWidth: max(20, width - 26), labelWidth: 9)
                    Text(" each row ends with seen/panel").foregroundStyle(Palette.muted)
                }
            }
        case .chances:
            let names = ordinaryTypes.filter { $0 != "Basic" }.filter { name in model.waves.contains { ($0.chances[name] ?? 0) > 0 } }
            let complete = model.waves.filter { $0.complete }
            if complete.count < 2 || names.isEmpty { waiting } else {
                let plotWidth = width - 10
                lined(from: complete.first!.wave, to: complete.last!.wave) {
                  LineChart("Spawn chance by wave, in percent (Basic is the rest)",
                          series: names.map { name in
                              let points = buckets(complete.map { ($0.wave, $0.chances[name] ?? 0) }, into: plotWidth)
                              // The legend carries each line's value now.
                              let now = complete.last?.chances[name].map { " " + percent($0) + "%" } ?? ""
                              return LineChartSeries(name + now, points: points.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: Palette.tone(name))
                          },
                          height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartYAxis(wholePercent)
                    .chartBaseline(.zero)
                }
            }
        case .rareChances:
            rareChancesGraph
        case .waveInfo:
            waveInfoGraph
        case .skips:
            skipsGraph
        case .upgrades:
            upgradesView
        case .gems:
            gemsView
        case .trends:
            trendsView
        case .battles:
            battlesView
        case .byType:
            // Each type's share of what the STATS tab's counts gained, to set beside the panel's
            // chances (view 4). Counts wave by wave put Basic far above the rest; shares do not.
            // Basic is declared last: where two lines share a cell the later one shows.
            let names = (ordinaryTypes.filter { $0 != "Basic" } + ["Basic"]).filter { name in model.gains.contains { ($0.parts[name] ?? 0) > 0 } }
            if model.gains.count < 2 || names.isEmpty { waiting } else {
                // A share is taken over each stretch of waves the chart has a column for: within
                // one wave a rare type's handful is noise.
                let all = buckets(model.gains.map { gain in (gain.wave, ordinaryTypes.reduce(0.0) { $0 + (gain.parts[$1] ?? 0) }) }, into: width - 10)
                lined(from: model.gains.first!.wave, to: model.gains.last!.wave) {
                  LineChart("Each type's share of the ordinary enemies added, by wave, in percent (STATS; the panel's chances are under Wave Info)",
                            series: names.map { name in
                                let added = buckets(model.gains.map { ($0.wave, $0.parts[name] ?? 0) }, into: width - 10)
                                let points = zip(added, all).map { LineChartPoint(x: Double($0.wave), y: $1.value > 0 ? 100 * $0.value / $1.value : 0) }
                                let now = points.last.map { String(format: " %.0f%%", $0.y) } ?? ""
                                return LineChartSeries(name + now, points: points, tone: Palette.tone(name))
                            },
                            height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartYAxis(wholePercent)
                    .chartBaseline(.zero)
                }
            }
        case .hundreds:
            hundredsTable
        case .coins:
            coinsView
        case .battleStats:
            battleStatsView
        case .capture:
            captureGraph
        }
    }

    // MARK: The capture's own graphs

    /// How the reading itself went, as opposed to what was read.
    @ViewBuilder private var captureGraph: some View {
        let place = "  ← →  \(model.captureView + 1) of \(captureNames.count): \(captureNames[model.captureView])"
        VStack(alignment: .leading, spacing: 0) {
            switch model.captureView {
            case 0: healthStrip
            case 1: paceGraph
            case 2: visitGraph
            case 3: delayGraph
            case 4: learningGraph
            default: accountView
            }
            Text(place).foregroundStyle(Palette.accent).lineLimit(1)
        }
    }

    /// One cell for each wave (or each few waves) of the battle, in two rows: how WAVE INFO was
    /// read and how STATS was. Trouble shows as a stretch of colour, where it began and ended.
    @ViewBuilder private var healthStrip: some View {
        let health = model.health(cells: max(10, width - 14))
        // A wave the game never showed (its Wave Skip card) is not one the readers missed.
        let marks = ["█", "▒", "×", "·", "╌"], names = ["by glyph", "by vote", "incomplete", "no reading", "skipped by the game"]
        let colours = [Palette.good, Palette.warn, Palette.bad, Palette.muted, Palette.rule]
        if health.waveInfo.isEmpty {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(" How each wave was read" + (health.per > 1 ? ": a cell is \(health.per) waves and shows the worst of them" : ": a cell is one wave"))
                    .foregroundStyle(Palette.muted).lineLimit(1)
                ForEach(Array([("Wave Info", health.waveInfo, health.waveInfoCounts), ("STATS", health.stats, health.statsCounts)].enumerated()), id: \.offset) { _, row in
                    if row.0 == "Wave Info" || !model.stats.isEmpty {
                        HStack(spacing: 0) {
                            Text(" " + fit(row.0, 10)).foregroundStyle(Palette.text)
                            ForEach(Array(runs(row.1).enumerated()), id: \.offset) { _, run in
                                Text(String(repeating: marks[run.state], count: run.count)).foregroundStyle(colours[run.state])
                            }
                        }
                        .lineLimit(1)
                        HStack(spacing: 0) {
                            Text(fit("", 11))
                            ForEach(0..<5, id: \.self) { state in
                                if state < 4 || row.2[state] > 0 {
                                    Text("\(marks[state]) \(row.2[state]) \(names[state])   ")
                                        .foregroundStyle(row.2[state] == 0 ? Palette.rule : state == 4 ? Palette.muted : colours[state])
                                }
                            }
                        }
                        .lineLimit(1)
                    }
                }
                HStack(spacing: 0) {
                    Text(fit("", 11) + "wave \(health.from)").foregroundStyle(Palette.muted)
                    Spacer(minLength: 1)
                    Text("wave \(health.to)").foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .frame(width: min(width, 11 + health.waveInfo.count))
            }
        }
    }

    /// Runs of the same state, so a row of the strip is a few pieces of text and not one a cell.
    private func runs(_ states: [Int]) -> [(state: Int, count: Int)] {
        var out: [(state: Int, count: Int)] = []
        for state in states {
            if let last = out.last, last.state == state { out[out.count - 1].count += 1 } else { out.append((state, 1)) }
        }
        return out
    }

    /// A chart of seconds by wave for the capture's graphs.
    private func secondsChart(_ title: String, _ lines: [(name: String, tone: BannerTone, points: [(wave: Int, value: Double)])]) -> some View {
        let last = lines.compactMap { $0.points.last?.wave }.max() ?? 0, first = lines.compactMap { $0.points.first?.wave }.min() ?? 0
        return lined(from: first, to: last) {
            LineChart(title,
                      series: lines.map { line in
                          let now = line.points.suffix(10).map { $0.value }
                          let recent = now.isEmpty ? "" : String(format: " %.1fs", now.reduce(0, +) / Double(now.count))
                          return LineChartSeries(line.name + recent, points: buckets(line.points, into: width - 10).map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: line.tone)
                      },
                      height: graphRows - 5, width: width - 4)
                .chartXAxis(.hidden)
                .chartBaseline(.zero)
        }
    }

    @ViewBuilder private var paceGraph: some View {
        if model.paces.count < 2 {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            secondsChart("Seconds each wave took, from when each was screenshotted (the figure after a name is its mean over the last ten)",
                         [("a wave", .info, model.paces)])
        }
    }

    @ViewBuilder private var visitGraph: some View {
        let visits = model.waves.compactMap { wave in wave.visitSeconds.map { (wave: wave.wave, value: $0) } }
        if visits.count < 2 {
            Text("  this run has no times for its visits to WAVE INFO (they are recorded under --stats, in runs made since this graph was added)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            // Both are seconds. The visit is the only time STATS is not being watched.
            secondsChart("Seconds away from STATS on each wave's visit to WAVE INFO, against the seconds the wave took",
                         [("a wave", .info, model.paces), ("away at WAVE INFO", .warning, visits)])
        }
    }

    @ViewBuilder private var delayGraph: some View {
        let delays = model.waves.compactMap { wave in wave.readSeconds.map { (wave: wave.wave, value: $0) } }
        if delays.count < 2 || model.replaying && delays.allSatisfy({ $0.value > 86_400 }) {
            Text("  this run has no times from screenshot to written row (recorded in runs made since this graph was added)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            secondsChart("Seconds from a wave's WAVE INFO screenshot to its row being written: the row waits for the wave to end, for its last count"
                         + (model.readingBehind > 0 ? " (\(model.readingBehind) waiting now)" : ""),
                         [("screenshot to row", .warning, delays)])
        }
    }

    /// The matcher converging: the share of readings that needed the vote should fall as drawings
    /// are learned. The count of drawings has its own scale (0 to its latest value), as its name says.
    @ViewBuilder private var learningGraph: some View {
        let complete = model.waves.filter { $0.complete }
        let counted = model.stats.filter { $0.complete }
        if complete.count < 2 {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            let plot = width - 10
            let learned = model.waves.compactMap { wave in wave.learned.map { (wave: wave.wave, value: Double($0)) } }
            let most = learned.map { $0.value }.max() ?? 0
            let lines: [LineChartSeries] = [
                LineChartSeries("Wave Info by vote", points: buckets(complete.map { ($0.wave, $0.reader == "vote" ? 100.0 : 0) }, into: plot)
                    .map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .info),
                counted.count < 2 ? nil : LineChartSeries("STATS by vote", points: buckets(counted.map { ($0.wave, $0.byGlyph ? 0 : 100.0) }, into: plot)
                    .map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .warning),
                most <= 0 ? nil : LineChartSeries("drawings learned 0→\(Int(most)) (own scale)", points: buckets(learned.map { ($0.wave, 100 * $0.value / most) }, into: plot)
                    .map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .success),
            ].compactMap { $0 }
            lined(from: complete.first!.wave, to: complete.last!.wave) {
                LineChart("Share of readings that needed the vote, in percent" + (model.waiting > 0 ? " (\(model.waiting) drawings wait for a second sighting)" : ""),
                          series: lines, height: graphRows - 5, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartYAxis(wholePercent)
                    .chartBaseline(.zero)
            }
        }
    }

    /// A percentage axis with whole-number ticks.
    private var wholePercent: LineChartYAxis { .values(count: 5, format: .number.precision(.fractionLength(0))) }

    /// The run by the hundred waves, in figures: how many enemies each hundred added, how many
    /// that is per unit of the panel's spawn rate, and each type's share of them beside the chance
    /// the panel gave it. The newest hundreds are shown, as many as there is room for.
    @ViewBuilder private var hundredsTable: some View {
        let rows = model.hundreds()
        if rows.isEmpty {
            Text("  this view needs the enemy counts from the STATS tab: run with --stats").foregroundStyle(Palette.muted)
        } else {
            let types = ordinaryTypes.filter { name in rows.contains { ($0.mix[name]?.seen ?? 0) > 0 || ($0.mix[name]?.panel ?? 0) > 0 } }
            VStack(alignment: .leading, spacing: 0) {
                Text(" The run by the hundred waves: enemies added (STATS), per unit of the panel's spawn rate, and each type's share seen / the panel's chance")
                    .foregroundStyle(Palette.muted).lineLimit(1)
                HStack(spacing: 0) {
                    Text(fit("  waves", 13) + fit("counted", 8, right: true) + fit("rate", 7, right: true) + fit("added", 9, right: true) + fit("per rate", 10, right: true))
                        .foregroundStyle(Palette.muted)
                    ForEach(types, id: \.self) { name in Text(fit(name, 14, right: true)).foregroundStyle(Palette.type(name)) }
                }
                .lineLimit(1)
                ForEach(Array(rows.suffix(max(1, graphRows - 3))), id: \.from) { row in
                    HStack(spacing: 0) {
                        Text(fit("  \(row.from)–\(row.from + 99)", 13))
                        // A hundred with waves missing is dimmed: its figures rest on fewer waves.
                        Text(fit(String(row.waves), 8, right: true)).foregroundStyle(row.waves < 100 ? Palette.muted : Palette.text)
                        Text(fit(String(format: "%.1f", row.rate), 7, right: true))
                        Text(fit(grouped(row.added), 9, right: true)).foregroundStyle(Palette.good)
                        Text(fit(row.ratio.map { String(format: "%.2f", $0) } ?? "", 10, right: true)).bold()
                        ForEach(types, id: \.self) { name in
                            Text(fit(row.mix[name].map { String(format: "%.1f / %.1f", $0.seen, $0.panel) } ?? "", 14, right: true))
                        }
                    }
                    .lineLimit(1)
                }
                if let run = model.overallRatio {
                    Text(String(format: "  the run so far: %.2f per rate unit over %d waves", run, model.gains.count)).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
        }
    }

    /// One enemy's WAVE INFO values over the battle: its health, attack, speed and mass, and the
    /// spawn rate. They differ by many orders of magnitude, so each line is drawn over its own
    /// range, from its lowest reading (0) to its highest (100); health and attack, which multiply,
    /// are placed by their logarithm. The legend gives each line's real first and last values.
    /// `,` and `.` go through the twelve types (it was Basic alone).
    @ViewBuilder private var waveInfoGraph: some View {
        let complete = model.waves.filter { $0.complete }
        let plotWidth = width - 10
        let type = enemyNames[min(max(0, model.infoType), enemyNames.count - 1)]
        // A wave's table has the type's five cells; a wave given without one has Basic's three.
        let cell: (WaveRecord, Int) -> String? = { wave, index in
            if let row = wave.table[type], row.count > index, !row[index].isEmpty { return row[index] }
            guard type == "Basic" else { return nil }
            return index == 1 ? wave.health : index == 2 ? wave.attack : index == 3 ? wave.speed : nil
        }
        let lines: [(name: String, tone: BannerTone, log: Bool, text: (WaveRecord) -> String?)] = [
            ("Health", .critical, true, { cell($0, 1) }),
            ("Attack", .warning, true, { cell($0, 2) }),
            ("Speed", .info, false, { cell($0, 3) }),
            ("Mass", .automatic, true, { cell($0, 4) }),
            ("Spawn rate", .success, false, { $0.spawnRate.map(String.init) }),
        ]
        let series: [LineChartSeries] = lines.compactMap { line in
            let points = complete.compactMap { wave -> (wave: Int, value: Double)? in
                guard let value = line.text(wave).flatMap(panelAmount), value > 0 else { return nil }
                return (wave.wave, line.log ? log10(value) : value)
            }
            guard points.count >= 2, let low = points.map({ $0.value }).min(), let high = points.map({ $0.value }).max(), high > low,
                  let first = complete.first.flatMap(line.text), let last = complete.last.flatMap(line.text) else { return nil }
            let scaled = buckets(points.map { ($0.wave, 100 * ($0.value - low) / (high - low)) }, into: plotWidth)
            return LineChartSeries("\(line.name) \(first)→\(last)" + (line.log ? " (log)" : ""),
                                   points: scaled.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: line.tone)
        }
        if series.isEmpty {
            Text("  \(type): not enough readings yet, or its values have not moved ( ,  . another enemy)").foregroundStyle(Palette.muted)
        } else {
            lined(from: complete.first!.wave, to: complete.last!.wave) {
                LineChart("WAVE INFO values for \(type) by wave ( ,  . another enemy), each line over its own range: the legend gives its first and last values",
                          series: series, height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
            }
        }
    }

    /// The elites' and the fleets' chances by wave. The three of a group share one chance as a
    /// rule and are then one line; a group whose three differ has a line for each.
    @ViewBuilder private var rareChancesGraph: some View {
        let complete = model.waves.filter { $0.complete }
        let plotWidth = width - 10
        let tones: [BannerTone] = [.info, .warning, .critical, .success, .automatic]
        let lines: [(name: String, of: String)] = chanceGroups.flatMap { group -> [(name: String, of: String)] in
            let alike = complete.allSatisfy { wave in Set(group.names.map { wave.chances[$0] ?? 0 }).count == 1 }
            return alike ? [(group.label, group.names[0])] : group.names.map { ($0, $0) }
        }.filter { line in complete.contains { ($0.chances[line.of] ?? 0) > 0 } }
        if complete.count < 2 {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else if lines.isEmpty {
            Text("  no elite or fleet has had a chance in this battle yet").foregroundStyle(Palette.muted)
        } else {
            lined(from: complete.first!.wave, to: complete.last!.wave) {
                LineChart("Elite and fleet spawn chances by wave, in percent",
                          series: lines.enumerated().map { index, line in
                              let points = buckets(complete.map { ($0.wave, $0.chances[line.of] ?? 0) }, into: plotWidth)
                              let now = complete.last?.chances[line.of].map { " " + percent($0) + "%" } ?? ""
                              return LineChartSeries(line.name + now, points: points.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: tones[index % tones.count])
                          },
                          height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartBaseline(.zero)
            }
        }
    }

    /// The enemy level skips and the active enemies, by wave: the footer of WAVE INFO, which was
    /// shown for the newest wave only.
    @ViewBuilder private var skipsGraph: some View {
        let complete = model.waves.filter { $0.complete }
        let plotWidth = width - 10
        let lines: [(name: String, tone: BannerTone, value: (WaveRecord) -> Int?)] = [
            ("attack skips", .warning, { $0.attackSkips }), ("health skips", .critical, { $0.healthSkips }), ("active enemies", .info, { $0.activeEnemies }),
        ]
        let series: [LineChartSeries] = lines.compactMap { line in
            let points = complete.compactMap { wave in line.value(wave).map { (wave: wave.wave, value: Double($0)) } }
            guard points.count >= 2 else { return nil }
            return LineChartSeries("\(line.name) \(Int(points.last!.value))", points: buckets(points, into: plotWidth).map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: line.tone)
        }
        if series.isEmpty {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            lined(from: complete.first!.wave, to: complete.last!.wave) {
                LineChart("Enemy attack and health level skips so far, and the enemies active, by wave (WAVE INFO's footer)",
                          series: series, height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .chartBaseline(.zero)
            }
        }
    }

    // MARK: Upgrades, gems, passes, battles

    /// A line of plain facts for the text views: muted, cut to the width.
    private func factLine(_ text: String, _ colour: Color = Palette.muted) -> some View {
        Text(" " + text).foregroundStyle(colour).lineLimit(1).frame(width: width, alignment: .leading)
    }

    /// What --upgrades has bought: the preset in use and why, the cash, what the list waits
    /// for, each upgrade bought, and the last visits. (All of it was in events.jsonl and the
    /// log; the dashboard had one line a visit.)
    @ViewBuilder private var upgradesView: some View {
        let tally = model.upgrades
        if tally.isEmpty {
            Text(model.replaying ? "  this run bought no upgrades" : "  no upgrades are being bought: run with --stats --upgrades auto (see upgrade-presets.example.json)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            let cash = (tally.cash ?? model.next.exportCash).map { "cash $" + abbreviated($0) + ((tally.cash != nil ? tally.cashWave : nil).map { " at wave \($0)" } ?? "") }
            let head = [tally.preset.map { "preset \($0)" } ?? "no preset", tally.presetWhy, cash,
                        model.next.exportAt.map { "the game's next export " + until($0) }].compactMap { $0 }.joined(separator: " · ")
            let sums = "\(tally.visits) visit\(tally.visits == 1 ? "" : "s") · \(tally.levels) levels for $\(abbreviated(tally.cost))"
                + (model.pauses.visits > 0 ? " · the game paused \(ageText(model.pauses.visitSeconds)) for them" : "")
                + (tally.waiting.map { " · waiting for: " + $0 } ?? "")
            let tableWidth = min(width, 78)
            let rows = Array(tally.rows.suffix(max(1, graphRows - 3)))
            let visits = Array(tally.recent.suffix(max(1, graphRows - 3)).reversed())
            VStack(alignment: .leading, spacing: 0) {
                factLine(head, tally.preset == nil ? Palette.warn : Palette.text)
                factLine(sums)
                HStack(alignment: .top, spacing: 1) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(" " + fit("upgrade", 26) + fit("bought", 8, right: true) + fit("level", 8, right: true) + fit("spent", 12, right: true) + fit("last", 8, right: true))
                            .foregroundStyle(Palette.muted).lineLimit(1)
                        ForEach(rows) { row in
                            HStack(spacing: 0) {
                                Text(" " + fit(row.stat, 26))
                                Text(fit("+\(row.levels)", 8, right: true)).foregroundStyle(row.levels > 0 ? Palette.good : Palette.muted).bold(row.levels > 0)
                                Text(fit(row.level.map(String.init) ?? "", 8, right: true))
                                Text(fit("$" + abbreviated(row.cost), 12, right: true))
                                Text(fit(row.wave.map { "W\($0)" } ?? "", 8, right: true)).foregroundStyle(Palette.muted)
                                if let note = row.note { Text("  " + note).foregroundStyle(Palette.warn) }
                            }
                            .lineLimit(1)
                        }
                        if rows.isEmpty { Text(" nothing bought yet").foregroundStyle(Palette.muted) }
                    }
                    .frame(width: tableWidth, alignment: .topLeading)
                    if width - tableWidth >= 40 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(fit("visit", 8) + fit("levels", 8, right: true) + fit("cost", 11, right: true) + fit("paused", 8, right: true) + "  why")
                                .foregroundStyle(Palette.muted).lineLimit(1)
                            ForEach(Array(visits.enumerated()), id: \.offset) { _, visit in
                                Text(fit(visit.wave.map { "W\($0)" } ?? "", 8) + fit("+\(visit.levels)", 8, right: true) + fit("$" + abbreviated(visit.cost), 11, right: true)
                                     + fit(String(format: "%.0fs", visit.seconds), 8, right: true) + "  " + visit.why)
                                    .foregroundStyle(visit.levels > 0 ? Palette.text : Palette.muted).lineLimit(1)
                            }
                        }
                        .frame(width: width - tableWidth - 1, alignment: .topLeading)
                    }
                }
            }
        }
    }

    /// The gems the run has taken, and the looks made for them.
    @ViewBuilder private var gemsView: some View {
        let gems = model.gemLog
        if gems.looks == 0, gems.floatingTaken == 0, gems.floatingMisses == 0 {
            Text(model.replaying ? "  this run made no looks for gems" : "  no gems are being looked for: run with --stats --gems")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                factLine("◆ +\(model.gemsGained) gems this run" + (model.gemsNow.map { " (\($0) now)" } ?? "")
                         + (model.next.adGemAt.map { " · the next look for the ad gem " + until($0) } ?? ""), Palette.accent)
                factLine("ad gem: \(gems.adClaims) claimed, +\(gems.adGems) gems, in \(gems.looks) looks · floating gem: \(gems.floatingTaken) tapped, +\(gems.floatingGems) gems, "
                         + "\(gems.floatingMisses) looks found none")
                ForEach(Array(gems.recent.suffix(max(1, graphRows - 2)).reversed().enumerated()), id: \.offset) { _, entry in
                    Text(" " + fit(entry.wave.map { "W\($0)" } ?? "", 8) + entry.text).lineLimit(1)
                }
            }
        }
    }

    /// One section of the STATS list across the battle's passes through it: each row as first
    /// read, at the pass before, and now, with what it gained between those two and at what rate.
    /// (Every pass was kept in stats-sections.jsonl; only the newest was shown.)
    @ViewBuilder private var trendsView: some View {
        let sections = model.trendSections
        if sections.isEmpty {
            Text(model.stats.isEmpty ? "  this view needs the STATS tab: run with --stats"
                : "  no pass through the whole STATS list has been made in this battle yet (--stats-sweep 5 makes one every five minutes)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            let index = min(max(0, model.trendSection), sections.count - 1)
            let rows = model.trend(section: sections[index])
            let label = max(18, min(34, width - 66))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(" section \(index + 1) of \(sections.count) ( ,  . ): ").foregroundStyle(Palette.accent)
                    Text(sections[index]).bold()
                    Text("   pass \(model.sweeps.count) of this battle" + (model.latestSweep?.wave.map { ", at wave \($0)" } ?? "")
                         + (model.sweeps.count < 2 ? ": a second pass will show what each row gained" : "")).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
                Text(" " + fit("row", label) + fit("first pass", 13, right: true) + fit("pass before", 13, right: true) + fit("now", 13, right: true)
                     + fit("gained", 12, right: true) + fit("an hour", 12, right: true)).foregroundStyle(Palette.muted).lineLimit(1)
                ForEach(Array(rows.prefix(max(1, graphRows - 2)).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        Text(" " + fit(row.label, label)).foregroundStyle(Palette.muted)
                        Text(fit(row.first, 13, right: true)).foregroundStyle(Palette.muted)
                        Text(fit(row.before, 13, right: true)).foregroundStyle(Palette.muted)
                        Text(fit(row.now, 13, right: true)).bold()
                        Text(fit(row.gained.map { $0 > 0 ? "+" + abbreviated($0) : "" } ?? "", 12, right: true)).foregroundStyle(Palette.good)
                        Text(fit(row.perHour.map { $0 > 0 ? abbreviated($0) : "" } ?? "", 12, right: true))
                    }
                    .lineLimit(1)
                }
            }
        }
    }

    /// Every battle of the run: a run made with --auto-restart has several, and the graphs are
    /// of the one in hand only.
    @ViewBuilder private var battlesView: some View {
        let battles = Array(model.battles.suffix(max(1, graphRows - 1)))
        if battles.isEmpty {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(" " + fit("battle", 8) + fit("tier", 5, right: true) + fit("waves", 13, right: true) + fit("read", 7, right: true) + fit("skipped", 9, right: true)
                     + fit("time", 10, right: true) + fit("enemies", 12, right: true) + fit("coins", 11, right: true) + fit("gems", 6, right: true)
                     + fit("upgrades", 18, right: true) + "  ended").foregroundStyle(Palette.muted).lineLimit(1)
                ForEach(battles) { battle in
                    let current = battle.id == model.battles.last?.id
                    HStack(spacing: 0) {
                        Text(" " + fit("\(battle.id)" + (current ? " ◂" : ""), 8)).bold(current)
                        Text(fit(String(battle.tier), 5, right: true))
                        Text(fit("\(battle.firstWave)–\(battle.lastWave)", 13, right: true))
                        Text(fit(String(battle.rows), 7, right: true))
                        Text(fit(battle.skipped > 0 ? String(battle.skipped) : "", 9, right: true)).foregroundStyle(Palette.muted)
                        Text(fit(elapsed(battle.seconds), 10, right: true))
                        Text(fit(battle.enemies ?? "", 12, right: true))
                        Text(fit(battle.coins ?? "", 11, right: true)).foregroundStyle(Palette.good)
                        Text(fit(battle.gems > 0 ? "+\(battle.gems)" : "", 6, right: true)).foregroundStyle(Palette.accent)
                        Text(fit(battle.upgradeLevels > 0 ? "+\(battle.upgradeLevels) $\(abbreviated(battle.upgradeCost))" : "", 18, right: true))
                        Text("  " + (battle.endedAt.map { "at wave \($0)" + (battle.endedBy.map { ", \($0)" } ?? "") } ?? (current && !model.replaying ? "under way" : "")))
                            .foregroundStyle(battle.endedAt == nil ? Palette.muted : Palette.warn)
                    }
                    .lineLimit(1)
                }
            }
        }
    }

    /// What became of the battle's waves, what the tool paused the game for, and the disk: the
    /// last of the Capture view's pages.
    @ViewBuilder private var accountView: some View {
        let pauses = model.pauses
        let skipped = model.skippedThisBattle, unread = model.unreadThisBattle
        let told = model.waves.contains { $0.skippedBefore != nil }
        VStack(alignment: .leading, spacing: 0) {
            factLine("waves of this battle: \(model.waves.count) read"
                     + (told ? " · \(skipped) the game never showed (its Wave Skip card)" + (model.gameSkipped.map { "; its own count at the last sweep: \($0)" } ?? "")
                        : " · this run's rows do not say which wave numbers the game skipped"), Palette.text)
            factLine(unread > 0 ? "\(unread) wave\(unread == 1 ? "" : "s") the game showed \(unread == 1 ? "has" : "have") no row: lower --speed if this grows"
                     : told ? "every wave the game showed has a row" : "", unread > 0 ? Palette.warn : Palette.good)
            factLine("the game paused for the tool: \(pauses.sweeps) sweep\(pauses.sweeps == 1 ? "" : "s") of STATS, \(ageText(pauses.sweepSeconds))"
                     + " · \(pauses.visits) visit\(pauses.visits == 1 ? "" : "s") to the upgrade panel, \(ageText(pauses.visitSeconds))"
                     + (model.pausedShare.map { String(format: " · %.0f%% of the run", 100 * $0) } ?? ""))
            if let free = model.next.freeGB {
                factLine(String(format: "disk: %.1f GB free", free) + (model.next.folderMB.map { String(format: " · this run's folder holds %.0f MB", $0) } ?? ""),
                         free < lowDiskGigabytes ? Palette.bad : Palette.muted)
            }
            factLine("text recognition: " + (model.next.recogniserFailing ? "failing" : "answering")
                     + (max(model.relaunches, model.next.relaunches) > 0 ? " · the tool has been started again \(max(model.relaunches, model.next.relaunches)) time(s) this run" : ""),
                     model.next.recogniserFailing ? Palette.bad : Palette.muted)
        }
    }

    /// A line chart with the waves it covers written under it. (The chart's own axis labels are
    /// cut off at its right edge, so they are hidden.)
    private func lined<Chart: View>(from first: Int, to last: Int, width: Int? = nil, @ViewBuilder _ chart: () -> Chart) -> some View {
        let width = width ?? self.width
        return VStack(alignment: .leading, spacing: 0) {
            chart()
            HStack(spacing: 0) {
                Text("       wave \(first)").foregroundStyle(Palette.muted)
                Spacer(minLength: 1)
                Text("wave \(last)").foregroundStyle(Palette.muted)
            }
            .lineLimit(1)
            .frame(width: width - 5)
        }
    }

    // MARK: Events and last waves

    private var events: some View {
        let shown = model.events.suffix(bottomRows).reversed()
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "EVENTS", width: leftWidth)
            if shown.isEmpty {
                Text(" nothing has changed yet").foregroundStyle(Palette.muted)
            } else {
                Timeline(shown.map { event in
                    TimelineEntry((event.wave.map { "W\($0) " } ?? "") + event.text,
                                  tone: event.kind == .problem ? .critical : event.kind == .warning ? .warning : event.kind == .change ? .info
                                      : event.kind == .game ? .automatic : .success)
                })
            }
        }
        .frame(width: leftWidth, height: bottomRows + 1, alignment: .topLeading)
    }

    // MARK: Log

    /// The tail of the log: every line the tool says, as capture.log has it. `l` narrows it to the
    /// lines about the readers (what a vote read, what was noted for training, what was learned).
    private var logPanel: some View {
        let all = model.shownLog
        let scroll = min(model.logScroll, max(0, all.count - logRows))
        let end = all.count - scroll
        let lines = Array(all[max(0, end - logRows)..<end])
        let title = model.logFilter == .readers ? "LOG · votes and training only" : "LOG · everything"
        let place = all.isEmpty ? "no lines yet" : "lines \(max(1, end - logRows + 1))–\(end) of \(all.count)" + (scroll > 0 ? " (scrolled back)" : "")
        let info = " \(place) · l filter · ↑↓ scroll · \(model.folder.split(separator: "/").suffix(1).joined())/capture.log "
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("─ ").foregroundStyle(Palette.rule)
                Text(title).bold().foregroundStyle(Palette.accent)
                Text(" " + String(repeating: "─", count: max(1, width - title.count - info.count - 4)) + " ").foregroundStyle(Palette.rule)
                Text(info).foregroundStyle(scroll > 0 ? Palette.warn : Palette.muted)
            }
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
            ForEach(lines) { line in
                logLine(line)
            }
        }
        .frame(width: width, height: logRows + 1, alignment: .topLeading)
    }

    @ViewBuilder private func logLine(_ line: LogLine) -> some View {
        let text = line.text.hasPrefix("          ") ? String(line.text.dropFirst(8)) : line.text
        switch line.kind {
        case .wave:
            // The readers are named last on a wave's line: light them when a vote was needed.
            if let cut = text.range(of: " │ ", options: .backwards) {
                let tail = String(text[cut.upperBound...])
                HStack(spacing: 0) {
                    Text(" " + String(text[..<cut.upperBound])).foregroundStyle(Palette.text)
                    Text(tail).foregroundStyle(tail.contains("incomplete") ? Palette.bad : tail.contains("vote") || tail.contains("▲") ? Palette.warn : Palette.muted)
                }
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
            } else {
                Text(" " + text).lineLimit(1).frame(width: width, alignment: .leading)
            }
        default:
            Text(" " + text)
                .foregroundStyle(line.kind == .learned ? Palette.good : line.kind == .vote ? Palette.warn
                    : line.kind == .warning ? Palette.warn : line.kind == .problem ? Palette.bad : Palette.muted)
                .bold(line.kind == .learned)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
    }

    /// The newest waves. Under --stats each has what it added, by type, the coins it earned and
    /// how long it lasted; the chances, which stand for hundreds of waves at a time, are in THIS
    /// WAVE and the Wave Info views. A capture without STATS has only the chances, and shows them.
    @ViewBuilder private var lastWaves: some View {
        if model.stats.isEmpty { lastWavesByChance } else { lastWavesByGain }
    }

    private var lastWavesByGain: some View {
        let rows = model.waves.suffix(bottomRows).reversed()
        let gainByWave = Dictionary(model.gains.suffix(bottomRows + 8).map { ($0.wave, $0) }, uniquingKeysWith: { $1 })
        let statsReader = Dictionary(model.stats.suffix(bottomRows + 4).map { ($0.wave, !$0.complete ? "✗" : $0.byGlyph ? "glyph" : "vote") },
                                     uniquingKeysWith: { $1 })
        // The coins each wave earned, from the last few counts only: the whole series is the Coins view's.
        let coinsByWave: [Int: Double] = {
            guard let key = model.coinsKey else { return [:] }
            let recent = model.stats.suffix(bottomRows + 8).compactMap { reading in reading.more[key].flatMap(figureAmount).map { (wave: reading.wave, value: $0) } }
            var out: [Int: Double] = [:]
            for (before, after) in zip(recent, recent.dropFirst()) where after.wave > before.wave && after.value >= before.value {
                out[after.wave] = (after.value - before.value) / Double(after.wave - before.wave)
            }
            return out
        }()
        let secondsByWave = Dictionary(model.paces.suffix(bottomRows + 4).map { ($0.wave, $0.value) }, uniquingKeysWith: { $1 })
        let roomy = rightWidth >= 78
        let header = fit("wave", 6, right: true) + fit("skip", 5, right: true) + fit("added", 7, right: true)
            + mainTypes.map { fit($0 == "Ranged" ? "Rngd" : $0, 6, right: true) }.joined()
            + (roomy ? fit("coins", 10, right: true) + fit("secs", 6, right: true) : "") + fit("rate", 5, right: true) + "  read by"
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "LAST WAVES", width: rightWidth, note: "")
            Text(header).foregroundStyle(Palette.muted).lineLimit(1)
            ForEach(Array(rows.prefix(bottomRows - 1)), id: \.wave) { wave in
                let gain = gainByWave[wave.wave]
                HStack(spacing: 0) {
                    Text(fit(String(wave.wave), 6, right: true)).bold()
                    // Wave numbers the game never showed before this one (its Wave Skip card).
                    Text(fit((wave.skippedBefore ?? 0) > 0 ? "⤼\(wave.skippedBefore!)" : "", 5, right: true)).foregroundStyle(Palette.muted)
                    Text(fit(gain.map { "+" + grouped($0.total) } ?? "", 7, right: true)).foregroundStyle(Palette.good).bold()
                    ForEach(mainTypes, id: \.self) { name in
                        Text(fit(gain?.parts[name].map { "+" + grouped($0) } ?? "", 6, right: true)).foregroundStyle(Palette.type(name))
                    }
                    if roomy {
                        Text(fit(coinsByWave[wave.wave].flatMap { $0 > 0 ? "+" + abbreviated($0) : nil } ?? "", 10, right: true)).foregroundStyle(Palette.warn)
                        Text(fit((wave.seconds ?? secondsByWave[wave.wave]).map { String(format: "%.1f", $0) } ?? "", 6, right: true)).foregroundStyle(Palette.muted)
                    }
                    Text(fit(wave.spawnRate.map(String.init) ?? "?", 5, right: true))
                    Text("  ")
                    Text(wave.reader + "/" + (statsReader[wave.wave] ?? "—"))
                        .foregroundStyle(wave.reader == "vote" || !["glyph", nil].contains(statsReader[wave.wave]) ? Palette.warn : Palette.muted)
                    if !wave.complete { Text("  ✗ incomplete").bold().foregroundStyle(Palette.bad) }
                    if wave.stale != nil { Text("  ⚠ stale").foregroundStyle(Palette.warn) }
                }
                .lineLimit(1)
            }
        }
        .frame(width: rightWidth, height: bottomRows + 1, alignment: .topLeading)
    }

    private var lastWavesByChance: some View {
        let rows = model.waves.suffix(bottomRows).reversed()
        // Protector has a column once it has a chance, where there is the width for one.
        let protector = rightWidth >= 68 && rows.contains { ($0.chances["Protector"] ?? 0) > 0 }
        let types = mainTypes + (protector ? ["Protector"] : [])
        // The header is built from the widths the rows use. A chance has six columns: "13.33"
        // in five ran into the one before it.
        let header = fit("wave", 6, right: true) + types.map { fit($0 == "Ranged" ? "Rngd" : $0 == "Protector" ? "Prot" : $0, 6, right: true) }.joined()
            + fit("rate", 5, right: true) + fit("speed", 6, right: true) + "  read by"
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "LAST WAVES", width: rightWidth)
            Text(header).foregroundStyle(Palette.muted).lineLimit(1)
            ForEach(Array(rows.prefix(bottomRows - 1)), id: \.wave) { wave in
                HStack(spacing: 0) {
                    Text(fit(String(wave.wave), 6, right: true)).bold()
                    ForEach(types, id: \.self) { name in
                        Text(fit(wave.chances[name].map(percent) ?? "?", 6, right: true))
                            .foregroundStyle(wave.chances[name] == 0 ? Palette.muted : Palette.type(name))
                    }
                    Text(fit(wave.spawnRate.map(String.init) ?? "?", 5, right: true))
                    Text(fit(wave.speed, 6, right: true)).foregroundStyle(Palette.muted)
                    Text("  ")
                    Text(wave.reader).foregroundStyle(wave.reader == "vote" ? Palette.warn : Palette.muted)
                    if !wave.complete { Text("  ✗ incomplete").bold().foregroundStyle(Palette.bad) }
                    if wave.stale != nil { Text("  ⚠ stale").foregroundStyle(Palette.warn) }
                }
                .lineLimit(1)
            }
        }
        .frame(width: rightWidth, height: bottomRows + 1, alignment: .topLeading)
    }

    // MARK: Coins and the whole STATS list

    /// What the battle is earning: the rows of the STATS tab's other sections that are read
    /// with every count (its coins, and the orbs' kills). Each is shown as the tab writes it,
    /// with what it has gained lately; the coins earned are also drawn wave by wave.
    @ViewBuilder private var coinsView: some View {
        let keys = model.moreKeys
        if keys.isEmpty {
            Text(model.stats.isEmpty ? "  this view needs the rows beside the enemy counts on the STATS tab: run with --stats"
                : "  this run kept no rows from the STATS tab's other sections (they are kept in runs made since this view was added)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            let gains = keys.first { $0.hasSuffix("/Coins Earned") }.map { model.moreGains($0) } ?? []
            let tableWidth = 54
            if wide, gains.count >= 2 {
                HStack(alignment: .top, spacing: 1) {
                    coinsTable(keys).frame(width: tableWidth, alignment: .topLeading)
                    coinsChart(gains, width: width - tableWidth - 1)
                }
            } else {
                coinsTable(keys)
            }
        }
    }

    private func coinsTable(_ keys: [String]) -> some View {
        let rows = keys.prefix(max(1, graphRows - 1)).map { key in (key: key, now: model.moreNow(key)) }
        let over = rows.compactMap { $0.now?.over }.max() ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            Text(" " + fit("STATS row, as written", 24) + fit("now", 14, right: true) + fit(over > 0 ? "last \(over) waves" : "", 15, right: true))
                .foregroundStyle(Palette.muted).lineLimit(1)
            ForEach(rows, id: \.key) { row in
                HStack(spacing: 0) {
                    // A row whose heading was off the screenshot has no section to name.
                    Text(" " + fit(row.key.hasPrefix("?/") ? String(row.key.dropFirst(2)) : row.key, 24))
                    Text(fit(row.now?.text ?? "?", 14, right: true)).bold()
                    Text(fit(row.now?.gained.map { "+" + abbreviated($0) } ?? "", 15, right: true))
                        .foregroundStyle((row.now?.gained ?? 0) > 0 ? Palette.good : Palette.muted)
                }
                .lineLimit(1)
            }
        }
    }

    /// Coins earned per wave. The axis is in the unit the largest value is written in.
    private func coinsChart(_ gains: [(wave: Int, value: Double)], width: Int) -> some View {
        let series = buckets(gains, into: width - 10)
        let top = series.map { $0.value }.max() ?? 0
        let suffixes = ["", "K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D"]
        let step = top >= 1000 ? min(suffixes.count - 1, Int(log10(top) / 3)) : 0
        let unit = pow(1000, Double(step))
        let recent = gains.suffix(10).map { $0.value }
        let now = recent.isEmpty ? "" : " " + abbreviated(recent.reduce(0, +) / Double(recent.count))
        return lined(from: series.first!.wave, to: gains.last!.wave, width: width) {
            LineChart("Coins earned per wave" + (step > 0 ? ", in \(suffixes[step])" : "") + " (STATS: Coins Earned, one reading to the next)",
                      series: [LineChartSeries("coins per wave" + now, points: series.map { LineChartPoint(x: Double($0.wave), y: $0.value / unit) }, tone: .warning)],
                      height: graphRows - 4, width: width - 4)
                .chartXAxis(.hidden)
                .chartBaseline(.zero)
        }
    }

    /// One line of the Battle stats view: a section's heading, or a row and its figure.
    private struct SweepLine {
        var heading = false
        var label = ""
        var value = ""
    }

    private let sweepColumnWidth = 46

    /// The newest sweep set out in columns, a page at a time: each page is as many columns as
    /// the width has room for, each as tall as the graph area less its title.
    private var sweepPages: [[[SweepLine]]] {
        guard let sweep = model.latestSweep else { return [] }
        let height = max(3, graphRows - 1)
        var columns: [[SweepLine]] = [[]]
        for section in sweep.sections {
            // A gap before the section, and no heading left alone at the foot of a column.
            if !columns[columns.count - 1].isEmpty { columns[columns.count - 1].append(SweepLine()) }
            if columns[columns.count - 1].count > height - 2 { columns.append([]) }
            columns[columns.count - 1].append(SweepLine(heading: true, label: section.name))
            for row in section.rows {
                if columns[columns.count - 1].count >= height { columns.append([]) }
                columns[columns.count - 1].append(SweepLine(label: row.label, value: row.value))
            }
        }
        let perPage = max(1, width / sweepColumnWidth)
        return stride(from: 0, to: columns.count, by: perPage).map { Array(columns[$0..<min(columns.count, $0 + perPage)]) }
    }

    private var sweepPageCount: Int { sweepPages.count }

    /// Every section of the STATS list as the last pass through it read them.
    @ViewBuilder private var battleStatsView: some View {
        let pages = sweepPages
        if pages.isEmpty {
            Text(model.stats.isEmpty ? "  this view needs the STATS tab: run with --stats"
                : "  no pass through the whole STATS list has been made in this battle yet (the capture makes one from time to time)")
                .foregroundStyle(Palette.muted).lineLimit(1)
        } else {
            let page = min(model.sweepPage, pages.count - 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    // The page comes first: it is what a narrow terminal must not cut off.
                    if pages.count > 1 { Text(" page \(page + 1) of \(pages.count) ( ,  . )").foregroundStyle(Palette.accent) }
                    Text(" The whole STATS list as written" + (model.latestSweep?.wave.map { ", at wave \($0)" } ?? "")
                        + ": pass \(model.sweeps.count) of this battle. A figure that was misread is lit.").foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(pages[page].enumerated()), id: \.offset) { _, column in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(column.enumerated()), id: \.offset) { _, line in
                                if line.heading {
                                    Text(" " + fit(line.label, sweepColumnWidth - 2)).bold().foregroundStyle(Palette.accent).lineLimit(1)
                                } else {
                                    HStack(spacing: 0) {
                                        Text(" " + fit(line.label, sweepColumnWidth - 16)).foregroundStyle(Palette.muted)
                                        // A figure in none of the forms the list writes was misread ("$169 82M").
                                        Text(fit(line.value, 13, right: true))
                                            .foregroundStyle(FigureFormat.of(FigureFormat.compact(line.value)) == nil ? Palette.warn : Palette.text)
                                    }
                                    .lineLimit(1)
                                }
                            }
                        }
                        .frame(width: sweepColumnWidth, alignment: .topLeading)
                    }
                }
            }
        }
    }
}

// MARK: - The app

struct DashboardApp: App {
    nonisolated init() {}

    var body: some Scene {
        // The library's own exit keys are off: q and Ctrl-C are handled above, so the capture loop
        // can finish its look and the closing totals can be printed.
        WindowGroup {
            DashboardView().environment(dashboardModel)
        }
        .exitOnKeys([])
    }
}

/// Runs `work` on its own thread under the dashboard. Never returns: when the work ends, the
/// program exits, the terminal is given back, and the closing lines are printed as ordinary text.
///
/// The library (SwiftTUI 0.26.0) keeps its wake handler in a lock and reads it with
/// `withLockUnchecked { $0 }`, which writes the closure back wrapped in two more thunks on every
/// read. The handler so gets two calls deeper each time the dashboard is redrawn, and both
/// calling it and freeing it recurse that deep.
///
/// So the library is never asked to close. Closing it frees the handler, and after a run of an
/// hour or two that overran the main thread's stack: a segmentation fault in its
/// `FrameScheduler.setWakeHandler`, before the screen was restored or the closing totals printed.
/// The program exits with the dashboard still standing instead.
///
/// Calling the handler overruns the stack too, in the middle of a run, after some hours more.
/// `./capture` runs the tool with a 64 MB main-thread stack to put that off, and starts the tool
/// again when it happens. The library restores the terminal
/// from a handler it registers with `atexit` when it takes the screen; the handler registered
/// here is older, so it runs after that one and prints onto the restored screen.
func runUnderDashboard(_ work: @escaping @Sendable () -> Void) -> Never {
    atexit { printClosingLines() }
    // The library's own switch for reduced motion: effects and transitions show the plain view.
    if options.noMotion || environment["NO_COLOR"] != nil { setenv("SWIFTTUI_REDUCE_MOTION", "1", 1) }
    let thread = Thread {
        autoreleasepool { work() }
        endProgram(0)
    }
    // The capture code ran on the main thread before, with its 8 MB stack.
    thread.stackSize = 64 << 20
    thread.start()
    Task { @MainActor in
        var configuration = RuntimeConfiguration()
        configuration.companion = .off
        do {
            try await TerminalRunner.run(DashboardApp(), configuration: configuration)
        } catch {
            reportFailure("the dashboard could not start: \(error). Run again with --plain.")
        }
        // The library closed by itself (the terminal went away, or it could not start).
        finishAfterDashboard(screenRestored: true)
    }
    // The main thread stays and serves the main queue itself. (`dispatchMain()` would retire it and
    // hand the queue to worker threads, whose stacks are a sixteenth the size: drawing a large
    // terminal's view tree overran one.)
    while true { CFRunLoopRun() }
}

/// The dashboard as text, drawn once at a given size with no terminal. For checking it offline.
@MainActor func renderDashboard(width: Int, height: Int) -> String {
    RenderOnce.render(DashboardView(fixedSize: CellSize(width: width, height: height)).environment(dashboardModel), width: width,
                      isStdoutTTY: ProcessInfo.processInfo.environment["NO_COLOR"] == nil)
}

// MARK: - Replay

/// Reads a finished run's folder back into wave and STATS records, in the order they were taken.
func loadRun(_ folder: String) -> [(wave: WaveRecord, stats: StatsRecord?)] {
    guard let text = try? String(contentsOfFile: "\(folder)/readings.jsonl", encoding: .utf8) else {
        fail("--replay needs a run's folder with readings.jsonl in it; \(folder) has none")
    }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    func chance(_ text: String?) -> Double? { text.flatMap { $0.hasSuffix("%") ? Double($0.dropLast()) : nil } }
    var out: [(WaveRecord, StatsRecord?)] = []
    for line in text.split(whereSeparator: \.isNewline) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let tier = object["tier"] as? Int, let waveNumber = object["panelWave"] as? Int else { continue }
        var wave = WaveRecord(tier: tier, wave: waveNumber)
        let enemies = object["enemies"] as? [String: [String: String]] ?? [:]
        for (name, row) in enemies {
            if let value = chance(row["chance"]) { wave.chances[name] = value }
            wave.table[name] = columnNames.map { row[$0] ?? "" }
        }
        wave.speed = enemies["Basic"]?["speed"] ?? "?"
        wave.health = enemies["Basic"]?["health"]
        wave.attack = enemies["Basic"]?["attack"]
        wave.spawnRate = object["spawnRate"] as? Int
        wave.attackSkips = object["attackSkips"] as? Int
        wave.healthSkips = object["healthSkips"] as? Int
        wave.activeEnemies = object["activeEnemies"] as? Int
        wave.visitSeconds = object["tabVisitSeconds"] as? Double
        wave.readSeconds = object["readSeconds"] as? Double
        wave.learned = object["learned"] as? Int
        wave.seconds = object["waveSeconds"] as? Double
        // A run made since the rows said so has the field's absence mean none; one made before has no rows that say.
        if object["battle"] != nil { wave.skippedBefore = object["wavesSkippedBefore"] as? Int ?? 0 }
        if object["stale"] as? Bool == true { wave.stale = object["headerWave"] as? Int ?? waveNumber }
        wave.complete = object["complete"] as? Bool ?? false
        wave.reader = (object["reader"] as? String) == "match" ? "glyph" : "vote"
        if let at = (object["capturedAt"] as? String).flatMap({ formatter.date(from: $0) }) { wave.at = at }
        var stats: StatsRecord? = nil
        if let texts = object["stats"] as? [String: String] {
            // Runs written before the row named its STATS reader count as read by glyph.
            var record = StatsRecord(wave: waveNumber, byGlyph: (object["statsReader"] as? String) != "vote", atEnd: (object["statsAt"] as? String) == "end")
            for (name, value) in texts { record.take(name, value) }
            record.more = object["statsMore"] as? [String: String] ?? [:]
            stats = record
        }
        out.append((wave, stats))
    }
    return out
}

/// What a run kept beside its readings: a pass through the STATS list, or an event.
enum ReplayExtra: Sendable {
    case sweep(SweepRecord)
    case event(GameEvent)
    /// An event as the dashboard counts it (every event; `event` is only the news).
    case facts(EventFacts)
}

/// One wave of a run being played back, with what happened before it (since the wave before)
/// and, for the run's last wave, after it.
struct ReplayStep: Sendable {
    var before: [ReplayExtra] = []
    var wave: WaveRecord
    var stats: StatsRecord?
    var after: [ReplayExtra] = []
}

/// The run's events.jsonl and stats-sections.jsonl, in the order they happened. A run made
/// before either was kept has none.
func loadExtras(_ folder: String) -> [(at: Date, extra: ReplayExtra)] {
    func lines(_ file: String) -> [[String: Any]] {
        guard let text = try? String(contentsOfFile: "\(folder)/\(file)", encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }
    var out: [(at: Date, extra: ReplayExtra)] = []
    for object in lines("events.jsonl") {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp), let kind = object["kind"] as? String else { continue }
        out.append((at, .facts(EventFacts(kind: kind, fields: object, at: at))))
        if let event = gameEvent(kind, object) { out.append((at, .event(event))) }
    }
    for object in lines("stats-sections.jsonl") {
        guard let stamp = object["at"] as? String, let at = shotDate(stamp) ?? stampDate(stamp),
              let sections = object["sections"] as? [String: [String: String]], !sections.isEmpty else { continue }
        var sweep = SweepRecord(wave: titleWave(object["title"] as? String), sections: sections)
        sweep.at = at
        out.append((at, .sweep(sweep)))
    }
    return out.sorted { $0.at < $1.at }
}

/// A finished run as the steps of its replay: each wave with the events and sweeps that came
/// before it.
func replaySteps(_ folder: String) -> [ReplayStep] {
    var steps = loadRun(folder).map { ReplayStep(wave: $0.wave, stats: $0.stats) }
    var extras = loadExtras(folder)[...]
    for index in steps.indices {
        while let next = extras.first, next.at < steps[index].wave.at {
            steps[index].before.append(next.extra)
            extras.removeFirst()
        }
    }
    if !steps.isEmpty { steps[steps.count - 1].after = extras.map { $0.extra } }
    return steps
}

extension CaptureModel {
    /// One step of a replay, in the order it happened.
    func replay(_ step: ReplayStep) {
        func apply(_ extra: ReplayExtra) {
            switch extra {
            case .sweep(let sweep): record(sweep)
            case .event(let event): record(event)
            case .facts(let facts): take(facts)
            }
        }
        step.before.forEach(apply)
        record(step.wave, stats: step.stats)
        step.after.forEach(apply)
    }
}
