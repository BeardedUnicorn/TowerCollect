import Testing
@testable import towercollect

/// The speed governor: the game slowed a step when each wave's cycle no longer fits, never paused.
@Suite struct SpeedGovernorTests {
    private func waves(_ overran: [Bool], extra: Set<Int> = []) -> [WaveWork] {
        overran.enumerated().map { WaveWork(overran: $0.element, extra: extra.contains($0.offset)) }
    }

    @Test func twoOfTheLastThreeOverrunSlowItAStep() {
        #expect(SpeedGovernor.decide(recent: waves([false, true, true]), current: 5, step: 1, sinceChange: 3) == 4)
        #expect(SpeedGovernor.decide(recent: waves([true, false, true]), current: 5, step: 1, sinceChange: 9) == 4)
        // One in three is not enough, nor two waves long ago.
        #expect(SpeedGovernor.decide(recent: waves([false, false, true]), current: 5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, false, false, false]), current: 5, step: 1, sinceChange: 9) == nil)
    }

    @Test func wavesWithOtherWorkSayNothing() {
        // A visit or a perk read made the wave run over, not the cycle.
        #expect(SpeedGovernor.decide(recent: waves([true, true, false], extra: [0, 1]), current: 5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true], extra: [1]), current: 5, step: 1, sinceChange: 9) == 4)
    }

    @Test func itWaitsBetweenStepsAndStopsAtTheFloor() {
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 5, step: 1, sinceChange: 2) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 1.5, step: 1, sinceChange: 9) == nil)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 2, step: 1, sinceChange: 9) == 1)
        #expect(SpeedGovernor.decide(recent: waves([true, true, true]), current: 5, step: 0, sinceChange: 9) == nil)
    }
}
