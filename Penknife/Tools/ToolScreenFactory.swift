//
//  ToolScreenFactory.swift
//  Penknife
//

import SwiftUI
import PenknifeCore
import PenknifeUI
import LinkCleaner
import TextTools
import PasswordGenerator
import QRStudio
import PhotoPrivacy
import ImageTools
import ImageToolsUI
import ColorTools
import ColorToolsUI
import PDFTools
import PDFToolsUI
import NetworkTools
import NetworkToolsUI
import VideoCompressor
import VideoCompressorUI

/// Maps a tool ID to the tool's in-app screen.
enum ToolScreenFactory {
    /// Returns the screen for the given tool, or a "Tool Unavailable" view
    /// for IDs that have no screen. Each new tool adds one case here.
    @MainActor
    static func screen(for id: ToolID) -> some View {
        // Tool screens are tasks: when bars are short of room (the side
        // bars of an iPhone Duo's outer display), compress the tab bar
        // rather than the tool's own toolbar.
        toolScreen(for: id)
            .prefersToolbarItemsOverTabBar()
    }

    @MainActor
    @ViewBuilder
    private static func toolScreen(for id: ToolID) -> some View {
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
        case ColorPickerEngine.descriptor.id:
            ColorPickerView()
        case PDFToolsEngine.descriptor.id:
            PDFToolsView()
        case NetworkToolsEngine.descriptor.id:
            NetworkToolsView()
        case VideoCompressorEngine.descriptor.id:
            VideoCompressorView()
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

#Preview("Color Picker") {
    NavigationStack {
        ToolScreenFactory.screen(for: ColorPickerEngine.descriptor.id)
    }
    .appDependencies(.preview)
}

#Preview("PDF Tools") {
    NavigationStack {
        ToolScreenFactory.screen(for: PDFToolsEngine.descriptor.id)
    }
}

#Preview("Network Tools") {
    NavigationStack {
        ToolScreenFactory.screen(for: NetworkToolsEngine.descriptor.id)
    }
}

#Preview("Video Compressor") {
    NavigationStack {
        ToolScreenFactory.screen(for: VideoCompressorEngine.descriptor.id)
    }
    .appDependencies(.preview)
}

#Preview("Unknown Tool") {
    NavigationStack {
        ToolScreenFactory.screen(for: "unknown")
    }
}

#endif
