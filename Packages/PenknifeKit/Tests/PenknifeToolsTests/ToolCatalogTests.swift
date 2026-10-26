import Testing
import PenknifeCore
import PenknifeTools

// Catalog-wide checks. They never name or count specific tools, so adding
// a tool to ``ToolCatalog`` cannot break them.

@Test func registryBuildsFromCatalog() {
    #expect(throws: Never.self) { try ToolRegistry(ToolCatalog.engines) }
}

@Test func catalogIDsAreUnique() {
    let ids = ToolCatalog.engines.map { type(of: $0).descriptor.id }
    #expect(ids.count == Set(ids).count)
}

@Test(arguments: SharedItemKind.allCases)
func shareFilteringOrdersByCategoryThenRegistration(kind: SharedItemKind) throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    let tools = registry.tools(forShared: [kind], itemCount: 1)

    // Every returned tool accepts this kind.
    for tool in tools {
        #expect(tool.share?.acceptedKinds.contains(kind) == true, "\(tool.id.rawValue) does not accept \(kind)")
    }

    // Categories follow ToolCategory's declaration order, and tools in the
    // same category keep their position in ToolCatalog.engines.
    let categoryOrder = ToolCategory.allCases
    let registrationOrder = ToolCatalog.engines.map { type(of: $0).descriptor.id }
    for (earlier, later) in zip(tools, tools.dropFirst()) {
        let earlierCategory = try #require(categoryOrder.firstIndex(of: earlier.category))
        let laterCategory = try #require(categoryOrder.firstIndex(of: later.category))
        #expect(earlierCategory <= laterCategory)
        if earlierCategory == laterCategory {
            let earlierIndex = try #require(registrationOrder.firstIndex(of: earlier.id))
            let laterIndex = try #require(registrationOrder.firstIndex(of: later.id))
            #expect(earlierIndex < laterIndex)
        }
    }
}
