#if os(macOS)
    @preconcurrency import AVFoundation
    import Foundation
    import Synchronization
    import Testing

    @testable import MorseSearch

    enum MediaFixture {
        /// A silent first window and a tone at 31 seconds in the overlapping second window.
        static func recording(_ url: URL, volume: Float = 0.25) throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000 * 35))
            buffer.frameLength = buffer.frameCapacity
            let samples = try #require(buffer.floatChannelData?[0])
            for i in 0..<Int(buffer.frameLength) {
                samples[i] = i < 16000 * 31 ? 0 : volume * sin(Float(i) * 2 * .pi * 440 / 16000)
            }
            try file.write(from: buffer)
        }

        /// Repeated frames in each shot. A blue square replaces a red circle at six seconds.
        static func movie(_ url: URL) async throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            let input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
                ])
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input, sourcePixelBufferAttributes: nil)
            writer.add(input)
            try #require(writer.startWriting())
            writer.startSession(atSourceTime: .zero)
            for second in 0..<12 {
                let deadline = ContinuousClock.now + .seconds(10)
                while !input.isReadyForMoreMediaData && ContinuousClock.now < deadline {
                    try Task.checkCancellation()
                    await Task.yield()
                }
                try #require(input.isReadyForMoreMediaData)
                let frame = try pixels(square: second >= 6)
                let time = CMTime(value: Int64(second), timescale: 1)
                try #require(adaptor.append(frame, withPresentationTime: time))
            }
            input.markAsFinished()
            await writer.finishWriting()
            try #require(writer.status == .completed)
        }

        private static func pixels(square: Bool) throws -> CVPixelBuffer {
            var buffer: CVPixelBuffer?
            let result = CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            try #require(result == kCVReturnSuccess)
            let pixel = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixel, [])
            defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
            let context = try #require(
                CGContext(
                    data: CVPixelBufferGetBaseAddress(pixel), width: 320, height: 240,
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            let bounds = CGRect(x: 72, y: 32, width: 176, height: 176)
            if square {
                context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
                context.fill(bounds)
            } else {
                context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
                context.fillEllipse(in: bounds)
            }
            return pixel
        }

        final class Counter: Sendable { let frames = Mutex(0) }

        static func encoder(_ count: Counter) -> FileEncoder {
            FileEncoder(
                revision: "fixture", documents: { rows in rows.map { _ in [0] } },
                query: { _ in [1] },
                image: { _ in
                    count.frames.withLock {
                        $0 += 1; return [$0 == 2 ? 0.9 : 0.6]
                    }
                },
                audio: { samples in
                    #expect(samples.count == 160_000)
                    return [0.85]
                })
        }
    }
#endif
