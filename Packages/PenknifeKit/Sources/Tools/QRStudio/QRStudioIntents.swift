import AppIntents
import Foundation
import PenknifeIntents
import UniformTypeIdentifiers

/// Makes a QR code image for text or a link.
public struct CreateQRCodeIntent: AppIntent {
    public static let title: LocalizedStringResource = "Create QR Code"
    public static let description = IntentDescription("Makes a PNG image of a QR code for text or a link.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Text or Link")
    public var text: String

    public init() {}

    public init(text: String) {
        self.text = text
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let data = try QRCodeRenderer.pngData(for: text)
        return .result(value: IntentFile(data: data, filename: "QR Code.png", type: .png))
    }
}

public struct QRStudioIntentsPackage: AppIntentsPackage {}
