// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "PenknifeKit",
    // Each target with user-facing text owns a Localizable.xcstrings and
    // looks its strings up in its own bundle (bundle: .module).
    defaultLocalization: "en",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "PenknifeCore", targets: ["PenknifeCore"]),
        // The tools' App Intents, linked by the app only, so the share
        // extension's bundle exports no intents metadata and each action
        // appears once in Shortcuts.
        .library(name: "PenknifeAppIntents", targets: ["PenknifeAppIntents"]),
        .library(name: "PenknifeTools", targets: ["PenknifeTools", "PenknifeUI", "PenknifeIntents", "PhotoMetadata", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy", "ImageTools", "ImageToolsUI", "ColorTools", "ColorToolsUI", "PDFTools", "PDFToolsUI", "NetworkTools", "NetworkToolsUI", "VideoCompressor", "VideoCompressorUI"]),
    ],
    targets: [
        .target(
            name: "PenknifeCore",
            path: "Sources/PenknifeCore",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // Shared support for App Intents: test-replaceable settings, work
        // folders and job store, and files in and out.
        .target(
            name: "PenknifeIntents",
            dependencies: ["PenknifeCore"],
            path: "Sources/PenknifeIntents",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeUI",
            dependencies: ["PenknifeCore"],
            path: "Sources/PenknifeUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // Reading, stripping and verifying photo metadata, without UI, so
        // tools other than Photo Privacy can reuse the verified stripper.
        .target(
            name: "PhotoMetadata",
            dependencies: ["PenknifeCore"],
            path: "Sources/PhotoMetadata",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "LinkCleaner",
            dependencies: ["PenknifeCore", "PenknifeUI", "PenknifeIntents"],
            path: "Sources/Tools/LinkCleaner",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "TextTools",
            dependencies: ["PenknifeCore", "PenknifeUI", "PenknifeIntents"],
            path: "Sources/Tools/TextTools",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PasswordGenerator",
            dependencies: ["PenknifeCore", "PenknifeUI", "PenknifeIntents"],
            path: "Sources/Tools/PasswordGenerator",
            exclude: ["Resources/WORDLIST_SOURCE.md"],
            resources: [.copy("Resources/eff_large_wordlist.txt"), .process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "QRStudio",
            dependencies: ["PenknifeCore", "PenknifeUI", "PenknifeIntents"],
            path: "Sources/Tools/QRStudio",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PhotoPrivacy",
            dependencies: ["PenknifeCore", "PenknifeUI", "PhotoMetadata", "PenknifeIntents"],
            path: "Sources/Tools/PhotoPrivacy",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // The Image Tools engine: Foundation, ImageIO, Core Graphics and
        // UTType only. Its screens are in ImageToolsUI.
        .target(
            name: "ImageTools",
            dependencies: ["PenknifeCore", "PhotoMetadata", "PenknifeIntents"],
            path: "Sources/Tools/ImageTools",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // Image Tools' app and share-sheet screens.
        .target(
            name: "ImageToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "ImageTools"],
            path: "Sources/Tools/ImageToolsUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // The Color Picker engine: color math, parsing, contrast and pixel
        // sampling, with no SwiftUI. Its screens are in ColorToolsUI. (Not
        // named ColorPicker, which would clash with SwiftUI's view.)
        .target(
            name: "ColorTools",
            dependencies: ["PenknifeCore", "PenknifeIntents"],
            path: "Sources/Tools/ColorTools",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "ColorToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "ColorTools"],
            path: "Sources/Tools/ColorToolsUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // The PDF Tools engine: PDFKit, Core Graphics and ImageIO, no
        // SwiftUI. Its screens are in PDFToolsUI.
        .target(
            name: "PDFTools",
            dependencies: ["PenknifeCore", "PenknifeIntents"],
            path: "Sources/Tools/PDFTools",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PDFToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "PDFTools"],
            path: "Sources/Tools/PDFToolsUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // The Network Tools engine: URLSession, Security, Network and
        // dnssd, no SwiftUI. Its screens are in NetworkToolsUI.
        .target(
            name: "NetworkTools",
            dependencies: ["PenknifeCore", "PenknifeIntents"],
            path: "Sources/Tools/NetworkTools",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NetworkToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "NetworkTools"],
            path: "Sources/Tools/NetworkToolsUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        // The Video Compressor engine: AVFoundation and VideoToolbox, no
        // SwiftUI. Always run as a job. Its screens are in
        // VideoCompressorUI.
        .target(
            name: "VideoCompressor",
            dependencies: ["PenknifeCore", "PenknifeIntents"],
            path: "Sources/Tools/VideoCompressor",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "VideoCompressorUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "VideoCompressor"],
            path: "Sources/Tools/VideoCompressorUI",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeAppIntents",
            dependencies: ["PenknifeCore", "PenknifeIntents", "PhotoMetadata", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy", "ImageTools", "ColorTools", "PDFTools", "NetworkTools", "VideoCompressor"],
            path: "Sources/PenknifeAppIntents",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PenknifeTools",
            dependencies: ["PenknifeCore", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy", "ImageTools", "ColorTools", "PDFTools", "NetworkTools", "VideoCompressor"],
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
            dependencies: ["PenknifeAppIntents", "LinkCleaner", "PenknifeTools", "PenknifeCore", "PenknifeIntents"],
            path: "Tests/LinkCleanerTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "TextToolsTests",
            dependencies: ["PenknifeAppIntents", "TextTools", "PenknifeTools", "PenknifeCore", "PenknifeIntents"],
            path: "Tests/TextToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PasswordGeneratorTests",
            // PenknifeUI for the sensitive copy expiry the footer is built from.
            dependencies: ["PenknifeAppIntents", "PasswordGenerator", "PenknifeTools", "PenknifeCore", "PenknifeUI", "PenknifeIntents"],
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
            dependencies: ["PenknifeAppIntents", "QRStudio", "PenknifeTools", "PenknifeCore", "PenknifeIntents", "PenknifeUI"],
            path: "Tests/QRStudioTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ImageToolsTests",
            dependencies: ["PenknifeAppIntents", "ImageTools", "ImageToolsUI", "PhotoMetadata", "PenknifeTools", "PenknifeCore", "PenknifeIntents", "PenknifeUI"],
            path: "Tests/ImageToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ColorToolsTests",
            dependencies: ["PenknifeAppIntents", "ColorTools", "ColorToolsUI", "PenknifeTools", "PenknifeCore", "PenknifeIntents"],
            path: "Tests/ColorToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PDFToolsTests",
            dependencies: ["PenknifeAppIntents", "PDFTools", "PDFToolsUI", "PenknifeTools", "PenknifeCore", "PenknifeIntents", "PenknifeUI"],
            path: "Tests/PDFToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NetworkToolsTests",
            dependencies: ["PenknifeAppIntents", "NetworkTools", "NetworkToolsUI", "PenknifeTools", "PenknifeCore", "PenknifeIntents", "PenknifeUI"],
            path: "Tests/NetworkToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "VideoCompressorTests",
            dependencies: ["PenknifeAppIntents", "VideoCompressor", "VideoCompressorUI", "PenknifeTools", "PenknifeCore", "PenknifeIntents"],
            path: "Tests/VideoCompressorTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PhotoPrivacyTests",
            // PhotoMetadata and PenknifeUI hold code these tests cover that
            // moved out of PhotoPrivacy unchanged.
            dependencies: ["PenknifeAppIntents", "PhotoPrivacy", "PhotoMetadata", "PenknifeUI", "PenknifeTools", "PenknifeCore", "PenknifeIntents"],
            path: "Tests/PhotoPrivacyTests",
            swiftSettings: swiftSettings
        ),
    ]
)
