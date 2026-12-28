// The line to the Mac agent (remote/agent), for the phone's companion app.
//
// Under --remote this tool connects to the agent's Unix socket and keeps it told: the run in
// plain figures, the events that are news, and, for the two viewers the agent speaks for (the
// phone, and the agent's own screen in its terminal), the same frames the dashboard is sent
// (RemoteProtocol.swift). The agent's screen is sent the run's log too. The agent's commands come
// back and are acted on as the dashboard's keys are. The agent may not be there, or may go and
// come back: the socket is tried again every few seconds, and a run is never held up for it.
//
// Each viewer has a view, a run and a battle of its own, apart from the terminal's. (The run
// library holds one opened run at a time: a terminal and a phone that each open a different
// earlier run take it from one another, and the terminal, which asks ten times a second, keeps it.)

import Foundation
import Synchronization

/// The line to the agent, while the run has one.
@MainActor var remoteLink: RemoteLink? = nil

/// Everything that changes the model says so here: each link sends what has changed.
@MainActor func modelChanged() {
    remoteLink?.dirty = true
}

/// Whether what is drawn from the frames may move: not under --no-motion, NO_COLOR or a
/// reduced-motion setting.
var dashboardMotion: Bool {
    !(options.noMotion || environment["NO_COLOR"] != nil || environment["TOWER_REDUCE_MOTION"] == "1")
}

/// Runs `work` on its own thread with the run told to the Mac agent (--remote), and never
/// returns: when the work ends the program does, its closing lines printed as it goes. The main
/// thread serves the main queue, where the model is kept and the agent told of it; the link to
/// the agent ends the program once the work has ended and its last frames are sent.
///
/// (Until 2026-12-14 this also started the terminal dashboard's program, in Go, and the model
/// was told to that as well. The Mac app draws the same frames.)
func runWithLink(_ work: @escaping @Sendable () -> Void) -> Never {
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
    }
    thread.start()
    while true { CFRunLoopRun() }
}

/// What a stop, a pause or a resume asked for does, from the dashboard's keys or the phone's
/// buttons. Nil when it was done, or why it was not.
@MainActor func applyControl(_ name: String) -> String? {
    let model = dashboardModel
    switch name {
    case "stop":
        guard model.status != .stopping, model.status != .stopped else { return "The capture is already stopping" }
        requestStop()
        model.status = .stopping
        return nil
    case "pause":
        // Pausing is for a capture; a replay has its own controls. The capture thread pauses
        // the game when it is done with its step (`waitWhilePaused`).
        guard !model.replaying else { return "A replay is not paused this way" }
        guard model.status == .capturing else { return model.status == .paused ? "The capture is already paused" : "The capture is not running" }
        requestPause()
        model.status = .paused
        return nil
    case "resume":
        guard !model.replaying else { return "A replay is not continued this way" }
        guard model.status == .paused else { return "The capture is not paused" }
        requestResume()
        model.status = .capturing
        return nil
    default:
        return "That is not a control the capture has"
    }
}

/// What one of the agent's viewers has asked for and been sent.
struct RemoteViewer {
    let name: RemoteViewerName
    /// Whether the agent has asked for its frames ("ready").
    var viewing = false
    var show = DashShow()
    var scope = ShownScope()
    var saidHelloFor: String? = ""
    /// The last line sent of each kind of frame: one that has not changed is not sent again.
    var sent: [String: Data] = [:]
    /// The last line of the run's log it was sent (the agent's screen alone is sent the log).
    var loggedTo = -1

    init(_ name: RemoteViewerName) { self.name = name }

    /// Everything is sent again, from hello on.
    mutating func startOver() {
        sent = [:]
        saidHelloFor = ""
        loggedTo = -1
    }
}

/// A count that threads share.
private final class WriteCount: Sendable {
    let count = Atomic<Int>(0)
}

/// How long a viewer of past runs waits for its agent. The agent starts one with no terminal
/// (--browse --remote) and ends it itself; an agent that was killed could not, and the viewer
/// went on trying the socket for ever, and took it from the next agent's capture.
struct ViewerPatience {
    static let seconds = 60.0
    private var goneSince: Date?

    /// `since` is when it began to look for its agent.
    init(since: Date) { goneSince = since }

    /// The agent has gone, or would not have it.
    mutating func gone(at: Date) { if goneSince == nil { goneSince = at } }
    /// The agent has said something: it is there, and this is the tool it talks to.
    mutating func heard() { goneSince = nil }
    func givenUp(at: Date) -> Bool { goneSince.map { at.timeIntervalSince($0) >= ViewerPatience.seconds } ?? false }
}

@MainActor
final class RemoteLink {
    private let path: String
    private var socket: Int32 = -1
    /// Which connection this is: what an earlier one said is no longer heard.
    private var generation = 0
    /// Set by everything that changes the model (`modelChanged`).
    var dirty = true
    private var lastFlush = Date.distantPast
    private var lastBeat = Date.distantPast
    /// The phone's and the agent's screen's, by `RemoteViewerName`.
    private var viewers = RemoteViewerName.allCases.map(RemoteViewer.init)
    /// The run's figures last sent ("remoteStatus", "catalog"), which are no viewer's.
    private var sent: [String: Data] = [:]
    private var timer: DispatchSourceTimer? = nil
    private var patience = ViewerPatience(since: Date())
    private let writes = DispatchQueue(label: "remote writes")
    private let waiting = WriteCount()
    /// Events not yet sent because the agent was away: the newest few are told when it is back.
    private var held: [RemoteEvent] = []

    /// A run a viewer has opened, when it is not the capture's own.
    var openRun: String? { viewers.lazy.compactMap(\.scope.run).first }

    private func shownModel(_ scope: ShownScope) -> CaptureModel { scope.run.flatMap { runLibrary?.opened($0) } ?? dashboardModel }
    private var homeRun: String? { runLibrary?.run(of: (dashboardModel.folder as NSString).lastPathComponent)?.id }

    init(path: String) {
        self.path = path
    }

    // MARK: Connecting

    func start() {
        connect()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { MainActor.assumeIsolated { remoteLink?.tick() } }
        timer.resume()
        self.timer = timer
    }

    /// Connects on a thread of its own, trying again while the agent is away, then reads its
    /// lines there and hands each to the main thread. When the agent goes, it starts over.
    private func connect() {
        let path = self.path
        Thread.detachNewThread {
            var turn = 0
            while true {
                guard let descriptor = connectUnixSocket(path) else {
                    Thread.sleep(forTimeInterval: 3)
                    continue
                }
                turn += 1
                let generation = turn
                DispatchQueue.main.async { MainActor.assumeIsolated { remoteLink?.connected(descriptor, generation) } }
                var kept = Data()
                var chunk = [UInt8](repeating: 0, count: 16_384)
                while true {
                    let count = read(descriptor, &chunk, chunk.count)
                    if count <= 0 { break }
                    kept.append(chunk, count: count)
                    while let end = kept.firstIndex(of: 10) {
                        let line = Data(kept[kept.startIndex..<end])
                        kept = Data(kept[(end + 1)...])
                        DispatchQueue.main.async { MainActor.assumeIsolated { remoteLink?.heard(line, generation) } }
                    }
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { remoteLink?.disconnected(descriptor, generation) } }
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    private func connected(_ descriptor: Int32, _ from: Int) {
        socket = descriptor
        generation = from
        sent = [:]
        for index in viewers.indices {
            viewers[index].viewing = false
            viewers[index].startOver()
        }
        let model = dashboardModel
        send(dashboardLine(RemoteHello(pid: getpid(), mode: model.browsing ? "browse" : model.replaying ? "replay" : "capture", folder: model.folder, version: toolBuild.version, commit: toolBuild.commit)))
        for event in held { send(dashboardLine(RemoteEventLine(event: event))) }
        held = []
        dirty = true
    }

    private func disconnected(_ descriptor: Int32, _ from: Int) {
        // The writes in hand go to a closed socket and fail there; then it is let go.
        writes.async { close(descriptor) }
        guard from == generation else { return }
        patience.gone(at: Date())
        socket = -1
        for index in viewers.indices { viewers[index].viewing = false }
    }

    // MARK: What the agent says

    private func heard(_ line: Data, _ from: Int) {
        guard from == generation else { return }
        let request: RemoteRequest
        switch readRemoteLine(line) {
        case .unreadable:
            return
        case .refused(let reply):
            // The phone waits to hear how its command went: it is told, and not left to wait.
            patience.heard()
            send(dashboardLine(reply))
            return
        case .request(let read):
            request = read
        }
        patience.heard()
        let viewer = RemoteViewerName(asked: request.viewer).rawValue
        switch request.type {
        case "ready":
            // The frames are the dashboard's: an agent of another version of them is told the
            // run's figures and takes commands, and is sent no frames.
            viewers[viewer].viewing = request.v == dashboardProtocolVersion
            viewers[viewer].startOver()
            flush()
        case "show":
            if let asked = request.show { viewers[viewer].show = asked }
            flush()
        case "cmd":
            command(request)
            flush()
        default:
            break
        }
    }

    private func command(_ request: RemoteRequest) {
        let name = request.name ?? ""
        let viewer = RemoteViewerName(asked: request.viewer).rawValue
        func reply(_ state: String, _ message: String? = nil) {
            if let id = request.id { send(dashboardLine(RemoteReply(id: id, state: state, message: message))) }
        }
        switch name {
        case "stop", "pause", "resume":
            if let why = applyControl(name) {
                reply("failed", why)
            } else {
                reply("done", name == "pause" ? "The game is paused once the capture has finished its step" : name == "stop" ? "The capture stops once it has finished its step. The game is left as it is" : nil)
            }
        case "replayPause", "replayEnd":
            // A replay's space bar and e, from the Mac app's dashboard as from the terminal's.
            guard dashboardModel.replaying else { return reply("failed", "Nothing is being replayed") }
            if name == "replayPause" { replayPaused.store(!replayPaused.load(ordering: .relaxed), ordering: .relaxed) } else { replayToEnd.store(true, ordering: .relaxed) }
            reply("done")
        case "battleBefore", "battleAfter", "runBefore", "runAfter", "open", "home":
            let battles = shownModel(viewers[viewer].scope).battles.count
            viewers[viewer].scope.apply(name, show: request.show ?? viewers[viewer].show, battles: battles, runs: runLibrary?.runs ?? [], home: homeRun)
            reply("done")
        case "openRun":
            // A run by its id, from the phone's history: the capture's own run is "home".
            guard let id = request.args?.name, let run = runLibrary?.runs.first(where: { $0.id == id }) else { return reply("failed", "That run is not among the runs known") }
            viewers[viewer].scope.run = run.id == homeRun ? nil : run.id
            viewers[viewer].scope.battle = nil
            reply("done")
        case _ where driverCommandNames.contains(name):
            // The capture thread's to do, between its steps (RemoteCommands.swift).
            let model = dashboardModel
            guard !model.replaying else { return reply("failed", "Nothing is being captured: this is a look at a finished run") }
            guard model.status != .stopping, model.status != .stopped else { return reply("failed", "The capture is stopping") }
            guard remoteFacts.withLock({ $0.driving }) else { return reply("failed", onlyWatchingText) }
            queueDriverCommand(DriverCommand(id: request.id, name: name, args: request.args ?? RemoteArgs(),
                                             notAfter: request.notAfter.map { Date(timeIntervalSince1970: $0 / 1000) },
                                             battle: remoteFacts.withLock { $0.battle }))
        default:
            reply("failed", "This build of the capture does not know the command \(name)")
        }
    }

    /// What became of a command the capture thread did.
    func answer(_ id: String, state: String, message: String?) {
        send(dashboardLine(RemoteReply(id: id, state: state, message: message)))
    }

    // MARK: What it is told

    /// An event of the run (`recordEvent`), when it is news to a phone.
    func tell(_ event: RemoteEvent) {
        guard socket >= 0 else {
            held.append(event)
            if held.count > 20 { held.removeFirst(held.count - 20) }
            return
        }
        send(dashboardLine(RemoteEventLine(event: event)))
    }

    private func tick() {
        // A viewer nobody but the agent was shown, and no agent: there is nobody to be here for.
        if dashboardModel.browsing, patience.givenUp(at: Date()) { requestStop() }
        // The heartbeat: said whether or not anything has changed, so that the agent can tell a
        // tool with nothing new from one that has hung (`RemoteBeat`).
        if socket >= 0, Date().timeIntervalSince(lastBeat) >= remoteBeatSeconds {
            lastBeat = Date()
            let capturing = !dashboardModel.replaying && !dashboardModel.browsing
            send(dashboardLine(RemoteBeat(loopAge: capturing ? captureLoopAge().map { ($0 * 10).rounded() / 10 } : nil)))
        }
        if dirty || Date().timeIntervalSince(lastFlush) >= 1 { flush() }
    }

    private func flush() {
        let live = dashboardModel
        guard socket >= 0 else {
            // This link is what ends the program when the work has.
            if live.finished { finish() }
            return
        }
        // An agent that is not reading is not sent more to hold: the next tick tries again.
        guard waiting.count.load(ordering: .relaxed) < 16 else {
            dirty = true
            return
        }
        live.now = Date()
        dirty = false
        lastFlush = live.now

        let facts = remoteFacts.withLock { $0 }
        sendChanged("remoteStatus", dashboardLine(RemoteStatusLine(status: live.remoteStatus(facts: facts))))
        sendChanged("catalog", dashboardLine(RemoteCatalog(cardPresets: facts.cardPresets, cardPreset: facts.cardPreset,
                                                           workshopPresets: facts.workshopPresets, workshopPreset: facts.workshopPreset, upgradePresets: facts.upgradePresets, upgradePresetPerks: facts.upgradePresetPerks,
                                                           tier: live.latest?.tier, tournament: facts.tournaments)))
        for index in viewers.indices where viewers[index].viewing {
            var viewer = viewers[index]
            flush(&viewer, live: live, others: viewers.indices.contains { $0 != index && viewers[$0].scope.run != nil })
            viewers[index] = viewer
        }
        if live.finished { finish() }
    }

    /// Sends one viewer what has changed for it. `others`: another of the agent's viewers has a
    /// run of its own opened.
    private func flush(_ viewer: inout RemoteViewer, live: CaptureModel, others: Bool) {
        var model = live
        if let run = viewer.scope.run {
            if let opened = runLibrary?.open(run) { model = opened } else { viewer.scope.run = nil }
        }
        // (A run the agent's other viewer has opened is left to it.)
        if viewer.scope.run == nil, !others { runLibrary?.close() }
        model.now = live.now
        // (Not while the run opened is still being read back, four hundred steps a turn: its battles are not all
        // there yet. A battle picked at once in a long run was let go of, or was another by the time they were; until
        // 2026-12-27. One the run has not got is shown as its battle in hand meanwhile, `withBattle`.)
        if !(viewer.scope.run != nil && runLibrary?.filling == true) { viewer.scope.settle(battles: model.battles.count) }
        // The agent's screen has its frames inside a line of its own; the phone's go as they are.
        let terminal = viewer.name == .terminal
        func line<Frame: Encodable>(_ frame: Frame) -> Data {
            terminal ? dashboardLine(RemoteTerminalFrame(frame: frame)) : dashboardLine(frame)
        }
        var sent = viewer.sent
        func changed(_ kind: String, _ line: Data) {
            guard sent[kind] != line else { return }
            sent[kind] = line
            send(line)
        }
        if viewer.saidHelloFor != viewer.scope.run {
            // Another run is said hello for again: its folder, its log, and nothing of the last one's.
            viewer.saidHelloFor = viewer.scope.run
            sent = [:]
            viewer.loggedTo = -1
            // (The agent's screen moves as the capture's own does; the phone draws no motion.)
            send(line(model.dashHello(motion: terminal && dashboardMotion)))
        }
        if terminal {
            let lines = model.dashLog(after: viewer.loggedTo)
            if let last = lines.last {
                viewer.loggedTo = last.id
                for start in stride(from: 0, to: lines.count, by: 500) {
                    send(line(DashLog(lines: Array(lines[start..<min(lines.count, start + 500)]))))
                }
            }
        }
        if let library = runLibrary {
            model.runsKnown = library.known(shown: viewer.scope.run ?? homeRun, liveBattles: library.live == nil ? nil : live.battles)
        }
        let show = viewer.show, scope = viewer.scope
        model.withBattle(scope.battle) {
            changed("status", line(model.dashStatus(live: live, scope: scope.text)))
            changed("panels", line(model.dashPanels()))
            changed("view", line(model.dashView(show)))
            if show.detail >= 0, let detail = model.dashDetail(back: show.detail) { changed("detail", line(detail)) }
        }
        viewer.sent = sent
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
                    if written <= 0 {
                        // The agent took nothing in for a while: it has hung. The line is cut, and
                        // the connection with it (the read ends, and the socket is tried afresh).
                        if written < 0, errno == EAGAIN || errno == EWOULDBLOCK { shutdown(descriptor, SHUT_RDWR) }
                        break
                    }
                    offset += written
                }
            }
            waiting.count.subtract(1, ordering: .relaxed)
        }
    }

    /// Ends the program where there is no dashboard to: the last lines are written first, for a
    /// few seconds at most (an agent that has hung must not hold the tool up at its end).
    private func finish() -> Never {
        timer?.cancel()
        _ = waitForWrites(writes, within: 3)
        finishAfterDashboard(screenRestored: true)
    }
}

/// A line from the agent, as far as it can be read.
enum RemoteLine {
    case request(RemoteRequest)
    /// A command of the phone's that could not be read (its arguments are not of the types this
    /// build takes): the answer it is to be given, by its id.
    case refused(RemoteReply)
    /// Nothing that can be acted on or answered.
    case unreadable
}

/// What a line from the agent is. A command whose arguments do not decode is not dropped: its
/// id alone is read, and it is answered "failed" (the phone would otherwise wait for it).
func readRemoteLine(_ line: Data) -> RemoteLine {
    if let request = try? JSONDecoder().decode(RemoteRequest.self, from: line) { return .request(request) }
    struct Named: Decodable {
        var type: String?
        var id: String?
    }
    guard let named = try? JSONDecoder().decode(Named.self, from: line), named.type == "cmd", let id = named.id else { return .unreadable }
    return .refused(RemoteReply(id: id, state: "failed", message: "This build of the capture could not read what the command asked for: the capture and the app are of different versions"))
}

/// Waits for what `queue` has in hand to be done, for `seconds` at most. False when it was not.
func waitForWrites(_ queue: DispatchQueue, within seconds: Double) -> Bool {
    let done = DispatchSemaphore(value: 0)
    queue.async { done.signal() }
    return done.wait(timeout: .now() + seconds) == .success
}

/// How long a write to the agent may wait for it to read.
let remoteWriteSeconds = 5

/// A connection to a Unix socket, or nil when nothing listens there. A write to it gives up
/// after `writeSeconds`.
func connectUnixSocket(_ path: String, writeSeconds: Int = remoteWriteSeconds) -> Int32? {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    let room = MemoryLayout.size(ofValue: address.sun_path)
    guard bytes.count < room else {
        close(descriptor)
        return nil
    }
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
        for (index, byte) in bytes.enumerated() { raw[index] = byte }
        raw[bytes.count] = 0
    }
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    let failed = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, length) }
    }
    guard failed == 0 else {
        close(descriptor)
        return nil
    }
    // An agent that has gone is found by the read, not by a signal on the write.
    var on: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    // An agent that has hung is not waited for for ever: a write it has not taken in a few
    // seconds fails (and so the tool can end, with the writes in hand let go).
    var patience = timeval(tv_sec: writeSeconds, tv_usec: 0)
    setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
    return descriptor
}
