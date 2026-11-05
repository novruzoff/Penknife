import AppIntents
import CoreGraphics
import Foundation
import PenknifeIntents

/// Reads the color at a point of an image.
public struct PickColorFromImageIntent: AppIntent {
    public static let title: LocalizedStringResource = "Pick Color from Image"
    public static let description = IntentDescription("Reads the color at a point of an image and gives it as HEX, RGB, HSL, HSB and OKLCH.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Image", supportedContentTypes: [.image])
    public var image: IntentFile

    @Parameter(title: "Across (0 to 1)", default: 0.5, inclusiveRange: (0, 1))
    public var x: Double

    @Parameter(title: "Down (0 to 1)", default: 0.5, inclusiveRange: (0, 1))
    public var y: Double

    public init() {}

    public init(image: IntentFile, x: Double = 0.5, y: Double = 0.5) {
        self.image = image
        self.x = x
        self.y = y
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let folder = try IntentFiles.makeFolder()
        let file = try IntentFiles.materialize([image], in: folder)[0]
        defer { try? FileManager.default.removeItem(at: folder) }
        let sampler = try PixelSampler(contentsOf: file)
        let color = sampler.color(atFraction: CGPoint(x: x, y: y))
        return .result(value: ColorDescription(color).summary)
    }
}

/// Converts a typed color between formats.
public struct ConvertColorIntent: AppIntent {
    public static let title: LocalizedStringResource = "Convert Color"
    public static let description = IntentDescription("Reads a HEX, RGB or HSL color and gives it in every format.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Color", description: "For example #FF8800 or rgb(255, 136, 0).")
    public var color: String

    public init() {}

    public init(color: String) {
        self.color = color
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: ColorDescription(try ColorParser.parse(color)).summary)
    }
}

public struct ColorToolsIntentsPackage: AppIntentsPackage {}
