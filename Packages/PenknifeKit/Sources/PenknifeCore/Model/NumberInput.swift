import Foundation

/// A whole number typed by the user, checked against its bounds without
/// ever overflowing: any text that isn't a whole number, however long, is
/// a problem rather than a crash.
public enum NumberInput {
    public enum Problem: Error, Equatable, Sendable {
        /// Empty, letters, a decimal or anything else that isn't a whole
        /// number.
        case notANumber
        /// Smaller than the range allows, including zero and negatives.
        case belowMinimum
        /// Larger than the range allows, including numbers too long for an
        /// `Int`.
        case aboveMaximum
    }

    /// The number in `text`, if it is a whole number within `range`.
    ///
    /// Spaces and the locale's grouping separators ("5,000", "5 000") are
    /// ignored, and a leading "+" is allowed.
    public static func parse(_ text: String, in range: ClosedRange<Int>, locale: Locale = .current) -> Result<Int, Problem> {
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in Set([locale.groupingSeparator ?? ",", ",", " ", "\u{00A0}", "\u{202F}", "'"]) where !separator.isEmpty {
            digits = digits.replacingOccurrences(of: separator, with: "")
        }
        var negative = false
        if digits.hasPrefix("-") || digits.hasPrefix("\u{2212}") {
            negative = true
            digits.removeFirst()
        } else if digits.hasPrefix("+") {
            digits.removeFirst()
        }
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return .failure(.notANumber) }
        // Leading zeros don't make a number larger.
        let significant = digits.drop { $0 == "0" }
        guard let magnitude = Int(significant.isEmpty ? "0" : String(significant)) else {
            // Too many digits for an Int.
            return .failure(negative ? .belowMinimum : .aboveMaximum)
        }
        let value = negative ? -magnitude : magnitude
        if value < range.lowerBound { return .failure(.belowMinimum) }
        if value > range.upperBound { return .failure(.aboveMaximum) }
        return .success(value)
    }
}
