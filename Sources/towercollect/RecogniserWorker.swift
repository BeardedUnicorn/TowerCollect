// Text recognition in a process of its own, which the tool can end and replace.
//
// The system's recogniser can hang, or lose its compiled model, and once it has it stays so for
// the life of the process it is in (`RecogniserOutage`). In the tool's own process that meant
// ending the run for `./capture` to start it again: a new folder, the set-up made again, and a
// median 95 seconds without a row (sixteen times from 2026-12-07 to -13). Here the one call to the
// recogniser (`visionWords`) is made by a worker: this same program started with
// --recogniser-worker, which reads a picture and what is asked of it on its standard input and
// answers the words on its standard output. A request that is not answered in twelve seconds ends
// the worker, and the next request starts another. The run goes on in the same process and the
// same folder.
//
// It is not known whether a new worker reads during the kind of outage a whole new process did
// not cure (2026-12-10, -13). When it does not, its requests fail as they did in-process, and the
// run ends for `./capture` as before: nothing is lost by trying.
//
// On only with TOWER_RECOGNISER_WORKER=1, until a live run's timings.json shows it no slower: a
// picture is ten megabytes sent down a pipe for each request.
//
// The line: a request is a 4-byte length (big-endian), that many bytes of JSON (`WorkerAsk`),
// and then the picture's bytes as the header says. An answer is a 4-byte length and JSON
// (`WorkerAnswer`). The picture goes as its own bytes in its own layout and colour space, so the
// worker reads the very picture the tool had.

import CoreGraphics
import Foundation
import Vision

struct WorkerAsk: Codable {
    var width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int
    var bitmapInfo: UInt32
    /// The colour space, by its name where it has one, else as its ICC data.
    var colourSpace: String? = nil
    var icc: Data? = nil
    /// The region asked for (x, y, width, height), or none for the whole picture.
    var region: [Double]? = nil
    /// 0 accurate, 1 fast (Vision's own numbers).
    var level: Int
    var onCPU: Bool
    /// How many bytes of picture follow.
    var bytes: Int
}

struct WorkerWord: Codable { var t: String, x: Double, y: Double, w: Double, h: Double, c: Float }
struct WorkerAnswer: Codable {
    var words: [WorkerWord] = []
    /// Why the request failed, where it did.
    var error: String? = nil
}

struct WorkerFailed: Error, LocalizedError {
    var why: String
    /// The worker is gone: it did not answer and was ended, or went by itself. The next request starts
    /// another; the same one is not asked again in its turn (`Recogniser.words`).
    var gone = false
    var errorDescription: String? { why }
}

private func frame(_ data: Data) -> Data {
    var length = UInt32(data.count).bigEndian
    return Data(bytes: &length, count: 4) + data
}

/// Reads exactly `count` bytes, or nil at the end of the stream.
private func readExactly(_ descriptor: Int32, _ count: Int) -> Data? {
    var data = Data(count: count), got = 0
    while got < count {
        let n = data.withUnsafeMutableBytes { read(descriptor, $0.baseAddress! + got, count - got) }
        if n <= 0 { return nil }
        got += n
    }
    return data
}

private func readFrame(_ descriptor: Int32) -> Data? {
    guard let head = readExactly(descriptor, 4) else { return nil }
    let length = head.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(as: UInt32.self)) }
    return length == 0 ? Data() : readExactly(descriptor, Int(length))
}

private func writeAll(_ descriptor: Int32, _ data: Data) -> Bool {
    var sent = 0
    while sent < data.count {
        let n = data.withUnsafeBytes { write(descriptor, $0.baseAddress! + sent, data.count - sent) }
        if n <= 0 { return false }
        sent += n
    }
    return true
}

/// A picture as the worker is sent it, or nil where its bytes cannot be had.
func workerAsk(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel, onCPU: Bool) -> (ask: WorkerAsk, pixels: Data)? {
    guard let pixels = image.dataProvider?.data as Data? else { return nil }
    var ask = WorkerAsk(width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent, bitsPerPixel: image.bitsPerPixel,
                        bytesPerRow: image.bytesPerRow, bitmapInfo: image.bitmapInfo.rawValue, level: level == .fast ? 1 : 0, onCPU: onCPU, bytes: pixels.count)
    if let name = image.colorSpace?.name { ask.colourSpace = name as String } else { ask.icc = image.colorSpace?.copyICCData() as Data? }
    if let region = region { ask.region = [region.minX, region.minY, region.width, region.height].map { Double($0) } }
    return (ask, pixels)
}

/// The picture a request describes, made again from its bytes.
func workerImage(_ ask: WorkerAsk, pixels: Data) -> CGImage? {
    let space = ask.colourSpace.flatMap { CGColorSpace(name: $0 as CFString) } ?? ask.icc.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? CGColorSpaceCreateDeviceRGB()
    guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
    return CGImage(width: ask.width, height: ask.height, bitsPerComponent: ask.bitsPerComponent, bitsPerPixel: ask.bitsPerPixel, bytesPerRow: ask.bytesPerRow,
                   space: space, bitmapInfo: CGBitmapInfo(rawValue: ask.bitmapInfo), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

/// --recogniser-worker: answers requests from standard input until it ends. Never returns.
func runRecogniserWorker() -> Never {
    // A name, and so a compiled model, of its own: neither a one-off process nor the tool that
    // started it can spoil it, nor it theirs (`liveProcessName`).
    ProcessInfo.processInfo.processName = "towercollect-reader"
    setprogname(strdup("towercollect-reader"))
    signal(SIGPIPE, SIG_IGN)
    while let head = readFrame(STDIN_FILENO) {
        var answer = WorkerAnswer()
        if let ask = try? JSONDecoder().decode(WorkerAsk.self, from: head), let pixels = readExactly(STDIN_FILENO, ask.bytes), let image = workerImage(ask, pixels: pixels) {
            let region = ask.region.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil }
            do {
                answer.words = try visionWords(image, region: region, level: ask.level == 1 ? .fast : .accurate, onCPU: ask.onCPU).map {
                    WorkerWord(t: $0.text, x: Double($0.box.minX), y: Double($0.box.minY), w: Double($0.box.width), h: Double($0.box.height), c: $0.confidence)
                }
            } catch {
                answer.error = (error as NSError).localizedDescription
            }
        } else {
            answer.error = "the request could not be read"
        }
        guard let data = try? JSONEncoder().encode(answer), writeAll(STDOUT_FILENO, frame(data)) else { break }
    }
    exit(0)
}

/// The worker, as the tool keeps one: started when first asked, ended when it does not answer.
final class RecogniserWorker: @unchecked Sendable {
    private let lock = NSLock()
    private let program: String
    private let arguments: [String]
    /// How long a request is given. Under the gate's own fifteen seconds, so that a worker that
    /// hangs is ended before the gate takes the recogniser to be stuck for good.
    let patience: TimeInterval
    private var process: Process? = nil
    private var toWorker: FileHandle? = nil
    private var fromWorker: FileHandle? = nil
    /// How many workers have been started, and how many were ended for not answering.
    private(set) var started = 0
    private(set) var ended = 0

    init(program: String, arguments: [String] = ["--recogniser-worker"], patience: TimeInterval = 12) {
        (self.program, self.arguments, self.patience) = (program, arguments, patience)
    }

    private func start() throws {
        // A worker that has gone must not take the tool with it when it is written to: the write
        // fails, and is taken for the worker's going.
        signal(SIGPIPE, SIG_IGN)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        (self.process, toWorker, fromWorker) = (process, input.fileHandleForWriting, output.fileHandleForReading)
        started += 1
    }

    /// Ends the worker there is: the next request starts another.
    private func end() {
        if let process = process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        try? toWorker?.close()
        try? fromWorker?.close()
        (process, toWorker, fromWorker) = (nil, nil, nil)
    }

    /// The words of a picture, by the worker. Throws when the worker cannot be started, says the
    /// request failed, or does not answer in time (it is then ended).
    func words(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel, onCPU: Bool) throws -> [Word] {
        lock.lock()
        defer { lock.unlock() }
        guard let (ask, pixels) = workerAsk(image, region: region, level: level, onCPU: onCPU) else { throw WorkerFailed(why: "the picture's bytes could not be had for the reading process") }
        if process?.isRunning != true {
            end()
            do { try start() } catch { throw WorkerFailed(why: "the reading process could not be started (\(error.localizedDescription))") }
        }
        guard let to = toWorker?.fileDescriptor, let from = fromWorker?.fileDescriptor, let head = try? JSONEncoder().encode(ask) else { throw WorkerFailed(why: "the reading process has no line") }
        // Asked and answered on another thread, so that this one can stop waiting.
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var answer: Data? = nil
        Thread.detachNewThread {
            if writeAll(to, frame(head)), writeAll(to, pixels) { answer = readFrame(from) }
            done.signal()
        }
        guard done.wait(timeout: .now() + patience) == .success else {
            // Ended first, which closes its line: the thread above then comes back by itself.
            end()
            ended += 1
            throw WorkerFailed(why: String(format: "the reading process did not answer for %.0f s: it was ended, and another is started for the next request", patience), gone: true)
        }
        guard let data = answer, let said = try? JSONDecoder().decode(WorkerAnswer.self, from: data) else {
            end()
            ended += 1
            throw WorkerFailed(why: "the reading process went away as it was asked: another is started for the next request", gone: true)
        }
        if let why = said.error { throw WorkerFailed(why: why) }
        return said.words.map { Word(text: $0.t, box: CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h), confidence: $0.c) }
    }

    /// Ends the worker for good, as the program ends.
    func stop() {
        lock.lock()
        end()
        lock.unlock()
    }
}

/// The worker the tool reads by under TOWER_RECOGNISER_WORKER=1: this same program.
let recogniserWorker: RecogniserWorker? = {
    guard environment["TOWER_RECOGNISER_WORKER"] != nil, let program = Bundle.main.executablePath, program.hasSuffix("towercollect") else { return nil }
    return RecogniserWorker(program: program)
}()

/// One request to the recogniser: by the worker where there is one, else in this process.
func recogniserWords(_ image: CGImage, region: CGRect?, level: VNRequestTextRecognitionLevel, onCPU: Bool) throws -> [Word] {
    guard let worker = recogniserWorker else { return try visionWords(image, region: region, level: level, onCPU: onCPU) }
    return try worker.words(image, region: region, level: level, onCPU: onCPU)
}
