import CoreTransferable
import ImageTools
import PenknifeUI
import SwiftUI
import UniformTypeIdentifiers

/// One image in an Image Tools list: a thumbnail, the new pixel size and
/// format, bytes before and after, the quality a Target Size search found,
/// and every flag that applies.
///
/// After an option change the row keeps the previous copy's numbers,
/// dimmed, until the new copy replaces them, so the row keeps its height
/// and position. The Images section header shows that it is updating
/// (``ImageToolsImagesHeader``).
///
/// Numbers are never truncated: lines wrap at large Dynamic Type sizes.
/// The row is one VoiceOver element that reads all of it.
struct ImageToolsItemRow: View {
    let item: ImageToolsModel.Item
    let isProcessing: Bool
    /// The chosen compression; the quality line shows only for Target Size.
    let compression: ImageToolsOptions.Compression
    /// What happened when this image's copy was saved to Photos; `nil`
    /// when it was not saved, as always in the share extension.
    var saveOutcome: PhotoLibrarySaver.Outcome? = nil

    /// How far numbers that are about to be replaced are dimmed.
    static let dimmedOpacity = 0.45

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let result = item.shownResult {
                    let lines = ImageToolsRowLines(result: result, compression: compression)
                    Group {
                        Text(lines.size)
                            .font(.subheadline)
                        Text(lines.bytes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let quality = lines.quality {
                            Text(quality)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .opacity(item.isUpdating ? Self.dimmedOpacity : 1)
                } else if isProcessing, item.errorMessage == nil {
                    // The first copy: there are no numbers to dim yet.
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(LocalizedStringResource("Converting", bundle: .module))
                }

                if let message = item.errorMessage {
                    StatusText(message, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }

                switch saveOutcome {
                case .saved:
                    StatusText(LocalizedStringResource("Saved to Photos", bundle: .module), systemImage: "photo.badge.checkmark")
                        .font(.subheadline)
                case .failed(let message):
                    StatusText(LocalizedStringResource("Not saved to Photos: \(message)", bundle: .module), systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                case nil:
                    EmptyView()
                }
            }
            // Wrap rather than truncate the numbers at large text sizes.
            .fixedSize(horizontal: false, vertical: true)
        }
        // The separator runs the full width of the row, under the
        // thumbnail too, whatever the row shows.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
    }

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

}

/// The text lines under an image's name.
struct ImageToolsRowLines: Equatable {
    /// E.g. "1024 × 768 pixels, JPEG".
    let size: String
    /// E.g. "2.4 MB to 380 KB", or "2.4 MB to 610 KB (over target)" when
    /// the target size couldn't be reached.
    let bytes: String
    /// The quality a Target Size search found, e.g. "Quality 80%"; `nil`
    /// with a fixed quality, where it is the slider's value for every image,
    /// and for lossless formats.
    let quality: String?

    init(result: ImageToolsResult, compression: ImageToolsOptions.Compression) {
        let format = result.format.localizedDescription ?? result.format.preferredFilenameExtension?.uppercased() ?? ""
        size = String(localized: "\(result.pixelWidth) × \(result.pixelHeight) pixels, \(format)", bundle: .module)

        let before = Int64(result.originalByteSize).formatted(.byteCount(style: .file))
        let after = Int64(result.byteSize).formatted(.byteCount(style: .file))
        bytes = result.flags.contains(.targetSizeNotReached)
            ? String(localized: "\(before) to \(after) (over target)", bundle: .module)
            : String(localized: "\(before) to \(after)", bundle: .module)

        if case .targetSize = compression, let found = result.quality {
            quality = String(localized: "Quality \(found.formatted(.percent.precision(.fractionLength(0))))", bundle: .module)
        } else {
            quality = nil
        }
    }

    /// Whether the Images section has a Total row: with one image the row
    /// already shows its sizes.
    static func showsTotal(itemCount: Int) -> Bool {
        itemCount >= 2
    }
}

/// The total bytes before and after for the whole batch; while new copies
/// are made, the previous totals, dimmed.
struct ImageToolsTotalsRow: View {
    let original: Int
    let output: Int
    var isUpdating = false

    var body: some View {
        LabeledContent {
            Text(summary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isUpdating ? ImageToolsItemRow.dimmedOpacity : 1)
        } label: {
            Text("Total", bundle: .module)
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
    }

    /// E.g. "12.3 MB to 2.1 MB, 83% smaller".
    private var summary: String {
        let before = Int64(original).formatted(.byteCount(style: .file))
        let after = Int64(output).formatted(.byteCount(style: .file))
        guard original > 0 else { return String(localized: "\(before) to \(after)", bundle: .module) }
        let change = Double(output - original) / Double(original)
        if change < 0 {
            return String(localized: "\(before) to \(after), \((-change).formatted(.percent.precision(.fractionLength(0)))) smaller", bundle: .module)
        }
        return String(localized: "\(before) to \(after), \(change.formatted(.percent.precision(.fractionLength(0)))) larger", bundle: .module)
    }
}

/// The Images section header: its title, and a small spinner while the
/// rows show numbers that are being replaced. The spinner's space is kept
/// when it is hidden, so the header never changes height.
struct ImageToolsImagesHeader: View {
    let isUpdating: Bool

    var body: some View {
        HStack {
            Text("Images", bundle: .module)
            Spacer()
            ProgressView()
                .controlSize(.mini)
                .opacity(isUpdating ? 1 : 0)
                .accessibilityLabel(LocalizedStringResource("Updating", bundle: .module))
                .accessibilityHidden(!isUpdating)
        }
    }
}

/// A converted copy handed to Save to Files. The file is sent as it is,
/// with its own name and type.
struct ExportedImageFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .image) { file in
            SentTransferredFile(file.url)
        }
    }
}
