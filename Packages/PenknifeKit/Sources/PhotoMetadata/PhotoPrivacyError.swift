import Foundation
import PenknifeCore

/// Errors thrown by Photo Privacy and by ``PhotoMetadataStripper``.
public enum PhotoPrivacyError: Error, Equatable, LocalizedError {
    /// The most images one Photo Privacy run accepts. Declared here, next
    /// to the message that states it, because this module cannot see the
    /// Photo Privacy engine; `PhotoPrivacyEngine.maxImages` reads it.
    public static let maxImages = 10

    /// The file does not exist or could not be opened.
    case unreadableFile(name: String)

    /// The file is not an image, or its image data is damaged.
    case notAnImage(name: String)

    /// The file is a RAW or DNG photo, which Photo Privacy cannot clean.
    case rawImage(name: String)

    /// The cleaned copy could not be written.
    case couldNotWrite(name: String)

    /// The requested metadata was still present after cleaning, so no
    /// copy was kept.
    case metadataRemains(name: String)

    /// The engine needs between 1 and ``maxImages`` images; this many
    /// were passed.
    case wrongInputCount(Int)

    /// An input was not an image file.
    case unsupportedInput(SharedItemKind)

    /// Cleaning the image needs it decoded and encoded again, and it is
    /// larger than the share sheet's memory allows for that; the app can
    /// clean it. Thrown before anything is decoded.
    case needsAppToClean(name: String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            String(localized: "\"\(name)\" could not be opened.", bundle: .module)
        case .notAnImage(let name):
            String(localized: "\"\(name)\" is not an image Penknife can read.", bundle: .module)
        case .rawImage(let name):
            String(localized: "\"\(name)\" is a RAW photo. Photo Privacy works with JPEG, HEIC, PNG and other standard images; export the photo in one of those formats first.", bundle: .module)
        case .couldNotWrite(let name):
            String(localized: "The cleaned copy of \"\(name)\" could not be saved.", bundle: .module)
        case .metadataRemains(let name):
            String(localized: "Penknife could not remove all of the selected details from \"\(name)\", so no copy was made.", bundle: .module)
        case .wrongInputCount(let count):
            String(localized: "Photo Privacy needs between 1 and \(Self.maxImages) images, but received \(count).", bundle: .module)
        case .unsupportedInput(let kind):
            String(localized: "Photo Privacy only accepts images, but received \(kind.rawValue).", bundle: .module)
        case .needsAppToClean(let name):
            String(localized: "\"\(name)\" has to be encoded again to remove all metadata, which needs more memory than the share sheet has. Finish in Penknife to clean it at full size.", bundle: .module)
        }
    }
}
