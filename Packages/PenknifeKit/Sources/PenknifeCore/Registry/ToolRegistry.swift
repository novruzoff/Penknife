/// Errors thrown by ``ToolRegistry`` during initialization.
public enum ToolRegistryError: Error, Equatable {
    /// Two engines were registered with the same ``ToolID``.
    case duplicateID(ToolID)
}

/// An immutable, ordered collection of tool engines and their descriptors.
///
/// The registry is built once at launch from the full list of engines. It
/// provides fast lookup by ``ToolID`` and filtering for share-sheet
/// eligibility.
public struct ToolRegistry: Sendable {
    private let entries: [(descriptor: ToolDescriptor, engine: any ToolEngine)]
    private let index: [ToolID: Int]

    /// Creates a registry from the given engines.
    ///
    /// - Throws: ``ToolRegistryError/duplicateID(_:)`` if two engines share
    ///   the same ``ToolID``.
    public init(_ engines: [any ToolEngine]) throws {
        var entries: [(descriptor: ToolDescriptor, engine: any ToolEngine)] = []
        var index: [ToolID: Int] = [:]

        let categoryOrder = Dictionary(
            uniqueKeysWithValues: ToolCategory.allCases.enumerated().map { ($1, $0) }
        )

        let sorted = engines.enumerated()
            .sorted { lhs, rhs in
                let lhsCat = categoryOrder[type(of: lhs.element).descriptor.category] ?? .max
                let rhsCat = categoryOrder[type(of: rhs.element).descriptor.category] ?? .max
                if lhsCat != rhsCat { return lhsCat < rhsCat }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        for engine in sorted {
            let descriptor = type(of: engine).descriptor
            if index[descriptor.id] != nil {
                throw ToolRegistryError.duplicateID(descriptor.id)
            }
            index[descriptor.id] = entries.count
            entries.append((descriptor, engine))
        }

        self.entries = entries
        self.index = index
    }

    /// All tool descriptors, ordered by category (declaration order in
    /// ``ToolCategory``), then by registration order within each category.
    public var all: [ToolDescriptor] {
        entries.map(\.descriptor)
    }

    /// Returns the descriptor for the given ID, or `nil` if not registered.
    public func descriptor(for id: ToolID) -> ToolDescriptor? {
        guard let i = index[id] else { return nil }
        return entries[i].descriptor
    }

    /// Returns the engine for the given ID, or `nil` if not registered.
    public func engine(for id: ToolID) -> (any ToolEngine)? {
        guard let i = index[id] else { return nil }
        return entries[i].engine
    }

    /// Returns descriptors for tools that can handle items from the share
    /// sheet, filtered by the shared item kinds and count.
    ///
    /// A tool is included only when:
    /// - It has a non-nil ``ToolDescriptor/share`` capability.
    /// - Every kind in `kinds` is in ``ShareCapability/acceptedKinds``.
    /// - `itemCount` is between 1 and ``ShareCapability/maxItems``.
    ///
    /// An empty `kinds` set or an `itemCount` less than 1 always returns
    /// an empty array.
    public func tools(
        forShared kinds: Set<SharedItemKind>,
        itemCount: Int
    ) -> [ToolDescriptor] {
        guard !kinds.isEmpty, itemCount >= 1 else { return [] }
        return entries.compactMap { entry in
            guard let share = entry.descriptor.share,
                  kinds.isSubset(of: share.acceptedKinds),
                  itemCount <= share.maxItems
            else { return nil }
            return entry.descriptor
        }
    }
}
