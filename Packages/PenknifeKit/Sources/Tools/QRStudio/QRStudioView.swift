import Observation
import PhotosUI
import SwiftUI
import PenknifeCore
import PenknifeUI

/// The in-app QR Studio screen: create QR codes for links, text, Wi-Fi
/// networks and contacts, or scan them from a photo or the camera.
///
/// Nothing on this screen is saved. Its fields live in a ``QRStudioDraft``
/// from the tool's session, so a width change (folding or unfolding),
/// which rebuilds the screen, keeps them; leaving the tool releases them.
/// The Wi-Fi password is only ever in memory, while QR Studio is open.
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

    public init() {}

    public var body: some View {
        ToolSessionReader(id: QRStudioEngine.descriptor.id, make: { QRStudioDraft() }) { draft in
            QRStudioScreen(draft: draft)
        }
    }
}

/// QR Studio's mode, fields and scan results, kept in the tool's session.
/// One set of fields per payload kind, kept while switching kinds.
@MainActor
@Observable
final class QRStudioDraft {
    var mode: QRStudioView.Mode
    var kind: QRStudioView.PayloadKind
    var link: String
    var text = ""
    var ssid = ""
    var wifiPassword = ""
    var security: WiFiSecurity = .wpa
    var hiddenNetwork = false
    var contactName = ""
    var contactPhone = ""
    var contactEmail = ""
    var contactOrganization = ""
    var correction: QRErrorCorrection = .medium
    var scanResults: [QRStudioView.ScanResult]
    var scanError: String?

    /// A draft in a given state; previews use the arguments.
    init(mode: QRStudioView.Mode = .create, kind: QRStudioView.PayloadKind = .link, link: String = "", scanResults: [String] = []) {
        self.mode = mode
        self.kind = kind
        self.link = link
        self.scanResults = scanResults.map { QRStudioView.ScanResult(string: $0) }
    }

    /// Removes one scan result, e.g. swiped away. Scans live only in this
    /// draft, in memory, so nothing else is deleted; Create mode's fields
    /// are separate and stay as they are.
    func removeScan(id: QRStudioView.ScanResult.ID) {
        scanResults.removeAll { $0.id == id }
    }

    /// Removes every scan result, after Clear Scans is confirmed. Only the
    /// results go: Create mode's fields, the chosen kind and the error
    /// correction stay, and so does the last scan's error, if any, which
    /// is about the photo just read.
    func clearScans() {
        scanResults = []
    }
}

/// The QR Studio screen; its fields come from the session's draft (see
/// ``QRStudioView``).
struct QRStudioScreen: View {
    typealias Mode = QRStudioView.Mode
    typealias PayloadKind = QRStudioView.PayloadKind
    typealias ScanResult = QRStudioView.ScanResult

    @Bindable var draft: QRStudioDraft

    // Transient: the photo being read, the camera sheet and a link waiting
    // for confirmation are not kept across a rebuild.
    @State private var photoItem: PhotosPickerItem?
    @State private var isDecoding = false
    @State private var isShowingCamera = false
    @State private var linkToOpen: URL?
    /// Whether Clear Scans is asking for confirmation.
    @State private var isConfirmingClearScans = false

    @Environment(\.openURL) private var openURL

    var body: some View {
        // Rendered once per update, for the code's section and the toolbar.
        let code = draft.mode == .create ? payload.map { payload in
            (payload, Result { try RenderedQRCode(string: payload.encodedString, correction: draft.correction) })
        } : nil
        Form {
            Section {
                Picker(LocalizedStringResource("Mode", bundle: .module), selection: $draft.mode) {
                    Text("Create", bundle: .module).tag(Mode.create)
                    Text("Scan", bundle: .module).tag(Mode.scan)
                }
                .pickerStyle(.segmented)
            }

            switch draft.mode {
            case .create:
                createSections(code)
            case .scan:
                scanSections
            }
        }
        // The photo or code inside keeps clear of a fold, measured on the
        // form itself so scrolling never changes it.
        .measuresFoldForContent()
        .navigationTitle(Text(QRStudioEngine.descriptor.title))
        // Copy and Share for the code made.
        .resultToolbar(isShareSheet: false) {
            if case let (payload, .success(rendered))? = code {
                CopyButton(image: rendered.copyImage, accessibilityLabel: LocalizedStringResource("Copy QR code image", bundle: .module))
                    .inToolbar()
                ShareLink(
                    item: QRCodePNG(string: payload.encodedString, correction: draft.correction),
                    preview: SharePreview("QR Code", image: Image(uiImage: rendered.copyImage))
                ) {
                    Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                }
                .accessibilityLabel(LocalizedStringResource("Share QR code image", bundle: .module))
            }
        }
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
        switch draft.kind {
        case .link:
            let trimmed = draft.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard case .url(let url) = QRPayload.parse(trimmed) else { return nil }
            return .url(url)
        case .text:
            return draft.text.isEmpty ? nil : .text(draft.text)
        case .wifi:
            guard !draft.ssid.isEmpty else { return nil }
            return .wifi(
                ssid: draft.ssid,
                password: draft.security == .none || draft.wifiPassword.isEmpty ? nil : draft.wifiPassword,
                security: draft.security,
                hidden: draft.hiddenNetwork
            )
        case .contact:
            let name = draft.contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return .contact(
                name: name,
                phone: Self.optional(draft.contactPhone),
                email: Self.optional(draft.contactEmail),
                organization: Self.optional(draft.contactOrganization)
            )
        }
    }

    /// Trims `value` and returns `nil` when nothing is left.
    private static func optional(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @ViewBuilder
    private func createSections(_ code: (QRPayload, Result<RenderedQRCode, any Error>)?) -> some View {
        Section {
            Picker(LocalizedStringResource("Type", bundle: .module), selection: $draft.kind) {
                ForEach(PayloadKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
        }

        // The fields for the selected payload type.
        switch draft.kind {
        case .link:
            Section {
                TextField(LocalizedStringResource("https://example.com", bundle: .module), text: $draft.link, axis: .vertical)
                    .lineLimit(1...6)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(LocalizedStringResource("Link", bundle: .module))
            } header: {
                Text("Link", bundle: .module)
            }
        case .text:
            Section(LocalizedStringResource("Text", bundle: .module)) {
                TextField(LocalizedStringResource("Text", bundle: .module), text: $draft.text, axis: .vertical)
                    .lineLimit(3...8)
                    .accessibilityLabel(LocalizedStringResource("Text", bundle: .module))
            }
        case .wifi:
            Section(LocalizedStringResource("Wi-Fi Network", bundle: .module)) {
                TextField(LocalizedStringResource("Network Name (SSID)", bundle: .module), text: $draft.ssid)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker(LocalizedStringResource("Security", bundle: .module), selection: $draft.security) {
                    ForEach(WiFiSecurity.allCases, id: \.self) { security in
                        Text(security.title).tag(security)
                    }
                }
                if draft.security != .none {
                    SecureField(LocalizedStringResource("Password", bundle: .module), text: $draft.wifiPassword)
                }
                Toggle(LocalizedStringResource("Hidden Network", bundle: .module), isOn: $draft.hiddenNetwork)
            }
        case .contact:
            Section(LocalizedStringResource("Contact", bundle: .module)) {
                TextField(LocalizedStringResource("Name", bundle: .module), text: $draft.contactName)
                    .textContentType(.name)
                TextField(LocalizedStringResource("Phone", bundle: .module), text: $draft.contactPhone)
                    .textContentType(.telephoneNumber)
                    .keyboardType(.phonePad)
                TextField(LocalizedStringResource("Email", bundle: .module), text: $draft.contactEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField(LocalizedStringResource("Organization", bundle: .module), text: $draft.contactOrganization)
                    .textContentType(.organizationName)
            }
        }

        Section {
            Picker(LocalizedStringResource("Error Correction", bundle: .module), selection: $draft.correction) {
                ForEach(QRErrorCorrection.allCases, id: \.self) { level in
                    Text(level.title).tag(level)
                }
            }
        }

        // The code itself; Copy and Share are in the toolbar.
        if case let (payload, result)? = code {
            Section(LocalizedStringResource("QR Code", bundle: .module)) {
                switch result {
                case .success(let rendered):
                    QRCodeImageView(image: rendered.preview, accessibilityLabel: payload.imageAccessibilityLabel)
                        .padding(.vertical)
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
        }

        if isDecoding {
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        } else if let scanError = draft.scanError {
            Section {
                Label(scanError, systemImage: "exclamationmark.triangle")
            }
        }

        ForEach(draft.scanResults) { result in
            Section {
                scanResultRows(result.payload, raw: result.string)
                    // Each result is a section of several rows, so the list's
                    // onDelete (one row per item) doesn't fit. A modifier on
                    // the section's content applies to each of its rows: a
                    // swipe on any of them deletes this whole result. VoiceOver
                    // offers it as an action on each row.
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            draft.removeScan(id: result.id)
                        } label: {
                            Label(LocalizedStringResource("Delete", bundle: .module), systemImage: "trash")
                        }
                    }
            } header: {
                Text(result.payload.typeTitle)
            }
        }

        // Clear Scans after the last result, once there are two or more (a
        // single result is quicker to swipe away). A plain row in the
        // default tint; it asks first, since it removes every result.
        if draft.scanResults.count >= 2 {
            Section {
                Button(LocalizedStringResource("Clear Scans", bundle: .module)) {
                    isConfirmingClearScans = true
                }
                .confirmationDialog(
                    Text("Clear All Scans?", bundle: .module),
                    isPresented: $isConfirmingClearScans,
                    titleVisibility: .visible
                ) {
                    Button(LocalizedStringResource("Clear Scans", bundle: .module), role: .destructive) {
                        draft.clearScans()
                    }
                    Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) {}
                }
            }
        }
    }

    /// "Scan with Camera", or a note when the live scanner cannot run
    /// here, for example in the Simulator or without camera access.
    @ViewBuilder
    private var cameraRow: some View {
        if !QRCameraScanner.isSupported {
            ContentUnavailableView(
                LocalizedStringResource("Camera Scanning Unavailable", bundle: .module),
                systemImage: "camera"
            )
        } else if !QRCameraScanner.isAvailable {
            ContentUnavailableView {
                Label(LocalizedStringResource("Camera Access Needed", bundle: .module), systemImage: "camera")
            } actions: {
                Button(LocalizedStringResource("Open Settings", bundle: .module)) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }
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
            CopyableRow(CopyButton(url: url, accessibilityLabel: LocalizedStringResource("Copy link", bundle: .module))) {
                Text(verbatim: url.absoluteString)
                    .textSelection(.enabled)
            }
            Button {
                linkToOpen = url
            } label: {
                Label(LocalizedStringResource("Open Link", bundle: .module), systemImage: "safari")
            }
            .accessibilityLabel(LocalizedStringResource("Open link", bundle: .module))
        case .text(let text):
            CopyableRow(CopyButton(text: text, accessibilityLabel: LocalizedStringResource("Copy text", bundle: .module))) {
                Text(verbatim: text)
                    .textSelection(.enabled)
            }
        case .wifi(let ssid, let password, let security, let hidden):
            LabeledContent(LocalizedStringResource("Network", bundle: .module), value: ssid)
            LabeledContent(LocalizedStringResource("Security", bundle: .module)) { Text(security.title) }
            if let password {
                CopyableRow(CopyButton(sensitiveText: password, accessibilityLabel: LocalizedStringResource("Copy Wi-Fi password", bundle: .module))) {
                    LabeledContent(LocalizedStringResource("Password", bundle: .module), value: password)
                        .textSelection(.enabled)
                }
            }
            if hidden {
                LabeledContent(LocalizedStringResource("Hidden", bundle: .module), value: String(localized: "Yes", bundle: .module))
            }
        case .contact(let name, let phone, let email, let organization):
            // The whole card is copied from its first row.
            CopyableRow(CopyButton(text: raw, accessibilityLabel: LocalizedStringResource("Copy contact card", bundle: .module))) {
                LabeledContent(LocalizedStringResource("Name", bundle: .module), value: name)
            }
            if let phone { LabeledContent(LocalizedStringResource("Phone", bundle: .module), value: phone) }
            if let email { LabeledContent(LocalizedStringResource("Email", bundle: .module), value: email) }
            if let organization { LabeledContent(LocalizedStringResource("Organization", bundle: .module), value: organization) }
        }
    }

    /// Adds decoded strings to the top of the results, skipping duplicates.
    private func addResults(_ strings: [String]) {
        let new = strings.filter { string in !draft.scanResults.contains { $0.string == string } }
        draft.scanResults.insert(contentsOf: new.map { ScanResult(string: $0) }, at: 0)
    }

    /// Loads the picked photo and decodes every QR code in it.
    private func decodePickedPhoto() async {
        guard let photoItem else { return }
        isDecoding = true
        draft.scanError = nil
        defer { isDecoding = false }
        do {
            guard let data = try await photoItem.loadTransferable(type: Data.self) else {
                throw QRDecoderError.unreadableImage
            }
            let strings = try await QRDecoder.decode(imageData: data)
            if strings.isEmpty {
                draft.scanError = String(localized: "No QR code found in this photo.", bundle: .module)
            }
            addResults(strings)
        } catch {
            draft.scanError = error.localizedDescription
        }
    }
}

#Preview("Create") {
    NavigationStack {
        QRStudioScreen(draft: QRStudioDraft(mode: .create, kind: .link, link: "https://www.example.com/article?id=42"))
    }
}

#Preview("Scan") {
    NavigationStack {
        QRStudioScreen(draft: QRStudioDraft(
            mode: .scan,
            scanResults: [
                "https://www.example.com/article?id=42&utm_source=newsletter",
                QRPayload.wifi(ssid: "Home Network", password: "correct-horse", security: .wpa, hidden: false).encodedString,
                QRPayload.contact(name: "Jane Appleseed", phone: "+1 555 0100", email: "jane@example.com", organization: nil).encodedString,
                "Meet at the north entrance.",
            ]
        ))
    }
}
