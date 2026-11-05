//
//  SettingsView.swift
//  Penknife
//

import SwiftUI

/// App settings: how Penknife works, privacy, version information and
/// acknowledgments.
struct SettingsView: View {
    @State private var isShowingGuide = false

    var body: some View {
        Form {
            Section {
                Button {
                    isShowingGuide = true
                } label: {
                    Label("How Penknife Works", systemImage: "questionmark.circle")
                }
            }

            // States Penknife's on-device, no-collection privacy model.
            Section {
                Text("Penknife collects no data.")
                    .font(.headline)
                Label("Photos, videos, PDFs and text you use are processed on this iPhone and never uploaded.", systemImage: "iphone")
                Label("Settings, saved colors and jobs are stored on this iPhone, shared only with Penknife's share sheet extension.", systemImage: "internaldrive")
                Label("There are no accounts, analytics, ads or tracking.", systemImage: "hand.raised")
                Label("Network Tools contacts only the host you type, and only when you tap Run.", systemImage: "network")
            } header: {
                Text("Privacy")
            }

            // Version and build numbers from the app's Info.plist.
            Section("About") {
                LabeledContent("Version", value: Self.bundleString("CFBundleShortVersionString"))
                LabeledContent("Build", value: Self.bundleString("CFBundleVersion"))
                Text("Penknife is free, with no in-app purchases.")
                    .foregroundStyle(.secondary)
            }

            // Credits for third-party content bundled with Penknife.
            Section {
                Link(destination: Self.effDiceURL) {
                    VStack(alignment: .leading) {
                        Text("EFF Large Wordlist")
                        Text("Passphrase words by the Electronic Frontier Foundation, licensed under CC BY 3.0.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Color Science")
                    Text("OKLab by Björn Ottosson; color matrices and gamut mapping from the W3C CSS Color Module Level 4.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } header: {
                Text("Acknowledgments")
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $isShowingGuide) {
            HowPenknifeWorksView()
        }
    }

    /// The EFF page describing the wordlist and its license.
    private static let effDiceURL = URL(string: "https://www.eff.org/dice")!

    /// Reads a string from the main bundle's Info.plist, or a placeholder
    /// when the key is missing.
    private static func bundleString(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? String(localized: "Unknown")
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
