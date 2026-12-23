import CoreGraphics
import CoreVideo
import Foundation
import Testing
@testable import towercollect

/// What the process is charged for, in megabytes: the figure Activity Monitor gives.
private func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return Double(info.phys_footprint) / 1_048_576
}

/// A frame as the window's stream lends one, the size of the game's window.
private func frame(filledWith byte: UInt8, width: Int = 1284, height: Int = 1902) throws -> CVPixelBuffer {
    var made: CVPixelBuffer? = nil
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
    let buffer = try #require(made)
    try fill(buffer, with: byte)
    return buffer
}

private func fill(_ buffer: CVPixelBuffer, with byte: UInt8) throws {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    memset(try #require(CVPixelBufferGetBaseAddress(buffer)), Int32(byte), CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
}

/// The tool holds whole pictures of the game, ten megabytes each, thirty to a film. On 2026-12-23 some eighty
/// that nothing used any more were still charged to it, 750 MB, on a Mac short of memory.
@Suite(.serialized) struct PictureMemoryTests {
    @Test func aPictureIsACopyOfItsFrameAndOutlivesIt() throws {
        let buffer = try frame(filledWith: 40, width: 64, height: 8)
        let picture = try #require(pictureCopied(from: buffer))
        try fill(buffer, with: 200)
        #expect((picture.width, picture.height) == (64, 8))
        let bytes = try #require(picture.dataProvider?.data as Data?)
        #expect(bytes.count == picture.bytesPerRow * 8)
        #expect(bytes.allSatisfy { $0 == 40 })
    }

    @Test func picturesLetGoAreGivenBackToTheSystemAtOnce() throws {
        let buffer = try frame(filledWith: 90)
        var held: [CGImage]? = (0..<20).compactMap { _ in pictureCopied(from: buffer) }
        #expect(held?.count == 20)
        let with = footprint()
        held = nil
        // (190 MB of them. The other suites run beside this one, and take and give a little meanwhile.)
        #expect(with - footprint() > 130)
    }

    @Test func aPreparedPictureLeavesNothingHoldingTheOneItWasMadeFrom() {
        // No pool but this one, as the set-up had none: each picture goes with its last user all the same.
        // (Without the pool in `Shot.prepared` Core Image held all twelve until the end of this one.)
        autoreleasepool {
            let given = Counter()
            for _ in 0..<12 {
                guard let picture = given.picture(width: 320, height: 200) else { continue }
                #expect(Shot(picture).prepared(preparations[0]).width == 320)
            }
            #expect(given.made == 12)
            #expect(given.back == 12)
        }
    }
}

/// Pictures that say when their bytes are given back.
private final class Counter {
    private(set) var made = 0
    private(set) var back = 0

    func picture(width: Int, height: Int) -> CGImage? {
        let size = width * height * 4
        let pixels = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        memset(pixels, 90, size)
        guard let provider = CGDataProvider(dataInfo: Unmanaged.passUnretained(self).toOpaque(), data: pixels, size: size, releaseData: { info, data, _ in
            Unmanaged<Counter>.fromOpaque(info!).takeUnretainedValue().back += 1
            UnsafeMutableRawPointer(mutating: data).deallocate()
        }) else { return nil }
        made += 1
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
