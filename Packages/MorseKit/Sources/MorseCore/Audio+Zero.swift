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
