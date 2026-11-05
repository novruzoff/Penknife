import Foundation
import PenknifeCore

/// Errors from PDF Tools, reported per file where a batch has several.
public enum PDFToolsError: Error, Equatable, LocalizedError {
    case unreadableFile(name: String)
    /// The file is not a PDF, or is too damaged to open.
    case notAPDF(name: String)
    /// The PDF is password-protected and no password was given.
    case passwordRequired(name: String)
    case wrongPassword(name: String)
    /// The PDF's owner restricts this change, e.g. page assembly.
    case notPermitted(name: String)
    case noPages(name: String)
    case notAnImage(name: String)
    case couldNotWrite(name: String)
    /// The operation needs inputs of another kind or count.
    case wrongInputs
    case unsupportedOperation(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            String(localized: "\"\(name)\" could not be opened.", bundle: .module)
        case .notAPDF(let name):
            String(localized: "\"\(name)\" is not a PDF Penknife can read, or it is damaged.", bundle: .module)
        case .passwordRequired(let name):
            String(localized: "\"\(name)\" is password-protected. Enter its password to use it.", bundle: .module)
        case .wrongPassword(let name):
            String(localized: "That password doesn't open \"\(name)\".", bundle: .module)
        case .notPermitted(let name):
            String(localized: "The owner of \"\(name)\" doesn't allow changing its pages.", bundle: .module)
        case .noPages(let name):
            String(localized: "\"\(name)\" would have no pages.", bundle: .module)
        case .notAnImage(let name):
            String(localized: "\"\(name)\" is not an image Penknife can read.", bundle: .module)
        case .couldNotWrite(let name):
            String(localized: "\"\(name)\" could not be saved.", bundle: .module)
        case .wrongInputs:
            String(localized: "PDF Tools received files it can't use for this.", bundle: .module)
        case .unsupportedOperation(let name):
            String(localized: "PDF Tools can't do \"\(name)\".", bundle: .module)
        }
    }
}
