// The health trace (--health-trace K,M): when its windows begin and end, and what it writes.

import Foundation
import Testing
@testable import towercollect

@Suite struct HealthTraceOptionTests {
    private func refused(_ arguments: String...) -> String? {
        do { _ = try parseOptions(arguments); return nil } catch { return (error as? OptionError)?.message }
    }

    /// At home on the battle screen the bar is read on every frame: the windows of the trace are
    /// no more, and --no-health-trace writes the bar once a wave.
    @Test func theTraceIsAlwaysOnAtHome() throws {
        #expect(try parseOptions(["--stats"]).healthTrace == nil)
        #expect(refused("--stats", "--health-trace", "3,50")?.hasPrefix("--health-trace is no more") == true)
        #expect(try parseOptions(["--no-health-trace"]).noHealthTrace)
        #expect(try !parseOptions([]).noHealthTrace)
    }

    @Test func theOtherNewOptionsAreTaken() throws {
        #expect(refused("--stats", "--survival-every", "4")?.hasPrefix("--survival-every is no more") == true)
        #expect(try parseOptions(["--stats", "--no-tower-stats-pass"]).noTowerStatsPass)
        #expect(try parseOptions(["--info-survey"]).infoSurvey)
        #expect(try parseOptions(["--coin-bonuses-read", "a.png"]).coinBonusesRead == "a.png")
    }
}

@Suite struct HealthTraceWindowTests {
    @Test func aWindowBeginsAtAWavesStartEveryMWaves() {
        // The battle's first, once the set-up's first waves are behind.
        #expect(HealthTraceWatch.begins(wave: 4, lastStart: nil, every: 50, tripAge: 0.4, tripsBegun: 3))
        #expect(!HealthTraceWatch.begins(wave: 4, lastStart: nil, every: 50, tripAge: 0.4, tripsBegun: 2))
        // Only as a wave begins.
        #expect(!HealthTraceWatch.begins(wave: 4, lastStart: nil, every: 50, tripAge: 2, tripsBegun: 3))
        #expect(!HealthTraceWatch.begins(wave: 53, lastStart: 4, every: 50, tripAge: 0.2, tripsBegun: 60))
        #expect(HealthTraceWatch.begins(wave: 54, lastStart: 4, every: 50, tripAge: 0.2, tripsBegun: 60))
        // A wave below the last start is a new battle's.
        #expect(HealthTraceWatch.begins(wave: 5, lastStart: 300, every: 50, tripAge: 0.2, tripsBegun: 400))
        #expect(!HealthTraceWatch.begins(wave: nil, lastStart: nil, every: 50, tripAge: 0.2, tripsBegun: 9))
    }

    @Test func aWindowEndsByThePerkBarOrElseByTheClock() {
        #expect(!HealthTraceWatch.ends(startWave: 100, barWave: 102, waves: 3, elapsed: 60, speed: 5))
        #expect(HealthTraceWatch.ends(startWave: 100, barWave: 103, waves: 3, elapsed: 1, speed: 5))
        // No bar to go by (a tournament): three waves at x5 by the clock.
        let wave = StallWatch.waveSeconds / 5
        #expect(!HealthTraceWatch.ends(startWave: 100, barWave: nil, waves: 3, elapsed: 3 * wave - 0.1, speed: 5))
        #expect(HealthTraceWatch.ends(startWave: 100, barWave: nil, waves: 3, elapsed: 3 * wave, speed: 5))
    }

    @Test func eachChangeIsALineWithItsWave() {
        let line = healthTraceLine(HealthRead(current: "126.08B", max: "11.54B", reader: "glyph", corroborated: true), at: "2026-12-05T13-43-07-966", wave: 647)
        #expect(line == "2026-12-05T13-43-07-966,647,126.08B,11.54B,126080000000,11540000000,glyph")
        #expect(healthTraceCsvHeader == "capturedAt,wave,current,max,currentValue,maxValue,reader")
    }
}
