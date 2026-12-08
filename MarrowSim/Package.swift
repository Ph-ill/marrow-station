// swift-tools-version:5.9
import PackageDescription

// Pure simulation logic. Foundation only: no SpriteKit, UIKit or SwiftUI, so it builds and tests on macOS
// (and Linux) without a simulator.
let package = Package(
    name: "MarrowSim",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MarrowSim", targets: ["MarrowSim"]),
    ],
    targets: [
        .target(name: "MarrowSim", resources: [.process("Content/FactoryContent.json")]),
        .testTarget(name: "MarrowSimTests", dependencies: ["MarrowSim"]),
    ]
)
