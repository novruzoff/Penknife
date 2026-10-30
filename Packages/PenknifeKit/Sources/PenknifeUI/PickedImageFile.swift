import CoreTransferable
import Foundation
import PenknifeCore

/// An image file received from the photo picker.
///
/// The picker hands over a temporary file that is deleted after import,
/// so it is copied into a work directory of its own straight away; the
/// screen's model then copies it into its own work directory and deletes
/// that folder. The image is never loaded into memory. Shared by Photo
/// Privacy and Image Tools.
public struct PickedImageFile: Transferable, Sendable {
    /// The copy, inside a work directory of its own.
    public let url: URL

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let directory = try WorkDirectory.create(in: WorkDirectory.temporaryParent())
            let destination = directory.url.appending(path: received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedImageFile(url: destination)
        }
    }
}
