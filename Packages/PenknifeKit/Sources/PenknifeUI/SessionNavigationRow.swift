import SwiftUI

/// A list row that opens a screen by setting session state, for screens
/// pushed with `navigationDestination(item:)`.
///
/// A tool's sub-screen kept in its session is opened through a binding,
/// so it can be shown again after a width change rebuilds the stack. Such
/// rows cannot be `NavigationLink(value:)`, because the app's compact stack
/// has a typed path of tool IDs. The row looks like a navigation link: the
/// title in the primary color and a trailing chevron.
public struct SessionNavigationRow<Label: View>: View {
    private let action: () -> Void
    private let label: Label

    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button(action: action) {
            HStack {
                label
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.primary)
    }
}
