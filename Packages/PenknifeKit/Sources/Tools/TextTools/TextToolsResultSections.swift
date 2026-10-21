import SwiftUI
import PenknifeUI

/// The operation picker shared by the in-app and share-sheet screens.
struct TextOperationPicker: View {
    @Binding var selection: TextOperation

    var body: some View {
        Picker("Operation", selection: $selection) {
            ForEach(TextOperationGroup.allCases, id: \.self) { group in
                Section {
                    ForEach(group.operations, id: \.self) { operation in
                        Text(operation.title).tag(operation)
                    }
                } header: {
                    Text(group.title)
                }
            }
        }
        .pickerStyle(.menu)
    }
}

/// The input to one computation; a change restarts the work.
struct TextToolsRequest: Equatable {
    let text: String
    let operation: TextOperation

    /// Waits briefly so fast typing coalesces into one computation, then
    /// computes off the main actor. Returns `nil` if the task was cancelled
    /// because the request changed.
    func result(debounced: Bool) async -> TextToolsResult? {
        if debounced {
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return nil
            }
        }
        let result = await TextToolsResult.computeInBackground(operation, on: text)
        return Task.isCancelled ? nil : result
    }
}

/// Form sections that display a ``TextToolsResult``.
struct TextToolsResultSections: View {
    let result: TextToolsResult

    var body: some View {
        switch result {
        case .statistics(let statistics):
            Section("Statistics") {
                LabeledContent("Characters", value: statistics.characters, format: .number)
                LabeledContent("Characters (No Spaces)", value: statistics.charactersExcludingWhitespace, format: .number)
                LabeledContent("Words", value: statistics.words, format: .number)
                LabeledContent("Lines", value: statistics.lines, format: .number)
                LabeledContent("Paragraphs", value: statistics.paragraphs, format: .number)
                LabeledContent("Reading Time") {
                    Text("\(statistics.readingTimeMinutes) min")
                }
            }

        case .text(let text):
            Section("Result") {
                if text.isEmpty {
                    Text("Empty result")
                        .foregroundStyle(.secondary)
                } else {
                    MonospacedText(text)
                    CopyButton(text: text, accessibilityLabel: "Copy result")
                    ShareLink(item: text) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share result")
                }
            }

        case .jwt(let token):
            JWTSections(token: token)

        case .hash(let digest, let algorithm):
            Section {
                MonospacedText(digest)
                CopyButton(text: digest, accessibilityLabel: "Copy hash")
            } header: {
                Text(algorithm.title)
            } footer: {
                if algorithm.isCryptographicallyBroken {
                    Text("MD5 and SHA-1 are not secure for passwords or signatures. Use them only for checksums.")
                }
            }

        case .failure(let message):
            Section("Error") {
                Label {
                    Text(verbatim: message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .foregroundStyle(.red)
            }
        }
    }
}

/// Header, payload and claim sections for a decoded JWT, always labeled
/// as unverified.
private struct JWTSections: View {
    let token: DecodedJWT

    var body: some View {
        Section("Header") {
            MonospacedText(token.headerJSON)
        }

        Section("Payload") {
            MonospacedText(token.payloadJSON)
            CopyButton(text: token.payloadJSON, accessibilityLabel: "Copy payload")
        }

        Section {
            LabeledContent("Algorithm", value: token.algorithm ?? String(localized: "Not specified"))
            if let issuedAt = token.issuedAt {
                LabeledContent("Issued") { Text(issuedAt, format: .dateTime) }
            }
            if let notBefore = token.notBefore {
                LabeledContent("Not Before") { Text(notBefore, format: .dateTime) }
            }
            if let expiresAt = token.expiresAt {
                LabeledContent("Expires") { Text(expiresAt, format: .dateTime) }
            }
            if let isExpired = token.isExpired(at: .now) {
                LabeledContent("Status") {
                    if isExpired {
                        Label("Expired", systemImage: "xmark.circle")
                            .foregroundStyle(.red)
                    } else {
                        Label("Not Expired", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                }
            }
        } header: {
            Text("Claims")
        } footer: {
            Text("Signature not verified.")
        }
    }
}

/// Selectable monospaced text for results.
private struct MonospacedText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(verbatim: text)
            .monospaced()
            .textSelection(.enabled)
    }
}
