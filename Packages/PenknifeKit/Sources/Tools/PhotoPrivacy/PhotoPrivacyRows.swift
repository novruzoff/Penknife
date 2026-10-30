import CoreTransferable
import ImageIO
import SwiftUI
import PenknifeCore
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
                }

                // What the cleaned copy no longer contains.
                if let result = item.result {
                    Label(removedText(result), systemImage: "checkmark.circle")
                        .font(.subheadline)

                    // How the copy was made: unchanged pixels, or decoded
                    // and encoded again.
                    Text(result.wasReencoded
                        ? LocalizedStringKey("Re-encoded at maximum quality, because the details could not be removed from this file without decoding the image.")
                        : LocalizedStringKey("Copied without re-encoding; the image itself is unchanged."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    // Depth, mattes and HDR gain maps the original had:
                    // which ones the copy still has and which were lost.
                    if !result.keptAuxiliary.isEmpty {
                        Text("Kept: \(result.keptAuxiliary.listTitle)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !result.removedAuxiliary.isEmpty {
                        Label("Not kept: \(result.removedAuxiliary.listTitle)", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                    }
                } else if isCleaning, item.errorMessage == nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Cleaning")
                }

                if let message = item.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }

                // The result of saving this photo's cleaned copy.
                switch saveOutcome {
                case .saved:
                    Label("Saved to Photos", systemImage: "photo.badge.checkmark")
                        .font(.subheadline)
                case .failed(let message):
                    Label("Not saved to Photos: \(message)", systemImage: "exclamationmark.triangle")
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
            String(localized: "No personal details found")
        } else {
            String(localized: "Found: \(summary.categories.listTitle)")
        }
    }

    private func removedText(_ result: StripResult) -> String {
        if result.removed.isEmpty {
            String(localized: "Nothing to remove")
        } else {
            String(localized: "Removed: \(result.removed.listTitle)")
        }
    }
}

extension StripMode {
    /// The name shown in the mode picker.
    var title: LocalizedStringKey {
        switch self {
        case .allMetadata: "Remove All Metadata"
        case .locationOnly: "Remove Location Only"
        }
    }
}

/// The picker for ``StripMode``, with all metadata first.
struct StripModePicker: View {
    @Binding var mode: StripMode

    var body: some View {
        Picker("Mode", selection: $mode) {
            ForEach([StripMode.allMetadata, .locationOnly], id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
    }
}

/// An image file received from the photo picker.
///
/// The picker hands over a temporary file that is deleted after import,
/// so it is copied into a work directory of its own straight away; the
/// model then copies it into its own work directory and deletes that
/// folder. The image is never loaded into memory.
struct PickedImageFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let directory = try WorkDirectory.create(in: WorkDirectory.temporaryParent())
            let destination = directory.url.appending(path: received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedImageFile(url: destination)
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
