// The pieces the faster captures stand on: the recogniser asked by turns, the driver first;
// telling whether a part of the screen has changed or come to rest.

import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import towercollect

@Suite struct RecognitionGateTests {
    @Test func theDriverGoesBeforeALaneThatWasWaitingFirst() {
        let gate = RecognitionGate()
        let holding = DispatchSemaphore(value: 0), letGo = DispatchSemaphore(value: 0)
        let order = Gathered<String>(2)
        let done = DispatchGroup()
        let next = Atomic(0)
        // One request under way, holding the recogniser.
        done.enter()
        Thread.detachNewThread {
            _ = gate.run(.lane) {
                holding.signal()
                letGo.wait()
            }
            done.leave()
        }
        holding.wait()
        // A lane's request, then the driver's, both waiting.
        for (priority, name) in [(RecognitionPriority.lane, "lane"), (.driver, "driver")] {
            done.enter()
            Thread.detachNewThread {
                _ = gate.run(priority) { order.set(next.add(1, ordering: .relaxed).oldValue, name) }
                done.leave()
            }
            while gate.waitingNow[priority.rawValue] == 0 { Thread.sleep(forTimeInterval: 0.001) }
        }
        letGo.signal()
        done.wait()
        #expect(order.values.compactMap { $0 } == ["driver", "lane"])
    }

    /// A request that never comes back (one did, inside the system's recogniser, on 2026-12-05)
    /// does not hold every other one for good: past the limit they are sent back as failed, and
    /// the gate is free again once it comes back at last.
    @Test func aRequestThatHangsSendsTheOthersBackFailed() {
        let gate = RecognitionGate(stuckAfter: 0.2)
        let holding = DispatchSemaphore(value: 0), letGo = DispatchSemaphore(value: 0), released = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            _ = gate.run(.lane) {
                holding.signal()
                letGo.wait()
            }
            released.signal()
        }
        holding.wait()
        let began = Date()
        let answer: Int? = gate.run(.driver) { 1 }
        #expect(answer == nil)
        #expect(gate.stuck)
        #expect(Date().timeIntervalSince(began) < 2)
        letGo.signal()
        released.wait()
        #expect(!gate.stuck)
        #expect(gate.run(.driver) { 2 } == 2)
        // Under ./capture a hung request restarts the run at once, not after a minute.
        #expect(RecogniserOutage.restartDue(failingSince: Date(), now: Date(), underScript: true, stuck: true))
        #expect(!RecogniserOutage.restartDue(failingSince: Date(), now: Date(), underScript: true))
    }

    /// A request that hangs with nothing waiting behind it (the player's pause, a stop with the
    /// driver reading nothing) is stuck all the same: a stop asked whether it was, heard no, and
    /// waited on the hung lane for good.
    @Test func aRequestThatHangsIsStuckWithNoneWaiting() {
        let gate = RecognitionGate(stuckAfter: 0.2)
        let holding = DispatchSemaphore(value: 0), letGo = DispatchSemaphore(value: 0), released = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            _ = gate.run(.lane) {
                holding.signal()
                letGo.wait()
            }
            released.signal()
        }
        holding.wait()
        #expect(!gate.stuck)
        Thread.sleep(forTimeInterval: 0.3)
        #expect(gate.stuck)
        letGo.signal()
        released.wait()
        #expect(!gate.stuck)
    }

    /// A lane whose job will not finish is waited for only until the caller gives up on it; one
    /// whose jobs finish is waited for to the end.
    @Test func aLaneIsWaitedForUntilItsJobIsGivenUpOn() {
        let lane = Lane("test lane")
        let letGo = DispatchSemaphore(value: 0), ran = Atomic(0)
        lane.async { letGo.wait() }
        lane.async { ran.add(1, ordering: .relaxed) }
        let began = Date()
        #expect(!lane.drain(unless: { Date().timeIntervalSince(began) > 0.5 }))
        #expect(Date().timeIntervalSince(began) < 3)
        #expect(ran.load(ordering: .relaxed) == 0)
        letGo.signal()
        #expect(lane.drain(unless: { false }))
        #expect(ran.load(ordering: .relaxed) == 1)
    }

    @Test func aThreadIsALaneUntilItIsMarked() {
        let done = DispatchSemaphore(value: 0)
        let seen = Gathered<RecognitionPriority>(2)
        Thread.detachNewThread {
            seen.set(0, RecognitionPriority.current)
            RecognitionPriority.mark(.hud)
            seen.set(1, RecognitionPriority.current)
            done.signal()
        }
        done.wait()
        #expect(seen.values == [.lane, .hud])
    }
}

@Suite struct RegionTests {
    /// A grey picture, with a white square at `square` (in pixels from the top left) when given.
    func picture(width: Int = 200, height: Int = 100, square: CGRect? = nil) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(gray: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let square = square {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: square.minX, y: CGFloat(height) - square.maxY, width: square.width, height: square.height))
        }
        return context.makeImage()!
    }

    @Test func aSignatureTellsAChangedPartFromAnUnchangedOne() throws {
        let region = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        let plain = try #require(regionSignature(picture(), region: region))
        let same = try #require(regionSignature(picture(), region: region))
        // A square in the part measured, and one outside it.
        let inside = try #require(regionSignature(picture(square: CGRect(x: 20, y: 20, width: 40, height: 40)), region: region))
        let outside = try #require(regionSignature(picture(square: CGRect(x: 140, y: 20, width: 40, height: 40)), region: region))
        #expect(plain.distance(to: same) == 0)
        #expect((plain.distance(to: inside) ?? 0) > 10)
        #expect(plain.distance(to: outside) == 0)
    }

    @Test func aPartIsStillWhenItHoldsForTheFramesAskedFor() throws {
        let region = CGRect(x: 0, y: 0, width: 1, height: 1)
        let moving = (0..<4).map { regionSignature(picture(square: CGRect(x: 10 + 30 * $0, y: 30, width: 30, height: 30)), region: region)! }
        let resting = regionSignature(picture(square: CGRect(x: 120, y: 30, width: 30, height: 30)), region: region)!
        var watch = StillWatch(frames: 2)
        #expect(moving.map { watch.saw($0) } == [false, false, false, false])
        // The same picture three times: still after two frames running.
        #expect([resting, resting, resting].map { watch.saw($0) } == [false, true, true])
    }
}
