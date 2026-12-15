// Text recognition by a worker process (RecogniserWorker.swift): it reads what this process
// reads, and one that does not answer is ended and replaced.

import CoreGraphics
import Foundation
import Testing
import Vision
@testable import towercollect

/// The tool as built beside these tests (`swift build`), which is what a worker is; nil where it
/// has not been built.
private let builtTool: String? = {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return ["debug", "release"].map { root.appendingPathComponent(".build/\($0)/towercollect").path }.first { FileManager.default.isExecutableFile(atPath: $0) }
}()

@Suite struct RecogniserWorkerTests {
    @Test func aPictureGoesToTheWorkerAsItIs() throws {
        let image = try #require(loadImage("\(testFixtures)/tournament-stats.png"))
        let sent = try #require(workerAsk(image, region: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.25), level: .accurate, onCPU: true))
        #expect(sent.ask.width == image.width && sent.ask.height == image.height && sent.ask.bytes == sent.pixels.count && sent.ask.onCPU && sent.ask.level == 0)
        #expect(sent.ask.region == [0.1, 0.2, 0.5, 0.25])
        // Over the line and back: the same header, and a picture of the same bytes.
        let again = try JSONDecoder().decode(WorkerAsk.self, from: try JSONEncoder().encode(sent.ask))
        let made = try #require(workerImage(again, pixels: sent.pixels))
        #expect(made.width == image.width && made.height == image.height && made.bitsPerPixel == image.bitsPerPixel)
        #expect((made.dataProvider?.data as Data?) == sent.pixels)
    }

    @Test func theWorkerReadsWhatThisProcessReads() throws {
        guard let tool = builtTool else { return }
        let image = try #require(loadImage("\(testFixtures)/tournament-stats.png"))
        let worker = RecogniserWorker(program: tool, patience: 60)
        defer { worker.stop() }
        let here = try visionWords(image, region: nil, level: .accurate, onCPU: true)
        let there = try worker.words(image, region: nil, level: .accurate, onCPU: true)
        #expect(!here.isEmpty && here.map(\.text) == there.map(\.text))
        #expect(zip(here, there).allSatisfy { abs($0.box.midX - $1.box.midX) < 1e-6 && abs($0.box.midY - $1.box.midY) < 1e-6 && $0.confidence == $1.confidence })
        #expect(there.contains { $0.text == "TOURNAMENT STATS" })
        // A region, and a second request of the same worker.
        let region = CGRect(x: 0.15, y: 0.6, width: 0.7, height: 0.25)
        #expect(try worker.words(image, region: region, level: .accurate, onCPU: true).map(\.text) == (try visionWords(image, region: region, level: .accurate, onCPU: true)).map(\.text))
        #expect(worker.started == 1 && worker.ended == 0)
    }

    @Test func aWorkerThatDoesNotAnswerIsEndedAndAnotherStarted() throws {
        let image = try #require(loadImage("\(testFixtures)/tournament-stats.png"))
        // A program that takes what it is sent and says nothing.
        let silent = RecogniserWorker(program: "/bin/cat", arguments: ["/dev/null", "-"], patience: 0.5)
        defer { silent.stop() }
        let before = Date()
        #expect(throws: WorkerFailed.self) { _ = try silent.words(image, region: nil, level: .fast, onCPU: true) }
        #expect(Date().timeIntervalSince(before) < 5 && silent.started == 1 && silent.ended == 1)
        // The next request starts another.
        #expect(throws: WorkerFailed.self) { _ = try silent.words(image, region: nil, level: .fast, onCPU: true) }
        #expect(silent.started == 2 && silent.ended == 2)
        // One that cannot be started at all says so, and one that goes away is ended too.
        #expect(throws: WorkerFailed.self) { _ = try RecogniserWorker(program: "/nowhere/towercollect").words(image, region: nil, level: .fast, onCPU: true) }
        let gone = RecogniserWorker(program: "/usr/bin/true", arguments: [], patience: 5)
        #expect(throws: WorkerFailed.self) { _ = try gone.words(image, region: nil, level: .fast, onCPU: true) }
    }
}
