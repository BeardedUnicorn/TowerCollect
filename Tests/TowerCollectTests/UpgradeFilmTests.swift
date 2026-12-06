import Foundation
import Testing
@testable import towercollect

/// The upgrade list's map, from a film's frames: where each card stands, and how far to drag for one.
@Suite struct UpgradeFilmTests {
    /// Cards two to a row, rows 0.105 apart from 0.70 down at the list's top, the list moved
    /// `offset` up, each frame showing what stands between 0.67 and 0.96 down.
    private func frame(_ offset: Double, cards: Int = 16) -> [(index: Int, down: Double)] {
        (0..<cards).compactMap { index in
            let down = 0.70 + Double(index / 2) * 0.105 - offset
            return down >= 0.67 && down <= 0.96 ? (index, down) : nil
        }
    }

    @Test func aFilmSaysWhereEveryCardStands() throws {
        let map = try #require(UpgradeListMap.from([0, 0.1, 0.2, 0.3, 0.4, 0.5].map { frame($0) }, tab: .attack))
        #expect(map.places.count == 16)
        for index in 0..<16 { #expect(abs((map.places[index] ?? 0) - (0.70 + Double(index / 2) * 0.105)) < 1e-9) }
        // Scrolled 0.3 up: card 12 (row 6, at 1.33 from the top) is 0.23 short of 0.80.
        let showing = frame(0.3)
        #expect(abs((map.offset(showing: showing) ?? 0) - 0.3) < 1e-9)
        #expect(abs((map.distance(to: 12, showing: showing, at: 0.80) ?? 0) - 0.23) < 1e-9)
        // Back up the list: negative.
        #expect((map.distance(to: 0, showing: showing, at: 0.80) ?? 0) < 0)
    }

    @Test func aCardTheFilmDidNotSeeIsNotGuessed() throws {
        // A locked stat shows no card: its place is not in the map, and the search finds it.
        let frames = [0, 0.1, 0.2].map { frame($0).filter { $0.index != 3 } }
        let map = try #require(UpgradeListMap.from(frames, tab: .defense))
        #expect(map.places[3] == nil)
        #expect(map.distance(to: 3, showing: frame(0), at: 0.80) == nil)
        // Nor can a look that shows no card the map has be placed.
        #expect(map.offset(showing: []) == nil)
    }

    @Test func framesTooFarApartMakeNoMap() {
        // Moved 0.4 between frames: no card in both.
        #expect(UpgradeListMap.from([frame(0), frame(0.4)], tab: .utility) == nil)
        #expect(UpgradeListMap.from([], tab: .utility) == nil)
    }

    @Test func theWayOfFindingIsAskedForByTheEnvironment() {
        #expect(UpgradeFinding(rawValue: "search") == .search && UpgradeFinding(rawValue: "film") == .film)
        // The list filmed a fifth of the window a press at the most, at its left edge.
        #expect(upgradeFilmKind.longest == 0.2 && upgradeFilmKind.across == listDragAcross)
    }
}
