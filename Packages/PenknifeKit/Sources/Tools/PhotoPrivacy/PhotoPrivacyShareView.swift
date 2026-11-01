import SwiftUI
import PenknifeCore
import PhotoMetadata

/// The Photo Privacy screen shown in the share sheet: what each shared
/// image reveals, and cleaned copies ready to share onward.
@MainActor
public struct PhotoPrivacyShareView: View {
    @State private var model: PhotoPrivacyModel
    private let hasOnlyImages: Bool
    private let onDone: () -> Void

    /// Creates the screen for shared images.
    ///
    /// - Parameters:
    ///   - inputs: The shared images as `.imageFile` inputs. They are only
    ///     read; other kinds show an explanation instead.
    ///   - workParent: Where the cleaned copies are written. Pass the share
    ///     session's own scratch folder so they are deleted with it;
    ///     defaults to ``WorkDirectory/temporaryParent()``.
    ///   - onDone: Called when the user finishes, to dismiss the share sheet.
    public init(inputs: [ToolInput], workParent: URL? = nil, onDone: @escaping () -> Void) {
        let files = inputs.compactMap { input -> URL? in
            if case .imageFile(let url) = input { url } else { nil }
        }
        hasOnlyImages = !files.isEmpty && files.count == inputs.count
        _model = State(initialValue: PhotoPrivacyModel(
            files: hasOnlyImages ? files : [],
            workParent: workParent ?? WorkDirectory.temporaryParent()
        ))
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if hasOnlyImages {
                Section {
                    StripModePicker(mode: $model.mode)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.mode.summary)
                        Text("Shares new, cleaned copies. The originals are not changed.")
                    }
                }

                Section("Photos") {
                    ForEach(model.items) { item in
                        PhotoPrivacyItemRow(item: item, isCleaning: model.isCleaning)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Can't Clean These Items",
                    systemImage: "photo.badge.exclamationmark",
                    description: Text("Photo Privacy works with up to \(PhotoPrivacyEngine.maxImages) images.")
                )
            }
        }
        .navigationTitle(Text(PhotoPrivacyEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    model.tearDown()
                    onDone()
                }
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, so it is always reachable.
            ToolbarItem(placement: .bottomBar) {
                ShareLink(items: model.cleanedFiles) {
                    Label("Share Clean Copies", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glassProminent)
                .disabled(!model.allCleaned)
                .accessibilityLabel("Share cleaned copies of the photos")
            }
        }
        // Clean again whenever the mode changes.
        .task(id: model.cleaningKey) {
            await model.clean()
        }
        .onDisappear {
            model.tearDown()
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
