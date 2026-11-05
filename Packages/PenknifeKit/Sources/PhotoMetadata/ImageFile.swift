import Foundation
import ImageIO
import PenknifeCore
import UniformTypeIdentifiers

/// Opens image files for Photo Privacy and rejects the ones it cannot
/// clean.
enum ImageFile {
    /// Opens an image source for the file at `url` without caching
    /// decoded pixels.
    ///
    /// - Throws: ``PhotoPrivacyError/unreadableFile(name:)`` when the file
    ///   cannot be opened, ``PhotoPrivacyError/notAnImage(name:)`` when it
    ///   is empty or holds no image, and ``PhotoPrivacyError/rawImage(name:)``
    ///   for RAW and DNG photos.
    static func openSource(at url: URL) throws -> CGImageSource {
        let name = url.lastPathComponent
        // Checked here, not left to ImageIO, whose error for these files
        // differs between iOS versions.
        switch InputFileCheck.problem(at: url) {
        case .unreadable: throw PhotoPrivacyError.unreadableFile(name: name)
        case .empty: throw PhotoPrivacyError.notAnImage(name: name)
        case nil: break
        }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else {
            throw PhotoPrivacyError.unreadableFile(name: name)
        }
        try validate(typeIdentifier: CGImageSourceGetType(source) as String?, name: name)
        guard CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete else {
            throw PhotoPrivacyError.notAnImage(name: name)
        }
        return source
    }

    /// Checks that ImageIO's type for a file is a standard image.
    ///
    /// RAW photos are rejected because ImageIO cannot write them, and a
    /// re-encoded copy would no longer be a RAW file. Types that are not
    /// images at all, such as PDF, are rejected too even though ImageIO
    /// can read some of them.
    static func validate(typeIdentifier: String?, name: String) throws {
        guard let typeIdentifier, let type = UTType(typeIdentifier) else {
            throw PhotoPrivacyError.notAnImage(name: name)
        }
        if type.conforms(to: .rawImage) {
            throw PhotoPrivacyError.rawImage(name: name)
        }
        guard type.conforms(to: .image) else {
            throw PhotoPrivacyError.notAnImage(name: name)
        }
    }
}
