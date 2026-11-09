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

    /// Saved password options, made usable: options with every character
    /// set off, saved before the last set could no longer be turned off,
    /// get the default character sets back. Everything else is kept.
    public static func loaded(_ options: PasswordOptions) -> PasswordOptions {
        guard options.selectedSets.isEmpty else { return options }
        let defaults = PasswordOptions()
        var restored = options
        restored.includeUppercase = defaults.includeUppercase
        restored.includeLowercase = defaults.includeLowercase
        restored.includeDigits = defaults.includeDigits
        restored.includeSymbols = defaults.includeSymbols
        return restored
    }
}
