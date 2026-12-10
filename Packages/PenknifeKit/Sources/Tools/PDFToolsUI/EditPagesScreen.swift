import CoreGraphics
import Observation
import PDFKit
import PDFTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// The pages of one PDF being edited: their order, turns and selection.
/// Nothing changes on disk until a new PDF is saved.
@MainActor
@Observable
final class PageEditorModel {
    struct Page: Identifiable, Equatable {
        let id = UUID()
        /// The page's index in the original PDF.
        let sourceIndex: Int
        /// Degrees clockwise added to the page's own rotation.
        var rotation = 0
    }

    private(set) var pages: [Page] = []
    var selection: Set<Page.ID> = []
    /// Thumbnails by original page index, as they load.
    private(set) var thumbnails: [Int: CGImage] = [:]
    /// The page count of the original.
    private(set) var originalCount = 0
    @ObservationIgnored private var loadedSource: PDFSource?

    var selectedPages: [Page] { pages.filter { selection.contains($0.id) } }
    var hasChanges: Bool {
        pages.map(\.sourceIndex) != Array(0..<originalCount) || pages.contains { $0.rotation % 360 != 0 }
    }

    /// Lists every page of `source` and loads thumbnails, once per source.
    /// A screen created again for the same source keeps the pages and edits
    /// and only renders thumbnails its earlier load did not finish.
    func load(_ source: PDFSource, pageCount: Int) async {
        if loadedSource != source {
            loadedSource = source
            originalCount = pageCount
            pages = (0..<pageCount).map { Page(sourceIndex: $0) }
            selection = []
            thumbnails = [:]
        }
        guard thumbnails.count < originalCount else { return }
        for await (index, image) in Self.thumbnails(of: source) {
            guard loadedSource == source else { return }
            thumbnails[index] = image
        }
    }

    /// Lists `count` pages without reading a file; tests use it.
    func setPagesForTesting(count: Int) {
        originalCount = count
        pages = (0..<count).map { Page(sourceIndex: $0) }
        selection = []
    }

    func rotateSelected(by degrees: Int) {
        for index in pages.indices where selection.contains(pages[index].id) {
            pages[index].rotation = PDFProcessor.normalizedRotation(pages[index].rotation + degrees)
        }
    }

    func deleteSelected() {
        pages.removeAll { selection.contains($0.id) }
        selection = []
    }

    func move(from offsets: IndexSet, to destination: Int) {
        let moved = offsets.sorted().map { pages[$0] }
        var remaining = pages.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moved, at: min(max(target, 0), remaining.count))
        pages = remaining
    }

    func toggle(_ page: Page) {
        if selection.contains(page.id) { selection.remove(page.id) } else { selection.insert(page.id) }
    }

    func selectAll() { selection = Set(pages.map(\.id)) }

    func reset() {
        pages = (0..<originalCount).map { Page(sourceIndex: $0) }
        selection = []
    }

    /// The edits for `pages`, for ``PDFProcessor/edit(_:pages:suffix:into:)``.
    static func edits(_ pages: [Page]) -> [PageEdit] {
        pages.map { PageEdit(sourceIndex: $0.sourceIndex, rotation: $0.rotation) }
    }

    /// Small page images, rendered off the main actor one at a time.
    nonisolated static func thumbnails(of source: PDFSource) -> AsyncStream<(Int, CGImage)> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                defer { continuation.finish() }
                guard let document = try? PDFProcessor.open(source) else { return }
                for index in 0..<document.pageCount {
                    if Task.isCancelled { return }
                    guard let page = document.page(at: index) else { continue }
                    let image = page.thumbnail(of: CGSize(width: 180, height: 240), for: .mediaBox)
                    if let cgImage = image.cgImage { continuation.yield((index, cgImage)) }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Edit Pages: select pages in a thumbnail grid to turn, delete or
/// extract them; reorder them in a list; then save a new PDF.
///
/// In the app it is a full-screen modal (``PDFToolsHome``), so the tab bar
/// is covered rather than hidden: Cancel at the leading end while there
/// are unsaved edits (it asks before discarding them), Done otherwise;
/// Save at the trailing end, the page
/// actions in the bottom toolbar, and Reorder and Undo All Changes in a
/// More menu. In the share sheet it is pushed, with no tab bar: the page
/// actions, the More menu and Save share the bottom bar.
struct EditPagesScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    /// The unsaved edits live in the model, so a rebuilt screen keeps them.
    private var editor: PageEditorModel { model.pageEditor }
    @Environment(\.dismiss) private var dismiss
    @State private var isReordering = false
    @State private var isConfirmingUndo = false
    @State private var isConfirmingDiscard = false
    /// What Discard Changes leads to: true when Start Over opened it (the
    /// screen goes back to its empty state), false when the close button
    /// did (the edits are undone and the screen closes). Set each time the
    /// dialog is opened.
    @State private var discardStartsOver = false
    /// Columns for the page grid, from the width the grid gets.
    @State private var columnCount = 3
    /// The narrowest a page column may be; grows with the text size.
    @ScaledMetric private var minimumColumnWidth: CGFloat = 96
    private static let gridSpacing: CGFloat = 12

    private var item: PDFWorkModel.Item? { model.pdfItems.first }

    /// The PDF is read and its pages listed.
    private var hasPages: Bool {
        guard let item else { return false }
        return item.isReady && item.info != nil
    }

    /// Save is offered only while there are edits no saved PDF holds
    /// (``PDFWorkModel/hasUnsavedPageEdits``, the same rule the close
    /// button uses): off after a successful Save until the next edit, and
    /// still on after an Extract, which saves only a selection.
    private var canSave: Bool {
        hasPages && !editor.pages.isEmpty && !model.isWorking && model.hasUnsavedPageEdits
    }

    /// Whether the add buttons are shown: in the app, until a PDF is
    /// chosen. They show the model's message; when they are hidden the
    /// Result section shows it instead, so it has exactly one owner.
    private var showsAddButtons: Bool {
        !isShareSheet && model.items.isEmpty
    }

    /// Sections: the PDF (with Add while there is none), its pages, then
    /// the result.
    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDF", bundle: .module), allowsReorder: false) {
                if showsAddButtons {
                    PDFAddButtons(model: model, contentTypes: [.pdf], allowsMultiple: false)
                }
            }
            if hasPages {
                pagesSection
            }
            // In the share sheet the bottom bar is full: Share and Save to
            // Files go top trailing. A failed Save or Extract shows here
            // whenever the add buttons, which show it otherwise, are hidden.
            // Start Over in the app only, never in the share sheet. With
            // unsaved edits it opens Discard Changes, so the row itself must
            // not ask too; otherwise the row uses the model's rule.
            PDFResultsSection(
                model: model,
                operation: .editPages,
                ownsMessage: !showsAddButtons,
                startOver: startOverAction,
                startOverNeedsConfirmation: startOverRowAsks
            )
        }
        .navigationTitle(LocalizedStringResource("Edit Pages", bundle: .module))
        // Top trailing even in the share sheet, where the page actions fill
        // the bottom bar.
        .pdfResultActions(model: model, operation: .editPages, isShareSheet: false)
        .navigationSubtitle(hasPages ? Text("^[\(editor.pages.count) page](inflect: true)", bundle: .module) : Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isShareSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) {
                        // Unsaved edits would be lost: ask first, with the
                        // Discard Changes dialog. Otherwise close directly.
                        if model.hasUnsavedPageEdits {
                            discardStartsOver = false
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringResource("Save", bundle: .module), role: .confirm, action: saveEdited)
                        .disabled(!canSave)
                }
            }
            if hasPages {
                pageActions
            }
            if isShareSheet, hasPages {
                ToolbarItem(placement: .bottomBar) {
                    Button(LocalizedStringResource("Save", bundle: .module), action: saveEdited)
                        .buttonStyle(.glassProminent)
                        .disabled(!canSave)
                }
            }
        }
        .confirmationDialog(LocalizedStringResource("Discard Changes?", bundle: .module), isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button(LocalizedStringResource("Discard Changes", bundle: .module), role: .destructive) {
                if discardStartsOver {
                    // From Start Over: clear everything and stay, showing
                    // the add buttons. startOver() also replaces the page
                    // editor, so no edits or selection are left behind.
                    discardStartsOver = false
                    model.startOver()
                } else {
                    // From the close button: undo the edits and close.
                    editor.reset()
                    dismiss()
                }
            }
            Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) {
                discardStartsOver = false
            }
        }
        .task(id: item.map { "\($0.id)-\($0.isReady)-\($0.info?.pageCount ?? 0)" }) {
            guard let item, item.isReady, let info = item.info else { return }
            await editor.load(item.source, pageCount: info.pageCount)
        }
        .onChange(of: editor.pages) { model.invalidateOutputs() }
        .sheet(isPresented: $isReordering) {
            ReorderPagesSheet(editor: editor)
        }
    }

    /// "Done" once something was made and nothing is pending: an output
    /// exists (a Save, or an Extract) and no edits are unsaved. "Cancel"
    /// otherwise, as Apple's editors show until something has been done,
    /// including on an untouched screen. The label only names the action:
    /// whether closing asks is decided by ``PDFWorkModel/hasUnsavedPageEdits``
    /// alone, so Cancel on an untouched screen closes directly.
    private var closeTitle: LocalizedStringResource {
        !model.outputs(for: .editPages).isEmpty && !model.hasUnsavedPageEdits
            ? LocalizedStringResource("Done", bundle: .module)
            : LocalizedStringResource("Cancel", bundle: .module)
    }

    /// Rotate Left, Rotate Right, Extract and Delete as icons, then the
    /// More menu. In the share sheet Extract moves into the menu, leaving
    /// room for Save.
    @ToolbarContentBuilder
    private var pageActions: some ToolbarContent {
        let noSelection = editor.selection.isEmpty
        ToolbarItemGroup(placement: .bottomBar) {
            Button(LocalizedStringResource("Rotate Left", bundle: .module), systemImage: "rotate.left") { editor.rotateSelected(by: -90) }
                .disabled(noSelection)
            Button(LocalizedStringResource("Rotate Right", bundle: .module), systemImage: "rotate.right") { editor.rotateSelected(by: 90) }
                .disabled(noSelection)
            if !isShareSheet {
                extractButton
            }
            Button(LocalizedStringResource("Delete", bundle: .module), systemImage: "trash", role: .destructive) { editor.deleteSelected() }
                .tint(.red)
                .disabled(noSelection || editor.selection.count == editor.pages.count)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Menu {
                if isShareSheet {
                    extractButton
                }
                Button(LocalizedStringResource("Reorder Pages", bundle: .module), systemImage: "arrow.up.arrow.down") { isReordering = true }
                    .disabled(editor.pages.count < 2)
                Section {
                    Button(LocalizedStringResource("Undo All Changes", bundle: .module), systemImage: "arrow.uturn.backward", role: .destructive) {
                        isConfirmingUndo = true
                    }
                    .disabled(!editor.hasChanges)
                }
            } label: {
                Label(LocalizedStringResource("More", bundle: .module), systemImage: "ellipsis")
            }
            // Anchored to the More button it came from.
            .confirmationDialog(LocalizedStringResource("Undo all changes?", bundle: .module), isPresented: $isConfirmingUndo, titleVisibility: .visible) {
                Button(LocalizedStringResource("Undo All Changes", bundle: .module), role: .destructive) {
                    editor.reset()
                }
            }
        }
    }

    private var extractButton: some View {
        Button(LocalizedStringResource("Extract", bundle: .module), systemImage: "doc.on.doc") {
            model.extractSelectedPages()
        }
        .disabled(editor.selection.isEmpty || model.isWorking)
    }

    private var pagesSection: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gridSpacing), count: columnCount), spacing: Self.gridSpacing) {
                ForEach(Array(editor.pages.enumerated()), id: \.element.id) { position, page in
                    PageCell(
                        image: editor.thumbnails[page.sourceIndex],
                        number: position + 1,
                        originalNumber: page.sourceIndex + 1,
                        rotation: page.rotation,
                        isSelected: editor.selection.contains(page.id)
                    ) {
                        editor.toggle(page)
                    }
                }
            }
            .padding(.vertical, 4)
            // As many columns as the width allows; an even number when a
            // fold divides the grid, so pages split cleanly at the fold.
            .onGeometryChange(for: GridShape.self) { proxy in
                GridShape(width: proxy.size.width, divided: isDividedByFold(proxy))
            } action: { shape in
                columnCount = ReservedRegionLayout.columnCount(width: shape.width, minimumWidth: minimumColumnWidth, spacing: Self.gridSpacing, divided: shape.divided)
            }
        } header: {
            HStack {
                Text("^[\(editor.pages.count) page](inflect: true), \(editor.selection.count) selected", bundle: .module)
                Spacer()
                // From this package's string catalog, like the file's other
                // labels: Select None when every page is selected.
                Button(editor.selection.count == editor.pages.count
                    ? LocalizedStringResource("Select None", bundle: .module)
                    : LocalizedStringResource("Select All", bundle: .module)) {
                    if editor.selection.count == editor.pages.count { editor.selection = [] } else { editor.selectAll() }
                }
                .font(.subheadline)
                // At least 44 × 44 points to tap, as small as it looks.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
            }
        }
    }

    /// Save writes every page and records them as saved, in the model.
    /// The Result section's Start Over action: in the app only; nil in the
    /// share sheet, so the row never shows there. Typed here, outside the
    /// body, to keep the body's type-checking simple.
    private var startOverAction: (() -> Void)? {
        guard !isShareSheet else { return nil }
        return { startOver() }
    }

    /// Whether the Start Over row asks first: never while there are
    /// unsaved edits, since ``startOver()`` then opens Discard Changes and
    /// the user must not be asked twice; otherwise nil, the model's rule.
    private var startOverRowAsks: Bool? {
        model.hasUnsavedPageEdits ? false : nil
    }

    /// Start Over from the Result section. With unsaved edits, the screen's
    /// own Discard Changes dialog asks first, as closing does. Otherwise
    /// the row has already asked if it needed to (the model's rule), so
    /// this clears at once. Either way the screen then shows its empty
    /// state: no PDF, the add buttons, and a fresh editor; the sheets and
    /// dialogs are closed.
    private func startOver() {
        if model.hasUnsavedPageEdits {
            discardStartsOver = true
            isConfirmingDiscard = true
        } else {
            isReordering = false
            isConfirmingUndo = false
            model.startOver()
        }
    }

    private func saveEdited() {
        model.saveEditedPages()
    }
}

/// What decides the page grid's columns.
private struct GridShape: Equatable {
    let width: CGFloat
    let divided: Bool
}

/// One page in the grid.
private struct PageCell: View {
    let image: CGImage?
    let number: Int
    let originalNumber: Int
    let rotation: Int
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image {
                            Image(decorative: image, scale: 2)
                                .resizable()
                                .scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    // The column's width, at a page's usual 3:4 shape.
                    .frame(maxWidth: .infinity)
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .rotationEffect(.degrees(Double(rotation)))
                    .animation(reduceMotion ? nil : .default, value: rotation)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .padding(2)
                }
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                Text("\(number)", bundle: .module)
                    .font(.caption)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Page \(number)", bundle: .module))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if originalNumber != number { parts.append(String(localized: "originally page \(originalNumber)", bundle: .module)) }
        if rotation != 0 { parts.append(String(localized: "turned \(rotation) degrees", bundle: .module)) }
        return parts.joined(separator: ", ")
    }
}

/// Reordering in a list, which also works with VoiceOver and keyboards.
private struct ReorderPagesSheet: View {
    let editor: PageEditorModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(editor.pages.enumerated()), id: \.element.id) { position, page in
                    HStack(spacing: 12) {
                        if let image = editor.thumbnails[page.sourceIndex] {
                            Image(decorative: image, scale: 3)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 40, height: 54)
                                .rotationEffect(.degrees(Double(page.rotation)))
                        }
                        Text("Page \(position + 1)", bundle: .module)
                        if page.sourceIndex != position {
                            Text("was \(page.sourceIndex + 1)", bundle: .module)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { editor.move(from: $0, to: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(LocalizedStringResource("Reorder Pages", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringResource("Done", bundle: .module)) { dismiss() }
                }
            }
        }
    }
}
