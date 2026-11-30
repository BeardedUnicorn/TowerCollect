// The live dashboard: what is being read, drawn with SwiftTUI and SwiftTUICharts.
//
// The library owns the main thread and the terminal while it runs. The capture loop runs on its
// own thread and hands records to `dashboardModel` (see Output.swift); this file only draws.

import Foundation
import SwiftTUICLI
import SwiftTUICharts
import SwiftTUIRuntime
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
    static let warn = Color(hexRGB: 0xFFD75F)
    static let bad = Color(hexRGB: 0xFF5F5F)

    static func type(_ name: String) -> Color {
        switch name {
        case "Basic": return basic
        case "Fast": return fast
        case "Tank": return tank
        case "Ranged": return ranged
        case "Boss": return boss
        case "Protector": return protector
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
    var body: some View {
        HStack(spacing: 0) {
            Text("─ ").foregroundStyle(Palette.rule)
            Text(title).bold().foregroundStyle(Palette.accent)
            Text(" " + String(repeating: "─", count: max(0, width - title.count - 3))).foregroundStyle(Palette.rule)
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
    }
}

// MARK: - The dashboard

struct DashboardView: View {
    @Environment(CaptureModel.self) private var model
    @Environment(\.terminalSize) private var terminalSize
    @Environment(\.requestTermination) private var requestTermination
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
    private var graphRows: Int { max(7, spare - bottomRows - (logOn ? logRows + 1 : 0)) }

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
            } else {
                thisWave
                totals
            }
            if !model.waves.isEmpty {
                graphTabs
                graph.frame(width: width, height: graphRows, alignment: .topLeading)
                if wide {
                    HStack(alignment: .top, spacing: 1) {
                        events
                        lastWaves
                    }
                } else {
                    events
                }
                if logOn { logPanel }
            }
            footer
        }
        .foregroundStyle(Palette.text)
        .tint(Palette.tank)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .focusable()
        .onKeyPress { press in keyPressed(press) }
        .onChange(of: model.finished, initial: true) { if model.finished { requestTermination() } }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                model.now = Date()
            }
        }
    }

    // MARK: Keys

    private func keyPressed(_ press: KeyPress) -> KeyPressResult {
        switch press.key {
        case .character(let character):
            if character == "q" || (character == "c" && press.modifiers.contains(.ctrl)) {
                stop()
                return .handled
            }
            if let number = character.wholeNumberValue, (1...6).contains(number) {
                model.graph = number - 1
                return .handled
            }
            if character == "l" {
                // Everything, then only the votes and the training, then off.
                model.logFilter = model.logFilter == .all ? .readers : model.logFilter == .readers ? .off : .all
                model.logFilterChosen = true
                model.logScroll = 0
                return .handled
            }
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
        case .arrowRight, .tab:
            model.graph = (model.graph + 1) % 6
            return .handled
        case .arrowLeft:
            model.graph = (model.graph + 5) % 6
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
            requestTermination()
        } else {
            stopRequested = 1
            model.status = .stopping
        }
    }

    // MARK: Header and footer

    private var header: some View {
        let latest = model.latest
        let (mark, word, colour): (String, String, Color) = {
            switch model.status {
            case .starting: return ("○", "getting ready", Palette.warn)
            case .capturing: return ("●", model.replaying ? "replaying" : "capturing", Palette.good)
            case .stopping: return ("◐", "stopping after this look…", Palette.warn)
            case .stopped: return ("■", "stopped", Palette.muted)
            }
        }()
        var facts: [String] = []
        if let speed = model.gameSpeed { facts.append("x\(speed)") }
        if let pace = model.recentPace { facts.append(String(format: "%.1f s/wave", pace)) }
        if !model.replaying { facts.append(elapsed(model.now.timeIntervalSince(model.startedAt))) }
        return HStack(spacing: 0) {
            Text(latest.map { " Tier \($0.tier) · Wave \($0.wave) " } ?? " Tower panel capture ").bold().foregroundStyle(Palette.accent)
            Text("  \(mark) \(word)").bold().foregroundStyle(colour)
            Text("   " + facts.joined(separator: "   ")).foregroundStyle(Palette.text)
            Spacer(minLength: 1)
            Text(model.folder.split(separator: "/").suffix(2).joined(separator: "/") + " ").foregroundStyle(Palette.muted)
        }
        .lineLimit(1)
        .frame(width: width)
    }

    private var footer: some View {
        var parts = ["\(model.waves.count) waves"]
        let incomplete = model.incompleteWaves + model.incompleteStats
        parts.append("\(incomplete) incomplete")
        parts.append("wave info \(model.waveByGlyph) glyph \(model.waveByVote) vote")
        if model.statsByGlyph + model.statsByVote > 0 { parts.append("stats \(model.statsByGlyph) glyph \(model.statsByVote) vote") }
        if model.learned > 0 || model.waiting > 0 {
            parts.append("learned \(model.learned)" + (model.waiting > 0 ? " · \(model.waiting) waiting for a second sighting" : ""))
        }
        return HStack(spacing: 0) {
            Text(" " + parts.joined(separator: " · ")).foregroundStyle(incomplete > 0 ? Palette.warn : Palette.muted)
            Spacer(minLength: 1)
            Text("1-6 graph · l log · q stop ").foregroundStyle(Palette.muted)
        }
        .lineLimit(1)
        .frame(width: width)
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
        }
    }

    // MARK: This wave

    private var thisWave: some View {
        let wave = model.latest
        let shown = ordinaryTypes.filter { $0 != "Protector" || (wave?.chances["Protector"] ?? 0) > 0 }
        let barWidth = max(8, leftWidth - 20)
        func group(_ names: [String]) -> String {
            let values = names.map { wave?.chances[$0].map { percent($0) + "%" } ?? "?" }
            return Set(values).count == 1 ? values[0] : values.joined(separator: "/")
        }
        let elites = group(["Vampire", "Scatter", "Ray"]), fleets = group(["Saboteur", "Commander", "Overcharge"])
        let skips = "\(wave?.attackSkips.map(String.init) ?? "?")/\(wave?.healthSkips.map(String.init) ?? "?")"
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "THIS WAVE", width: leftWidth)
            ForEach(shown, id: \.self) { name in
                let chance = wave?.chances[name]
                let filled = min(barWidth, Int(((chance ?? 0) / 100 * Double(barWidth)).rounded()))
                let lit = model.changedNow.contains(name)
                HStack(spacing: 0) {
                    Text(" " + fit(name, 7)).foregroundStyle(Palette.type(name)).bold(lit)
                    Text(String(repeating: "█", count: filled)).foregroundStyle(Palette.type(name))
                    Text(String(repeating: "░", count: barWidth - filled)).foregroundStyle(Palette.rule)
                    Text(fit(chance.map { percent($0) + "%" } ?? "?", 6, right: true)).foregroundStyle(chance == 0 ? Palette.muted : Palette.text).bold(lit)
                    Text(lit ? " ▲" : "  ").foregroundStyle(Palette.warn)
                }
                .lineLimit(1)
            }
            HStack(spacing: 0) {
                Text(" elites ").foregroundStyle(Palette.muted)
                Text(fit(elites, 6)).foregroundStyle(elites == "0%" ? Palette.muted : Palette.boss).bold(elites != "0%")
                Text("fleets ").foregroundStyle(Palette.muted)
                Text(fit(fleets, 6)).foregroundStyle(fleets == "0%" ? Palette.muted : Palette.boss).bold(fleets != "0%")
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
            }
            .lineLimit(1)
        }
        .frame(width: leftWidth, alignment: .topLeading)
    }

    // MARK: Total enemies

    private var totals: some View {
        let stats = model.latestStats
        let total = stats?.counts["Total Enemies"]
        let gain = model.lastGain
        let sparkWidth = max(6, rightWidth - 38)
        func recent(_ name: String) -> [Double] {
            buckets(model.gains.suffix(sparkWidth * 4).map { ($0.wave, $0.parts[name] ?? 0) }, into: sparkWidth).map { $0.value }
        }
        var ratio = ""
        if let gain = gain, let rate = gain.spawnRate, rate > 0 { ratio = String(format: "%.2f per rate unit", gain.total / Double(rate)) }
        if let run = model.overallRatio { ratio += String(format: " (run %.2f)", run) }
        var others: [String] = []
        for name in ["Boss", "Protector", "Vampires", "Rays", "Scatters", "Saboteur", "Commander", "Overcharge"] {
            if let count = stats?.counts[name], count > 0 || name == "Boss" { others.append("\(name) \(grouped(count))") }
        }
        if let summoned = stats?.texts["Summoned Enemies"] { others.append("summoned \(summoned)") }
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "TOTAL ENEMIES", width: rightWidth)
            if stats == nil {
                Text(" no STATS reading yet (run with --stats to count enemies as they are added)").foregroundStyle(Palette.muted).lineLimit(1)
            } else {
                HStack(spacing: 0) {
                    Text(" " + fit(total.map(grouped) ?? "?", 10)).bold()
                    Text(fit(gain.map { "+" + grouped($0.total) + " in wave \($0.wave)" } ?? "", 22)).foregroundStyle(Palette.good).bold()
                    Text(ratio).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                ForEach(["Basic", "Fast", "Tank", "Ranged"], id: \.self) { name in
                    HStack(spacing: 0) {
                        Text(" " + fit(name, 7)).foregroundStyle(Palette.type(name))
                        Text(fit(stats?.counts[name].map(grouped) ?? "?", 10, right: true))
                        Text(fit(model.share(name).map { String(format: "%.1f%%", $0) } ?? "", 8, right: true)).foregroundStyle(Palette.muted)
                        Text(fit(gain?.parts[name].map { "+" + grouped($0) } ?? "", 7, right: true)).foregroundStyle(Palette.good)
                        Text("  ")
                        Sparkline(values: recent(name), tone: .automatic, label: { EmptyView() }, summary: { EmptyView() })
                            .tint(Palette.type(name))
                    }
                    .lineLimit(1)
                }
                Text(" " + others.joined(separator: " · ")).foregroundStyle(Palette.muted).lineLimit(1)
            }
        }
        .frame(width: rightWidth, alignment: .topLeading)
    }

    // MARK: Graphs

    private var graphNames: [String] {
        width >= 118 ? ["Enemies per wave", "Per spawn rate", "Mix: panel vs seen", "Chances", "Wave info", "By type"]
            : width >= 100 ? ["Per wave", "Per rate", "Mix", "Chances", "Wave info", "By type"] : ["Wave", "Rate", "Mix", "Chance", "Info", "Type"]
    }

    private var graphTabs: some View {
        HStack(spacing: 0) {
            Text("─ ").foregroundStyle(Palette.rule)
            Text("GRAPH").bold().foregroundStyle(Palette.accent)
            ForEach(0..<6, id: \.self) { index in
                if index == model.graph {
                    Text("  ")
                    Text(" \(index + 1) \(graphNames[index]) ").bold().reverse().foregroundStyle(Palette.accent)
                } else {
                    Text("  \(index + 1) ").foregroundStyle(Palette.accent)
                    Text(graphNames[index]).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 1)
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
    }

    @ViewBuilder private var graph: some View {
        let waiting = Text(model.stats.isEmpty && (model.graph < 3 || model.graph == 5) ? "  this graph needs the enemy counts from the STATS tab: run with --stats"
            : "  not enough readings yet").foregroundStyle(Palette.muted)
        switch model.graph {
        case 0:
            let series = buckets(model.gains.map { ($0.wave, $0.total) }, into: width - 10)
            if series.count < 2 { waiting } else {
                lined(from: series.first!.wave, to: series.last!.wave) {
                  LineChart("Enemies added per wave (STATS: Total Enemies, one wave to the next)",
                            series: [LineChartSeries("enemies added", points: series.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .automatic)],
                            height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                    .tint(Palette.accent)
                }
            }
        case 1:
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
                lined(from: series.first!.wave, to: series.last!.wave) {
                  LineChart("Enemies added per wave, per unit of the panel's spawn rate (the coin model's ratio)",
                          series: [LineChartSeries("each wave", points: series.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: .info),
                                   LineChartSeries("run so far", points: running, tone: .warning)],
                          height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                }
            }
        case 2:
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
        case 3:
            let names = ["Fast", "Tank", "Ranged", "Protector"].filter { name in model.waves.contains { ($0.chances[name] ?? 0) > 0 } }
            let complete = model.waves.filter { $0.complete }
            if complete.count < 2 || names.isEmpty { waiting } else {
                let plotWidth = width - 10
                lined(from: complete.first!.wave, to: complete.last!.wave) {
                  LineChart("Spawn chance by wave, in percent (Basic is the rest)",
                          series: names.map { name in
                              let points = buckets(complete.map { ($0.wave, $0.chances[name] ?? 0) }, into: plotWidth)
                              return LineChartSeries(name, points: points.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: Palette.tone(name))
                          },
                          height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                }
            }
        case 4:
            waveInfoGraph
        default:
            // Each type's count on the STATS tab, one wave to the next. Basic is declared last: where
            // two lines share a cell the later one shows.
            let names = ["Fast", "Tank", "Ranged", "Protector", "Basic"].filter { name in model.gains.contains { ($0.parts[name] ?? 0) > 0 } }
            if model.gains.count < 2 || names.isEmpty { waiting } else {
                lined(from: model.gains.first!.wave, to: model.gains.last!.wave) {
                  LineChart("Enemies of each type added per wave (STATS: each type's count, one wave to the next)",
                            series: names.map { name in
                                let points = buckets(model.gains.map { ($0.wave, $0.parts[name] ?? 0) }, into: width - 10)
                                return LineChartSeries(name, points: points.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: Palette.tone(name))
                            },
                            height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
                }
            }
        }
    }

    /// The WAVE INFO tab's other values over the run: Basic's health, attack and speed, and the spawn
    /// rate. They differ by many orders of magnitude, so each line is drawn over its own range, from
    /// its lowest reading (0) to its highest (100); health and attack, which multiply, are placed by
    /// their logarithm. The legend gives each line's real first and last values.
    @ViewBuilder private var waveInfoGraph: some View {
        let complete = model.waves.filter { $0.complete }
        let plotWidth = width - 10
        let lines: [(name: String, tone: BannerTone, log: Bool, text: (WaveRecord) -> String?, value: (WaveRecord) -> Double?)] = [
            ("Health", .critical, true, { $0.health }, { $0.health.flatMap(panelAmount) }),
            ("Attack", .warning, true, { $0.attack }, { $0.attack.flatMap(panelAmount) }),
            ("Speed", .info, false, { $0.speed }, { Double($0.speed) }),
            ("Spawn rate", .success, false, { $0.spawnRate.map(String.init) }, { $0.spawnRate.map(Double.init) }),
        ]
        let series: [LineChartSeries] = lines.compactMap { line in
            let points = complete.compactMap { wave -> (wave: Int, value: Double)? in
                guard let value = line.value(wave), value > 0 else { return nil }
                return (wave.wave, line.log ? log10(value) : value)
            }
            guard points.count >= 2, let low = points.map({ $0.value }).min(), let high = points.map({ $0.value }).max(), high > low,
                  let first = complete.first.flatMap(line.text), let last = complete.last.flatMap(line.text) else { return nil }
            let scaled = buckets(points.map { ($0.wave, 100 * ($0.value - low) / (high - low)) }, into: plotWidth)
            return LineChartSeries("\(line.name) \(first)→\(last)" + (line.log ? " (log)" : ""),
                                   points: scaled.map { LineChartPoint(x: Double($0.wave), y: $0.value) }, tone: line.tone)
        }
        if series.isEmpty {
            Text("  not enough readings yet").foregroundStyle(Palette.muted)
        } else {
            lined(from: complete.first!.wave, to: complete.last!.wave) {
                LineChart("WAVE INFO values for Basic by wave, each line over its own range (0 = its lowest reading, 100 = its highest)",
                          series: series, height: graphRows - 4, width: width - 4)
                    .chartXAxis(.hidden)
            }
        }
    }

    /// A line chart with the waves it covers written under it. (The chart's own axis labels are
    /// cut off at its right edge, so they are hidden.)
    private func lined<Chart: View>(from first: Int, to last: Int, @ViewBuilder _ chart: () -> Chart) -> some View {
        VStack(alignment: .leading, spacing: 0) {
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
                                  tone: event.kind == .problem ? .critical : event.kind == .warning ? .warning : event.kind == .change ? .info : .success)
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

    private var lastWaves: some View {
        let rows = model.waves.suffix(bottomRows).reversed()
        let gainByWave = Dictionary(model.gains.suffix(bottomRows + 4).map { ($0.wave, $0.total) }, uniquingKeysWith: { $1 })
        // How each wave's STATS reading was read: nothing for a wave that has none.
        let statsReader = Dictionary(model.stats.suffix(bottomRows + 4).map { ($0.wave, !$0.complete ? "✗" : $0.byGlyph ? "glyph" : "vote") },
                                     uniquingKeysWith: { $1 })
        return VStack(alignment: .leading, spacing: 0) {
            Rule(title: "LAST WAVES", width: rightWidth)
            Text("  wave  Basic Fast Tank Rngd  rate  speed  added  read by").foregroundStyle(Palette.muted).lineLimit(1)
            ForEach(Array(rows.prefix(bottomRows - 1)), id: \.wave) { wave in
                HStack(spacing: 0) {
                    Text(fit(String(wave.wave), 6, right: true)).bold()
                    ForEach(["Basic", "Fast", "Tank", "Ranged"], id: \.self) { name in
                        Text(fit(wave.chances[name].map(percent) ?? "?", name == "Basic" ? 7 : 5, right: true))
                            .foregroundStyle(wave.chances[name] == 0 ? Palette.muted : Palette.type(name))
                    }
                    Text(fit(wave.spawnRate.map(String.init) ?? "?", 6, right: true))
                    Text(fit(wave.speed, 7, right: true)).foregroundStyle(Palette.muted)
                    Text(fit(gainByWave[wave.wave].map { "+" + grouped($0) } ?? "", 7, right: true)).foregroundStyle(Palette.good)
                    Text("  ")
                    Text(wave.reader + (model.stats.isEmpty ? "" : "/" + (statsReader[wave.wave] ?? "—")))
                        .foregroundStyle(wave.reader == "vote" || !["glyph", nil].contains(statsReader[wave.wave]) ? Palette.warn : Palette.muted)
                    if !wave.complete { Text("  ✗ incomplete").bold().foregroundStyle(Palette.bad) }
                }
                .lineLimit(1)
            }
        }
        .frame(width: rightWidth, height: bottomRows + 1, alignment: .topLeading)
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

/// Runs `work` on its own thread under the dashboard. Never returns: when the dashboard closes,
/// the closing lines are printed as ordinary text and the program exits.
func runUnderDashboard(_ work: @escaping () -> Void) -> Never {
    let thread = Thread {
        work()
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
        finishAfterDashboard()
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
        for (name, row) in enemies { if let value = chance(row["chance"]) { wave.chances[name] = value } }
        wave.speed = enemies["Basic"]?["speed"] ?? "?"
        wave.health = enemies["Basic"]?["health"]
        wave.attack = enemies["Basic"]?["attack"]
        wave.spawnRate = object["spawnRate"] as? Int
        wave.attackSkips = object["attackSkips"] as? Int
        wave.healthSkips = object["healthSkips"] as? Int
        wave.activeEnemies = object["activeEnemies"] as? Int
        wave.complete = object["complete"] as? Bool ?? false
        wave.reader = (object["reader"] as? String) == "match" ? "glyph" : "vote"
        if let at = (object["capturedAt"] as? String).flatMap({ formatter.date(from: $0) }) { wave.at = at }
        var stats: StatsRecord? = nil
        if let texts = object["stats"] as? [String: String] {
            // Runs written before the row named its STATS reader count as read by glyph.
            var record = StatsRecord(wave: waveNumber, byGlyph: (object["statsReader"] as? String) != "vote")
            for (name, value) in texts {
                if let number = Double(value) { record.counts[name] = number } else { record.texts[name] = value }
            }
            stats = record
        }
        out.append((wave, stats))
    }
    return out
}
