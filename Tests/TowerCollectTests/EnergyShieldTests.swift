import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

/// The Energy Shield's bar at the top left of the battle screen. The pictures are of 2026-12-24, all but
/// the shield and its bar blacked out.
@Suite struct EnergyShieldTests {
    private func shield(_ name: String) throws -> ShieldState? {
        let image = try #require(loadImage(fixtures.appendingPathComponent("buttons/\(name).png").path))
        let pixels = try #require(Pixels(image))
        return energyShield(pixels)
    }

    // Tier 15, wave 43 (out/2026-12-24T19-42-47): Nuke was tapped with this charge in hand.
    @Test func aPaleBarIsAChargeReady() throws {
        #expect(try shield("shield-ready") == .ready)
    }

    // The same battle, 75 seconds before: full to the eye, and blue still.
    @Test func aFullBarThatIsStillBlueIsNotReady() throws {
        #expect(try shield("shield-almost") == .recharging)
    }

    // Tier 12, wave 590 (out/2026-12-24T13-33-14): a third of the way.
    @Test func aBarPartFilledIsCharging() throws {
        #expect(try shield("shield-charging") == .recharging)
    }

    // The Farm card preset has no Energy Shield: at the bar's place an enemy went by.
    @Test func aCardPresetWithoutTheCardHasNoBar() throws {
        #expect(try shield("shield-no-card") == nil)
    }

    /// A picture with the bar drawn: `fill` of it from its foot in `colour`, the battle's dark behind.
    private func drawn(_ colour: (Double, Double, Double), fill: Double, width: Int = 642, height: Int = 951) throws -> Pixels {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let (w, h) = (Double(width), Double(height))
        context.setFillColor(CGColor(red: 0.1, green: 0.12, blue: 0.15, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.setFillColor(CGColor(red: colour.0 / 255, green: colour.1 / 255, blue: colour.2 / 255, alpha: 1))
        // (A context counts its rows from the foot.)
        context.fill(CGRect(x: 0.0755 * w, y: (1 - 0.2003) * h, width: 0.0115 * w, height: (0.2003 - 0.1720) * h * fill))
        let image = try #require(context.makeImage())
        return try #require(Pixels(image))
    }

    // Half the size, as a window on another screen may be; and a bar half hidden is not ready.
    @Test func itGoesByColourAndByHowMuchOfTheBarThereIs() throws {
        #expect(energyShield(try drawn((208, 243, 255), fill: 1)) == .ready)
        #expect(energyShield(try drawn((208, 243, 255), fill: 0.6)) == nil)
        #expect(energyShield(try drawn((15, 162, 212), fill: 1)) == .recharging)
        #expect(energyShield(try drawn((15, 162, 212), fill: 0.3)) == .recharging)
        #expect(energyShield(try drawn((15, 162, 212), fill: 0)) == nil)
        // The same two as a picture in the screen's own colours has them.
        #expect(energyShield(try drawn((215, 242, 254), fill: 1)) == .ready)
        #expect(energyShield(try drawn((74, 160, 207), fill: 1)) == .recharging)
    }

    @Test func aHoldIsSaidOnceForEachCharge() {
        var hold = ShieldHold()
        func noted(_ held: Bool, _ shield: ShieldState?) -> Bool { hold.noted(held: held, shield: shield) }
        #expect(noted(false, .ready) == false)
        #expect(noted(true, .ready) == true)
        // The bar hidden for a frame is not another charge.
        #expect(noted(true, .ready) == false && noted(false, nil) == false && noted(true, .ready) == false)
        #expect(noted(false, .recharging) == false)
        #expect(noted(true, .ready) == true)
    }
}
