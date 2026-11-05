import Foundation
import PenknifeCore

/// The job-handoff entry point for the Password Generator tool.
///
/// The tool is in-app only; in-app code should call ``PasswordGenerator``
/// directly. The engine always uses the system's secure random generator.
///
/// Options (all optional):
/// - `mode`: `password` (default) or `passphrase`.
/// - Password: `length` (integer), and `uppercase`, `lowercase`,
///   `digits`, `symbols`, `excludeAmbiguous`, `requireEachSet`
///   (`true` or `false`).
/// - Passphrase: `wordCount` (integer), `separator` (`hyphen`, `space`,
///   `period` or `underscore`), and `capitalize`, `includeNumber`
///   (`true` or `false`).
///
/// Missing options use the defaults of ``PasswordOptions`` and
/// ``PassphraseOptions``.
public struct PasswordGeneratorEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "passwordGenerator",
        title: LocalizedStringResource("Password Generator", bundle: .module),
        summary: LocalizedStringResource("Generate strong passwords and passphrases.", bundle: .module),
        systemImage: "key",
        category: .privacy,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )

    public init() {}

    /// Generates one password or passphrase and returns it as text.
    ///
    /// - Throws: ``PasswordGeneratorError/unexpectedInputs(_:)`` if any
    ///   inputs are passed, ``PasswordGeneratorError/invalidOption(name:value:)``
    ///   for an unusable option, or a generation error.
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard inputs.isEmpty else {
            throw PasswordGeneratorError.unexpectedInputs(inputs.count)
        }

        switch options["mode"] ?? "password" {
        case "password":
            var password = PasswordOptions()
            password.length = try Self.int(options, "length") ?? password.length
            password.includeUppercase = try Self.bool(options, "uppercase") ?? password.includeUppercase
            password.includeLowercase = try Self.bool(options, "lowercase") ?? password.includeLowercase
            password.includeDigits = try Self.bool(options, "digits") ?? password.includeDigits
            password.includeSymbols = try Self.bool(options, "symbols") ?? password.includeSymbols
            password.excludeAmbiguous = try Self.bool(options, "excludeAmbiguous") ?? password.excludeAmbiguous
            password.requireEachSelectedSet = try Self.bool(options, "requireEachSet") ?? password.requireEachSelectedSet
            return .text(try PasswordGenerator.password(password))

        case "passphrase":
            var passphrase = PassphraseOptions()
            passphrase.wordCount = try Self.int(options, "wordCount") ?? passphrase.wordCount
            if let value = options["separator"] {
                guard let separator = PassphraseSeparator(rawValue: value) else {
                    throw PasswordGeneratorError.invalidOption(name: "separator", value: value)
                }
                passphrase.separator = separator
            }
            passphrase.capitalize = try Self.bool(options, "capitalize") ?? passphrase.capitalize
            passphrase.includeNumber = try Self.bool(options, "includeNumber") ?? passphrase.includeNumber
            return .text(try PasswordGenerator.passphrase(passphrase))

        case let mode:
            throw PasswordGeneratorError.invalidOption(name: "mode", value: mode)
        }
    }

    private static func int(_ options: ToolOptions, _ name: String) throws -> Int? {
        guard let value = options[name] else { return nil }
        guard let number = Int(value) else {
            throw PasswordGeneratorError.invalidOption(name: name, value: value)
        }
        return number
    }

    private static func bool(_ options: ToolOptions, _ name: String) throws -> Bool? {
        guard let value = options[name] else { return nil }
        switch value {
        case "true": return true
        case "false": return false
        default: throw PasswordGeneratorError.invalidOption(name: name, value: value)
        }
    }
}
