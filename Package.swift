// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "RedAlert",
    platforms: [.macOS(.v14)],   // raise to .v26 once your toolchain supports it
    products: [
        .executable(name: "RedAlert", targets: ["RedAlertApp"]),
        .library(name: "GameCore", targets: ["GameCore"])
    ],
    targets: [
        // Pure Foundation: rules engine, AI, scenarios. No UI imports allowed here.
        .target(name: "GameCore"),
        // SwiftUI + SpriteKit front end.
        .executableTarget(name: "RedAlertApp", dependencies: ["GameCore"]),
        .testTarget(name: "GameCoreTests", dependencies: ["GameCore"])
    ]
)
