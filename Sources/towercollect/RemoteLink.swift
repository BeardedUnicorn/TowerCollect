// The line to the Mac agent (remote/agent), for the phone's companion app.
//
// Under --remote this tool connects to the agent's Unix socket and keeps it told: the run in
// plain figures, the events that are news, and, for the viewer the agent speaks for, the same
// frames the dashboard is sent (RemoteProtocol.swift). The agent's commands come back and are
// acted on as the dashboard's keys are. The agent may not be there, or may go and come back:
// the socket is tried again every few seconds, and a run is never held up for it.
//
// The viewer has a view, a run and a battle of its own, apart from the terminal's. (The run
// library holds one opened run at a time: a terminal and a phone that each open a different
// earlier run take it from one another, and the terminal, which asks ten times a second, keeps it.)

import Foundation
import Synchronization

/// The line to the agent, while the run has one.
@MainActor var remoteLink: RemoteLink? = nil

/// Everything that changes the model says so here: each link sends what has changed.
@MainActor func modelChanged() {
    dashboardLink?.dirty = true
    remoteLink?.dirty = true
}

/// What a stop, a pause or a resume asked for does, from the dashboard's keys or the phone's
/// buttons. Nil when it was done, or why it was not.
@MainActor func applyControl(_ name: String) -> String? {
    let model = dashboardModel
    switch name {
    case "stop":
        guard model.status != .stopping, model.status != .stopped else { return "the run is already stopping" }
        requestStop()
        model.status = .stopping
        return nil
    case "pause":
        // Pausing is for a capture; a replay has its own controls. The capture thread pauses
        // the game when it is done with its step (`waitWhilePaused`).
        guard !model.replaying else { return "a replay is not paused this way" }
        guard model.status == .capturing else { return model.status == .paused ? "the run is already paused" : "the run is not capturing" }
        requestPause()
        model.status = .paused
        return nil
    case "resume":
        guard !model.replaying else { return "a replay is not carried on this way" }
        guard model.status == .paused else { return "the run is not paused" }
        requestResume()
        model.status = .capturing
        return nil
    default:
        return "not a control"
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
    /// Whether the agent has asked for the dashboard's frames ("ready").
    private var viewing = false
    private var show = DashShow()
    private var scope = ShownScope()
    private var saidHelloFor: String? = ""
    private var sent: [String: Data] = [:]
    private var timer: DispatchSourceTimer? = nil
    private var patience = ViewerPatience(since: Date())
    private let writes = DispatchQueue(label: "remote writes")
    private let waiting = WriteCount()
    /// Events not yet sent because the agent was away: the newest few are told when it is back.
    private var held: [RemoteEvent] = []

    /// The run the viewer has opened, when it is not the capture's own.
    var openRun: String? { scope.run }

    private var shownModel: CaptureModel { scope.run.flatMap { runLibrary?.opened($0) } ?? dashboardModel }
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
        viewing = false
        sent = [:]
        saidHelloFor = ""
        let model = dashboardModel
        send(dashboardLine(RemoteHello(pid: getpid(), mode: model.browsing ? "browse" : model.replaying ? "replay" : "capture", folder: model.folder)))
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
        viewing = false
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
        switch request.type {
        case "ready":
            // The frames are the dashboard's: an agent of another version of them is told the
            // run's figures and takes commands, and is sent no frames.
            viewing = request.v == dashboardProtocolVersion
            sent = sent.filter { $0.key == "remoteStatus" || $0.key == "catalog" }
            saidHelloFor = ""
            flush()
        case "show":
            if let asked = request.show { show = asked }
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
        func reply(_ state: String, _ message: String? = nil) {
            if let id = request.id { send(dashboardLine(RemoteReply(id: id, state: state, message: message))) }
        }
        switch name {
        case "stop", "pause", "resume":
            if let why = applyControl(name) {
                reply("failed", why)
            } else {
                reply("done", name == "pause" ? "the game is paused when the step in hand is done" : name == "stop" ? "the tool stops when the look in hand is done; the game is left as it is" : nil)
            }
        case "battleBefore", "battleAfter", "runBefore", "runAfter", "open", "home":
            scope.apply(name, show: request.show ?? show, battles: shownModel.battles.count, runs: runLibrary?.runs ?? [], home: homeRun)
            reply("done")
        case "openRun":
            // A run by its id, from the phone's history: the capture's own run is "home".
            guard let id = request.args?.name, let run = runLibrary?.runs.first(where: { $0.id == id }) else { return reply("failed", "that run is not among the runs known") }
            scope.run = run.id == homeRun ? nil : run.id
            scope.battle = nil
            reply("done")
        case _ where driverCommandNames.contains(name):
            // The capture thread's to do, between its steps (RemoteCommands.swift).
            let model = dashboardModel
            guard !model.replaying else { return reply("failed", "nothing is being captured: this is a look at a finished run") }
            guard model.status != .stopping, model.status != .stopped else { return reply("failed", "the run is stopping") }
            guard remoteFacts.withLock({ $0.driving }) else { return reply("failed", "the run does not drive the game (--no-stats)") }
            queueDriverCommand(DriverCommand(id: request.id, name: name, args: request.args ?? RemoteArgs()))
        default:
            reply("failed", "this build of the tool does not know the command \(name)")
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
        if dashboardModel.browsing, dashboardLink == nil, patience.givenUp(at: Date()) { requestStop() }
        if dirty || Date().timeIntervalSince(lastFlush) >= 1 { flush() }
    }

    private func flush() {
        let live = dashboardModel
        guard socket >= 0 else {
            // With no dashboard, this link is what ends the program when the work has.
            if live.finished, dashboardLink == nil { finish() }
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
        sendChanged("catalog", dashboardLine(RemoteCatalog(cardPresets: facts.cardPresets, cardPreset: facts.cardPreset, upgradePresets: facts.upgradePresets,
                                                           tier: live.latest?.tier)))
        if viewing {
            var model = live
            if let run = scope.run {
                if let opened = runLibrary?.open(run) { model = opened } else { scope.run = nil }
            }
            // (The terminal's own opened run is left to it.)
            if scope.run == nil, dashboardLink?.openRun == nil { runLibrary?.close() }
            model.now = live.now
            scope.settle(battles: model.battles.count)
            if saidHelloFor != scope.run {
                saidHelloFor = scope.run
                sent = sent.filter { $0.key == "remoteStatus" || $0.key == "catalog" }
                send(dashboardLine(model.dashHello(motion: false)))
            }
            if let library = runLibrary {
                model.runsKnown = library.known(shown: scope.run ?? homeRun, liveBattles: library.live == nil ? nil : live.battles)
            }
            model.withBattle(scope.battle) {
                sendChanged("status", dashboardLine(model.dashStatus(live: live, scope: scope.text)))
                sendChanged("panels", dashboardLine(model.dashPanels()))
                sendChanged("view", dashboardLine(model.dashView(show)))
                if show.detail >= 0, let detail = model.dashDetail(back: show.detail) { sendChanged("detail", dashboardLine(detail)) }
            }
        }
        if live.finished, dashboardLink == nil { finish() }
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
    return .refused(RemoteReply(id: id, state: "failed", message: "this build of the tool could not read the command's arguments: build the tool and the agent from the same checkout"))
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
