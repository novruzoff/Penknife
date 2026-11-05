import SwiftUI

/// When toolbar items move to the overflow menu on narrow bars, such as
/// the vertical side bars of an iPhone Duo's outer display.
public enum ToolbarOverflowOrder: Sendable {
    /// Primary actions (Done, Copy and Done, Share, Save): visible longest,
    /// overflowing last (`ToolbarItemVisibilityPriority.high`).
    case last
    /// Secondary actions: the first to overflow (`.low`).
    case first
}

extension View {
    /// Adds toolbar items with a visibility priority (iOS 27); on iOS 26
    /// the items are added as they are.
    ///
    /// The availability check is made here, in a view builder, rather than
    /// with `if #available` inside the toolbar builder: that form needs
    /// `ToolbarContentBuilder.buildLimitedAvailability`, whose type
    /// metadata the iOS 27.2 SDK does not export for device builds (the
    /// Release link fails with an undefined symbol).
    public func toolbar<Items: ToolbarContent>(
        overflowing order: ToolbarOverflowOrder,
        @ToolbarContentBuilder _ items: @escaping () -> Items
    ) -> some View {
        modifier(PrioritizedToolbar(order: order, items: items))
    }

    /// For task screens: when bars run short of room, compress the tab bar
    /// and keep the screen's own toolbar items
    /// (`ToolbarVerticalCompressionBehavior.prefersToolbarItems`, iOS 27.1).
    /// Unchanged on earlier versions.
    @ViewBuilder
    public func prefersToolbarItemsOverTabBar() -> some View {
        if #available(iOS 27.1, *) {
            toolbarVerticalCompressionBehavior(.prefersToolbarItems)
        } else {
            self
        }
    }
}

private struct PrioritizedToolbar<Items: ToolbarContent>: ViewModifier {
    let order: ToolbarOverflowOrder
    let items: () -> Items

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.toolbar {
                items().visibilityPriority(order == .last ? .high : .low)
            }
        } else {
            content.toolbar {
                items()
            }
        }
    }
}
