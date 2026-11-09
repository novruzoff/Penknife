import ImageTools
import PenknifeUI
import SwiftUI

/// The Format, Size, Compression and Location sections, shared by the app
/// and share-sheet screens. Every footer states what the setting really
/// does.
struct ImageToolsOptionsSections: View {
    @Binding var options: ImageToolsOptions
    /// The share sheet's limit for the images; `nil` in the app, where
    /// every size is available.
    var sizeLimit: ShareSheetSizeLimit? = nil
    /// The largest chosen image's size in bytes, the most a Target Size can
    /// be; `nil` before any image is chosen, when Target Size is disabled.
    var targetSizeLimit: Int? = nil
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

    /// The one line about a reduced size, when the limit affects the
    /// chosen size of these images.
    private var sizeLimitNotice: String? {
        sizeLimit?.fallbackNotice(for: options)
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
            // Starts at the largest image's size: no compression until a
            // smaller size is typed.
            case .targetSize: options.compression = .targetSize(bytes: targetSizeLimit ?? 500_000)
            }
        }
    }

    private var compressionSection: some View {
        Section {
            // The section header says "Compression"; the row says how.
            Picker(LocalizedStringResource("Compress By", bundle: .module), selection: compressionKind) {
                ForEach(CompressionKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                        .selectionDisabled(kind == .targetSize && targetSizeLimit == nil)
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
                targetSizeField(bytes: bytes)
            }
        } header: {
            Text("Compression", bundle: .module)
        }
        .disabled(options.format == .png)
    }

    /// The target in kilobytes, from 1 to the largest image's size, checked
    /// when editing ends. Empty, showing "Up to 6.1 MB", means the largest
    /// image's size: no compression.
    @ViewBuilder
    private func targetSizeField(bytes: Int) -> some View {
        let limit = TargetSize.limitKilobytes(forBytes: targetSizeLimit ?? bytes)
        let limitText = Int64(targetSizeLimit ?? bytes).formatted(.byteCount(style: .file))
        NumberField(
            LocalizedStringResource("Target Size", bundle: .module),
            value: Binding {
                // A target at or above the largest image is the limit, shown
                // as the empty field, however it rounds.
                bytes >= (targetSizeLimit ?? .max) ? limit : TargetSize.kilobytes(forBytes: bytes)
            } set: {
                options.compression = .targetSize(bytes: TargetSize.bytes(forKilobytes: $0))
            },
            in: 1...limit,
            // "kB", as the system writes sizes ("17 kB").
            unit: LocalizedStringResource("kB", bundle: .module),
            placeholder: LocalizedStringResource("Up to \(limitText)", bundle: .module),
            showsEmpty: { $0 >= limit },
            emptyValue: limit,
            problemMessage: { _ in String(localized: "Enter a size from 1 kB to \(limitText).", bundle: .module) }
        )
        .disabled(targetSizeLimit == nil)
        // A new set of images gives a new limit and a fresh field.
        .id(targetSizeLimit)
    }

    // MARK: - Location

    private var locationSection: some View {
        Section {
            Toggle(LocalizedStringResource("Remove Location", bundle: .module), isOn: $options.removeLocation)
        }
    }
}

/// A labelled number field for a pixel count, from 1 to
/// ``ImageToolsOptions/maxPixels``, checked when editing ends.
private struct PixelField: View {
    let title: LocalizedStringResource
    @Binding var value: Int

    var body: some View {
        NumberField(title, value: $value, in: 1...ImageToolsOptions.maxPixels, unit: LocalizedStringResource("px", bundle: .module))
    }
}

/// Target Size's conversions between the kilobytes typed and the bytes
/// stored, without overflow.
enum TargetSize {
    /// Kilobytes (1,000 bytes) for `bytes`, rounded up so that the limit
    /// covers the whole image; at least 1.
    static func limitKilobytes(forBytes bytes: Int) -> Int {
        max(1, bytes / 1000 + (bytes % 1000 == 0 ? 0 : 1))
    }

    /// The kilobytes shown for a stored target.
    static func kilobytes(forBytes bytes: Int) -> Int {
        max(1, bytes / 1000)
    }

    /// The bytes for `kilobytes`, saturating instead of overflowing.
    static func bytes(forKilobytes kilobytes: Int) -> Int {
        let (product, overflow) = max(1, kilobytes).multipliedReportingOverflow(by: 1000)
        return overflow ? Int.max : product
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
