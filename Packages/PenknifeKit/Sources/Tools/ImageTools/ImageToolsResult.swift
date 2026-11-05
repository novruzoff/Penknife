import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// What Image Tools made from one image.
public struct ImageToolsResult: Sendable, Equatable {
    /// Something worth telling the user about one output.
    public enum Flag: String, Sendable, CaseIterable {
        /// The output is smaller than the source in pixels.
        case resized
        /// The chosen size was larger than the source, which is never
        /// enlarged, so the source size was kept.
        case notEnlarged
        /// The pixels were decoded and encoded again. Always set: every
        /// output is a new encode.
        case reencoded
        /// The source had an HDR gain map; the output is SDR.
        case hdrNotKept
        /// The source had depth data or Portrait mattes; the output has
        /// neither.
        case depthNotKept
        /// The source has an alpha channel and the output is JPEG, which
        /// has none, so transparent areas were filled with white.
        case alphaFlattened
        /// The output format is lossless (PNG), so quality and target size
        /// had no effect on it.
        case qualityIgnored
        /// A target size was set and even the lowest allowed quality, or
        /// the lossless format, gave a larger file; the closest result is
        /// kept.
        case targetSizeNotReached
        /// The source had location data, and the output does not.
        case locationRemoved
    }

    /// The new file, inside the output directory.
    public let outputURL: URL
    /// The format written.
    public let format: UTType
    /// The output's pixel size, upright.
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// The output file's size in bytes.
    public let byteSize: Int
    /// The source file's size in bytes.
    public let originalByteSize: Int
    /// The encoder quality used, or `nil` for a lossless format.
    public let quality: Double?
    public let flags: Set<Flag>

    public init(
        outputURL: URL,
        format: UTType,
        pixelWidth: Int,
        pixelHeight: Int,
        byteSize: Int,
        originalByteSize: Int,
        quality: Double?,
        flags: Set<Flag>
    ) {
        self.outputURL = outputURL
        self.format = format
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteSize = byteSize
        self.originalByteSize = originalByteSize
        self.quality = quality
        self.flags = flags
    }
}

/// Errors from Image Tools, reported per image.
public enum ImageToolsError: Error, Equatable, LocalizedError {
    /// The file does not exist or could not be opened.
    case unreadableFile(name: String)
    /// The file is not an image, or its image data is damaged.
    case notAnImage(name: String)
    /// RAW and DNG photos are not converted.
    case rawImage(name: String)
    /// The output would need more memory than the share sheet allows.
    case tooLargeForShareSheet(name: String, megapixels: Int)
    /// The new file could not be written.
    case couldNotWrite(name: String)
    /// Location data could not be removed, so no file was kept.
    case locationRemains(name: String)
    /// The engine needs between 1 and ``ImageToolsEngine/maxImages`` images.
    case wrongInputCount(Int)
    /// An input was not an image file.
    case unsupportedInput(SharedItemKind)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            String(localized: "\"\(name)\" could not be opened.", bundle: .module)
        case .notAnImage(let name):
            String(localized: "\"\(name)\" is not an image Penknife can read.", bundle: .module)
        case .rawImage(let name):
            String(localized: "\"\(name)\" is a RAW photo. Image Tools works with JPEG, HEIC, PNG and other standard images; export the photo in one of those formats first.", bundle: .module)
        case .tooLargeForShareSheet(let name, let megapixels):
            String(localized: "\"\(name)\" would be \(megapixels) megapixels, more than the share sheet can process at once. Choose a smaller size, or use Image Tools in the Penknife app.", bundle: .module)
        case .couldNotWrite(let name):
            String(localized: "The new copy of \"\(name)\" could not be saved.", bundle: .module)
        case .locationRemains(let name):
            String(localized: "Penknife could not remove the location from \"\(name)\", so no copy was made.", bundle: .module)
        case .wrongInputCount(let count):
            String(localized: "Image Tools needs between 1 and \(ImageToolsEngine.maxImages) images, but received \(count).", bundle: .module)
        case .unsupportedInput(let kind):
            String(localized: "Image Tools only accepts images, but received \(kind.rawValue).", bundle: .module)
        }
    }
}
