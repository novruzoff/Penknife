import Foundation
import ImageIO

/// The one definition of "location metadata": everything that says where a
/// photo was taken. Photo Privacy and Image Tools both use it, for the main
/// image and for auxiliary images, so "Remove Location" means the same in
/// each.
///
/// It covers:
/// - GPS: `kCGImagePropertyGPSDictionary` and the `exif:GPS…` XMP tags.
/// - IPTC place fields in `kCGImagePropertyIPTCDictionary`: see
///   ``iptcPlaceKeys``.
/// - Their XMP forms, read from what ImageIO reports on the iOS 27
///   Simulator, because the SDK declares the namespaces
///   (`kCGImageMetadataNamespacePhotoshop`, `…IPTCCore`, `…IPTCExtension`)
///   but no tag names: `photoshop:City`, `State` and `Country`, and
///   `Iptc4xmpCore:Location`, `CountryCode`, `IIM2-026` (content location
///   code) and `IIM2-027` (content location name).
///
/// The IPTC creator's contact address is not included: it says who made
/// the photo, not where it was taken.
public enum LocationMetadata {
    /// IPTC fields that name a place (CGImageProperties.h).
    private static let iptcPlaceKeys: Set<String> = [
        kCGImagePropertyIPTCCity as String,
        kCGImagePropertyIPTCSubLocation as String,
        kCGImagePropertyIPTCProvinceState as String,
        kCGImagePropertyIPTCCountryPrimaryLocationCode as String,
        kCGImagePropertyIPTCCountryPrimaryLocationName as String,
        kCGImagePropertyIPTCContentLocationCode as String,
        kCGImagePropertyIPTCContentLocationName as String,
        kCGImagePropertyIPTCExtLocationCreated as String,
        kCGImagePropertyIPTCExtLocationShown as String,
    ]

    /// Namespaces whose tags can name a place, by their standard prefix, so
    /// a path alone can be checked too.
    private static let placeNamespaces: [String: String] = [
        kCGImageMetadataPrefixPhotoshop as String: kCGImageMetadataNamespacePhotoshop as String,
        kCGImageMetadataPrefixIPTCCore as String: kCGImageMetadataNamespaceIPTCCore as String,
        kCGImageMetadataPrefixIPTCExtension as String: kCGImageMetadataNamespaceIPTCExtension as String,
    ]

    /// Lower-cased tag names that are places in a ``placeNamespaces``
    /// namespace. On their own these words mean something else elsewhere.
    private static let placeNames: Set<String> = [
        "city", "state", "country", "countrycode", "countryname", "provincestate",
        "sublocation", "worldregion", "iim2-026", "iim2-027",
    ]

    /// Words that mark a tag as a position in any namespace.
    private static let positionWords = ["gps", "latitude", "longitude", "altitude", "location"]

    // MARK: - Property dictionaries

    /// Whether `key` in the property dictionary named `dictionary` records
    /// a place.
    static func isLocationProperty(dictionary: CFString, key: CFString) -> Bool {
        switch dictionary {
        case kCGImagePropertyGPSDictionary: true
        case kCGImagePropertyIPTCDictionary: isIPTCPlaceKey(key)
        default: false
        }
    }

    /// Whether an IPTC key names a place: ``iptcPlaceKeys`` and any other
    /// key that mentions a location.
    private static func isIPTCPlaceKey(_ key: CFString) -> Bool {
        let key = key as String
        return iptcPlaceKeys.contains(key) || key.lowercased().contains("location")
    }

    /// A copy of image properties without the GPS dictionary or IPTC place
    /// fields. Everything else is kept, including the other IPTC fields.
    public static func removingLocation(from properties: [CFString: Any]) -> [CFString: Any] {
        var output = properties
        output[kCGImagePropertyGPSDictionary] = nil
        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            let kept = iptc.filter { !isIPTCPlaceKey($0.key) }
            if kept.isEmpty {
                output[kCGImagePropertyIPTCDictionary] = nil
            } else {
                output[kCGImagePropertyIPTCDictionary] = kept
            }
        }
        return output
    }

    // MARK: - XMP

    /// Whether an XMP tag records a place. Pass `namespace` and `name` when
    /// the tag is at hand, so a custom prefix cannot disguise it; without
    /// them, both come from `path`.
    static func isLocationTag(path: String, namespace: String?, name: String?) -> Bool {
        let parts = path.split(separator: ":", maxSplits: 1).map(String.init)
        let namespace = namespace ?? parts.first.flatMap { placeNamespaces[$0] }
        let lowered = (name ?? parts.last ?? path).lowercased()

        // Where the subject is in the picture, not where the photo was taken.
        if lowered == "subjectlocation" { return false }
        if positionWords.contains(where: lowered.contains) { return true }
        if let namespace, placeNamespaces.values.contains(namespace), placeNames.contains(lowered) {
            return true
        }
        return false
    }

    /// ``isLocationTag(path:namespace:name:)`` for a tag from an enumeration.
    static func isLocationTag(_ tag: CGImageMetadataTag, path: String) -> Bool {
        isLocationTag(
            path: path,
            namespace: CGImageMetadataTagCopyNamespace(tag) as String?,
            name: CGImageMetadataTagCopyName(tag) as String?
        )
    }

    /// Removes every location tag from `metadata`. Top-level tags only:
    /// removing a structure removes its children.
    static func removeTags(from metadata: CGMutableImageMetadata) {
        var paths: [CFString] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
            if isLocationTag(tag, path: path as String) {
                paths.append(path)
            }
            return true
        }
        for path in paths {
            CGImageMetadataRemoveTagWithPath(metadata, nil, path)
        }
    }
}
