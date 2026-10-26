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
                Section("QR Code") {
                    switch rendered {
                    case .success(let code)?:
                        QRCodeImageView(image: code.preview, accessibilityLabel: payload.imageAccessibilityLabel)
                            .padding(.vertical)

                        ShareLink(
                            item: QRCodePNG(string: string, correction: Self.correction),
                            preview: SharePreview("QR Code", image: Image(uiImage: code.copyImage))
                        ) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share QR code image")

                        CopyButton(image: code.copyImage, accessibilityLabel: "Copy QR code image")
                    case .failure(let error)?:
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                    case nil:
                        EmptyView()
                    }
                }

                // The exact text stored in the code.
                Section("Encoded Text") {
                    Text(verbatim: string)
                        .lineLimit(8)
                        .textSelection(.enabled)
                }
            } else {
                ContentUnavailableView(
                    "Can't Make a QR Code",
                    systemImage: "qrcode",
                    description: Text("QR Studio can make codes for links and text.")
                )
            }
        }
        .navigationTitle(Text(QRStudioEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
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
                    Label("Copy Image and Done", systemImage: "checkmark")
                }
                .buttonStyle(.glassProminent)
                .disabled(code == nil)
                .accessibilityLabel("Copy QR code image and close")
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
