// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacFanOptimizer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FanCore", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "smcdump", dependencies: ["FanCore"]),
        .executableTarget(name: "fanhelper", dependencies: ["FanCore"]),
        .executableTarget(name: "MacFanOptimizer", dependencies: ["FanCore"]),
        .testTarget(name: "FanCoreTests", dependencies: ["FanCore"]),
    ],
    swiftLanguageModes: [.v5]
)
