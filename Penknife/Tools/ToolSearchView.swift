//
//  ToolSearchView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// Searches every registered tool by title and summary.
struct ToolSearchView: View {
    @Environment(\.toolRegistry) private var registry

    /// The text typed into the search field, kept by the tab's navigation
    /// so a width change does not clear it.
    @Binding var query: String

    /// The sidebar's selection on regular width; `nil` in a stack.
    var selection: Binding<ToolID?>? = nil

    /// All tools when the query is blank; otherwise the tools whose title
    /// or summary contains it, ignoring case and diacritics.
    private var results: [ToolDescriptor] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return registry.all }
        return registry.all.filter { tool in
            String(localized: tool.title).localizedStandardContains(trimmed)
                || String(localized: tool.summary).localizedStandardContains(trimmed)
        }
    }

    var body: some View {
        Group {
            if results.isEmpty {
                // Empty registry or no matches; include the query when there is one.
                if query.isEmpty {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                List(results, selection: selection) { tool in
                    ToolRow(tool: tool)
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Search Tools")
    }
}

// Previews are Debug-only so preview fixtures never ship.
#if DEBUG

#Preview("Empty") {
    NavigationStack {
        ToolSearchView(query: .constant(""))
    }
    .appDependencies(.preview)
}

#Preview("Sample Tools") {
    NavigationStack {
        ToolSearchView(query: .constant(""))
    }
    .appDependencies(.previewWithSampleTools)
}

#endif
