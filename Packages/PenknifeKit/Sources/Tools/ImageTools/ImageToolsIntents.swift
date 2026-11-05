import AppIntents
import Foundation
import PenknifeIntents

/// The formats the Convert Image intent writes.
public enum ImageFormatChoice: String, AppEnum {
    case original, jpeg, heic, png

    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Format" }
    public static var caseDisplayRepresentations: [ImageFormatChoice: DisplayRepresentation] {
        [.original: "Keep Format", .jpeg: "JPEG", .heic: "HEIC", .png: "PNG"]
    }

    var format: ImageToolsOptions.Format {
        switch self {
        case .original: .original
        case .jpeg: .jpeg
        case .heic: .heic
        case .png: .png
        }
    }
}

/// Converts or resizes images, as Image Tools does, without location by
/// default.
public struct ConvertImageIntent: AppIntent {
    public static let title: LocalizedStringResource = "Convert or Resize Image"
    public static let description = IntentDescription("Converts images to JPEG, HEIC or PNG and can shrink them. Location is left out unless you turn it on. Images are never enlarged.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Images", supportedContentTypes: [.image])
    public var images: [IntentFile]

    @Parameter(title: "Format", default: .jpeg)
    public var format: ImageFormatChoice

    @Parameter(title: "Longest Side (pixels)", description: "Leave empty to keep the size.", inclusiveRange: (1, 16_384))
    public var longEdge: Int?

    @Parameter(title: "Keep Location", default: false)
    public var keepLocation: Bool

    public init() {}

    public init(images: [IntentFile], format: ImageFormatChoice, longEdge: Int? = nil, keepLocation: Bool = false) {
        self.images = images
        self.format = format
        self.longEdge = longEdge
        self.keepLocation = keepLocation
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let folder = try IntentFiles.makeFolder()
        let inputs = try IntentFiles.materialize(images, in: folder)
        let output = folder.appending(path: "Converted", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let options = ImageToolsOptions(
            format: format.format,
            resize: longEdge.map { .longEdge($0) } ?? .none,
            removeLocation: !keepLocation
        )
        let results = ImageProcessor.process(inputs, options: options, outputDirectory: output)
        let files = try results.map { try $0.get() }
        return .result(value: files.map { IntentFiles.file($0.outputURL, type: $0.format) })
    }
}

public struct ImageToolsIntentsPackage: AppIntentsPackage {}
