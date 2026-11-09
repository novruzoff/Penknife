import NetworkTools
import Observation
import PenknifeCore
import PenknifeUI
import SwiftUI
import UIKit

/// The in-app Network Tools screen: four checks, each run only when tapped
/// and only against the host typed.
///
/// The open check, the hosts typed and the last results live in a
/// ``NetworkToolsSession`` from the tool's session, so a width change
/// (folding or unfolding), which rebuilds the screens, keeps them.
@MainActor
public struct NetworkToolsView: View {
    public init() {}

    public var body: some View {
        ToolSessionReader(id: NetworkToolsEngine.descriptor.id, make: { NetworkToolsSession() }) { session in
            NetworkToolsHome(session: session)
        }
    }
}

/// One of the four checks, as the open screen.
enum NetworkCheck: Hashable {
    case https, dns, tcp, status
}

/// Network Tools' open check and each check's input and last result.
///
/// When the width changes, a check that is still running is stopped (its
/// progress was on the old screen); its input stays, so it can be run
/// again with one tap.
@MainActor
@Observable
final class NetworkToolsSession: ToolSessionWidthObserver {
    /// The check whose screen is open; a rebuilt list opens it again.
    var openCheck: NetworkCheck?
    let https = HTTPInspectorDraft()
    let dns = DNSLookupDraft()
    let tcp = TCPLatencyDraft()
    let status = NetworkStatusDraft()

    func containerDidChange() {
        https.run.interrupt()
        dns.run.interrupt()
        tcp.run.interrupt()
        status.run.interrupt()
    }
}

/// The list of checks.
struct NetworkToolsHome: View {
    @Bindable var session: NetworkToolsSession
    @Environment(\.toolSessions) private var store
    @Environment(\.toolContainer) private var container

    /// The screen this stack shows. It starts empty and is set from the
    /// session once the list is on screen: a destination set while the
    /// stack is built or resized is not pushed and is cleared instead.
    @State private var shown: NetworkCheck?

    /// The session's open screen; a container being torn down after a
    /// width change cannot close it (see `ToolSessionStore.guarding`).
    private var openScreen: Binding<NetworkCheck?> {
        store?.containers.guarding($session.openCheck, in: container) ?? $session.openCheck
    }

    var body: some View {
        Form {
            Section {
                // Rows set the session's open check, so a rebuilt stack can
                // show the same check again.
                SessionNavigationRow { shown = .https } label: {
                    toolLabel(LocalizedStringResource("HTTPS Inspector", bundle: .module), "lock.shield")
                }
                SessionNavigationRow { shown = .dns } label: {
                    toolLabel(LocalizedStringResource("DNS Lookup", bundle: .module), "list.bullet.rectangle")
                }
                SessionNavigationRow { shown = .tcp } label: {
                    toolLabel(LocalizedStringResource("TCP Latency", bundle: .module), "stopwatch")
                }
                SessionNavigationRow { shown = .status } label: {
                    toolLabel(LocalizedStringResource("Network Status", bundle: .module), "antenna.radiowaves.left.and.right")
                }
            }
        }
        .navigationTitle(Text(NetworkToolsEngine.descriptor.title))
        // Shows the screen that was open before the stack was rebuilt,
        // once the size transition and this list's own push are over.
        .task {
            guard shown == nil, let open = openScreen.wrappedValue else { return }
            try? await Task.sleep(for: NavigationContainerSwitch.restoreDelay)
            if shown == nil { shown = open }
        }
        .onChange(of: shown) { _, newValue in
            openScreen.wrappedValue = newValue
        }
        .navigationDestination(item: $shown) { check in
            switch check {
            case .https: HTTPInspectorScreen(draft: session.https)
            case .dns: DNSLookupScreen(draft: session.dns)
            case .tcp: TCPLatencyScreen(draft: session.tcp)
            case .status: NetworkStatusScreen(draft: session.status)
            }
        }
    }

    private func toolLabel(_ title: LocalizedStringResource, _ icon: String) -> some View {
        Label {
            Text(title)
        } icon: {
            // Tinted, as in a navigation link.
            Image(systemName: icon)
                .foregroundStyle(.tint)
        }
    }
}

/// Copy and Share for a check's text report, as toolbar icons
/// (``SwiftUICore/View/resultToolbar(isShareSheet:items:)``); nothing
/// before there is a report.
struct ReportActions: View {
    let report: String?

    var body: some View {
        if let report {
            CopyButton(text: report, accessibilityLabel: LocalizedStringResource("Copy result", bundle: .module))
                .inToolbar()
            ShareLink(item: report) {
                Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// While a check runs, its progress and Cancel; afterwards, the error of
/// the last run. The Run button itself is the screen's primary action
/// (``RunButton``), pinned at the bottom.
struct RunControls<Value: Sendable>: View {
    let run: NetworkRun<Value>

    var body: some View {
        if run.isRunning || run.error != nil {
            Section {
                if run.isRunning {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(LocalizedStringResource("Running", bundle: .module))
                    Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) { run.cancel() }
                }
                if let error = run.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

/// A check's Run button, the screen's primary action.
struct RunButton<Value: Sendable>: View {
    let run: NetworkRun<Value>
    let title: LocalizedStringResource
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "play.fill")
        }
        .disabled(!isEnabled || run.isRunning)
    }
}

/// Why the address typed can't be checked, shown under its field after
/// Run is tapped, until the address changes (``SubmitValidation``).
struct HostProblemRow: View {
    let problem: NetworkToolsError?

    var body: some View {
        if let message = problem?.errorDescription {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }
}

/// A host text field without autocorrection or capitals.
struct HostField: View {
    let title: LocalizedStringResource
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.URL)
            .textContentType(.URL)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.go)
    }
}

// MARK: - HTTPS inspector

/// The HTTPS inspector's address and last result.
@MainActor
@Observable
final class HTTPInspectorDraft {
    var address: String {
        didSet { if address != oldValue { inputChanged() } }
    }
    let run = NetworkRun<HTTPInspection>()
    /// An http:// address or a host that isn't a full internet address,
    /// found when Run is tapped.
    private(set) var validation = SubmitValidation<NetworkToolsError>()

    init(address: String = "") {
        self.address = address
    }

    /// Run is enabled as soon as something is typed.
    var canRun: Bool { SubmitValidation<NetworkToolsError>.hasInput(address) }

    /// Checks the address when Run is tapped; `false` shows the problem,
    /// and only it.
    func submit() -> Bool {
        let valid = validation.submit(HTTPInspector.problem(with: address))
        if !valid { run.clear() }
        return valid
    }

    /// A new address: its problem and the last result no longer apply.
    private func inputChanged() {
        validation.inputChanged()
        run.clear()
    }
}

struct HTTPInspectorScreen: View {
    @Bindable var draft: HTTPInspectorDraft
    var isShareSheet = false
    private var run: NetworkRun<HTTPInspection> { draft.run }

    var body: some View {
        Form {
            Section {
                HostField(title: LocalizedStringResource("https://example.com", bundle: .module), text: $draft.address)
                    .onSubmit { if draft.canRun, !run.isRunning { start() } }
                HostProblemRow(problem: draft.validation.problem)
            }
            RunControls(run: run)
            if let result = run.value {
                summary(result)
                if !result.redirects.isEmpty {
                    Section(LocalizedStringResource("Redirects", bundle: .module)) {
                        ForEach(Array(result.redirects.enumerated()), id: \.offset) { _, hop in
                            VStack(alignment: .leading) {
                                Text("\(hop.statusCode) \(hop.url.absoluteString)", bundle: .module)
                                Text("→ \(hop.location.absoluteString)", bundle: .module)
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .textSelection(.enabled)
                        }
                    }
                }
                if let timing = result.timing { timingSection(timing) }
                Section(LocalizedStringResource("Headers", bundle: .module)) {
                    ForEach(Array(result.headers.enumerated()), id: \.offset) { _, header in
                        VStack(alignment: .leading) {
                            Text(header.name)
                                .font(.subheadline.bold())
                            Text(header.value)
                                .font(.subheadline.monospaced())
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                ForEach(Array(result.certificates.enumerated()), id: \.offset) { index, certificate in
                    certificateSection(certificate, index: index)
                }
            }
        }
        .navigationTitle(LocalizedStringResource("HTTPS Inspector", bundle: .module))
        .resultToolbar(isShareSheet: isShareSheet) {
            ReportActions(report: run.value?.report)
        }
        .primaryActionBar(isShareSheet: isShareSheet) {
            RunButton(run: run, title: LocalizedStringResource("Run", bundle: .module), isEnabled: draft.canRun, action: start)
        }
    }

    private func start() {
        guard draft.submit() else { return }
        let text = draft.address
        let inspector = HTTPInspector()
        run.start { try await inspector.inspect(text) }
    }

    private func summary(_ result: HTTPInspection) -> some View {
        Section(LocalizedStringResource("Response", bundle: .module)) {
            LabeledContent(LocalizedStringResource("Status", bundle: .module)) {
                Text("\(result.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: result.statusCode))", bundle: .module)
            }
            LabeledContent(LocalizedStringResource("Final Address", bundle: .module)) {
                Text(result.finalURL.absoluteString)
                    .textSelection(.enabled)
            }
            if let version = result.tlsVersion {
                LabeledContent(LocalizedStringResource("Encryption", bundle: .module), value: version)
            }
        }
    }

    private func timingSection(_ timing: HTTPInspection.Timing) -> some View {
        Section(LocalizedStringResource("Timing", bundle: .module)) {
            timingRow(LocalizedStringResource("DNS", bundle: .module), timing.dns)
            timingRow(LocalizedStringResource("Connect", bundle: .module), timing.connect)
            timingRow(LocalizedStringResource("TLS Handshake", bundle: .module), timing.tls)
            timingRow(LocalizedStringResource("First Byte", bundle: .module), timing.firstByte)
            timingRow(LocalizedStringResource("Total", bundle: .module), timing.total)
        }
    }

    private func timingRow(_ title: LocalizedStringResource, _ seconds: Double?) -> some View {
        LabeledContent(title) {
            Text(seconds.map { TCPLatencyResult.milliseconds(.milliseconds($0 * 1000)) } ?? "—")
                .monospacedDigit()
        }
    }

    private func certificateSection(_ certificate: CertificateInfo, index: Int) -> some View {
        Section(index == 0 ? "Site Certificate" : "Certificate \(index + 1)") {
            LabeledContent(LocalizedStringResource("Subject", bundle: .module)) { Text(certificate.subject).textSelection(.enabled) }
            LabeledContent(LocalizedStringResource("Issuer", bundle: .module)) { Text(certificate.issuer).textSelection(.enabled) }
            if let from = certificate.notBefore {
                LabeledContent(LocalizedStringResource("Valid From", bundle: .module)) { Text(from, format: .dateTime.year().month().day()) }
            }
            if let to = certificate.notAfter {
                LabeledContent(LocalizedStringResource("Valid Until", bundle: .module)) { Text(to, format: .dateTime.year().month().day()) }
            }
            if !certificate.alternativeNames.isEmpty {
                LabeledContent(LocalizedStringResource("Other Names", bundle: .module)) {
                    Text(certificate.alternativeNames.joined(separator: "\n"))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

// MARK: - DNS

/// DNS Lookup's host, record types and last result.
@MainActor
@Observable
final class DNSLookupDraft {
    var host: String {
        didSet { if host != oldValue { inputChanged() } }
    }
    var types = Set(DNSRecordType.allCases) {
        didSet { if types != oldValue { inputChanged() } }
    }
    let run = NetworkRun<[DNSTypeResult]>()
    /// A host that isn't a valid name or address, found when Look Up is
    /// tapped.
    private(set) var validation = SubmitValidation<NetworkToolsError>()

    init(host: String = "") {
        self.host = host
    }

    /// Look Up is enabled once a host is typed and a record type is on.
    var canRun: Bool { SubmitValidation<NetworkToolsError>.hasInput(host) && !types.isEmpty }

    /// Checks the host when Look Up is tapped; `false` shows the problem,
    /// and only it.
    func submit() -> Bool {
        let valid = validation.submit(HostInput.problem(with: host))
        if !valid { run.clear() }
        return valid
    }

    /// A new host or record types: the problem and the last result no
    /// longer apply.
    private func inputChanged() {
        validation.inputChanged()
        run.clear()
    }
}

struct DNSLookupScreen: View {
    @Bindable var draft: DNSLookupDraft
    var isShareSheet = false
    private var run: NetworkRun<[DNSTypeResult]> { draft.run }

    var body: some View {
        Form {
            Section {
                HostField(title: LocalizedStringResource("example.com", bundle: .module), text: $draft.host)
                    .onSubmit { if draft.canRun, !run.isRunning { start() } }
                HostProblemRow(problem: draft.validation.problem)
            }
            Section(LocalizedStringResource("Record Types", bundle: .module)) {
                ForEach(DNSRecordType.allCases, id: \.self) { type in
                    Toggle(type.rawValue, isOn: Binding {
                        draft.types.contains(type)
                    } set: { on in
                        if on { draft.types.insert(type) } else { draft.types.remove(type) }
                    })
                }
            }
            RunControls(run: run)
            if let results = run.value {
                ForEach(results) { result in
                    Section(result.type.rawValue) {
                        if result.records.isEmpty {
                            Text("No records", bundle: .module)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(result.records.enumerated()), id: \.offset) { _, record in
                            VStack(alignment: .leading) {
                                Text(record.value)
                                    .monospaced()
                                    .textSelection(.enabled)
                                Text("TTL \(record.ttl) s", bundle: .module)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .navigationTitle(LocalizedStringResource("DNS Lookup", bundle: .module))
        .resultToolbar(isShareSheet: isShareSheet) {
            ReportActions(report: run.value.map(report))
        }
        .primaryActionBar(isShareSheet: isShareSheet) {
            RunButton(run: run, title: LocalizedStringResource("Look Up", bundle: .module), isEnabled: draft.canRun, action: start)
        }
    }

    /// The lookup's text report, for Copy and Share.
    private func report(_ results: [DNSTypeResult]) -> String {
        DNSLookup.report(host: (try? HostInput(draft.host).host) ?? draft.host, results: results.map { ($0.type, $0.records) })
    }

    private func start() {
        guard draft.submit() else { return }
        let text = draft.host
        let chosen = DNSRecordType.allCases.filter(draft.types.contains)
        let lookup = DNSLookup()
        run.start {
            let input = try HostInput(text)
            return try await lookup.lookUp(input, types: chosen).map { DNSTypeResult(type: $0.0, records: $0.1) }
        }
    }
}

/// One record type's answers, for lists.
struct DNSTypeResult: Sendable, Identifiable {
    var id: DNSRecordType { type }
    let type: DNSRecordType
    let records: [DNSRecord]
}

// MARK: - TCP latency

/// TCP Latency's host, port and last result.
@MainActor
@Observable
final class TCPLatencyDraft {
    var host = "" {
        didSet { if host != oldValue { inputChanged() } }
    }
    var port = "443" {
        didSet { if port != oldValue { inputChanged() } }
    }
    let run = NetworkRun<TCPLatencyResult>()
    /// A host that isn't a valid name or address, found when Run is tapped.
    private(set) var validation = SubmitValidation<NetworkToolsError>()

    /// Run is enabled as soon as a host is typed.
    var canRun: Bool { SubmitValidation<NetworkToolsError>.hasInput(host) }

    /// The ports a check can use.
    static let portRange = 1...65535

    /// Checks the host and the port when Run is tapped; `false` shows the
    /// problem, and only it. An empty port uses one in the host
    /// ("example.com:8443"), if there is one.
    func submit() -> Bool {
        let valid = validation.submit(HostInput.problem(with: host) ?? portProblem)
        if !valid { run.clear() }
        return valid
    }

    /// The port to check: the one typed, or the host's own when the field
    /// is empty. `nil` when there is none; only after ``submit()``.
    var checkedPort: Int? {
        if port.trimmingCharacters(in: .whitespaces).isEmpty {
            return (try? HostInput(host))?.port
        }
        return try? NumberInput.parse(port, in: Self.portRange).get()
    }

    private var portProblem: NetworkToolsError? {
        checkedPort == nil ? .invalidPort : nil
    }

    /// A new host or port: the problem and the last result no longer apply.
    private func inputChanged() {
        validation.inputChanged()
        run.clear()
    }
}

struct TCPLatencyScreen: View {
    @Bindable var draft: TCPLatencyDraft
    private var run: NetworkRun<TCPLatencyResult> { draft.run }

    var body: some View {
        Form {
            Section {
                HostField(title: LocalizedStringResource("example.com", bundle: .module), text: $draft.host)
                    .onSubmit { if draft.canRun, !run.isRunning { start() } }
                LabeledContent(LocalizedStringResource("Port", bundle: .module)) {
                    TextField(LocalizedStringResource("443", bundle: .module), text: $draft.port)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(LocalizedStringResource("Port", bundle: .module))
                }
                // The host's or the port's problem, after Run.
                HostProblemRow(problem: draft.validation.problem)
            }
            RunControls(run: run)
            if let result = run.value {
                Section(LocalizedStringResource("Samples", bundle: .module)) {
                    ForEach(Array(result.samples.enumerated()), id: \.offset) { index, sample in
                        LabeledContent(LocalizedStringResource("\(index + 1)", bundle: .module)) {
                            Text(sample.map(TCPLatencyResult.milliseconds) ?? String(localized: "Failed", bundle: .module))
                                .monospacedDigit()
                        }
                    }
                }
                if let minimum = result.minimum, let average = result.average, let maximum = result.maximum {
                    Section(LocalizedStringResource("Summary", bundle: .module)) {
                        LabeledContent(LocalizedStringResource("Address", bundle: .module), value: result.address.description)
                        LabeledContent(LocalizedStringResource("Minimum", bundle: .module), value: TCPLatencyResult.milliseconds(minimum))
                        LabeledContent(LocalizedStringResource("Average", bundle: .module), value: TCPLatencyResult.milliseconds(average))
                        LabeledContent(LocalizedStringResource("Maximum", bundle: .module), value: TCPLatencyResult.milliseconds(maximum))
                    }
                }
            }
        }
        .navigationTitle(LocalizedStringResource("TCP Latency", bundle: .module))
        .resultToolbar(isShareSheet: false) {
            ReportActions(report: run.value?.report)
        }
        .primaryActionBar(isShareSheet: false) {
            RunButton(run: run, title: LocalizedStringResource("Run", bundle: .module), isEnabled: draft.canRun, action: start)
        }
    }

    private func start() {
        guard draft.submit(), let number = draft.checkedPort else { return }
        let text = draft.host
        let latency = TCPLatency()
        run.start {
            let input = try HostInput(text)
            return try await latency.measure(input, port: number)
        }
    }
}

// MARK: - Network status

/// Network Status's last snapshot.
@MainActor
@Observable
final class NetworkStatusDraft {
    let run = NetworkRun<NetworkStatusSnapshot>()
}

struct NetworkStatusScreen: View {
    let draft: NetworkStatusDraft
    private var run: NetworkRun<NetworkStatusSnapshot> { draft.run }
    @Environment(\.openURL) private var openURL
    /// The Wi-Fi name, read only on request and kept only while this
    /// screen is open, never in the draft.
    @State private var wifiName = WiFiNameReader()

    var body: some View {
        Form {
            RunControls(run: run)
            // The rows are there from the start, with a dash until the
            // first check, so a value never reads "No" before it is known.
            connectionSection(run.value)
            if let status = run.value {
                wifiSection(isOnWiFi: status.interfaces.contains { $0.type == .wifi })
                if !status.addresses.isEmpty {
                    Section(LocalizedStringResource("Local Addresses", bundle: .module)) {
                        ForEach(Array(status.addresses.enumerated()), id: \.offset) { _, address in
                            LabeledContent(status.addressTitle(address)) {
                                Text(verbatim: address.address)
                                    .monospaced()
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(LocalizedStringResource("Network Status", bundle: .module))
        .resultToolbar(isShareSheet: false) {
            ReportActions(report: run.value?.report)
        }
        .primaryActionBar(isShareSheet: false) {
            RunButton(run: run, title: LocalizedStringResource("Check Now", bundle: .module), isEnabled: true) {
                // A new check may be on another network: ask again.
                wifiName.reset()
                run.start { await NetworkStatusSnapshot.current() }
            }
        }
    }

    /// Status, interfaces, router, VPN, cellular and the path's
    /// capabilities; each value is a dash until a check has run.
    private func connectionSection(_ status: NetworkStatusSnapshot?) -> some View {
        let none = String(localized: "None", bundle: .module)
        return Section(LocalizedStringResource("Connection", bundle: .module)) {
            row(LocalizedStringResource("Status", bundle: .module), status?.statusTitle)
            row(LocalizedStringResource("Interface", bundle: .module), status.map { $0.primaryInterface?.type.title ?? none })
            row(LocalizedStringResource("Available Interfaces", bundle: .module), status.map { $0.interfaces.isEmpty ? none : $0.interfaces.map(\.title).joined(separator: "\n") })
            row(LocalizedStringResource("Router", bundle: .module), status.map { $0.gateways.isEmpty ? none : $0.gateways.joined(separator: "\n") })
                .textSelection(.enabled)
            row(LocalizedStringResource("VPN", bundle: .module), status.map { onOff($0.isVPNActive) })
            if let status, !status.radioTechnologyTitles.isEmpty {
                row(LocalizedStringResource("Cellular", bundle: .module), status.radioTechnologyTitles.joined(separator: ", "))
            }
            row(LocalizedStringResource("DNS", bundle: .module), status.map { yesNo($0.supportsDNS) })
            row(LocalizedStringResource("IPv4", bundle: .module), status.map { yesNo($0.supportsIPv4) })
            row(LocalizedStringResource("IPv6", bundle: .module), status.map { yesNo($0.supportsIPv6) })
            row(LocalizedStringResource("Low Data Mode", bundle: .module), status.map { onOff($0.isConstrained) })
            row(LocalizedStringResource("Expensive", bundle: .module), status.map { yesNo($0.isExpensive) })
            row(LocalizedStringResource("Low Power Mode", bundle: .module), status.map { onOff($0.isLowPowerMode) })
        }
    }

    /// A value row; "—" before the first check.
    private func row(_ title: LocalizedStringResource, _ value: String?) -> some View {
        LabeledContent(title, value: value ?? "—")
    }

    /// The Wi-Fi name, opt-in: location is asked for only when Show Wi-Fi
    /// Name is tapped.
    private func wifiSection(isOnWiFi: Bool) -> some View {
        Section(LocalizedStringResource("Wi-Fi", bundle: .module)) {
            switch wifiName.state {
            case .shown(let name):
                LabeledContent(LocalizedStringResource("Wi-Fi Name", bundle: .module)) {
                    Text(verbatim: name)
                        .textSelection(.enabled)
                }
            case .asking:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(LocalizedStringResource("Getting the Wi-Fi name", bundle: .module))
            case .idle, .notOnWiFi, .approximate, .denied, .unavailable:
                if let message = wifiName.state.message {
                    Label(message, systemImage: wifiName.state.offersSettings ? "location.slash" : "wifi.slash")
                }
                Button(LocalizedStringResource("Show Wi-Fi Name", bundle: .module), systemImage: "wifi") {
                    Task { await wifiName.show(isOnWiFi: isOnWiFi) }
                }
                if wifiName.state.offersSettings {
                    Button(LocalizedStringResource("Open Settings", bundle: .module), systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
            }
        }
    }

    private func yesNo(_ value: Bool) -> String {
        value ? String(localized: "Yes", bundle: .module) : String(localized: "No", bundle: .module)
    }

    private func onOff(_ value: Bool) -> String {
        value ? String(localized: "On", bundle: .module) : String(localized: "Off", bundle: .module)
    }
}

// MARK: - Share sheet

/// Network Tools in the share sheet: a shared link opens the HTTPS
/// inspector and shared text opens DNS Lookup, each filled in but not run
/// until the user taps.
@MainActor
public struct NetworkToolsShareView: View {
    private let input: ToolInput?
    private let onDone: () -> Void
    // The share sheet has no session store; it owns its drafts.
    @State private var https: HTTPInspectorDraft
    @State private var dns: DNSLookupDraft

    public init(inputs: [ToolInput], onDone: @escaping () -> Void) {
        input = inputs.first
        self.onDone = onDone
        var address = "", host = ""
        switch inputs.first {
        case .url(let url): address = url.absoluteString
        case .text(let text): host = text.trimmingCharacters(in: .whitespacesAndNewlines)
        default: break
        }
        _https = State(initialValue: HTTPInspectorDraft(address: address))
        _dns = State(initialValue: DNSLookupDraft(host: host))
    }

    public var body: some View {
        Group {
            switch input {
            case .url:
                HTTPInspectorScreen(draft: https, isShareSheet: true)
            case .text:
                DNSLookupScreen(draft: dns, isShareSheet: true)
            default:
                ContentUnavailableView(LocalizedStringResource("Nothing to Check", bundle: .module), systemImage: "network")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }
        }
    }
}
