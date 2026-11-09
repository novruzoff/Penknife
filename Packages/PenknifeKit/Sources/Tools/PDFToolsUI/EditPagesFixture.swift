#if DEBUG

import Foundation
import UIKit

/// UI-test support, compiled into Debug builds only: with ``argument``,
/// the PDF operations in the app (Edit Pages, Merge, Compress, PDF to
/// Images) start with a generated three-page PDF, so tests can work on it
/// without the file picker. With
/// ``shareLayoutArgument`` as well, it shows the share sheet's layout
/// (page actions, More and Save in one bottom bar), so the bar can be
/// measured in the app.
enum EditPagesFixture {
    static let argument = "-edit-pages-fixture"
    static let shareLayoutArgument = "-edit-pages-share-layout"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static var showsShareLayout: Bool {
        ProcessInfo.processInfo.arguments.contains(shareLayoutArgument)
    }

    /// Writes the PDF into a new temporary folder and returns it; the
    /// model deletes the folder after copying it.
    static func write() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "EditPagesFixture-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Fixture.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in 1...3 {
                context.beginPage()
                let text = "Page \(page)" as NSString
                text.draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 48)])
            }
        }
        return url
    }
}

#endif
