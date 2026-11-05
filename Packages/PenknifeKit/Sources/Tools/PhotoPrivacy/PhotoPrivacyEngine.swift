import Foundation
import PenknifeCore
import PhotoMetadata
import UniformTypeIdentifiers

/// The share-sheet and job-handoff entry point for Photo Privacy.
///
/// In-app code should use ``PhotoMetadataStripper`` and
/// ``ImageMetadataSummary`` directly.
public struct PhotoPrivacyEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "photoPrivacy",
        title: LocalizedStringResource("Photo Privacy", bundle: .module),
        summary: LocalizedStringResource("Remove location and camera details from photos.", bundle: .module),
        systemImage: "location.slash",
        category: .privacy,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.image], maxItems: maxImages, weight: .light),
        hasAppIntent: false
    )

    /// The most images one run accepts, ``PhotoPrivacyError/maxImages``.
    public static let maxImages = PhotoPrivacyError.maxImages

    /// The options key for the ``StripMode`` raw value.
    public static let modeOption = "mode"

    public init() {}

    /// Writes a cleaned copy of each `.imageFile` input into the context's
    /// work directory.
    ///
    /// `options["mode"]` is a ``StripMode`` raw value, `locationOnly` or
    /// `allMetadata`; when it is missing or not recognized, all metadata
    /// is removed. One image returns ``ToolOutput/file(_:contentType:)``,
    /// several return ``ToolOutput/files(_:)`` in input order.
    ///
    /// The work runs off the caller's actor, so calling this from the main
    /// actor does not block the interface.
    ///
    /// - Throws: ``PhotoPrivacyError`` for zero or more than
    ///   ``maxImages`` inputs, inputs that are not image files, and any
    ///   image that cannot be cleaned.
    @concurrent
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard (1...Self.maxImages).contains(inputs.count) else {
            throw PhotoPrivacyError.wrongInputCount(inputs.count)
        }
        let files = try inputs.map { input in
            guard case .imageFile(let url) = input else {
                throw PhotoPrivacyError.unsupportedInput(input.kind)
            }
            return url
        }
        let mode = options[Self.modeOption].flatMap(StripMode.init(rawValue:)) ?? .allMetadata

        // One image at a time, so only one decoded image is in memory.
        var outputs: [URL] = []
        for file in files {
            try Task.checkCancellation()
            let result = try PhotoMetadataStripper.strip(file, mode: mode, outputDirectory: context.workDirectory)
            outputs.append(result.outputURL)
        }

        if outputs.count == 1 {
            let contentType = UTType(filenameExtension: outputs[0].pathExtension) ?? .image
            return .file(outputs[0], contentType: contentType)
        }
        return .files(outputs)
    }
}
