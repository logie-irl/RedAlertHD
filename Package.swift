// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "RedAlert",
    platforms: [.macOS(.v14)],   // raise to .v26 once your toolchain supports it
    products: [
        .executable(name: "RedAlert", targets: ["RedAlertApp"]),
        .library(name: "GameCore", targets: ["GameCore"]),
        .library(name: "FleetCore", targets: ["FleetCore"])
    ],
    targets: [
        // Pure Foundation: rules engine, AI, scenarios. No UI imports allowed here.
        .target(name: "GameCore"),
        // Red Alert's rules: board, ships, dice, cards, computer opponent. Foundation only.
        .target(name: "FleetCore"),
        // SwiftUI + SpriteKit front end.
        .executableTarget(name: "RedAlertApp", dependencies: ["GameCore", "FleetCore"]),
        .testTarget(name: "GameCoreTests", dependencies: ["GameCore"]),
        .testTarget(name: "FleetCoreTests", dependencies: ["FleetCore"])
    ]
)
