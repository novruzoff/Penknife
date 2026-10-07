import Foundation
import Testing
@testable import PenknifeCore

// MARK: - Duplicate IDs

@Test func registryThrowsOnDuplicateID() {
    #expect(throws: ToolRegistryError.duplicateID("fake.url")) {
        try ToolRegistry([FakeURLEngine(), FakeURLEngine()])
    }
}

// MARK: - Ordering

@Test func registryAllOrdersByCategoryThenRegistration() throws {
    // Registration order: network, text, developer, network
    // Expected category order: text, developer, network, network
    let registry = try ToolRegistry([
        FakeURLEngine(),       // network
        FakeMultiEngine(),     // text
        FakeInAppOnlyEngine(), // developer
        FakeNetworkEngine2(),  // network
    ])
    let ids = registry.all.map(\.id)
    #expect(ids == [
        ToolID("fake.multi"),    // text
        ToolID("fake.inapp"),    // developer
        ToolID("fake.url"),      // network (registered first)
        ToolID("fake.network2"), // network (registered second)
    ])
}

// MARK: - Lookup

@Test func registryDescriptorForKnownID() throws {
    let registry = try ToolRegistry([FakeURLEngine()])
    let desc = registry.descriptor(for: "fake.url")
    #expect(desc?.id == ToolID("fake.url"))
}

@Test func registryDescriptorForUnknownIDReturnsNil() throws {
    let registry = try ToolRegistry([FakeURLEngine()])
    #expect(registry.descriptor(for: "nonexistent") == nil)
}

@Test func registryEngineForKnownID() throws {
    let registry = try ToolRegistry([FakeURLEngine()])
    let engine = try #require(registry.engine(for: "fake.url"))
    #expect(type(of: engine) == FakeURLEngine.self)
}

@Test func registryEngineForUnknownIDReturnsNil() throws {
    let registry = try ToolRegistry([FakeURLEngine()])
    #expect(registry.engine(for: "nonexistent") == nil)
}

// MARK: - Share Filtering

struct ShareFilterCase: CustomTestStringConvertible, Sendable {
    let kinds: Set<SharedItemKind>
    let itemCount: Int
    let expectedIDs: [String]
    let testDescription: String

    static let all: [ShareFilterCase] = [
        ShareFilterCase(
            kinds: [.url], itemCount: 1,
            expectedIDs: ["fake.url", "fake.network2"],
            testDescription: "single accepted kind"
        ),
        ShareFilterCase(
            kinds: [.url, .text], itemCount: 1,
            expectedIDs: ["fake.network2"],
            testDescription: "mixed set, one kind not accepted by URL-only tool"
        ),
        ShareFilterCase(
            kinds: [.url], itemCount: 2,
            expectedIDs: ["fake.network2"],
            testDescription: "itemCount above maxItems excludes URL tool"
        ),
        ShareFilterCase(
            kinds: [.url], itemCount: 0,
            expectedIDs: [],
            testDescription: "itemCount 0 returns empty"
        ),
        ShareFilterCase(
            kinds: [], itemCount: 1,
            expectedIDs: [],
            testDescription: "empty kinds returns empty"
        ),
        ShareFilterCase(
            kinds: [.text, .image], itemCount: 3,
            expectedIDs: ["fake.multi"],
            testDescription: "text+image within maxItems"
        ),
    ]
}

@Test(arguments: ShareFilterCase.all)
func registryShareFiltering(_ testCase: ShareFilterCase) throws {
    let registry = try ToolRegistry([
        FakeURLEngine(),
        FakeMultiEngine(),
        FakeInAppOnlyEngine(), // share == nil, never returned
        FakeNetworkEngine2(),
    ])
    let result = registry.tools(forShared: testCase.kinds, itemCount: testCase.itemCount)
    let expected = testCase.expectedIDs.map { ToolID(rawValue: $0) }
    #expect(result.map(\.id) == expected)
}
