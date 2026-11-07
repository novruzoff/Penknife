import Foundation
import ImageIO

// Public entry points for tools that write images themselves (Image Tools)
// and need the same read-back verification Photo Privacy uses, without
// duplicating it.

extension PhotoMetadataStripper {
    /// Whether the file at `url` is free of all metadata `mode` removes,
    /// checked exactly as ``strip(_:mode:outputDirectory:)`` checks its own
    /// copies: the metadata of every image in the file and of every
    /// auxiliary image attached to them (depth, mattes, gain maps).
    ///
    /// The appearance part of that check compares a copy with its
    /// original; here the file is compared with itself, so only the
    /// metadata decides the answer. An unreadable file is not free.
    public static func isFree(of mode: StripMode, at url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return false }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        if case .clean = check(url, mode: mode, original: Appearance(properties: properties)) {
            return true
        }
        return false
    }
}

extension AuxiliaryKind {
    /// The kinds of auxiliary data attached to the primary image of the
    /// file at `url`; empty when there are none or the file is unreadable.
    /// Read as ``present(in:at:)`` reads them.
    public static func present(at url: URL) -> Set<AuxiliaryKind> {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return [] }
        return present(in: source, at: CGImageSourceGetPrimaryImageIndex(source))
    }

    /// The kinds of auxiliary data attached to the image at `index` of an
    /// open source, read from the file's description where it lists them,
    /// so the auxiliary images are not copied just to see that they exist
    /// (see ``AuxiliaryData/presentKinds(in:at:)``).
    public static func present(in source: CGImageSource, at index: Int) -> Set<AuxiliaryKind> {
        AuxiliaryData.presentKinds(in: source, at: index)
    }
}
