// The dashboard as a program of its own, and the line to it.
//
// `towercollect-dash` (dashboard/) draws the dashboard. This tool starts it with the terminal
// as its input and output and one end of a socket as its file 3, and from then on only talks
// to it: the frames of DashboardSnapshot.swift go out, at most ten times a second and only when
// they have changed; the keys that are this tool's to act on (stop, pause, a replay's controls)
// and the view the dashboard is showing come back.
//
// The model stays here, so a dashboard that dies loses nothing: it is started once more and told
// everything again. If it dies a second time the run carries on as the plain log.

import Foundation
import Synchronization

/// Where the dashboard's program is: where the environment says, beside this tool, or where
/// `./capture` builds it.
func dashboardBinary() -> String? {
    var candidates: [String] = []
    if let given = environment["TOWER_DASHBOARD_BIN"], !given.isEmpty { candidates.append(given) }
    if let tool = Bundle.main.executablePath {
        candidates.append(URL(fileURLWithPath: tool).deletingLastPathComponent().appendingPathComponent("towercollect-dash").path)
    }
    if let folder = packageFolder?.path { candidates.append("\(folder)/.build/dash/towercollect-dash") }
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

/// Whether the dashboard may move: not under --no-motion, NO_COLOR or a reduced-motion setting.
var dashboardMotion: Bool {
    !(options.noMotion || environment["NO_COLOR"] != nil || environment["TOWER_REDUCE_MOTION"] == "1")
}

/// A count that threads share.
private final class Counter: Sendable {
    let count = Atomic<Int>(0)
}

/// The line to the dashboard, while there is one.
@MainActor var dashboardLink: DashboardLink? = nil

@MainActor
final class DashboardLink {
    private let binary: String
    /// Where the dashboard's own complaints go: the terminal is its screen.
    private let errorLog: String
    private var pid: pid_t = 0
    private var socket: Int32 = -1
    /// Which start of the dashboard this is: what an earlier one said is no longer heard.
    private var generation = 0
    private var deaths = 0
    private var ready = false
    private var closing = false
    /// Set by everything that changes the model (`onMain`).
    var dirty = true
    private var lastFlush = Date.distantPast
    private var show = DashShow()
    /// The run and the battle being shown: the capture's battle in hand until the keys say otherwise.
    private var scope = ShownScope()
    /// The run the dashboard was last said hello for ("" is none yet): another run is another hello.
    private var saidHelloFor: String? = ""

    /// The run the dashboard has opened, when it is not the capture's own.
    var openRun: String? { scope.run }

    /// The model everything sent is drawn from: the run opened to be looked at, or the capture's.
    private var shownModel: CaptureModel { scope.run.flatMap { runLibrary?.opened($0) } ?? dashboardModel }
    /// The id of the run the dashboard opened on, among the runs the library knows.
    private var homeRun: String? { runLibrary?.run(of: (dashboardModel.folder as NSString).lastPathComponent)?.id }
    /// The last line sent of each kind: a frame that has not changed is not sent again.
    private var sent: [String: Data] = [:]
    /// The scope the last frames were of: the dashboard drops the views it holds when it changes.
    private var scopeSent: String? = nil
    private var loggedTo = -1
    private var timer: DispatchSourceTimer? = nil
    private var terminal: termios? = nil
    private let writes = DispatchQueue(label: "dashboard writes")
    /// Lines handed to `writes` and not yet written.
    private let waiting = Counter()

    init(binary: String, errorLog: String) {
        self.binary = binary
        self.errorLog = errorLog
    }

    // MARK: Starting

    /// Starts the dashboard. False when it could not be started at all.
    func start() -> Bool {
        var state = termios()
        if tcgetattr(STDIN_FILENO, &state) == 0 { terminal = state }
        guard spawn() else { return false }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
        timer.setEventHandler { MainActor.assumeIsolated { dashboardLink?.tick() } }
        timer.resume()
        self.timer = timer
        return true
    }

    private func spawn() -> Bool {
        var pair: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { return false }
        // A dashboard that has gone is found by the read, not by a signal on the write.
        var on: Int32 = 1
        setsockopt(pair[0], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        // The child has the terminal (0 and 1), the socket as 3, and nothing else of ours.
        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addinherit_np(&actions, STDIN_FILENO)
        posix_spawn_file_actions_addinherit_np(&actions, STDOUT_FILENO)
        if pair[1] == 3 { posix_spawn_file_actions_addinherit_np(&actions, 3) } else { posix_spawn_file_actions_adddup2(&actions, pair[1], 3) }
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, errorLog, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        var attributes: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

        let arguments: [UnsafeMutablePointer<CChar>?] = [binary, "--fd", "3"].map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        var child: pid_t = 0
        let failed = posix_spawn(&child, binary, &actions, &attributes, arguments, environ)
        close(pair[1])
        guard failed == 0 else {
            close(pair[0])
            return false
        }
        pid = child
        socket = pair[0]
        generation += 1
        ready = false
        sent = [:]
        loggedTo = -1
        listen(on: pair[0], generation: generation)
        return true
    }

    /// Reads the dashboard's lines on a thread of its own and hands each to the main thread.
    private func listen(on descriptor: Int32, generation: Int) {
        Thread.detachNewThread {
            var held = Data()
            var chunk = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = read(descriptor, &chunk, chunk.count)
                if count <= 0 { break }
                held.append(chunk, count: count)
                while let end = held.firstIndex(of: 10) {
                    let line = Data(held[held.startIndex..<end])
                    held = Data(held[(end + 1)...])
                    DispatchQueue.main.async { MainActor.assumeIsolated { dashboardLink?.heard(line, generation) } }
                }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { dashboardLink?.ended(generation) } }
        }
    }

    // MARK: What the dashboard says

    private func heard(_ line: Data, _ from: Int) {
        guard from == generation, !closing, let request = try? JSONDecoder().decode(DashRequest.self, from: line) else { return }
        switch request.type {
        case "ready":
            guard request.v == dashboardProtocolVersion else {
                fallBack("the dashboard's program is of another version than this tool (run ./capture to build both): the run carries on as the plain log")
                return
            }
            ready = true
            sent = [:]
            loggedTo = -1
            saidHelloFor = ""
            flush()
        case "show":
            if let asked = request.show { show = asked }
            flush()
        case "cmd":
            let model = dashboardModel
            switch request.name {
            case "stop":
                // The first press asks the capture loop to finish its look; the dashboard closes
                // when the loop says it has. A second press closes it at once.
                if model.status == .stopping || model.status == .stopped {
                    finish()
                } else {
                    _ = applyControl("stop")
                }
            case "pause", "resume":
                // Pausing is for a capture; a replay has the space bar. p pauses, u carries on:
                // the capture thread pauses the game when it is done with its step
                // (`waitWhilePaused`). The phone's buttons do the same (`applyControl`).
                _ = applyControl(request.name ?? "")
            case "replayPause":
                if model.replaying { replayPaused.store(!replayPaused.load(ordering: .relaxed), ordering: .relaxed) }
            case "replayEnd":
                if model.replaying { replayToEnd.store(true, ordering: .relaxed) }
            // Another battle of the run, or another run: every view is of it until the keys say
            // otherwise. The capture goes on meanwhile; p, u and q are still its own.
            case "battleBefore", "battleAfter", "runBefore", "runAfter", "open", "home":
                scope.apply(request.name ?? "", show: request.show, battles: shownModel.battles.count, runs: runLibrary?.runs ?? [], home: homeRun)
            default:
                break
            }
            flush()
        default:
            break
        }
    }

    // MARK: What it is told

    private func tick() {
        // The clock in the header, and the times until what is due, go on by themselves.
        if dirty || Date().timeIntervalSince(lastFlush) >= 1 { flush() }
    }

    /// Sends what has changed since it was last sent.
    private func flush() {
        guard ready, !closing else { return }
        // A dashboard that is not reading is not sent more to hold: the next tick tries again.
        guard waiting.count.load(ordering: .relaxed) < 8 else {
            dirty = true
            return
        }
        let live = dashboardModel
        live.now = Date()
        dirty = false
        lastFlush = live.now
        // The run being shown: the capture's own, or one opened from its folders (which fills
        // as it is read). A run that is no longer known is let go for the capture's.
        var model = live
        if let run = scope.run {
            if let opened = runLibrary?.open(run) { model = opened } else { scope.run = nil }
        }
        // (A run the phone's viewer has opened is left to it.)
        if scope.run == nil, remoteLink?.openRun == nil { runLibrary?.close() }
        model.now = live.now
        scope.settle(battles: model.battles.count)
        // Another run is said hello for again: its folder, its log, and nothing of the last one's.
        if saidHelloFor != scope.run {
            saidHelloFor = scope.run
            sent = [:]
            loggedTo = -1
            send(dashboardLine(model.dashHello(motion: dashboardMotion)))
        }
        let lines = model.dashLog(after: loggedTo)
        if let last = lines.last {
            loggedTo = last.id
            for start in stride(from: 0, to: lines.count, by: 500) {
                send(dashboardLine(DashLog(lines: Array(lines[start..<min(lines.count, start + 500)]))))
            }
        }
        // Every run there is, for the strip at the top and the All runs view.
        if let library = runLibrary {
            model.runsKnown = library.known(shown: scope.run ?? homeRun, liveBattles: library.live == nil ? nil : live.battles)
        }
        // Everything is of the battle being shown: the one in hand, or an earlier one opened.
        // Another battle or run shown: the dashboard has let go of the views it held (they were of
        // the one before), so they are sent again even when they come out the same (Run totals, All
        // runs). Left unsent, the view stood blank until something in it changed.
        if scopeSent != scope.text {
            scopeSent = scope.text
            sent["view"] = nil
            sent["detail"] = nil
        }
        model.withBattle(scope.battle) {
            sendChanged("status", dashboardLine(model.dashStatus(live: live, scope: scope.text)))
            sendChanged("panels", dashboardLine(model.dashPanels()))
            sendChanged("view", dashboardLine(model.dashView(show)))
            if show.detail >= 0, let detail = model.dashDetail(back: show.detail) { sendChanged("detail", dashboardLine(detail)) }
        }
        // The work has ended: the screen is left once the dashboard has been told the last of it.
        if live.finished { finish() }
    }

    private func sendChanged(_ kind: String, _ line: Data) {
        guard sent[kind] != line else { return }
        sent[kind] = line
        send(line)
    }

    private func send(_ line: Data) {
        let descriptor = socket
        guard descriptor >= 0 else { return }
        waiting.count.add(1, ordering: .relaxed)
        writes.async { [waiting] in
            line.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let written = write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                    if written <= 0 { break }
                    offset += written
                }
            }
            waiting.count.subtract(1, ordering: .relaxed)
        }
    }

    // MARK: Ending

    /// The terminal as it was before the dashboard had it. A dashboard that ended in good order
    /// has already done so; one that crashed has not.
    private func restoreTerminal(afterCrash: Bool) {
        if var state = terminal { tcsetattr(STDIN_FILENO, TCSANOW, &state) }
        if afterCrash {
            let reset = "\u{1B}[?1049l\u{1B}[?25h\u{1B}[0m\u{1B}[?1000l\u{1B}[?1002l\u{1B}[?1003l\u{1B}[?1006l\u{1B}[?2004l\r\n"
            FileHandle.standardOutput.write(Data(reset.utf8))
        }
    }

    /// Tells the dashboard to leave the screen and waits for it to have done so.
    func closeDashboard() {
        guard !closing else { return }
        closing = true
        timer?.cancel()
        guard pid > 0 else { return }
        // A dashboard that has stopped reading would hold the queued writes, and so the exit, for
        // good. Given a few seconds, its socket is shut for writing: the write in hand and those
        // behind it fail at once, and the descriptor stays ours until it is closed below.
        let drained = DispatchSemaphore(value: 0)
        writes.async { drained.signal() }
        if drained.wait(timeout: .now() + 3) == .timedOut { shutdown(socket, SHUT_WR) }
        writes.sync {}
        let bye = Data("{\"type\":\"bye\"}\n".utf8)
        _ = bye.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
        var status: Int32 = 0
        var gone = false
        for _ in 0..<40 where !gone {
            if waitpid(pid, &status, WNOHANG) != 0 { gone = true } else { usleep(50_000) }
        }
        if !gone {
            kill(pid, SIGTERM)
            usleep(200_000)
            if waitpid(pid, &status, WNOHANG) == 0 {
                kill(pid, SIGKILL)
                waitpid(pid, &status, 0)
            }
        }
        // (Exited with 0 is the dashboard having put the terminal back itself.)
        restoreTerminal(afterCrash: !gone || status != 0)
        close(socket)
        socket = -1
        pid = 0
    }

    /// Ends the program by way of the dashboard: it leaves the screen, the capture thread is
    /// waited for, and the closing lines are printed as the program exits.
    private func finish() -> Never {
        closeDashboard()
        finishAfterDashboard(screenRestored: true)
    }

    /// The dashboard's end of the socket has closed without its being asked to.
    private func ended(_ from: Int) {
        guard from == generation, !closing else { return }
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == 0 {
            kill(pid, SIGTERM)
            waitpid(pid, &status, 0)
        }
        restoreTerminal(afterCrash: true)
        closeAfterWrites()
        pid = 0
        deaths += 1
        // A stop asked for with the terminal gone (a hang-up) is not a reason to draw again.
        if deaths < 2, !stopRequested, isatty(STDOUT_FILENO) != 0, spawn() { return }
        fallBack("the dashboard stopped" + (deaths > 1 ? " twice" : "") + " (its complaints, if it made any, are in \(errorLog)): the run carries on as the plain log")
    }

    /// Closes the socket once the writes already queued for it have gone. A write holds the
    /// socket's number, not the socket: closed under it, the number is the next file's to be
    /// opened (the next dashboard's socket, or readings.jsonl on the writer lane), and the frames
    /// still queued went there. (`closeDashboard` waits for the writes first; these did not.)
    private func closeAfterWrites() {
        let descriptor = socket
        socket = -1
        guard descriptor >= 0 else { return }
        writes.async { close(descriptor) }
    }

    /// From here on the run is the plain log.
    private func fallBack(_ why: String) {
        closing = true
        timer?.cancel()
        if pid > 0 {
            kill(pid, SIGTERM)
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            restoreTerminal(afterCrash: true)
            pid = 0
        }
        closeAfterWrites()
        dashboardLink = nil
        // The capture thread may already be waiting for the dashboard to end the program.
        if dashboardModel.finished { finishAfterDashboard(screenRestored: true) }
        // A run that is also told to the remote keeps its model, which the remote is told from:
        // the terminal then shows nothing more, and capture.log has every line.
        if remoteLink != nil {
            Swift.print("! " + why.replacingOccurrences(of: "as the plain log", with: "without the dashboard (the remote is still told; capture.log has every line)"))
            return
        }
        outputView = .plain
        restoreStandardError()
        print("! " + why)
    }
}

/// Runs `work` on its own thread under the dashboard's program. Never returns: when the work
/// ends, the dashboard is told to leave the screen, the program exits, and the closing lines are
/// printed as ordinary text. With no `binary` there is no dashboard: the model is kept for the
/// remote alone (--remote with no terminal), and the remote's link ends the program.
func runUnderDashboardProgram(_ binary: String?, errorLog: String, _ work: @escaping @Sendable () -> Void) -> Never {
    atexit { printClosingLines() }
    let thread = Thread {
        autoreleasepool { work() }
        endProgram(0)
    }
    // The capture code ran on the main thread before, with its 8 MB stack: Vision and the
    // glyph matcher go deep.
    thread.stackSize = 64 << 20
    // It works the game: its looks and clicks are what a wave waits on.
    thread.qualityOfService = .userInitiated
    MainActor.assumeIsolated {
        if let path = options.remote {
            let remote = RemoteLink(path: path)
            remoteLink = remote
            remote.start()
        }
        guard let binary = binary else { return }
        let link = DashboardLink(binary: binary, errorLog: errorLog)
        dashboardLink = link
        if !link.start() {
            dashboardLink = nil
            if remoteLink == nil { outputView = .plain }
            print("! the dashboard could not be started (\(binary)): the run carries on " + (remoteLink == nil ? "as the plain log" : "without it"))
        }
    }
    thread.start()
    // The main thread serves the main queue: the model is kept and the dashboard told on it.
    while true { CFRunLoopRun() }
}

/// Every view of the model as the dashboard's program draws it at a size, with no terminal
/// (--replay --render). The frames go to its standard input; what it draws comes out of ours.
@MainActor func renderWithDashboardProgram(_ binary: String, width: Int, height: Int) -> Bool {
    let lines = dashboardModel.dashEverything()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: binary)
    process.arguments = ["--render", "\(width)x\(height)"]
    let input = Pipe()
    process.standardInput = input
    do { try process.run() } catch { return false }
    // Written from another thread: the program reads as it draws, and a pipe holds little.
    let handle = input.fileHandleForWriting
    DispatchQueue.global().async {
        try? handle.write(contentsOf: lines)
        try? handle.close()
    }
    process.waitUntilExit()
    return process.terminationStatus == 0
}
