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
        .library(name: "PenknifeTools", targets: ["PenknifeTools", "PenknifeUI", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy"]),
    ],
    targets: [
        .target(
            name: "PenknifeCore",
            path: "Sources/PenknifeCore",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeUI",
            dependencies: ["PenknifeCore"],
            path: "Sources/PenknifeUI",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "LinkCleaner",
            dependencies: ["PenknifeCore", "PenknifeUI"],
            path: "Sources/Tools/LinkCleaner",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "TextTools",
            dependencies: ["PenknifeCore", "PenknifeUI"],
            path: "Sources/Tools/TextTools",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PasswordGenerator",
            dependencies: ["PenknifeCore", "PenknifeUI"],
            path: "Sources/Tools/PasswordGenerator",
            exclude: ["Resources/WORDLIST_SOURCE.md"],
            resources: [.copy("Resources/eff_large_wordlist.txt")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "QRStudio",
            dependencies: ["PenknifeCore", "PenknifeUI"],
            path: "Sources/Tools/QRStudio",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PhotoPrivacy",
            dependencies: ["PenknifeCore", "PenknifeUI"],
            path: "Sources/Tools/PhotoPrivacy",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeTools",
            dependencies: ["PenknifeCore", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy"],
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
        .testTarget(
            name: "TextToolsTests",
            dependencies: ["TextTools", "PenknifeTools", "PenknifeCore"],
            path: "Tests/TextToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PasswordGeneratorTests",
            // PenknifeUI for the sensitive copy expiry the footer is built from.
            dependencies: ["PasswordGenerator", "PenknifeTools", "PenknifeCore", "PenknifeUI"],
            path: "Tests/PasswordGeneratorTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PenknifeToolsTests",
            dependencies: ["PenknifeTools", "PenknifeCore"],
            path: "Tests/PenknifeToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "QRStudioTests",
            dependencies: ["QRStudio", "PenknifeTools", "PenknifeCore"],
            path: "Tests/QRStudioTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PhotoPrivacyTests",
            dependencies: ["PhotoPrivacy", "PenknifeTools", "PenknifeCore"],
            path: "Tests/PhotoPrivacyTests",
            swiftSettings: swiftSettings
        ),
    ]
)
