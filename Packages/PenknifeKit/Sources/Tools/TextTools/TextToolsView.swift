import Observation
import PenknifeUI
import SwiftUI
import UIKit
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
    /// A prefilled draft for previews; `nil` takes the session's draft.
    private let preview: TextToolsDraft?

    public init() {
        preview = nil
    }

    /// Creates the screen with prefilled text and an optional operation;
    /// used by previews.
    init(input: String, operation: TextOperation? = nil) {
        preview = TextToolsDraft(input: input, operation: operation)
    }

    /// The draft comes from the scene's tool sessions, so folding or
    /// unfolding, which rebuilds the screen, keeps the typed text.
    public var body: some View {
        if let preview {
            TextToolsScreen(draft: preview)
        } else {
            ToolSessionReader(id: TextToolsEngine.descriptor.id, make: { TextToolsDraft() }) { draft in
                TextToolsScreen(draft: draft)
            }
        }
    }
}

/// Text Tools' typed text, chosen operation and latest result, kept in
/// the tool's session.
@MainActor
@Observable
final class TextToolsDraft {
    var input: String
    var operation: TextOperation
    var result: TextToolsResult?

    init(input: String = "", operation: TextOperation? = nil) {
        self.input = input
        self.operation = operation ?? TextToolsSessionMemory.lastOperation
    }
}

/// The Text Tools screen for one draft.
struct TextToolsScreen: View {
    @Bindable var draft: TextToolsDraft
    @Environment(\.horizontalSizeClass) private var sizeClass

    public var body: some View {
        content
            .navigationTitle(Text(TextToolsEngine.descriptor.title))
            .resultToolbar(isShareSheet: false) {
                TextResultActions(result: draft.input.isEmpty ? nil : draft.result)
            }
            .onChange(of: draft.operation) { _, newValue in
                TextToolsSessionMemory.lastOperation = newValue
            }
            .task(id: TextToolsRequest(text: draft.input, operation: draft.operation)) {
                guard !draft.input.isEmpty else {
                    draft.result = nil
                    return
                }
                let request = TextToolsRequest(text: draft.input, operation: draft.operation)
                if let newResult = await request.result(debounced: draft.result != nil) {
                    draft.result = newResult
                }
            }
    }

    /// One column on compact width and before iOS 27.1. On regular width,
    /// the text and its result side by side in two equal columns, so long
    /// input and long output are both visible.
    ///
    /// Not `ArrangementView` (`.split`): it chose its axis and column sizes
    /// from the content. With no result it stacked the result column under
    /// the input, or, held to the horizontal axis, dropped it, ignoring
    /// `splitArrangementLayoutRatio` and `splitArrangementLayoutSize`; a
    /// result then put it beside the input, so the layout jumped on the
    /// first keystroke. Two plain columns stay put.
    @ViewBuilder
    private var content: some View {
        if sizeClass == .regular {
            if #available(iOS 27.1, *) {
                HStack(spacing: 0) {
                    // Each column keeps a margin on its inner edge too, so
                    // the cards don't touch the divider.
                    Form {
                        inputSections
                    }
                    .safeAreaPadding(.trailing, 16)
                    .frame(maxWidth: .infinity)
                    Divider()
                        .ignoresSafeArea()
                    resultColumn
                        .safeAreaPadding(.leading, 16)
                        .frame(maxWidth: .infinity)
                }
            } else {
                singleColumn
            }
        } else {
            singleColumn
        }
    }

    /// The result column on regular width: the result's sections, or, with
    /// none, "No Result" on the same grouped background, with no hint text.
    @ViewBuilder
    private var resultColumn: some View {
        if hasResult {
            Form {
                resultSections
            }
        } else {
            ContentUnavailableView(LocalizedStringResource("No Result", bundle: .module), systemImage: "doc.plaintext")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all)
        }
    }

    private var singleColumn: some View {
        Form {
            inputSections
            resultSections
        }
    }

    /// The text with its own clear button, the paste button, and the
    /// operation.
    @ViewBuilder
    private var inputSections: some View {
        Section(LocalizedStringResource("Text", bundle: .module)) {
            TextEditor(text: $draft.input)
                .frame(minHeight: 120)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(LocalizedStringResource("Text", bundle: .module))
                .clearButton(text: $draft.input, accessibilityLabel: LocalizedStringResource("Clear text", bundle: .module), alignment: .top)

            // The system paste button does not trigger the paste
            // permission prompt.
            PasteButton(payloadType: String.self) { strings in
                if let first = strings.first {
                    draft.input = first
                }
            }
            .accessibilityLabel(LocalizedStringResource("Paste text", bundle: .module))
        }

        Section {
            TextOperationPicker(selection: $draft.operation)
        }
    }

    /// Whether there is a result to show: text has been typed and the
    /// operation has run on it.
    private var hasResult: Bool {
        !draft.input.isEmpty && draft.result != nil
    }

    /// The result of the operation, once there is text.
    @ViewBuilder
    private var resultSections: some View {
        if !draft.input.isEmpty, let result = draft.result {
            TextToolsResultSections(result: result)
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
