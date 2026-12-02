// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AgentMeter",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: reading the figures, the account list, the menu bar text. No AppKit.
        .target(name: "MeterCore"),
        // The menu bar app.
        .executableTarget(name: "AgentMeter", dependencies: ["MeterCore"]),
        .testTarget(name: "MeterCoreTests", dependencies: ["MeterCore"]),
    ]
)
