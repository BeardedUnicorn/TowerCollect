// How long the parts of a capture take: kept on every run, written to timings.json, and the part
// of a sweep or a visit the game stood still for.

import Foundation
import Testing
@testable import towercollect

@Suite struct TimingTests {
    @Test func tallyCountsTotalsAndTheLongest() {
        let tally = Timings()
        tally.add("look", 0.2)
        tally.add("look", 0.1)
        tally.add("tap", 0.05)
        let all = tally.all
        #expect(all.map { $0.label } == ["look", "tap"])
        #expect(all[0].tally.count == 2)
        #expect(abs(all[0].tally.seconds - 0.3) < 1e-9)
        #expect(all[0].tally.longest == 0.2)
    }

    @Test func theTimingsAreWrittenAsJSON() throws {
        let tally = Timings()
        tally.add("sweep: pause", 1.25)
        tally.add("sweep: pause", 0.75)
        let path = NSTemporaryDirectory() + "towercollect-timings-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(tally.write(to: path))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? [String: Any]
        let rows = object?["timings"] as? [[String: Any]]
        #expect(object?["schema"] as? Int == 1)
        #expect(rows?.first?["label"] as? String == "sweep: pause")
        #expect(rows?.first?["count"] as? Int == 2)
        #expect(rows?.first?["seconds"] as? Double == 2)
        #expect(rows?.first?["meanMs"] as? Double == 1000)
        #expect(rows?.first?["longestMs"] as? Double == 1250)
    }

    @Test func aScopeIsCountedWhenItEnds() {
        let label = "a scope \(UUID().uuidString)"
        do {
            let clock = TimedScope(label)
            defer { clock.end() }
        }
        #expect(timings.all.first { $0.label == label }?.tally.count == 1)
    }
}

@MainActor @Suite struct PausedSecondsTests {
    @Test func thePausedShareGoesByTheSpanTheGameStoodStill() {
        let model = CaptureModel()
        // A sweep of 19 s that held the game for 6, and a visit of 25 s that held it for 9.
        model.take(EventFacts(kind: "statsSweep", fields: ["seconds": 19.0, "pausedSeconds": 6.0, "paused": true]))
        model.take(EventFacts(kind: "upgradeVisit", fields: ["seconds": 25.0, "pausedSeconds": 9.0, "paused": true, "levels": 3, "cost": 10.0]))
        #expect(model.pauses.sweepSeconds == 6)
        #expect(model.pauses.visitSeconds == 9)
        // A run recorded before `pausedSeconds` gives the whole of each.
        model.take(EventFacts(kind: "statsSweep", fields: ["seconds": 20.0, "paused": true]))
        #expect(model.pauses.sweepSeconds == 26)
    }
}
