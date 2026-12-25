// The model as the dashboard is told it: the header and footer, the panels that are always
// there, and the view under the tabs, each ready to draw (DashboardProtocol.swift).
//
// What a figure is, how it is written and which colour it has are decided here; how much of it
// fits a terminal is the dashboard's. A series is sent with no more points than the widest
// terminal has columns for, and a table with all its rows.

import Foundation

/// The most points a series is sent with.
private let seriesPoints = 600

private func clock(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

private func points(_ series: [(wave: Int, value: Double)]) -> [[Double]] {
    buckets(series, into: seriesPoints).map { [Double($0.wave), ($0.value * 1000).rounded() / 1000] }
}

/// The unit a chart's axis is in when its largest value is `top`: the suffix the game writes a
/// figure of that size with, and what the values are divided by.
private func axisUnit(_ top: Double) -> (suffix: String, by: Double) {
    let suffixes = ["", "K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D"]
    let step = top >= 1000 ? min(suffixes.count - 1, Int(log10(top) / 3)) : 0
    return (suffixes[step], pow(1000, Double(step)))
}

/// Text with its first letter a capital, whatever spaces stand before it. The tables' headings, their rows' names
/// and the views' first lines were all in lower case and cut short ("secs", "Rngd", "coins/h") while a terminal
/// drew them; since 2026-12-25 they are written for a window, which is all that draws them now.
func headed(_ text: String) -> String {
    guard let at = text.firstIndex(where: { !$0.isWhitespace }) else { return text }
    return text[..<at] + text[at...].prefix(1).uppercased() + text[text.index(after: at)...]
}

/// A row of STATS kept beside the counts ("Coins/Coins / Kill", "?/Golden Tower" where its heading was off the
/// screenshot) as its section and its own name: the first slash parts them, and a row's name may have others.
func sectionAndRow(_ key: String) -> (section: String, row: String) {
    guard let slash = key.firstIndex(of: "/") else { return ("", key) }
    let section = String(key[..<slash])
    return (section == "?" ? "" : section, String(key[key.index(after: slash)...]))
}

private func column(_ title: String, _ width: Int, right: Bool = true, colour: String? = nil, min: Int? = nil) -> DashColumn {
    DashColumn(title: headed(title), w: width, right: right, c: colour, min: min)
}

extension CaptureModel {
    // MARK: Hello

    func dashHello(motion: Bool) -> DashHello {
        DashHello(folder: folder, replaying: replaying, motion: motion, logLimit: logLimit,
                  groups: DashGroup.allCases.map { group in
                      DashGroupName(long: group.names.long, short: group.names.short, views: group.views.map {
                          DashViewName(id: $0.rawValue, long: $0.names.long, mid: $0.names.mid, short: $0.names.short, inner: $0.inner,
                                       steps: $0.steps, innerNames: $0.innerNames)
                      })
                  },
                  captureNames: captureViewNames)
    }

    // MARK: Header and footer

    /// `live` is the model of the run being captured, when the one shown is another run's;
    /// `scope` and `runs` are what the link knows and the model does not: which run and battle
    /// are being shown, and every run there is.
    func dashStatus(live: CaptureModel? = nil, scope: String = "", runs: [DashRunTab]? = nil) -> DashStatus {
        let quiet = self.quiet
        let capture = live ?? self
        var (mark, word, tone): (String, String, String) = {
            switch status {
            case .starting: return ("○", "getting ready", "warn")
            case .capturing:
                if browsing { return ("■", "a finished run · { } other runs · [ ] its battles", "muted") }
                if replaying { return ("●", "replaying", "good") }
                // A capture that has stopped seeing new waves says so, where "capturing" would mislead.
                if quiet.level == 2 { return ("●", "stalled: no new wave for " + clock(quiet.seconds), "bad") }
                if quiet.level == 1 { return ("●", "capturing · no new wave for " + clock(quiet.seconds), "warn") }
                return ("●", "capturing", "good")
            case .paused: return ("‖", pauseTaken ? "paused · u carries on" : "pausing after this look… · u carries on", "warn")
            case .stopping:
                return ("◐", readingBehind > 0 ? "stopping: reading the last \(readingBehind)…" : "stopping after this look…", "warn")
            case .stopped: return ("■", "stopped", "muted")
            }
        }()
        // An earlier battle, or another run, is being looked at: the header says which, where
        // the capture has got to meanwhile, and the key that goes back.
        let goesOn = !capture.replaying && capture.status == .capturing
            ? capture.series.last?.waves.last.map { " · the capture goes on: Tier \($0.tier) · Wave \($0.wave)" } ?? "" : ""
        if capture !== self {
            (mark, word, tone) = ("◂", "another run" + (battles.count > 1 ? ", battle \(battle) of \(battles.count)" : "") + goesOn + " · r returns", "accent")
        } else if !showsBattleInHand {
            (mark, word, tone) = ("◂", "battle \(battle) of \(battles.count)" + goesOn + " · r returns to the current battle", "accent")
        }
        var facts: [String] = []
        if let speed = gameSpeed { facts.append("x\(speed)") }
        if let pace = recentPace { facts.append(String(format: "%.1f s/wave", pace)) }
        if let waves = wavesPerHour { facts.append(String(format: "%.0f waves/h", waves)) }
        // Coins an hour of real time, from the coins read with every count.
        if let coins = coinsPerHour { facts.append("\(abbreviated(coins)) coins/h") }
        if battles.count > 1 { facts.append("battle \(battles.count)") }
        if let note = collectNote { facts.append(note) }
        if !replaying { facts.append(clock(now.timeIntervalSince(startedAt))) }
        // The readers work apart from the capture: say when they have fallen behind it.
        if readingBehind > 1, status == .capturing { facts.append("reading \(readingBehind) behind") }

        let incomplete = incompleteWaves + incompleteStats
        // Several incomplete readings in a row are a fault to look at; one now and then is not.
        let streak = incompleteRun > 1
        var readers = "wave info \(waveByGlyph) glyph \(waveByVote) vote"
        if statsByGlyph + statsByVote > 0 { readers += " · stats \(statsByGlyph) glyph \(statsByVote) vote" }
        let head = !showsBattleInHand ? " battle \(battle) of \(battles.count) · \(waves.count) waves · "
            : battle > 1 ? " battle \(battle) · \(waves.count) waves (\(wavesBefore + waves.count) in the run) · " : " \(waves.count) waves · "
        let count = "\(incomplete) incomplete" + (streak ? " (the last \(incompleteRun) in a row)" : "")
        var footer = DashFooter(head: head, count: span(count, streak ? "bad" : incomplete > 0 ? "warn" : "muted", bold: streak), readers: readers)
        if learned > 0 || waiting > 0 || disputed > 0 {
            footer.learned = span("learned \(learned)", learned > 0 ? "good" : "muted")
            // A vote that contradicts a drawing the matcher has is worth more room than one that waits.
            if disputed > 0 { footer.disputed = "\(disputed) disputed by a vote" }
            if waiting > 0 { footer.waiting = "\(waiting) waiting for a second sighting" }
        }
        if gemsGained > 0 { footer.gems = "◆ +\(gemsGained) gems" + (gemsNow.map { " (\($0))" } ?? "") }

        let state: String = {
            switch capture.status {
            case .starting: return "starting"
            case .capturing: return "capturing"
            case .paused: return "paused"
            case .stopping: return "stopping"
            case .stopped: return "stopped"
            }
        }()
        return DashStatus(title: latest.map { "Tier \($0.tier) · Wave \($0.wave)" } ?? "TowerCollect", mark: mark, word: word, tone: tone, facts: facts,
                          folder: folder.split(separator: "/").suffix(2).joined(separator: "/"), state: state, quiet: quiet.level,
                          hasWaves: !waves.isEmpty, hasStats: !stats.isEmpty,
                          defaultView: defaultView,
                          wave: latest?.wave, incomplete: incomplete, learned: learned, footer: footer,
                          scope: scope, runs: runs ?? runTabs)
    }

    /// The strip at the top: every run the library knows, or this one alone where there is none.
    var runTabs: [DashRunTab] {
        guard let known = runsKnown, !known.runs.isEmpty else { return [DashRunTab(name: runName(folder), shown: true, live: !replaying)] }
        return known.runs.map { DashRunTab(name: runName($0.id), shown: $0.id == known.shown, live: $0.live) }
    }

    // MARK: The panels

    /// How long until `date`, in a few words: "in 3m 10s", or "due" once it has come.
    private func until(_ date: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        return seconds <= 0 ? "due" : "in " + ageText(seconds)
    }

    func dashPanels() -> DashPanels {
        DashPanels(modeNote: modeNote, notes: notes, thisWave: dashThisWave(), totals: dashTotals(),
                   events: events.suffix(16).reversed().map { event in
                       let kind: String = {
                           switch event.kind {
                           case .change: return "change"
                           case .warning: return "warning"
                           case .problem: return "problem"
                           case .note: return "note"
                           case .game: return "game"
                           }
                       }()
                       return DashEvent(wave: event.wave, text: event.text, routine: event.routine ? true : nil, kind: kind)
                   },
                   lastWaves: stats.isEmpty ? lastWavesByChance() : lastWavesByGain())
    }

    /// The wave's own figures, and three lines on the run: what the driver will do next, what
    /// has become of the waves, and the upgrades (or the disk).
    private func dashThisWave() -> DashThisWave {
        let wave = latest
        let shown = ordinaryTypes.filter { $0 != "Protector" || (wave?.chances["Protector"] ?? 0) > 0 }
        func group(_ names: [String]) -> String {
            let values = names.map { wave?.chances[$0].map { percent($0) + "%" } ?? "?" }
            return Set(values).count == 1 ? values[0] : values.joined(separator: "/")
        }
        // Which skip is which is said: "3/1" alone was not.
        let skips = wave.map { $0.skipsShown ? "atk \($0.skipText($0.attackSkips)) · hp \($0.skipText($0.healthSkips))" : "skips not shown" } ?? "atk ? · hp ?"

        var nextFacts: [DashSpan] = []
        if next.recogniserFailing { nextFacts.append(span("text recognition is failing", "bad")) }
        if let wave = next.sweepWave { nextFacts.append(span("sweep at W\(wave)")) }
        if let at = next.adGemAt { nextFacts.append(span("gem look " + until(at))) }
        if let at = next.exportAt { nextFacts.append(span("export " + until(at))) }
        // Nothing is to come in a battle that is over.
        if !showsBattleInHand { nextFacts = [span("battle \(battle) of \(battles.count), as it ended · ] the battle after · r the current battle", "accent")] }
        if nextFacts.isEmpty { nextFacts.append(span(replaying ? "a replay: nothing is to come" : "nothing is due (sweeps, gems and upgrades are off)", "muted")) }

        var waveFacts: [DashSpan] = [span("\(waves.count) read")]
        let skipped = skippedThisBattle
        if skipped > 0 || gameSkipped != nil {
            waveFacts.append(span("\(skipped) skipped by the game" + (gameSkipped.map { " (it says \($0))" } ?? ""), "muted"))
        }
        let passed = passedOverThisBattle
        if passed > 0 { waveFacts.append(span("\(passed) passed over", "muted")) }
        let unread = unreadThisBattle
        if unread > 0 { waveFacts.append(span("\(unread) shown and not read", "warn")) }
        if let share = pausedShare { waveFacts.append(span(String(format: "paused %.0f%% of the \(showsBattleInHand ? "run" : "battle")", 100 * share), share > 0.2 ? "warn" : "muted")) }

        var last: DashFactLine
        // The cash and coins as the top left of the screen shows them, read on every look (Cash.swift).
        var money: [DashSpan] = []
        if let cash = shownHud.cashText { money.append(span(cash, "good")) }
        if let coins = shownHud.coinsText { money.append(span("© " + coins, "accent")) }
        if upgrades.isEmpty, !money.isEmpty {
            var facts = money
            if let free = next.freeGB { facts.append(span(String(format: "%.1f GB free", free), free < lowDiskGigabytes ? "bad" : "muted")) }
            last = DashFactLine(label: "cash", facts: facts)
        } else if upgrades.isEmpty {
            var facts: [DashSpan] = []
            if let free = next.freeGB { facts.append(span(String(format: "%.1f GB free", free), free < lowDiskGigabytes ? "bad" : nil)) }
            if let folder = next.folderMB { facts.append(span(String(format: "this run %.0f MB", folder), "muted")) }
            if gemsGained > 0 { facts.append(span("◆ +\(gemsGained) gems", "accent")) }
            if facts.isEmpty { facts.append(span(replaying ? "a replay: the run's files are only read" : "not measured yet", "muted")) }
            last = DashFactLine(label: "disk", facts: facts)
        } else {
            var facts: [DashSpan] = [span(upgrades.preset ?? "no preset", upgrades.preset == nil ? "warn" : nil)]
            if !money.isEmpty { facts += money } else if let cash = upgrades.cash ?? next.exportCash { facts.append(span("$" + abbreviated(cash), "good")) }
            if upgrades.levels > 0 { facts.append(span("+\(upgrades.levels) levels")) }
            if let waiting = upgrades.waiting { facts.append(span("next: " + waiting, "muted")) }
            last = DashFactLine(label: "buys", facts: facts)
        }

        return DashThisWave(
            chances: shown.map { name in
                DashChance(name: name, text: wave?.chances[name].map { percent($0) + "%" } ?? "?", lit: litNow.contains(name), zero: wave?.chances[name] == 0)
            },
            elites: group(eliteTypes), fleets: group(fleetTypes), boss: (wave?.chances["Boss"] ?? 0) > 0,
            speed: wave?.speed ?? "?", speedLit: litNow.contains("speed"),
            rate: wave?.spawnRate.map(String.init) ?? "?", rateLit: litNow.contains("rate"),
            skips: skips, active: wave?.activeEnemies.map(String.init),
            lines: [DashFactLine(label: "next", facts: nextFacts), DashFactLine(label: "waves", facts: waveFacts), last])
    }

    private func dashTotals() -> DashTotals {
        let stats = latestStats
        let gain = lastGain
        var ratio = ""
        if let gain = gain, let rate = gain.spawnRate, rate > 0 { ratio = String(format: "%.2f per rate unit", gain.total / Double(rate)) }
        if let run = overallRatio { ratio += String(format: " (run %.2f)", run) }
        var others: [String] = []
        for name in rarerStatRows {
            if let count = stats?.counts[name], count > 0 || name == "Boss" { others.append("\(name) \(stats?.shown(name) ?? "?")") }
        }
        // (A whole-number count of summoned enemies was once left out: only an abbreviated one was shown.)
        if let summoned = stats?.shown("Summoned Enemies") { others.append("summoned \(summoned)") }
        // The battle so far, from the last pass through the whole STATS list.
        let report: String? = latestSweep.flatMap { sweep in
            func row(_ label: String) -> String? { sweep.value("Battle Report", label) }
            var parts: [String] = []
            if let coins = row("Coins Earned") { parts.append("coins \(coins)" + (row("Coins Per Hour").map { " (\($0)/h)" } ?? "")) }
            if let cells = row("Cells Earned") { parts.append("cells \(cells)" + (row("Cells Per Hour").map { " (\($0)/h)" } ?? "")) }
            if let time = row("Game Time") { parts.append("game time \(time)") }
            return parts.isEmpty ? nil : parts.joined(separator: " · ") + (sweep.wave.map { " · at wave \($0)" } ?? "")
        }
        let recent = gains.suffix(480)
        return DashTotals(note: totalsAsOf.map { "as of wave \($0)" } ?? "", none: stats == nil,
                          // An abbreviated count is shown as the game wrote it: it has no more digits to give.
                          total: stats?.shown("Total Enemies") ?? "?",
                          gain: gain.map { "+" + grouped($0.total) + " in wave \($0.wave)" } ?? "", ratio: ratio,
                          rows: mainTypes.map { name in
                              DashTotalRow(name: name, count: stats?.shown(name) ?? "?", share: share(name).map { String(format: "%.1f%%", $0) } ?? "",
                                           gain: gain?.parts[name].map { "+" + grouped($0) } ?? "", spark: recent.map { $0.parts[name] ?? 0 })
                          },
                          others: others.joined(separator: " · "), report: report)
    }

    /// What follows a wave's row: that it read incompletely, or from a stale panel.
    private func marks(_ wave: WaveRecord) -> [DashSpan] {
        var out: [DashSpan] = []
        if !wave.complete { out.append(span("  ✗ incomplete", "bad", bold: true)) }
        if wave.stale != nil { out.append(span("  ⚠ stale", "warn")) }
        return out
    }

    /// The newest waves with what each added, by type, the coins it earned and how long it lasted.
    private func lastWavesByGain() -> DashTable {
        let rows = waves.suffix(12).reversed()
        let gainByWave = Dictionary(gains.suffix(20).map { ($0.wave, $0) }, uniquingKeysWith: { $1 })
        let statsReader = Dictionary(stats.suffix(16).map { ($0.wave, !$0.complete ? "✗" : $0.byGlyph ? "glyph" : "vote") }, uniquingKeysWith: { $1 })
        // The coins each wave earned, from the last few counts only: the whole series is the Coins view's.
        let coinsByWave: [Int: Double] = {
            guard let key = coinsKey else { return [:] }
            let recent = stats.suffix(20).compactMap { reading in reading.more[key].flatMap(figureAmount).map { (wave: reading.wave, last: reading.lastWave, value: $0) } }
            var out: [Int: Double] = [:]
            for (before, after) in zip(recent, recent.dropFirst()) where after.wave > before.wave && after.value >= before.value {
                out[after.wave] = (after.value - before.value) / Double(max(1, after.last - before.last))
            }
            return out
        }()
        let secondsByWave = Dictionary(paces.suffix(16).map { ($0.wave, $0.value) }, uniquingKeysWith: { $1 })
        // What each wave added, in all and by type, has columns where a row shown has it. A lean capture counts
        // every fiftieth wave, so none of its rows has, and five columns stood empty in every row (the Tier 7 farm
        // of 2026-12-24, looked at on the 25th).
        let counted = rows.contains { gainByWave[$0.wave] != nil }
        var cols = [column("wave", 6), column("skipped", 8)]
        if counted { cols += [column("added", 7)] + mainTypes.map { column($0, 6) } }
        cols += [column("coins", 10, min: 78), column("seconds", 8, min: 78), column("rate", 5)]
        return DashTable(cols: cols, rows: rows.map { wave in
            let gain = gainByWave[wave.wave]
            var cells = [span(String(wave.wave), bold: true),
                         // Wave numbers the game never showed before this one (its Wave Skip card).
                         span((wave.skippedBefore ?? 0) > 0 ? "⤼\(wave.skippedBefore!)" : "", "muted")]
            if counted {
                cells.append(span(gain.map { "+" + grouped($0.total) } ?? "", "good", bold: true))
                cells += mainTypes.map { name in span(gain?.parts[name].map { "+" + grouped($0) } ?? "", typeColour(name)) }
            }
            cells += [span(coinsByWave[wave.wave].flatMap { $0 > 0 ? "+" + abbreviated($0) : nil } ?? "", "warn"),
                      span((wave.seconds.map { $0 / Double(1 + (wave.passedOver ?? 0)) } ?? secondsByWave[wave.wave]).map { String(format: "%.1f", $0) } ?? "", "muted"),
                      span(wave.spawnRate.map(String.init) ?? "?")]
            let reader = statsReader[wave.wave]
            let tail = [span("  " + wave.reader + "/" + (reader ?? "—"), wave.reader == "vote" || !["glyph", nil].contains(reader) ? "warn" : "muted")] + marks(wave)
            return DashRow(cells: cells, tail: tail)
        }, tailTitle: "  Read by")
    }

    /// A capture without STATS has only the chances, and shows them.
    private func lastWavesByChance() -> DashTable {
        let rows = waves.suffix(12).reversed()
        // Protector has a column once it has a chance, where there is the width for one.
        let protector = rows.contains { ($0.chances["Protector"] ?? 0) > 0 }
        let types = mainTypes + (protector ? ["Protector"] : [])
        var cols = [column("wave", 6)]
        cols += types.map { column($0, $0 == "Protector" ? 9 : 6, min: $0 == "Protector" ? 68 : nil) }
        cols += [column("rate", 5), column("speed", 6)]
        return DashTable(cols: cols, rows: rows.map { wave in
            var cells = [span(String(wave.wave), bold: true)]
            cells += types.map { name in span(wave.chances[name].map(percent) ?? "?", wave.chances[name] == 0 ? "muted" : typeColour(name)) }
            cells += [span(wave.spawnRate.map(String.init) ?? "?"), span(wave.speed, "muted")]
            return DashRow(cells: cells, tail: [span("  " + wave.reader, wave.reader == "vote" ? "warn" : "muted")] + marks(wave))
        }, tailTitle: "  Read by")
    }

    // MARK: One wave's table

    /// Every row of the WAVE INFO table for one wave: the newest, or one stepped back to.
    func dashDetail(back: Int) -> DashDetail? {
        guard !waves.isEmpty else { return nil }
        let back = min(max(0, back), waves.count - 1)
        let wave = waves[waves.count - 1 - back]
        var head = [span("Tier \(wave.tier), wave \(wave.wave)", bold: true), span("  read by \(wave.reader)", wave.reader == "vote" ? "warn" : "muted")]
        if !wave.complete { head.append(span("  ✗ incomplete", "bad", bold: true)) }
        if let header = wave.stale { head.append(span("  ⚠ stale: the header showed wave \(header)", "warn")) }
        head.append(span("   active \(wave.activeEnemies.map(String.init) ?? "?") · spawn rate \(wave.spawnRate.map(String.init) ?? "?")"
            + (wave.skipsShown ? " · skips: attack \(wave.skipText(wave.attackSkips)), health \(wave.skipText(wave.healthSkips))" : " · skips: not shown"), "muted"))
        let cols = [column("", 12, right: false)] + columnNames.map { column($0.capitalized, 11) }
        return DashDetail(back: back, head: head, table: DashTable(cols: cols, rows: enemyNames.map { name in
            let row = wave.table[name] ?? []
            return DashRow(cells: [span(name, typeColour(name))] + columnNames.indices.map { span($0 < row.count ? row[$0] : "") })
        }))
    }

    // MARK: The view under the tabs

    func dashView(_ asked: DashShow) -> DashViewFrame {
        var show = asked
        let view = DashView(rawValue: asked.view) ?? .perWave
        show.view = view.rawValue
        // A view with graphs of its own has that many; elsewhere the number is the Capture view's, kept for it.
        show.capture = min(max(0, asked.capture), (view.inner > 1 ? view.inner : captureViewNames.count) - 1)
        show.pick = min(max(0, asked.pick), max(0, picks(in: view) - 1))
        show.infoType = ((asked.infoType % enemyNames.count) + enemyNames.count) % enemyNames.count
        show.trendSection = min(max(0, asked.trendSection), max(0, trendSections.count - 1))
        show.detail = waves.isEmpty ? -1 : min(asked.detail, waves.count - 1)
        // A slice of the battle, where the view is one drawn by the wave: its blocks are made with
        // the model's waves being the range's, so each graph has its full count of points over it.
        let range = view.slices ? waveRange(from: asked.from, to: asked.to) : nil
        (show.from, show.to) = (range?.lowerBound, range?.upperBound)
        return withWaves(range) { DashViewFrame(show: show, blocks: blocks(of: view, show)) }
    }

    /// How many rows a view has to pick from.
    func picks(in view: DashView) -> Int { view == .battles ? battles.count : view == .runs ? runsKnown?.runs.count ?? 0 : 0 }

    private func chart(_ title: String, _ series: [DashSeries], from: Int, to: Int, y: String = "auto", zero: Bool = false) -> DashBlock {
        DashBlock(k: "chart", title: title, series: series, from: from, to: to, y: y, zero: zero)
    }

    private func blocks(of view: DashView, _ show: DashShow) -> [DashBlock] {
        let waiting = DashBlock.line(stats.isEmpty && view.needsStats ? "this view needs the enemy counts from the STATS tab: this capture only watches the game, and does not open it" : "not enough readings yet")
        let complete = waves.filter { $0.complete }
        switch view {
        case .perWave:
            guard gains.count >= 2 else { return [waiting] }
            return [chart("Enemies added per wave (STATS: Total Enemies, one wave to the next)",
                          [DashSeries(name: "enemies added", c: "accent", pts: points(gains.map { ($0.wave, $0.total) }))],
                          from: gains.first!.wave, to: gains.last!.wave)]
        case .perRate:
            let series = buckets(ratios, into: seriesPoints)
            guard series.count >= 2 else { return [waiting] }
            // The running mean keeps the y range sensible and is the figure the coin model wants.
            var sum = 0.0
            let running = series.enumerated().map { index, point -> [Double] in
                sum += point.value
                return [Double(point.wave), (sum / Double(index + 1) * 1000).rounded() / 1000]
            }
            return [chart("Enemies added per wave, per unit of the panel's spawn rate (the coin model's ratio)",
                          [DashSeries(name: "each wave", c: "ranged", pts: points(series)), DashSeries(name: "run so far", c: "fast", pts: running)],
                          from: series.first!.wave, to: ratios.last!.wave)]
        case .byType:
            // Each type's share of what the STATS tab's counts gained, to set beside the panel's
            // chances. Counts wave by wave put Basic far above the rest; shares do not.
            // Basic is last: where two lines share a cell the later one shows.
            let names = (ordinaryTypes.filter { $0 != "Basic" } + ["Basic"]).filter { name in gains.contains { ($0.parts[name] ?? 0) > 0 } }
            guard gains.count >= 2, !names.isEmpty else { return [waiting] }
            // A share is taken over each stretch of waves the chart has a column for: within
            // one wave a rare type's handful is noise.
            let all = buckets(gains.map { gain in (gain.wave, ordinaryTypes.reduce(0.0) { $0 + (gain.parts[$1] ?? 0) }) }, into: seriesPoints / 3)
            return [chart("Each type's share of the ordinary enemies added, by wave, in percent (STATS; the panel's chances are under Wave Info)",
                          names.map { name in
                              let added = buckets(gains.map { ($0.wave, $0.parts[name] ?? 0) }, into: seriesPoints / 3)
                              let shares = zip(added, all).map { [Double($0.wave), $1.value > 0 ? (1000 * $0.value / $1.value).rounded() / 10 : 0] }
                              let now = shares.last.map { String(format: " %.0f%%", $0[1]) } ?? ""
                              return DashSeries(name: name + now, c: typeColour(name), pts: shares)
                          },
                          from: gains.first!.wave, to: gains.last!.wave, y: "percent", zero: true)]
        case .mix:
            let mix = self.mix()
            guard !mix.isEmpty else { return [waiting] }
            return [DashBlock(k: "bars",
                              title: "Share of the ordinary enemies added over the last \(min(50, gains.count)) waves (bar) against the panel's chance (◆), in percent",
                              bars: mix.map { DashBar(name: $0.name, c: typeColour($0.name), cur: ($0.seen * 10).rounded() / 10, base: ($0.panel * 10).rounded() / 10) },
                              note: "each row ends with seen/panel")]
        case .hundreds:
            return hundredsBlocks()
        case .chances:
            let names = ordinaryTypes.filter { $0 != "Basic" }.filter { name in waves.contains { ($0.chances[name] ?? 0) > 0 } }
            guard complete.count >= 2, !names.isEmpty else { return [waiting] }
            return [chart("Spawn chance by wave, in percent (Basic is the rest)",
                          names.map { name in
                              // The legend carries each line's value now.
                              let now = complete.last?.chances[name].map { " " + percent($0) + "%" } ?? ""
                              return DashSeries(name: name + now, c: typeColour(name), pts: points(complete.map { ($0.wave, $0.chances[name] ?? 0) }))
                          },
                          from: complete.first!.wave, to: complete.last!.wave, y: "percent", zero: true)]
        case .rareChances:
            return rareChancesBlocks(complete)
        case .waveInfo:
            return waveInfoBlocks(complete, type: enemyNames[show.infoType])
        case .skips:
            let lines: [(name: String, colour: String, value: (WaveRecord) -> Int?)] = [
                ("attack skips", "fast", { $0.attackSkips }), ("health skips", "basic", { $0.healthSkips }), ("active enemies", "ranged", { $0.activeEnemies }),
            ]
            let series: [DashSeries] = lines.compactMap { line in
                let values = complete.compactMap { wave in line.value(wave).map { (wave: wave.wave, value: Double($0)) } }
                guard values.count >= 2 else { return nil }
                return DashSeries(name: "\(line.name) \(Int(values.last!.value))", c: line.colour, pts: points(values))
            }
            guard !series.isEmpty else { return [.line("not enough readings yet")] }
            return [chart("Enemy attack and health level skips so far, and the enemies active, by wave (WAVE INFO's footer)", series,
                          from: complete.first!.wave, to: complete.last!.wave, zero: true)]
        case .coins:
            return coinsBlocks()
        case .upgrades:
            return upgradesBlocks()
        case .gems:
            return gemsBlocks()
        case .battleStats:
            guard let sweep = latestSweep, !sweep.sections.isEmpty else {
                return [.line(stats.isEmpty ? "this view needs the STATS tab: this capture only watches the game, and does not open it"
                    : "no pass through the whole STATS list has been made in this battle yet (the capture makes one from time to time)")]
            }
            return [DashBlock(k: "sections", sections: sweep.sections.map { section in
                DashSection(name: section.name, rows: section.rows.map { row in
                    // A figure in none of the forms the list writes was misread ("$169 82M").
                    DashSectionRow(label: row.label, value: row.value, odd: FigureFormat.of(FigureFormat.compact(row.value)) == nil ? true : nil)
                })
            }, wave: sweep.wave, pass: sweepCount)]
        case .trends:
            return trendsBlocks(show.trendSection)
        case .battles:
            return battlesBlocks(show.pick)
        case .capture:
            return captureBlocks(show.capture, complete)
        case .runTotals:
            return runTotalsBlocks()
        case .versus:
            return versusBlocks(show.capture)
        case .runs:
            return runsBlocks(show.pick)
        case .cards:
            return cardsBlocks()
        case .perks:
            return perksBlocks()
        }
    }

    /// The run by the hundred waves, in figures: how many enemies each hundred added, how many
    /// that is per unit of the panel's spawn rate, and each type's share of them beside the chance
    /// the panel gave it.
    private func hundredsBlocks() -> [DashBlock] {
        let rows = hundreds()
        guard !rows.isEmpty else { return [.line("this view needs the enemy counts from the STATS tab: this capture only watches the game, and does not open it")] }
        let types = ordinaryTypes.filter { name in rows.contains { ($0.mix[name]?.seen ?? 0) > 0 || ($0.mix[name]?.panel ?? 0) > 0 } }
        let cols = [column(" waves", 12, right: false), column("counted", 8), column("rate", 7), column("added", 9), column("per rate", 10)]
            + types.map { column($0, 14, colour: typeColour($0)) }
        var out: [DashBlock] = [
            .line("The run by the hundred waves: enemies added (STATS), per unit of the panel's spawn rate, and each type's share seen / the panel's chance"),
            DashBlock(k: "table", table: DashTable(cols: cols, rows: rows.map { row in
                DashRow(cells: [span(" \(row.from)–\(row.from + 99)"),
                                // A hundred with waves missing is dimmed: its figures rest on fewer waves.
                                span(String(row.waves), row.waves < 100 ? "muted" : nil),
                                span(String(format: "%.1f", row.rate)), span(grouped(row.added), "good"),
                                span(row.ratio.map { String(format: "%.2f", $0) } ?? "", bold: true)]
                    + types.map { name in span(row.mix[name].map { String(format: "%.1f / %.1f", $0.seen, $0.panel) } ?? "") })
            }, keep: "tail")),
        ]
        if let run = overallRatio { out.append(.line(String(format: " the run so far: %.2f per rate unit over %d waves", run, gains.count))) }
        return out
    }

    /// The elites' and the fleets' chances by wave. The three of a group share one chance as a
    /// rule and are then one line; a group whose three differ has a line for each.
    private func rareChancesBlocks(_ complete: [WaveRecord]) -> [DashBlock] {
        let colours = ["elite", "fleet", "basic", "good", "ranged", "fast"]
        let lines: [(name: String, of: String)] = chanceGroups.flatMap { group -> [(name: String, of: String)] in
            let alike = complete.allSatisfy { wave in Set(group.names.map { wave.chances[$0] ?? 0 }).count == 1 }
            return alike ? [(group.label, group.names[0])] : group.names.map { ($0, $0) }
        }.filter { line in complete.contains { ($0.chances[line.of] ?? 0) > 0 } }
        guard complete.count >= 2 else { return [.line("not enough readings yet")] }
        guard !lines.isEmpty else { return [.line("no elite or fleet has had a chance in this battle yet")] }
        return [chart("Elite and fleet spawn chances by wave, in percent",
                      lines.enumerated().map { index, line in
                          let now = complete.last?.chances[line.of].map { " " + percent($0) + "%" } ?? ""
                          return DashSeries(name: line.name + now, c: colours[index % colours.count], pts: points(complete.map { ($0.wave, $0.chances[line.of] ?? 0) }))
                      },
                      from: complete.first!.wave, to: complete.last!.wave, zero: true)]
    }

    /// One enemy's WAVE INFO values over the battle: its health, attack, speed and mass, and the
    /// spawn rate. They differ by many orders of magnitude, so each line is drawn over its own
    /// range, from its lowest reading (0) to its highest (100); health, attack and mass, which
    /// multiply, are placed by their logarithm. The legend gives each line's real first and last values.
    private func waveInfoBlocks(_ complete: [WaveRecord], type: String) -> [DashBlock] {
        // A wave's table has the type's five cells; a wave given without one has Basic's three.
        let cell: (WaveRecord, Int) -> String? = { wave, index in
            if let row = wave.table[type], row.count > index, !row[index].isEmpty { return row[index] }
            guard type == "Basic" else { return nil }
            return index == 1 ? wave.health : index == 2 ? wave.attack : index == 3 ? wave.speed : nil
        }
        let lines: [(name: String, colour: String, log: Bool, text: (WaveRecord) -> String?)] = [
            ("Health", "basic", true, { cell($0, 1) }),
            ("Attack", "fast", true, { cell($0, 2) }),
            ("Speed", "ranged", false, { cell($0, 3) }),
            ("Mass", "tank", true, { cell($0, 4) }),
            ("Spawn rate", "good", false, { $0.spawnRate.map(String.init) }),
        ]
        let series: [DashSeries] = lines.compactMap { line in
            let values = complete.compactMap { wave -> (wave: Int, value: Double)? in
                guard let value = line.text(wave).flatMap(panelAmount), value > 0 else { return nil }
                return (wave.wave, line.log ? log10(value) : value)
            }
            guard values.count >= 2, let low = values.map({ $0.value }).min(), let high = values.map({ $0.value }).max(), high > low,
                  let first = complete.first.flatMap(line.text), let last = complete.last.flatMap(line.text) else { return nil }
            return DashSeries(name: "\(line.name) \(first)→\(last)" + (line.log ? " (log)" : ""), c: line.colour,
                              pts: points(values.map { ($0.wave, 100 * ($0.value - low) / (high - low)) }))
        }
        guard !series.isEmpty else { return [.line("\(type): not enough readings yet, or its values have not moved ( ,  . another enemy)")] }
        return [chart("WAVE INFO values for \(type) by wave ( ,  . another enemy), each line over its own range: the legend gives its first and last values",
                      series, from: complete.first!.wave, to: complete.last!.wave, y: "hidden")]
    }

    /// What the battle is earning: the rows of the STATS tab's other sections that are read
    /// with every count. Each is shown as the tab writes it, with what it has gained lately;
    /// the coins earned are also drawn wave by wave.
    private func coinsBlocks() -> [DashBlock] {
        let keys = moreKeys
        guard !keys.isEmpty else {
            return [.line(stats.isEmpty ? "this view needs the rows beside the enemy counts on the STATS tab: this capture only watches the game, and does not open it"
                : "this run kept no rows from the STATS tab's other sections (they are kept in runs made since this view was added)")]
        }
        let rows = keys.map { key in (key: key, now: moreNow(key)) }
        let over = rows.compactMap { $0.now?.over }.max() ?? 0
        let table = DashBlock(k: "table", table: DashTable(
            cols: [column("section", 22, right: false), column("row, as STATS writes it", 22, right: false), column("now", 14),
                   column(over > 0 ? "last \(over) waves" : "", 15)],
            rows: rows.enumerated().map { at, row in
                // A row is kept as "Section/Row". Its section has a column of its own and is said once, at the first of
                // its rows: until 2026-12-25 every row was the whole path ("Killed With Effect Active/Amplify Bot").
                // A row whose heading was off the screenshot ("?/Row") has no section to name.
                let (section, name) = sectionAndRow(row.key)
                let above = at > 0 ? sectionAndRow(rows[at - 1].key).section : nil
                return DashRow(cells: [span(section == above ? "" : section, "muted"), span(name), span(row.now?.text ?? "?", bold: true),
                                       span(row.now?.gained.map { "+" + abbreviated($0) } ?? "", (row.now?.gained ?? 0) > 0 ? "good" : "muted")])
            }))
        let gains = keys.first { $0.hasSuffix("/Coins Earned") }.map { moreGains($0) } ?? []
        guard gains.count >= 2 else { return [table] }
        // The axis is in the unit the largest value is written in.
        let (suffix, unit) = axisUnit(gains.map { $0.value }.max() ?? 0)
        let recent = gains.suffix(10).map { $0.value }
        let now = recent.isEmpty ? "" : " " + abbreviated(recent.reduce(0, +) / Double(recent.count))
        let coins = chart("Coins earned per wave" + (suffix.isEmpty ? "" : ", in \(suffix)") + " (STATS: Coins Earned, one reading to the next)",
                          [DashSeries(name: "coins per wave" + now, c: "fast", pts: points(gains.map { ($0.wave, $0.value / unit) }))],
                          from: gains.first!.wave, to: gains.last!.wave, zero: true)
        return [DashBlock(k: "row", children: [table, coins], first: 54, minRest: 50)]
    }

    /// What --upgrades has bought: the preset in use and why, the cash, what the list waits
    /// for, each upgrade bought, and the last visits.
    private func upgradesBlocks() -> [DashBlock] {
        let tally = upgrades
        guard !tally.isEmpty else {
            return [.line(replaying ? "this run bought no upgrades" : "no upgrades bought yet (they are bought by an upgrade preset, while buying upgrades is on)")]
        }
        let cash = shownHud.cashText.map { "cash \($0) now" }
            ?? (tally.cash ?? next.exportCash).map { "cash $" + abbreviated($0) + ((tally.cash != nil ? tally.cashWave : nil).map { " at wave \($0)" } ?? "") }
        let head = [tally.preset.map { "preset \($0)" } ?? "no preset", tally.presetWhy, cash,
                    next.exportAt.map { "the game's next export " + until($0) }].compactMap { $0 }.joined(separator: " · ")
        let sums = "\(tally.visits) visit\(tally.visits == 1 ? "" : "s") · \(tally.levels) levels for $\(abbreviated(tally.cost))"
            + (pauses.visits > 0 ? " · the game paused \(ageText(pauses.visitSeconds)) for them" : "")
            + (tally.waiting.map { " · waiting for: " + $0 } ?? "")
        let bought = DashBlock(k: "table", table: DashTable(
            cols: [column("upgrade", 26, right: false), column("bought", 8), column("level", 8), column("spent", 12), column("last", 8)],
            rows: tally.rows.map { row in
                DashRow(cells: [span(row.stat), span("+\(row.levels)", row.levels > 0 ? "good" : "muted", bold: row.levels > 0), span(row.level.map(String.init) ?? ""),
                                span("$" + abbreviated(row.cost)), span(row.wave.map { "W\($0)" } ?? "", "muted")],
                        tail: row.note.map { [span("  " + $0, "warn")] })
            }, keep: "tail", empty: "nothing bought yet"))
        let visits = DashBlock(k: "table", table: DashTable(
            cols: [column("visit", 8, right: false), column("levels", 8), column("cost", 11), column("paused", 8)],
            rows: tally.recent.reversed().map { visit in
                let colour: String? = visit.levels > 0 ? nil : "muted"
                return DashRow(cells: [span(visit.wave.map { "W\($0)" } ?? "", colour), span("+\(visit.levels)", colour), span("$" + abbreviated(visit.cost), colour),
                                       span(String(format: "%.0fs", visit.seconds), colour)],
                               tail: [span("  " + visit.why, colour)])
            }, tailTitle: "  Why"))
        return [.line(headed(head), tally.preset == nil ? "warn" : nil), .line(sums), DashBlock(k: "row", children: [bought, visits], first: 78, minRest: 40)]
    }

    /// The gems the run has taken, and the looks made for them.
    private func gemsBlocks() -> [DashBlock] {
        let gems = gemLog
        guard gems.looks > 0 || gems.floatingTaken > 0 || gems.floatingMisses > 0 else {
            return [.line(replaying ? "this run made no looks for gems" : "no gems looked for yet (they are taken while taking gems is on)")]
        }
        return [
            .line("◆ +\(gemsGained) gems this run" + (gemsNow.map { " (\($0) now)" } ?? "") + (next.adGemAt.map { " · the next look for the ad gem " + until($0) } ?? ""), "accent"),
            .line("Ad gem: \(gems.adClaims) claimed, +\(gems.adGems) gems, in \(gems.looks) looks · floating gem: \(gems.floatingTaken) tapped, +\(gems.floatingGems) gems, "
                + "\(gems.floatingMisses) looks found none"),
            DashBlock(k: "table", table: DashTable(cols: [column("wave", 8, right: false)], rows: gems.recent.reversed().map { entry in
                DashRow(cells: [span(entry.wave.map { "W\($0)" } ?? "", "muted")], tail: [span(entry.text)])
            }, tailTitle: "What")),
        ]
    }

    /// One section of the STATS list across the battle's passes through it: each row as first
    /// read, at the pass before, and now, with what it gained between those two and at what rate.
    private func trendsBlocks(_ asked: Int) -> [DashBlock] {
        let sections = trendSections
        guard !sections.isEmpty else {
            return [.line(stats.isEmpty ? "this view needs the STATS tab: this capture only watches the game, and does not open it"
                : "no pass through the whole STATS list has been made in this battle yet")]
        }
        let index = min(max(0, asked), sections.count - 1)
        return [
            .text([span("Section \(index + 1) of \(sections.count) ( ,  . ): ", "accent"), span(sections[index], bold: true),
                   span("   pass \(sweepCount) of this battle" + (latestSweep?.wave.map { ", at wave \($0)" } ?? "")
                       + (sweepCount < 2 ? ": a second pass will show what each row gained" : ""), "muted")]),
            DashBlock(k: "table", table: DashTable(
                cols: [column("row", 30, right: false), column("first pass", 13), column("pass before", 13), column("now", 13), column("gained", 12), column("an hour", 12)],
                rows: trend(section: sections[index]).map { row in
                    DashRow(cells: [span(row.label, "muted"), span(row.first, "muted"), span(row.before, "muted"), span(row.now, bold: true),
                                    span(row.gained.map { $0 > 0 ? "+" + abbreviated($0) : "" } ?? "", "good"), span(row.perHour.map { $0 > 0 ? abbreviated($0) : "" } ?? "")])
                })),
        ]
    }

    /// Every battle of the run, the newest first: a run made with --auto-restart has several.
    /// The graphs are of the one in hand unless another is opened: the row picked ( ,  . ) is
    /// opened with Enter, and [ ] go to the battle before and after from any view.
    private func battlesBlocks(_ pick: Int) -> [DashBlock] {
        guard !battles.isEmpty else { return [.line("not enough readings yet")] }
        let inHand = battles.count, shown = battle
        return [
            .text([span(battles.count > 1 ? "Battle \(shown) of \(battles.count) is shown" + (shown == inHand ? " (the current battle)" : "") : "One battle so far",
                        shown == inHand ? "muted" : "accent"),
                   span(battles.count > 1 ? "   ,  .  pick a battle · Enter opens it · [ ]  the battle before and after · r  the current battle" : "", "muted")]),
            DashBlock(k: "table", table: DashTable(
                cols: [column("", 2, right: false), column("battle", 7, right: false), column("tier", 5), column("waves", 13), column("read", 7),
                       column("skipped", 9, min: 150), column("time", 10), column("enemies", 12), column("coins", 11), column("coins / hour", 12, min: 100),
                       column("cells", 9, min: 110), column("gems", 6, min: 120), column("upgrades", 18, min: 150)],
                rows: battles.reversed().enumerated().map { place, battle in
                    let current = battle.id == inHand, open = battle.id == shown && !current
                    return DashRow(cells: [span(place == pick && battles.count > 1 ? "▸" : "", "accent", bold: true),
                                           span("\(battle.id)" + (current ? " ◂" : ""), current || open ? "accent" : nil, bold: current || open), span(String(battle.tier)),
                                           span("\(battle.firstWave)–\(battle.lastWave)"), span(String(battle.rows)), span(battle.skipped > 0 ? String(battle.skipped) : "", "muted"),
                                           span(clock(battle.ranSeconds)), span(battle.enemies ?? ""), span(battle.coins ?? "", "good"),
                                           span(battle.coinsPerHour.map { abbreviated($0) } ?? "", "good"), span(battle.cells ?? ""),
                                           span(battle.gems > 0 ? "+\(battle.gems)" : "", "accent"),
                                           span(battle.upgradeLevels > 0 ? "+\(battle.upgradeLevels) $\(abbreviated(battle.upgradeCost))" : "")],
                                   tail: [span("  " + (battle.endedAt.map { "at wave \($0)" + (battle.endedBy.map { ", \($0)" } ?? "") } ?? (current && !replaying ? "under way" : ""))
                                               + (open ? "  · shown" : ""), battle.endedAt == nil ? "muted" : "warn")])
                }, tailTitle: "  Ended", focus: battles.count > 1 ? pick : nil)),
        ]
    }

    /// The run as a whole: what its battles come to, per hour of real time, and the best and
    /// the average battle by each measure. A total says how many battles it is of when the
    /// coins or cells of some were never read.
    private func runTotalsBlocks() -> [DashBlock] {
        guard !battles.isEmpty else { return [.line("not enough readings yet")] }
        let totals = self.totals
        let ended = battles.filter { $0.endedAt != nil }.count
        func row(_ label: String, _ value: String, _ colour: String? = nil) -> DashRow { DashRow(cells: [span(headed(label), "muted"), span(value, colour, bold: true)]) }
        let none = "not read"
        let run = DashBlock(k: "table", table: DashTable(
            cols: [column("the run so far", 18, right: false), column("", 40, right: false)],
            rows: [row("battles", "\(totals.battles)" + (ended > 0 ? " (\(ended) ended)" : "")),
                   row("tier", totals.tiers.map(String.init).joined(separator: ", ")),
                   row("waves reached", grouped(Double(totals.wavesReached)) + " (\(grouped(Double(totals.wavesRead))) read"
                       + (totals.skipped > 0 ? ", \(grouped(Double(totals.skipped))) skipped by the game)" : ")")),
                   row("time in battle", clock(totals.seconds)),
                   row("coins", totals.coinsBattles > 0 ? totals.covered(abbreviated(totals.coins), totals.coinsBattles) : none, "good"),
                   row("cells", totals.cellsBattles > 0 ? totals.covered(abbreviated(totals.cells), totals.cellsBattles) : none),
                   row("coins an hour", totals.coinsPerHour.map { abbreviated($0) } ?? none, "good"),
                   row("cells an hour", totals.cellsPerHour.map { abbreviated($0) } ?? none),
                   row("waves an hour", totals.wavesPerHour.map { grouped($0) } ?? none),
                   row("gems", totals.gems > 0 ? "+\(totals.gems)" : "none", "accent"),
                   row("upgrades", totals.upgradeLevels > 0 ? "+\(grouped(Double(totals.upgradeLevels))) levels for $\(abbreviated(totals.upgradeCost))" : "none")]))
        func best(_ label: String, _ found: (battle: Int, value: Double)?, _ mean: Double?, _ text: (Double) -> String) -> DashRow {
            DashRow(cells: [span(headed(label), "muted"), span(found.map { text($0.value) } ?? "", bold: true), span(found.map { String($0.battle) } ?? "", "accent"),
                            span(mean.map(text) ?? "")])
        }
        let count = Double(max(1, totals.battles))
        let battleByBattle = DashBlock(k: "table", table: DashTable(
            cols: [column("battle by battle", 18, right: false), column("best", 12), column("in battle", 11), column("average", 12)],
            rows: [best("wave reached", totals.bestWave, Double(totals.wavesReached) / count, grouped),
                   best("coins", totals.bestCoins, totals.coinsBattles > 0 ? totals.coins / Double(totals.coinsBattles) : nil, abbreviated),
                   best("coins an hour", totals.bestCoinsPerHour, totals.coinsPerHour, abbreviated),
                   best("cells", totals.bestCells, totals.cellsBattles > 0 ? totals.cells / Double(totals.cellsBattles) : nil, abbreviated),
                   best("time", totals.longest, totals.seconds / count, clock),
                   best("enemies", totals.bestEnemies, totals.enemiesBattles > 0 ? totals.enemies / Double(totals.enemiesBattles) : nil, abbreviated)]))
        return [
            .text([span("Run ", "muted"), span(runName(folder), bold: true),
                   span("   " + folder.split(separator: "/").suffix(2).joined(separator: "/") + (relaunches > 0 ? " · started again \(relaunches) time\(relaunches == 1 ? "" : "s")" : "")
                       + " · per hour is of real time", "muted")]),
            DashBlock(k: "row", children: [run, battleByBattle], first: 62, minRest: 50),
        ]
    }

    /// One figure of each battle of the run, battle by battle: the arrows go through the figures.
    private func versusBlocks(_ inner: Int) -> [DashBlock] {
        let measures: [(title: String, name: String, colour: String, money: Bool, value: (BattleSummary) -> Double?)] = [
            ("Coins an hour of real time, battle by battle", "coins an hour", "fast", true, { $0.coinsPerHour }),
            ("The wave each battle reached", "wave reached", "accent", false, { Double($0.waveReached) }),
            ("Minutes each battle ran", "minutes", "ranged", false, { $0.ranSeconds >= 1 ? $0.ranSeconds / 60 : nil }),
            ("Enemies each battle counted (STATS: Total Enemies)", "enemies", "tank", true, { $0.enemiesAmount }),
        ]
        let measure = measures[min(max(0, inner), measures.count - 1)]
        let points = battles.compactMap { battle in measure.value(battle).map { (battle: battle.id, value: $0) } }
        guard points.count >= 2 else {
            return [.line(battles.count < 2 ? "the run has had one battle: this view sets a run's battles side by side (Auto-restart starts the next when one ends)"
                : "fewer than two of the run's battles have their \(measure.name) read")]
        }
        let (suffix, unit) = measure.money ? axisUnit(points.map { $0.value }.max() ?? 0) : ("", 1)
        func written(_ value: Double) -> String { measure.money ? abbreviated(value) : grouped(value) }
        let best = points.max { $0.value < $1.value }!, mean = points.reduce(0.0) { $0 + $1.value } / Double(points.count)
        return [
            .text([span("best: battle \(best.battle), ", "muted"), span(written(best.value), "good", bold: true),
                   span("   the mean of \(points.count) battles: \(written(mean))   the last: \(written(points.last!.value))", "muted")]),
            DashBlock(k: "chart", title: measure.title + (suffix.isEmpty ? "" : ", in \(suffix)"),
                      series: [DashSeries(name: measure.name, c: measure.colour, pts: points.map { [Double($0.battle), ($0.value / unit * 1000).rounded() / 1000] })],
                      from: points.first!.battle, to: points.last!.battle, y: "auto", zero: true, x: "battle"),
        ]
    }

    /// Every run there is, the newest first, each in a line of its totals: the row picked is
    /// opened with Enter, and { } go to the run before and after from any view.
    private func runsBlocks(_ pick: Int) -> [DashBlock] {
        guard let known = runsKnown, !known.runs.isEmpty else {
            return [.line(runsKnown?.reading == true ? "reading the runs' folders…" : "no other runs are known here (the folders beside this run's are read when the dashboard starts)")]
        }
        let runs = Array(known.runs.reversed())
        return [
            .text([span("\(runs.count) run\(runs.count == 1 ? "" : "s")" + (known.reading ? " so far (reading the folders…)" : ""), "muted"),
                   span("   ,  .  pick a run · Enter opens it · { }  the run before and after · r  back", "muted")]),
            DashBlock(k: "table", table: DashTable(
                cols: [column("", 2, right: false), column("run", 13, right: false), column("folders", 8, min: 130), column("tier", 6), column("battles", 8),
                       column("best wave", 10), column("waves", 9, min: 110), column("time", 10), column("coins", 11), column("coins / hour", 12),
                       column("cells", 9, min: 100), column("gems", 6, min: 120)],
                rows: runs.enumerated().map { place, run in
                    let totals = run.totals, shown = run.id == known.shown
                    let ended = run.battles.last.flatMap { battle in battle.endedAt.map { "ended at wave \($0)" + (battle.endedBy.map { ", \($0)" } ?? "") } }
                    return DashRow(cells: [span(place == pick ? "▸" : "", "accent", bold: true), span(runName(run.id), shown ? "accent" : nil, bold: shown),
                                           span(run.folders.count > 1 ? String(run.folders.count) : "", "muted"),
                                           span(totals.tiers.map(String.init).joined(separator: ",")), span(String(totals.battles)),
                                           span(totals.bestWave.map { grouped($0.value) } ?? ""), span(grouped(Double(totals.wavesReached))), span(clock(totals.seconds)),
                                           span(totals.coinsBattles > 0 ? abbreviated(totals.coins) : "", "good"), span(totals.coinsPerHour.map { abbreviated($0) } ?? "", "good"),
                                           span(totals.cellsBattles > 0 ? abbreviated(totals.cells) : ""), span(totals.gems > 0 ? "+\(totals.gems)" : "", "accent")],
                                   tail: [span("  " + [run.live ? "being captured" : nil, shown ? "shown" : nil, run.live ? nil : ended].compactMap { $0 }.joined(separator: " · "),
                                               run.live ? "good" : shown ? "accent" : "muted")])
                }, tailTitle: "  ", focus: pick)),
        ]
    }

    // MARK: The capture's own graphs

    /// A chart of seconds by wave. The figure after a name is its mean over the last ten.
    private func secondsChart(_ title: String, _ lines: [(name: String, colour: String, series: [(wave: Int, value: Double)])]) -> DashBlock {
        let last = lines.compactMap { $0.series.last?.wave }.max() ?? 0, first = lines.compactMap { $0.series.first?.wave }.min() ?? 0
        return chart(title, lines.map { line in
            let now = line.series.suffix(10).map { $0.value }
            let recent = now.isEmpty ? "" : String(format: " %.1fs", now.reduce(0, +) / Double(now.count))
            return DashSeries(name: line.name + recent, c: line.colour, pts: points(line.series))
        }, from: first, to: last, zero: true)
    }

    /// How the reading itself went, as opposed to what was read.
    private func captureBlocks(_ inner: Int, _ complete: [WaveRecord]) -> [DashBlock] {
        switch inner {
        case 0:
            // One cell for each wave of the battle, in two rows: how WAVE INFO was read and how
            // STATS was. Trouble shows as a stretch of colour, where it began and ended.
            let health = self.health(cells: 10_000_000)
            guard !health.waveInfo.isEmpty else { return [.line("not enough readings yet")] }
            var rows = [DashStripRow(label: "Wave Info", states: health.waveInfo)]
            if !stats.isEmpty { rows.append(DashStripRow(label: "STATS", states: health.stats)) }
            return [DashBlock(k: "strip", title: "How each wave was read", from: health.from, to: health.to, strip: rows)]
        case 1:
            guard paces.count >= 2 else { return [.line("not enough readings yet")] }
            return [secondsChart("Seconds each wave took, from when each was screenshotted (the figure after a name is its mean over the last ten)", [("a wave", "ranged", paces)])]
        case 2:
            let visits = waves.compactMap { wave in wave.visitSeconds.map { (wave: wave.wave, value: $0) } }
            guard visits.count >= 2 else {
                return [.line("this run has no times for its visits to WAVE INFO (they are recorded in runs made since this graph was added, by a capture that opens it)")]
            }
            // Both are seconds. The visit is the only time STATS is not being watched.
            return [secondsChart("Seconds away from STATS on each wave's visit to WAVE INFO, against the seconds the wave took",
                                 [("a wave", "ranged", paces), ("away at WAVE INFO", "fast", visits)])]
        case 3:
            let delays = waves.compactMap { wave in wave.readSeconds.map { (wave: wave.wave, value: $0) } }
            guard delays.count >= 2, !(replaying && delays.allSatisfy { $0.value > 86_400 }) else {
                return [.line("this run has no times from screenshot to written row (recorded in runs made since this graph was added)")]
            }
            return [secondsChart("Seconds from a wave's WAVE INFO screenshot to its row being written: the row waits for the wave to end, for its last count"
                + (readingBehind > 0 ? " (\(readingBehind) waiting now)" : ""), [("screenshot to row", "fast", delays)])]
        case 4:
            // The matcher converging: the share of readings that needed the vote should fall as
            // drawings are learned. The count of drawings has its own scale, as its name says.
            let counted = stats.filter { $0.complete }
            guard complete.count >= 2 else { return [.line("not enough readings yet")] }
            let drawings = waves.compactMap { wave in wave.learned.map { (wave: wave.wave, value: Double($0)) } }
            let most = drawings.map { $0.value }.max() ?? 0
            var series = [DashSeries(name: "Wave Info by vote", c: "ranged", pts: points(buckets(complete.map { ($0.wave, $0.reader == "vote" ? 100.0 : 0) }, into: seriesPoints / 4)))]
            if counted.count >= 2 {
                series.append(DashSeries(name: "STATS by vote", c: "fast", pts: points(buckets(counted.map { ($0.wave, $0.byGlyph ? 0 : 100.0) }, into: seriesPoints / 4))))
            }
            if most > 0 {
                series.append(DashSeries(name: "drawings learned 0→\(Int(most)) (own scale)", c: "good", pts: points(drawings.map { ($0.wave, 100 * $0.value / most) })))
            }
            return [chart("Share of readings that needed the vote, in percent" + (waiting > 0 ? " (\(waiting) drawings wait for a second sighting)" : ""), series,
                          from: complete.first!.wave, to: complete.last!.wave, y: "percent", zero: true)]
        default:
            return accountBlocks()
        }
    }

    /// What became of the battle's waves, what the tool paused the game for, and the disk.
    private func accountBlocks() -> [DashBlock] {
        let skipped = skippedThisBattle, unread = unreadThisBattle, passed = passedOverThisBattle
        let told = waves.contains { $0.skippedBefore != nil }
        var out: [DashBlock] = [
            .line("waves of this battle: \(waves.count) read"
                + (told ? " · \(skipped) the game never showed (its Wave Skip card)" + (unseenThisBattle > 0 ? " · \(unseenThisBattle) went by while the capture was away" : "")
                        + (passed > 0 ? " · \(passed) the capture passed over" : "")
                        + (gameSkipped.map { "; the game's own count of skipped at the last sweep: \($0)" } ?? "")
                    : " · this run's rows do not say which wave numbers the game skipped"), nil),
            .line(unread > 0 ? "\(unread) wave\(unread == 1 ? "" : "s") the game showed \(unread == 1 ? "has" : "have") no row: lower Game speed if this grows"
                : told ? "every wave the game showed has a row" + (passed > 0 ? ", but for those passed over" : "") : "", unread > 0 ? "warn" : "good"),
            .line("the game paused for the capture: \(pauses.sweeps) sweep\(pauses.sweeps == 1 ? "" : "s") of STATS, \(ageText(pauses.sweepSeconds))"
                + " · \(pauses.visits) visit\(pauses.visits == 1 ? "" : "s") to the upgrade panel, \(ageText(pauses.visitSeconds))"
                + (pausedShare.map { String(format: " · %.0f%% of the \(showsBattleInHand ? "run" : "battle")", 100 * $0) } ?? "")),
        ]
        if let free = next.freeGB {
            out.append(.line(String(format: "disk: %.1f GB free", free) + (next.folderMB.map { String(format: " · this run's folder holds %.0f MB", $0) } ?? ""),
                             free < lowDiskGigabytes ? "bad" : "muted"))
        }
        let again = max(relaunches, next.relaunches)
        out.append(.line("text recognition: " + (next.recogniserFailing ? "failing" : "answering")
            + (again > 0 ? " · the capture has been started again \(again) time(s) this run" : ""), next.recogniserFailing ? "bad" : "muted"))
        return out
    }

    // MARK: Everything, once

    /// The whole model as the lines the dashboard's program is sent, with a line after each
    /// view that asks for it to be drawn: every view, and each of the Capture view's own graphs.
    /// (--replay --render, and the frames the dashboard's own tests draw from.)
    func dashEverything() -> Data {
        var lines = Data()
        lines += dashboardLine(dashHello(motion: false))
        lines += dashboardLine(DashLog(lines: dashLog(after: -1)))
        lines += dashboardLine(dashStatus())
        lines += dashboardLine(dashPanels())
        for view in DashView.allCases {
            for inner in 0..<view.inner {
                lines += dashboardLine(dashView(DashShow(view: view.rawValue, capture: inner)))
                lines += Data("{\"type\":\"render\"}\n".utf8)
            }
        }
        return lines
    }

    // MARK: The log

    func dashLog(after id: Int) -> [DashLogLine] {
        logLines.drop { $0.id <= id }.map { line in
            let kind: String = {
                switch line.kind {
                case .wave: return "wave"
                case .vote: return "vote"
                case .learned: return "learned"
                case .warning: return "warning"
                case .problem: return "problem"
                case .note: return "note"
                }
            }()
            return DashLogLine(id: line.id, kind: kind, text: line.text, routine: line.routine ? true : nil)
        }
    }
}
