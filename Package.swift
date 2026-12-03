// swift-tools-version: 6.4
import PackageDescription

// TowerCollect: reads The Tower's Wave Info and STATS panels. Its live dashboard is a program of
// its own, in dashboard/ (Go).
//
// Build and run with `./capture …` (or `swift build -c release`, then
// `.build/release/towercollect …`). The package depends on nothing but the system.
let package = Package(
  name: "towercollect",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(
      name: "towercollect",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    // `swift test`. The re-read test needs a folder of saved screenshots: see ReReadTests.swift.
    .testTarget(
      name: "TowerCollectTests",
      dependencies: ["towercollect"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
