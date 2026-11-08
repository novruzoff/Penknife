import SwiftUI
import PenknifeCore
import PenknifeUI

/// The QR Studio screen shown in the share sheet: a QR code for the
/// shared link or text, ready to share or copy as an image.
@MainActor
public struct QRStudioShareView: View {
    private let string: String?
    private let payload: QRPayload?
    private let rendered: Result<RenderedQRCode, any Error>?
    private let onDone: () -> Void

    /// The error correction used for shared codes.
    private static let correction = QRErrorCorrection.medium

    /// Creates the screen for a shared item.
    ///
    /// - Parameters:
    ///   - input: The shared link or text. Other kinds show an
    ///     explanation instead of a code.
    ///   - onDone: Called when the user finishes, to dismiss the share sheet.
    public init(input: ToolInput, onDone: @escaping () -> Void) {
        switch input {
        case .url(let url):
            string = url.absoluteString
            payload = .url(url)
        case .text(let text):
            string = text
            payload = .text(text)
        default:
            string = nil
            payload = nil
        }
        rendered = string.map { string in
            Result { try RenderedQRCode(string: string, correction: Self.correction) }
        }
        self.onDone = onDone
    }

    /// The rendered code, when there is one.
    private var code: RenderedQRCode? {
        if case .success(let code)? = rendered { code } else { nil }
    }

    public var body: some View {
        Form {
            if let string, let payload {
                Section(LocalizedStringResource("QR Code", bundle: .module)) {
                    switch rendered {
                    case .success(let code)?:
                        QRCodeImageView(image: code.preview, accessibilityLabel: payload.imageAccessibilityLabel)
                            .padding(.vertical)

                        // Share, with the copy icon at the end of its row.
                        CopyableRow(CopyButton(image: code.copyImage, accessibilityLabel: LocalizedStringResource("Copy QR code image", bundle: .module))) {
                            ShareLink(
                                item: QRCodePNG(string: string, correction: Self.correction),
                                preview: SharePreview("QR Code", image: Image(uiImage: code.copyImage))
                            ) {
                                Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(LocalizedStringResource("Share QR code image", bundle: .module))
                        }
                    case .failure(let error)?:
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                    case nil:
                        EmptyView()
                    }
                }

                // The exact text stored in the code.
                Section(LocalizedStringResource("Encoded Text", bundle: .module)) {
                    Text(verbatim: string)
                        .lineLimit(8)
                        .textSelection(.enabled)
                }
            } else {
                ContentUnavailableView(
                    LocalizedStringResource("Can't Make a QR Code", bundle: .module),
                    systemImage: "qrcode",
                    description: Text("QR Studio can make codes for links and text.", bundle: .module)
                )
            }
        }
        // The photo or code inside keeps clear of a fold, measured on the
        // form itself so scrolling never changes it.
        .measuresFoldForContent()
        .navigationTitle(Text(QRStudioEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, so it is always reachable.
            ToolbarItem(placement: .bottomBar) {
                Button {
                    if let code {
                        Pasteboard.copy(image: code.copyImage)
                    }
                    onDone()
                } label: {
                    Label(LocalizedStringResource("Copy Image and Done", bundle: .module), systemImage: "checkmark")
                }
                .buttonStyle(.glassProminent)
                .disabled(code == nil)
                .accessibilityLabel(LocalizedStringResource("Copy QR code image and close", bundle: .module))
            }
        }
    }
}

#Preview("Link") {
    NavigationStack {
        QRStudioShareView(input: .url(URL(string: "https://www.example.com/article?id=42")!), onDone: {})
    }
}

#Preview("Text") {
    NavigationStack {
        QRStudioShareView(input: .text("Meet at the north entrance at 7."), onDone: {})
    }
}
