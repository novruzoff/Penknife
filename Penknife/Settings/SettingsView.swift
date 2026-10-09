//
//  SettingsView.swift
//  Penknife
//

import SwiftUI

/// App settings: the privacy statement and version information.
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
        }
        .navigationTitle("Settings")
    }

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
