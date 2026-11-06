import Observation
import SwiftUI

/// Keeps what a tab has open while the width class changes and the tab
/// swaps its compact-width stack for a regular-width split view, or back.
/// The Tools, Search and Jobs tabs each own one.
///
/// SwiftUI misbehaves in two ways during that swap:
/// - The container being torn down writes "nothing open" to the navigation
///   bindings it was given (its path, its selection, its
///   `navigationDestination(item:)`). ``guarding(_:in:)`` drops those
///   writes.
/// - A stack built during the size transition with its path already set
///   does not push it and clears the path, and a push made during the
///   transition is dropped. So a stack that replaces the split view is held
///   empty (``holdsStack``) and released once the transition is over
///   (``releaseWhenSettled()``).
@MainActor
@Observable
public final class NavigationContainerSwitch {
    /// How long to wait after a width change before pushing a screen
    /// again: a push made while the size transition is running is dropped
    /// and its binding cleared.
    public static let restoreDelay: Duration = .milliseconds(500)

    /// The container now showing the tab. Not observed: it is set while the
    /// tab's body is computed.
    @ObservationIgnored public private(set) var active: ToolContainer?

    @ObservationIgnored private var holds = false
    /// Bumped on release so a stack reading ``holdsStack`` reads it again.
    private var releases = 0

    public init() {}

    /// Records the container the tab is about to build. Call it in the
    /// tab's body before the container, so bindings from the one being
    /// torn down are already stale.
    public func show(_ container: ToolContainer) {
        holds = holds || (container == .stack && active == .split)
        active = container
    }

    /// Whether the stack must show nothing pushed yet, and ignore its own
    /// writes, because it just replaced the split view.
    public var holdsStack: Bool {
        _ = releases
        return holds
    }

    /// Lets a held stack push what is open again.
    public func release() {
        guard holds else { return }
        holds = false
        releases += 1
    }

    /// Releases a held stack after ``restoreDelay``. Call it from
    /// `.task(id:)` keyed by the width class.
    public func releaseWhenSettled() async {
        guard holds else { return }
        try? await Task.sleep(for: Self.restoreDelay)
        release()
    }

    /// `binding`, but writes made from a container that is no longer the
    /// active one are dropped. Each container passes its own kind (screens
    /// read it from ``EnvironmentValues/toolContainer``). With no container
    /// (share sheet, previews) the binding is returned as is.
    public func guarding<Value>(_ binding: Binding<Value>, in container: ToolContainer?) -> Binding<Value> {
        guard let container else { return binding }
        return Binding {
            binding.wrappedValue
        } set: { [weak self] newValue, transaction in
            guard self?.active == nil || self?.active == container else { return }
            binding.transaction(transaction).wrappedValue = newValue
        }
    }
}
