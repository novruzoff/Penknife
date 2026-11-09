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
                    PenknifeIconBadge(size: 80)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section {
                    step("Use the Share Sheet", "square.and.arrow.up")
                    step("Keep Penknife Close", "star")
                    step("Use Shortcuts", "square.2.layers.3d")
                    step("Finish Big Jobs in the App", "tray")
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

    private func step(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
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
