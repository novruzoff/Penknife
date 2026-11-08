import SwiftUI

extension View {
    /// Pins the screen's one primary action to the bottom.
    ///
    /// - In the app the screen sits in a `TabView`, whose Liquid Glass tab
    ///   bar a `.bottomBar` toolbar item slides under and glows through. So
    ///   the action is a full-width prominent button in a bottom safe-area
    ///   bar, `safeAreaBar(edge:alignment:spacing:content:)` (SwiftUI,
    ///   iOS 26), which places it above the tab bar and lets the content
    ///   scroll under it.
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

    func body(content: Content) -> some View {
        if isShareSheet {
            content.toolbar(overflowing: .last) {
                ToolbarItem(placement: .bottomBar) {
                    action
                        .buttonStyle(.glassProminent)
                }
            }
        } else {
            content.safeAreaBar(edge: .bottom) {
                action
                    .buttonStyle(.glassProminent)
                    .buttonSizing(.flexible)
                    .controlSize(.large)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
    }
}
