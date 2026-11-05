@preconcurrency import AVFoundation
import Foundation
import Testing

/// Writes short test movies in code: noisy frames (so they compress
/// poorly at a high bit rate, like real footage), an optional sine-wave
/// AAC audio track and an optional made-up location.
enum VideoFixture {
    static let location = "+40.6892-074.0445+010.000/"

    static func write(
        named name: String = "Clip.mov",
        width: Int = 1280,
        height: Int = 720,
        frames: Int = 15,
        fps: Int32 = 15,
        audio: Bool = true,
        withLocation: Bool = true,
        transform: CGAffineTransform = .identity,
        cameraLike: Bool = false,
        in folder: URL
    ) async throws -> URL {
        let url = folder.appending(path: name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if withLocation {
            let item = AVMutableMetadataItem()
            item.identifier = .quickTimeMetadataLocationISO6709
            item.value = location as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            writer.metadata = [item]
        }

        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
        ])
        video.transform = transform
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(video)

        var sound: AVAssetWriterInput?
        if audio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            sound = input
        }

        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var seed: UInt32 = 2_463_534_242
        for frame in 0..<frames {
            while !video.isReadyForMoreMediaData { await Task.yield() }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let base = try #require(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt32.self)
            let stride = CVPixelBufferGetBytesPerRow(pixels) / 4
            for y in 0..<height {
                for x in 0..<width {
                    seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
                    if cameraLike {
                        // A gradient that moves each frame, with light grain.
                        let grain = Int(seed & 0x0F)
                        let r = UInt32(min(255, (x + frame * 8) % 256 + grain))
                        let g = UInt32(min(255, (y + frame * 4) % 256 + grain))
                        let b = UInt32(min(255, 128 + grain))
                        base[y * stride + x] = 0xFF00_0000 | r << 16 | g << 8 | b
                    } else {
                        base[y * stride + x] = seed | 0xFF00_0000
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)))
        }
        video.markAsFinished()

        if let sound {
            let seconds = Double(frames) / Double(fps)
            let total = Int(seconds * 44_100)
            let chunk = 1024
            var position = 0
            while position < total {
                while !sound.isReadyForMoreMediaData { await Task.yield() }
                let count = min(chunk, total - position)
                sound.append(try sineBuffer(start: position, count: count))
                position += count
            }
            sound.markAsFinished()
        }
        await writer.finishWriting()
        #expect(writer.status == .completed, "\(String(describing: writer.error))")
        return url
    }

    /// 16-bit mono PCM at 44.1 kHz: a 440 Hz tone.
    static func sineBuffer(start: Int, count: Int) throws -> CMSampleBuffer {
        var format = AudioStreamBasicDescription(
            mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )
        var description: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
        var samples = (0..<count).map { Int16(sin(Double(start + $0) * 2 * .pi * 440 / 44_100) * 8000) }
        var block: CMBlockBuffer?
        let bytes = count * 2
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block)
        let blockBuffer = try #require(block)
        _ = samples.withUnsafeMutableBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: bytes) }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: blockBuffer, formatDescription: try #require(description), sampleCount: count,
            presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: 44_100), packetDescriptions: nil, sampleBufferOut: &sample
        )
        return try #require(sample)
    }

    /// Whether the movie at `url` records a location.
    static func hasLocation(_ url: URL) async throws -> Bool {
        let metadata = try await AVURLAsset(url: url).load(.metadata)
        return metadata.contains { $0.identifier == .quickTimeMetadataLocationISO6709 }
    }
}

/// Runs `body` with a fresh folder that is deleted afterwards.
func withFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
    let folder = FileManager.default.temporaryDirectory.appending(path: "VideoTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}
