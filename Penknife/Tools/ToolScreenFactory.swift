//
//  ToolScreenFactory.swift
//  Penknife
//

import SwiftUI
import PenknifeCore
import LinkCleaner
import TextTools
import PasswordGenerator
import QRStudio
import PhotoPrivacy
import ImageTools
import ImageToolsUI

/// Maps a tool ID to the tool's in-app screen.
enum ToolScreenFactory {
    /// Returns the screen for the given tool, or a "Tool Unavailable" view
    /// for IDs that have no screen. Each new tool adds one case here.
    @MainActor
    @ViewBuilder
    static func screen(for id: ToolID) -> some View {
        switch id {
        case LinkCleanerEngine.descriptor.id:
            LinkCleanerView()
        case TextToolsEngine.descriptor.id:
            TextToolsView()
        case PasswordGeneratorEngine.descriptor.id:
            PasswordGeneratorView()
        case QRStudioEngine.descriptor.id:
            QRStudioView()
        case PhotoPrivacyEngine.descriptor.id:
            PhotoPrivacyView()
        case ImageToolsEngine.descriptor.id:
            ImageToolsView()
        default:
            ContentUnavailableView(
                "Tool Unavailable",
                systemImage: "wrench.and.screwdriver",
                description: Text("This tool does not have a screen yet.")
            )
        }
    }
}

// Previews are Debug-only so preview fixtures never ship.
#if DEBUG

#Preview("Link Cleaner") {
    NavigationStack {
        ToolScreenFactory.screen(for: LinkCleanerEngine.descriptor.id)
    }
}

#Preview("Text Tools") {
    NavigationStack {
        ToolScreenFactory.screen(for: TextToolsEngine.descriptor.id)
    }
}

#Preview("Password Generator") {
    NavigationStack {
        ToolScreenFactory.screen(for: PasswordGeneratorEngine.descriptor.id)
    }
    .appDependencies(.preview)
}

#Preview("QR Studio") {
    NavigationStack {
        ToolScreenFactory.screen(for: QRStudioEngine.descriptor.id)
    }
}

#Preview("Photo Privacy") {
    NavigationStack {
        ToolScreenFactory.screen(for: PhotoPrivacyEngine.descriptor.id)
    }
}

#Preview("Image Tools") {
    NavigationStack {
        ToolScreenFactory.screen(for: ImageToolsEngine.descriptor.id)
    }
    .appDependencies(.preview)
}

#Preview("Unknown Tool") {
    NavigationStack {
        ToolScreenFactory.screen(for: "unknown")
    }
}

#endif
