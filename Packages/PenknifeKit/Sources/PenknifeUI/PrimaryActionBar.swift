import SwiftUI

extension View {
    /// Pins the screen's one primary action to the bottom.
    ///
    /// - In the app the screen sits in a `TabView`, whose Liquid Glass tab
    ///   bar a `.bottomBar` toolbar item slides under and glows through. So
    ///   the action is a full-width prominent button in a bottom safe-area
    ///   bar, `safeAreaBar(edge:alignment:spacing:content:)` (SwiftUI,
    ///   iOS 26), which places it above the tab bar and lets the content
    ///   scroll under it. On regular width it is a `safeAreaInset` instead:
    ///   a safe-area bar drops a form's own margin beside a leading safe
    ///   area, so next to the split view's sidebar the cards sat flush
    ///   against it (0 pt instead of 20 pt).
    /// - In the share extension, which has no tab bar, it stays a
    ///   `.bottomBar` toolbar item, as on the other share screens.
    ///
    /// - Parameters:
    ///   - isShareSheet: Whether the screen is in the share extension.
    ///   - action: The button, e.g. a `Button` or a `ShareLink`, with its
    ///     own label, action and disabled state.
    public func primaryActionBar<Action: View>(isShareSheet: Bool, @ViewBuilder action: () -> Action) -> some View {
        modifier(PrimaryActionBar(isShareSheet: isShareSheet, action: action()))
    }
}

private struct PrimaryActionBar<Action: View>: ViewModifier {
    let isShareSheet: Bool
    let action: Action

    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if isShareSheet {
            content.toolbar(overflowing: .last) {
                ToolbarItem(placement: .bottomBar) {
                    action
                        .buttonStyle(.glassProminent)
                }
            }
        } else if sizeClass == .regular {
            // Beside the split view's sidebar a safe-area bar leaves the
            // form's cards flush against the sidebar; an inset keeps the
            // form's usual margin, as on screens without a pinned action.
            content.safeAreaInset(edge: .bottom) {
                bar
            }
        } else {
            // Compact width: unchanged, with the bar's scroll edge effect.
            content.safeAreaBar(edge: .bottom) {
                bar
            }
        }
    }

    private var bar: some View {
        action
            .buttonStyle(.glassProminent)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.bottom, 8)
    }
}
