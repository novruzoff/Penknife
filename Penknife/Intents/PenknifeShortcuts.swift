//
//  PenknifeShortcuts.swift
//  Penknife
//

import AppIntents
import ColorTools
import ImageTools
import LinkCleaner
import NetworkTools
import PasswordGenerator
import PDFTools
import PhotoPrivacy
import QRStudio
import TextTools
import VideoCompressor

/// Gathers the intents declared in Penknife's Swift packages, so their
/// metadata is extracted into the app and they appear in Shortcuts. Each
/// tool target declares its own `AppIntentsPackage`.
struct PenknifeIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [
            LinkCleanerIntentsPackage.self,
            TextToolsIntentsPackage.self,
            PasswordGeneratorIntentsPackage.self,
            QRStudioIntentsPackage.self,
            PhotoPrivacyIntentsPackage.self,
            ImageToolsIntentsPackage.self,
            ColorToolsIntentsPackage.self,
            PDFToolsIntentsPackage.self,
            NetworkToolsIntentsPackage.self,
            VideoCompressorIntentsPackage.self,
        ]
    }
}

/// Ready-made shortcuts for Siri, Spotlight and the Action button. At most
/// ten are allowed; every other intent is still in the Shortcuts app.
struct PenknifeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CleanLinkIntent(), phrases: ["Clean a link with \(.applicationName)", "\(.applicationName) clean link"], shortTitle: "Clean Link", systemImageName: "link")
        AppShortcut(intent: TransformTextIntent(), phrases: ["Transform text with \(.applicationName)", "\(.applicationName) transform text"], shortTitle: "Transform Text", systemImageName: "textformat")
        AppShortcut(intent: GeneratePasswordIntent(), phrases: ["Generate a password with \(.applicationName)", "\(.applicationName) new password"], shortTitle: "Generate Password", systemImageName: "key")
        AppShortcut(intent: CreateQRCodeIntent(), phrases: ["Make a QR code with \(.applicationName)", "\(.applicationName) QR code"], shortTitle: "Create QR Code", systemImageName: "qrcode")
        AppShortcut(intent: RemovePhotoLocationIntent(), phrases: ["Remove photo location with \(.applicationName)", "\(.applicationName) remove location"], shortTitle: "Remove Location", systemImageName: "location.slash")
        AppShortcut(intent: ConvertImageIntent(), phrases: ["Convert an image with \(.applicationName)", "\(.applicationName) resize image"], shortTitle: "Convert Image", systemImageName: "photo.on.rectangle.angled")
        AppShortcut(intent: ConvertColorIntent(), phrases: ["Convert a color with \(.applicationName)", "\(.applicationName) convert color"], shortTitle: "Convert Color", systemImageName: "eyedropper")
        AppShortcut(intent: MergePDFsIntent(), phrases: ["Merge PDFs with \(.applicationName)", "\(.applicationName) merge PDFs"], shortTitle: "Merge PDFs", systemImageName: "doc.on.doc")
        AppShortcut(intent: LookUpDNSIntent(), phrases: ["Look up DNS with \(.applicationName)", "\(.applicationName) DNS lookup"], shortTitle: "Look Up DNS", systemImageName: "network")
        AppShortcut(intent: CompressVideoIntent(), phrases: ["Compress a video with \(.applicationName)", "\(.applicationName) compress video"], shortTitle: "Compress Video", systemImageName: "film.stack")
    }
}
