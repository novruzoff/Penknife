import CoreGraphics
import Observation
import PDFKit
import PDFTools
import PenknifeCore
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
    func load(_ source: PDFSource, pageCount: Int) async {
        guard loadedSource != source else { return }
        loadedSource = source
        originalCount = pageCount
        pages = (0..<pageCount).map { Page(sourceIndex: $0) }
        selection = []
        thumbnails = [:]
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

    @State private var editor = PageEditorModel()
    @State private var isReordering = false

    private var item: PDFWorkModel.Item? { model.pdfItems.first }

    var body: some View {
        Form {
            if !isShareSheet, model.items.isEmpty {
                Section {
                    PDFAddButtons(model: model, contentTypes: [.pdf], allowsMultiple: false)
                }
            }
            if let item {
                PDFItemsSection(model: model, title: "PDF", allowsReorder: false)
                if item.isReady, item.info != nil {
                    pagesSection
                    actionsSection(item)
                }
            }
            PDFResultsSection(model: model, operation: .editPages)
        }
        .navigationTitle("Edit Pages")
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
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
        } header: {
            HStack {
                Text("^[\(editor.pages.count) page](inflect: true), \(editor.selection.count) selected")
                Spacer()
                Button(editor.selection.count == editor.pages.count ? "Select None" : "Select All") {
                    if editor.selection.count == editor.pages.count { editor.selection = [] } else { editor.selectAll() }
                }
                .font(.subheadline)
            }
        } footer: {
            Text("Tap pages to select them.")
        }
    }

    private func actionsSection(_ item: PDFWorkModel.Item) -> some View {
        Section {
            Button("Turn Left", systemImage: "rotate.left") { editor.rotateSelected(by: -90) }
                .disabled(editor.selection.isEmpty)
            Button("Turn Right", systemImage: "rotate.right") { editor.rotateSelected(by: 90) }
                .disabled(editor.selection.isEmpty)
            Button("Delete Selected Pages", systemImage: "trash", role: .destructive) { editor.deleteSelected() }
                .disabled(editor.selection.isEmpty || editor.selection.count == editor.pages.count)
            Button("Reorder Pages", systemImage: "arrow.up.arrow.down") { isReordering = true }
                .disabled(editor.pages.count < 2)
            Button("Undo All Changes", systemImage: "arrow.uturn.backward") { editor.reset() }
                .disabled(!editor.hasChanges)

            Button("Extract Selected as New PDF", systemImage: "doc.on.doc") {
                save(item, pages: editor.selectedPages, suffix: "-extracted")
            }
            .disabled(editor.selection.isEmpty || model.isWorking)
            Button("Save as New PDF", systemImage: "square.and.arrow.down") {
                save(item, pages: editor.pages, suffix: "-edited")
            }
            .disabled(!editor.hasChanges || editor.pages.isEmpty || model.isWorking)
        } footer: {
            Text("The original PDF is never changed; a new one is made.")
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
                    .frame(width: 90, height: 120)
                    .rotationEffect(.degrees(Double(rotation)))
                    .animation(reduceMotion ? nil : .default, value: rotation)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .padding(2)
                }
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                Text("\(number)")
                    .font(.caption)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Page \(number)"))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if originalNumber != number { parts.append(String(localized: "originally page \(originalNumber)")) }
        if rotation != 0 { parts.append(String(localized: "turned \(rotation) degrees")) }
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
                        Text("Page \(position + 1)")
                        if page.sourceIndex != position {
                            Text("was \(page.sourceIndex + 1)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { editor.move(from: $0, to: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
