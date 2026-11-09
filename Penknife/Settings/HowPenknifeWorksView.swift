//
//  HowPenknifeWorksView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// A short guide in the style of Apple's What's New sheets: the icon, a
/// title, one row per feature, and Continue pinned to the bottom. Shown
/// once at first launch, and from Settings.
///
/// The rows are plain views, not a list: nothing in them is tappable. The
/// content scrolls when it doesn't fit, and its width is capped so lines
/// don't stretch across a wide window.
struct HowPenknifeWorksView: View {
    @Environment(\.dismiss) private var dismiss

    /// The widest the content gets, so lines stay readable on regular width.
    private static let maxContentWidth: CGFloat = 520

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PenknifeAppIcon(size: 80)
                    .frame(maxWidth: .infinity)

                Text("How Penknife Works")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 20) {
                    FeatureRow(
                        "Use the Share Sheet",
                        "In Safari, Photos, Files and other apps, tap Share, then Penknife. It offers the tools that fit what you shared.",
                        systemImage: "square.and.arrow.up.fill"
                    )
                    FeatureRow(
                        "Keep Penknife Close",
                        "In the share sheet, tap More at the end of the app row, then Edit, and add Penknife to Favorites.",
                        systemImage: "star.fill"
                    )
                    FeatureRow(
                        "Use Shortcuts",
                        "Penknife's tools are actions in Shortcuts. Run them with Siri, Spotlight or the Action button.",
                        systemImage: "square.2.layers.3d.fill"
                    )
                    FeatureRow(
                        "Finish Big Jobs in the App",
                        "Large videos and PDFs continue in the Jobs tab instead of the share sheet. A notification tells you when they're done.",
                        systemImage: "tray.fill"
                    )
                    FeatureRow(
                        "Private by Design",
                        "Everything runs on your iPhone. Penknife collects no data.",
                        systemImage: "hand.raised.fill"
                    )
                }
            }
            .frame(maxWidth: Self.maxContentWidth, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .safeAreaBar(edge: .bottom) {
            Button {
                dismiss()
            } label: {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityIdentifier("guide.continue")
            .frame(maxWidth: Self.maxContentWidth)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
    }
}

/// One feature: a large filled symbol in the accent color in a fixed-width
/// column, then a bold title with a short description under it. At
/// accessibility text sizes the symbol sits above the text, so the text
/// keeps the full width.
private struct FeatureRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let systemImage: String

    /// The symbol column grows with the text size, so titles stay aligned.
    @ScaledMetric(relativeTo: .title) private var iconWidth: CGFloat = 44

    init(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, systemImage: String) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.tint)
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Whether the guide has been shown once.
enum IntroSettings {
    static let hasSeenKey = SettingKey<Bool>("penknife.app.hasSeenIntro", default: false)

    #if DEBUG
    /// UI-test support: with this launch argument the guide shows at launch
    /// as it does on first launch, whatever was stored.
    static let resetArgument = "-reset-intro"

    static var isResetRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(resetArgument)
    }
    #endif
}

#if DEBUG

#Preview {
    Text(verbatim: "")
        .sheet(isPresented: .constant(true)) {
            HowPenknifeWorksView()
        }
}

#endif
