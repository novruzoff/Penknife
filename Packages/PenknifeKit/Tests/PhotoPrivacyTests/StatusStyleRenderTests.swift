import Foundation
import SwiftUI
import Testing
import UIKit
@testable import PenknifeUI

// Renders the three status styles as a Photo Privacy row would show them,
// in light and dark appearance, to docs/screens for a visual check: the
// symbols take the line's font and stay inline, success is a green
// checkmark, a warning a yellow triangle with primary text, an error red.

@MainActor
@Test(arguments: [ColorScheme.light, .dark])
func statusStylesRenderInline(scheme: ColorScheme) throws {
    let row = VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: "IMG_0042.jpg")
        StatusText("Removed: location, camera details and date taken", style: .success)
            .font(.subheadline)
        StatusText("Not kept: depth", style: .warning)
            .font(.subheadline)
        StatusText("Not saved to Photos: no access", style: .error())
            .font(.subheadline)
    }
    .padding(16)
    .frame(width: 370, alignment: .leading)
    .background(Color(uiColor: .secondarySystemGroupedBackground))
    .environment(\.colorScheme, scheme)

    let renderer = ImageRenderer(content: row)
    renderer.scale = 3
    let image = try #require(renderer.uiImage, "The row didn't render")
    #expect(image.size.width > 0)
    let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs/screens", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? image.pngData()?.write(to: folder.appending(path: "status-styles-\(scheme == .dark ? "dark" : "light").png"))
}
