import Foundation
import PenknifeCore

/// Errors thrown by Photo Privacy.
public enum PhotoPrivacyError: Error, Equatable, LocalizedError {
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

    /// The engine needs between 1 and ``PhotoPrivacyEngine/maxImages``
    /// images; this many were passed.
    case wrongInputCount(Int)

    /// An input was not an image file.
    case unsupportedInput(SharedItemKind)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            String(localized: "\"\(name)\" could not be opened.")
        case .notAnImage(let name):
            String(localized: "\"\(name)\" is not an image Penknife can read.")
        case .rawImage(let name):
            String(localized: "\"\(name)\" is a RAW photo. Photo Privacy works with JPEG, HEIC, PNG and other standard images; export the photo in one of those formats first.")
        case .couldNotWrite(let name):
            String(localized: "The cleaned copy of \"\(name)\" could not be saved.")
        case .metadataRemains(let name):
            String(localized: "Penknife could not remove all of the selected details from \"\(name)\", so no copy was made.")
        case .wrongInputCount(let count):
            String(localized: "Photo Privacy needs between 1 and \(PhotoPrivacyEngine.maxImages) images, but received \(count).")
        case .unsupportedInput(let kind):
            String(localized: "Photo Privacy only accepts images, but received \(kind.rawValue).")
        }
    }
}
