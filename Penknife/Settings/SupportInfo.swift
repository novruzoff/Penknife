//
//  SupportInfo.swift
//  Penknife
//

import MessageUI
import SwiftUI
import UIKit

/// Penknife's web addresses and what a support email says about the
/// iPhone: the app's version and build, the iOS version and the iPhone
/// model. Nothing else.
enum SupportInfo {
    static let supportAddress = "support@novruzoff.dev"
    static let subject = "Penknife Support"
    static let privacyPolicyURL = URL(string: "https://novruzoff.dev/penknife/privacy")!
    static let websiteURL = URL(string: "https://novruzoff.dev/penknife")!
    /// The EFF page describing the wordlist and its license.
    static let effDiceURL = URL(string: "https://www.eff.org/dice")!

    /// "1.0 (1)": the version and build from the app's Info.plist.
    static var versionText: String {
        versionText(info: Bundle.main.infoDictionary ?? [:])
    }

    static func versionText(info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The prefilled body: four lines, after two empty ones to write in.
    static func mailBody(version: String, systemVersion: String, model: String) -> String {
        """


        Penknife \(version)
        iOS \(systemVersion)
        \(model)
        """
    }

    /// The body for this iPhone.
    static var currentMailBody: String {
        mailBody(version: versionText, systemVersion: UIDevice.current.systemVersion, model: modelIdentifier)
    }

    /// The model identifier, e.g. "iPhone18,1"; the Simulator reports the
    /// model it simulates.
    static var modelIdentifier: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// A `mailto:` link with the same subject and body, for when Mail isn't
    /// set up.
    static func mailtoURL(body: String = currentMailBody) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportAddress
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }
}

/// A prefilled support email in Mail's compose sheet.
struct SupportMail: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss

    /// Whether Mail can send from this iPhone.
    static var canCompose: Bool { MFMailComposeViewController.canSendMail() }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients([SupportInfo.supportAddress])
        composer.setSubject(SupportInfo.subject)
        composer.setMessageBody(SupportInfo.currentMailBody, isHTML: false)
        return composer
    }

    func updateUIViewController(_ composer: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator { dismiss() }
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: (any Error)?) {
            onFinish()
        }
    }
}

/// Penknife's icon, rounded like an app icon with continuous corners.
///
/// It shows the "PenknifeIcon" image from the asset catalog. Until that
/// image is added, a plain rounded square holds its place. VoiceOver skips
/// it.
struct PenknifeAppIcon: View {
    let size: CGFloat

    var body: some View {
        Group {
            if let icon = UIImage(named: "PenknifeIcon") {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Penknife's icon with "Penknife" under it.
struct PenknifeIconBadge: View {
    let size: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            PenknifeAppIcon(size: size)
            Text("Penknife")
                .font(.headline)
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}
