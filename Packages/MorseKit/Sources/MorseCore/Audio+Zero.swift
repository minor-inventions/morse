import AVFoundation

extension Audio {
    /// Every sample exactly zero: a muted or stalled device. Non-float formats count as sound.
    public static func allZero(_ chunk: AVAudioPCMBuffer) -> Bool {
        guard let channels = chunk.floatChannelData, chunk.frameLength > 0 else { return false }
        let format = chunk.format
        let rows = format.isInterleaved ? 1 : Int(format.channelCount)
        let count = Int(chunk.frameLength) * (format.isInterleaved ? Int(format.channelCount) : 1)
        for row in 0..<rows {
            for index in 0..<count where channels[row][index] != 0 { return false }
        }
        return true
    }
}

extension Audio {
    /// The loudest channel of `chunk` as a mono buffer at its own rate, or nil when it's already
    /// mono or not floats. `AVAudioConverter` turns a discrete 4-channel mic (a USB mic under
    /// voice processing) into pure silence when asked for mono, so channels are picked here.
    public static func loudestChannel(_ chunk: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let format = chunk.format
        let channels = Int(format.channelCount)
        guard channels > 1, let data = chunk.floatChannelData,
            let mono = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
            let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: chunk.frameLength),
            let target = out.floatChannelData?[0]
        else { return nil }
        let frames = Int(chunk.frameLength)
        out.frameLength = chunk.frameLength
        func sample(_ channel: Int, _ frame: Int) -> Float {
            format.isInterleaved ? data[0][frame * channels + channel] : data[channel][frame]
        }
        var best = 0
        var bestEnergy: Float = -1
        for channel in 0..<channels {
            var energy: Float = 0
            for frame in 0..<frames {
                let value = sample(channel, frame)
                energy += value * value
            }
            if energy > bestEnergy {
                bestEnergy = energy
                best = channel
            }
        }
        for frame in 0..<frames { target[frame] = sample(best, frame) }
        return out
    }
}
