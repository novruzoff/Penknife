import ImageTools
import SwiftUI

/// The Format, Size, Compression and Location sections, shared by the app
/// and share-sheet screens. Every footer states what the setting really
/// does.
struct ImageToolsOptionsSections: View {
    @Binding var options: ImageToolsOptions
    /// The share sheet's limit for the images; `nil` in the app, where
    /// every size is available.
    var sizeLimit: ShareSheetSizeLimit? = nil
    /// Called when a drag of the quality slider starts (`true`) and ends
    /// (`false`), so a conversion can wait for the drag to finish.
    var onQualityEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        formatSection
        sizeSection
        compressionSection
        locationSection
    }

    // MARK: - Format

    private var formatSection: some View {
        Section {
            Picker(LocalizedStringResource("Format", bundle: .module), selection: $options.format) {
                ForEach(ImageToolsOptions.Format.allCases, id: \.self) { format in
                    Text(format.title).tag(format)
                }
            }
        } footer: {
            Text(formatFooter)
        }
    }

    private var formatFooter: LocalizedStringResource {
        switch options.format {
        case .original:
            LocalizedStringResource("Keeps each image's format when Penknife can write it, otherwise saves JPEG.", bundle: .module)
        case .jpeg:
            LocalizedStringResource("JPEG has no transparency, so transparent areas become white.", bundle: .module)
        case .heic:
            LocalizedStringResource("HEIC files are usually smaller than JPEG at the same quality.", bundle: .module)
        case .png:
            LocalizedStringResource("PNG is lossless: quality and target size don't apply, and files can be large.", bundle: .module)
        }
    }

    // MARK: - Size

    /// The kind of resize, without its numbers, for the picker.
    private enum ResizeKind: Hashable, CaseIterable {
        case none, longEdge, percent, fit

        var title: LocalizedStringResource {
            switch self {
            case .none: LocalizedStringResource("Original Size", bundle: .module)
            case .longEdge: LocalizedStringResource("Long Edge", bundle: .module)
            case .percent: LocalizedStringResource("Percentage", bundle: .module)
            case .fit: LocalizedStringResource("Fit in Box", bundle: .module)
            }
        }

        /// The title for a size that is over the share sheet's limit.
        var appOnlyTitle: LocalizedStringResource {
            switch self {
            case .none: LocalizedStringResource("Original Size (App Only)", bundle: .module)
            case .longEdge: LocalizedStringResource("Long Edge (App Only)", bundle: .module)
            case .percent: LocalizedStringResource("Percentage (App Only)", bundle: .module)
            case .fit: LocalizedStringResource("Fit in Box (App Only)", bundle: .module)
            }
        }

        /// The common, useful value each kind starts from.
        var startingResize: ImageToolsOptions.Resize {
            switch self {
            case .none: .none
            case .longEdge: .longEdge(2048)
            case .percent: .percent(50)
            case .fit: .fit(width: 1920, height: 1080)
            }
        }

        init(_ resize: ImageToolsOptions.Resize) {
            switch resize {
            case .none: self = .none
            case .longEdge: self = .longEdge
            case .percent: self = .percent
            case .fit: self = .fit
            }
        }
    }

    private var resizeKind: Binding<ResizeKind> {
        Binding {
            ResizeKind(options.resize)
        } set: { kind in
            options.resize = kind.startingResize
        }
    }

    /// Whether `kind` is over the share sheet's limit: at its current value
    /// when selected, otherwise at the value it would start from.
    private func isOverLimit(_ kind: ResizeKind) -> Bool {
        guard let sizeLimit else { return false }
        let selected = kind == ResizeKind(options.resize)
        return sizeLimit.exceeds(selected ? options.sanitized.resize : kind.startingResize)
    }

    /// The one line about the limit, when it affects these images.
    private var sizeLimitNotice: String? {
        guard let sizeLimit else { return nil }
        if let notice = sizeLimit.fallbackNotice(for: options) { return notice }
        return ResizeKind.allCases.contains(where: isOverLimit) ? sizeLimit.appOnlyNotice : nil
    }

    private var sizeSection: some View {
        Section {
            Picker(LocalizedStringResource("Resize", bundle: .module), selection: resizeKind) {
                ForEach(ResizeKind.allCases, id: \.self) { kind in
                    Text(isOverLimit(kind) ? kind.appOnlyTitle : kind.title).tag(kind)
                }
            }

            if let sizeLimitNotice {
                Label(sizeLimitNotice, systemImage: "info.circle")
                    .font(.footnote)
            }

            switch options.resize {
            case .none:
                EmptyView()
            case .longEdge(let edge):
                PixelField(title: LocalizedStringResource("Long Edge", bundle: .module), value: Binding {
                    edge
                } set: {
                    options.resize = .longEdge($0)
                })
            case .percent(let percent):
                LabeledContent(LocalizedStringResource("Scale", bundle: .module)) {
                    Text(Double(percent) / 100, format: .percent)
                }
                Slider(
                    value: Binding {
                        Double(percent)
                    } set: {
                        options.resize = .percent(Int($0.rounded()))
                    },
                    in: 1...100,
                    step: 1
                )
                .accessibilityLabel(LocalizedStringResource("Scale", bundle: .module))
                .accessibilityValue(Text(Double(percent) / 100, format: .percent))
            case .fit(let width, let height):
                PixelField(title: LocalizedStringResource("Width", bundle: .module), value: Binding {
                    width
                } set: {
                    options.resize = .fit(width: $0, height: height)
                })
                PixelField(title: LocalizedStringResource("Height", bundle: .module), value: Binding {
                    height
                } set: {
                    options.resize = .fit(width: width, height: $0)
                })
            }
        } header: {
            Text("Size", bundle: .module)
        } footer: {
            Text("Images are never enlarged. Orientation is applied to the pixels, so every copy is upright.", bundle: .module)
        }
    }

    // MARK: - Compression

    private enum CompressionKind: Hashable, CaseIterable {
        case quality, targetSize

        var title: LocalizedStringResource {
            switch self {
            case .quality: LocalizedStringResource("Quality", bundle: .module)
            case .targetSize: LocalizedStringResource("Target Size", bundle: .module)
            }
        }
    }

    private var compressionKind: Binding<CompressionKind> {
        Binding {
            if case .targetSize = options.compression { .targetSize } else { .quality }
        } set: { kind in
            switch kind {
            case .quality: options.compression = .quality(ImageToolsOptions.defaultQuality)
            case .targetSize: options.compression = .targetSize(bytes: 500_000)
            }
        }
    }

    private var compressionSection: some View {
        Section {
            Picker(LocalizedStringResource("Compression", bundle: .module), selection: compressionKind) {
                ForEach(CompressionKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }

            switch options.compression {
            case .quality(let quality):
                LabeledContent(LocalizedStringResource("Quality", bundle: .module)) {
                    Text(quality, format: .percent.precision(.fractionLength(0)))
                }
                Slider(
                    value: Binding {
                        quality
                    } set: {
                        options.compression = .quality(($0 * 20).rounded() / 20)
                    },
                    in: 0...1,
                    onEditingChanged: onQualityEditingChanged
                )
                .accessibilityLabel(LocalizedStringResource("Quality", bundle: .module))
                .accessibilityValue(Text(quality, format: .percent.precision(.fractionLength(0))))
            case .targetSize(let bytes):
                LabeledContent(LocalizedStringResource("Target Size", bundle: .module)) {
                    HStack(spacing: 4) {
                        TextField(LocalizedStringResource("Kilobytes", bundle: .module), value: Binding {
                            max(1, bytes / 1000)
                        } set: {
                            options.compression = .targetSize(bytes: max(1, $0) * 1000)
                        }, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(LocalizedStringResource("Target size in kilobytes", bundle: .module))
                        Text("KB", bundle: .module)
                            .accessibilityHidden(true)
                    }
                }
            }
        } header: {
            Text("Compression", bundle: .module)
        } footer: {
            Text(compressionFooter)
        }
        .disabled(options.format == .png)
    }

    private var compressionFooter: LocalizedStringResource {
        if options.format == .png {
            return "PNG is lossless, so compression settings have no effect."
        }
        switch options.compression {
        case .quality:
            return "Applies to JPEG and HEIC. Lossless formats such as PNG ignore it."
        case .targetSize:
            return "Penknife tries up to \(ImageProcessor.maxTargetEncodes) quality levels and keeps the best one that fits. If even the lowest quality is too large, the smallest file is kept and marked. Lossless formats such as PNG ignore it."
        }
    }

    // MARK: - Location

    private var locationSection: some View {
        Section {
            Toggle(LocalizedStringResource("Remove Location", bundle: .module), isOn: $options.removeLocation)
        } footer: {
            Text(options.removeLocation
                ? LocalizedStringResource("Leaves out GPS and place names, and checks each copy after writing it. Camera and date details are kept.", bundle: .module)
                : LocalizedStringResource("Copies keep GPS and place names. Camera and date details are kept too.", bundle: .module))
        }
    }
}

/// A labelled number field for a pixel count.
private struct PixelField: View {
    let title: LocalizedStringResource
    @Binding var value: Int

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(Text(title))
                    .accessibilityHint(LocalizedStringResource("In pixels", bundle: .module))
                Text("px", bundle: .module)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension ImageToolsOptions.Format {
    /// The name shown in the format picker.
    var title: LocalizedStringResource {
        switch self {
        case .original: LocalizedStringResource("Original", bundle: .module)
        case .jpeg: LocalizedStringResource("JPEG", bundle: .module)
        case .heic: LocalizedStringResource("HEIC", bundle: .module)
        case .png: LocalizedStringResource("PNG", bundle: .module)
        }
    }
}
