//
//  JobDetailView.swift
//  Penknife
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers
import PenknifeCore
import PenknifeUI

/// One job: its state and files, and what can be done with it. Results
/// are exported from here, because the share extension cannot hand them
/// back to the app it was opened from.
struct JobDetailView: View {
    let jobID: UUID

    @Environment(JobsModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var saver = PhotoLibrarySaver()
    @State private var isShowingExporter = false
    @State private var isConfirmingDelete = false
    @State private var exportMessage: String?

    var body: some View {
        Group {
            if let job = model.job(jobID) {
                content(for: job)
            } else {
                ContentUnavailableView("Job Not Found", systemImage: "tray")
            }
        }
        .navigationTitle("Job")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't Complete the Action", isPresented: Binding {
            model.actionError != nil
        } set: { if !$0 { model.actionError = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    private func content(for job: Job) -> some View {
        let outputs = model.outputURLs(of: job)
        return Form {
            Section {
                LabeledContent("Tool", value: model.toolTitle(for: job))
                // Plain text: a Label as a form row's value is laid out as a
                // row of its own, which left a tall empty area in this row.
                LabeledContent("State", value: job.stateDescription)
                // Only a running job has progress; a waiting one would show
                // an empty bar.
                if job.state == .running {
                    ProgressView(value: job.progress)
                        .accessibilityLabel("Progress")
                        .accessibilityValue(Text(job.progress, format: .percent.precision(.fractionLength(0))))
                }
                LabeledContent("Created") {
                    Text(job.createdAt, format: .dateTime)
                }
                if let error = job.errorSummary {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            Section("Original") {
                ForEach(job.inputs, id: \.name) { file in
                    fileRow(file)
                }
            }

            if job.state == .done {
                Section("Result") {
                    ForEach(job.outputs, id: \.name) { file in
                        fileRow(file)
                    }
                    if job.inputByteSize > 0, job.outputByteSize > 0 {
                        LabeledContent("Change") {
                            Text(sizeChange(from: job.inputByteSize, to: job.outputByteSize))
                        }
                    }
                }
                exportSection(job: job, outputs: outputs)
            }

            // Plain rows; the destructive one last.
            Section {
                if job.state == .running || job.state == .pending {
                    Button("Cancel Job", systemImage: "xmark.circle") {
                        Task { await model.cancel(job) }
                    }
                }
                if job.state == .failed || job.state == .cancelled {
                    Button("Retry", systemImage: "arrow.clockwise") {
                        Task { await model.retry(job) }
                    }
                }
                // Red text only, as destructive rows in Apple's apps.
                Button("Delete Job", role: .destructive) {
                    isConfirmingDelete = true
                }
            }
        }
        // The one primary action, pinned above the tab bar.
        .primaryActionBar(isShareSheet: false) {
            if job.state == .done, !outputs.isEmpty {
                ShareLink(items: outputs) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog("Delete this job and its files?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Job", role: .destructive) {
                Task { await model.delete(job) }
            }
        }
        .saveToFiles(
            ExportedFile.files(outputs, fallbackStem: String(localized: "Penknife File")),
            isPresented: $isShowingExporter,
            onCompletion: { result in
                switch result {
                case .success(let urls):
                    exportMessage = urls.count == 1
                        ? String(localized: "Saved 1 file.")
                        : String(localized: "Saved \(urls.count) files.")
                    // Files saved: a successful export, counted toward the
                    // App Store review request.
                    if !urls.isEmpty { ReviewPrompt.shared.recordSuccessfulExport() }
                case .failure(let error):
                    exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)")
                }
            }
        )
    }

    @ViewBuilder
    private func exportSection(job: Job, outputs: [URL]) -> some View {
        Section {
            // Only photos and videos can go to Photos.
            if !outputs.isEmpty, outputs.allSatisfy(PhotoLibrarySaver.canSave) {
                Button {
                    Task {
                        await saver.save(outputs)
                        // Every output in Photos: a successful export,
                        // counted toward the App Store review request. A
                        // partial save or no access doesn't count.
                        if outputs.allSatisfy({ saver.outcomes[$0] == .saved }) {
                            ReviewPrompt.shared.recordSuccessfulExport()
                        }
                    }
                } label: {
                    Label("Save to Photos", systemImage: "square.and.arrow.down")
                }
                .disabled(saver.isSaving)
            }
            Button {
                isShowingExporter = true
            } label: {
                Label("Save to Files", systemImage: "folder.badge.plus")
            }

            if saver.isSaving {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Saving to Photos")
            }
            if let summary = saver.summary {
                Label(summary.message, systemImage: summary.failed == 0 ? "checkmark.circle" : "exclamationmark.triangle")
            }
            if let problem = saver.accessProblem {
                Label(problem.message, systemImage: "lock")
                Button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }
            if let exportMessage {
                Label(exportMessage, systemImage: "folder")
            }
        }
    }

    /// The standard file row: icon, name, and the size under the name.
    private func fileRow(_ file: Job.File) -> some View {
        FileRow(
            name: file.name,
            detail: Text(verbatim: Int64(file.byteSize).formatted(.byteCount(style: .file))),
            systemImage: Self.symbol(for: file)
        )
        .accessibilityElement(children: .combine)
    }

    /// A symbol for the file's kind.
    private static func symbol(for file: Job.File) -> String {
        guard let type = UTType(file.contentType) else { return "doc" }
        if type.conforms(to: .movie) { return "film" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .text) { return "doc.plaintext" }
        return "doc"
    }

    /// "40% smaller" or "12% larger".
    private func sizeChange(from original: Int, to result: Int) -> String {
        Self.sizeChangeText(from: original, to: result)
    }

    /// "42% smaller", "8% larger", or "Same size" when the size changed by
    /// less than 1%, which would otherwise read "0% smaller".
    static func sizeChangeText(from original: Int, to result: Int) -> String {
        guard original > 0 else { return String(localized: "Same size") }
        let ratio = Double(result) / Double(original)
        if abs(ratio - 1) < 0.01 {
            return String(localized: "Same size")
        }
        if ratio < 1 {
            let percent = (1 - ratio).formatted(.percent.precision(.fractionLength(0)))
            return String(localized: "\(percent) smaller")
        }
        let percent = (ratio - 1).formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "\(percent) larger")
    }
}
