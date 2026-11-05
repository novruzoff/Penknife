import SwiftUI
import PenknifeCore

/// The operation last chosen on either Text Tools screen. It lasts for the
/// life of the process only and is deliberately not a setting.
@MainActor
enum TextToolsSessionMemory {
    static var lastOperation = TextOperation.statistics
}

/// The in-app Text Tools screen: enter or paste text, pick an operation,
/// and see the result update as you type.
@MainActor
public struct TextToolsView: View {
    @State private var input: String
    @State private var operation: TextOperation
    @State private var result: TextToolsResult?

    public init() {
        self.init(input: "")
    }

    /// Creates the screen with prefilled text and an optional operation;
    /// used by previews.
    init(input: String, operation: TextOperation? = nil) {
        _input = State(initialValue: input)
        _operation = State(initialValue: operation ?? TextToolsSessionMemory.lastOperation)
    }

    public var body: some View {
        Form {
            Section(LocalizedStringResource("Text", bundle: .module)) {
                TextEditor(text: $input)
                    .frame(minHeight: 120)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(LocalizedStringResource("Text", bundle: .module))

                // The system paste button does not trigger the paste
                // permission prompt.
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        input = first
                    }
                }
                .accessibilityLabel(LocalizedStringResource("Paste text", bundle: .module))

                Button(role: .destructive) {
                    input = ""
                } label: {
                    Label(LocalizedStringResource("Clear", bundle: .module), systemImage: "xmark.circle")
                }
                .disabled(input.isEmpty)
                .accessibilityLabel(LocalizedStringResource("Clear text", bundle: .module))
            }

            Section {
                TextOperationPicker(selection: $operation)
            }

            if !input.isEmpty, let result {
                TextToolsResultSections(result: result)
            }
        }
        .navigationTitle(Text(TextToolsEngine.descriptor.title))
        .onChange(of: operation) { _, newValue in
            TextToolsSessionMemory.lastOperation = newValue
        }
        .task(id: TextToolsRequest(text: input, operation: operation)) {
            guard !input.isEmpty else {
                result = nil
                return
            }
            let request = TextToolsRequest(text: input, operation: operation)
            if let newResult = await request.result(debounced: result != nil) {
                result = newResult
            }
        }
    }
}

#Preview("Empty") {
    NavigationStack {
        TextToolsView(input: "", operation: .statistics)
    }
}

#Preview("Statistics") {
    NavigationStack {
        TextToolsView(
            input: "Penknife is a small set of tools.\n\nIt counts words, converts case and decodes text.",
            operation: .statistics
        )
    }
}

#Preview("JSON") {
    NavigationStack {
        TextToolsView(
            input: #"{"name":"Penknife","version":1.0,"tools":["linkCleaner","textTools"],"big":12345678901234567890}"#,
            operation: .jsonPretty
        )
    }
}

#Preview("JSON Error") {
    NavigationStack {
        TextToolsView(input: "{\n  \"name\": \"Penknife\",\n}", operation: .jsonPretty)
    }
}

#Preview("JWT") {
    NavigationStack {
        TextToolsView(input: TextToolsPreviewData.jwt, operation: .jwtDecode)
    }
}

#Preview("Hash") {
    NavigationStack {
        TextToolsView(input: "abc", operation: .md5)
    }
}

/// Sample inputs shared by the Text Tools previews.
enum TextToolsPreviewData {
    /// A token with `iat`, `nbf` and an `exp` in 2100.
    static let jwt = Base64Codec.encode(#"{"alg":"HS256","typ":"JWT"}"#, urlSafe: true)
        + "."
        + Base64Codec.encode(#"{"sub":"1234567890","name":"Jane Doe","iat":1516239022,"nbf":1516239022,"exp":4102444800}"#, urlSafe: true)
        + ".c2lnbmF0dXJl"
}
