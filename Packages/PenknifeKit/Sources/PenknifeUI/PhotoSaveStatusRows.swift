import SwiftUI

/// Form rows for a save to Photos: progress while it runs, then how many
/// files were saved, or why nothing could be.
///
/// Made for the share extension, which cannot open the Settings app: an
/// access problem is shown with its message alone, and the message says
/// where in Settings to change it (``PhotoLibrarySaver/AccessProblem/message``).
public struct PhotoSaveStatusRows: View {
    let saver: PhotoLibrarySaver

    public init(saver: PhotoLibrarySaver) {
        self.saver = saver
    }

    public var body: some View {
        if saver.isSaving {
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text("Saving to Photos", bundle: .module))
        }
        if let summary = saver.summary {
            Label(summary.message, systemImage: summary.failed == 0 ? "checkmark.circle" : "exclamationmark.triangle")
        }
        if let problem = saver.accessProblem {
            Label(problem.message, systemImage: "lock")
        }
    }
}
