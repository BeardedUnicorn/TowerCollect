// swift-tools-version: 6.4
import PackageDescription

// The Wave Info panel capture tool, with its live dashboard.
//
// Build and run with `./capture …` (or `swift build -c release`, then
// `.build/release/tower-panel-capture …`). The first build fetches SwiftTUI and its chart,
// transition and effect libraries.
let package = Package(
  name: "tower-panel-capture",
  platforms: [.macOS(.v15)],
  dependencies: [
    .package(url: "https://github.com/SwiftTUI/swift-tui.git", .upToNextMajor(from: "0.26.0")),
    .package(url: "https://github.com/SwiftTUI/swift-tui-charts.git", .upToNextMajor(from: "0.23.0")),
    // The dashboard's motion. Both are young (0.1), so they are held to their minor version.
    .package(url: "https://github.com/SwiftTUI/swift-tui-transitions.git", .upToNextMinor(from: "0.1.0")),
    .package(url: "https://github.com/SwiftTUI/swift-tui-effects.git", .upToNextMinor(from: "0.1.0")),
  ],
  targets: [
    .executableTarget(
      name: "tower-panel-capture",
      dependencies: [
        // The runtime and the terminal runner, without the umbrella product's own command line.
        .product(name: "SwiftTUIViews", package: "swift-tui"),
        .product(name: "SwiftTUIRuntime", package: "swift-tui"),
        .product(name: "SwiftTUICLI", package: "swift-tui"),
        .product(name: "SwiftTUICharts", package: "swift-tui-charts"),
        .product(name: "SwiftTUITransitions", package: "swift-tui-transitions"),
        .product(name: "SwiftTUIEffects", package: "swift-tui-effects"),
      ],
      // The capture code keeps its state in globals; Swift 6 checking would reject it wholesale.
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    // `swift test`. The re-read test needs a folder of saved screenshots: see ReReadTests.swift.
    .testTarget(
      name: "PanelCaptureTests",
      dependencies: [
        "tower-panel-capture",
        // For drawing the dashboard once, to check its layout.
        .product(name: "SwiftTUIViews", package: "swift-tui"),
        .product(name: "SwiftTUIRuntime", package: "swift-tui"),
        .product(name: "SwiftTUICLI", package: "swift-tui"),
      ],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
  ]
)
