import PenknifeUI
import SwiftUI
import PenknifeCore
import PhotoMetadata

/// The Photo Privacy screen shown in the share sheet: what each shared
/// image reveals, and cleaned copies ready to save to Photos (the main
/// action) or share onward.
///
/// Memory: a photo that has to be decoded and encoded again to be cleaned
/// (Remove All on most HEIC photos) is cleaned here only up to
/// ``PhotoMetadataStripper/shareExtensionReencodePixelLimit``. Larger ones
/// are never reduced; the screen offers to finish the photos in the app
/// instead, through a job, and says why.
@MainActor
public struct PhotoPrivacyShareView: View {
    // Saving to Photos lives in the model (``PhotoPrivacyModel/saver``),
    // as on the app screen.
    @State private var model: PhotoPrivacyModel
    @State private var handoffOutcome: JobHandoff.Outcome?
    @State private var handoffProblem: String?
    @State private var isHandingOff = false
    private let hasOnlyImages: Bool
    private let handOff: ((ToolOptions) async throws -> JobHandoff.Outcome)?
    private let onDone: () -> Void

    /// Creates the screen for shared images.
    ///
    /// - Parameters:
    ///   - inputs: The shared images as `.imageFile` inputs. They are only
    ///     read; other kinds show an explanation instead.
    ///   - workParent: Where the cleaned copies are written. Pass the share
    ///     session's own scratch folder so they are deleted with it;
    ///     defaults to ``WorkDirectory/temporaryParent()``.
    ///   - handOff: Creates a job for these photos with the given options
    ///     and tells the user how to finish it in the app; the share session
    ///     provides it. Without it, photos that need the app only say so.
    ///   - onDone: Called when the user finishes, to dismiss the share sheet.
    public init(
        inputs: [ToolInput],
        workParent: URL? = nil,
        handOff: ((ToolOptions) async throws -> JobHandoff.Outcome)? = nil,
        onDone: @escaping () -> Void
    ) {
        let files = inputs.compactMap { input -> URL? in
            if case .imageFile(let url) = input { url } else { nil }
        }
        hasOnlyImages = !files.isEmpty && files.count == inputs.count
        _model = State(initialValue: PhotoPrivacyModel(
            files: hasOnlyImages ? files : [],
            workParent: workParent ?? WorkDirectory.temporaryParent(),
            reencodePixelLimit: PhotoMetadataStripper.shareExtensionReencodePixelLimit
        ))
        self.handOff = handOff
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if hasOnlyImages {
                Section {
                    StripModePicker(mode: $model.mode)
                } footer: {
                    if let summary = model.mode.summary {
                        Text(summary)
                    }
                }

                if model.needsApp {
                    finishInAppSection
                }

                Section(LocalizedStringResource("Photos", bundle: .module)) {
                    ForEach(model.items) { item in
                        PhotoPrivacyItemRow(
                            item: item,
                            isCleaning: model.isCleaning,
                            saveOutcome: item.result.flatMap { model.saver.outcomes[$0.outputURL] }
                        )
                    }
                    PhotoSaveStatusRows(saver: model.saver)
                }
            } else {
                ContentUnavailableView(
                    LocalizedStringResource("Can't Clean These Items", bundle: .module),
                    systemImage: "photo.badge.exclamationmark",
                    description: Text("Photo Privacy works with photos only.", bundle: .module)
                )
            }
        }
        .navigationTitle(Text(PhotoPrivacyEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module)) {
                    model.tearDown()
                    onDone()
                }
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, so it is always reachable.
            if hasOnlyImages {
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        // The model saves the current copies, as the app does.
                        Task { await model.saveToPhotos() }
                    } label: {
                        Label(LocalizedStringResource("Save to Photos", bundle: .module), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.allCleaned || model.saver.isSaving)
                    .accessibilityLabel(LocalizedStringResource("Save cleaned copies to Photos", bundle: .module))
                }
            }
        }
        // Secondary: the first to overflow on a narrow bar.
        .toolbar(overflowing: .first) {
            if hasOnlyImages {
                ToolbarItem(placement: .bottomBar) {
                    ShareLink(items: model.cleanedFiles) {
                        Label(LocalizedStringResource("Share Clean Copies", bundle: .module), systemImage: "square.and.arrow.up")
                    }
                    .disabled(!model.allCleaned)
                    .accessibilityLabel(LocalizedStringResource("Share cleaned copies of the photos", bundle: .module))
                }
            }
        }
        // Clean again whenever the mode changes.
        .task(id: model.cleaningKey) {
            await model.clean()
        }
        // New copies replace the old, so earlier outcomes no longer apply.
        // The model forgets the save outcomes itself when it discards the
        // copies; the hand-off state is this screen's own.
        .onChange(of: model.cleaningKey) {
            handoffOutcome = nil
            handoffProblem = nil
        }
        .onDisappear {
            model.tearDown()
        }
    }
}

extension PhotoPrivacyShareView {
    /// Hands the photos over to finish in the app.
    @ViewBuilder
    private var finishInAppSection: some View {
        Section {
            switch handoffOutcome {
            case .notificationPosted?:
                Label(LocalizedStringResource("Ready to finish in Penknife", bundle: .module), systemImage: "checkmark.circle")
            case .openAppToFinish?:
                Label(LocalizedStringResource("Open Penknife to finish", bundle: .module), systemImage: "arrow.up.forward.app")
            case nil:
                if let handOff {
                    Button {
                        Task { await finishInApp(handOff) }
                    } label: {
                        Label(LocalizedStringResource("Finish in Penknife", bundle: .module), systemImage: "arrow.up.forward.app")
                    }
                    .disabled(isHandingOff)
                    if isHandingOff {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(LocalizedStringResource("Copying photos", bundle: .module))
                    }
                }
                if let handoffProblem {
                    Label(handoffProblem, systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    /// Hands every photo to a job with the current mode.
    private func finishInApp(_ handOff: (ToolOptions) async throws -> JobHandoff.Outcome) async {
        isHandingOff = true
        defer { isHandingOff = false }
        handoffProblem = nil
        do {
            handoffOutcome = try await handOff(ToolOptions([PhotoPrivacyEngine.modeOption: model.mode.rawValue]))
        } catch {
            handoffProblem = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview("Shared Photos") {
    NavigationStack {
        PhotoPrivacyShareView(inputs: PhotoPrivacyPreviewSamples.files().map(ToolInput.imageFile), onDone: {})
    }
}

#Preview("Not Images") {
    NavigationStack {
        PhotoPrivacyShareView(inputs: [.text("Hello")], onDone: {})
    }
}
#endif
