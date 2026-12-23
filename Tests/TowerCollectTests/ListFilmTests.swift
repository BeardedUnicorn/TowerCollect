import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import towercollect

/// The film's own pieces, for any list: presses, frame spacing, overlap, coverage and stitching.
@Suite struct ListFilmTests {
    @Test func aStopEndsAPressWhereItIs() {
        let presses = FilmCover.presses(distance: 4.6, speed: 2.5, longest: 1.2, stops: [(name: "Total Enemies", at: 3.1)])
        // 3.1 to the stop in three presses, 1.5 after it in two.
        #expect(presses.count == 5)
        #expect(abs(presses.map(\.distance).reduce(0, +) - 4.6) < 1e-9)
        #expect(presses.allSatisfy { $0.distance <= 1.2 + 1e-9 })
        #expect(presses.map(\.stop) == [nil, nil, "Total Enemies", nil, nil])
        #expect(abs(presses.prefix(3).map(\.distance).reduce(0, +) - 3.1) < 1e-9)
        // A stop at the start, at the end or past it is no stop.
        #expect(FilmCover.presses(distance: 1, speed: 2.5, longest: 1.2, stops: [(name: "a", at: 0), (name: "b", at: 1), (name: "c", at: 2)]).allSatisfy { $0.stop == nil })
        #expect(FilmCover.presses(distance: 0, speed: 2.5, longest: 1.2).isEmpty)
    }

    @Test func framesAreKeptSoFarApartOnTheList() {
        // 0.55 of a view of 0.66 at 2.5 heights a second.
        #expect(abs(FilmCover.frameEvery(spacing: 0.55, view: 0.66, speed: 2.5) - 0.1452) < 1e-9)
        // Never closer than the stream sends them.
        #expect(FilmCover.frameEvery(spacing: 0.01, view: 0.1, speed: 9) == 1.0 / 30)
    }

    /// Frames of a list of `count` anchors 0.05 apart, `apart` of the height between frames, each
    /// showing what falls between 0.2 and 0.8 down.
    private func frames(count: Int, apart: Double, view: ClosedRange<Double> = 0.2...0.8) -> [[String: Double]] {
        let length = Double(count) * 0.05
        var made: [[String: Double]] = []
        var offset = 0.0
        while true {
            var frame: [String: Double] = [:]
            for index in 0..<count {
                let y = 0.2 + Double(index) * 0.05 - offset
                if view.contains(y) { frame["row \(index)"] = y }
            }
            made.append(frame)
            if offset >= length - 0.6 { break }
            offset = min(offset + apart, length - 0.6)
        }
        return made
    }

    @Test func framesThatOverlapCoverAList() {
        let film = frames(count: 40, apart: 0.33)
        #expect(FilmCover.gap(film, minShared: 3, endSeen: true) == nil)
        // Without the list's own word on its end, two frames alike at the end say it.
        #expect(FilmCover.gap(film + [film[film.count - 1]], minShared: 3, endSeen: nil) == nil)
        #expect(FilmCover.gap(film, minShared: 3, endSeen: false) == "the last frame is not at the list's end")
    }

    @Test func framesTooFarApartDoNot() throws {
        let gap = try #require(FilmCover.gap(frames(count: 40, apart: 0.7), minShared: 3, endSeen: true))
        #expect(gap.hasPrefix("nothing in common"))
        #expect(FilmCover.gap([], minShared: 3, endSeen: true) == "0 frames")
        let moved = try #require(FilmCover.shift(from: ["a": 0.5, "b": 0.6, "c": 0.7], to: ["a": 0.3, "b": 0.4, "c": 0.5, "d": 0.6], minShared: 3))
        #expect(abs(moved + 0.2) < 1e-9)
        #expect(FilmCover.shift(from: ["a": 0.5, "b": 0.6], to: ["a": 0.3, "b": 0.4], minShared: 3) == nil)
    }

    @Test func rowsAreStitchedInTheListsOrderOnce() {
        // A moving frame's first and last rows are cut by the list's edges: left to the others.
        let stitched = FilmCover.stitch([
            (rows: ["a", "b", "c", "d"], moving: false),
            (rows: ["c-cut", "c", "d", "e", "f-cut"], moving: true),
            (rows: ["e", "f", "g"], moving: false),
        ], key: { $0 })
        #expect(stitched == ["a", "b", "c", "d", "e", "f", "g"])
        // The one held stands unless told; `better` can take the newer.
        let kept = FilmCover.stitch([(rows: [("a", 1)], moving: false), (rows: [("a", 2)], moving: false)], key: { $0.0 })
        #expect(kept.map(\.1) == [1])
        let newer = FilmCover.stitch([(rows: [("a", 1)], moving: false), (rows: [("a", 2)], moving: false)], key: { $0.0 }, better: { _, new in new })
        #expect(newer.map(\.1) == [2])
        // A moving frame with two rows or fewer keeps them.
        #expect(FilmCover.stitch([(rows: ["x", "y"], moving: true)], key: { $0 }) == ["x", "y"])
    }

    @Test func aFrameReaderGivesItsFramesInTheOrderTaken() {
        let reader = FilmFrameReader<Int>("test frames") { image, known in (known ?? [], image.width) }
        let images = (1...5).compactMap { width -> CGImage? in
            CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        for (index, image) in images.enumerated() { reader.add(image, tag: index == 0 ? "top" : nil) }
        let all = reader.all()
        #expect(all.map(\.read) == [1, 2, 3, 4, 5])
        #expect(all.map(\.moving) == [false, true, true, true, true])
        // Pictures are let go once read unless kept.
        #expect(all.allSatisfy { $0.image == nil })
    }

    @Test func noMoreFramesAreReadAtOnceThanAsked() {
        let busy = Mutex((now: 0, most: 0))
        let reader = FilmFrameReader<Int>("test frames", atOnce: 2) { image, _ in
            busy.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
            Thread.sleep(forTimeInterval: 0.01)
            busy.withLock { $0.now -= 1 }
            return ([], image.width)
        }
        for width in 1...12 { if let image = blank(width) { reader.add(image) } }
        #expect(reader.all().map(\.read) == Array(1...12))
        #expect(busy.withLock { $0.most } <= 2)
    }

    @Test func aFilmMadeForItsStopsAloneReadsNoFrame() {
        let reader = FilmFrameReader<Int>("test frames", unread: true) { image, _ in
            Issue.record("a frame was read")
            return ([], image.width)
        }
        if let image = blank(3) { reader.add(image, tag: "top") }
        #expect(reader.given == 0)
        #expect(reader.all().isEmpty)
    }

    @Test func aFilmsFramesAreLeftUnreadOnlyWithThreeFilmsWaiting() {
        #expect([0, 1, 2, 3, 4].map(SweepFinisher.full(waiting:)) == [false, false, false, true, true])
    }

    private func blank(_ width: Int) -> CGImage? {
        CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
}
