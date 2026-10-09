//
//  ToolListView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// The main tool list, with one section per category that has tools.
struct ToolListView: View {
    @Environment(\.toolRegistry) private var registry

    /// Categories in `ToolCategory.allCases` order, each paired with its
    /// tools; categories without tools are left out.
    private var sections: [(category: ToolCategory, tools: [ToolDescriptor])] {
        let tools = registry.all
        return ToolCategory.allCases.compactMap { category in
            let matching = tools.filter { $0.category == category }
            return matching.isEmpty ? nil : (category, matching)
        }
    }

    var body: some View {
        Group {
            if registry.all.isEmpty {
                // Shown until the first tool is registered.
                ContentUnavailableView(
                    "No Tools Yet",
                    systemImage: "wrench.and.screwdriver",
                    description: Text("Tools will appear here as they are added to Penknife.")
                )
            } else {
                List {
                    ForEach(sections, id: \.category) { section in
                        Section {
                            ForEach(section.tools) { tool in
                                ToolRow(tool: tool)
                            }
                        } header: {
                            Text(section.category.title)
                        }
                    }
                }
            }
        }
        .navigationTitle("Penknife")
        .toolDestination()
    }
}

/// A single tool row: icon and title, with the summary underneath.
/// Tapping it pushes the tool's screen by ID.
struct ToolRow: View {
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

extension View {
    /// Registers the destination for tool rows pushed by `ToolID`.
    func toolDestination() -> some View {
        navigationDestination(for: ToolID.self) { _ in
            // Placeholder: the real tool screen factory arrives with the
            // first tool and will build the screen from the tool's ID.
            ContentUnavailableView(
                "Tool Unavailable",
                systemImage: "wrench.and.screwdriver",
                description: Text("This tool does not have a screen yet.")
            )
        }
    }
}

extension ToolCategory {
    /// The section header shown for this category.
    var title: LocalizedStringResource {
        switch self {
        case .privacy: "Privacy"
        case .text: "Text"
        case .developer: "Developer"
        case .media: "Media"
        case .documents: "Documents"
        case .network: "Network"
        }
    }
}

#Preview("Empty") {
    NavigationStack {
        ToolListView()
    }
    .appDependencies(.preview)
}

#Preview("Sample Tools") {
    NavigationStack {
        ToolListView()
    }
    .appDependencies(.previewWithSampleTools)
}
