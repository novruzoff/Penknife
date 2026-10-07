// swift-tools-version: 6.2

import PackageDescription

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
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
            ]
        ),
        .testTarget(
            name: "PenknifeCoreTests",
            dependencies: ["PenknifeCore"],
            path: "Tests/PenknifeCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
            ]
        ),
    ]
)
