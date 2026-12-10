import ImageTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// The Image Tools screen in the share sheet: the same options as the app,
/// and the converted copies ready to save to Photos (the main action),
/// share onward or save to Files.
///
/// Memory: the share extension has a low memory limit. Images are
/// processed one at a time and released before the next, runs never
/// overlap (see ``ImageToolsModel``), and sizes above the output format's
/// budget are replaced for this session, as ``ShareSheetSizeLimit``
/// describes. The picker marks them, and a line says when the replacement
/// is in use.
///
/// Options that ended the extension must not end it again on every open
/// (``ImageToolsShareRunRecord``): a run marks itself in the App Group
/// while it converts, and an open that finds the mark waits for Convert
/// instead of converting on its own. Options chosen here are saved for the
/// app and later shares only after a run with them succeeded. The size
/// replacement is never saved: ``ImageToolsModel/options`` keeps the chosen
/// size, so the app still has "Original Size" afterwards.
@MainActor
public struct ImageToolsShareView: View {
    // Saving to Photos and the Save to Files message live in the model
    // (``ImageToolsModel/saver``, ``ImageToolsModel/exportMessage``), as on
    // the app screen.
    @State private var model: ImageToolsModel
    @State private var isShowingExporter = false
    /// Set when the last share-sheet run never ended: nothing converts
    /// until the user taps Convert.
    @State private var waitsForConvert: Bool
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
        let model = ImageToolsModel(
            files: hasOnlyImages ? files : [],
            options: store.map(ImageToolsSettings.load) ?? ImageToolsOptions(),
            workParent: workParent ?? WorkDirectory.temporaryParent(),
            pixelBudget: ImageProcessor.shareExtensionPixelBudget
        )
        let record = store.map(ImageToolsShareRunRecord.init)
        model.onRunStart = { record?.runStarted($0) }
        model.onRunEnd = { record?.runEnded($0, succeeded: $1) }
        _model = State(initialValue: model)
        _waitsForConvert = State(initialValue: record?.interruptedRun != nil)
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if hasOnlyImages {
                if waitsForConvert {
                    Section {
                        Button(LocalizedStringResource("Convert Again", bundle: .module), systemImage: "arrow.triangle.2.circlepath") {
                            store.map(ImageToolsShareRunRecord.init)?.clearInterruptedRun()
                            waitsForConvert = false
                        }
                    }
                }

                ImageToolsOptionsSections(
                    options: $model.options,
                    sizeLimit: model.sizeLimit,
                    targetSizeLimit: model.largestInputBytes,
                    onQualityEditingChanged: model.qualityEditingChanged
                )

                Section {
                    ForEach(model.items) { item in
                        ImageToolsItemRow(
                            item: item,
                            isProcessing: model.isProcessing,
                            compression: model.options.compression,
                            saveOutcome: item.result.flatMap { model.saver.outcomes[$0.outputURL] }
                        )
                    }
                    if ImageToolsRowLines.showsTotal(itemCount: model.items.count), let totals = model.shownTotals {
                        ImageToolsTotalsRow(original: totals.original, output: totals.output, isUpdating: totals.isUpdating)
                    }
                    PhotoSaveStatusRows(saver: model.saver)
                    if let exportMessage = model.exportMessage {
                        Label(exportMessage, systemImage: "folder")
                    }
                } header: {
                    ImageToolsImagesHeader(isUpdating: model.isUpdating)
                }
            } else {
                ContentUnavailableView(
                    LocalizedStringResource("Can't Convert These Items", bundle: .module),
                    systemImage: "photo.badge.exclamationmark",
                    description: Text("Image Tools works with images only.", bundle: .module)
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
                // The primary action stays pinned at the bottom, outside the
                // scrolling form.
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        // The model saves the current copies, as the app does.
                        Task { await model.saveToPhotos() }
                    } label: {
                        Label(LocalizedStringResource("Save to Photos", bundle: .module), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.allProcessed || model.saver.isSaving)
                }
            }
        }
        // Secondary actions: the first to overflow on a narrow bar.
        .toolbar(overflowing: .first) {
            if hasOnlyImages {
                ToolbarItemGroup(placement: .bottomBar) {
                    ShareLink(items: model.outputFiles) {
                        Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                    }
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
        .saveToFiles(
            ExportedFile.files(model.outputFiles, fallbackStem: String(localized: "Penknife Image", bundle: .module)),
            isPresented: $isShowingExporter,
            onCompletion: { result in
                // The model writes the same message the screen used to.
                model.recordFilesExport(result)
            }
        )
        // The model runs one conversion at a time and waits for a quality
        // drag to settle, so a new key never starts a second decode. Nothing
        // runs while the screen waits for Convert.
        .task(id: waitsForConvert ? nil : model.runKey) {
            guard !waitsForConvert else { return }
            await model.process()
        }
        // New copies replace the old; the model forgets the earlier save
        // outcomes and message itself when it discards them.
        // Closing the screen normally is not a crash: forget the mark of a
        // run cut short by it.
        .onDisappear {
            store.map(ImageToolsShareRunRecord.init)?.clearInterruptedRun()
        }
    }
}
