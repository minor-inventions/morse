#if os(macOS)
    @preconcurrency import AVFoundation
    import Foundation

    /// Only immutable assets cross from PhotoKit to the reader or player. Each gets a separate decoder.
    // @unchecked: AVAsset is immutable. PhotoKit may return a composition, which we never mutate.
    struct LocalMedia: @unchecked Sendable {
        let asset: AVAsset

        static func load(_ item: FileItem, scope: FileScope, photos: (any PhotoLibrary)?) async -> Self? {
            guard item.isMedia, !Task.isCancelled else { return nil }
            if item.isPhoto {
                guard scope.photos == true, let photos, photos.authorized else { return nil }
                return await photos.video(item)
            }
            guard scope.valid(item.url), let values = FileTree.attributes(item.url),
                values.isRegularFile == true, values.fileSize == item.size,
                values.contentModificationDate?.timeIntervalSince1970 == item.modified
            else { return nil }
            let restrictions = AVAssetReferenceRestrictions.forbidAll
            return LocalMedia(
                asset: AVURLAsset(
                    url: item.url,
                    options: [
                        AVURLAssetReferenceRestrictionsKey: NSNumber(value: restrictions.rawValue)
                    ]))
        }

        /// Read only one model window. Decode the mix in mono at the model's sample rate.
        func samples(at second: Int, tracks: [AVAssetTrack]) async throws -> [Float] {
            try autoreleasepool {
                let reader = try AVAssetReader(asset: asset)
                reader.timeRange = CMTimeRange(
                    start: CMTime(value: Int64(second), timescale: 1),
                    duration: CMTime(value: Int64(MediaMoment.audioWindow), timescale: 1))
                let output = AVAssetReaderAudioMixOutput(
                    audioTracks: tracks,
                    audioSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: MediaMoment.sampleRate,
                        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                    ])
                guard reader.canAdd(output) else { throw MediaError.unreadable }
                reader.add(output)
                guard reader.startReading() else { throw MediaError.unreadable }
                defer { reader.cancelReading() }
                let limit = MediaMoment.audioWindow * MediaMoment.sampleRate
                var samples = [Float](repeating: 0, count: limit)
                var count = 0
                while count < limit, let sample = output.copyNextSampleBuffer() {
                    try Task.checkCancellation()
                    guard let data = CMSampleBufferGetDataBuffer(sample) else { throw MediaError.unreadable }
                    let amount = min(limit - count, CMBlockBufferGetDataLength(data) / 4)
                    let result = samples.withUnsafeMutableBytes { bytes in
                        CMBlockBufferCopyDataBytes(
                            data, atOffset: 0, dataLength: amount * 4,
                            destination: bytes.baseAddress!.advanced(by: count * 4))
                    }
                    guard result == kCMBlockBufferNoErr else { throw MediaError.unreadable }
                    count += amount
                }
                guard reader.status != .failed else { throw MediaError.unreadable }
                samples.removeLast(limit - count)
                return samples
            }
        }
    }

    enum MediaError: Error { case unreadable }

    /// Keep one small RGB signature of the last indexed frame. Static shots cost one embedding.
    private struct ShotFilter {
        private var last: [UInt8] = []

        mutating func keep(_ image: CGImage) -> Bool {
            var bytes = [UInt8](repeating: 0, count: 16 * 16 * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(
                    data: buffer.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                context?.interpolationQuality = .high
                context?.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            }
            if !last.isEmpty {
                let change = zip(bytes, last).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                if change < 16 * 16 * 3 * 4 { return false }
            }
            last = bytes
            return true
        }
    }

    extension FileIndex {
        func indexMedia(
            _ item: FileItem, scope: FileScope, db: FileDatabase, encoder: FileEncoder,
            progress: @Sendable (Int) async -> Void
        ) async throws {
            guard let media = await LocalMedia.load(item, scope: scope, photos: photos) else { return }
            let asset = media.asset
            let duration = try await asset.load(.duration).seconds
            guard duration > 0, duration.isFinite, duration < Double(Int32.max) else { throw MediaError.unreadable }
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            let video = try await asset.loadTracks(withMediaType: .video)
            let frames = !video.isEmpty && encoder.image != nil && item.kind == "video"
            let audio = !tracks.isEmpty && encoder.audio != nil
            guard frames || audio else { return }
            let portions = frames && audio ? 2.0 : 1.0
            var prior = -1
            if frames, let encode = encoder.image {
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 768, height: 768)
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
                let step = MediaMoment.frameInterval
                let start = try db.lastSecond(.frame, for: item).map { $0 + step } ?? 0
                var shots = ShotFilter()
                var missing = 0
                for second in stride(from: start, to: Int(ceil(duration)), by: step) {
                    try Task.checkCancellation()
                    let percent = Int(100 * Double(second) / duration / portions)
                    if percent != prior { await progress(percent); prior = percent }
                    let time = CMTime(value: Int64(second), timescale: 1)
                    guard let frame = try? await generator.image(at: time).image else {
                        missing += 1
                        if missing >= 4 { break }
                        continue
                    }
                    missing = 0
                    guard shots.keep(frame) else { continue }
                    let vector = try await encode(FileImage(pixels: frame))
                    try Task.checkCancellation()
                    try db.saveMoment(MediaMoment(track: .frame, seconds: second), vector: vector, for: item)
                }
            }
            if audio, let encode = encoder.audio {
                let step = MediaMoment.audioHop
                let start = try db.lastSecond(.sound, for: item).map { $0 + step } ?? 0
                for second in stride(from: start, to: Int(ceil(duration)), by: step) {
                    try Task.checkCancellation()
                    if second > 0 && second - step + MediaMoment.audioWindow >= Int(ceil(duration)) { break }
                    let percent = Int(100 * ((frames ? 1.0 : 0.0) + Double(second) / duration) / portions)
                    if percent != prior { await progress(percent); prior = percent }
                    let samples = try await media.samples(at: second, tracks: tracks)
                    guard samples.count >= 320, samples.contains(where: { abs($0) > 0.00001 }) else { continue }
                    let vector = try await encode(samples)
                    try Task.checkCancellation()
                    try db.saveMoment(MediaMoment(track: .sound, seconds: second), vector: vector, for: item)
                }
            }
            try Task.checkCancellation()
            if frames, try db.lastSecond(.frame, for: item) == nil { throw MediaError.unreadable }
            try db.finishMedia(item)
        }
    }
#endif
