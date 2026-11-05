import Foundation
import Testing

/// Reads a module's string catalog from this repository, so a test can
/// check that a string is owned by that module's own catalog and that the
/// English the code produces is the catalog's English.
enum ModuleCatalog {
    /// Key to English value; a key without an explicit value is its own
    /// English text.
    static func english(_ path: String, testFile: String = #filePath) throws -> [String: String] {
        // Tests/<Target>/<file>.swift sits three folders below the package.
        let package = URL(filePath: testFile).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: package.appending(path: path))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: [String: Any]])
        return strings.reduce(into: [:]) { result, entry in
            let unit = ((entry.value["localizations"] as? [String: Any])?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            result[entry.key] = unit?["value"] as? String ?? entry.key
        }
    }

    /// The catalog English for `key`, with `arguments` filled in as
    /// Foundation fills them (positional specifiers such as %1$@ included).
    static func format(_ catalog: [String: String], _ key: String, _ arguments: CVarArg...) throws -> String {
        let value = try #require(catalog[key], "\(key) is not in the module's catalog")
        return String(format: value, locale: Locale(identifier: "en_US_POSIX"), arguments: arguments)
    }
}
