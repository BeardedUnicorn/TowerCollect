// The Mac's battery, where it decides something.
//
// Nine of the 26 starts after a recognition outage from 2026-12-09 to 2026-12-16 came with the Mac on
// battery at about 11% or less, and no run was found that got so low without one. The last was in a
// tournament's Intro Sprint, at 4% (2026-12-16 15:08). Why is not known: nothing in the system's log
// says the Neural Engine was held back. So the charge is watched while a battle is played, said
// before it is that low, and a tournament is not entered on what is left of a battery.

import Foundation
import IOKit.ps

struct PowerState: Sendable, Equatable {
    /// The battery's charge in hundredths, nil where there is none to ask.
    var charge: Int?
    var onBattery: Bool

    /// How it stands now, as the system gives it.
    static var now: PowerState {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return PowerState(charge: nil, onBattery: false) }
        let onBattery = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == "Battery Power"
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let said = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  said["Type"] as? String == "InternalBattery",
                  let held = said["Current Capacity"] as? Int, let most = said["Max Capacity"] as? Int, most > 0 else { continue }
            return PowerState(charge: Int((100 * Double(held) / Double(most)).rounded()), onBattery: onBattery)
        }
        return PowerState(charge: nil, onBattery: onBattery)
    }

    /// The least charge a tournament is entered with on battery. From 25% a battery that loses half
    /// to seven tenths a minute (2026-12-10 to 16) is at 11% in 20 to 28 minutes.
    static let tournamentLeast = 25

    /// Why a tournament is not entered as the power stands, or nil when it may be. A charge that
    /// cannot be read holds nothing back.
    var tournamentRefusal: String? {
        guard onBattery, let charge = charge, charge < PowerState.tournamentLeast else { return nil }
        return "The Mac is on battery at \(charge)%, and text recognition has stopped on a battery that runs out: a tournament is entered from \(PowerState.tournamentLeast)%, or plugged in"
    }
}

/// The power as the driver decides by it: the Mac's, or what a test's game is played on.
var drivingPower: PowerState { scriptedGame?.power ?? powerInATest ?? PowerState.now }

/// The power a test that plays no game decides by, in place of the Mac's it runs on. (Three tests of a tournament's
/// start asked the Mac's own battery, and failed on the evening of 2026-12-27 for a Mac at 12%.)
nonisolated(unsafe) var powerInATest: PowerState? = nil

/// Says when the battery gets low: once at each level, and again only after the Mac was plugged in.
struct BatteryWatch: Sendable {
    static let levels = [25, 15]
    /// How often the system is asked, in seconds.
    static let every = 30.0
    private var said: Int? = nil
    private var askedAt: Date? = nil

    init() {}

    /// Whether it is time to ask again.
    mutating func due(now: Date = Date()) -> Bool {
        if let last = askedAt, now.timeIntervalSince(last) < BatteryWatch.every { return false }
        askedAt = now
        return true
    }

    /// The level reached that was not said yet, the lowest where two were passed between looks.
    mutating func reached(_ power: PowerState) -> Int? {
        guard power.onBattery else { said = nil; return nil }
        guard let charge = power.charge, let level = BatteryWatch.levels.last(where: { charge <= $0 }), level < (said ?? .max) else { return nil }
        said = level
        return level
    }
}

/// On the capture thread, every look: the battery said when it is low, in the log, in events.jsonl
/// and to the phone.
func watchBattery(_ watch: inout BatteryWatch) {
    guard watch.due() else { return }
    let power = PowerState.now
    guard let level = watch.reached(power), let charge = power.charge else { return }
    print(timePrefix(stamp()) + warning("The Mac is on battery at \(charge)%. Text recognition has stopped at about 11% and less: plug it in."))
    recordEvent("batteryLow", ["charge": charge, "level": level])
}
