import Foundation

/// When a typed input's problem is shown: never while typing.
///
/// The primary action is enabled as soon as the field isn't blank
/// (``hasInput(_:)``). Tapping it checks the input (``submit(_:)``); a
/// problem found then is shown until the input changes
/// (``inputChanged()``), which clears it at once.
public struct SubmitValidation<Problem: Equatable & Sendable>: Equatable, Sendable {
    /// The problem found by the last submit, until the input changes.
    public private(set) var problem: Problem?

    public init() {}

    /// Whether the primary action is enabled: the field has something other
    /// than spaces and line breaks in it.
    public static func hasInput(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Records what checking the input on tap found. Returns whether the
    /// input can be used.
    @discardableResult
    public mutating func submit(_ problem: Problem?) -> Bool {
        self.problem = problem
        return problem == nil
    }

    /// Clears the shown problem; call it whenever the input changes.
    public mutating func inputChanged() {
        problem = nil
    }
}
