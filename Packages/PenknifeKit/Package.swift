// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "PenknifeKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "PenknifeCore", targets: ["PenknifeCore"]),
        .library(name: "PenknifeTools", targets: ["PenknifeTools", "LinkCleaner"]),
    ],
    targets: [
        .target(
            name: "PenknifeCore",
            path: "Sources/PenknifeCore",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "LinkCleaner",
            dependencies: ["PenknifeCore"],
            path: "Sources/Tools/LinkCleaner",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeTools",
            dependencies: ["PenknifeCore", "LinkCleaner"],
            path: "Sources/PenknifeTools",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PenknifeCoreTests",
            dependencies: ["PenknifeCore"],
            path: "Tests/PenknifeCoreTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "LinkCleanerTests",
            dependencies: ["LinkCleaner", "PenknifeTools", "PenknifeCore"],
            path: "Tests/LinkCleanerTests",
            swiftSettings: swiftSettings
        ),
    ]
)
