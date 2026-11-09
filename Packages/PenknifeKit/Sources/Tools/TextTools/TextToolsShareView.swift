import SwiftUI
import PenknifeCore
import PenknifeUI

/// The Text Tools screen shown in the share sheet: run an operation on
/// shared text and copy the result without leaving the host app.
@MainActor
public struct TextToolsShareView: View {
    private let text: String
    private let onDone: () -> Void

    @State private var operation: TextOperation
    @State private var result: TextToolsResult?

    /// Creates the screen for shared text.
    ///
    /// - Parameters:
    ///   - text: The shared text.
    ///   - onDone: Called when the user finishes, to dismiss the share sheet.
    public init(text: String, onDone: @escaping () -> Void) {
        self.init(text: text, operation: nil, onDone: onDone)
    }

    /// Creates the screen with a starting operation; used by previews.
    init(text: String, operation: TextOperation?, onDone: @escaping () -> Void) {
        self.text = text
        self.onDone = onDone
        _operation = State(initialValue: operation ?? TextToolsSessionMemory.lastOperation)
    }

    public var body: some View {
        Form {
            Section(LocalizedStringResource("Shared Text", bundle: .module)) {
                Text(verbatim: text)
                    .lineLimit(6)
                    .textSelection(.enabled)
            }

            Section {
                TextOperationPicker(selection: $operation)
            }

            if let result {
                TextToolsResultSections(result: result)
            }

        }
        .navigationTitle(Text(TextToolsEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .resultToolbar(isShareSheet: true) {
            TextResultActions(result: result)
        }
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, so it is always reachable.
            ToolbarItem(placement: .bottomBar) {
                Button {
                    if let copyable = result?.copyableText {
                        Pasteboard.copy(text: copyable)
                    }
                    onDone()
                } label: {
                    Label(LocalizedStringResource("Copy and Done", bundle: .module), systemImage: "checkmark")
                }
                .buttonStyle(.glassProminent)
                .disabled(result?.copyableText == nil)
                .accessibilityLabel(LocalizedStringResource("Copy result and close", bundle: .module))
            }
        }
        .onChange(of: operation) { _, newValue in
            TextToolsSessionMemory.lastOperation = newValue
        }
        .task(id: TextToolsRequest(text: text, operation: operation)) {
            let request = TextToolsRequest(text: text, operation: operation)
            if let newResult = await request.result(debounced: result != nil) {
                result = newResult
            }
        }
    }
}

#Preview("JSON") {
    NavigationStack {
        TextToolsShareView(
            text: #"{"z":1.0,"a":[1e10,{"k":"é"}],"empty":{}}"#,
            operation: .jsonPretty,
            onDone: {}
        )
    }
}

#Preview("JWT") {
    NavigationStack {
        TextToolsShareView(text: TextToolsPreviewData.jwt, operation: .jwtDecode, onDone: {})
    }
}

#Preview("Case") {
    NavigationStack {
        TextToolsShareView(text: "the HTTP API for NASA", operation: .titleCase, onDone: {})
    }
}
