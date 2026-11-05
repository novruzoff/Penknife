//
//  HowPenknifeWorksView.swift
//  Penknife
//

import SwiftUI
import PenknifeUI
import PenknifeCore

/// A short guide: the share sheet, share-sheet favourites, Shortcuts and
/// the Jobs tab. Shown once at first launch, and from Settings.
struct HowPenknifeWorksView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    step(
                        "Use the Share Sheet",
                        "In Safari, Photos, Files and most apps, tap Share, then Penknife. It offers the tools that fit what you shared.",
                        "square.and.arrow.up"
                    )
                    step(
                        "Keep Penknife Close",
                        "In the share sheet, scroll the row of apps to the end, tap More, then Edit, and add Penknife to Favourites so it is always near the front.",
                        "star"
                    )
                    step(
                        "Use Shortcuts",
                        "Penknife's tools are actions in the Shortcuts app, and work with Siri and the Action button. Search for Penknife in Shortcuts.",
                        "square.2.layers.3d"
                    )
                    step(
                        "Finish Big Jobs in the App",
                        "Videos and large PDFs are too much for the share sheet, so Penknife finishes them in the Jobs tab. A notification tells you when to open it.",
                        "tray"
                    )
                } footer: {
                    Text("Everything happens on this iPhone. Penknife collects no data.")
                }
            }
            .navigationTitle("How Penknife Works")
            .toolbar(overflowing: .last) {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func step(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ icon: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon)
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 4)
    }
}

/// Whether the guide has been shown once.
enum IntroSettings {
    static let hasSeenKey = SettingKey<Bool>("penknife.app.hasSeenIntro", default: false)
}

#if DEBUG

#Preview {
    HowPenknifeWorksView()
}

#endif
