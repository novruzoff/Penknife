import Testing
@testable import PenknifeCore

/// Guards against the App Group identifier drifting from the value
/// configured in the app and extension entitlements files.
@Test func appGroupIdentifierMatchesEntitlements() {
    #expect(AppGroup.identifier == "group.com.novruzoff.penknife")
}
