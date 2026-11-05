import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Any file offered to Save to Files, keeping its name and extension. Used
/// where outputs can be of several types, such as the Jobs tab.
public struct ExportedFile: Transferable, Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { file in
            SentTransferredFile(file.url)
        }
    }
}
