import AppIntents
import Foundation
import PenknifeCore
import PenknifeIntents

/// What to generate.
public enum SecretKind: String, AppEnum {
    case password, passphrase

    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Kind" }
    public static var caseDisplayRepresentations: [SecretKind: DisplayRepresentation] {
        [.password: "Password", .passphrase: "Passphrase"]
    }
}

/// Generates a password or passphrase with the options saved in Password
/// Generator.
public struct GeneratePasswordIntent: AppIntent {
    public static let title: LocalizedStringResource = "Generate Password"
    public static let description = IntentDescription("Makes a random password or passphrase on this device, using the options saved in Password Generator.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Kind", default: .password)
    public var kind: SecretKind

    public init() {}

    public init(kind: SecretKind) {
        self.kind = kind
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let store = IntentEnvironment.settings
        switch kind {
        case .password:
            let options = PasswordGeneratorSettings.loaded(store?.value(for: PasswordGeneratorSettings.passwordOptionsKey) ?? PasswordOptions())
            return .result(value: try PasswordGenerator.password(options))
        case .passphrase:
            let options = store?.value(for: PasswordGeneratorSettings.passphraseOptionsKey) ?? PassphraseOptions()
            return .result(value: try PasswordGenerator.passphrase(options))
        }
    }
}

public struct PasswordGeneratorIntentsPackage: AppIntentsPackage {}
