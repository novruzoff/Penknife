import Foundation
import NetworkTools
import Testing
@testable import NetworkToolsUI

// What a check screen shows always belongs to the input shown: editing the
// host, or a failed check on Run, clears the last result and error.

@MainActor
@Test func editingTheHostClearsTheLastResultAndError() async {
    let draft = DNSLookupDraft(host: "apple.com")
    draft.run.start { [DNSTypeResult(type: .a, records: [])] }
    await draft.run.wait()
    #expect(draft.run.value != nil)
    draft.host = "apple.co"
    #expect(draft.run.value == nil)

    draft.run.start { throw NetworkToolsError.nameNotFound("apple.c") }
    await draft.run.wait()
    #expect(draft.run.error != nil)
    draft.host = "apple.c."
    #expect(draft.run.error == nil)
    #expect(draft.run.value == nil)

    // The same for the other checks' inputs.
    let tcp = TCPLatencyDraft()
    tcp.host = "example.com"
    tcp.run.start { throw NetworkToolsError.timedOut }
    await tcp.run.wait()
    tcp.port = "8443"
    #expect(tcp.run.error == nil)

    let https = HTTPInspectorDraft(address: "https://example.com")
    https.run.start { throw NetworkToolsError.timedOut }
    await https.run.wait()
    https.address = "https://example.org"
    #expect(https.run.error == nil)
}

@MainActor
@Test func aFailedCheckOnRunShowsOnlyTheNewProblem() async {
    let draft = DNSLookupDraft(host: "hello")
    // A result from before, as if the host had been valid then.
    draft.run.start { throw NetworkToolsError.nameNotFound("apple.c") }
    await draft.run.wait()
    #expect(draft.run.error != nil)

    #expect(!draft.submit())
    #expect(draft.validation.problem != nil)
    #expect(draft.run.error == nil)
    #expect(draft.run.value == nil)
}

@MainActor
@Test func aCheckStillRunningWhenTheInputChangesNeverPublishes() async throws {
    let draft = DNSLookupDraft(host: "apple.com")
    draft.run.start {
        try await Task.sleep(for: .milliseconds(200))
        return [DNSTypeResult(type: .a, records: [])]
    }
    #expect(draft.run.isRunning)
    draft.host = "apple.org"
    #expect(!draft.run.isRunning)

    try await Task.sleep(for: .milliseconds(500))
    #expect(draft.run.value == nil)
    #expect(draft.run.error == nil)
}
