// What is looked at once before a run begins to drive the game: whether there is room to write
// it, whether text is read at all, and whether the game is as the tool last saw it.
//
// A run that begins with one of these wrong went on all the same, and was found out hours
// later: a disk that filled ("readings are lost"), a recogniser that was out from the first look,
// a window of another size (the drawings the readers go by are of one size, and every figure
// then goes the slow way round), a game that had been updated since the tool last saw it. The
// first two stop the run before it taps anything, and say why. The other two are said, in the
// log and to whoever watches the run, and the run goes on: a new build of the game may have
// changed nothing the tool reads, and only the first battle shows.

import CoreGraphics
import Foundation

/// The window the readers' drawings were made at, in the points macOS gives a window's size in
/// (1284 × 1902 pixels on the screen they were made on).
let windowExpected = (width: 642, height: 951)

/// The least room, in gigabytes, a run is begun with on the disk it writes to: a long one writes
/// a gigabyte and more, and one that fills the disk loses what it reads.
let startFreeGigabytes = 5.0

struct StartCheck: Equatable {
    /// Why the run is not begun: nothing is tapped.
    var refusals: [String] = []
    /// What is not as the tool knows it: said, and the run goes on.
    var warnings: [String] = []
}

/// The checks, on what was found: the room free on the run's disk (nil where it could not be
/// asked), why the recogniser failed on a first request (nil where it answered, or there was no
/// window yet to ask it of), the game's window, and the game's build beside the last run's.
func startCheck(freeGB: Double?, recognition: String?, window: (width: Int, height: Int)?, gameVersion: Int?, lastGameVersion: Int?) -> StartCheck {
    var check = StartCheck()
    if let free = freeGB, free < startFreeGigabytes {
        check.refusals.append(String(format: "only %.1f GB are free on the disk the run writes to, and %.0f are wanted before a run is begun: ./capture --prune out makes room", free, startFreeGigabytes))
    }
    if let why = recognition {
        check.refusals.append("text recognition does not answer (\(why)): nothing would be read")
    }
    if let window = window, abs(window.width - windowExpected.width) > 2 || abs(window.height - windowExpected.height) > 2 {
        check.warnings.append("the game's window is \(window.width) × \(window.height), and the readers' drawings were made at \(windowExpected.width) × \(windowExpected.height): figures are read the slow way, and less surely")
    }
    if let now = gameVersion, let last = lastGameVersion, now != last {
        check.warnings.append("the game is on build \(now), and the last run recorded was on build \(last): the tool has not seen this build. The first battle shows whether it reads it")
    }
    return check
}

/// The game's build as the newest run before `folder` recorded it (run.json's `gameVersion`):
/// the last forty folders beside it are looked through.
func lastGameVersion(before folder: String) -> Int? {
    let path = (folder as NSString).standardizingPath, name = (path as NSString).lastPathComponent, root = (path as NSString).deletingLastPathComponent
    let earlier = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { $0 < name && !$0.hasPrefix(".") }.sorted().suffix(40).reversed()
    for each in earlier {
        guard let run = FileManager.default.contents(atPath: "\(root)/\(each)/run.json").flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let version = run["gameVersion"] as? Int else { continue }
        return version
    }
    return nil
}

/// The checks made on this Mac as it stands, before the set-up: said in the log, recorded as a
/// `startCheck` event, and the run ended where one refuses. Started by `./capture`, a recogniser
/// that does not answer ends the run for the script to start it again when it has waited
/// (`RecogniserOutage`); by hand it ends with what is wrong.
///
/// What it found is recorded as the run begins (`recordStartCheck`), or at once where it refuses: a start
/// that never finds a battle leaves no folder behind for having looked.
///
/// `again`: looked at once more as the run begins, where there was no window the first time (the game is
/// opened as the capture is started, and waited for).
func checkBeforeDriving(again: Bool = false) {
    let window = findWindow(owner: options.app)
    // One request, of the window as it is, or with none yet of a blank picture: an answer of no words is
    // an answer.
    var recognition: String? = nil
    if let image = window.flatMap({ picture(of: $0) }) ?? blankPicture() {
        _ = recognise(image)
        recognition = recogniser.failure
    }
    let export = findGameExport().flatMap(readGameExport)
    let free = freeGigabytes(outDir)
    let last = lastGameVersion(before: outDir)
    let check = startCheck(freeGB: free, recognition: recognition, window: window.map { (Int($0.bounds.width.rounded()), Int($0.bounds.height.rounded())) },
                           gameVersion: export?.gameVersion, lastGameVersion: last)
    var fields: [String: Any] = ["warnings": check.warnings, "refusals": check.refusals]
    if let free = free { fields["freeGB"] = (free * 10).rounded() / 10 }
    if let window = window { fields["window"] = "\(Int(window.bounds.width.rounded()))x\(Int(window.bounds.height.rounded()))" }
    if let version = export?.gameVersion { fields["gameVersion"] = version }
    if let last = last { fields["lastGameVersion"] = last }
    let power = PowerState.now
    fields["onBattery"] = power.onBattery
    if let charge = power.charge { fields["charge"] = charge }
    startCheckFound = fields
    for warning in check.warnings where startCheckSaid.insert(warning).inserted { print(timePrefix(stamp()) + towercollect.warning("before the run: \(warning).")) }
    guard let refusal = check.refusals.first else { return }
    recordStartCheck()
    if recognition != nil, check.refusals.count == 1, RecogniserOutage.underScript {
        print(timePrefix(stamp()) + paint("✗ before the run: \(refusal). Ending for ./capture to start the tool again when it has waited.", .bold, .red))
        recordEvent("recogniserRestart", ["failure": recognition ?? "no answer"])
        stopNow(code: RecogniserOutage.exitCode)
    }
    fail("before the run: \(check.refusals.joined(separator: "; ")). \(again ? "The game is left as it is." : "Nothing was tapped.")")
}

/// What the check before the run found, until it is recorded, and the warnings it has said.
nonisolated(unsafe) private var startCheckFound: [String: Any]? = nil
nonisolated(unsafe) private var startCheckSaid: Set<String> = []

private func blankPicture() -> CGImage? {
    CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
}

/// The check's `startCheck` event, once: as the run begins, with the window looked at that there was not yet.
func recordStartCheck() {
    if let found = startCheckFound, found["window"] == nil, found["refusals"] as? [String] == [] { checkBeforeDriving(again: true) }
    guard let found = startCheckFound else { return }
    startCheckFound = nil
    recordEvent("startCheck", found)
}
