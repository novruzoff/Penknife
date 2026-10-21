import Foundation

/// The outcome of running one ``TextOperation`` for display.
///
/// Unlike ``TextToolsEngine``, which returns plain text for the share and
/// job-handoff paths, a result keeps the typed values so the screens can
/// show statistics as rows and JWT claims as dates. Errors become
/// ``failure(message:)`` instead of being thrown.
public enum TextToolsResult: Sendable, Equatable {
    /// Text statistics.
    case statistics(TextStatistics)

    /// Text produced by a case conversion, JSON, Base64 or URL operation.
    case text(String)

    /// A decoded JWT. Its signature has not been verified.
    case jwt(DecodedJWT)

    /// A lowercase hex digest and the algorithm that produced it.
    case hash(String, algorithm: HashAlgorithm)

    /// The operation failed; `message` is readable and, for JSON, includes
    /// the line and column of the problem.
    case failure(message: String)

    /// Runs `operation` on `text` on the calling thread.
    public static func compute(_ operation: TextOperation, on text: String) -> TextToolsResult {
        do {
            if operation == .statistics {
                return .statistics(TextStatistics.analyze(text))
            }
            if operation == .jwtDecode {
                return .jwt(try JWTDecoder.decode(text))
            }
            if let algorithm = operation.hashAlgorithm {
                return .hash(HashGenerator.hash(text, using: algorithm), algorithm: algorithm)
            }
            return .text(try TextToolsEngine.perform(operation, on: text))
        } catch {
            return .failure(message: error.localizedDescription)
        }
    }

    /// Runs `operation` on `text` off the caller's actor, so large inputs
    /// never block the main thread.
    @concurrent
    public static func computeInBackground(_ operation: TextOperation, on text: String) async -> TextToolsResult {
        compute(operation, on: text)
    }

    /// The plain text to copy for this result, or `nil` for a failure.
    /// Statistics and JWTs use the same summaries as ``TextToolsEngine``.
    public var copyableText: String? {
        switch self {
        case .statistics(let statistics): TextToolsEngine.summary(of: statistics)
        case .text(let text): text
        case .jwt(let token): TextToolsEngine.summary(of: token)
        case .hash(let digest, _): digest
        case .failure: nil
        }
    }
}
