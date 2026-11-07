//
//  JobHandoffView.swift
//  ShareExtension
//

import SwiftUI
import PenknifeUI
import PenknifeCore

/// Hands heavy work, such as a video, to the Penknife app.
///
/// The share sheet has too little time and memory for it, and cannot send
/// a result back to the app it was opened from, so the files are copied
/// into a job that the app finishes; the result is then in the Jobs tab.
struct JobHandoffView: View {
    let session: ShareSession
    let tool: ToolDescriptor
    let inputs: [ToolInput]
    /// Options the tool's own screen chose, if any.
    var options: ToolOptions = .empty
    let onDone: () -> Void

    private enum Phase: Equatable {
        case ready
        case working
        case handedOff(JobHandoff.Outcome)
        case failed(String)
    }

    @State private var phase: Phase = .ready

    var body: some View {
        Form {
            Section {
                Label {
                    Text(tool.title)
                } icon: {
                    Image(systemName: tool.systemImage)
                }
                .font(.headline)
                ForEach(Array(inputs.enumerated()), id: \.offset) { _, input in
                    if let name = Self.name(of: input) {
                        Text(name)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            } footer: {
                Text("This is too much work for the share sheet. Penknife copies the files and finishes the job in the app, where the result appears in the Jobs tab.")
            }

            Section {
                switch phase {
                case .ready:
                    EmptyView()
                case .working:
                    ProgressView("Copying Files…")
                        .frame(maxWidth: .infinity)
                case .handedOff(.notificationPosted):
                    Label("Ready to finish in Penknife", systemImage: "checkmark.circle")
                    Text("Tap the notification, or open Penknife, to finish. The job waits in the Jobs tab.")
                        .foregroundStyle(.secondary)
                case .handedOff(.openAppToFinish):
                    Label("Open Penknife to finish", systemImage: "arrow.up.forward.app")
                    Text("Notifications are off for Penknife, so open the app yourself. The job waits in the Jobs tab.")
                        .foregroundStyle(.secondary)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                    Button("Try Again", systemImage: "arrow.clockwise") {
                        Task { await handOff() }
                    }
                }
            }
        }
        .navigationTitle(Text(tool.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            if case .handedOff = phase {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, as in the other share screens.
            if phase == .ready {
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        Task { await handOff() }
                    } label: {
                        Label("Finish in Penknife", systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }

    private func handOff() async {
        phase = .working
        do {
            phase = .handedOff(try await session.handOff(tool, inputs: inputs, options: options))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The shared file's name, or `nil` for text and links.
    private static func name(of input: ToolInput) -> String? {
        switch input {
        case .imageFile(let url), .pdfFile(let url), .movieFile(let url): url.lastPathComponent
        case .text, .url: nil
        }
    }
}
