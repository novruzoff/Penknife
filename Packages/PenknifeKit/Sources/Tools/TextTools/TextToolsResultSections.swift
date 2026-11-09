import SwiftUI
import PenknifeUI

/// The operation picker shared by the in-app and share-sheet screens.
struct TextOperationPicker: View {
    @Binding var selection: TextOperation

    var body: some View {
        Picker(LocalizedStringResource("Operation", bundle: .module), selection: $selection) {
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

/// Copy and Share for a text result, as toolbar items
/// (``SwiftUICore/View/resultToolbar(isShareSheet:items:)``); nothing for
/// other results, which copy from their own rows.
struct TextResultActions: View {
    let result: TextToolsResult?

    var body: some View {
        if case .text(let text)? = result, !text.isEmpty {
            CopyButton(text: text, accessibilityLabel: LocalizedStringResource("Copy result", bundle: .module))
                .inToolbar()
            ShareLink(item: text) {
                Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel(LocalizedStringResource("Share result", bundle: .module))
        }
    }
}

/// Form sections that display a ``TextToolsResult``.
struct TextToolsResultSections: View {
    let result: TextToolsResult

    var body: some View {
        switch result {
        case .statistics(let statistics):
            Section(LocalizedStringResource("Statistics", bundle: .module)) {
                LabeledContent(LocalizedStringResource("Characters", bundle: .module), value: statistics.characters, format: .number)
                LabeledContent(LocalizedStringResource("Characters (No Spaces)", bundle: .module), value: statistics.charactersExcludingWhitespace, format: .number)
                LabeledContent(LocalizedStringResource("Words", bundle: .module), value: statistics.words, format: .number)
                LabeledContent(LocalizedStringResource("Lines", bundle: .module), value: statistics.lines, format: .number)
                LabeledContent(LocalizedStringResource("Paragraphs", bundle: .module), value: statistics.paragraphs, format: .number)
                LabeledContent(LocalizedStringResource("Reading Time", bundle: .module)) {
                    Text("\(statistics.readingTimeMinutes) min", bundle: .module)
                }
            }

        case .text(let text):
            Section(LocalizedStringResource("Result", bundle: .module)) {
                if text.isEmpty {
                    Text("Empty result", bundle: .module)
                        .foregroundStyle(.secondary)
                } else {
                    // Copy and Share are in the toolbar (TextResultActions).
                    MonospacedText(text)
                }
            }

        case .jwt(let token):
            JWTSections(token: token)

        case .hash(let digest, let algorithm):
            Section {
                CopyableRow(CopyButton(text: digest, accessibilityLabel: LocalizedStringResource("Copy hash", bundle: .module))) {
                    MonospacedText(digest)
                }
            } header: {
                Text(algorithm.title)
            }

        case .failure(let message):
            Section(LocalizedStringResource("Error", bundle: .module)) {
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
        Section(LocalizedStringResource("Header", bundle: .module)) {
            MonospacedText(token.headerJSON)
        }

        Section(LocalizedStringResource("Payload", bundle: .module)) {
            CopyableRow(CopyButton(text: token.payloadJSON, accessibilityLabel: LocalizedStringResource("Copy payload", bundle: .module))) {
                MonospacedText(token.payloadJSON)
            }
        }

        Section {
            LabeledContent(LocalizedStringResource("Signature", bundle: .module), value: String(localized: "Not Verified", bundle: .module))
            LabeledContent(LocalizedStringResource("Algorithm", bundle: .module), value: token.algorithm ?? String(localized: "Not specified", bundle: .module))
            if let issuedAt = token.issuedAt {
                LabeledContent(LocalizedStringResource("Issued", bundle: .module)) { Text(issuedAt, format: .dateTime) }
            }
            if let notBefore = token.notBefore {
                LabeledContent(LocalizedStringResource("Not Before", bundle: .module)) { Text(notBefore, format: .dateTime) }
            }
            if let expiresAt = token.expiresAt {
                LabeledContent(LocalizedStringResource("Expires", bundle: .module)) { Text(expiresAt, format: .dateTime) }
            }
            if let isExpired = token.isExpired(at: .now) {
                LabeledContent(LocalizedStringResource("Status", bundle: .module)) {
                    if isExpired {
                        StatusText(LocalizedStringResource("Expired", bundle: .module), systemImage: "xmark.circle")
                            .foregroundStyle(.red)
                    } else {
                        StatusText(LocalizedStringResource("Not Expired", bundle: .module), systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                }
            }
        } header: {
            Text("Claims", bundle: .module)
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
