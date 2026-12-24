// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "LidSleepToggle",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "LidSleepCore",
            targets: ["LidSleepCore"]
        ),
        .executable(
            name: "LidSleepToggle",
            targets: ["LidSleepToggle"]
        ),
    ],
    targets: [
        .target(
            name: "LidSleepCore"
        ),
        .executableTarget(
            name: "LidSleepToggle",
            dependencies: ["LidSleepCore"]
        ),
        .testTarget(
            name: "LidSleepCoreTests",
            dependencies: ["LidSleepCore"]
        ),
    ]
)
