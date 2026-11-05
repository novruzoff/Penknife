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
        .library(name: "PenknifeTools", targets: ["PenknifeTools", "PenknifeUI", "PhotoMetadata", "LinkCleaner", "TextTools", "PasswordGenerator", "QRStudio", "PhotoPrivacy", "ImageTools", "ImageToolsUI", "ColorTools", "ColorToolsUI", "PDFTools", "PDFToolsUI", "NetworkTools", "NetworkToolsUI", "VideoCompressor", "VideoCompressorUI"]),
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
        // Reading, stripping and verifying photo metadata, without UI, so
        // tools other than Photo Privacy can reuse the verified stripper.
        .target(
            name: "PhotoMetadata",
            dependencies: ["PenknifeCore"],
            path: "Sources/PhotoMetadata",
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
            dependencies: ["PenknifeCore", "PenknifeUI", "PhotoMetadata"],
            path: "Sources/Tools/PhotoPrivacy",
            swiftSettings: swiftSettings
        ),
        // The Image Tools engine: Foundation, ImageIO, Core Graphics and
        // UTType only. Its screens are in ImageToolsUI.
        .target(
            name: "ImageTools",
            dependencies: ["PenknifeCore", "PhotoMetadata"],
            path: "Sources/Tools/ImageTools",
            swiftSettings: swiftSettings
        ),
        // Image Tools' app and share-sheet screens.
        .target(
            name: "ImageToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "ImageTools"],
            path: "Sources/Tools/ImageToolsUI",
            swiftSettings: swiftSettings
        ),
        // The Color Picker engine: color math, parsing, contrast and pixel
        // sampling, with no SwiftUI. Its screens are in ColorToolsUI. (Not
        // named ColorPicker, which would clash with SwiftUI's view.)
        .target(
            name: "ColorTools",
            dependencies: ["PenknifeCore"],
            path: "Sources/Tools/ColorTools",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "ColorToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "ColorTools"],
            path: "Sources/Tools/ColorToolsUI",
            swiftSettings: swiftSettings
        ),
        // The PDF Tools engine: PDFKit, Core Graphics and ImageIO, no
        // SwiftUI. Its screens are in PDFToolsUI.
        .target(
            name: "PDFTools",
            dependencies: ["PenknifeCore"],
            path: "Sources/Tools/PDFTools",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "PDFToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "PDFTools"],
            path: "Sources/Tools/PDFToolsUI",
            swiftSettings: swiftSettings
        ),
        // The Network Tools engine: URLSession, Security, Network and
        // dnssd, no SwiftUI. Its screens are in NetworkToolsUI.
        .target(
            name: "NetworkTools",
            dependencies: ["PenknifeCore"],
            path: "Sources/Tools/NetworkTools",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NetworkToolsUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "NetworkTools"],
            path: "Sources/Tools/NetworkToolsUI",
            swiftSettings: swiftSettings
        ),
        // The Video Compressor engine: AVFoundation and VideoToolbox, no
        // SwiftUI. Always run as a job. Its screens are in
        // VideoCompressorUI.
        .target(
            name: "VideoCompressor",
            dependencies: ["PenknifeCore"],
            path: "Sources/Tools/VideoCompressor",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "VideoCompressorUI",
            dependencies: ["PenknifeCore", "PenknifeUI", "VideoCompressor"],
            path: "Sources/Tools/VideoCompressorUI",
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
            name: "ImageToolsTests",
            dependencies: ["ImageTools", "ImageToolsUI", "PhotoMetadata", "PenknifeTools", "PenknifeCore"],
            path: "Tests/ImageToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ColorToolsTests",
            dependencies: ["ColorTools", "ColorToolsUI", "PenknifeTools", "PenknifeCore"],
            path: "Tests/ColorToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PDFToolsTests",
            dependencies: ["PDFTools", "PDFToolsUI", "PenknifeTools", "PenknifeCore"],
            path: "Tests/PDFToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NetworkToolsTests",
            dependencies: ["NetworkTools", "NetworkToolsUI", "PenknifeTools", "PenknifeCore"],
            path: "Tests/NetworkToolsTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "VideoCompressorTests",
            dependencies: ["VideoCompressor", "VideoCompressorUI", "PenknifeTools", "PenknifeCore"],
            path: "Tests/VideoCompressorTests",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PhotoPrivacyTests",
            // PhotoMetadata and PenknifeUI hold code these tests cover that
            // moved out of PhotoPrivacy unchanged.
            dependencies: ["PhotoPrivacy", "PhotoMetadata", "PenknifeUI", "PenknifeTools", "PenknifeCore"],
            path: "Tests/PhotoPrivacyTests",
            swiftSettings: swiftSettings
        ),
    ]
)
