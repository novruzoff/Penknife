import CoreTransferable
import ImageTools
import PenknifeUI
import SwiftUI
import UniformTypeIdentifiers

/// One image in an Image Tools list: a thumbnail, the new pixel size and
/// format, bytes before and after, and every flag that applies.
///
/// After an option change the row keeps the previous copy's numbers,
/// dimmed and marked "Updating", until the new copy replaces them, so the
/// row keeps its height.
///
/// Numbers are never truncated: lines wrap at large Dynamic Type sizes.
/// The row is one VoiceOver element that reads all of it.
struct ImageToolsItemRow: View {
    let item: ImageToolsModel.Item
    let isProcessing: Bool
    /// What happened when this image's copy was saved to Photos; `nil`
    /// when it was not saved, as always in the share extension.
    var saveOutcome: PhotoLibrarySaver.Outcome? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail

            VStack(alignment: .leading, spacing: 4) {
                // The marker shares the name's line, so it adds no height.
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.isUpdating {
                        Spacer(minLength: 8)
                        UpdatingMarker()
                    }
                }

                if let result = item.shownResult {
                    Group {
                        Text(sizeLine(result))
                            .font(.subheadline)
                        Text(bytesLine(result))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let quality = qualityLine(result) {
                            Text(quality)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .opacity(item.isUpdating ? UpdatingMarker.dimmedOpacity : 1)
                } else if isProcessing, item.errorMessage == nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(LocalizedStringResource("Converting", bundle: .module))
                }

                if let message = item.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }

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
            // Wrap rather than truncate the numbers at large text sizes.
            .fixedSize(horizontal: false, vertical: true)
        }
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

    /// E.g. "1024 × 768 pixels, JPEG".
    private func sizeLine(_ result: ImageToolsResult) -> String {
        let format = result.format.localizedDescription ?? result.format.preferredFilenameExtension?.uppercased() ?? ""
        return String(localized: "\(result.pixelWidth) × \(result.pixelHeight) pixels, \(format)", bundle: .module)
    }

    /// E.g. "2.4 MB to 380 KB", or "2.4 MB to 610 KB (over target)" when
    /// the target size couldn't be reached.
    private func bytesLine(_ result: ImageToolsResult) -> String {
        let before = Int64(result.originalByteSize).formatted(.byteCount(style: .file))
        let after = Int64(result.byteSize).formatted(.byteCount(style: .file))
        if result.flags.contains(.targetSizeNotReached) {
            return String(localized: "\(before) to \(after) (over target)", bundle: .module)
        }
        return String(localized: "\(before) to \(after)", bundle: .module)
    }

    /// The quality used, chosen or found by a target-size search, e.g.
    /// "Quality 80%"; `nil` for lossless formats.
    private func qualityLine(_ result: ImageToolsResult) -> String? {
        result.quality.map {
            String(localized: "Quality \($0.formatted(.percent.precision(.fractionLength(0))))", bundle: .module)
        }
    }
}

/// The total bytes before and after for the whole batch; while new copies
/// are made, the previous totals, dimmed and marked "Updating".
struct ImageToolsTotalsRow: View {
    let original: Int
    let output: Int
    var isUpdating = false

    var body: some View {
        LabeledContent {
            Text(summary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isUpdating ? UpdatingMarker.dimmedOpacity : 1)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Total", bundle: .module)
                if isUpdating {
                    UpdatingMarker()
                }
            }
        }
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

/// Marks numbers that belong to the previous options and are about to be
/// replaced.
struct UpdatingMarker: View {
    /// How far the replaced numbers are dimmed.
    static let dimmedOpacity = 0.45

    var body: some View {
        Label {
            Text("Updating", bundle: .module)
        } icon: {
            ProgressView()
                .controlSize(.mini)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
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
