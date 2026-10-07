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
    ],
    targets: [
        .target(
            name: "PenknifeCore",
            path: "Sources/PenknifeCore",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PenknifeCoreTests",
            dependencies: ["PenknifeCore"],
            path: "Tests/PenknifeCoreTests",
            swiftSettings: swiftSettings
        ),
    ]
)
