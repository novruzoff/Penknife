import PenknifeCore
import StoreKit
import SwiftUI

/// Asks for an App Store review with SwiftUI's `requestReview` when
/// ``ReviewPrompt`` says one is due, unless something stands in the way:
/// the first launch's session, or a job waiting or running. A request that
/// is held back stays due and goes out once nothing blocks it.
///
/// App target only: the share extension never has this modifier, and never
/// turns ``ReviewPrompt/isEnabled`` on, so it can never ask. The system
/// decides whether a prompt actually shows (it limits how often).
private struct ReviewPromptRequester: ViewModifier {
    @Environment(\.requestReview) private var requestReview
    let prompt: ReviewPrompt
    /// Whether asking now would be out of place.
    let isBlocked: Bool

    func body(content: Content) -> some View {
        content
            // An export just made it due.
            .onChange(of: prompt.isDue) { requestIfAllowed() }
            // What blocked it, such as a running job, has ended.
            .onChange(of: isBlocked) { requestIfAllowed() }
    }

    private func requestIfAllowed() {
        // Not due, or held back for now.
        guard prompt.isDue, !isBlocked else { return }
        // Record first, so a second change in the same moment can't ask
        // twice.
        prompt.didRequestReview()
        requestReview()
    }
}

extension View {
    /// Asks for an App Store review when ``ReviewPrompt/shared`` is due and
    /// `isBlocked` is false. Applied once, to the app's root view.
    func requestsReviewWhenDue(isBlocked: Bool) -> some View {
        modifier(ReviewPromptRequester(prompt: .shared, isBlocked: isBlocked))
    }
}
