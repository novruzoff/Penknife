import AppIntents
import Foundation
import PenknifeIntents
import PhotoMetadata

/// Makes copies of photos without where they were taken.
public struct RemovePhotoLocationIntent: AppIntent {
    public static let title: LocalizedStringResource = "Remove Photo Location"
    public static let description = IntentDescription("Makes copies of photos without their location, checked after saving. The originals are not changed.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Photos", supportedContentTypes: [.image])
    public var photos: [IntentFile]

    public init() {}

    public init(photos: [IntentFile]) {
        self.photos = photos
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let folder = try IntentFiles.makeFolder()
        let inputs = try IntentFiles.materialize(photos, in: folder)
        let outputs = try inputs.map { input in
            try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: folder).outputURL
        }
        return .result(value: outputs.map { IntentFiles.file($0) })
    }
}

public struct PhotoPrivacyIntentsPackage: AppIntentsPackage {}
