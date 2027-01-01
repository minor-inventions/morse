import MorseTextCore

/// Both sides of a call as lines to show, without what the microphone heard of the call.
public enum CallLines {
    public struct Item: Sendable {
        let start: Double
        let end: Double
        let speaker: String
        let text: String

        /// Times are seconds from the start of the recording.
        public init(start: Double, end: Double, speaker: String, text: String) {
            (self.start, self.end, self.speaker, self.text) = (start, end, speaker, text)
        }
    }

    /// The lines in order, each the items it joins, as indices into `call`, then `mic`. `alone` leaves only what
    /// the microphone heard: the user's notes to themselves.
    public static func together(call: [Item], mic: [Item], alone: Bool = false) -> [[Int]] {
        var bytes: [UInt8] = []
        bytes.add(call.count)
        for item in call + mic {
            bytes.add(Int(max(0, item.start * 1000).rounded()))
            bytes.add(Int(max(0, item.end * 1000).rounded()))
            bytes.add(item.speaker)
            bytes.add(item.text)
        }
        var result = Core.result("call lines", room: (call.count + mic.count) * 8 + 4) {
            morse_text_together(bytes, bytes.count, alone ? 1 : 0, $0, $1)
        }
        if let lines = result?.list({ $0.list { $0.number() } }) { return lines }
        // Everything, rather than lose something said.
        let all = call + mic
        return all.indices.filter { !alone || $0 >= call.count }
            .sorted { (all[$0].start, $0) < (all[$1].start, $1) }.map { [$0] }
    }
}
