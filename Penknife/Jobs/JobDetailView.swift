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

            Section {
                FormActionRow {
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
                    Button("Delete Job", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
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
        .fileExporter(
            isPresented: $isShowingExporter,
            items: outputs.map(ExportedFile.init),
            onCompletion: { result in
                switch result {
                case .success(let urls):
                    exportMessage = urls.count == 1
                        ? String(localized: "Saved 1 file.")
                        : String(localized: "Saved \(urls.count) files.")
                case .failure(let error):
                    exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)")
                }
            }
        )
    }

    @ViewBuilder
    private func exportSection(job: Job, outputs: [URL]) -> some View {
        Section {
            FormActionRow {
                Button {
                    isShowingExporter = true
                } label: {
                    Label("Save to Files", systemImage: "folder.badge.plus")
                }

                // Only photos and videos can go to Photos.
                if !outputs.isEmpty, outputs.allSatisfy(PhotoLibrarySaver.canSave) {
                    Button {
                        Task { await saver.save(outputs) }
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    .disabled(saver.isSaving)
                }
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
                .buttonStyle(.glass)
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
        let ratio = Double(result) / Double(original)
        if ratio <= 1 {
            let percent = (1 - ratio).formatted(.percent.precision(.fractionLength(0)))
            return String(localized: "\(percent) smaller")
        }
        let percent = (ratio - 1).formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "\(percent) larger")
    }
}
