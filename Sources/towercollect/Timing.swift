// How long the parts of a capture take: counted as the run goes, said when it ends.

import Foundation

/// The time each named piece of work has taken: how often, in all, and at the most.
///
/// Nothing here is written into the readings. The closing summary says the totals when
/// TOWER_TIMING is set, and TOWER_TIMING=2 says each piece on stderr as it ends, for finding
/// where one slow look or visit went.
final class Timings: @unchecked Sendable {
    struct Tally: Sendable {
        var count = 0
        var seconds = 0.0
        var longest = 0.0
    }

    private let lock = NSLock()
    private var tallies: [String: Tally] = [:]
    let on = environment["TOWER_TIMING"] != nil
    let each = environment["TOWER_TIMING"] == "2"

    func add(_ label: String, _ seconds: Double) {
        guard on else { return }
        lock.lock()
        var tally = tallies[label] ?? Tally()
        tally.count += 1
        tally.seconds += seconds
        tally.longest = max(tally.longest, seconds)
        tallies[label] = tally
        lock.unlock()
        if each { FileHandle.standardError.write(String(format: "timing: %@ %.1f ms\n", label, seconds * 1000).data(using: .utf8)!) }
    }

    /// The tallies, the longest in all first.
    var all: [(label: String, tally: Tally)] {
        lock.lock()
        defer { lock.unlock() }
        return tallies.map { ($0.key, $0.value) }.sorted { $0.tally.seconds > $1.tally.seconds }
    }

    /// One line for each piece of work: "label  count  total  average  longest".
    var lines: [String] {
        let all = self.all
        guard !all.isEmpty else { return [] }
        let wide = all.map { $0.label.count }.max() ?? 0
        return ["Timings (TOWER_TIMING): count, seconds in all, milliseconds each, the longest."] + all.map { label, tally in
            label.padding(toLength: wide, withPad: " ", startingAt: 0)
                + String(format: "  %6d  %8.2fs  %8.1f ms  %8.1f ms", tally.count, tally.seconds, 1000 * tally.seconds / Double(max(1, tally.count)), 1000 * tally.longest)
        }
    }
}

let timings = Timings()

/// Does `work`, and counts how long it took under `label`.
@inline(__always) func timed<T>(_ label: @autoclosure () -> String, _ work: () throws -> T) rethrows -> T {
    guard timings.on else { return try work() }
    let began = DispatchTime.now().uptimeNanoseconds
    defer { timings.add(label(), Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9) }
    return try work()
}

/// A clock for the parts of one piece of work that are not blocks of their own: `lap` counts
/// the time since the last one under `label`.
struct Laps {
    private var at = DispatchTime.now().uptimeNanoseconds

    mutating func lap(_ label: @autoclosure () -> String) {
        guard timings.on else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        timings.add(label(), Double(now - at) / 1e9)
        at = now
    }
}
