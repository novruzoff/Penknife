//
//  UITestJobSeed.swift
//  Penknife
//

#if DEBUG

import AVFoundation
import Foundation
import OSLog
import PenknifeCore
import UserNotifications

/// UI-test support, compiled into Debug builds only.
///
/// With the ``argument`` launch argument the app starts with exactly one
/// finished Video Compressor job whose output is a tiny generated `.mov`,
/// so a UI test can save a real video to Photos without going through the
/// share extension. With ``notificationArgument`` as well, the job's
/// "Ready to finish" notification is scheduled a few seconds later, so a
/// test can leave the app and tap it. Without the arguments nothing here
/// runs.
nonisolated enum UITestJobSeed {
    /// The launch argument that asks for the seeded job.
    static let argument = "-seed-finished-video-job"

    /// The launch argument that also schedules the job's notification.
    static let notificationArgument = "-schedule-job-notification"

    /// How long after seeding the notification is delivered.
    static let notificationDelay: TimeInterval = 12

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static var isNotificationRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(notificationArgument)
    }

    /// Asks for notification permission, then schedules the job's
    /// notification with the link a real handoff posts.
    static func scheduleNotification(for jobID: UUID) async throws {
        let center = UNUserNotificationCenter.current()
        _ = try await center.requestAuthorization(options: [.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = "Ready to finish in Penknife"
        content.body = "Tap to finish Video Compressor in the Penknife app."
        content.userInfo = [JobHandoff.linkUserInfoKey: JobLink.url(for: jobID).absoluteString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: notificationDelay, repeats: false)
        try await center.add(UNNotificationRequest(identifier: "ui-test-job-\(jobID.uuidString)", content: content, trigger: trigger))
    }

    /// Replaces every job in `store` with one finished job.
    ///
    /// The job is built and finished in a separate store inside the real
    /// one's folder, then moved into place, so the app's runner never sees
    /// it pending and never runs it.
    @discardableResult
    static func seed(into store: FileJobStore) async throws -> UUID {
        let manager = FileManager.default
        for job in await store.listing().jobs {
            try? await store.delete(job.id)
        }

        // Dot-prefixed, so the real store's listing skips it.
        let scratchRoot = store.root.appending(path: ".ui-test-seed", directoryHint: .isDirectory)
        try? manager.removeItem(at: scratchRoot)
        defer { try? manager.removeItem(at: scratchRoot) }
        let scratch = FileJobStore(root: scratchRoot)

        let movies = scratchRoot.appending(path: "movies", directoryHint: .isDirectory)
        try manager.createDirectory(at: movies, withIntermediateDirectories: true)
        let original = movies.appending(path: "Seed Video.mov")
        try await writeMovie(to: original)

        let job = try await scratch.create(toolID: "videoCompressor", inputs: [JobInputSource(url: original, kind: .movie)])
        let run = try await scratch.makeRunFolder(for: job.id)
        let result = run.appending(path: "Seed Video.mov")
        try manager.copyItem(at: original, to: result)
        let outputs = try await scratch.adoptOutputs([result], for: job.id)
        try manager.removeItem(at: run)
        let finishedAt = Date.now
        try await scratch.update(job.id) { job in
            job.state = .done
            job.progress = 1
            job.outputs = outputs
            job.finishedAt = finishedAt
        }

        // The same volume, so the move is a rename and the job appears
        // finished or not at all.
        try manager.moveItem(
            at: scratchRoot.appending(path: job.id.uuidString, directoryHint: .isDirectory),
            to: store.root.appending(path: job.id.uuidString, directoryHint: .isDirectory)
        )
        return job.id
    }

    /// Writes a one-second, 128 × 128 H.264 movie of ten grey frames.
    private static func writeMovie(to url: URL) async throws {
        let side = 128
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: side,
            AVVideoHeightKey: side,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: side,
            kCVPixelBufferHeightKey as String: side,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<10 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(10))
            }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer
            else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(40 + frame * 20), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
}

extension JobsModel {
    /// Seeds the job for UI tests when the launch argument asks for it.
    func seedForUITestsIfRequested() async {
        guard UITestJobSeed.isRequested, let store else { return }
        do {
            let jobID = try await UITestJobSeed.seed(into: store)
            if UITestJobSeed.isNotificationRequested {
                try await UITestJobSeed.scheduleNotification(for: jobID)
            }
        } catch {
            Logger(subsystem: "com.novruzoff.penknife", category: "UITestJobSeed")
                .error("Seeding the finished video job failed: \(error)")
        }
    }
}

#endif
