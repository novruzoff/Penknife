import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// The job entry point for Video Compressor.
///
/// Its weight is `.heavy`: compressing takes minutes and a lot of memory,
/// so it always runs as a job, from the app and from the share sheet, and
/// the job runner calls ``run(_:options:context:)``.
public struct VideoCompressorEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "videoCompressor",
        title: LocalizedStringResource("Video Compressor", bundle: .module),
        summary: LocalizedStringResource("Make videos smaller, without location data.", bundle: .module),
        systemImage: "film.stack",
        category: .media,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.movie], maxItems: 1, weight: .heavy),
        hasAppIntent: false
    )

    public init() {}

    /// Compresses one `.movieFile` with ``VideoOptions`` read from
    /// `options`, reporting progress, and returns the new movie.
    @concurrent
    public func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        guard inputs.count == 1, case .movieFile(let url)? = inputs.first else { throw VideoCompressorError.wrongInputs }
        let result = try await VideoCompressor.compress(url, options: VideoOptions(options), into: context.workDirectory, progress: context.progress)
        return .file(result.url, contentType: .quickTimeMovie)
    }
}
