import Foundation
import Testing
@testable import PenknifeCore

// Every number field goes through NumberInput: absurd text is a problem,
// never a crash or an overflow.

private let en = Locale(identifier: "en_US")

@Test(arguments: [
    ("1", 1), ("443", 443), (" 65535 ", 65535), ("+80", 80), ("0080", 80), ("5,000", 5000), ("5 000", 5000),
])
func wholeNumbersInRangeAreAccepted(text: String, value: Int) {
    #expect(NumberInput.parse(text, in: 1...65535, locale: en) == .success(value))
}

@Test(arguments: [
    ("0", NumberInput.Problem.belowMinimum),
    ("-1", .belowMinimum),
    ("-99999999999999999999999", .belowMinimum),
    ("65536", .aboveMaximum),
    ("5000000000", .aboveMaximum),
    ("99999999999999999999999999999999", .aboveMaximum),
    ("", .notANumber),
    ("   ", .notANumber),
    ("abc", .notANumber),
    ("12a", .notANumber),
    ("1.5", .notANumber),
    ("1e5", .notANumber),
    ("٣", .notANumber),
    ("-", .notANumber),
    ("+", .notANumber),
])
func absurdInputIsAProblemNotACrash(text: String, problem: NumberInput.Problem) {
    #expect(NumberInput.parse(text, in: 1...65535, locale: en) == .failure(problem))
}

@Test func theWholeIntRangeIsSafe() {
    #expect(NumberInput.parse(String(Int.max), in: 1...Int.max, locale: en) == .success(Int.max))
    #expect(NumberInput.parse(String(Int.max) + "0", in: 1...Int.max, locale: en) == .failure(.aboveMaximum))
}
