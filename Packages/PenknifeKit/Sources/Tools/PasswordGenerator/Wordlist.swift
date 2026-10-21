import Foundation

/// The EFF large wordlist bundled with this module.
///
/// See `Resources/WORDLIST_SOURCE.md` for its source and license.
enum Wordlist {
    /// The number of words in the EFF large wordlist (6^5, one per roll of
    /// five dice).
    static let expectedCount = 7776

    /// The bundled words, loaded once, or the reason they are unusable.
    static let eff: Result<[String], PasswordGeneratorError> = load(
        from: Bundle.module.url(forResource: "eff_large_wordlist", withExtension: "txt")
    )

    /// Loads and checks a wordlist file with one word per line.
    static func load(from url: URL?) -> Result<[String], PasswordGeneratorError> {
        guard let url, let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return .failure(.wordlistMissing)
        }
        return parse(contents)
    }

    /// Splits `contents` into words and checks that there are exactly
    /// ``expectedCount`` of them.
    static func parse(_ contents: String) -> Result<[String], PasswordGeneratorError> {
        let words = contents.split(whereSeparator: \.isNewline).map(String.init)
        guard words.count == expectedCount else {
            return .failure(.wordlistWrongSize(words.count))
        }
        return .success(words)
    }
}
