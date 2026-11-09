import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import PenknifeCore
import UniformTypeIdentifiers

/// A PDF to read, with its password when it has one. The password is only
/// held in memory; it is never written to settings or job files.
public struct PDFSource: Sendable, Hashable {
    public let url: URL
    public let password: String?

    public init(url: URL, password: String? = nil) {
        self.url = url
        self.password = password
    }

    public var name: String { url.lastPathComponent }
}

/// One page of an edited PDF: which page of the source, and how much to
/// turn it, in degrees clockwise (a multiple of 90).
public struct PageEdit: Sendable, Hashable {
    public let sourceIndex: Int
    public let rotation: Int

    public init(sourceIndex: Int, rotation: Int = 0) {
        self.sourceIndex = sourceIndex
        self.rotation = rotation
    }
}

/// What a PDF holds, read without changing it.
public struct PDFInfo: Sendable, Equatable {
    public let pageCount: Int
    public let byteSize: Int
    /// Whether the file is password-protected (whether or not it is open).
    public let isEncrypted: Bool
}

/// A PDF made by PDF Tools.
public struct PDFResult: Sendable, Equatable {
    public enum Flag: String, Sendable, CaseIterable {
        /// A compressed copy that came out no smaller than the original.
        case notSmaller
        /// Pages were flattened to images: their text is no longer text.
        case rasterized
        /// The source was password-protected; this copy is not.
        case passwordRemoved
    }

    public let url: URL
    public let pageCount: Int
    public let byteSize: Int
    /// The inputs' total pages and bytes, for "before and after".
    public let originalPageCount: Int
    public let originalByteSize: Int
    public let flags: Set<Flag>
    /// Inputs that were left out, by name, with the reason; images to PDF
    /// only, where one unreadable image does not stop the rest.
    public let skipped: [String: String]
}

/// Page sizes and margins for Images to PDF.
public struct ImagesToPDFOptions: Sendable, Codable, Hashable {
    public enum PageSize: String, Sendable, Codable, CaseIterable {
        /// Each page is the image's own size (from its DPI, 72 when the
        /// file records none), plus the margins.
        case fitImage
        /// ISO A4, 210 × 297 mm.
        case a4
        /// US Letter, 8.5 × 11 in.
        case usLetter
    }

    public enum Margin: String, Sendable, Codable, CaseIterable {
        case none, small, medium, large

        /// In points (1/72 in): 0, 1/4 in, 1/2 in, 1 in.
        public var points: CGFloat {
            switch self {
            case .none: 0
            case .small: 18
            case .medium: 36
            case .large: 72
            }
        }
    }

    public var pageSize: PageSize
    public var margin: Margin

    public init(pageSize: PageSize = .a4, margin: Margin = .small) {
        self.pageSize = pageSize
        self.margin = margin
    }
}

/// Image formats and resolutions for PDF to Images.
public struct PDFToImagesOptions: Sendable, Codable, Hashable {
    public enum Format: String, Sendable, Codable, CaseIterable {
        case png, jpeg
    }

    public var format: Format
    /// Dots per inch; one of ``resolutions``.
    public var dpi: Int

    public static let resolutions = [72, 150, 300]

    public init(format: Format = .png, dpi: Int = 150) {
        self.format = format
        self.dpi = Self.resolutions.contains(dpi) ? dpi : 150
    }

    private enum CodingKeys: String, CodingKey {
        case format, dpi
    }

    /// Stored options go through ``init(format:dpi:)``, so a saved
    /// resolution that isn't one of ``resolutions`` becomes 150 dpi.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            format: try container.decodeIfPresent(Format.self, forKey: .format) ?? .png,
            dpi: try container.decodeIfPresent(Int.self, forKey: .dpi) ?? 150
        )
    }
}

/// Merges, edits, converts and compresses PDFs with PDFKit and Core
/// Graphics.
///
/// Every output is written to a hidden staging file first and renamed when
/// complete, so a failure or cancellation never leaves a partial file.
/// Work checks `Task.isCancelled` between pages and reports progress.
public enum PDFProcessor {
    /// Compression at or above either limit is too heavy for the share
    /// sheet or a screen that must stay responsive, so it runs as a job in
    /// the Jobs tab (decision: 50 MB, or 200 pages).
    public static let jobThresholdBytes = 50_000_000
    public static let jobThresholdPages = 200

    /// Whether compressing a PDF of this size runs as a job.
    public static func compressionRunsAsJob(byteSize: Int, pageCount: Int) -> Bool {
        byteSize >= jobThresholdBytes || pageCount >= jobThresholdPages
    }

    /// The largest bitmap made for one page or image: 16 MP, Image Tools'
    /// share-sheet budget, so this is safe in the extension too.
    public static let maxPixels = 16_000_000

    // MARK: - Reading

    /// Opens `source`, unlocking it with its password when needed.
    ///
    /// - Throws: ``PDFToolsError``.
    public static func open(_ source: PDFSource) throws -> PDFDocument {
        let name = source.name
        switch InputFileCheck.problem(at: source.url) {
        case .unreadable: throw PDFToolsError.unreadableFile(name: name)
        case .empty: throw PDFToolsError.notAPDF(name: name)
        case nil: break
        }
        guard let document = PDFDocument(url: source.url) else { throw PDFToolsError.notAPDF(name: name) }
        if document.isLocked {
            guard let password = source.password, !password.isEmpty else { throw PDFToolsError.passwordRequired(name: name) }
            guard document.unlock(withPassword: password) else { throw PDFToolsError.wrongPassword(name: name) }
        }
        guard document.pageCount > 0 else { throw PDFToolsError.noPages(name: name) }
        return document
    }

    /// The page count and size of `source`.
    public static func info(of source: PDFSource) throws -> PDFInfo {
        let document = try open(source)
        return PDFInfo(pageCount: document.pageCount, byteSize: fileSize(source.url), isEncrypted: document.isEncrypted)
    }

    /// Whether the file is a PDF that needs a password to open.
    public static func needsPassword(_ url: URL) -> Bool {
        PDFDocument(url: url)?.isLocked ?? false
    }

    /// Whether `password` opens the PDF.
    public static func checkPassword(_ password: String, for url: URL) -> Bool {
        guard let document = PDFDocument(url: url) else { return false }
        return !document.isLocked || document.unlock(withPassword: password)
    }

    // MARK: - Merge and edit

    /// One PDF of every page of `sources`, in order.
    public static func merge(_ sources: [PDFSource], into directory: URL, progress: EngineProgress? = nil) throws -> PDFResult {
        guard let first = sources.first, sources.count >= 2 else { throw PDFToolsError.wrongInputs }
        let output = PDFDocument()
        var originalPages = 0, originalBytes = 0
        var encrypted = false
        for (position, source) in sources.enumerated() {
            try Task.checkCancellation()
            let document = try open(source)
            try requireAssembly(document, name: source.name)
            encrypted = encrypted || document.isEncrypted
            originalPages += document.pageCount
            originalBytes += fileSize(source.url)
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index)?.copy() as? PDFPage else { continue }
                output.insert(page, at: output.pageCount)
            }
            progress?(Double(position + 1) / Double(sources.count) * 0.9)
        }
        let url = try write(output, named: baseName(first.url) + "-merged", into: directory)
        progress?(1)
        return PDFResult(
            url: url, pageCount: output.pageCount, byteSize: fileSize(url),
            originalPageCount: originalPages, originalByteSize: originalBytes,
            flags: encrypted ? [.passwordRemoved] : [], skipped: [:]
        )
    }

    /// A new PDF of `pages` of `source`, in that order and turned as
    /// given; covers extracting, deleting, reordering and rotating.
    ///
    /// - Parameter suffix: Added to the name, e.g. "-edited".
    public static func edit(_ source: PDFSource, pages: [PageEdit], suffix: String, into directory: URL) throws -> PDFResult {
        let document = try open(source)
        try requireAssembly(document, name: source.name)
        guard !pages.isEmpty else { throw PDFToolsError.noPages(name: source.name) }
        let output = PDFDocument()
        for edit in pages {
            try Task.checkCancellation()
            guard (0..<document.pageCount).contains(edit.sourceIndex),
                  let page = document.page(at: edit.sourceIndex)?.copy() as? PDFPage
            else { throw PDFToolsError.wrongInputs }
            page.rotation = normalizedRotation(page.rotation + edit.rotation)
            output.insert(page, at: output.pageCount)
        }
        let url = try write(output, named: baseName(source.url) + suffix, into: directory)
        return PDFResult(
            url: url, pageCount: output.pageCount, byteSize: fileSize(url),
            originalPageCount: document.pageCount, originalByteSize: fileSize(source.url),
            flags: document.isEncrypted ? [.passwordRemoved] : [], skipped: [:]
        )
    }

    // MARK: - Images to PDF

    /// One page per image, in order. An image that cannot be read is left
    /// out and named in ``PDFResult/skipped``; only when none can be read
    /// does this throw.
    public static func imagesToPDF(_ images: [URL], options: ImagesToPDFOptions, into directory: URL, progress: EngineProgress? = nil) throws -> PDFResult {
        guard let first = images.first else { throw PDFToolsError.wrongInputs }
        let staging = directory.appending(path: ".pdftools-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let consumer = CGDataConsumer(url: staging as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw PDFToolsError.couldNotWrite(name: first.lastPathComponent) }

        var skipped: [String: String] = [:]
        var pages = 0, bytes = 0
        for (position, url) in images.enumerated() {
            try Task.checkCancellation()
            do {
                try autoreleasepool {
                    let image = try PageImage(url: url)
                    var mediaBox = pageRect(for: image, options: options)
                    context.beginPage(mediaBox: &mediaBox)
                    let area = mediaBox.insetBy(dx: options.margin.points, dy: options.margin.points)
                    context.draw(image.image, in: aspectFit(image.size, in: area))
                    context.endPage()
                }
                pages += 1
                bytes += fileSize(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                skipped[url.lastPathComponent] = error.localizedDescription
            }
            progress?(Double(position + 1) / Double(images.count) * 0.95)
        }
        context.closePDF()
        guard pages > 0 else {
            throw PDFToolsError.notAnImage(name: first.lastPathComponent)
        }
        let url = try moveIntoPlace(staging, named: baseName(first), into: directory)
        progress?(1)
        return PDFResult(url: url, pageCount: pages, byteSize: fileSize(url), originalPageCount: images.count, originalByteSize: bytes, flags: [], skipped: skipped)
    }

    /// The page for `image`: its own size or a paper size turned to match
    /// the image (landscape images get landscape pages).
    static func pageRect(for image: PageImage, options: ImagesToPDFOptions) -> CGRect {
        let margin = options.margin.points * 2
        let isLandscape = image.size.width > image.size.height
        let paper: CGSize
        switch options.pageSize {
        case .fitImage:
            return CGRect(x: 0, y: 0, width: image.pointSize.width + margin, height: image.pointSize.height + margin)
        case .a4: paper = CGSize(width: 595.28, height: 841.89)
        case .usLetter: paper = CGSize(width: 612, height: 792)
        }
        return isLandscape
            ? CGRect(x: 0, y: 0, width: paper.height, height: paper.width)
            : CGRect(x: 0, y: 0, width: paper.width, height: paper.height)
    }

    static func aspectFit(_ size: CGSize, in area: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, area.width > 0, area.height > 0 else { return area }
        let scale = min(area.width / size.width, area.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    // MARK: - PDF to images

    /// One image per page of `source`, named "<name>-page-01.png" and so
    /// on. Pages that would exceed ``maxPixels`` at the chosen resolution
    /// are made smaller to fit.
    public static func toImages(_ source: PDFSource, options: PDFToImagesOptions, into directory: URL, progress: EngineProgress? = nil) throws -> [URL] {
        let document = try open(source)
        if !document.allowsCopying && document.permissionsStatus != .owner {
            throw PDFToolsError.notPermitted(name: source.name)
        }
        let type: UTType = options.format == .png ? .png : .jpeg
        let digits = max(2, String(document.pageCount).count)
        var outputs: [URL] = []
        do {
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                guard let page = document.page(at: index) else { continue }
                let number = String(repeating: "0", count: digits - String(index + 1).count) + String(index + 1)
                let name = "\(baseName(source.url))-page-\(number)"
                let url = try autoreleasepool {
                    let image = try render(page, dpi: Double(options.dpi), name: source.name)
                    return try writeImage(image, type: type, named: name, into: directory)
                }
                outputs.append(url)
                progress?(Double(index + 1) / Double(document.pageCount))
            }
        } catch {
            // No partial set of pages is left behind.
            for url in outputs { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        return outputs
    }

    /// The pixel size a page renders at, after its rotation, capped at
    /// ``maxPixels``.
    public static func renderSize(of page: PDFPage, dpi: Double) -> CGSize {
        let bounds = page.bounds(for: .mediaBox)
        let turned = page.rotation % 180 != 0
        let points = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        var scale = dpi / 72
        let pixels = points.width * scale * points.height * scale
        if pixels > Double(maxPixels) { scale *= (Double(maxPixels) / pixels).squareRoot() }
        return CGSize(width: max(1, (points.width * scale).rounded()), height: max(1, (points.height * scale).rounded()))
    }

    /// The page drawn on white in sRGB.
    static func render(_ page: PDFPage, dpi: Double, name: String) throws -> CGImage {
        let size = renderSize(of: page, dpi: dpi)
        let width = Int(size.width), height = Int(size.height)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw PDFToolsError.couldNotWrite(name: name) }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let bounds = page.bounds(for: .mediaBox)
        let turned = page.rotation % 180 != 0
        let pointWidth = turned ? bounds.height : bounds.width
        context.scaleBy(x: CGFloat(width) / pointWidth, y: CGFloat(width) / pointWidth)
        // Sets up the page's rotation and origin for drawing.
        page.transform(context, for: .mediaBox)
        page.draw(with: .mediaBox, to: context)
        guard let image = context.makeImage() else { throw PDFToolsError.couldNotWrite(name: name) }
        return image
    }

    // MARK: - Compress

    /// A smaller copy of `source`.
    ///
    /// Normally the document is rebuilt and written with PDFKit's
    /// `PDFDocumentSaveImagesAsJPEGOption` and
    /// `PDFDocumentOptimizeImagesForScreenOption` (PDFDocument.h, iOS
    /// 16.4): embedded images are re-encoded as JPEG and limited to a
    /// screen resolution, while text, vector drawings and links stay as
    /// they are. The bookmarks list (outline) is not kept. With `rasterize`, every page is instead flattened to a
    /// 150 dpi image: smaller for scans, but text can no longer be
    /// selected or searched. Rasterizing only happens when asked.
    public static func compress(_ source: PDFSource, rasterize: Bool = false, into directory: URL, progress: EngineProgress? = nil) throws -> PDFResult {
        let document = try open(source)
        if !document.allowsDocumentChanges && document.permissionsStatus != .owner {
            throw PDFToolsError.notPermitted(name: source.name)
        }
        let originalBytes = fileSize(source.url)
        var flags: Set<PDFResult.Flag> = document.isEncrypted ? [.passwordRemoved] : []
        let url: URL
        if rasterize {
            url = try rasterized(document, source: source, into: directory, progress: progress)
            flags.insert(.rasterized)
        } else {
            // PDFKit writes an unchanged document back byte for byte, so the
            // image options only apply to a document it has to rebuild
            // (measured on the iOS 27.2 Simulator: 6.06 MB unchanged as
            // is, 1.20 MB rebuilt). The pages are copied into a new
            // document; their content, text and links come along, the
            // bookmarks list does not.
            let rebuilt = PDFDocument()
            rebuilt.documentAttributes = document.documentAttributes
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                guard let page = document.page(at: index)?.copy() as? PDFPage else { continue }
                rebuilt.insert(page, at: rebuilt.pageCount)
                progress?(Double(index + 1) / Double(document.pageCount) * 0.3)
            }
            url = try write(rebuilt, named: baseName(source.url) + "-compressed", into: directory, options: [
                .saveImagesAsJPEGOption: true,
                .optimizeImagesForScreenOption: true,
            ])
        }
        let bytes = fileSize(url)
        if bytes >= originalBytes { flags.insert(.notSmaller) }
        progress?(1)
        return PDFResult(url: url, pageCount: document.pageCount, byteSize: bytes, originalPageCount: document.pageCount, originalByteSize: originalBytes, flags: flags, skipped: [:])
    }

    /// Every page as a 150 dpi JPEG on a page of the same size.
    private static func rasterized(_ document: PDFDocument, source: PDFSource, into directory: URL, progress: EngineProgress?) throws -> URL {
        let staging = directory.appending(path: ".pdftools-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let consumer = CGDataConsumer(url: staging as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw PDFToolsError.couldNotWrite(name: source.name) }
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            try autoreleasepool {
                let bitmap = try render(page, dpi: 150, name: source.name)
                let jpeg = try jpegImage(bitmap, quality: 0.7, name: source.name)
                let bounds = page.bounds(for: .mediaBox)
                let turned = page.rotation % 180 != 0
                var box = CGRect(x: 0, y: 0, width: turned ? bounds.height : bounds.width, height: turned ? bounds.width : bounds.height)
                context.beginPage(mediaBox: &box)
                context.draw(jpeg, in: box)
                context.endPage()
            }
            progress?(Double(index + 1) / Double(document.pageCount) * 0.95)
        }
        context.closePDF()
        return try moveIntoPlace(staging, named: baseName(source.url) + "-flattened", into: directory)
    }

    // MARK: - Helpers

    private static func requireAssembly(_ document: PDFDocument, name: String) throws {
        if !document.allowsDocumentAssembly && document.permissionsStatus != .owner {
            throw PDFToolsError.notPermitted(name: name)
        }
    }

    /// `degrees` as 0, 90, 180 or 270.
    public static func normalizedRotation(_ degrees: Int) -> Int {
        let quarter = ((degrees / 90) % 4 + 4) % 4
        return quarter * 90
    }

    /// Writes `document` to a staging file, then renames it to a unique
    /// "<name>.pdf" in `directory`.
    private static func write(_ document: PDFDocument, named name: String, into directory: URL, options: [PDFDocumentWriteOption: Any] = [:]) throws -> URL {
        let staging = directory.appending(path: ".pdftools-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: staging) }
        guard document.write(to: staging, withOptions: options) else { throw PDFToolsError.couldNotWrite(name: name + ".pdf") }
        try Task.checkCancellation()
        return try moveIntoPlace(staging, named: name, into: directory)
    }

    private static func writeImage(_ image: CGImage, type: UTType, named name: String, into directory: URL) throws -> URL {
        let ext = type == .png ? "png" : "jpg"
        let staging = directory.appending(path: ".pdftools-\(UUID().uuidString).\(ext)")
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let destination = CGImageDestinationCreateWithURL(staging as CFURL, type.identifier as CFString, 1, nil) else {
            throw PDFToolsError.couldNotWrite(name: name)
        }
        let properties: [CFString: Any] = type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.9] : [:]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PDFToolsError.couldNotWrite(name: name) }
        return try moveIntoPlace(staging, named: name, into: directory, extension: ext)
    }

    /// A JPEG-backed image, which Core Graphics embeds in a PDF as JPEG
    /// data rather than as an uncompressed bitmap.
    static func jpegImage(_ image: CGImage, quality: Double, name: String) throws -> CGImage {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PDFToolsError.couldNotWrite(name: name)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let jpeg = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw PDFToolsError.couldNotWrite(name: name) }
        return jpeg
    }

    /// Moves `staged` to "<name>.<ext>", adding "-2", "-3"... when taken.
    static func moveIntoPlace(_ staged: URL, named name: String, into directory: URL, extension ext: String = "pdf") throws -> URL {
        for number in 1...1000 {
            let fileName = (number == 1 ? name : "\(name)-\(number)") + "." + ext
            let destination = directory.appending(path: fileName)
            do {
                try FileManager.default.moveItem(at: staged, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw PDFToolsError.couldNotWrite(name: name + "." + ext)
    }

    static func baseName(_ url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        return base.isEmpty ? String(localized: "Document", bundle: .module) : base
    }

    static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}

/// An image decoded upright for a PDF page, as JPEG data when it has no
/// transparency so the PDF stays small.
struct PageImage {
    let image: CGImage
    /// The decoded size in pixels.
    let size: CGSize
    /// The image's size in points at its own resolution (72 dpi when the
    /// file records none), for "fit image" pages.
    let pointSize: CGSize

    init(url: URL) throws {
        let name = url.lastPathComponent
        switch InputFileCheck.problem(at: url) {
        case .unreadable: throw PDFToolsError.unreadableFile(name: name)
        case .empty: throw PDFToolsError.notAnImage(name: name)
        case nil: break
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init), type.conforms(to: .image)
        else { throw PDFToolsError.notAnImage(name: name) }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        guard let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              rawWidth > 0, rawHeight > 0
        else { throw PDFToolsError.notAnImage(name: name) }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let turned = (5...8).contains(orientation)
        let width = turned ? rawHeight : rawWidth, height = turned ? rawWidth : rawHeight

        // The smallest power-of-two reduction under the pixel budget, so
        // ImageIO decodes large photos subsampled.
        var divisor = 1
        while (width / divisor) * (height / divisor) > PDFProcessor.maxPixels, divisor < 64 { divisor *= 2 }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, max(width, height) / divisor),
            kCGImageSourceShouldCache: false,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw PDFToolsError.notAnImage(name: name)
        }
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) ?? false
        image = hasAlpha ? decoded : try PDFProcessor.jpegImage(decoded, quality: 0.9, name: name)
        size = CGSize(width: decoded.width, height: decoded.height)

        let dpiX = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let dpiY = (properties[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue ?? 72
        let dpi = turned ? (dpiY, dpiX) : (dpiX, dpiY)
        pointSize = CGSize(width: Double(width) * 72 / max(dpi.0, 1), height: Double(height) * 72 / max(dpi.1, 1))
    }
}
