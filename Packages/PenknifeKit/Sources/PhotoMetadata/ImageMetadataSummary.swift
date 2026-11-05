import Foundation
import ImageIO

/// A kind of personal information an image's metadata can carry.
///
/// Declaration order is the order categories are listed in the UI.
public enum MetadataCategory: String, Sendable, Codable, CaseIterable, Comparable {
    /// Where the photo was taken: GPS position and place names, as
    /// ``LocationMetadata`` defines them.
    case location
    /// Camera make, model, lens and serial numbers.
    case camera
    /// When the photo was taken or edited.
    case date
    /// The app or firmware that created or edited the image.
    case software
    /// Any other EXIF, XMP or IPTC data and camera maker notes.
    case other

    public static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }

    /// The name shown in summaries, e.g. "Location".
    public var title: String {
        switch self {
        case .location: String(localized: "Location", bundle: .module)
        case .camera: String(localized: "Camera", bundle: .module)
        case .date: String(localized: "Date", bundle: .module)
        case .software: String(localized: "Software", bundle: .module)
        case .other: String(localized: "Other Details", bundle: .module)
        }
    }
}

extension Collection<MetadataCategory> {
    /// The categories in display order joined into one line, e.g.
    /// "Location, Camera, Date".
    public var listTitle: String {
        sorted().map(\.title).joined(separator: ", ")
    }
}

/// What personal information an image file contains.
///
/// Read one with ``read(from:)``. Fields hold the first value found for
/// each item; ``categories`` also counts data that has no field here, such
/// as a lens serial number or an XMP copy of the GPS position.
public struct ImageMetadataSummary: Sendable, Equatable {
    /// A position on Earth in degrees, south and west negative.
    public struct Coordinate: Sendable, Equatable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    /// Every category of personal information found.
    public let categories: Set<MetadataCategory>

    /// The GPS position, when the image records a complete one.
    public let coordinate: Coordinate?

    /// The camera maker, e.g. "Apple".
    public let cameraMake: String?

    /// The camera model, e.g. "iPhone 17 Pro".
    public let cameraModel: String?

    /// The lens model.
    public let lens: String?

    /// The capture date as written in the file, usually in the EXIF
    /// "yyyy:MM:dd HH:mm:ss" form without a time zone.
    public let captureDate: String?

    /// The app or firmware that created or edited the image.
    public let software: String?

    /// Creates a summary from known values; used by previews and tests.
    public init(
        categories: Set<MetadataCategory>,
        coordinate: Coordinate? = nil,
        cameraMake: String? = nil,
        cameraModel: String? = nil,
        lens: String? = nil,
        captureDate: String? = nil,
        software: String? = nil
    ) {
        self.categories = categories
        self.coordinate = coordinate
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
        self.lens = lens
        self.captureDate = captureDate
        self.software = software
    }

    /// Whether the image records where it was taken.
    public var hasLocation: Bool { categories.contains(.location) }

    /// Whether the image carries EXIF, XMP, IPTC or maker-note data beyond
    /// location, camera, date and software.
    public var hasOtherMetadata: Bool { categories.contains(.other) }

    /// Whether no personal information was found.
    public var isClean: Bool { categories.isEmpty }

    /// Reads the metadata of the primary image in the file at `url`.
    ///
    /// Only the file's metadata is parsed; the pixels are never decoded.
    ///
    /// - Throws: ``PhotoPrivacyError`` when the file cannot be read, is not
    ///   an image, or is a format Photo Privacy does not support.
    public static func read(from url: URL) throws -> ImageMetadataSummary {
        let source = try ImageFile.openSource(at: url)
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any] ?? [:]
        let metadata = CGImageSourceCopyMetadataAtIndex(source, index, options)
        return ImageMetadataSummary(properties: properties, metadata: metadata)
    }

    /// Builds a summary from an image's property dictionary and its XMP
    /// view of the metadata.
    init(properties: [CFString: Any], metadata: CGImageMetadata?) {
        var categories: Set<MetadataCategory> = []

        // The property dictionaries: EXIF, TIFF, GPS, IPTC, maker notes and
        // format-specific text such as PNG chunks.
        for (dictionaryName, value) in properties {
            guard let dictionary = value as? [CFString: Any] else { continue }
            for key in dictionary.keys {
                if let category = MetadataClassifier.category(dictionary: dictionaryName, key: key) {
                    categories.insert(category)
                }
            }
        }

        // The XMP view also holds data that has no property dictionary,
        // such as Dublin Core or Photoshop fields.
        var xmpStrings: [String: String] = [:]
        if let metadata {
            CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
                let path = path as String
                if let category = MetadataClassifier.category(xmpPath: path, tag: tag) {
                    categories.insert(category)
                }
                if let string = CGImageMetadataTagCopyValue(tag) as? String {
                    xmpStrings[path] = string
                }
                return true
            }
        }

        func string(_ dictionary: CFString, _ key: CFString) -> String? {
            let value = (properties[dictionary] as? [CFString: Any])?[key] as? String
            return value.flatMap { $0.isEmpty ? nil : $0 }
        }

        self.categories = categories
        self.coordinate = Self.coordinate(from: properties[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        self.cameraMake = string(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFMake) ?? xmpStrings["tiff:Make"]
        self.cameraModel = string(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFModel) ?? xmpStrings["tiff:Model"]
        self.lens = string(kCGImagePropertyExifDictionary, kCGImagePropertyExifLensModel)
            ?? string(kCGImagePropertyExifAuxDictionary, kCGImagePropertyExifAuxLensModel)
            ?? xmpStrings["exifEX:LensModel"]
            ?? xmpStrings["aux:Lens"]
        self.captureDate = string(kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal)
            ?? string(kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeDigitized)
            ?? string(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFDateTime)
            ?? xmpStrings["exif:DateTimeOriginal"]
            ?? xmpStrings["photoshop:DateCreated"]
            ?? xmpStrings["xmp:CreateDate"]
        self.software = string(kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFSoftware)
            ?? string(kCGImagePropertyPNGDictionary, kCGImagePropertyPNGSoftware)
            ?? xmpStrings["xmp:CreatorTool"]
            ?? xmpStrings["tiff:Software"]
    }

    /// The signed coordinate from a GPS dictionary, or `nil` unless both
    /// latitude and longitude are present.
    private static func coordinate(from gps: [CFString: Any]?) -> Coordinate? {
        guard let gps,
              let latitude = number(gps[kCGImagePropertyGPSLatitude]),
              let longitude = number(gps[kCGImagePropertyGPSLongitude])
        else { return nil }
        // EXIF stores magnitudes; the reference letters give the sign.
        let south = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S"
        let west = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W"
        return Coordinate(
            latitude: south ? -abs(latitude) : latitude,
            longitude: west ? -abs(longitude) : longitude
        )
    }

    /// A number stored either as a number or as numeric text.
    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let string as String: Double(string)
        default: nil
        }
    }
}

/// Decides which ``MetadataCategory`` a metadata field belongs to.
///
/// Fields that only describe how the pixels are stored, such as
/// orientation, pixel size or compression, return `nil`: they are not
/// personal and a cleaned image keeps them.
enum MetadataClassifier {
    /// The category of `key` in the property dictionary named
    /// `dictionary`, e.g. `{TIFF}` and `Make`.
    static func category(dictionary: CFString, key: CFString) -> MetadataCategory? {
        let name = dictionary as String
        let key = key as String

        // Camera maker notes are private, undocumented and can hold
        // anything, including location.
        if name.hasPrefix("{Maker") { return .other }

        if LocationMetadata.isLocationProperty(dictionary: dictionary, key: key as CFString) {
            return .location
        }

        switch dictionary {
        case kCGImagePropertyTIFFDictionary:
            return tiffCategories[key, default: .other]
        case kCGImagePropertyExifDictionary:
            return exifCategories[key, default: .other]
        case kCGImagePropertyExifAuxDictionary:
            return exifAuxCategories[key, default: .other]
        case kCGImagePropertyIPTCDictionary:
            return iptcCategories[key, default: .other]
        case kCGImagePropertyPNGDictionary:
            return pngCategories[key] ?? nil
        case kCGImageProperty8BIMDictionary, kCGImagePropertyDNGDictionary, kCGImagePropertyCIFFDictionary:
            return .other
        default:
            // Format dictionaries such as {JFIF}, {GIF} or {HEICS} describe
            // storage and timing, not the photo.
            return nil
        }
    }

    /// The category of an XMP tag, given its path such as `exif:GPSLatitude`.
    static func category(xmpPath path: String) -> MetadataCategory? {
        let parts = path.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return .other }
        let (prefix, name) = (parts[0], parts[1])

        if xmpStructural.contains(path) { return nil }
        if LocationMetadata.isLocationTag(path: path, namespace: nil, name: nil) { return .location }
        if let category = xmpCategories[path] { return category }

        switch prefix {
        case "iio":
            // ImageIO's own bookkeeping flags, not stored data.
            return nil
        case "exifEX" where name.hasPrefix("Lens"), "aux":
            return .camera
        default:
            return .other
        }
    }

    /// The category of an XMP tag from an enumeration. The tag's namespace
    /// is checked too, so a custom prefix cannot hide a place.
    static func category(xmpPath path: String, tag: CGImageMetadataTag) -> MetadataCategory? {
        LocationMetadata.isLocationTag(tag, path: path) ? .location : category(xmpPath: path)
    }

    // MARK: - Tables

    // A `nil` value marks a structural field that is not personal.

    private static let tiffCategories: [String: MetadataCategory?] = [
        kCGImagePropertyTIFFMake as String: .camera,
        kCGImagePropertyTIFFModel as String: .camera,
        kCGImagePropertyTIFFSoftware as String: .software,
        kCGImagePropertyTIFFHostComputer as String: .software,
        kCGImagePropertyTIFFDateTime as String: .date,
        kCGImagePropertyTIFFOrientation as String: nil,
        kCGImagePropertyTIFFXResolution as String: nil,
        kCGImagePropertyTIFFYResolution as String: nil,
        kCGImagePropertyTIFFResolutionUnit as String: nil,
        kCGImagePropertyTIFFCompression as String: nil,
        kCGImagePropertyTIFFPhotometricInterpretation as String: nil,
        kCGImagePropertyTIFFTileWidth as String: nil,
        kCGImagePropertyTIFFTileLength as String: nil,
        kCGImagePropertyTIFFPrimaryChromaticities as String: nil,
        kCGImagePropertyTIFFWhitePoint as String: nil,
        kCGImagePropertyTIFFTransferFunction as String: nil,
    ]

    private static let exifCategories: [String: MetadataCategory?] = [
        kCGImagePropertyExifLensMake as String: .camera,
        kCGImagePropertyExifLensModel as String: .camera,
        kCGImagePropertyExifLensSpecification as String: .camera,
        kCGImagePropertyExifLensSerialNumber as String: .camera,
        kCGImagePropertyExifBodySerialNumber as String: .camera,
        kCGImagePropertyExifCameraOwnerName as String: .camera,
        kCGImagePropertyExifDateTimeOriginal as String: .date,
        kCGImagePropertyExifDateTimeDigitized as String: .date,
        kCGImagePropertyExifSubsecTime as String: .date,
        kCGImagePropertyExifSubsecTimeOriginal as String: .date,
        kCGImagePropertyExifSubsecTimeDigitized as String: .date,
        kCGImagePropertyExifOffsetTime as String: .date,
        kCGImagePropertyExifOffsetTimeOriginal as String: .date,
        kCGImagePropertyExifOffsetTimeDigitized as String: .date,
        kCGImagePropertyExifPixelXDimension as String: nil,
        kCGImagePropertyExifPixelYDimension as String: nil,
        kCGImagePropertyExifColorSpace as String: nil,
        kCGImagePropertyExifVersion as String: nil,
        kCGImagePropertyExifFlashPixVersion as String: nil,
        kCGImagePropertyExifComponentsConfiguration as String: nil,
        // ImageIO's JPEG encoder writes SceneCaptureType 0 ("standard")
        // into every copy that carries auxiliary images, so it says
        // nothing about the photo.
        kCGImagePropertyExifSceneCaptureType as String: nil,
    ]

    private static let exifAuxCategories: [String: MetadataCategory?] = [
        kCGImagePropertyExifAuxLensInfo as String: .camera,
        kCGImagePropertyExifAuxLensModel as String: .camera,
        kCGImagePropertyExifAuxLensID as String: .camera,
        kCGImagePropertyExifAuxLensSerialNumber as String: .camera,
        kCGImagePropertyExifAuxSerialNumber as String: .camera,
        kCGImagePropertyExifAuxOwnerName as String: .camera,
    ]

    private static let iptcCategories: [String: MetadataCategory?] = [
        kCGImagePropertyIPTCDateCreated as String: .date,
        kCGImagePropertyIPTCTimeCreated as String: .date,
        kCGImagePropertyIPTCDigitalCreationDate as String: .date,
        kCGImagePropertyIPTCDigitalCreationTime as String: .date,
        kCGImagePropertyIPTCOriginatingProgram as String: .software,
        kCGImagePropertyIPTCProgramVersion as String: .software,
    ]

    /// PNG text chunks; every other PNG key describes storage.
    private static let pngCategories: [String: MetadataCategory?] = [
        kCGImagePropertyPNGSoftware as String: .software,
        kCGImagePropertyPNGCreationTime as String: .date,
        kCGImagePropertyPNGModificationTime as String: .date,
        kCGImagePropertyPNGAuthor as String: .other,
        kCGImagePropertyPNGComment as String: .other,
        kCGImagePropertyPNGCopyright as String: .other,
        kCGImagePropertyPNGDescription as String: .other,
        kCGImagePropertyPNGDisclaimer as String: .other,
        kCGImagePropertyPNGSource as String: .other,
        kCGImagePropertyPNGTitle as String: .other,
        kCGImagePropertyPNGWarning as String: .other,
    ]

    private static let xmpCategories: [String: MetadataCategory] = [
        "tiff:Make": .camera,
        "tiff:Model": .camera,
        "exifEX:BodySerialNumber": .camera,
        "exifEX:CameraOwnerName": .camera,
        "tiff:Software": .software,
        "xmp:CreatorTool": .software,
        "tiff:DateTime": .date,
        "exif:DateTimeOriginal": .date,
        "exif:DateTimeDigitized": .date,
        "xmp:CreateDate": .date,
        "xmp:ModifyDate": .date,
        "xmp:MetadataDate": .date,
        "photoshop:DateCreated": .date,
        "photoshop:DateTimeOriginal": .date,
    ]

    private static let xmpStructural: Set<String> = [
        "tiff:Orientation",
        "tiff:XResolution",
        "tiff:YResolution",
        "tiff:ResolutionUnit",
        "tiff:Compression",
        "tiff:PhotometricInterpretation",
        "tiff:TileWidth",
        "tiff:TileLength",
        "tiff:ImageWidth",
        "tiff:ImageLength",
        "tiff:BitsPerSample",
        "exif:PixelXDimension",
        "exif:PixelYDimension",
        "exif:ColorSpace",
        "exif:ExifVersion",
        "exif:FlashpixVersion",
        "exif:ComponentsConfiguration",
        // Written by ImageIO's JPEG encoder when a copy carries auxiliary
        // images: where chroma samples sit, the default scene type, and
        // the FlashPix version with ImageIO's capitalization (the entry
        // above uses the XMP specification's spelling).
        "tiff:_YCbCrPositioning",
        "exif:SceneCaptureType",
        "exif:FlashPixVersion",
    ]
}
