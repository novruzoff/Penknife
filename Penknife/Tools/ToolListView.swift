//
//  ToolListView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// The main tool list, with one section per category that has tools.
/// While a search is typed it shows the matching tools as one flat list
/// instead (see ``ToolSearch``); clearing the search brings the sections
/// back.
struct ToolListView: View {
    @Environment(\.toolRegistry) private var registry

    /// The search field's text; blank shows the category sections.
    var query: String = ""

    /// The sidebar's selection on regular width; `nil` in a stack, where
    /// rows push the tool instead.
    var selection: Binding<ToolID?>? = nil

    private var isSearching: Bool { !ToolSearch.words(in: query).isEmpty }

    /// The list is the split view's sidebar, which has room for each tool's
    /// summary; the iPhone list shows titles only.
    private var isSidebar: Bool { selection != nil }

    /// The tools matching the search, in registry order.
    private var results: [ToolDescriptor] {
        ToolSearch.results(in: registry.all, matching: query, categoryTitle: { String(localized: $0.title) })
    }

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
                ContentUnavailableView("No Tools Yet", systemImage: "wrench.and.screwdriver")
            } else if isSearching {
                let found = results
                if found.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List(found, selection: selection) { tool in
                        ToolRow(tool: tool, showsSummary: isSidebar)
                    }
                }
            } else {
                List(selection: selection) {
                    ForEach(sections, id: \.category) { section in
                        Section {
                            ForEach(section.tools) { tool in
                                ToolRow(tool: tool, showsSummary: isSidebar)
                            }
                        } header: {
                            Text(section.category.title)
                        }
                    }
                }
            }
        }
        .navigationTitle("Penknife")
    }
}

/// A single tool row: icon and title, with the tool's summary under the
/// title in the sidebar. Tapping it pushes the tool's screen by ID in a
/// stack, or selects it in a split view's sidebar.
struct ToolRow: View {
    let tool: ToolDescriptor
    /// Shows the summary as a second line; only the sidebar sets it.
    var showsSummary = false

    var body: some View {
        NavigationLink(value: tool.id) {
            Label {
                if showsSummary {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tool.title)
                        Text(tool.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(tool.title)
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
        navigationDestination(for: ToolID.self) { id in
            ToolScreenFactory.screen(for: id)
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

// Previews are Debug-only so preview fixtures never ship.
#if DEBUG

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

#endif
