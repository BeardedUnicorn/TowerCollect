// The letter of a total that only grows, held to the total before it.
//
// The STATS list writes a large figure with two decimals and a letter ("62.89s"). The recogniser
// reads the letter "s" as a 5 or as an "S", and a "Q" or a "q" as a 0 or a 9: "62.895", "17.30S",
// "2.470". The first and the last are no form the game writes; "17.30S" is one, a thousand times
// too high, and nothing marked it. In 21 runs up to 2026-12-22, 1,001 figures of Damage were kept
// with a digit for their letter and 239 as an "S" (880 and most of the others in the run of
// 2026-12-19 13:18). Only ROUND STATS was held to anything (`suffixReadAsDigit`).
//
// A battle's totals never fall, and from one film to the next they grow less than a hundredfold
// but for a few early in a battle, while two letters are a thousandfold apart: the total before
// allows one of them at the most. A letter nothing settles is left unread: guessed wrong it is a
// figure a thousand times off, which is worse than no figure.

import Foundation

/// The letters a digit in a third decimal may stand for: the panel's rule (`repairNumber`), with
/// the letter left open where two or three look the same.
let suffixesReadAsDigit: [String: [String]] = ["8": ["B"], "0": ["O", "Q", "q"], "5": ["s", "S"], "9": ["q"]]

/// How many times a total may grow from one film to the next and still be held to it.
let totalGrowthAtMost = 100.0

/// Whether a row of STATS is a total of the battle: not a rate, a time, a share or a record of
/// one moment, all of which may fall or stand still.
func isRunningTotal(_ section: String, _ label: String) -> Bool {
    guard section != shareSection, section != "Records", StatsNames.rows(of: section).contains(label) else { return false }
    return !label.hasSuffix("Per Hour") && !label.hasSuffix("Time") && !label.contains(" / ")
}

/// The figures a total as read may be, by its letter alone. One when the letter is not in doubt.
func totalSpellings(_ text: String) -> [String] {
    let compact = FigureFormat.compact(text)
    if let m = firstMatch(#"^(\$?\d+\.\d{2})(\d)$"#, in: compact) { return (suffixesReadAsDigit[m[2]] ?? []).map { m[1] + $0 } }
    if let m = firstMatch(#"^(\d+\.\d{2})[sS]$"#, in: compact) { return [m[1] + "s", m[1] + "S"] }
    return [compact]
}

/// The totals of the battle in hand as last settled, by row ("Damage/Orbs").
struct RunningTotals: Sendable {
    private var battle: Int? = nil
    private var last: [String: ClosedRange<Double>] = [:]
    /// The figures that did not fit the total before them: a long step, or a misreading. The next
    /// is held to either, and one that fits it says which it was.
    private var missed: [String: ClosedRange<Double>] = [:]

    struct Settled: Equatable {
        /// The rows, with a letter put right and an unsettled figure left empty (unread).
        var sections: [String: [String: String]]
        /// What was read for each figure put right, and for each left unread, by "Section/Row".
        var mended: [String: String] = [:]
        var misread: [String: String] = [:]
    }

    private func fits(_ figure: String, _ before: ClosedRange<Double>?) -> Bool {
        guard let before = before, let here = figureRange(figure) else { return false }
        return here.upperBound >= before.lowerBound && here.lowerBound <= max(before.upperBound, 1) * totalGrowthAtMost
    }

    /// One film's rows, under the game's own names. `sure` are the rows spelled from their glyphs,
    /// whose letter is not in doubt.
    mutating func settle(_ sections: [String: [String: String]], battle: Int, sure: Set<String> = []) -> Settled {
        if battle != self.battle { (self.battle, last, missed) = (battle, [:], [:]) }
        var settled = Settled(sections: sections)
        for (section, rows) in sections {
            for (label, text) in rows where !text.isEmpty && isRunningTotal(section, label) {
                let key = "\(section)/\(label)"
                let known = sure.contains(key) && !suffixReadAsDigit(text)
                let spellings = known ? [FigureFormat.compact(text)] : totalSpellings(text)
                let steady = spellings.filter { fits($0, last[key]) }
                let right = steady.isEmpty ? spellings.filter { fits($0, missed[key]) } : steady
                var figure: String? = text
                if suffixReadAsDigit(text) || text.hasSuffix("S") && !known {
                    figure = right.count == 1 ? right[0] : nil
                } else if spellings.count > 1, right.count == 1 {
                    figure = right[0]
                }
                guard let figure = figure else {
                    settled.sections[section]?[label] = ""
                    settled.misread[key] = text
                    continue
                }
                if figure != FigureFormat.compact(text), figure != text {
                    settled.sections[section]?[label] = figure
                    settled.mended[key] = text
                }
                guard let range = figureRange(figure) else { continue }
                if known || last[key] == nil || fits(figure, last[key]) || missed[key] != nil {
                    last[key] = range
                    missed[key] = nil
                } else {
                    missed[key] = range
                }
            }
        }
        return settled
    }
}

/// One figure of a finished battle's series: as read, and as it is, or nil where nothing settles it.
struct SettledFigure: Equatable {
    var was: String
    var now: String?
}

/// A finished battle's readings of one total, in the order they were made, each letter in doubt
/// settled by the readings on both sides: of all the ways to spell the series, the one with the
/// fewest falls, leaps and changed letters. A figure two of the best ways spell differently, or
/// that even the best way leaves falling or leaping, is not settled: nil where it was no figure
/// the game writes, and as it was read where it was one.
func settledSeries(_ read: [String]) -> [SettledFigure] {
    var result = read.map { SettledFigure(was: $0, now: $0) }
    // What is no amount (a text the reader made nothing of) takes no part.
    let places = read.indices.filter { suffixReadAsDigit(read[$0]) || figureRange(read[$0]) != nil }
    let options = places.map { place in totalSpellings(read[place]).compactMap { figure in figureRange(figure).map { (figure: figure, range: $0) } } }
    guard options.contains(where: { $0.count > 1 }) || places.contains(where: { suffixReadAsDigit(read[$0]) }) else { return result }
    // A place no letter can be found for ("238.021") breaks no chain: it is left out of it.
    let chain = options.indices.filter { !options[$0].isEmpty }
    for place in options.indices where options[place].isEmpty { result[places[place]].now = nil }
    func step(_ before: ClosedRange<Double>, _ after: ClosedRange<Double>) -> Int {
        if after.upperBound < before.lowerBound { return 10 }
        return before.upperBound > 1000 && after.lowerBound > before.upperBound * totalGrowthAtMost ? 3 : 0
    }
    func own(_ place: Int, _ option: Int) -> Int {
        let was = read[places[place]], figure = options[place][option].figure
        // An "s" is read as an "S", and in no run up to 2026-12-22 was an "S" read as an "s".
        return suffixReadAsDigit(was) || figure == FigureFormat.compact(was) ? 0 : figure.hasSuffix("s") ? 1 : 4
    }
    // The least cost of the series up to each spelling, and from each to its end.
    var upTo: [[Int]] = [], from: [[Int]] = []
    for (index, place) in chain.enumerated() {
        upTo.append(options[place].indices.map { option in
            own(place, option) + (index == 0 ? 0 : options[chain[index - 1]].indices.map { upTo[index - 1][$0] + step(options[chain[index - 1]][$0].range, options[place][option].range) }.min()!)
        })
    }
    for (index, place) in chain.enumerated().reversed() {
        from.insert(options[place].indices.map { option in
            own(place, option) + (index == chain.count - 1 ? 0 : options[chain[index + 1]].indices.map { from[0][$0] + step(options[place][option].range, options[chain[index + 1]][$0].range) }.min()!)
        }, at: 0)
    }
    var chosen: [Int?] = []
    for (index, place) in chain.enumerated() {
        let costs = options[place].indices.map { upTo[index][$0] + from[index][$0] - own(place, $0) }
        let least = costs.min()!, best = costs.indices.filter { costs[$0] == least }
        chosen.append(best.count == 1 ? best[0] : nil)
    }
    for (index, place) in chain.enumerated() {
        let was = read[places[place]]
        guard options[place].count > 1 || suffixReadAsDigit(was) else { continue }
        var now: String? = nil
        if let option = chosen[index] {
            // Settled by something: a reading beside it that it neither falls from nor leaps to.
            let here = options[place][option].range
            let before = index > 0 ? chosen[index - 1].map { options[chain[index - 1]][$0].range } : nil
            let after = index + 1 < chain.count ? chosen[index + 1].map { options[chain[index + 1]][$0].range } : nil
            let steps = [before.map { step($0, here) }, after.map { step(here, $0) }].compactMap { $0 }
            if steps.contains(0), !steps.contains(10) { now = options[place][option].figure }
        }
        result[places[place]].now = now == FigureFormat.compact(was) ? was : now ?? (suffixReadAsDigit(was) ? nil : was)
    }
    return result
}
