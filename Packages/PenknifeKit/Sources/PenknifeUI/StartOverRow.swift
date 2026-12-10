import SwiftUI

/// A plain list row that puts a tool screen back to how it was before
/// anything was added: "Start Over", with a counterclockwise arrow, in the
/// default tint. Not red: it removes the screen's own copies and results,
/// never the user's originals, so only the confirmation's button is
/// destructive. Not glass: it sits inside a form, like other plain rows.
///
/// The screen decides whether anything would be lost and passes that as
/// `needsConfirmation` (for example, a result not yet saved). Sharing can't
/// count as saving, since a `ShareLink` reports nothing back.
public struct StartOverRow: View {
    private let needsConfirmation: Bool
    private let action: @MainActor () -> Void

    /// Whether the confirmation dialog is showing.
    @State private var isConfirming = false

    /// - Parameters:
    ///   - needsConfirmation: Whether starting over would remove results
    ///     the user hasn't saved; if so, the row asks first.
    ///   - action: Clears the screen; runs directly, or after the user
    ///     confirms.
    public init(needsConfirmation: Bool, action: @escaping @MainActor () -> Void) {
        self.needsConfirmation = needsConfirmation
        self.action = action
    }

    public var body: some View {
        Button {
            if needsConfirmation {
                // Something unsaved would go: ask first.
                isConfirming = true
            } else {
                // Nothing would be lost: start over at once.
                action()
            }
        } label: {
            Label(LocalizedStringResource("Start Over", bundle: .module), systemImage: "arrow.counterclockwise")
        }
        .confirmationDialog(Text("Start Over?", bundle: .module), isPresented: $isConfirming, titleVisibility: .visible) {
            // The one destructive choice, and Cancel.
            Button(LocalizedStringResource("Start Over", bundle: .module), role: .destructive) {
                action()
            }
            Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) {}
        } message: {
            Text("Results you haven't saved will be removed.", bundle: .module)
        }
    }
}
