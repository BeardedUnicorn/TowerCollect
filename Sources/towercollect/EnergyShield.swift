import Foundation

// Whether the Energy Shield card has a charge ready, off the battle screen.
//
// The card's shield takes one hit whole, whatever its size, and then charges again for minutes of the
// game (SDK and wiki, "Energy Shield"). While a charge is ready no one hit can end the tower, and until
// 2026-12-26 nothing here knew of it: of the 16 kept taps made because one hit would, two were made with
// a charge in hand, both on Tier 15 on 2026-12-24 (Demon Mode at wave 33, out/2026-12-24T19-24-30, and
// Nuke at wave 43, out/2026-12-24T19-42-47).
//
// The battle screen shows it at the top left, under the gems: a shield, and an upright bar beside it.
// The bar fills in blue (15, 162, 212 as `Pixels` has it) while it charges, and turns pale (208, 243, 255)
// once it is ready: a bar that looks full may still be blue. A card preset without the card has neither.
//
// A bar that something hides, or that is not made out, is not ready: the tap is then made as it was
// before this was looked at.

enum ShieldState: String, Sendable, Equatable {
    case ready, recharging
}

/// Where the bar stands, as fractions of the window from its top left.
private let shieldBar = (across: [0.0785, 0.081, 0.0835], top: 0.1745, bottom: 0.1985)

/// The Energy Shield's bar in a picture of the battle screen; nil where none is seen (no such card in
/// the preset, or a charge only just spent, with nothing in the bar yet).
func energyShield(_ pixels: Pixels) -> ShieldState? {
    var pale = 0, blue = 0, seen = 0, foot = 0
    let rows = 16
    for row in 0..<rows {
        let y = Int((shieldBar.top + (shieldBar.bottom - shieldBar.top) * Double(row) / Double(rows - 1)) * Double(pixels.height))
        for fx in shieldBar.across {
            let x = Int(fx * Double(pixels.width))
            guard x < pixels.width, y < pixels.height else { return nil }
            let i = (y * pixels.width + x) * 4
            let r = Int(pixels.data[i]), g = Int(pixels.data[i + 1]), b = Int(pixels.data[i + 2])
            seen += 1
            if r > 185, g > 220, b > 235 { pale += 1 }
            // (A picture kept is in the screen's own colours, where that blue is 74, 160, 207: red is given room for both.)
            if r <= 105, (130...190).contains(g), (175...235).contains(b) {
                blue += 1
                if row >= rows - 3 { foot += 1 }
            }
        }
    }
    if pale * 10 >= seen * 9 { return .ready }
    // It fills from its foot up, so blue at the foot is the least there is of it.
    return foot >= 5 && blue >= foot ? .recharging : nil
}

/// Says once for each charge that a tap waits for it: nothing in a run would otherwise show what the rule did.
struct ShieldHold: Sendable {
    private(set) var holding = false

    /// What a look came to. True the first time a tap is held for the charge there is.
    mutating func noted(held: Bool, shield: ShieldState?) -> Bool {
        if held, !holding { holding = true; return true }
        if shield == .recharging { holding = false }
        return false
    }
}

/// A tap held because the Energy Shield would take the hit: the event, and a line.
func tellShieldHold(_ what: String, health: HealthRead?) {
    let wave = driver.waveNow
    var fields: [String: Any] = ["tap": what]
    if let wave = wave { fields["wave"] = wave }
    if let health = health { fields["health"] = "\(health.current) / \(health.max)" }
    // Whether the charge is kept for a fatal hit (the Vault's Energy Shield Restriction): without it
    // a small hit can spend it before the one the tap was held for.
    if let saves = driver.lifeSaves { fields["restricted"] = saves.shieldOnlyFatal }
    recordEvent("shieldHold", fields)
    print(timePrefix(stamp()) + paint("🛡️ One hit would end the tower at wave \(wave.map(String.init) ?? "?"), and the Energy Shield is ready to take it: \(what) waits until that charge is spent.", .bold, .magenta))
}
