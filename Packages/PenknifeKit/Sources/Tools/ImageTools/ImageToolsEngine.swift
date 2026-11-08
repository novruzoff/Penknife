import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// The share-sheet and job-handoff entry point for Image Tools.
///
/// In-app code uses ``ImageProcessor`` directly with typed
/// ``ImageToolsOptions``.
public struct ImageToolsEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "imageTools",
        title: LocalizedStringResource("Image Tools", bundle: .module),
        summary: LocalizedStringResource("Convert, resize and compress photos.", bundle: .module),
        systemImage: "photo.on.rectangle.angled",
        category: .media,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.image], maxItems: maxImages, weight: .light),
        hasAppIntent: false
    )

    /// The most images one run accepts.
    public static let maxImages = 10

    public init() {}

    /// Writes a converted copy of each `.imageFile` input into the
    /// context's work directory.
    ///
    /// `options` holds ``ImageToolsOptions`` as JSON under
    /// ``ImageToolsOptions/toolOptionsKey``; missing or unreadable options
    /// use the defaults. In the share extension, a size over the output
    /// format's budget (``ShareSheetSizeLimit/budget(for:sourceTypes:)``)
    /// is replaced for this run, per image, as ``ShareSheetSizeLimit``
    /// describes.
    ///
    /// One image that fails does not stop the others: the successful files
    /// are returned in input order, one as ``ToolOutput/file(_:contentType:)``
    /// and several as ``ToolOutput/files(_:)``. Only when every image fails
    /// is the first error thrown. The work runs off the caller's actor.
    ///
    /// - Throws: ``ImageToolsError`` for zero or too many inputs, inputs
    ///   that are not image files, or when no image could be processed.
    @concurrent
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard (1...Self.maxImages).contains(inputs.count) else {
            throw ImageToolsError.wrongInputCount(inputs.count)
        }
        let files = try inputs.map { input in
            guard case .imageFile(let url) = input else {
                throw ImageToolsError.unsupportedInput(input.kind)
            }
            return url
        }

        let imageOptions = ImageToolsOptions(options)
        let results: [Result<ImageToolsResult, any Error>]
        if context.host == .shareExtension {
            // Each image over the budget gets its own power-of-two
            // reduction; images that fit keep the chosen size. The budget
            // depends on the formats written.
            let infos = Dictionary(files.map { ($0, ImageProcessor.sourceInfo(of: $0)) }, uniquingKeysWith: { first, _ in first })
            let sizes = infos.mapValues { $0?.pixelSize }
            let limit = ShareSheetSizeLimit(
                sizes: sizes.values.compactMap(\.self),
                pixelBudget: ShareSheetSizeLimit.budget(for: imageOptions.sanitized.format, sourceTypes: infos.values.compactMap { $0?.type })
            )
            results = ImageProcessor.process(
                files,
                optionsForFile: { limit.effectiveOptions(for: imageOptions, size: sizes[$0] ?? nil) },
                outputDirectory: context.workDirectory,
                pixelBudget: limit.pixelBudget
            )
        } else {
            results = ImageProcessor.process(files, options: imageOptions, outputDirectory: context.workDirectory)
        }

        let outputs = results.compactMap { try? $0.get() }
        guard let first = outputs.first else {
            if case .failure(let error) = results.first { throw error }
            throw ImageToolsError.wrongInputCount(0)
        }
        if outputs.count == 1 {
            return .file(first.outputURL, contentType: first.format)
        }
        return .files(outputs.map(\.outputURL))
    }
}
