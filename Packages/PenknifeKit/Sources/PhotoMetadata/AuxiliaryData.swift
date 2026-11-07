import Foundation
import ImageIO

/// A kind of auxiliary image that can travel with a photo, as shown to the
/// user. Declaration order is the order they are listed in.
public enum AuxiliaryKind: String, Sendable, CaseIterable, Comparable {
    /// Depth or disparity maps, used for Portrait blur and depth effects.
    case depth
    /// Portrait effects and semantic segmentation mattes.
    case matte
    /// Apple or ISO HDR gain maps, used to show the photo in HDR.
    case hdrGainMap

    public static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }

    /// The name shown in results, e.g. "Depth data".
    public var title: String {
        switch self {
        case .depth: String(localized: "Depth data", bundle: .module)
        case .matte: String(localized: "Portrait matte", bundle: .module)
        case .hdrGainMap: String(localized: "HDR gain map", bundle: .module)
        }
    }
}

extension Collection<AuxiliaryKind> {
    /// The kinds in display order joined into one line.
    public var listTitle: String {
        sorted().map(\.title).joined(separator: ", ")
    }
}

/// Finds, verifies and cleans the metadata of a photo's auxiliary images.
///
/// Each auxiliary image carries its own XMP metadata, separate from the
/// main image's. A lossless copy keeps it unchanged, so it is checked
/// here, and the re-encode path writes it again reduced to ``allowlist``.
///
/// The auxiliary data itself (the pixels and their layout description)
/// is not metadata and is copied as it is. Only the metadata is checked.
enum AuxiliaryData {
    /// One auxiliary data type from the SDK and the metadata it may keep.
    struct Entry: Sendable {
        /// An ImageIO type constant from `CGImageProperties.h`, kept as a
        /// `String` because `CFString` is not `Sendable`.
        let typeName: String
        let kind: AuxiliaryKind
        /// Tags this type needs to work, beyond ImageIO's bookkeeping.
        let allowed: Set<TagName>

        init(type: CFString, kind: AuxiliaryKind, allowed: Set<TagName>) {
            self.typeName = type as String
            self.kind = kind
            self.allowed = allowed
        }

        /// The type constant to pass to ImageIO.
        var type: CFString { typeName as CFString }
    }

    /// A tag identified by its namespace URI and name, so a custom
    /// prefix cannot disguise it.
    struct TagName: Hashable, Sendable {
        let namespace: String
        let name: String
    }

    // Namespaces of the allowlisted tags. None is declared in the SDK
    // headers; each was read from metadata written by Apple's own public
    // API on the iOS 27 Simulator (see ``allowlist``).
    static let depthDataNamespace = "http://ns.apple.com/depthData/1.0/"
    static let portraitLightingNamespace = "http://ns.apple.com/portraitLightingEffect/2.0/"
    static let hdrGainMapNamespace = "http://ns.apple.com/HDRGainMap/1.0/"
    /// ImageIO adds flags such as `iio:hasXMP` when it reads metadata;
    /// they describe the file, not the photo.
    static let imageIONamespace = "http://ns.apple.com/ImageIO/1.0/"

    /// The metadata an auxiliary image keeps under "Remove All Metadata".
    ///
    /// Determined from what Apple's public API writes, not guessed:
    /// - Depth and disparity: `AVDepthData.dictionaryRepresentation(
    ///   forAuxiliaryDataType:)` writes `depthData:Accuracy`, `Filtered`,
    ///   `Quality`, `PortraitScore`, `PortraitScoreIsHigh` and
    ///   `portraitLightingEffect:EffectStrength`. They say how to read the
    ///   depth values and how strong the Portrait effect is. Camera
    ///   calibration (lens intrinsics and distortion), which real Portrait
    ///   photos can also carry, is not listed: it describes the specific
    ///   camera module, and AVDepthData works without it.
    /// - Portrait and semantic segmentation mattes: AVPortraitEffectsMatte
    ///   and AVSemanticSegmentationMatte write no metadata at all, so
    ///   nothing is allowed.
    /// - Apple HDR gain map: Core Image's `kCIImageRepresentationHDRGainMapImage`
    ///   writes only `HDRGainMap:HDRGainMapVersion`, which tells readers
    ///   how to apply the map.
    /// - ISO gain map: written with no XMP metadata; its parameters travel
    ///   in the info dictionary, which is kept as it is.
    static let entries: [Entry] = {
        let depthTags: Set<TagName> = [
            TagName(namespace: depthDataNamespace, name: "Accuracy"),
            TagName(namespace: depthDataNamespace, name: "Filtered"),
            TagName(namespace: depthDataNamespace, name: "Quality"),
            TagName(namespace: depthDataNamespace, name: "PortraitScore"),
            TagName(namespace: depthDataNamespace, name: "PortraitScoreIsHigh"),
            TagName(namespace: portraitLightingNamespace, name: "EffectStrength"),
        ]
        let gainMapTags: Set<TagName> = [
            TagName(namespace: hdrGainMapNamespace, name: "HDRGainMapVersion"),
        ]
        // Every auxiliary data type constant in CGImageProperties.h.
        return [
            Entry(type: kCGImageAuxiliaryDataTypeDepth, kind: .depth, allowed: depthTags),
            Entry(type: kCGImageAuxiliaryDataTypeDisparity, kind: .depth, allowed: depthTags),
            Entry(type: kCGImageAuxiliaryDataTypePortraitEffectsMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte, kind: .matte, allowed: []),
            Entry(type: kCGImageAuxiliaryDataTypeHDRGainMap, kind: .hdrGainMap, allowed: gainMapTags),
            Entry(type: kCGImageAuxiliaryDataTypeISOGainMap, kind: .hdrGainMap, allowed: []),
        ]
    }()

    /// One auxiliary image read from a source, ready to be added to a
    /// destination with `CGImageDestinationAddAuxiliaryDataInfo`.
    struct Item {
        let entry: Entry
        /// The info dictionary from `CGImageSourceCopyAuxiliaryDataInfoAtIndex`
        /// (`CGImageSource.h`), with its metadata already reduced.
        let info: [CFString: Any]
    }

    // MARK: - Reading

    /// The info dictionary of each auxiliary type present for the image at
    /// `index`, via `CGImageSourceCopyAuxiliaryDataInfoAtIndex`.
    static func present(in source: CGImageSource, at index: Int) -> [(Entry, [CFString: Any])] {
        entries.compactMap { entry in
            guard let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, entry.type) as? [CFString: Any] else {
                return nil
            }
            return (entry, info)
        }
    }

    /// The kinds of auxiliary data the image at `index` carries, found by
    /// copying each one's info dictionary, data included.
    static func kinds(in source: CGImageSource, at index: Int) -> Set<AuxiliaryKind> {
        Set(present(in: source, at: index).map(\.0.kind))
    }

    // MARK: - Presence without copying

    /// The kinds of auxiliary data the image at `index` carries, without
    /// copying any of it when the file lists them.
    ///
    /// `CGImageSourceCopyProperties` (CGImageSource.h) describes the whole
    /// file under `kCGImagePropertyFileContentsDictionary`. Its
    /// `kCGImagePropertyImages` array has one dictionary per image, with
    /// `kCGImagePropertyImageIndex`, and each lists its auxiliary images
    /// under `kCGImagePropertyAuxiliaryData` by
    /// `kCGImagePropertyAuxiliaryDataType` (all in CGImageProperties.h).
    /// That list is only a description, whereas
    /// `CGImageSourceCopyAuxiliaryDataInfoAtIndex` copies each auxiliary
    /// image's data: 11.8 MB for the gain map of a 48 MP photo.
    ///
    /// When the file lists nothing for the image, or a type that is not
    /// in ``entries``, this falls back to ``kinds(in:at:)``. That costs
    /// nothing when there is really nothing to copy, and stays correct
    /// when a format does not describe its auxiliary images.
    static func presentKinds(in source: CGImageSource, at index: Int) -> Set<AuxiliaryKind> {
        let properties = CGImageSourceCopyProperties(source, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] ?? [:]
        return listedKinds(in: properties, at: index) ?? kinds(in: source, at: index)
    }

    /// The kinds of auxiliary data that file properties from
    /// `CGImageSourceCopyProperties` list for the image at `index`; `nil`
    /// when they list none for it or list a type not in ``entries``.
    static func listedKinds(in fileProperties: [CFString: Any], at index: Int) -> Set<AuxiliaryKind>? {
        guard let contents = fileProperties[kCGImagePropertyFileContentsDictionary] as? [CFString: Any],
              let images = contents[kCGImagePropertyImages] as? [[CFString: Any]]
        else { return nil }
        // Match the image by its index; by position only when the file
        // gives no indexes at all.
        let indexes = images.map { ($0[kCGImagePropertyImageIndex] as? NSNumber)?.intValue }
        let image: [CFString: Any]? = if indexes.allSatisfy({ $0 == nil }) {
            images.indices.contains(index) ? images[index] : nil
        } else {
            indexes.firstIndex(of: index).map { images[$0] }
        }
        guard let listed = image?[kCGImagePropertyAuxiliaryData] as? [[CFString: Any]], !listed.isEmpty else {
            return nil
        }
        var kinds: Set<AuxiliaryKind> = []
        for item in listed {
            guard let type = item[kCGImagePropertyAuxiliaryDataType] as? String,
                  let entry = entries.first(where: { $0.typeName == type })
            else { return nil }
            kinds.insert(entry.kind)
        }
        return kinds
    }

    /// The `kCGImageAuxiliaryDataInfoMetadata` value of an info dictionary,
    /// checked to really be a `CGImageMetadata`.
    static func metadata(of info: [CFString: Any]) -> CGImageMetadata? {
        guard let value = info[kCGImageAuxiliaryDataInfoMetadata] as CFTypeRef?,
              CFGetTypeID(value) == CGImageMetadataGetTypeID()
        else { return nil }
        return (value as! CGImageMetadata)
    }

    // MARK: - Verifying

    /// Whether every auxiliary image of every image in `source` is free of
    /// metadata that `mode` must remove:
    /// - ``StripMode/locationOnly``: no tag ``LocationMetadata`` counts as
    ///   location anywhere.
    /// - ``StripMode/allMetadata``: no tag outside the type's allowlist.
    ///
    /// Tags are visited recursively, so a value nested inside a structure
    /// or array is checked too.
    static func isClean(_ source: CGImageSource, mode: StripMode) -> Bool {
        for index in 0..<CGImageSourceGetCount(source) {
            for (entry, info) in present(in: source, at: index) {
                guard let metadata = metadata(of: info) else { continue }
                var clean = true
                CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, [kCGImageMetadataEnumerateRecursively: true] as CFDictionary) { path, tag in
                    if !isAllowed(tag, path: path as String, by: entry, mode: mode) {
                        clean = false
                    }
                    return clean
                }
                if !clean { return false }
            }
        }
        return true
    }

    /// Whether one tag may stay in an auxiliary image under `mode`.
    static func isAllowed(_ tag: CGImageMetadataTag, path: String, by entry: Entry, mode: StripMode) -> Bool {
        let namespace = CGImageMetadataTagCopyNamespace(tag) as String?
        if namespace == imageIONamespace { return true }
        if let namespace, let name = CGImageMetadataTagCopyName(tag) as String?,
           entry.allowed.contains(TagName(namespace: namespace, name: name)) {
            return true
        }
        switch mode {
        case .allMetadata:
            return false
        case .locationOnly:
            return !isLocationLike(path: path, namespace: namespace, name: CGImageMetadataTagCopyName(tag) as String?)
        }
    }

    /// Whether a tag records a place, as ``LocationMetadata`` defines it.
    static func isLocationLike(path: String, namespace: String?, name: String?) -> Bool {
        LocationMetadata.isLocationTag(path: path, namespace: namespace, name: name)
    }

    // MARK: - Cleaning for the re-encode path

    /// The auxiliary images of the image at `index`, each with metadata
    /// reduced to its allowlist so the copy passes the check in either
    /// mode. An item whose metadata cannot be copied is dropped.
    static func cleanedItems(from source: CGImageSource, at index: Int) -> [Item] {
        present(in: source, at: index).compactMap { entry, info in
            var cleaned = info
            if let metadata = metadata(of: info) {
                guard let reduced = reduce(metadata, to: entry) else { return nil }
                cleaned[kCGImageAuxiliaryDataInfoMetadata] = reduced
            }
            return Item(entry: entry, info: cleaned)
        }
    }

    /// A copy of `metadata` holding only the entry's allowlisted tags.
    /// ImageIO's own flags are dropped too; it adds them again on reading.
    static func reduce(_ metadata: CGImageMetadata, to entry: Entry) -> CGMutableImageMetadata? {
        guard let copy = CGImageMetadataCreateMutableCopy(metadata) else { return nil }
        var remove: [CFString] = []
        // Top-level tags only: removing a structure removes its children.
        CGImageMetadataEnumerateTagsUsingBlock(copy, nil, nil) { path, tag in
            let namespace = CGImageMetadataTagCopyNamespace(tag) as String?
            let name = CGImageMetadataTagCopyName(tag) as String?
            let keep = namespace.flatMap { namespace in
                name.map { entry.allowed.contains(TagName(namespace: namespace, name: $0)) }
            } ?? false
            if !keep { remove.append(path) }
            return true
        }
        for path in remove {
            CGImageMetadataRemoveTagWithPath(copy, nil, path)
        }
        return copy
    }
}
