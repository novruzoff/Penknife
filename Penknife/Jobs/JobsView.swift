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
                        JobRow(job: job, toolTitle: model.toolTitle(for: job))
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

/// One job: the tool, its state with progress, and its size.
struct JobRow: View {
    let job: Job
    let toolTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(toolTitle)
                    .font(.headline)
                Spacer()
                Text(job.createdAt, format: .relative(presentation: .named))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let name = job.inputs.first?.name {
                Text(name)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if job.state == .running {
                ProgressView(value: job.progress)
                    .accessibilityLabel("Progress")
                    .accessibilityValue(Text(job.progress, format: .percent.precision(.fractionLength(0))))
            }
            HStack {
                JobStateLabel(job: job)
                Spacer()
                Text(Int64(job.displayByteSize), format: .byteCount(style: .file))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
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
}

#if DEBUG

#Preview {
    NavigationStack {
        JobsView()
    }
    .environment(JobsModel(store: nil, registry: .empty))
}

#endif
