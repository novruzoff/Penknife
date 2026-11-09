import Testing
@testable import PenknifeCore

// A typed input's problem is found only when the primary action is
// tapped, and cleared as soon as the input changes.

private enum Problem: Equatable, Sendable { case notAnAddress }

@Test(arguments: [("", false), ("   ", false), ("\n", false), ("a", true), (" hello ", true)])
func thePrimaryActionNeedsOnlySomeInput(text: String, enabled: Bool) {
    #expect(SubmitValidation<Problem>.hasInput(text) == enabled)
}

@Test func aProblemShowsOnlyAfterSubmitAndClearsOnEdit() {
    var validation = SubmitValidation<Problem>()
    #expect(validation.problem == nil)

    let rejected = validation.submit(.notAnAddress)
    #expect(!rejected)
    #expect(validation.problem == .notAnAddress)

    validation.inputChanged()
    #expect(validation.problem == nil)

    let accepted = validation.submit(nil)
    #expect(accepted)
    #expect(validation.problem == nil)
}
