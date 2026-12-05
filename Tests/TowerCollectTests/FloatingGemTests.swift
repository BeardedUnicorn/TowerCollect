// The floating gem told from a Boss. Every tap at a "gem" that missed in the runs of 2026-12-04 and
// 05 (8 of 21) was on a Boss wave: a Boss walking in through the gem's orbit, with a beam across
// its middle, passed for the gem. The fixtures are 240-pixel squares cut from kept pictures of a
// window 1284 × 1902, each named with where it was cut from; each is put back at that place on a
// dark window of that size, so that the finder's geometry (the tower's place, the orbit) holds.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/floating-gem")

/// A fixture back at its place on a dark window 1284 × 1902.
private func window(with file: String) -> Pixels? {
    guard let crop = loadImage(fixtures.appendingPathComponent(file).path),
          let m = firstMatch(#"-at-(\d+)-(\d+)\.png$"#, in: file), let x = Int(m[1]), let y = Int(m[2]),
          let context = CGContext(data: nil, width: 1284, height: 1902, bitsPerComponent: 8, bytesPerRow: 1284 * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.setFillColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1284, height: 1902))
    // The context counts up from the bottom; the place was cut down from the top.
    context.draw(crop, in: CGRect(x: x, y: 1902 - y - crop.height, width: crop.width, height: crop.height))
    return context.makeImage().flatMap { Pixels($0) }
}

private func files(_ kind: String) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: fixtures.path)) ?? []).filter { $0.hasPrefix(kind + "-") && $0.hasSuffix(".png") }.sorted()
}

@Suite struct GemOrBossTests {
    @Test func theGemIsFound() throws {
        let gems = files("gem")
        #expect(gems.count == 5)
        for file in gems {
            let pixels = try #require(window(with: file))
            let found = findFloatingGem(pixels)
            #expect(found != nil, "\(file)")
        }
    }

    // A Boss's thick magenta double frame glows over 1,600 pixels; the gem's thin white frame 370
    // to 680. With a beam across its middle the Boss passed the gem's other tests.
    @Test func aBossIsNotTakenForTheGem() throws {
        let bosses = files("boss")
        #expect(bosses.count == 4)
        for file in bosses {
            let pixels = try #require(window(with: file))
            #expect(findFloatingGem(pixels) == nil, "\(file): \(findFloatingGem(pixels).map { "found, \($0.glow) glow" } ?? "")")
        }
    }
}
