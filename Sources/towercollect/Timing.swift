// How long the parts of a capture take: counted as the run goes, said when it ends.

import Foundation

/// The time each named piece of work has taken: how often, in all, and at the most.
///
/// Counted on every run, at the cost of a lock a sample, and written at the end to
/// `timings.json` in the run's folder, so that any run can be set beside another to see what a
/// change did. Nothing here goes into the readings. The closing summary prints the totals when
/// TOWER_TIMING is set, and TOWER_TIMING=2 says each piece on stderr as it ends, for finding where
/// one slow look or visit went.
final class Timings: @unchecked Sendable {
    struct Tally: Sendable, Equatable {
        var count = 0
        var seconds = 0.0
        var longest = 0.0
    }

    private let lock = NSLock()
    private var tallies: [String: Tally] = [:]
    /// Always on. (It was only on under TOWER_TIMING, and so no run had its timings kept.)
    let on = true
    /// Whether the closing summary prints the totals.
    let shown = environment["TOWER_TIMING"] != nil
    let each = environment["TOWER_TIMING"] == "2"

    func add(_ label: String, _ seconds: Double) {
        lock.lock()
        var tally = tallies[label] ?? Tally()
        tally.count += 1
        tally.seconds += seconds
        tally.longest = max(tally.longest, seconds)
        tallies[label] = tally
        lock.unlock()
        if each { FileHandle.standardError.write(String(format: "timing: %@ %.1f ms\n", label, seconds * 1000).data(using: .utf8)!) }
    }

    /// Forgets every tally: for a test.
    func reset() {
        lock.lock()
        tallies = [:]
        lock.unlock()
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
        return ["Timings: count, seconds in all, milliseconds each, the longest. (In timings.json too.)"] + all.map { label, tally in
            label.padding(toLength: wide, withPad: " ", startingAt: 0)
                + String(format: "  %6d  %8.2fs  %8.1f ms  %8.1f ms", tally.count, tally.seconds, 1000 * tally.seconds / Double(max(1, tally.count)), 1000 * tally.longest)
        }
    }

    /// The tallies as timings.json has them: each label with its count, its seconds in all, its
    /// mean and its longest in milliseconds, the longest in all first.
    var object: [String: Any] {
        let rows: [[String: Any]] = all.map { label, tally in
            ["label": label, "count": tally.count, "seconds": (tally.seconds * 1000).rounded() / 1000,
             "meanMs": (10_000 * tally.seconds / Double(max(1, tally.count))).rounded() / 10,
             "longestMs": (10_000 * tally.longest).rounded() / 10]
        }
        return ["schema": 1, "timings": rows]
    }

    /// Writes the tallies to `path`. False when they could not be written.
    @discardableResult
    func write(to path: String) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil
    }
}

let timings = Timings()

/// Where a run's timings are written when it ends.
var timingsPath: String { "\(outDir)/timings.json" }

/// Does `work`, and counts how long it took under `label`.
@inline(__always) func timed<T>(_ label: @autoclosure () -> String, _ work: () throws -> T) rethrows -> T {
    let began = DispatchTime.now().uptimeNanoseconds
    defer { timings.add(label(), Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9) }
    return try work()
}

/// The time from where it is made to the end of the scope, counted under `label`:
/// `let clock = TimedScope("closeModal"); defer { clock.end() }`. For a function whose body
/// returns from several places, where wrapping it in `timed` would mean moving it.
struct TimedScope {
    let label: String
    private let began = DispatchTime.now().uptimeNanoseconds
    init(_ label: String) { self.label = label }
    func end() { timings.add(label, Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9) }
}

/// A clock for the parts of one piece of work that are not blocks of their own: `lap` counts
/// the time since the last one under `label`.
struct Laps {
    private var at = DispatchTime.now().uptimeNanoseconds

    mutating func lap(_ label: @autoclosure () -> String) {
        let now = DispatchTime.now().uptimeNanoseconds
        timings.add(label(), Double(now - at) / 1e9)
        at = now
    }
}
