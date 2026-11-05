import CoreTransferable
import ImageIO
import SwiftUI
import PenknifeCore
import PenknifeUI
import PhotoMetadata
import UniformTypeIdentifiers

/// One image in a Photo Privacy list: a thumbnail, what the original
/// contains and, once cleaned, what was removed.
struct PhotoPrivacyItemRow: View {
    let item: PhotoPrivacyModel.Item
    let isCleaning: Bool
    /// What happened when this photo's cleaned copy was saved to Photos;
    /// `nil` when it was not saved, as always in the share extension.
    var saveOutcome: PhotoLibrarySaver.Outcome? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)

                // What the original contains.
                if let summary = item.summary {
                    Text(foundText(summary))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    // "Location" appears in the lines above and below.
                    if summary.hasLocation {
                        Text("Location means GPS position and place names, such as city and country.", bundle: .module)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                // What the cleaned copy no longer contains.
                if let result = item.result {
                    Label(removedText(result), systemImage: "checkmark.circle")
                        .font(.subheadline)

                    // How the copy was made: unchanged pixels, or decoded
                    // and encoded again.
                    Text(result.wasReencoded
                        ? LocalizedStringResource("Re-encoded at maximum quality, because the details could not be removed from this file without decoding the image.", bundle: .module)
                        : LocalizedStringResource("Copied without re-encoding; the image itself is unchanged.", bundle: .module))
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    // Depth, mattes and HDR gain maps the original had:
                    // which ones the copy still has and which were lost.
                    if !result.keptAuxiliary.isEmpty {
                        Text("Kept: \(result.keptAuxiliary.listTitle)", bundle: .module)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !result.removedAuxiliary.isEmpty {
                        Label(LocalizedStringResource("Not kept: \(result.removedAuxiliary.listTitle)", bundle: .module), systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                    }
                } else if isCleaning, item.errorMessage == nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(LocalizedStringResource("Cleaning", bundle: .module))
                }

                if let message = item.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }

                // The result of saving this photo's cleaned copy.
                switch saveOutcome {
                case .saved:
                    Label(LocalizedStringResource("Saved to Photos", bundle: .module), systemImage: "photo.badge.checkmark")
                        .font(.subheadline)
                case .failed(let message):
                    Label(LocalizedStringResource("Not saved to Photos: \(message)", bundle: .module), systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                case nil:
                    EmptyView()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The thumbnail, or a placeholder symbol until it loads.
    @ViewBuilder
    private var thumbnail: some View {
        Group {
            if let image = item.thumbnail {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private func foundText(_ summary: ImageMetadataSummary) -> String {
        if summary.isClean {
            String(localized: "No personal details found", bundle: .module)
        } else {
            String(localized: "Found: \(summary.categories.listTitle)", bundle: .module)
        }
    }

    private func removedText(_ result: StripResult) -> String {
        if result.removed.isEmpty {
            String(localized: "Nothing to remove", bundle: .module)
        } else {
            String(localized: "Removed: \(result.removed.listTitle)", bundle: .module)
        }
    }
}

extension StripMode {
    /// The name shown in the mode picker.
    var title: LocalizedStringResource {
        switch self {
        case .allMetadata: LocalizedStringResource("Remove All Metadata", bundle: .module)
        case .locationOnly: LocalizedStringResource("Remove Location Only", bundle: .module)
        }
    }

    /// What the mode removes, for the app and share-sheet screens.
    var summary: LocalizedStringResource {
        switch self {
        case .allMetadata:
            LocalizedStringResource("Removes location (GPS position and place names), camera, lens, date, software and other details. Orientation and colors are kept.", bundle: .module)
        case .locationOnly:
            LocalizedStringResource("Removes GPS position and place names, such as city and country. Camera and date details are kept.", bundle: .module)
        }
    }
}

/// The picker for ``StripMode``, with all metadata first.
struct StripModePicker: View {
    @Binding var mode: StripMode

    var body: some View {
        Picker(LocalizedStringResource("Mode", bundle: .module), selection: $mode) {
            ForEach([StripMode.allMetadata, .locationOnly], id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
    }
}

#if DEBUG

// MARK: - Preview support

/// Generated sample images for previews. Every value is made up.
enum PhotoPrivacyPreviewSamples {
    /// Writes a few small sample images with fake location and camera
    /// details into a temporary folder and returns them.
    static func files() -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PhotoPrivacyPreview-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return [
            write("Harbour", type: .jpeg, hue: 0.55, withMetadata: true, in: folder),
            write("Screenshot", type: .png, hue: 0.1, withMetadata: false, in: folder),
            write("Market", type: .heic, hue: 0.3, withMetadata: true, in: folder),
        ].compactMap { $0 }
    }

    private static func write(_ name: String, type: UTType, hue: CGFloat, withMetadata: Bool, in folder: URL) -> URL? {
        let size = CGSize(width: 120, height: 80)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(hue: hue, saturation: 0.6, brightness: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.8, brightness: 0.5, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 50, width: 120, height: 30))
        }
        guard let cgImage = image.cgImage else { return nil }

        let url = folder.appending(path: name).appendingPathExtension(type.preferredFilenameExtension ?? "img")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let properties: [CFString: Any] = withMetadata ? [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 51.5,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 0.1,
                kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Sample Camera",
                kCGImagePropertyTIFFModel: "Model 1",
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:01:01 12:00:00",
            ],
        ] : [:]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? url : nil
    }
}

#endif
