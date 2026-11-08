//
//  ShareRootView.swift
//  ShareExtension
//

import SwiftUI
import PenknifeCore
import LinkCleaner
import TextTools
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

/// The root of the share sheet: shows the loading state, then the tool
/// that handles the shared items, or a list when several tools can.
struct ShareRootView: View {
    let session: ShareSession
    let onDone: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
                .navigationDestination(for: ToolID.self) { id in
                    if case .ready(let inputs, let tools) = session.state, let tool = tools.first(where: { $0.id == id }) {
                        screen(for: tool, inputs: inputs)
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.state {
        case .loading:
            ProgressView()
        case .unsupported:
            unsupportedView
        case .ready(_, let tools) where tools.isEmpty:
            unsupportedView
        case .failed(let message):
            ContentUnavailableView(
                "Couldn't Load Item",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
        case .ready(let inputs, let tools) where tools.count == 1:
            screen(for: tools[0], inputs: inputs)
        case .ready(_, let tools):
            List(tools) { tool in
                ShareToolRow(tool: tool)
            }
            .navigationTitle("Penknife")
        }
    }

    /// The tool's share screen, or the handoff screen for heavy tools,
    /// whose work does not fit in the share sheet.
    @ViewBuilder
    private func screen(for tool: ToolDescriptor, inputs: [ToolInput]) -> some View {
        if tool.id == VideoCompressorEngine.descriptor.id {
            // Its own screen chooses the options, then hands off.
            VideoCompressorShareView(inputs: inputs, handOff: { options in
                try await session.handOff(tool, inputs: inputs, options: options)
            }, onDone: onDone)
        } else if tool.share?.weight == .heavy {
            JobHandoffView(session: session, tool: tool, inputs: inputs, onDone: onDone)
        } else {
            ShareScreenFactory.screen(for: tool.id, inputs: inputs, workParent: session.workDirectory?.url, handOff: { options in
                try await session.handOff(tool, inputs: inputs, options: options)
            }, onDone: onDone)
        }
    }

    private var unsupportedView: some View {
        ContentUnavailableView(
            "Can't Handle This Item",
            systemImage: "square.and.arrow.up.trianglebadge.exclamationmark",
            description: Text("Penknife can't handle this item yet.")
        )
    }
}

/// A single tool row, styled like the app's tool list: icon and title,
/// with the summary underneath. Tapping it pushes the tool's share screen.
private struct ShareToolRow: View {
    let tool: ToolDescriptor

    var body: some View {
        NavigationLink(value: tool.id) {
            Label {
                VStack(alignment: .leading) {
                    Text(tool.title)
                    Text(tool.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: tool.systemImage)
            }
        }
    }
}

/// Maps a tool ID to the tool's share-sheet screen.
enum ShareScreenFactory {
    /// Returns the share screen for the given tool and inputs, or a
    /// "Tool Unavailable" view when the tool has no share screen or the
    /// inputs do not fit it. Each new tool adds one case here.
    ///
    /// Tools that write files put them inside `workParent`, the share
    /// session's scratch folder, so they are deleted when the share ends.
    /// `handOff` turns the inputs into a job for the app, for work that
    /// turns out too heavy for the share sheet.
    @MainActor
    @ViewBuilder
    static func screen(
        for id: ToolID,
        inputs: [ToolInput],
        workParent: URL?,
        handOff: @escaping (ToolOptions) async throws -> JobHandoff.Outcome,
        onDone: @escaping () -> Void
    ) -> some View {
        switch (id, inputs.first) {
        case (LinkCleanerEngine.descriptor.id, .url(let url)?):
            LinkCleanerShareView(url: url, onDone: onDone)
        case (TextToolsEngine.descriptor.id, .text(let text)?):
            TextToolsShareView(text: text, onDone: onDone)
        case (QRStudioEngine.descriptor.id, let input?):
            QRStudioShareView(input: input, onDone: onDone)
        case (PhotoPrivacyEngine.descriptor.id, .imageFile?):
            PhotoPrivacyShareView(inputs: inputs, workParent: workParent, handOff: handOff, onDone: onDone)
        case (ImageToolsEngine.descriptor.id, .imageFile?):
            ImageToolsShareView(inputs: inputs, workParent: workParent, onDone: onDone)
        case (ColorPickerEngine.descriptor.id, .imageFile?):
            ColorPickerShareView(inputs: inputs, onDone: onDone)
        case (PDFToolsEngine.descriptor.id, .pdfFile?), (PDFToolsEngine.descriptor.id, .imageFile?):
            PDFToolsShareView(inputs: inputs, workParent: workParent, onDone: onDone)
        case (NetworkToolsEngine.descriptor.id, .url?), (NetworkToolsEngine.descriptor.id, .text?):
            NetworkToolsShareView(inputs: inputs, onDone: onDone)
        default:
            ContentUnavailableView(
                "Tool Unavailable",
                systemImage: "wrench.and.screwdriver",
                description: Text("This tool can't be used from the share sheet yet.")
            )
        }
    }
}

// MARK: - Previews

// Previews are Debug-only so preview fixtures never ship.
#if DEBUG

private let sampleURL = URL(string: "https://www.example.com/article?id=42&utm_source=newsletter&fbclid=IwAR0abc")!

private let sampleTools: [ToolDescriptor] = [
    LinkCleanerEngine.descriptor,
    ToolDescriptor(
        id: "qrCode",
        title: "QR Code",
        summary: "Make a QR code for a link.",
        systemImage: "qrcode",
        category: .text,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.url], maxItems: 1, weight: .light),
        hasAppIntent: false
    ),
]

#Preview("Loading") {
    ShareRootView(session: ShareSession(), onDone: {}, onCancel: {})
}

#Preview("One Tool") {
    ShareRootView(
        session: ShareSession(state: .ready(inputs: [.url(sampleURL)], tools: [LinkCleanerEngine.descriptor])),
        onDone: {},
        onCancel: {}
    )
}

#Preview("Several Tools") {
    ShareRootView(
        session: ShareSession(state: .ready(inputs: [.url(sampleURL)], tools: sampleTools)),
        onDone: {},
        onCancel: {}
    )
}

#Preview("Unsupported") {
    ShareRootView(session: ShareSession(state: .unsupported), onDone: {}, onCancel: {})
}

#Preview("Failed") {
    ShareRootView(
        session: ShareSession(state: .failed(message: "The item could not be read.")),
        onDone: {},
        onCancel: {}
    )
}

#endif
