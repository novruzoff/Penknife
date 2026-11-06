import PenknifeCore
import SwiftUI

/// Holds each open tool's session (its model) above the navigation
/// container, keyed by tool ID.
///
/// When the width class changes, for example when an iPhone Duo is folded
/// or unfolded, the app swaps a stack for a split view and the tool's
/// screen is created again. A model kept in the screen's own `@State`
/// would be released then, and with it its scratch folder (photos,
/// converted copies, PDFs). Screens instead ask this store for their model,
/// so the new screen gets the same one. Choosing another tool calls
/// ``retainOnly(_:)``, which releases the others, so leaving a tool still
/// deletes its scratch files.
///
/// Not observable: screens read it while their body is computed, and a
/// session is created at most once per tool.
@MainActor
public final class ToolSessionStore {
    private var sessions: [ToolID: AnyObject] = [:]

    public init() {}

    /// The session for `id`, created with `make` the first time.
    public func session<Session: AnyObject>(for id: ToolID, make: () -> Session) -> Session {
        if let existing = sessions[id] as? Session { return existing }
        let session = make()
        sessions[id] = session
        return session
    }

    /// Releases every session except the one for `id`; `nil` releases all.
    public func retainOnly(_ id: ToolID?) {
        sessions = sessions.filter { $0.key == id }
    }

    /// The tools that have a session now; tests use it.
    public var sessionIDs: Set<ToolID> { Set(sessions.keys) }

    /// The tab's container switch; tool screens guard their navigation
    /// bindings with it (see ``NavigationContainerSwitch/guarding(_:in:)``).
    public let containers = NavigationContainerSwitch()

    /// Tells the sessions that the container was swapped (the width class
    /// changed) and their screens are being created again. Sessions keep
    /// their state; those with work tied to the old screens stop it.
    public func containerDidChange() {
        for session in sessions.values {
            (session as? ToolSessionWidthObserver)?.containerDidChange()
        }
    }
}

/// A tool session that reacts when the width class changes, for example to
/// stop a request whose progress was shown on the old screen.
@MainActor
public protocol ToolSessionWidthObserver: AnyObject {
    func containerDidChange()
}

/// The navigation container a tab's screens are in.
public enum ToolContainer: Hashable, Sendable {
    /// The compact-width stack.
    case stack
    /// The regular-width split view.
    case split
}

extension EnvironmentValues {
    /// The container the screens below are in; `nil` outside the app's
    /// tabs. Used with ``NavigationContainerSwitch/guarding(_:in:)``.
    @Entry public var toolContainer: ToolContainer? = nil

    /// The store tool screens take their model from; `nil` (previews, the
    /// share extension, tests) means each screen owns its own model.
    @Entry public var toolSessions: ToolSessionStore? = nil
}

/// Resolves a tool's model from the environment's ``ToolSessionStore``,
/// or keeps one of its own when there is no store, and hands it to
/// `content`. Tool views wrap their screen in this.
public struct ToolSessionReader<Model: AnyObject, Content: View>: View {
    @Environment(\.toolSessions) private var sessions
    /// Used only when there is no store. SwiftUI keeps the first value for
    /// the view's lifetime; tool models are cheap to create and make no
    /// scratch folder until a file is added.
    @State private var own: Model
    private let id: ToolID
    private let make: () -> Model
    private let content: (Model) -> Content

    public init(id: ToolID, make: @escaping () -> Model, @ViewBuilder content: @escaping (Model) -> Content) {
        self.id = id
        self.make = make
        self.content = content
        _own = State(initialValue: make())
    }

    public var body: some View {
        content(sessions?.session(for: id, make: make) ?? own)
    }
}

