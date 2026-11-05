import PhotosUI
import SwiftUI
import PenknifeCore
import PenknifeUI

/// The in-app QR Studio screen: create QR codes for links, text, Wi-Fi
/// networks and contacts, or scan them from a photo or the camera.
///
/// Nothing on this screen is saved; in particular the Wi-Fi password only
/// lives in view state while the screen is open.
@MainActor
public struct QRStudioView: View {
    /// The two halves of the screen.
    enum Mode: Hashable {
        case create
        case scan
    }

    /// What kind of content the Create half encodes.
    enum PayloadKind: Hashable, CaseIterable {
        case link
        case text
        case wifi
        case contact

        var title: LocalizedStringResource {
            switch self {
            case .link: LocalizedStringResource("Link", bundle: .module)
            case .text: LocalizedStringResource("Text", bundle: .module)
            case .wifi: LocalizedStringResource("Wi-Fi", bundle: .module)
            case .contact: LocalizedStringResource("Contact", bundle: .module)
            }
        }
    }

    /// One decoded QR code.
    struct ScanResult: Identifiable {
        let id = UUID()
        let string: String
        var payload: QRPayload { QRPayload.parse(string) }
    }

    @State private var mode: Mode

    // Create: one set of fields per payload kind, kept while switching kinds.
    @State private var kind: PayloadKind = .link
    @State private var link = ""
    @State private var text = ""
    @State private var ssid = ""
    @State private var wifiPassword = ""
    @State private var security: WiFiSecurity = .wpa
    @State private var hiddenNetwork = false
    @State private var contactName = ""
    @State private var contactPhone = ""
    @State private var contactEmail = ""
    @State private var contactOrganization = ""
    @State private var correction: QRErrorCorrection = .medium

    // Scan: picked photo, results and confirmation state.
    @State private var photoItem: PhotosPickerItem?
    @State private var scanResults: [ScanResult]
    @State private var scanError: String?
    @State private var isDecoding = false
    @State private var isShowingCamera = false
    @State private var linkToOpen: URL?

    @Environment(\.openURL) private var openURL

    public init() {
        self.init(mode: .create)
    }

    /// Creates the screen in a given state; used by previews.
    init(mode: Mode, kind: PayloadKind = .link, link: String = "", scanResults: [String] = []) {
        _mode = State(initialValue: mode)
        _kind = State(initialValue: kind)
        _link = State(initialValue: link)
        _scanResults = State(initialValue: scanResults.map { ScanResult(string: $0) })
    }

    public var body: some View {
        Form {
            Section {
                Picker(LocalizedStringResource("Mode", bundle: .module), selection: $mode) {
                    Text("Create", bundle: .module).tag(Mode.create)
                    Text("Scan", bundle: .module).tag(Mode.scan)
                }
                .pickerStyle(.segmented)
            }

            switch mode {
            case .create:
                createSections
            case .scan:
                scanSections
            }
        }
        .navigationTitle(Text(QRStudioEngine.descriptor.title))
        .confirmationDialog(
            LocalizedStringResource("Open Link?", bundle: .module),
            isPresented: Binding(get: { linkToOpen != nil }, set: { if !$0 { linkToOpen = nil } }),
            titleVisibility: .visible,
            presenting: linkToOpen
        ) { url in
            Button(LocalizedStringResource("Open Link", bundle: .module)) { openURL(url) }
            Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) {}
        } message: { url in
            Text(verbatim: url.absoluteString)
        }
        .sheet(isPresented: $isShowingCamera) {
            cameraSheet
        }
        .task(id: photoItem) {
            await decodePickedPhoto()
        }
    }

    // MARK: - Create

    /// The payload built from the current fields, or `nil` while the
    /// required field for the selected kind is empty or invalid.
    private var payload: QRPayload? {
        switch kind {
        case .link:
            let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard case .url(let url) = QRPayload.parse(trimmed) else { return nil }
            return .url(url)
        case .text:
            return text.isEmpty ? nil : .text(text)
        case .wifi:
            guard !ssid.isEmpty else { return nil }
            return .wifi(
                ssid: ssid,
                password: security == .none || wifiPassword.isEmpty ? nil : wifiPassword,
                security: security,
                hidden: hiddenNetwork
            )
        case .contact:
            let name = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return .contact(
                name: name,
                phone: Self.optional(contactPhone),
                email: Self.optional(contactEmail),
                organization: Self.optional(contactOrganization)
            )
        }
    }

    /// Trims `value` and returns `nil` when nothing is left.
    private static func optional(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @ViewBuilder
    private var createSections: some View {
        Section {
            Picker(LocalizedStringResource("Type", bundle: .module), selection: $kind) {
                ForEach(PayloadKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
        }

        // The fields for the selected payload type.
        switch kind {
        case .link:
            Section {
                TextField(LocalizedStringResource("https://example.com", bundle: .module), text: $link, axis: .vertical)
                    .lineLimit(1...6)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(LocalizedStringResource("Link", bundle: .module))
            } header: {
                Text("Link", bundle: .module)
            } footer: {
                if !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && payload == nil {
                    Text("Enter a full web link starting with http:// or https://.", bundle: .module)
                }
            }
        case .text:
            Section(LocalizedStringResource("Text", bundle: .module)) {
                TextField(LocalizedStringResource("Text", bundle: .module), text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .accessibilityLabel(LocalizedStringResource("Text", bundle: .module))
            }
        case .wifi:
            Section(LocalizedStringResource("Wi-Fi Network", bundle: .module)) {
                TextField(LocalizedStringResource("Network Name (SSID)", bundle: .module), text: $ssid)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker(LocalizedStringResource("Security", bundle: .module), selection: $security) {
                    ForEach(WiFiSecurity.allCases, id: \.self) { security in
                        Text(security.title).tag(security)
                    }
                }
                if security != .none {
                    SecureField(LocalizedStringResource("Password", bundle: .module), text: $wifiPassword)
                }
                Toggle(LocalizedStringResource("Hidden Network", bundle: .module), isOn: $hiddenNetwork)
            }
        case .contact:
            Section(LocalizedStringResource("Contact", bundle: .module)) {
                TextField(LocalizedStringResource("Name", bundle: .module), text: $contactName)
                    .textContentType(.name)
                TextField(LocalizedStringResource("Phone", bundle: .module), text: $contactPhone)
                    .textContentType(.telephoneNumber)
                    .keyboardType(.phonePad)
                TextField(LocalizedStringResource("Email", bundle: .module), text: $contactEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField(LocalizedStringResource("Organization", bundle: .module), text: $contactOrganization)
                    .textContentType(.organizationName)
            }
        }

        Section {
            Picker(LocalizedStringResource("Error Correction", bundle: .module), selection: $correction) {
                ForEach(QRErrorCorrection.allCases, id: \.self) { level in
                    Text(level.title).tag(level)
                }
            }
        } footer: {
            Text("Higher error correction keeps the code readable when it is damaged, but makes it denser.", bundle: .module)
        }

        // The code itself, with share and copy actions.
        if let payload {
            Section(LocalizedStringResource("QR Code", bundle: .module)) {
                switch Result(catching: { try RenderedQRCode(string: payload.encodedString, correction: correction) }) {
                case .success(let rendered):
                    QRCodeImageView(image: rendered.preview, accessibilityLabel: payload.imageAccessibilityLabel)
                        .padding(.vertical)

                    ShareLink(
                        item: QRCodePNG(string: payload.encodedString, correction: correction),
                        preview: SharePreview("QR Code", image: Image(uiImage: rendered.copyImage))
                    ) {
                        Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                    }
                    .accessibilityLabel(LocalizedStringResource("Share QR code image", bundle: .module))

                    CopyButton(image: rendered.copyImage, accessibilityLabel: LocalizedStringResource("Copy QR code image", bundle: .module))
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    // MARK: - Scan

    @ViewBuilder
    private var scanSections: some View {
        Section {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(LocalizedStringResource("Choose Photo", bundle: .module), systemImage: "photo")
            }
            .accessibilityLabel(LocalizedStringResource("Choose a photo to scan", bundle: .module))

            cameraRow
        } footer: {
            Text("Photos are read on this device and never uploaded.", bundle: .module)
        }

        if isDecoding {
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        } else if let scanError {
            Section {
                Label(scanError, systemImage: "exclamationmark.triangle")
            }
        }

        ForEach(scanResults) { result in
            Section {
                scanResultRows(result.payload, raw: result.string)
            } header: {
                Text(result.payload.typeTitle)
            }
        }
    }

    /// "Scan with Camera", or an explanation when the live scanner cannot
    /// run here, for example in the Simulator or without camera access.
    @ViewBuilder
    private var cameraRow: some View {
        if !QRCameraScanner.isSupported {
            ContentUnavailableView(
                LocalizedStringResource("Camera Scanning Unavailable", bundle: .module),
                systemImage: "camera",
                description: Text("This device can't scan QR codes with the camera. Choose a photo instead.", bundle: .module)
            )
        } else if !QRCameraScanner.isAvailable {
            ContentUnavailableView(
                LocalizedStringResource("Camera Access Needed", bundle: .module),
                systemImage: "camera",
                description: Text("Allow camera access for Penknife in Settings to scan with the camera.", bundle: .module)
            )
        } else {
            Button {
                isShowingCamera = true
            } label: {
                Label(LocalizedStringResource("Scan with Camera", bundle: .module), systemImage: "camera")
            }
        }
    }

    /// The live scanner in a sheet; the first code found is added to the
    /// results and the sheet closes.
    private var cameraSheet: some View {
        NavigationStack {
            QRCameraScanner { string in
                addResults([string])
                isShowingCamera = false
            }
            .ignoresSafeArea()
            .navigationTitle(LocalizedStringResource("Scan QR Code", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringResource("Cancel", bundle: .module)) { isShowingCamera = false }
                }
            }
        }
    }

    /// The rows for one result: its content by type, then actions. Links
    /// show the full URL and only open after confirmation.
    @ViewBuilder
    private func scanResultRows(_ payload: QRPayload, raw: String) -> some View {
        switch payload {
        case .url(let url):
            Text(verbatim: url.absoluteString)
                .textSelection(.enabled)
            CopyButton(url: url, accessibilityLabel: LocalizedStringResource("Copy link", bundle: .module))
            Button {
                linkToOpen = url
            } label: {
                Label(LocalizedStringResource("Open Link", bundle: .module), systemImage: "safari")
            }
            .accessibilityLabel(LocalizedStringResource("Open link", bundle: .module))
        case .text(let text):
            Text(verbatim: text)
                .textSelection(.enabled)
            CopyButton(text: text, accessibilityLabel: LocalizedStringResource("Copy text", bundle: .module))
        case .wifi(let ssid, let password, let security, let hidden):
            LabeledContent(LocalizedStringResource("Network", bundle: .module), value: ssid)
            LabeledContent(LocalizedStringResource("Security", bundle: .module)) { Text(security.title) }
            if let password {
                LabeledContent(LocalizedStringResource("Password", bundle: .module), value: password)
                    .textSelection(.enabled)
                CopyButton(sensitiveText: password, accessibilityLabel: LocalizedStringResource("Copy Wi-Fi password", bundle: .module))
            }
            if hidden {
                LabeledContent(LocalizedStringResource("Hidden", bundle: .module), value: String(localized: "Yes", bundle: .module))
            }
        case .contact(let name, let phone, let email, let organization):
            LabeledContent(LocalizedStringResource("Name", bundle: .module), value: name)
            if let phone { LabeledContent(LocalizedStringResource("Phone", bundle: .module), value: phone) }
            if let email { LabeledContent(LocalizedStringResource("Email", bundle: .module), value: email) }
            if let organization { LabeledContent(LocalizedStringResource("Organization", bundle: .module), value: organization) }
            CopyButton(text: raw, accessibilityLabel: LocalizedStringResource("Copy contact card", bundle: .module))
        }
    }

    /// Adds decoded strings to the top of the results, skipping duplicates.
    private func addResults(_ strings: [String]) {
        let new = strings.filter { string in !scanResults.contains { $0.string == string } }
        scanResults.insert(contentsOf: new.map { ScanResult(string: $0) }, at: 0)
    }

    /// Loads the picked photo and decodes every QR code in it.
    private func decodePickedPhoto() async {
        guard let photoItem else { return }
        isDecoding = true
        scanError = nil
        defer { isDecoding = false }
        do {
            guard let data = try await photoItem.loadTransferable(type: Data.self) else {
                throw QRDecoderError.unreadableImage
            }
            let strings = try await QRDecoder.decode(imageData: data)
            if strings.isEmpty {
                scanError = String(localized: "No QR code found in this photo.", bundle: .module)
            }
            addResults(strings)
        } catch {
            scanError = error.localizedDescription
        }
    }
}

#Preview("Create") {
    NavigationStack {
        QRStudioView(mode: .create, kind: .link, link: "https://www.example.com/article?id=42")
    }
}

#Preview("Scan") {
    NavigationStack {
        QRStudioView(
            mode: .scan,
            scanResults: [
                "https://www.example.com/article?id=42&utm_source=newsletter",
                QRPayload.wifi(ssid: "Home Network", password: "correct-horse", security: .wpa, hidden: false).encodedString,
                QRPayload.contact(name: "Jane Appleseed", phone: "+1 555 0100", email: "jane@example.com", organization: nil).encodedString,
                "Meet at the north entrance.",
            ]
        )
    }
}
