// Finding the floating gem on the battle screen by its pixels.

import CoreGraphics
import Foundation

// MARK: - The floating gem
//
// As it was screenshotted on 2026-12-01 (out/…21-06-08/watch and a --gems look): a square frame
// drawn in white with a purple glow, a white gem drawn inside it, turning as it goes round the
// tower. Its side is about 62 pixels in a window 1284 wide, and in three pictures from two
// battles its middle was 166 to 171 pixels from the tower's: it circles at one distance. It was
// there in pictures more than a minute apart, so it waits to be tapped.
//
// It is found by the glow: purple pixels joined into one piece of the right size, about as wide
// as tall, on that circle, hollow in the middle, with white inside (the gem). Enemies and their
// shots are purple too, but small, or filled, or not on the circle. A wrong find costs one tap
// on the battlefield, which does nothing; the gem counter says whether a tap took a gem.
//
// The Boss is the one enemy that passed: a square frame of the gem's size, drawn in a thick
// magenta with frames inside it, which walks in through the gem's circle, and with a beam across
// its middle has white inside it too. Every tap at a "gem" that missed in the runs of 2026-12-04
// and 05 (8 of 21) was on a Boss wave, and every one that took a gem was not. Its outer frame is
// told by how much glows: the gem's thin frame 369 to 672 pixels in a window 1284 wide, the
// Boss's 1,671 to 2,482 (`gemGlowAtMost`). Its inner frames glow no more than the gem (531 to
// 868), and are told by standing inside the outer one, at its middle.

struct GemBlock: Sendable, Equatable {
    /// The middle of the block: across, and down from the top, as fractions of the window.
    var x: Double
    var y: Double
    /// How many pixels of glow it was found by.
    var glow: Int
}

/// Where the tower stands and how far out the gem circles, as fractions of the window's width
/// (the height is not used: the battle is laid out from the top by the width).
let towerPlace = (x: 0.5, y: 0.409)
let gemOrbit = 0.10...0.165
/// The least and the most glow the gem's frame has, in a window 1284 pixels wide (both go with the
/// area: the square of the width). Over the most, the frame is a Boss's (see above).
let gemGlowAtLeast = 150.0
let gemGlowAtMost = 1100.0

/// The glow's purple: red and blue well above green. (Measured: 8c249e, ab10b7, 772f8e, 703287.)
@inline(__always) private func isGlow(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool {
    r >= 95 && b >= 120 && Int(g) * 2 < Int(r) && Int(g) * 9 < Int(b) * 4
}

func findFloatingGem(_ pixels: Pixels) -> GemBlock? {
    let width = Double(pixels.width)
    let cx = towerPlace.x * width, cy = towerPlace.y * width, reach = (gemOrbit.upperBound + 0.05) * width
    let x0 = max(0, Int(cx - reach)), x1 = min(pixels.width, Int(cx + reach)), y0 = max(0, Int(cy - reach)), y1 = min(pixels.height, Int(cy + reach))
    guard x1 > x0, y1 > y0 else { return nil }
    let w = x1 - x0, h = y1 - y0
    var glow = [Bool](repeating: false, count: w * h)
    pixels.data.withUnsafeBufferPointer { data in
        for y in 0..<h {
            var i = ((y + y0) * pixels.width + x0) * 4
            for x in 0..<w {
                if isGlow(data[i], data[i + 1], data[i + 2]) { glow[y * w + x] = true }
                i += 4
            }
        }
    }
    // Pieces of glow, joined across gaps of a pixel or two (the frame's line is thin).
    var seen = [Bool](repeating: false, count: w * h)
    var found: [(block: GemBlock, x: Double, y: Double)] = []
    /// Bosses' outer frames, in the searched part's pixels: what stands inside one is the Boss's.
    var bosses: [CGRect] = []
    var stack: [Int] = []
    let least = 0.045 * width, most = 0.085 * width
    let area = (width / 1284) * (width / 1284)
    for start in 0..<(w * h) where glow[start] && !seen[start] {
        var members: [Int] = []
        seen[start] = true
        stack.append(start)
        var minX = w, maxX = 0, minY = h, maxY = 0
        while let at = stack.popLast() {
            members.append(at)
            let x = at % w, y = at / w
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            for dy in -2...2 { for dx in -2...2 {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                let next = ny * w + nx
                if glow[next], !seen[next] { seen[next] = true; stack.append(next) }
            } }
        }
        let wide = Double(maxX - minX + 1), tall = Double(maxY - minY + 1)
        let square = wide / tall > 0.75 && wide / tall < 1.33
        // A Boss's outer frame: of the gem's size or more, glowing more than the gem ever does.
        if Double(members.count) > gemGlowAtMost * area {
            if square, wide >= least, tall >= least { bosses.append(CGRect(x: Double(minX), y: Double(minY), width: wide, height: tall)) }
            continue
        }
        guard Double(members.count) >= gemGlowAtLeast * area, wide >= least, wide <= most, tall >= least, tall <= most, square else { continue }
        // A Boss: its thick frame glows far more than the gem's.
        guard Double(members.count) <= gemGlowAtMost * (width / 1284) * (width / 1284) else { continue }
        let mx = Double(minX + maxX) / 2, my = Double(minY + maxY) / 2
        let out = hypot(mx + Double(x0) - cx, my + Double(y0) - cy) / width
        guard gemOrbit.contains(out) else { continue }
        // Hollow: hardly any glow near the middle. And white there: the gem drawn inside.
        let inner = max(wide, tall) * 0.22
        let inside = members.filter { hypot(Double($0 % w) - mx, Double($0 / w) - my) < inner }.count
        guard inside * 12 < members.count else { continue }
        var white = 0
        let r = Int(inner)
        for y in max(0, Int(my) - r)...min(h - 1, Int(my) + r) { for x in max(0, Int(mx) - r)...min(w - 1, Int(mx) + r) {
            let i = ((y + y0) * pixels.width + x + x0) * 4
            if pixels.data[i] > 215, pixels.data[i + 1] > 215, pixels.data[i + 2] > 215 { white += 1 }
        } }
        guard white >= 20 else { continue }
        found.append((GemBlock(x: (mx + Double(x0)) / width, y: (my + Double(y0)) / Double(pixels.height), glow: members.count), mx, my))
    }
    // Not a frame inside a Boss's, and of those the one with the most glow.
    return found.filter { piece in !bosses.contains { $0.contains(CGPoint(x: piece.x, y: piece.y)) } }.max { $0.block.glow < $1.block.glow }?.block
}

/// --find-gem: says where the floating gem is in a picture, or in each picture of a folder.
func findGemIn(_ path: String) {
    var isFolder: ObjCBool = false
    FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
    let files = isFolder.boolValue
        ? ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".png") }.sorted().map { "\(path)/\($0)" } : [path]
    var found = 0
    for file in files {
        guard let image = loadImage(file), let pixels = Pixels(image) else { print("\(file)  could not be read"); continue }
        let began = Date()
        let block = findFloatingGem(pixels)
        if block != nil { found += 1 }
        print((file as NSString).lastPathComponent + "  " + (block.map { String(format: "gem at %.3f, %.3f (%d glow)", $0.x, $0.y, $0.glow) } ?? "no gem")
            + String(format: "  %.0f ms", Date().timeIntervalSince(began) * 1000))
    }
    print("\(found) of \(files.count) pictures show a gem.")
}
