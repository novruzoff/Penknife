import ImageTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// The Image Tools screen in the share sheet: the same options as the app,
/// and the converted copies ready to share onward or save to Files.
///
/// There is no Save to Photos here, as in Photo Privacy's share screen:
/// whether add-only photo access works reliably from a share extension is
/// not established, so photo saving stays in the app.
///
/// Memory: the share extension has a low memory limit. Images are
/// processed one at a time and released before the next, runs never
/// overlap (see ``ImageToolsModel``), and sizes above
/// ``ImageProcessor/shareExtensionPixelBudget`` are replaced for this
/// session, as ``ShareSheetSizeLimit`` describes. The picker marks them,
/// and a line says when the replacement is in use.
///
/// Only a choice the user makes here is saved. The replacement is not:
/// ``ImageToolsModel/options`` keeps the saved size, so the app still has
/// "Original Size" afterwards.
@MainActor
public struct ImageToolsShareView: View {
    @State private var model: ImageToolsModel
    @State private var isShowingExporter = false
    @State private var exportMessage: String?
    private let hasOnlyImages: Bool
    /// The App Group settings shared with the app, when available.
    private let store: SettingsStore?
    private let onDone: () -> Void

    /// Creates the screen for shared images.
    ///
    /// - Parameters:
    ///   - inputs: The shared images as `.imageFile` inputs. They are only
    ///     read; other kinds show an explanation instead.
    ///   - workParent: Where the copies are written. Pass the share
    ///     session's scratch folder so they are deleted with it.
    ///   - onDone: Dismisses the share sheet.
    public init(inputs: [ToolInput], workParent: URL? = nil, onDone: @escaping () -> Void) {
        let files = inputs.compactMap { input -> URL? in
            if case .imageFile(let url) = input { url } else { nil }
        }
        hasOnlyImages = !files.isEmpty && files.count == inputs.count
        let store = try? SettingsStore.appGroup()
        self.store = store
        _model = State(initialValue: ImageToolsModel(
            files: hasOnlyImages ? files : [],
            options: store.map(ImageToolsSettings.load) ?? ImageToolsOptions(),
            workParent: workParent ?? WorkDirectory.temporaryParent(),
            pixelBudget: ImageProcessor.shareExtensionPixelBudget
        ))
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if hasOnlyImages {
                ImageToolsOptionsSections(
                    options: $model.options,
                    sizeLimit: model.sizeLimit,
                    onQualityEditingChanged: model.qualityEditingChanged
                )

                Section {
                    ForEach(model.items) { item in
                        ImageToolsItemRow(item: item, isProcessing: model.isProcessing)
                    }
                    if let totals = model.totals {
                        ImageToolsTotalsRow(original: totals.original, output: totals.output)
                    }
                    if let exportMessage {
                        Label(exportMessage, systemImage: "folder")
                    }
                } header: {
                    Text("Images", bundle: .module)
                } footer: {
                    Text("Every copy is a new, re-encoded file without maker notes, depth data or HDR gain maps. The originals are not changed.", bundle: .module)
                }
            } else {
                ContentUnavailableView(
                    LocalizedStringResource("Can't Convert These Items", bundle: .module),
                    systemImage: "photo.badge.exclamationmark",
                    description: Text("Image Tools works with up to \(ImageToolsEngine.maxImages) images.", bundle: .module)
                )
            }
        }
        .navigationTitle(Text(ImageToolsEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module)) {
                    model.tearDown()
                    onDone()
                }
            }
            if hasOnlyImages {
                // The primary actions stay pinned at the bottom, outside the
                // scrolling form, as one group.
                ToolbarItemGroup(placement: .bottomBar) {
                    ShareLink(items: model.outputFiles) {
                        Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.allProcessed)
                    .accessibilityLabel(LocalizedStringResource("Share the converted copies", bundle: .module))

                    Button {
                        isShowingExporter = true
                    } label: {
                        Label(LocalizedStringResource("Save to Files", bundle: .module), systemImage: "folder.badge.plus")
                    }
                    .disabled(!model.allProcessed)
                }
            }
        }
        .fileExporter(
            isPresented: $isShowingExporter,
            items: model.outputFiles.map(ExportedImageFile.init),
            onCompletion: { result in
                switch result {
                case .success(let urls):
                    exportMessage = urls.count == 1
                        ? String(localized: "Saved 1 file.", bundle: .module)
                        : String(localized: "Saved \(urls.count) files.", bundle: .module)
                case .failure(let error):
                    exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)", bundle: .module)
                }
            }
        )
        // Shared with the app, so a choice made here is there next time.
        .onChange(of: model.options) {
            store?.set(model.options, for: ImageToolsSettings.optionsKey)
        }
        // The model runs one conversion at a time and waits for a quality
        // drag to settle, so a new key never starts a second decode.
        .task(id: model.runKey) {
            await model.process()
        }
        .onChange(of: model.runKey) {
            exportMessage = nil
        }
    }
}
