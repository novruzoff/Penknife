import CoreGraphics
import Foundation
import ImageIO
import PenknifeCore
import PhotoMetadata
import UniformTypeIdentifiers

/// Converts, resizes and compresses images with ImageIO.
///
/// Every output is a new encode of a downsampled decode:
/// `CGImageSourceCreateThumbnailAtIndex` (CGImageSource.h) with
/// `kCGImageSourceCreateThumbnailFromImageAlways`,
/// `kCGImageSourceCreateThumbnailWithTransform` and
/// `kCGImageSourceThumbnailMaxPixelSize` decodes to the output size,
/// applies the EXIF orientation to the pixels, and never enlarges. ImageIO
/// can skip most of the full-size decode only when the output is at most
/// half the source's size (see ``ShareSheetSizeLimit``). The decode
/// keeps the source's color space, so a Display P3 photo stays P3.
///
/// What is not carried over, and why:
/// - HDR gain maps. The thumbnail decode is SDR (an HDR decode request has
///   no effect on it), and a gain map cannot be re-attached reliably to a
///   rotated or scaled image, so outputs are SDR (``ImageToolsResult/Flag/hdrNotKept``).
/// - Depth data and Portrait mattes, for the same reason
///   (``ImageToolsResult/Flag/depthNotKept``).
/// - Maker notes, which are private camera data that describe the
///   original capture, never this new image.
/// - XMP-only fields; the EXIF, TIFF and IPTC dictionaries are kept.
///
/// Images are processed one at a time, so only one decoded image is in
/// memory, which matters in the share extension.
///
/// Processing is synchronous, but it stops when its task is cancelled:
/// ``process(_:options:outputDirectory:pixelBudget:auxiliary:usedNames:)``
/// checks after the decode, before each encode and before the read-back,
/// so a run whose result is no longer wanted releases its decode early.
public enum ImageProcessor {
    /// Added to the source's base name, e.g. "IMG_0001-penknife.jpg".
    public static let fileSuffix = "-penknife"

    /// The lowest quality a target-size search tries.
    public static let lowestTargetQuality = 0.1

    /// The most encodes one target-size search makes.
    public static let maxTargetEncodes = 8

    /// The largest output, in pixels, the share extension makes in any
    /// format: the JPEG budget, the largest in
    /// ``ShareSheetSizeLimit/budget(forOutput:)``. Each format has its own,
    /// smaller or equal budget, because the encoders need different
    /// amounts of memory beside the decoded bitmap.
    ///
    /// Decoded images cost 4 bytes per pixel however small the file is, and
    /// the system ends an extension that goes over its memory limit, which
    /// is far below an app's. Larger outputs fail with
    /// ``ImageToolsError/tooLargeForShareSheet(name:megapixels:)`` before
    /// anything is decoded.
    ///
    /// This limits the output, not the decode. An image over the budget
    /// uses the largest power-of-two reduction that fits, so ImageIO can
    /// decode it subsampled; ``ShareSheetSizeLimit`` explains why and
    /// records the memory measured.
    public static let shareExtensionPixelBudget = ShareSheetSizeLimit.budget(forOutput: .jpeg)

    // MARK: - Batch

    /// Processes `files` in order, one at a time. A failure affects only
    /// its own image. Output names are unique within the batch and never
    /// replace an existing file.
    ///
    /// - Parameter pixelBudget: The largest output, in pixels, to make;
    ///   `nil` for no limit.
    public static func process(
        _ files: [URL],
        options: ImageToolsOptions,
        outputDirectory: URL,
        pixelBudget: Int? = nil
    ) -> [Result<ImageToolsResult, any Error>] {
        process(files, optionsForFile: { _ in options }, outputDirectory: outputDirectory, pixelBudget: pixelBudget)
    }

    /// Processes `files` in order like ``process(_:options:outputDirectory:pixelBudget:)``,
    /// with options chosen per file, e.g. the share sheet's per-image
    /// reduction (``ShareSheetSizeLimit/effectiveOptions(for:size:)``).
    public static func process(
        _ files: [URL],
        optionsForFile: (URL) -> ImageToolsOptions,
        outputDirectory: URL,
        pixelBudget: Int? = nil
    ) -> [Result<ImageToolsResult, any Error>] {
        var usedNames: Set<String> = []
        return files.map { file in
            // Release each image's decode before the next one starts.
            autoreleasepool {
                Result {
                    try process(file, options: optionsForFile(file), outputDirectory: outputDirectory, pixelBudget: pixelBudget, usedNames: &usedNames)
                }
            }
        }
    }

    // MARK: - One image

    /// Processes one image into `outputDirectory`.
    ///
    /// - Parameters:
    ///   - auxiliary: The auxiliary data the file carries, when already
    ///   read with ``sourceInfo(of:)``; `nil` reads it here.
    ///   - usedNames: Lower-cased file names already given out in this
    ///   batch; the new name is added.
    /// - Throws: ``ImageToolsError``, or `CancellationError` when the
    ///   current task is cancelled. A cancelled call leaves nothing in
    ///   `outputDirectory`: attempts live in a staging folder that is
    ///   always deleted, and only a finished file is moved into place.
    public static func process(
        _ file: URL,
        options rawOptions: ImageToolsOptions,
        outputDirectory: URL,
        pixelBudget: Int? = nil,
        auxiliary knownAuxiliary: Set<AuxiliaryKind>? = nil,
        usedNames: inout Set<String>
    ) throws -> ImageToolsResult {
        let options = rawOptions.sanitized
        let name = file.lastPathComponent
        let source = try openSource(file)
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] ?? [:]
        guard let sourceType = (CGImageSourceGetType(source) as String?).flatMap(UTType.init),
              let size = uprightSize(properties)
        else { throw ImageToolsError.notAnImage(name: name) }

        var flags: Set<ImageToolsResult.Flag> = [.reencoded]

        // Never enlarge.
        if options.resize.requestedScale(width: size.width, height: size.height) > 1 { flags.insert(.notEnlarged) }
        let targetLongEdge = options.resize.targetLongEdge(for: size)
        if targetLongEdge < size.longEdge { flags.insert(.resized) }

        // Refuse before decoding when the output would not fit the budget.
        let expectedPixels = options.resize.outputPixelCount(for: size)
        if let pixelBudget, expectedPixels > pixelBudget {
            throw ImageToolsError.tooLargeForShareSheet(name: name, megapixels: Int((Double(expectedPixels) / 1_000_000).rounded(.up)))
        }

        // What the source carries that the output cannot. Read before the
        // decode, and from the file's description rather than by copying
        // the auxiliary images, so no gain map is in memory with the decode.
        let auxiliary = knownAuxiliary ?? AuxiliaryKind.present(in: source, at: index)
        if auxiliary.contains(.hdrGainMap) { flags.insert(.hdrNotKept) }
        if auxiliary.contains(.depth) || auxiliary.contains(.matte) { flags.insert(.depthNotKept) }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: targetLongEdge,
            kCGImageSourceShouldCache: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnailOptions as CFDictionary) else {
            throw ImageToolsError.notAnImage(name: name)
        }
        try Task.checkCancellation()

        let outputType = resolvedType(options.format, source: sourceType)
        var imageProperties = metadata(from: properties, removeLocation: options.removeLocation)

        // JPEG has no alpha channel: fill transparency with white rather
        // than let it turn black. The fill changes nothing where pixels are
        // opaque, so it also covers a decode that merely has an alpha
        // channel; the note is shown only when the source says it has alpha.
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) ?? hasAlphaChannel(image)
        if outputType.conforms(to: .jpeg), hasAlpha {
            imageProperties[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }
        if reportsAlphaFlattened(sourceProperties: properties, outputType: outputType) {
            flags.insert(.alphaFlattened)
        }

        if options.removeLocation, hadLocation(file: file) {
            flags.insert(.locationRemoved)
        }

        // Every attempt is written into a staging folder that is always
        // deleted; only the chosen file is moved to its final name.
        let staging = outputDirectory.appending(path: ".ImageTools-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            throw ImageToolsError.couldNotWrite(name: name)
        }
        defer { try? FileManager.default.removeItem(at: staging) }

        let lossy = isLossy(outputType)
        if !lossy { flags.insert(.qualityIgnored) }
        let encoded: (url: URL, quality: Double?)
        switch options.compression {
        case .quality(let quality):
            let url = staging.appending(path: "encoded")
            try Task.checkCancellation()
            guard encode(image, to: url, type: outputType, properties: imageProperties, quality: lossy ? quality : nil) else {
                throw ImageToolsError.couldNotWrite(name: name)
            }
            // Same format and size as the source: the copy is never larger.
            // A high quality can encode far above how the photo was saved
            // (an iPhone HEIC at 1.0 grows about 3.5×), so then the Target
            // Size search finds the best quality that fits the original's
            // size. A format change (e.g. HEIC to PNG) may grow.
            let originalBytes = fileSize(file)
            if lossy, outputType == sourceType, !flags.contains(.resized), fileSize(url) > originalBytes,
               let found = try searchQuality(image, type: outputType, properties: imageProperties, targetBytes: originalBytes, in: staging) {
                encoded = (found.url, found.quality)
            } else {
                encoded = (url, lossy ? quality : nil)
            }
        case .targetSize(let bytes):
            if lossy {
                guard let found = try searchQuality(image, type: outputType, properties: imageProperties, targetBytes: bytes, in: staging) else {
                    throw ImageToolsError.couldNotWrite(name: name)
                }
                if !found.reached { flags.insert(.targetSizeNotReached) }
                encoded = (found.url, found.quality)
            } else {
                let url = staging.appending(path: "encoded")
                try Task.checkCancellation()
                guard encode(image, to: url, type: outputType, properties: imageProperties, quality: nil) else {
                    throw ImageToolsError.couldNotWrite(name: name)
                }
                if fileSize(url) > bytes { flags.insert(.targetSizeNotReached) }
                encoded = (url, nil)
            }
        }

        // Location removal is checked on read-back with Photo Privacy's
        // verified stripper, including any auxiliary data. If something is
        // left, the stripper cleans the file; if it cannot, no copy is kept.
        var finalURL = encoded.url
        try Task.checkCancellation()
        if options.removeLocation, !PhotoMetadataStripper.isFree(of: .locationOnly, at: finalURL) {
            do {
                finalURL = try PhotoMetadataStripper.strip(finalURL, mode: .locationOnly, outputDirectory: staging).outputURL
            } catch {
                throw ImageToolsError.locationRemains(name: name)
            }
        }

        let destination = try moveIntoPlace(finalURL, for: file, type: outputType, in: outputDirectory, usedNames: &usedNames)
        return ImageToolsResult(
            outputURL: destination,
            format: outputType,
            pixelWidth: image.width,
            pixelHeight: image.height,
            byteSize: fileSize(destination),
            originalByteSize: fileSize(file),
            quality: encoded.quality,
            flags: flags
        )
    }

    // MARK: - Reading

    /// Opens a readable, complete, non-RAW image.
    static func openSource(_ url: URL) throws -> CGImageSource {
        let name = url.lastPathComponent
        // Missing, unreadable and empty files are caught before ImageIO,
        // whose error for them differs between iOS versions.
        switch InputFileCheck.problem(at: url) {
        case .unreadable: throw ImageToolsError.unreadableFile(name: name)
        case .empty: throw ImageToolsError.notAnImage(name: name)
        case nil: break
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ImageToolsError.unreadableFile(name: name)
        }

        guard let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init), type.conforms(to: .image) else {
            throw ImageToolsError.notAnImage(name: name)
        }
        // RAW decoding is slow and memory-hungry, and its look depends on
        // processing choices this tool does not offer.
        if type.conforms(to: .rawImage) {
            throw ImageToolsError.rawImage(name: name)
        }
        guard CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete else {
            throw ImageToolsError.notAnImage(name: name)
        }
        return source
    }

    /// The upright size of the primary image of the file at `url`, read
    /// without decoding it; `nil` when it cannot be read.
    public static func pixelSize(of url: URL) -> ImagePixelSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] ?? [:]
        return uprightSize(properties)
    }

    /// What Image Tools needs to know about a source before converting it,
    /// read once per image without decoding it.
    public struct SourceInfo: Sendable, Hashable {
        /// The upright size of the primary image.
        public let pixelSize: ImagePixelSize
        /// The auxiliary data attached to the primary image, read as
        /// ``AuxiliaryKind/present(in:at:)`` reads it.
        public let auxiliary: Set<AuxiliaryKind>
        /// The file's image format, which "Original" keeps and which sets
        /// the share sheet's budget for it.
        public var type: UTType? = nil
    }

    /// The size and auxiliary data of the primary image of the file at
    /// `url`, without decoding it; `nil` when it cannot be read.
    public static func sourceInfo(of url: URL) -> SourceInfo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] ?? [:]
        guard let size = uprightSize(properties) else { return nil }
        return SourceInfo(
            pixelSize: size,
            auxiliary: AuxiliaryKind.present(in: source, at: index),
            type: (CGImageSourceGetType(source) as String?).flatMap(UTType.init)
        )
    }

    /// The size an image has once orientated: orientations 5 to 8 swap
    /// width and height.
    private static func uprightSize(_ properties: [CFString: Any]) -> ImagePixelSize? {
        guard let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (5...8).contains(orientation)
            ? ImagePixelSize(width: height, height: width)
            : ImagePixelSize(width: width, height: height)
    }

    /// Whether a copy should say that transparent areas were filled: the
    /// source records alpha (`kCGImagePropertyHasAlpha`, CGImageProperties.h)
    /// and the output is JPEG, which cannot keep it. A source that does not
    /// record alpha, such as a camera JPEG whose decode has an alpha channel
    /// that is fully opaque, gets no note.
    static func reportsAlphaFlattened(sourceProperties: [CFString: Any], outputType: UTType) -> Bool {
        outputType.conforms(to: .jpeg) && (sourceProperties[kCGImagePropertyHasAlpha] as? Bool) == true
    }

    /// Whether the image's pixels include alpha.
    static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Whether the source records where it was taken, as Photo Privacy
    /// reads it.
    static func hadLocation(file: URL) -> Bool {
        (try? ImageMetadataSummary.read(from: file))?.hasLocation == true
    }

    // MARK: - Writing

    /// The type written for `format`. "Original" keeps the source type when
    /// `CGImageDestinationCopyTypeIdentifiers` (CGImageDestination.h) lists
    /// it as writable, and falls back to JPEG otherwise.
    static func resolvedType(_ format: ImageToolsOptions.Format, source: UTType) -> UTType {
        switch format {
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .png: return .png
        case .original:
            let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
            return writable.contains(source.identifier) ? source : .jpeg
        }
    }

    /// Whether `kCGImageDestinationLossyCompressionQuality` affects this
    /// format. JPEG, HEIC/HEIF and AVIF are lossy; PNG, TIFF and the rest
    /// are written losslessly here.
    static func isLossy(_ type: UTType) -> Bool {
        type.conforms(to: .jpeg) || type.conforms(to: .heic) || type.conforms(to: .heif)
            || UTType("public.avif").map { type.conforms(to: $0) } == true
    }

    /// The metadata to write: the source's EXIF, EXIF Aux, TIFF, IPTC and
    /// GPS dictionaries, without what ``LocationMetadata`` counts as
    /// location when `removeLocation`. Everything that no longer describes
    /// the new image is dropped: orientation becomes 1 because it is
    /// applied to the pixels, and stored pixel dimensions and subject
    /// positions refer to the old pixels. Maker notes are never copied.
    static func metadata(from source: [CFString: Any], removeLocation: Bool) -> [CFString: Any] {
        let properties = removeLocation ? LocationMetadata.removingLocation(from: source) : source
        var output: [CFString: Any] = [kCGImagePropertyOrientation: 1]

        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            for key in [kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension,
                        kCGImagePropertyExifSubjectArea, kCGImagePropertyExifSubjectLocation] {
                exif[key] = nil
            }
            output[kCGImagePropertyExifDictionary] = exif
        }
        if let exifAux = properties[kCGImagePropertyExifAuxDictionary] {
            output[kCGImagePropertyExifAuxDictionary] = exifAux
        }

        var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        for key in [kCGImagePropertyTIFFTileWidth, kCGImagePropertyTIFFTileLength] {
            tiff[key] = nil
        }
        tiff[kCGImagePropertyTIFFOrientation] = 1
        output[kCGImagePropertyTIFFDictionary] = tiff

        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any], !iptc.isEmpty {
            output[kCGImagePropertyIPTCDictionary] = iptc
        }

        if let gps = properties[kCGImagePropertyGPSDictionary] {
            output[kCGImagePropertyGPSDictionary] = gps
        }
        return output
    }

    /// Encodes `image` into `url`. `quality` goes to
    /// `kCGImageDestinationLossyCompressionQuality` (CGImageDestination.h)
    /// and is `nil` for lossless formats. Returns whether it was written.
    static func encode(_ image: CGImage, to url: URL, type: UTType, properties: [CFString: Any], quality: Double?) -> Bool {
        autoreleasepool {
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
                return false
            }
            var options = properties
            if let quality {
                options[kCGImageDestinationLossyCompressionQuality] = quality
            }
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
            return CGImageDestinationFinalize(destination)
        }
    }

    /// Finds the highest quality whose file is at most `targetBytes`; the
    /// file is never larger than the target unless even the lowest quality
    /// is.
    ///
    /// Full quality is tried first: when it fits, as it usually does for a
    /// target at or above the source's size, it is the result. Otherwise
    /// the next encode uses ``lowestTargetQuality``: if even that is too
    /// large, the target cannot be reached and that smallest file is the
    /// closest result. Otherwise the remaining encodes bisect between it
    /// and 1, keeping the best file that fits. At most one full-quality
    /// encode plus ``maxTargetEncodes``; each attempt is a file, so no
    /// encoded data is held in memory.
    ///
    /// - Throws: `CancellationError` before an attempt when the current
    ///   task is cancelled.
    static func searchQuality(
        _ image: CGImage,
        type: UTType,
        properties: [CFString: Any],
        targetBytes: Int,
        in staging: URL
    ) throws -> (url: URL, quality: Double, reached: Bool)? {
        let fullURL = staging.appending(path: "attempt-full")
        try Task.checkCancellation()
        if encode(image, to: fullURL, type: type, properties: properties, quality: 1), fileSize(fullURL) <= targetBytes {
            return (fullURL, 1, true)
        }

        let lowestURL = staging.appending(path: "attempt-0")
        try Task.checkCancellation()
        guard encode(image, to: lowestURL, type: type, properties: properties, quality: lowestTargetQuality) else {
            return nil
        }
        guard fileSize(lowestURL) <= targetBytes else {
            return (lowestURL, lowestTargetQuality, false)
        }

        var best = (url: lowestURL, quality: lowestTargetQuality)
        var low = lowestTargetQuality
        var high = 1.0
        for attempt in 1..<maxTargetEncodes {
            let quality = (low + high) / 2
            let url = staging.appending(path: "attempt-\(attempt)")
            try Task.checkCancellation()
            guard encode(image, to: url, type: type, properties: properties, quality: quality) else { continue }
            if fileSize(url) <= targetBytes {
                best = (url, quality)
                low = quality
            } else {
                high = quality
            }
        }
        return (best.url, best.quality, true)
    }

    // MARK: - Naming

    /// Moves `staged` to "<base>-penknife.<ext>" in `directory`, adding
    /// "-2", "-3" and so on when the name is used in this batch or exists.
    /// The move never replaces a file.
    static func moveIntoPlace(_ staged: URL, for input: URL, type: UTType, in directory: URL, usedNames: inout Set<String>) throws -> URL {
        let base = input.deletingPathExtension().lastPathComponent + fileSuffix
        let fileExtension = Self.fileExtension(for: input, type: type)
        for number in 1...1000 {
            let fileName = (number == 1 ? base : "\(base)-\(number)") + "." + fileExtension
            guard !usedNames.contains(fileName.lowercased()) else { continue }
            let destination = directory.appending(path: fileName)
            do {
                try FileManager.default.moveItem(at: staged, to: destination)
                usedNames.insert(fileName.lowercased())
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                break
            }
        }
        throw ImageToolsError.couldNotWrite(name: input.lastPathComponent)
    }

    /// The source's extension when it matches the written type, so
    /// "IMG_0001.HEIC" stays ".HEIC"; otherwise the type's usual one, with
    /// "jpg" for JPEG.
    static func fileExtension(for input: URL, type: UTType) -> String {
        let existing = input.pathExtension
        if !existing.isEmpty, let existingType = UTType(filenameExtension: existing), existingType.conforms(to: type) {
            return existing
        }
        if type.conforms(to: .jpeg) { return "jpg" }
        return type.preferredFilenameExtension ?? "img"
    }

    /// A file's size in bytes, 0 when it cannot be read.
    static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
