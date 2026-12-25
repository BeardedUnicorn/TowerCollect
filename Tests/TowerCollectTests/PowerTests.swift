// The battery watched while a battle is played, and what is kept of a recogniser gone wrong.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

@Suite struct PowerTests {
    private func battery(_ charge: Int?) -> PowerState { PowerState(charge: charge, onBattery: true) }

    @Test func aTournamentIsNotEnteredOnABatteryThatIsRunningOut() {
        // 2026-12-16 15:08: 4%, and the recogniser stopped in the Intro Sprint.
        #expect(battery(4).tournamentRefusal?.hasPrefix("The Mac is on battery at 4%") == true)
        #expect(battery(24).tournamentRefusal != nil)
        #expect(battery(25).tournamentRefusal == nil)
        // Plugged in, or with no charge to read, nothing is held back.
        #expect(PowerState(charge: 4, onBattery: false).tournamentRefusal == nil)
        #expect(battery(nil).tournamentRefusal == nil)
    }

    @Test func aLowBatteryIsSaidOnceAtEachLevelUntilItIsPluggedIn() {
        var watch = BatteryWatch()
        var said: [Int?] = []
        for charge in [60, 26, 25, 24, 16, 15, 14, 4] { said.append(watch.reached(battery(charge))) }
        #expect(said == [nil, nil, 25, nil, nil, 15, nil, nil])
        let pluggedIn = watch.reached(PowerState(charge: 4, onBattery: false))
        #expect(pluggedIn == nil)
        // Taken off the charger at 5%: both levels were passed, and it is said once.
        let (first, again, unread) = (watch.reached(battery(5)), watch.reached(battery(5)), watch.reached(battery(nil)))
        #expect(first == 15 && again == nil && unread == nil)
    }

    @Test func theBatteryIsAskedTwiceAMinute() {
        var watch = BatteryWatch()
        let start = Date()
        let due = [0.0, 29, 30].map { start.addingTimeInterval($0) }
        let (first, early, next) = (watch.due(now: due[0]), watch.due(now: due[1]), watch.due(now: due[2]))
        #expect(first && !early && next)
    }

    @Test func thePhoneIsToldOfALowBatteryAndOfATournamentThatWaits() {
        #expect(remoteEvent("batteryLow", ["charge": 14, "level": 15], title: nil)?.title == "The Mac is on battery at 14%: plug it in, or text recognition may stop")
        #expect(remoteEvent("tournamentHeld", ["charge": 14], title: nil)?.title == "The tournament waits: the Mac is on battery at 14%. Plug it in")
        // And of a preset a battle was asked for with, and started without (2026-12-23).
        #expect(remoteEvent("presetNotSet", ["what": "Workshop", "preset": "Dissonant", "why": "The Workshop stayed on the preset it had"], title: nil)?.title
                == "The Workshop preset Dissonant was not set, and the one in use stays. The Workshop stayed on the preset it had")
        #expect(gameEvent("presetNotSet", ["what": "card", "preset": "Push", "why": ""])?.text == "The card preset Push was not set: the one in use stays")
    }
}

@Suite struct RecogniserTroubleTests {
    private let picture = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!

    @Test func aRequestThatFailsIsKeptWithWhatWasAsked() throws {
        let recogniser = Recogniser({ _, _, _, _ in throw NSError(domain: "TextRecognition.CRImageReaderError", code: 1) }, gate: RecognitionGate())
        _ = recogniser.words(picture, region: CGRect(x: 0, y: 0, width: 1, height: 0.5), level: .accurate)
        let kept = recogniser.takeTroubles()
        let one = try #require(kept.first)
        #expect(kept.count == 1 && one.what == .failed && one.error != nil)
        #expect(one.fields["picture"] as? String == "40x30" && one.fields["part"] as? Bool == true && one.fields["asker"] as? String == "lane")
        // Taken once, they are gone.
        #expect(recogniser.takeTroubles().isEmpty)
    }

    @Test func aRequestThatHangsIsKeptOnceHoweverManyWaitAndAgainWhenItComesBack() {
        let holding = DispatchSemaphore(value: 0), letGo = DispatchSemaphore(value: 0), back = DispatchSemaphore(value: 0)
        let recogniser = Recogniser({ _, _, _, _ in
            holding.signal()
            letGo.wait()
            return []
        }, gate: RecognitionGate(stuckAfter: 0.2), slowAfter: 0.1)
        Thread.detachNewThread { [picture] in
            _ = recogniser.words(picture, region: nil, level: .accurate)
            back.signal()
        }
        holding.wait()
        #expect(recogniser.words(picture, region: nil, level: .accurate) == nil)
        #expect(recogniser.words(picture, region: nil, level: .accurate) == nil)
        letGo.signal()
        back.wait()
        let kept = recogniser.takeTroubles()
        #expect(kept.map(\.what) == [.hung, .slow])
        #expect(kept.allSatisfy { $0.seconds >= 0.2 })
    }

    @Test func aRequestThatAnswersInTimeIsNotKept() {
        let recogniser = Recogniser({ _, _, _, _ in [] }, gate: RecognitionGate())
        #expect(recogniser.words(picture, region: nil, level: .accurate) != nil)
        #expect(recogniser.takeTroubles().isEmpty)
    }

    @Test func theSystemsLogIsKeptForTheFirstTroubleAndNotAgainForTenMinutes() {
        var pace = SystemLogPace()
        let start = Date()
        let (first, early, next) = (pace.take(start), pace.take(start.addingTimeInterval(599)), pace.take(start.addingTimeInterval(600)))
        #expect(first && !early && next)
    }

    @Test func theSystemsLogIsReadOnceTheOutageIsOverAndIntoAFolderWithAnyName() {
        let script = systemLogScript(around: Date(), path: "/tmp/Mike's runs/recogniser-x.txt")
        #expect(script.contains("> '/tmp/Mike'\\''s runs/recogniser-x.txt'; sleep 120; /usr/bin/log show"))
        // The shell takes it for a script.
        let shell = Process()
        (shell.executableURL, shell.arguments) = (URL(fileURLWithPath: "/bin/sh"), ["-n", "-c", script])
        #expect((try? shell.run()) != nil)
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
    }
}
