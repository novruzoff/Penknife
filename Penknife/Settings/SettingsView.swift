//
//  SettingsView.swift
//  Penknife
//

import SwiftUI

/// App settings: the guide, privacy, support and about.
///
/// Every link opens in Safari through `openURL`, never in an in-app web
/// view. Contact Support opens a mail draft, or a `mailto:` link when Mail
/// isn't set up.
struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @State private var isShowingGuide = false
    @State private var isComposingMail = false

    var body: some View {
        Form {
            Section {
                Button {
                    isShowingGuide = true
                } label: {
                    Label("How Penknife Works", systemImage: "questionmark.circle")
                }
            }

            Section("Privacy") {
                Text("Penknife collects no data.")
                Link(destination: SupportInfo.privacyPolicyURL) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
            }

            Section("Support") {
                Button {
                    if SupportMail.canCompose {
                        isComposingMail = true
                    } else if let url = SupportInfo.mailtoURL() {
                        openURL(url)
                    }
                } label: {
                    Label("Contact Support", systemImage: "envelope")
                }
                Link(destination: SupportInfo.websiteURL) {
                    Label("Website", systemImage: "safari")
                }
            }

            Section {
                LabeledContent("Version", value: SupportInfo.versionText)
                NavigationLink {
                    AcknowledgmentsView()
                } label: {
                    Label("Acknowledgments", systemImage: "heart")
                }
            } header: {
                Text("About")
            } footer: {
                PenknifeIconBadge(size: 64)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $isShowingGuide) {
            HowPenknifeWorksView()
        }
        .sheet(isPresented: $isComposingMail) {
            SupportMail()
                .ignoresSafeArea()
        }
    }
}

/// Credits for third-party content bundled with Penknife.
struct AcknowledgmentsView: View {
    var body: some View {
        Form {
            Section {
                Link(destination: SupportInfo.effDiceURL) {
                    credit("EFF Large Wordlist", "Passphrase words by the Electronic Frontier Foundation, licensed under CC BY 3.0.")
                }
            }
            Section {
                credit("Color Science", "OKLab by Björn Ottosson; color matrices and gamut mapping from the W3C CSS Color Module Level 4.")
            }
        }
        .navigationTitle("Acknowledgments")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A credit's title and its line. The line is primary text, not
    /// secondary: the secondary gray, or a link's tinted secondary, is
    /// under 4.5:1 at this size.
    private func credit(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color(uiColor: .label))
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
