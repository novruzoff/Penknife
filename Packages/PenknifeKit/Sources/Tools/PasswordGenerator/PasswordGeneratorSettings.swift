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

    /// Saved password options, made usable: a length outside
    /// ``PasswordOptions/lengthRange`` is brought inside it, and options
    /// with every character set off, saved before the last set could no
    /// longer be turned off, get the default character sets back.
    /// Everything else is kept.
    public static func loaded(_ options: PasswordOptions) -> PasswordOptions {
        var restored = options
        restored.length = min(max(options.length, PasswordOptions.lengthRange.lowerBound), PasswordOptions.lengthRange.upperBound)
        guard restored.selectedSets.isEmpty else { return restored }
        let defaults = PasswordOptions()
        restored.includeUppercase = defaults.includeUppercase
        restored.includeLowercase = defaults.includeLowercase
        restored.includeDigits = defaults.includeDigits
        restored.includeSymbols = defaults.includeSymbols
        return restored
    }

    /// Saved passphrase options, made usable: a word count outside
    /// ``PassphraseOptions/wordCountRange`` is brought inside it.
    public static func loaded(_ options: PassphraseOptions) -> PassphraseOptions {
        var restored = options
        restored.wordCount = min(max(options.wordCount, PassphraseOptions.wordCountRange.lowerBound), PassphraseOptions.wordCountRange.upperBound)
        return restored
    }
}
