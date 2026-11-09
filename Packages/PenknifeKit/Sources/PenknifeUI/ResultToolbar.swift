import SwiftUI

extension View {
    /// A screen's result actions, such as Share, Save to Files and Copy, as
    /// icon-only toolbar buttons: top trailing in the app, in the bottom bar
    /// next to the primary action in the share extension, which keeps Done
    /// top trailing. The system draws the bar's glass; the buttons get no
    /// style of their own.
    ///
    /// - Parameters:
    ///   - isShareSheet: Whether the screen is in the share extension.
    ///   - items: The buttons, e.g. a `ShareLink` and a
    ///     ``CopyButton/inToolbar()``, each with a `Label` and an
    ///     accessibility label. Pass nothing while there is no result.
    public func resultToolbar<Items: View>(isShareSheet: Bool, @ViewBuilder items: @escaping () -> Items) -> some View {
        toolbar(overflowing: .first) {
            ToolbarItemGroup(placement: isShareSheet ? .bottomBar : .topBarTrailing) {
                items()
                    .labelStyle(.iconOnly)
            }
        }
    }
}
