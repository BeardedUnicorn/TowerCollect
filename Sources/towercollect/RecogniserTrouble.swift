// What is kept of a request to the recogniser that went wrong, to find out why.
//
// Of the eight outages from 2026-12-14 to 2026-12-16 one fits a battery nearly flat, one scripts that read
// many pictures beside the run, and the rest could not be told: the Mac's load was not kept, and the
// system's own lines on the Neural Engine are gone within about a day. So each time, the run keeps
// what was asked, how long it took, and how the Mac stood (`recogniserTrouble` in events.jsonl), and
// the system's log of those minutes beside it (`recogniser-<time>.txt`).

import CoreGraphics
import Foundation
import Synchronization

/// How the Mac stood.
struct MacState: Sendable, Equatable {
    var charge: Int? = nil
    var onBattery = false
    /// Processes running or waiting to, over the last minute.
    var load = 0.0
    /// The system's own word for its heat: nominal, fair, serious, critical.
    var heat = "nominal"
    var lowPowerMode = false

    static var now: MacState {
        var loads = [0.0, 0.0, 0.0]
        getloadavg(&loads, 3)
        let process = ProcessInfo.processInfo, power = PowerState.now
        let heat: String
        switch process.thermalState {
        case .nominal: heat = "nominal"
        case .fair: heat = "fair"
        case .serious: heat = "serious"
        case .critical: heat = "critical"
        @unknown default: heat = "unknown"
        }
        return MacState(charge: power.charge, onBattery: power.onBattery, load: (loads[0] * 10).rounded() / 10, heat: heat, lowPowerMode: process.isLowPowerModeEnabled)
    }
}

struct RecogniserTrouble: Sendable, Equatable {
    /// `hung`: others gave up waiting on it. `failed`: it came back with an error. `slow`: it
    /// answered, after `slowAfter` seconds or more.
    enum What: String, Sendable { case hung, failed, slow }
    /// Of 139,239 whole pictures read on 2026-12-15 and -16 the longest took 1.1 s; runs that came near
    /// a flat battery had requests of 2 to 5 s.
    static let slowAfter = 3.0

    var what: What
    var at: Date
    /// How long the request had taken.
    var seconds: Double
    var width: Int
    var height: Int
    /// Whether a part of the picture was asked for, and not the whole.
    var part: Bool
    var asker: String
    var error: String? = nil
    var mac: MacState

    var fields: [String: Any] {
        var said: [String: Any] = ["what": what.rawValue, "seconds": (seconds * 10).rounded() / 10, "picture": "\(width)x\(height)", "part": part, "asker": asker,
                                   "onBattery": mac.onBattery, "load": mac.load, "heat": mac.heat, "lowPowerMode": mac.lowPowerMode]
        if let charge = mac.charge { said["charge"] = charge }
        if let error = error { said["error"] = error }
        return said
    }
}

/// Which of the run's troubles has the system's log kept with it: the first, and one ten minutes on.
struct SystemLogPace: Sendable {
    static let every = 600.0
    private var last: Date? = nil
    init() {}
    mutating func take(_ at: Date) -> Bool {
        if let last = last, at.timeIntervalSince(last) < SystemLogPace.every { return false }
        last = at
        return true
    }
}

/// The shell's work that keeps the system's log around `at` in `path`: the busiest processes at once,
/// and the log once the outage is over, so that reading it does not add to the load it is to explain.
/// It is a process of its own at background priority: the run may end meanwhile, and often does.
func systemLogScript(around at: Date, path: String) -> String {
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let from = clock.string(from: at.addingTimeInterval(-60)), to = clock.string(from: at.addingTimeInterval(60))
    let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    let which = #"process BEGINSWITH "towercollect" OR process == "aned" OR process == "ANECompilerService" OR sender CONTAINS "ANE" OR subsystem == "com.apple.powerd""#
    return "ps -Ao pcpu=,comm= -r | head -15 > \(quoted); sleep 120; "
        + "/usr/bin/log show --style compact --start '\(from)' --end '\(to)' --predicate '\(which)' >> \(quoted) 2>/dev/null"
}

private func keepSystemLog(around at: Date, in folder: String) {
    let shell = Process()
    shell.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy")
    shell.arguments = ["-b", "/bin/sh", "-c", systemLogScript(around: at, path: "\(folder)/recogniser-\(captureStampName(at)).txt")]
    (shell.standardInput, shell.standardOutput, shell.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
    // (What cannot be kept is not worth a word in the middle of an outage.)
    try? shell.run()
}

private let systemLogPace = Mutex(SystemLogPace())

/// On the capture thread, every look and as the run ends: writes down what went wrong with the
/// recogniser since the last time.
func recordRecogniserTroubles() {
    for trouble in recogniser.takeTroubles() {
        recordEvent("recogniserTrouble", trouble.fields, at: captureStampName(trouble.at))
        if !outDir.isEmpty, systemLogPace.withLock({ $0.take(trouble.at) }) { keepSystemLog(around: trouble.at, in: outDir) }
    }
}
