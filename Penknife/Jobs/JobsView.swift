//
//  JobsView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// Lists the jobs handed off from the share extension: what each is, its
/// state and progress, and its size. Tapping one opens its details.
struct JobsView: View {
    @Environment(JobsModel.self) private var model

    /// The sidebar's selection on regular width; `nil` in a stack, where
    /// rows push the job instead.
    var selection: Binding<UUID?>? = nil

    var body: some View {
        Group {
            if let problem = model.storeProblem {
                ContentUnavailableView(
                    "Jobs Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(problem)
                )
            } else if model.listing.jobs.isEmpty && model.listing.unreadable.isEmpty {
                ContentUnavailableView(
                    "No Jobs",
                    systemImage: "tray",
                    description: Text("Videos and large files you share to Penknife are finished here. Their results stay for 7 days.")
                )
            } else {
                list
            }
        }
        .navigationTitle("Jobs")
        .refreshable { await model.refresh() }
    }

    private var list: some View {
        List(selection: selection) {
            Section {
                ForEach(model.listing.jobs) { job in
                    NavigationLink(value: job.id) {
                        JobRow(job: job, toolTitle: model.toolTitle(for: job), toolSymbol: model.toolSymbol(for: job))
                    }
                }
            } footer: {
                Text("Finished jobs are deleted after 7 days.")
            }

            if !model.listing.unreadable.isEmpty {
                Section {
                    ForEach(model.listing.unreadable) { item in
                        Label {
                            VStack(alignment: .leading) {
                                Text("Unreadable Job")
                                Text(item.reason)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Task { await model.deleteUnreadable(item) }
                            }
                        }
                        .accessibilityAction(named: "Delete") {
                            Task { await model.deleteUnreadable(item) }
                        }
                    }
                } footer: {
                    Text("These jobs could not be read and can only be deleted.")
                }
            }
        }
    }
}

/// One job as a standard list row: the tool's symbol, the file's name,
/// "Video Compressor · 394 kB · 2 days ago" under it, and the state at the
/// trailing end. VoiceOver reads it as one element that includes the state.
struct JobRow: View {
    let job: Job
    let toolTitle: String
    let toolSymbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: toolSymbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(toolTitle) · \(size) · \(Text(job.createdAt, format: .relative(presentation: .named)))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            JobStatusSymbol(job: job)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    /// The first file's name, or the tool when a job has no named file.
    private var title: String {
        job.inputs.first?.name ?? toolTitle
    }

    private var size: String {
        Int64(job.displayByteSize).formatted(.byteCount(style: .file))
    }

    /// "Seed Video.mov, Video Compressor, 2 kB, 4 hours ago, Done".
    private var accessibilityText: String {
        [title, toolTitle, size, job.createdAt.formatted(.relative(presentation: .named)), job.stateDescription]
            .joined(separator: ", ")
    }
}

/// The job's state as one symbol: a small ring that fills while it runs,
/// otherwise done, waiting, failed or cancelled. Hidden from VoiceOver,
/// which reads the state in the row's label.
struct JobStatusSymbol: View {
    let job: Job

    var body: some View {
        Group {
            switch job.state {
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .running:
                ZStack {
                    Circle()
                        .stroke(.quaternary, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: job.progress)
                        .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
            case .pending:
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            case .cancelled:
                Image(systemName: "xmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.title3)
        .accessibilityHidden(true)
    }
}

/// The job's state as a short label with an icon.
struct JobStateLabel: View {
    let job: Job

    var body: some View {
        switch job.state {
        case .pending:
            Label("Waiting", systemImage: "clock")
        case .running:
            Label {
                Text("Working, \(Text(job.progress, format: .percent.precision(.fractionLength(0))))")
            } icon: {
                Image(systemName: "gearshape.2")
            }
        case .done:
            Label("Done", systemImage: "checkmark.circle")
        case .failed:
            Label("Failed", systemImage: "exclamationmark.triangle")
        case .cancelled:
            Label("Cancelled", systemImage: "xmark.circle")
        }
    }
}

extension Job {
    /// The outputs' size once done; otherwise the inputs'.
    var displayByteSize: Int {
        state == .done ? outputByteSize : inputByteSize
    }

    /// The state in words, as ``JobStateLabel`` shows it.
    var stateDescription: String {
        switch state {
        case .pending: String(localized: "Waiting")
        case .running: String(localized: "Working, \(progress.formatted(.percent.precision(.fractionLength(0))))")
        case .done: String(localized: "Done")
        case .failed: String(localized: "Failed")
        case .cancelled: String(localized: "Cancelled")
        }
    }
}

#if DEBUG

#Preview {
    NavigationStack {
        JobsView()
    }
    .environment(JobsModel(store: nil, registry: .empty))
}

#endif
