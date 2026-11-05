import PenknifeCore

/// Password Generator's stored settings, outside the screen so the intent
/// can read them off the main actor. The names are unchanged.
public enum PasswordGeneratorSettings {
    public static let passwordOptionsKey = SettingKey(
        "penknife.passwordGenerator.passwordOptions",
        default: PasswordOptions()
    )
    public static let passphraseOptionsKey = SettingKey(
        "penknife.passwordGenerator.passphraseOptions",
        default: PassphraseOptions()
    )
}
