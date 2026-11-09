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
    static let passwordOptionsKey = PasswordGeneratorSettings.passwordOptionsKey

    /// The saved passphrase options.
    static let passphraseOptionsKey = PasswordGeneratorSettings.passphraseOptionsKey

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
                Picker(LocalizedStringResource("Mode", bundle: .module), selection: $mode) {
                    Text("Password", bundle: .module).tag(Mode.password)
                    Text("Passphrase", bundle: .module).tag(Mode.passphrase)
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
        // Saves the restored character sets, if loading had to restore them.
        .onAppear {
            let stored = settings[Self.passwordOptionsKey]
            let loaded = PasswordGeneratorSettings.loaded(stored)
            if loaded != stored { settings[Self.passwordOptionsKey] = loaded }
        }
    }

    // MARK: - Result

    @ViewBuilder
    private var resultSection: some View {
        switch generated {
        case .success(let value):
            Section {
                // Not selectable, so long-press Copy and text selection
                // cannot put the value on the clipboard: the only way to
                // copy it is the sensitive, local-only, expiring copy icon
                // at the end of its row. VoiceOver still reads it through
                // the label and value.
                CopyableRow(CopyButton(
                    sensitiveText: value,
                    accessibilityLabel: mode == .password ? "Copy password" : "Copy passphrase"
                )) {
                    Text(verbatim: value)
                        .font(.title2.monospaced())
                        .textSelection(.disabled)
                        .accessibilityLabel(mode == .password ? "Generated password" : "Generated passphrase")
                        .accessibilityValue(Text(verbatim: value))
                }

                LabeledContent(LocalizedStringResource("Strength", bundle: .module)) {
                    Text(strengthDescription)
                }

                Button {
                    regenerate()
                } label: {
                    Label(LocalizedStringResource("Regenerate", bundle: .module), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .accessibilityLabel(mode == .password ? "Generate a new password" : "Generate a new passphrase")
            } footer: {
                // Describes CopyButton(sensitiveText:), which copies with
                // Pasteboard.copySensitive and its default expiry.
                Text(Self.copyFooter())
            }

        case .failure(let error):
            Section {
                Label {
                    Text(verbatim: error.localizedDescription)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .foregroundStyle(.red)
            }

        case nil:
            EmptyView()
        }
    }

    /// When a copied value leaves the clipboard, with the expiry read from
    /// ``Pasteboard/sensitiveCopyExpiry`` and formatted for `locale`,
    /// e.g. "1 minute", so the text cannot drift from the real value.
    nonisolated static func copyFooter(
        expiry: TimeInterval = Pasteboard.sensitiveCopyExpiry,
        locale: Locale = .current
    ) -> String {
        let duration = Duration.seconds(expiry)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
        return String(localized: "Removed from the clipboard after \(duration).", bundle: .module, locale: locale)
    }

    /// The strength label and entropy, e.g. "Strong, 96 bits".
    private var strengthDescription: String {
        let bits = switch mode {
        case .password: PasswordGenerator.entropyBits(for: passwordOptions.wrappedValue)
        case .passphrase: PasswordGenerator.entropyBits(for: passphraseOptions.wrappedValue)
        }
        let strength = String(localized: PasswordStrength(bits: bits).title)
        return String(localized: "\(strength), \(Int(bits.rounded(.down))) bits", bundle: .module)
    }

    // MARK: - Options

    private var passwordOptionsSection: some View {
        let options = passwordOptions
        return Section(LocalizedStringResource("Options", bundle: .module)) {
            Stepper(value: options.length, in: PasswordOptions.lengthRange) {
                LabeledContent(LocalizedStringResource("Length", bundle: .module), value: options.wrappedValue.length, format: .number)
            }
            Slider(
                value: Binding(
                    get: { Double(options.wrappedValue.length) },
                    set: { options.wrappedValue.length = Int($0.rounded()) }
                ),
                in: Double(PasswordOptions.lengthRange.lowerBound)...Double(PasswordOptions.lengthRange.upperBound),
                step: 1
            )
            .accessibilityLabel(LocalizedStringResource("Length", bundle: .module))
            .accessibilityValue(Text(options.wrappedValue.length, format: .number))

            // The last character set that is on can't be turned off, so
            // there is always something to generate from.
            let setsOn = [
                options.wrappedValue.includeUppercase,
                options.wrappedValue.includeLowercase,
                options.wrappedValue.includeDigits,
                options.wrappedValue.includeSymbols,
            ].filter { $0 }.count
            Toggle(LocalizedStringResource("Uppercase (A-Z)", bundle: .module), isOn: options.includeUppercase)
                .disabled(setsOn == 1 && options.wrappedValue.includeUppercase)
            Toggle(LocalizedStringResource("Lowercase (a-z)", bundle: .module), isOn: options.includeLowercase)
                .disabled(setsOn == 1 && options.wrappedValue.includeLowercase)
            Toggle(LocalizedStringResource("Digits (0-9)", bundle: .module), isOn: options.includeDigits)
                .disabled(setsOn == 1 && options.wrappedValue.includeDigits)
            Toggle(LocalizedStringResource("Symbols (!#$%)", bundle: .module), isOn: options.includeSymbols)
                .disabled(setsOn == 1 && options.wrappedValue.includeSymbols)
            Toggle(LocalizedStringResource("Exclude Ambiguous (I l 1 O 0)", bundle: .module), isOn: options.excludeAmbiguous)
            Toggle(LocalizedStringResource("Require Each Selected Set", bundle: .module), isOn: options.requireEachSelectedSet)
        }
    }

    private var passphraseOptionsSection: some View {
        let options = passphraseOptions
        return Section(LocalizedStringResource("Options", bundle: .module)) {
            Stepper(value: options.wordCount, in: PassphraseOptions.wordCountRange) {
                LabeledContent(LocalizedStringResource("Words", bundle: .module), value: options.wrappedValue.wordCount, format: .number)
            }
            Picker(LocalizedStringResource("Separator", bundle: .module), selection: options.separator) {
                ForEach(PassphraseSeparator.allCases, id: \.self) { separator in
                    Text(separator.title).tag(separator)
                }
            }
            Toggle(LocalizedStringResource("Capitalize Words", bundle: .module), isOn: options.capitalize)
            Toggle(LocalizedStringResource("Include a Number", bundle: .module), isOn: options.includeNumber)
        }
    }

    // MARK: - State

    private var passwordOptions: Binding<PasswordOptions> {
        Binding(
            get: { PasswordGeneratorSettings.loaded(settings[Self.passwordOptionsKey]) },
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
        case .weak: LocalizedStringResource("Weak", bundle: .module)
        case .fair: LocalizedStringResource("Fair", bundle: .module)
        case .strong: LocalizedStringResource("Strong", bundle: .module)
        case .veryStrong: LocalizedStringResource("Very Strong", bundle: .module)
        }
    }
}

extension PassphraseSeparator {
    /// The separator's name in the picker.
    var title: LocalizedStringResource {
        switch self {
        case .hyphen: LocalizedStringResource("Hyphen (-)", bundle: .module)
        case .space: LocalizedStringResource("Space", bundle: .module)
        case .period: LocalizedStringResource("Period (.)", bundle: .module)
        case .underscore: LocalizedStringResource("Underscore (_)", bundle: .module)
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
