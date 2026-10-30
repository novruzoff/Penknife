import SwiftUI
import PenknifeCore
import PenknifeUI

/// The in-app Password Generator screen.
///
/// Only the options are saved, through ``ObservableSettings`` from the
/// environment. Generated passwords and passphrases are never stored.
@MainActor
public struct PasswordGeneratorView: View {
    /// What the screen generates.
    enum Mode: Hashable {
        case password
        case passphrase
    }

    /// The saved password options.
    static let passwordOptionsKey = SettingKey(
        "penknife.passwordGenerator.passwordOptions",
        default: PasswordOptions()
    )

    /// The saved passphrase options.
    static let passphraseOptionsKey = SettingKey(
        "penknife.passwordGenerator.passphraseOptions",
        default: PassphraseOptions()
    )

    @Environment(ObservableSettings.self) private var settings
    @State private var mode: Mode
    @State private var generated: Result<String, any Error>?

    public init() {
        self.init(mode: .password)
    }

    /// Creates the screen in the given mode; used by previews.
    init(mode: Mode) {
        _mode = State(initialValue: mode)
    }

    public var body: some View {
        Form {
            Section {
                Picker("Mode", selection: $mode) {
                    Text("Password").tag(Mode.password)
                    Text("Passphrase").tag(Mode.passphrase)
                }
                .pickerStyle(.segmented)
            }

            resultSection

            switch mode {
            case .password:
                passwordOptionsSection
            case .passphrase:
                passphraseOptionsSection
            }
        }
        .navigationTitle(Text(PasswordGeneratorEngine.descriptor.title))
        .onChange(of: GenerationRequest(mode: mode, password: passwordOptions.wrappedValue, passphrase: passphraseOptions.wrappedValue), initial: true) {
            regenerate()
        }
    }

    // MARK: - Result

    @ViewBuilder
    private var resultSection: some View {
        switch generated {
        case .success(let value):
            Section {
                // Not selectable, so long-press Copy and text selection
                // cannot put the value on the clipboard without the
                // sensitive, local-only, expiring copy below. VoiceOver
                // still reads it through the label and value.
                Text(verbatim: value)
                    .font(.title2.monospaced())
                    .textSelection(.disabled)
                    .accessibilityLabel(mode == .password ? "Generated password" : "Generated passphrase")
                    .accessibilityValue(Text(verbatim: value))

                LabeledContent("Strength") {
                    Text(strengthDescription)
                }

                Button {
                    regenerate()
                } label: {
                    Label("Regenerate", systemImage: "arrow.clockwise")
                }
                .accessibilityLabel(mode == .password ? "Generate a new password" : "Generate a new passphrase")

                // The only way to copy the value.
                CopyButton(
                    sensitiveText: value,
                    accessibilityLabel: mode == .password ? "Copy password" : "Copy passphrase"
                )
            } footer: {
                // Describes CopyButton(sensitiveText:), which copies with
                // Pasteboard.copySensitive and its default expiry.
                Text(Self.copyFooter(for: mode))
            }

        case .failure(let error):
            Section {
                if (error as? PasswordGeneratorError) == .noCharacterSetSelected {
                    // Not a failure: the options simply leave nothing to
                    // generate from.
                    Label("Select at least one character set to generate a password.", systemImage: "character.textbox")
                        .foregroundStyle(.secondary)
                } else {
                    Label {
                        Text(verbatim: error.localizedDescription)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .foregroundStyle(.red)
                }
            }

        case nil:
            EmptyView()
        }
    }

    /// What happens to a copied value, with the expiry read from
    /// ``Pasteboard/sensitiveCopyExpiry`` and formatted for `locale`,
    /// e.g. "1 minute", so the text cannot drift from the real value.
    nonisolated static func copyFooter(
        for mode: Mode,
        expiry: TimeInterval = Pasteboard.sensitiveCopyExpiry,
        locale: Locale = .current
    ) -> String {
        let duration = Duration.seconds(expiry)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
        switch mode {
        case .password:
            return String(localized: "Copied passwords stay on this iPhone, are not shared through Universal Clipboard, and are removed from the clipboard after \(duration).", locale: locale)
        case .passphrase:
            return String(localized: "Copied passphrases stay on this iPhone, are not shared through Universal Clipboard, and are removed from the clipboard after \(duration).", locale: locale)
        }
    }

    /// The strength label and entropy, e.g. "Strong, 96 bits".
    private var strengthDescription: String {
        let bits = switch mode {
        case .password: PasswordGenerator.entropyBits(for: passwordOptions.wrappedValue)
        case .passphrase: PasswordGenerator.entropyBits(for: passphraseOptions.wrappedValue)
        }
        let strength = String(localized: PasswordStrength(bits: bits).title)
        return String(localized: "\(strength), \(Int(bits.rounded(.down))) bits")
    }

    // MARK: - Options

    private var passwordOptionsSection: some View {
        let options = passwordOptions
        return Section("Options") {
            Stepper(value: options.length, in: PasswordOptions.lengthRange) {
                LabeledContent("Length", value: options.wrappedValue.length, format: .number)
            }
            Slider(
                value: Binding(
                    get: { Double(options.wrappedValue.length) },
                    set: { options.wrappedValue.length = Int($0.rounded()) }
                ),
                in: Double(PasswordOptions.lengthRange.lowerBound)...Double(PasswordOptions.lengthRange.upperBound),
                step: 1
            )
            .accessibilityLabel("Length")
            .accessibilityValue(Text(options.wrappedValue.length, format: .number))

            Toggle("Uppercase (A-Z)", isOn: options.includeUppercase)
            Toggle("Lowercase (a-z)", isOn: options.includeLowercase)
            Toggle("Digits (0-9)", isOn: options.includeDigits)
            Toggle("Symbols (!#$%)", isOn: options.includeSymbols)
            Toggle("Exclude Ambiguous (I l 1 O 0)", isOn: options.excludeAmbiguous)
            Toggle("Require Each Selected Set", isOn: options.requireEachSelectedSet)
        }
    }

    private var passphraseOptionsSection: some View {
        let options = passphraseOptions
        return Section("Options") {
            Stepper(value: options.wordCount, in: PassphraseOptions.wordCountRange) {
                LabeledContent("Words", value: options.wrappedValue.wordCount, format: .number)
            }
            Picker("Separator", selection: options.separator) {
                ForEach(PassphraseSeparator.allCases, id: \.self) { separator in
                    Text(separator.title).tag(separator)
                }
            }
            Toggle("Capitalize Words", isOn: options.capitalize)
            Toggle("Include a Number", isOn: options.includeNumber)
        }
    }

    // MARK: - State

    private var passwordOptions: Binding<PasswordOptions> {
        Binding(
            get: { settings[Self.passwordOptionsKey] },
            set: { settings[Self.passwordOptionsKey] = $0 }
        )
    }

    private var passphraseOptions: Binding<PassphraseOptions> {
        Binding(
            get: { settings[Self.passphraseOptionsKey] },
            set: { settings[Self.passphraseOptionsKey] = $0 }
        )
    }

    /// Generates a new value for the current mode and options with the
    /// system's secure random generator.
    private func regenerate() {
        do {
            let value = switch mode {
            case .password: try PasswordGenerator.password(passwordOptions.wrappedValue)
            case .passphrase: try PasswordGenerator.passphrase(passphraseOptions.wrappedValue)
            }
            generated = .success(value)
        } catch {
            generated = .failure(error)
        }
    }
}

/// Everything that should produce a new value when it changes.
private struct GenerationRequest: Equatable {
    let mode: PasswordGeneratorView.Mode
    let password: PasswordOptions
    let passphrase: PassphraseOptions
}

extension PasswordStrength {
    /// The rating's display name.
    var title: LocalizedStringResource {
        switch self {
        case .weak: "Weak"
        case .fair: "Fair"
        case .strong: "Strong"
        case .veryStrong: "Very Strong"
        }
    }
}

extension PassphraseSeparator {
    /// The separator's name in the picker.
    var title: LocalizedStringResource {
        switch self {
        case .hyphen: "Hyphen (-)"
        case .space: "Space"
        case .period: "Period (.)"
        case .underscore: "Underscore (_)"
        }
    }
}

// MARK: - Previews

/// Settings for previews, backed by a dedicated suite so previews never
/// touch the App Group or the app's real settings.
@MainActor
private func previewSettings() -> ObservableSettings {
    guard let defaults = UserDefaults(suiteName: "penknife.previews.passwordGenerator") else {
        fatalError("The preview defaults suite could not be created.")
    }
    return ObservableSettings(store: SettingsStore(defaults: defaults))
}

#Preview("Password") {
    NavigationStack {
        PasswordGeneratorView(mode: .password)
    }
    .environment(previewSettings())
}

#Preview("Passphrase") {
    NavigationStack {
        PasswordGeneratorView(mode: .passphrase)
    }
    .environment(previewSettings())
}
