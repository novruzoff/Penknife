import CoreGraphics
import Foundation
import ImageIO
import PhotoMetadata
import UniformTypeIdentifiers

/// Converts, resizes and compresses images with ImageIO.
///
/// Every output is a new encode of a downsampled decode:
/// `CGImageSourceCreateThumbnailAtIndex` (CGImageSource.h) with
/// `kCGImageSourceCreateThumbnailFromImageAlways`,
/// `kCGImageSourceCreateThumbnailWithTransform` and
/// `kCGImageSourceThumbnailMaxPixelSize` decodes straight to the output
/// size, applies the EXIF orientation to the pixels, and never enlarges.
/// No full-size bitmap is made unless the output is full size. The decode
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
public enum ImageProcessor {
    /// Added to the source's base name, e.g. "IMG_0001-penknife.jpg".
    public static let fileSuffix = "-penknife"

    /// The lowest quality a target-size search tries.
    public static let lowestTargetQuality = 0.1

    /// The most encodes one target-size search makes.
    public static let maxTargetEncodes = 8

    /// The largest output, in pixels, the share extension makes. 16 MP of
    /// 8-bit RGBA is 64 MB, which leaves room for the encoder within the
    /// extension's memory limit; larger outputs fail with
    /// ``ImageToolsError/tooLargeForShareSheet(name:megapixels:)`` before
    /// anything is decoded.
    public static let shareExtensionPixelBudget = 16_000_000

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
        var usedNames: Set<String> = []
        return files.map { file in
            // Release each image's decode before the next one starts.
            autoreleasepool {
                Result {
                    try process(file, options: options, outputDirectory: outputDirectory, pixelBudget: pixelBudget, usedNames: &usedNames)
                }
            }
        }
    }

    // MARK: - One image

    /// Processes one image into `outputDirectory`.
    ///
    /// - Parameter usedNames: Lower-cased file names already given out in
    ///   this batch; the new name is added.
    /// - Throws: ``ImageToolsError``.
    public static func process(
        _ file: URL,
        options rawOptions: ImageToolsOptions,
        outputDirectory: URL,
        pixelBudget: Int? = nil,
        usedNames: inout Set<String>
    ) throws -> ImageToolsResult {
        let options = rawOptions.sanitized
        let name = file.lastPathComponent
        let source = try openSource(file)
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] ?? [:]
        guard let sourceType = (CGImageSourceGetType(source) as String?).flatMap(UTType.init),
              let storedWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let storedHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              storedWidth > 0, storedHeight > 0
        else { throw ImageToolsError.notAnImage(name: name) }

        var flags: Set<ImageToolsResult.Flag> = [.reencoded]

        // The upright size: orientations 5 to 8 swap width and height.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let (width, height) = (5...8).contains(orientation) ? (storedHeight, storedWidth) : (storedWidth, storedHeight)
        let longEdge = max(width, height)

        // Never enlarge.
        let requested = options.resize.requestedScale(width: width, height: height)
        if requested > 1 { flags.insert(.notEnlarged) }
        let targetLongEdge = max(1, min(longEdge, Int((Double(longEdge) * min(requested, 1)).rounded())))
        if targetLongEdge < longEdge { flags.insert(.resized) }

        // Refuse before decoding when the output would not fit the budget.
        let scale = Double(targetLongEdge) / Double(longEdge)
        let expectedPixels = Int((Double(width) * scale).rounded()) * Int((Double(height) * scale).rounded())
        if let pixelBudget, expectedPixels > pixelBudget {
            throw ImageToolsError.tooLargeForShareSheet(name: name, megapixels: Int((Double(expectedPixels) / 1_000_000).rounded(.up)))
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: targetLongEdge,
            kCGImageSourceShouldCache: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnailOptions as CFDictionary) else {
            throw ImageToolsError.notAnImage(name: name)
        }

        // What the source carries that the output cannot.
        let auxiliary = AuxiliaryKind.present(at: file)
        if auxiliary.contains(.hdrGainMap) { flags.insert(.hdrNotKept) }
        if auxiliary.contains(.depth) || auxiliary.contains(.matte) { flags.insert(.depthNotKept) }

        let outputType = resolvedType(options.format, source: sourceType)
        var imageProperties = metadata(from: properties, removeLocation: options.removeLocation)

        // JPEG has no alpha channel: fill transparency with white rather
        // than let it turn black.
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) ?? hasAlphaChannel(image)
        if outputType.conforms(to: .jpeg), hasAlpha {
            imageProperties[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
            flags.insert(.alphaFlattened)
        }

        if options.removeLocation, hadLocation(file: file, properties: properties) {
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
            guard encode(image, to: url, type: outputType, properties: imageProperties, quality: lossy ? quality : nil) else {
                throw ImageToolsError.couldNotWrite(name: name)
            }
            encoded = (url, lossy ? quality : nil)
        case .targetSize(let bytes):
            if lossy {
                guard let found = searchQuality(image, type: outputType, properties: imageProperties, targetBytes: bytes, in: staging) else {
                    throw ImageToolsError.couldNotWrite(name: name)
                }
                if !found.reached { flags.insert(.targetSizeNotReached) }
                encoded = (found.url, found.quality)
            } else {
                let url = staging.appending(path: "encoded")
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
        guard FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw ImageToolsError.unreadableFile(name: name) }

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

    /// Whether the image's pixels include alpha.
    static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Whether the source records where it was taken: GPS (in the
    /// properties or XMP, as Photo Privacy reads it) or IPTC place fields.
    static func hadLocation(file: URL, properties: [CFString: Any]) -> Bool {
        if (try? ImageMetadataSummary.read(from: file))?.hasLocation == true { return true }
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        return iptc.keys.contains(where: isIPTCLocationKey)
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

    /// The metadata to write: the source's EXIF, EXIF Aux, TIFF and IPTC
    /// dictionaries, and GPS unless `removeLocation`. Everything that no
    /// longer describes the new image is dropped: orientation becomes 1
    /// because it is applied to the pixels, and stored pixel dimensions and
    /// subject positions refer to the old pixels. Maker notes are never
    /// copied.
    static func metadata(from properties: [CFString: Any], removeLocation: Bool) -> [CFString: Any] {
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

        if var iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            if removeLocation {
                for key in iptc.keys where isIPTCLocationKey(key) {
                    iptc[key] = nil
                }
            }
            if !iptc.isEmpty { output[kCGImagePropertyIPTCDictionary] = iptc }
        }

        if !removeLocation, let gps = properties[kCGImagePropertyGPSDictionary] {
            output[kCGImagePropertyGPSDictionary] = gps
        }
        return output
    }

    /// IPTC fields that name a place: city, sublocation, province or
    /// state, country code and name (CGImageProperties.h), and any key
    /// that mentions a location, such as the IPTC Extension location
    /// structures.
    static func isIPTCLocationKey(_ key: CFString) -> Bool {
        let places: Set<String> = [
            kCGImagePropertyIPTCCity as String,
            kCGImagePropertyIPTCSubLocation as String,
            kCGImagePropertyIPTCProvinceState as String,
            kCGImagePropertyIPTCCountryPrimaryLocationCode as String,
            kCGImagePropertyIPTCCountryPrimaryLocationName as String,
        ]
        let key = key as String
        return places.contains(key) || key.localizedCaseInsensitiveContains("location")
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

    /// Finds the highest quality whose file is at most `targetBytes`.
    ///
    /// The first encode uses ``lowestTargetQuality``: if even that is too
    /// large, the target cannot be reached and that smallest file is the
    /// closest result. Otherwise the remaining encodes bisect between it
    /// and 1, keeping the best file that fits. At most
    /// ``maxTargetEncodes`` encodes in total; each attempt is a file, so
    /// no encoded data is held in memory.
    static func searchQuality(
        _ image: CGImage,
        type: UTType,
        properties: [CFString: Any],
        targetBytes: Int,
        in staging: URL
    ) -> (url: URL, quality: Double, reached: Bool)? {
        let lowestURL = staging.appending(path: "attempt-0")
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
