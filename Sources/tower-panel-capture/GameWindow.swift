// Finding the game's window, screenshotting it, and sending it clicks.

import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

// MARK: - Finding and capturing the window

struct GameWindow {
    let id: CGWindowID
    let bounds: CGRect
    let pid: pid_t
}

func findWindow(owner: String) -> GameWindow? {
    let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: GameWindow? = nil
    for entry in list {
        guard (entry[kCGWindowOwnerName as String] as? String) == owner,
              (entry[kCGWindowLayer as String] as? Int) == 0,
              let number = entry[kCGWindowNumber as String] as? Int,
              let pid = entry[kCGWindowOwnerPID as String] as? Int,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
        if best == nil || bounds.width * bounds.height > best!.bounds.width * best!.bounds.height {
            best = GameWindow(id: CGWindowID(number), bounds: bounds, pid: pid_t(pid))
        }
    }
    return best
}

func capture(_ window: GameWindow, to path: String) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    // -x no sound, -o no window shadow, -l capture this window id.
    process.arguments = ["-x", "-o", "-l\(window.id)", path]
    do { try process.run() } catch { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
}

/// How a click reaches the game.
///
/// - background: the events are handed to the game's own process. The cursor does not move, the
///   front app does not change, and the game window can sit behind other windows.
/// - screen: a real click at a point on the screen. The cursor goes there and the game window has
///   to be in front and uncovered.
enum ClickMode: String {
    case background, screen
}
var clickMode = ClickMode.screen
/// The game window the last look was at: where a background click is meant for.
var clickWindow: GameWindow? = nil

/// Sets where in its window an event happened. An event handed straight to a process skips the
/// step where the system works that out, and the game goes by it. The function is part of
/// CoreGraphics but not of its public headers, so it is looked up by name; without it background
/// clicks cannot work and the script says so.
let setWindowLocation: (@convention(c) (CGEvent, CGPoint) -> Void)? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)
}()

// Background mouse events. An iOS app on the Mac ignores the mouse while it believes it is
// inactive, and goes by where in its window an event happened, not where on the screen. So a click
// or drag goes out as this sequence, which is what the game was seen to act on (found by listening
// to the events its process receives from a tool that could already do this):
//
//   1. the notice an app gets when it becomes active;
//   2. a Command-click at the window's corner, as when a person Command-clicks a window that is
//      not in front;
//   3. the real events, each built as a window event (so it carries the window's number), marked
//      as a touch and as meant for this window, with its position inside the window measured from
//      the window's top left;
//   4. the notice an app gets when it stops being active.
var backgroundEventNumber = 0
func backgroundNotice(active: Bool, _ window: GameWindow) {
    NSEvent.otherEvent(with: .appKitDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: Int(window.id), context: nil, subtype: active ? 1 : 2, data1: 0, data2: 0)?.cgEvent?.postToPid(window.pid)
}
func backgroundMouse(_ type: NSEvent.EventType, at point: CGPoint, command: Bool = false, _ window: GameWindow) {
    if type == .leftMouseDown { backgroundEventNumber += 1 }
    let made = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: Int(window.id), context: nil, eventNumber: backgroundEventNumber, clickCount: 1,
                                  pressure: type == .leftMouseUp ? 0 : 1)
    guard let event = made?.cgEvent else { return }
    if !command {
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventSubtype, value: 3)
        setWindowLocation?(event, CGPoint(x: point.x - window.bounds.minX, y: point.y - window.bounds.minY))
    }
    event.postToPid(window.pid)
}
func backgroundBegin(_ window: GameWindow, at point: CGPoint) {
    backgroundNotice(active: true, window)
    backgroundMouse(.leftMouseDown, at: .zero, command: true, window)
    backgroundMouse(.leftMouseUp, at: .zero, command: true, window)
    backgroundMouse(.mouseMoved, at: point, window)
}

func screenMouse(_ type: CGEventType, at point: CGPoint) {
    CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}

func click(at point: CGPoint, press: Double = 0.08) {
    if clickMode == .background, let window = clickWindow {
        backgroundBegin(window, at: point)
        backgroundMouse(.leftMouseDown, at: point, window)
        Thread.sleep(forTimeInterval: press)
        backgroundMouse(.leftMouseUp, at: point, window)
        backgroundNotice(active: false, window)
        return
    }
    for type in [CGEventType.leftMouseDown, CGEventType.leftMouseUp] {
        screenMouse(type, at: point)
        Thread.sleep(forTimeInterval: press)
    }
}

/// Several quick clicks on one spot, for a button that steps a value (the game's speed).
func burst(_ point: CGPoint, count: Int) {
    for _ in 0..<max(0, count) {
        click(at: point, press: 0.025)
        Thread.sleep(forTimeInterval: 0.035)
    }
}

/// The game's speed and where its text is, from the strip of the window the speed control sits
/// in. Reading just that strip is several times quicker than reading the whole window.
func speedInStrip(_ image: CGImage) -> (value: Double, x: CGFloat, y: CGFloat)? {
    let strip = CGRect(x: 0.5, y: 0.40, width: 0.46, height: 0.22)
    for word in recognise(image, region: strip) {
        let text = word.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "O", with: "0")
        guard let m = firstMatch(#"^[x×]\s?(\d+(?:\.\d+)?)$"#, in: text), let value = Double(m[1]) else { continue }
        // A region's words are placed within the region: put this one back in the window.
        return (value, strip.minX + word.box.midX * strip.width, strip.minY + word.box.midY * strip.height)
    }
    return nil
}

/// When the script was launched, and how long after that the game was paused.
var launched = Date()
var pausedAfter: Double? = nil

/// Pauses the game as the very first thing --stats does. Everything after it is slow (loading the
/// readers, then the set-up), and until the game is paused waves go by unrecorded: early waves at
/// x5.0 last only a few seconds. One screenshot, one read of the speed strip, then enough quick
/// clicks on "-" to reach zero from the speed shown (clicks past zero do nothing). The set-up
/// that follows confirms the pause and finishes it step by step if the burst fell short.
func pauseAtOnce(app: String, folder: String, foreground: Bool) {
    guard AXIsProcessTrusted(), foreground || setWindowLocation != nil else { return }
    let path = "\(folder)/pause.png"
    defer { try? FileManager.default.removeItem(atPath: path) }
    var waiting = false
    let giveUp = Date().addingTimeInterval(600)
    while Date() < giveUp, stopRequested == 0 {
        guard let window = findWindow(owner: app), capture(window, to: path), let image = loadImage(path) else {
            Thread.sleep(forTimeInterval: 0.5)
            continue
        }
        if let speed = speedInStrip(image) {
            clickMode = foreground ? .screen : .background
            clickWindow = window
            if speed.value > 0 {
                // The buttons sit either side of the number. A step is half a unit or less.
                burst(pointIn(window, fx: Double(speed.x - 0.075), fy: Double(1 - speed.y)), count: Int((speed.value / 0.25).rounded(.up)) + 2)
            }
            pausedAfter = Date().timeIntervalSince(launched)
            return
        }
        if !waiting {
            // No speed control. If the modal is open it is only hidden, and the set-up will close
            // the modal and pause. Otherwise no battle is showing yet: wait for one, so the script
            // can be launched first and the battle paused the moment it starts.
            if recognise(image).contains(where: { firstMatch(#"^Tier\s*\d+\s*[-–—]\s*Wave\s*\d+$"#, in: $0.text.trimmingCharacters(in: .whitespaces)) != nil }) { return }
            waiting = true
            print(paint("Waiting for a battle to start. Start one now; it will be paused at once. (\(outputView == .dashboard ? "q" : "Ctrl-C") to give up.)", .bold, .yellow))
            fflush(stdout)
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
}

func pointIn(_ window: GameWindow, fx: Double, fy: Double) -> CGPoint {
    CGPoint(x: window.bounds.minX + window.bounds.width * fx, y: window.bounds.minY + window.bounds.height * fy)
}
