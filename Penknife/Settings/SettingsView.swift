//
//  SettingsView.swift
//  Penknife
//

import SwiftUI

/// App settings: the privacy statement, version information and
/// acknowledgments.
struct SettingsView: View {
    var body: some View {
        Form {
            // States Penknife's on-device, no-collection privacy model.
            Section("Privacy") {
                Text("Penknife processes everything on your device and collects no data.")
            }

            // Version and build numbers from the app's Info.plist.
            Section("About") {
                LabeledContent("Version", value: Self.bundleString("CFBundleShortVersionString"))
                LabeledContent("Build", value: Self.bundleString("CFBundleVersion"))
            }

            // Credits for third-party content bundled with Penknife.
            Section("Acknowledgments") {
                Link(destination: Self.effDiceURL) {
                    VStack(alignment: .leading) {
                        Text("EFF Large Wordlist")
                        Text("Passphrase words by the Electronic Frontier Foundation, licensed under CC BY 3.0.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Settings")
    }

    /// The EFF page describing the wordlist and its license.
    private static let effDiceURL = URL(string: "https://www.eff.org/dice")!

    /// Reads a string from the main bundle's Info.plist, or a placeholder
    /// when the key is missing.
    private static func bundleString(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Unknown"
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
