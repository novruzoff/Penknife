//
//  JobsView.swift
//  Penknife
//

import SwiftUI

/// Lists background jobs handed off from the Share Extension.
/// No jobs exist yet, so it only shows the empty state.
struct JobsView: View {
    var body: some View {
        ContentUnavailableView(
            "No Jobs",
            systemImage: "tray",
            description: Text("Large files you share to Penknife will appear here while they are processed.")
        )
        .navigationTitle("Jobs")
    }
}

#Preview {
    NavigationStack {
        JobsView()
    }
}
