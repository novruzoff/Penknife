import SwiftUI

/// The row shown while chosen files arrive and are read: a spinner across
/// the row, named for VoiceOver. Shown from the moment of choosing, before
/// a slow transfer (a photo or video in iCloud) has finished.
public struct LoadingRow: View {
    private let label: LocalizedStringResource

    /// - Parameter label: What VoiceOver reads, e.g. "Reading video".
    public init(_ label: LocalizedStringResource) {
        self.label = label
    }

    public var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text(label))
    }
}
