import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Which metadata a cleaned copy leaves out.
public enum StripMode: String, Sendable, Codable, CaseIterable {
    /// Remove GPS position and place names (see ``LocationMetadata``);
    /// keep camera, date and other details.
    case locationOnly

    /// Remove location, camera, lens, date and software details, maker
    /// notes, XMP and IPTC.
    case allMetadata

    /// The mode a new Photo Privacy screen starts in, in the app and in
    /// the share extension alike. Location only is the default because
    /// it is the mode most often written without re-encoding, which keeps
    /// HDR gain maps and depth data. The mode is not saved, so this only
    /// sets the starting choice for each new screen.
    public static let `default`: StripMode = .locationOnly

    /// The categories this mode must remove.
    public var categoriesToRemove: Set<MetadataCategory> {
        switch self {
        case .locationOnly: [.location]
        case .allMetadata: Set(MetadataCategory.allCases)
        }
    }
}

/// The outcome of cleaning one image with ``PhotoMetadataStripper``.
public struct StripResult: Sendable, Equatable {
    /// The cleaned copy.
    public let outputURL: URL

    /// The categories the original had and the copy does not.
    public let removed: Set<MetadataCategory>

    /// Whether the pixels were decoded and encoded again because the
    /// format could not be cleaned losslessly. For lossy formats such as
    /// JPEG or HEIC this may change the image very slightly.
    public let wasReencoded: Bool

    /// The metadata of the original.
    public let before: ImageMetadataSummary

    /// The metadata of the cleaned copy.
    public let after: ImageMetadataSummary

    /// The auxiliary data the original had and the copy still has, read
    /// back from the copy.
    public let keptAuxiliary: Set<AuxiliaryKind>

    /// The auxiliary data the original had and the copy does not, because
    /// it could not be carried over cleanly.
    public let removedAuxiliary: Set<AuxiliaryKind>

    public init(
        outputURL: URL,
        removed: Set<MetadataCategory>,
        wasReencoded: Bool,
        before: ImageMetadataSummary,
        after: ImageMetadataSummary,
        keptAuxiliary: Set<AuxiliaryKind> = [],
        removedAuxiliary: Set<AuxiliaryKind> = []
    ) {
        self.outputURL = outputURL
        self.removed = removed
        self.wasReencoded = wasReencoded
        self.before = before
        self.after = after
        self.keptAuxiliary = keptAuxiliary
        self.removedAuxiliary = removedAuxiliary
    }
}

/// Writes copies of images without their location or other metadata.
///
/// The original file is only ever read. Each copy keeps the original's
/// orientation and color profile, so it looks the same.
///
/// Strategy:
/// 1. Copy the image data unchanged with
///    `CGImageDestinationCopyImageSource`, rewriting only the metadata.
/// 2. Read the copy back. ImageIO reports success for some formats while
///    leaving metadata in place, so the copy is kept only when the
///    requested categories are really gone, the metadata of every
///    auxiliary image (depth, mattes, HDR gain maps) passes
///    ``AuxiliaryData/isClean(_:mode:)``, and orientation and color
///    profile are intact. A lossless copy keeps auxiliary images with
///    their metadata unchanged, so this is what lets it keep them.
/// 3. Otherwise decode the image and encode it again at maximum quality
///    in the same format, or as JPEG when that format cannot be written,
///    with only the allowed metadata, and check that copy the same way.
///    For JPEG and HEIC, the auxiliary images are added back with their
///    metadata reduced to ``AuxiliaryData/entries``' allowlists; if that
///    copy cannot be written or does not pass, it is written again
///    without them.
///
/// On the iOS 27 Simulator, step 1 cleans JPEG in both modes and HEIC and
/// TIFF for ``StripMode/locationOnly``; HEIC with an XMP item, TIFF with
/// ``StripMode/allMetadata``, PNG, and GIF (which ImageIO refuses to copy)
/// need step 3. A re-encoded copy contains only the primary image, so the
/// extra frames of an animated image are dropped, and so are auxiliary
/// images for formats other than JPEG and HEIC. ``StripResult`` reports
/// which auxiliary data was kept. A Live Photo is cleaned as its still
/// image only; its video is not part of the copy.
public enum PhotoMetadataStripper {
    /// The largest image, in pixels, the share extension decodes and
    /// encodes again (step 3). Measured with ImageIO, a full-quality HEIC
    /// re-encode peaks near 138 MB at 12 MP and 495 MB at 48 MP, above the
    /// extension's limit of about 120 MB, while the lossless copy (step 1)
    /// stays under 40 MB even at 48 MP. A larger image that needs a
    /// re-encode is finished in the app, never reduced: a privacy tool's
    /// copy keeps the original's size.
    public static let shareExtensionReencodePixelLimit = 4_000_000

    /// Writes a cleaned copy of the image at `input` into
    /// `outputDirectory`.
    ///
    /// The copy is named after the original plus " (clean)", with the
    /// extension of the format written, e.g. "IMG_0001 (clean).HEIC". When
    /// that name is taken, a number is added; existing files, including
    /// the original, are never overwritten.
    ///
    /// - Parameter maxReencodePixels: The largest image to decode and encode
    ///   again when the lossless copy does not pass, or `nil` for no limit.
    ///   The share extension passes ``shareExtensionReencodePixelLimit``.
    ///   The decision is made after the lossless attempt, which decodes
    ///   nothing, and before any decode: whether that attempt passes
    ///   depends on the format (JPEG passes; HEIC with an XMP item, PNG and
    ///   GIF need the re-encode), and the size comes from the file's
    ///   properties.
    /// - Throws: ``PhotoPrivacyError`` when the input cannot be read or is
    ///   not a supported image, the copy cannot be written, or the
    ///   requested metadata could not be removed;
    ///   ``PhotoPrivacyError/needsAppToClean(name:)`` when a re-encode is
    ///   needed for an image over `maxReencodePixels`.
    public static func strip(_ input: URL, mode: StripMode, outputDirectory: URL, maxReencodePixels: Int? = nil) throws -> StripResult {
        let name = input.lastPathComponent
        let source = try ImageFile.openSource(at: input)
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any] ?? [:]
        let metadata = CGImageSourceCopyMetadataAtIndex(source, index, options)
        guard let sourceType = CGImageSourceGetType(source) as String? else {
            throw PhotoPrivacyError.notAnImage(name: name)
        }

        let original = Appearance(properties: properties)
        let before = ImageMetadataSummary(properties: properties, metadata: metadata)
        // Only which kinds are there: their data is not copied here.
        let originalAuxiliary = AuxiliaryData.presentKinds(in: source, at: index)

        // Every attempt is written into a private staging folder that is
        // always deleted, because ImageIO can leave partial files behind
        // when a write fails. Only a copy that passes the check is moved
        // to its final name.
        let staging = outputDirectory.appending(path: ".PhotoPrivacy-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            throw PhotoPrivacyError.couldNotWrite(name: name)
        }
        defer { try? FileManager.default.removeItem(at: staging) }

        // 1. Lossless copy. Each write runs in its own autorelease pool so
        // ImageIO has released the destination before the file is read.
        let losslessURL = staging.appending(path: "lossless")
        let copied = autoreleasepool {
            copyLosslessly(source, to: losslessURL, typeIdentifier: sourceType, mode: mode, original: original, metadata: metadata)
        }
        if copied, case .clean(let after, let keptAuxiliary) = check(losslessURL, mode: mode, original: original) {
            return StripResult(
                outputURL: try moveIntoPlace(losslessURL, for: input, typeIdentifier: sourceType, in: outputDirectory),
                removed: before.categories.subtracting(after.categories),
                wasReencoded: false,
                before: before,
                after: after,
                keptAuxiliary: keptAuxiliary,
                removedAuxiliary: originalAuxiliary.subtracting(keptAuxiliary)
            )
        }

        // 2. Re-encode, in the original format when ImageIO can write it.
        // Refused before decoding when the image is over the caller's
        // limit; an unknown size counts as over it.
        if let maxReencodePixels {
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
            if width <= 0 || height <= 0 || width * height > maxReencodePixels {
                throw PhotoPrivacyError.needsAppToClean(name: name)
            }
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, index, options) else {
            throw PhotoPrivacyError.notAnImage(name: name)
        }
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        var candidates = writable.contains(sourceType) ? [sourceType] : []
        if !candidates.contains(UTType.jpeg.identifier) {
            candidates.append(UTType.jpeg.identifier)
        }

        // The original's auxiliary images with reduced metadata, to add
        // back where the format allows it.
        let auxiliary = AuxiliaryData.cleanedItems(from: source, at: index)

        // JPEG is only a fallback for when the original format cannot be
        // written; a copy that fails the check is not retried as JPEG.
        for (attempt, typeIdentifier) in candidates.enumerated() {
            // With auxiliary images first, then without them, so a map that
            // cannot be written or cleaned is dropped rather than failing
            // the whole photo.
            let withAuxiliary = supportsAuxiliaryData(typeIdentifier) && !auxiliary.isEmpty
            let auxiliaryAttempts: [[AuxiliaryData.Item]] = withAuxiliary ? [auxiliary, []] : [[]]

            for (auxiliaryAttempt, items) in auxiliaryAttempts.enumerated() {
                let url = staging.appending(path: "reencoded-\(attempt)-\(auxiliaryAttempt)")
                let written = autoreleasepool {
                    reencode(image, to: url, typeIdentifier: typeIdentifier, mode: mode, original: original, properties: properties, auxiliary: items)
                }
                guard written else { continue }

                switch check(url, mode: mode, original: original) {
                case .clean(let after, let keptAuxiliary):
                    return StripResult(
                        outputURL: try moveIntoPlace(url, for: input, typeIdentifier: typeIdentifier, in: outputDirectory),
                        removed: before.categories.subtracting(after.categories),
                        wasReencoded: true,
                        before: before,
                        after: after,
                        keptAuxiliary: keptAuxiliary,
                        removedAuxiliary: originalAuxiliary.subtracting(keptAuxiliary)
                    )
                case .metadataRemains where !items.isEmpty:
                    // Try again without the auxiliary images.
                    continue
                case .metadataRemains:
                    throw PhotoPrivacyError.metadataRemains(name: name)
                case .appearanceChanged:
                    throw PhotoPrivacyError.couldNotWrite(name: name)
                }
            }
        }
        throw PhotoPrivacyError.couldNotWrite(name: name)
    }

    /// Moves a checked copy from the staging folder to its final name in
    /// `directory`. The move fails rather than replace an existing file,
    /// so a name taken in the meantime moves on to the next number.
    private static func moveIntoPlace(_ staged: URL, for input: URL, typeIdentifier: String, in directory: URL) throws -> URL {
        for _ in 0..<100 {
            let destination = outputURL(for: input, typeIdentifier: typeIdentifier, in: directory)
            do {
                try FileManager.default.moveItem(at: staged, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                break
            }
        }
        throw PhotoPrivacyError.couldNotWrite(name: input.lastPathComponent)
    }

    // MARK: - Writing

    /// Copies the image data unchanged and rewrites only its metadata.
    /// Returns whether ImageIO reported success.
    private static func copyLosslessly(
        _ source: CGImageSource,
        to url: URL,
        typeIdentifier: String,
        mode: StripMode,
        original: Appearance,
        metadata: CGImageMetadata?
    ) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, typeIdentifier as CFString, 1, nil) else {
            return false
        }

        // Without replacement metadata ImageIO drops the orientation too,
        // so both modes pass the complete set of tags to keep.
        let replacement: CGMutableImageMetadata
        var options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
        switch mode {
        case .locationOnly:
            // Everything except location tags.
            replacement = metadata.flatMap { CGImageMetadataCreateMutableCopy($0) } ?? CGImageMetadataCreateMutable()
            LocationMetadata.removeTags(from: replacement)
        case .allMetadata:
            // Only the orientation, and no XMP packet at all.
            replacement = CGImageMetadataCreateMutable()
            if let orientation = original.orientation {
                CGImageMetadataSetValueMatchingImageProperty(
                    replacement,
                    kCGImagePropertyTIFFDictionary,
                    kCGImagePropertyTIFFOrientation,
                    orientation as CFNumber
                )
            }
            options[kCGImageMetadataShouldExcludeXMP] = true
        }
        options[kCGImageDestinationMetadata] = replacement

        return CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil)
    }

    /// Encodes `image` at maximum quality with only the metadata `mode`
    /// allows. Returns whether the file was written.
    private static func reencode(
        _ image: CGImage,
        to url: URL,
        typeIdentifier: String,
        mode: StripMode,
        original: Appearance,
        properties: [CFString: Any],
        auxiliary: [AuxiliaryData.Item]
    ) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, typeIdentifier as CFString, 1, nil) else {
            return false
        }

        var imageProperties: [CFString: Any]
        switch mode {
        case .locationOnly:
            // Every property except the location ones.
            imageProperties = LocationMetadata.removingLocation(from: properties)
        case .allMetadata:
            imageProperties = [:]
        }

        // Some writers read the orientation from the top level and others
        // from the TIFF dictionary, so it goes in both.
        if let orientation = original.orientation {
            imageProperties[kCGImagePropertyOrientation] = orientation
            var tiff = imageProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            tiff[kCGImagePropertyTIFFOrientation] = orientation
            imageProperties[kCGImagePropertyTIFFDictionary] = tiff
        }
        imageProperties[kCGImageDestinationLossyCompressionQuality] = 1.0

        // JPEG has no transparency; flatten onto white rather than black.
        if typeIdentifier == UTType.jpeg.identifier {
            imageProperties[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }

        CGImageDestinationAddImage(destination, image, imageProperties as CFDictionary)

        // Auxiliary images belong to the image added last, so they are
        // added after it (CGImageDestinationAddAuxiliaryDataInfo,
        // CGImageDestination.h).
        for item in auxiliary {
            CGImageDestinationAddAuxiliaryDataInfo(destination, item.entry.type, item.info as CFDictionary)
        }
        return CGImageDestinationFinalize(destination)
    }

    /// Whether ImageIO can store auxiliary images in this format: JPEG and
    /// HEIF, per CGImageDestination.h. DNG is never written here.
    static func supportsAuxiliaryData(_ typeIdentifier: String) -> Bool {
        guard let type = UTType(typeIdentifier) else { return false }
        return type.conforms(to: .jpeg) || type.conforms(to: .heif) || type.conforms(to: .heic)
    }

    // MARK: - Checking

    /// The properties that decide how an image looks, which a cleaned copy
    /// must keep.
    struct Appearance: Equatable {
        /// The EXIF orientation, 1 to 8, when the file records one.
        let orientation: Int?
        /// The name of the embedded color profile.
        let profileName: String?

        init(properties: [CFString: Any]) {
            orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
            profileName = properties[kCGImagePropertyProfileName] as? String
        }

        /// Whether `copy` looks like the original: the same orientation,
        /// with a missing value meaning the default of 1, and the same
        /// color profile when the original names one.
        func isPreserved(by copy: Appearance) -> Bool {
            (copy.orientation ?? 1) == (orientation ?? 1)
                && (profileName == nil || copy.profileName == profileName)
        }
    }

    enum CheckResult {
        /// The copy passed; with the primary image's summary and the
        /// auxiliary data it carries.
        case clean(ImageMetadataSummary, Set<AuxiliaryKind>)
        case metadataRemains
        case appearanceChanged
    }

    /// Reads a written copy back and checks that every image in it, and
    /// every auxiliary image attached to them, is free of the metadata
    /// `mode` removes, and that its primary image looks like the original.
    static func check(_ url: URL, mode: StripMode, original: Appearance) -> CheckResult {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options), CGImageSourceGetCount(source) > 0 else {
            return .appearanceChanged
        }

        let primary = CGImageSourceGetPrimaryImageIndex(source)
        var primarySummary: ImageMetadataSummary?
        var primaryAppearance: Appearance?
        for index in 0..<CGImageSourceGetCount(source) {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any] ?? [:]
            let summary = ImageMetadataSummary(
                properties: properties,
                metadata: CGImageSourceCopyMetadataAtIndex(source, index, options)
            )
            if !summary.categories.isDisjoint(with: mode.categoriesToRemove) {
                return .metadataRemains
            }
            if index == primary {
                primarySummary = summary
                primaryAppearance = Appearance(properties: properties)
            }
        }

        // Auxiliary images carry their own metadata, which a lossless copy
        // keeps as it was.
        guard AuxiliaryData.isClean(source, mode: mode) else {
            return .metadataRemains
        }

        guard let primarySummary, let primaryAppearance, original.isPreserved(by: primaryAppearance) else {
            return .appearanceChanged
        }
        return .clean(primarySummary, AuxiliaryData.kinds(in: source, at: primary))
    }

    // MARK: - Naming

    /// A file URL in `directory` for the cleaned copy of `input` that
    /// does not exist yet.
    static func outputURL(for input: URL, typeIdentifier: String, in directory: URL) -> URL {
        let base = input.deletingPathExtension().lastPathComponent + " (clean)"
        let pathExtension = fileExtension(for: input, typeIdentifier: typeIdentifier)
        let original = input.standardizedFileURL

        var number = 1
        while true {
            let name = number == 1 ? base : "\(base) \(number)"
            let candidate = directory.appending(path: name).appendingPathExtension(pathExtension)
            if candidate.standardizedFileURL != original,
               !FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
                return candidate
            }
            number += 1
        }
    }

    /// The original's extension when it matches the written format, so
    /// "IMG_0001.HEIC" stays ".HEIC"; otherwise the format's usual one.
    static func fileExtension(for input: URL, typeIdentifier: String) -> String {
        let type = UTType(typeIdentifier) ?? .jpeg
        let existing = input.pathExtension
        if !existing.isEmpty, let existingType = UTType(filenameExtension: existing), existingType.conforms(to: type) {
            return existing
        }
        if type == .jpeg { return "jpg" }
        return type.preferredFilenameExtension ?? "jpg"
    }
}
