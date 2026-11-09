import Foundation
import NetworkTools
import Testing
@testable import NetworkToolsUI

// TCP Latency's port is checked when Run is tapped: 1 to 65535, or empty
// to use a port written in the host.

@MainActor
@Test(arguments: ["1", "443", "65535", " 8443 "])
func portsInRangeRun(port: String) {
    let draft = TCPLatencyDraft()
    draft.host = "example.com"
    draft.port = port
    #expect(draft.submit())
    #expect(draft.checkedPort == Int(port.trimmingCharacters(in: .whitespaces)))
}

@MainActor
@Test(arguments: ["0", "-1", "65536", "99999999999999999999", "abc", "4 4 3x", "1.5", ""])
func absurdPortsAreRefusedOnRun(port: String) {
    let draft = TCPLatencyDraft()
    draft.host = "example.com"
    draft.port = port
    // Typing never shows a problem.
    #expect(draft.validation.problem == nil)
    #expect(!draft.submit())
    #expect(draft.validation.problem == .invalidPort)
    // Editing clears it.
    draft.port = "443"
    #expect(draft.validation.problem == nil)
}

@MainActor
@Test func anEmptyPortUsesTheHostsOwn() {
    let draft = TCPLatencyDraft()
    draft.host = "example.com:8443"
    draft.port = ""
    #expect(draft.submit())
    #expect(draft.checkedPort == 8443)
}
