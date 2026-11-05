import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// Errors thrown by ``QRStudioEngine``.
public enum QRStudioError: Error, Equatable, LocalizedError {
    /// The engine needs exactly one input; this many were passed.
    case wrongInputCount(Int)

    /// The single input was not a link or text.
    case unsupportedInput(SharedItemKind)

    public var errorDescription: String? {
        switch self {
        case .wrongInputCount(let count):
            "QR Studio needs exactly one link or text, but received \(count) items."
        case .unsupportedInput(let kind):
            "QR Studio only accepts links and text, but received \(kind.rawValue)."
        }
    }
}

/// The share-sheet and job-handoff entry point for QR Studio.
///
/// In-app code should use ``QRPayload``, ``QRCodeRenderer`` and
/// ``QRDecoder`` directly.
public struct QRStudioEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "qrStudio",
        title: LocalizedStringResource("QR Studio", bundle: .module),
        summary: LocalizedStringResource("Create and scan QR codes.", bundle: .module),
        systemImage: "qrcode",
        category: .media,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.url, .text], maxItems: 1, weight: .light),
        hasAppIntent: false
    )

    /// The error correction used for engine output.
    static let correction = QRErrorCorrection.medium

    /// The module scale used for engine output.
    static let moduleScale = 12

    public init() {}

    /// Renders exactly one `.url` or `.text` input as a QR code, writes it
    /// as a PNG file in the context's work directory and returns that file.
    ///
    /// - Throws: ``QRStudioError`` for any other number or kind of input,
    ///   or ``QRCodeRendererError`` when the content cannot be encoded.
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard inputs.count == 1 else {
            throw QRStudioError.wrongInputCount(inputs.count)
        }
        let string: String
        switch inputs[0] {
        case .url(let url): string = url.absoluteString
        case .text(let text): string = text
        default: throw QRStudioError.unsupportedInput(inputs[0].kind)
        }

        let data = try QRCodeRenderer.pngData(for: string, correction: Self.correction, moduleScale: Self.moduleScale)
        let file = context.workDirectory.appending(path: "QR Code \(UUID().uuidString).png")
        try data.write(to: file, options: .atomic)
        return .file(file, contentType: .png)
    }
}
