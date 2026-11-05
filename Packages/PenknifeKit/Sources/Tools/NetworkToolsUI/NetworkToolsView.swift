import NetworkTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// The in-app Network Tools screen: four checks, each run only when tapped
/// and only against the host typed.
@MainActor
public struct NetworkToolsView: View {
    public init() {}

    public var body: some View {
        Form {
            Section {
                NavigationLink {
                    HTTPInspectorScreen()
                } label: {
                    toolLabel("HTTPS Inspector", "Status, redirects, headers, timing and certificates.", "lock.shield")
                }
                NavigationLink {
                    DNSLookupScreen()
                } label: {
                    toolLabel("DNS Lookup", "A, AAAA, CNAME, MX, TXT and NS records.", "list.bullet.rectangle")
                }
                NavigationLink {
                    TCPLatencyScreen()
                } label: {
                    toolLabel("TCP Latency", "How long connecting to a port takes.", "stopwatch")
                }
                NavigationLink {
                    NetworkStatusScreen()
                } label: {
                    toolLabel("Network Status", "How this iPhone is connected right now.", "antenna.radiowaves.left.and.right")
                }
            } footer: {
                Text("Nothing is sent until you tap Run, and only to the host you enter. Penknife never contacts devices on your local network.")
            }
        }
        .navigationTitle(Text(NetworkToolsEngine.descriptor.title))
    }

    private func toolLabel(_ title: LocalizedStringKey, _ summary: LocalizedStringKey, _ icon: String) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(title)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon)
        }
    }
}

/// Copy and Share for a check's text report.
struct ReportActions: View {
    let report: String

    var body: some View {
        Section {
            CopyButton(text: report, accessibilityLabel: "Copy result")
            ShareLink(item: report) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// The Run and Cancel buttons, and the error of the last run.
struct RunControls<Value: Sendable>: View {
    let run: NetworkRun<Value>
    let title: LocalizedStringKey
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Section {
            if run.isRunning {
                HStack {
                    ProgressView()
                        .accessibilityLabel("Running")
                    Spacer()
                    Button("Cancel", role: .cancel) { run.cancel() }
                }
            } else {
                Button(action: action) {
                    Label(title, systemImage: "play.fill")
                }
                .buttonStyle(.glassProminent)
                .disabled(!isEnabled)
            }
            if let error = run.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
    }
}

/// A host text field without autocorrection or capitals.
struct HostField: View {
    let title: LocalizedStringKey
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

struct HTTPInspectorScreen: View {
    @State private var address: String
    @State private var run = NetworkRun<HTTPInspection>()

    init(address: String = "") {
        _address = State(initialValue: address)
    }

    var body: some View {
        Form {
            Section {
                HostField(title: "https://example.com", text: $address)
                    .onSubmit(start)
            } footer: {
                Text("Only https:// addresses: iOS App Transport Security blocks unencrypted http. The page itself isn't downloaded, only its response headers.")
            }
            RunControls(run: run, title: "Run", isEnabled: !address.trimmingCharacters(in: .whitespaces).isEmpty, action: start)
            if let result = run.value {
                summary(result)
                if !result.redirects.isEmpty {
                    Section("Redirects") {
                        ForEach(Array(result.redirects.enumerated()), id: \.offset) { _, hop in
                            VStack(alignment: .leading) {
                                Text("\(hop.statusCode) \(hop.url.absoluteString)")
                                Text("→ \(hop.location.absoluteString)")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .textSelection(.enabled)
                        }
                    }
                }
                if let timing = result.timing { timingSection(timing) }
                Section("Headers") {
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
                ReportActions(report: result.report)
            }
        }
        .navigationTitle("HTTPS Inspector")
    }

    private func start() {
        let text = address
        let inspector = HTTPInspector()
        run.start { try await inspector.inspect(text) }
    }

    private func summary(_ result: HTTPInspection) -> some View {
        Section("Response") {
            LabeledContent("Status") {
                Text("\(result.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: result.statusCode))")
            }
            LabeledContent("Final Address") {
                Text(result.finalURL.absoluteString)
                    .textSelection(.enabled)
            }
            if let version = result.tlsVersion {
                LabeledContent("Encryption", value: version)
            }
        }
    }

    private func timingSection(_ timing: HTTPInspection.Timing) -> some View {
        Section {
            timingRow("DNS", timing.dns)
            timingRow("Connect", timing.connect)
            timingRow("TLS Handshake", timing.tls)
            timingRow("First Byte", timing.firstByte)
            timingRow("Total", timing.total)
        } header: {
            Text("Timing")
        } footer: {
            Text("From the final request. A dash means that step wasn't needed, for example a reused connection.")
        }
    }

    private func timingRow(_ title: LocalizedStringKey, _ seconds: Double?) -> some View {
        LabeledContent(title) {
            Text(seconds.map { TCPLatencyResult.milliseconds(.milliseconds($0 * 1000)) } ?? "—")
                .monospacedDigit()
        }
    }

    private func certificateSection(_ certificate: CertificateInfo, index: Int) -> some View {
        Section(index == 0 ? "Site Certificate" : "Certificate \(index + 1)") {
            LabeledContent("Subject") { Text(certificate.subject).textSelection(.enabled) }
            LabeledContent("Issuer") { Text(certificate.issuer).textSelection(.enabled) }
            if let from = certificate.notBefore {
                LabeledContent("Valid From") { Text(from, format: .dateTime.year().month().day()) }
            }
            if let to = certificate.notAfter {
                LabeledContent("Valid Until") { Text(to, format: .dateTime.year().month().day()) }
            }
            if !certificate.alternativeNames.isEmpty {
                LabeledContent("Other Names") {
                    Text(certificate.alternativeNames.joined(separator: "\n"))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

// MARK: - DNS

struct DNSLookupScreen: View {
    @State private var host: String
    @State private var types = Set(DNSRecordType.allCases)
    @State private var run = NetworkRun<[DNSTypeResult]>()

    init(host: String = "") {
        _host = State(initialValue: host)
    }

    var body: some View {
        Form {
            Section {
                HostField(title: "example.com", text: $host)
                    .onSubmit(start)
            }
            Section("Record Types") {
                ForEach(DNSRecordType.allCases, id: \.self) { type in
                    Toggle(type.rawValue, isOn: Binding {
                        types.contains(type)
                    } set: { on in
                        if on { types.insert(type) } else { types.remove(type) }
                    })
                }
            }
            RunControls(run: run, title: "Look Up", isEnabled: !host.trimmingCharacters(in: .whitespaces).isEmpty && !types.isEmpty, action: start)
            if let results = run.value {
                ForEach(results) { result in
                    Section(result.type.rawValue) {
                        if result.records.isEmpty {
                            Text("No records")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(result.records.enumerated()), id: \.offset) { _, record in
                            VStack(alignment: .leading) {
                                Text(record.value)
                                    .monospaced()
                                    .textSelection(.enabled)
                                Text("TTL \(record.ttl) s")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                ReportActions(report: DNSLookup.report(host: (try? HostInput(host).host) ?? host, results: results.map { ($0.type, $0.records) }))
            }
        }
        .navigationTitle("DNS Lookup")
    }

    private func start() {
        let text = host
        let chosen = DNSRecordType.allCases.filter(types.contains)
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

struct TCPLatencyScreen: View {
    @State private var host = ""
    @State private var port = "443"
    @State private var run = NetworkRun<TCPLatencyResult>()

    var body: some View {
        Form {
            Section {
                HostField(title: "example.com", text: $host)
                LabeledContent("Port") {
                    TextField("443", text: $port)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Port")
                }
            } footer: {
                Text("This is not ping: iOS apps can't send ICMP packets. Penknife times \(TCPLatency.sampleCount) TCP connections to the port instead, which includes the network round trip and the server's answer.")
            }
            RunControls(run: run, title: "Run", isEnabled: !host.trimmingCharacters(in: .whitespaces).isEmpty, action: start)
            if let result = run.value {
                Section("Samples") {
                    ForEach(Array(result.samples.enumerated()), id: \.offset) { index, sample in
                        LabeledContent("\(index + 1)") {
                            Text(sample.map(TCPLatencyResult.milliseconds) ?? String(localized: "Failed"))
                                .monospacedDigit()
                        }
                    }
                }
                if let minimum = result.minimum, let average = result.average, let maximum = result.maximum {
                    Section("Summary") {
                        LabeledContent("Address", value: result.address.description)
                        LabeledContent("Minimum", value: TCPLatencyResult.milliseconds(minimum))
                        LabeledContent("Average", value: TCPLatencyResult.milliseconds(average))
                        LabeledContent("Maximum", value: TCPLatencyResult.milliseconds(maximum))
                    }
                }
                ReportActions(report: result.report)
            }
        }
        .navigationTitle("TCP Latency")
    }

    private func start() {
        let text = host
        let portText = port
        let latency = TCPLatency()
        run.start {
            let input = try HostInput(text)
            guard let number = Int(portText.trimmingCharacters(in: .whitespaces)) ?? input.port else { throw NetworkToolsError.invalidPort }
            return try await latency.measure(input, port: number)
        }
    }
}

// MARK: - Network status

struct NetworkStatusScreen: View {
    @State private var run = NetworkRun<NetworkStatusSnapshot>()

    var body: some View {
        Form {
            RunControls(run: run, title: "Check Now", isEnabled: true) {
                run.start { await NetworkStatusSnapshot.current() }
            }
            if let status = run.value {
                Section("Connection") {
                    LabeledContent("Status", value: status.statusTitle)
                    LabeledContent("Interfaces", value: status.interfaces.isEmpty ? String(localized: "None") : status.interfaces.map(\.title).joined(separator: ", "))
                    LabeledContent("IPv4", value: status.supportsIPv4 ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("IPv6", value: status.supportsIPv6 ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("DNS", value: status.supportsDNS ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("Expensive", value: status.isExpensive ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("Low Data Mode", value: status.isConstrained ? String(localized: "On") : String(localized: "Off"))
                }
                ReportActions(report: status.report)
            }
        }
        .navigationTitle("Network Status")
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

    public init(inputs: [ToolInput], onDone: @escaping () -> Void) {
        input = inputs.first
        self.onDone = onDone
    }

    public var body: some View {
        Group {
            switch input {
            case .url(let url):
                HTTPInspectorScreen(address: url.absoluteString)
            case .text(let text):
                DNSLookupScreen(host: text.trimmingCharacters(in: .whitespacesAndNewlines))
            default:
                ContentUnavailableView("Nothing to Check", systemImage: "network", description: Text("Network Tools works with a link or a host name."))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
            }
        }
    }
}
