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
struct EditPagesScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    /// The unsaved edits live in the model, so a rebuilt screen keeps them.
    private var editor: PageEditorModel { model.pageEditor }
    @State private var isReordering = false
    @State private var isConfirmingUndo = false
    /// Columns for the page grid, from the width the grid gets.
    @State private var columnCount = 3
    /// The narrowest a page column may be; grows with the text size.
    @ScaledMetric private var minimumColumnWidth: CGFloat = 96
    private static let gridSpacing: CGFloat = 12

    private var item: PDFWorkModel.Item? { model.pdfItems.first }

    /// Sections: the PDF (with Add while there is none), its pages and the
    /// page actions, then the result. Saving is the pinned primary button,
    /// with the page count.
    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDF", bundle: .module), allowsReorder: false) {
                if !isShareSheet, model.items.isEmpty {
                    PDFAddButtons(model: model, contentTypes: [.pdf], allowsMultiple: false)
                }
            }
            if let item, item.isReady, item.info != nil {
                pagesSection
                actionsSection(item)
            }
            PDFResultsSection(model: model, operation: .editPages)
        }
        .navigationTitle(LocalizedStringResource("Edit Pages", bundle: .module))
        .primaryActionBar(isShareSheet: isShareSheet) {
            if let item, item.isReady, item.info != nil {
                Button {
                    save(item, pages: editor.pages, suffix: "-edited")
                } label: {
                    Label {
                        Text("Save New PDF (^[\(editor.pages.count) Page](inflect: true))", bundle: .module)
                    } icon: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
                .disabled(!editor.hasChanges || editor.pages.isEmpty || model.isWorking)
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
                Button(editor.selection.count == editor.pages.count ? "Select None" : "Select All") {
                    if editor.selection.count == editor.pages.count { editor.selection = [] } else { editor.selectAll() }
                }
                .font(.subheadline)
            }
        }
    }

    /// The page actions as glass buttons; Undo All Changes in a section of
    /// its own, confirmed before the edits are discarded.
    @ViewBuilder
    private func actionsSection(_ item: PDFWorkModel.Item) -> some View {
        Section {
            FormActionRow {
                Button(LocalizedStringResource("Turn Left", bundle: .module), systemImage: "rotate.left") { editor.rotateSelected(by: -90) }
                    .disabled(editor.selection.isEmpty)
                Button(LocalizedStringResource("Turn Right", bundle: .module), systemImage: "rotate.right") { editor.rotateSelected(by: 90) }
                    .disabled(editor.selection.isEmpty)
            }
            FormActionRow {
                Button(LocalizedStringResource("Reorder Pages", bundle: .module), systemImage: "arrow.up.arrow.down") { isReordering = true }
                    .disabled(editor.pages.count < 2)
            }
            FormActionRow {
                Button(LocalizedStringResource("Extract Selected as New PDF", bundle: .module), systemImage: "doc.on.doc") {
                    save(item, pages: editor.selectedPages, suffix: "-extracted")
                }
                .disabled(editor.selection.isEmpty || model.isWorking)
            }
            FormActionRow {
                Button(LocalizedStringResource("Delete Selected Pages", bundle: .module), systemImage: "trash", role: .destructive) { editor.deleteSelected() }
                    .disabled(editor.selection.isEmpty || editor.selection.count == editor.pages.count)
            }
        }

        Section {
            Button(LocalizedStringResource("Undo All Changes", bundle: .module), systemImage: "arrow.uturn.backward", role: .destructive) {
                isConfirmingUndo = true
            }
            .buttonStyle(.glass)
            .disabled(!editor.hasChanges)
        }
        .confirmationDialog(LocalizedStringResource("Undo all changes?", bundle: .module), isPresented: $isConfirmingUndo, titleVisibility: .visible) {
            Button(LocalizedStringResource("Undo All Changes", bundle: .module), role: .destructive) {
                editor.reset()
            }
        }
    }

    private func save(_ item: PDFWorkModel.Item, pages: [PageEditorModel.Page], suffix: String) {
        let source = item.source
        let edits = PageEditorModel.edits(pages)
        model.run(.editPages) { folder, _ in
            let result = try PDFProcessor.edit(source, pages: edits, suffix: suffix, into: folder)
            return ([PDFWorkModel.Output(result)], [:])
        }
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
