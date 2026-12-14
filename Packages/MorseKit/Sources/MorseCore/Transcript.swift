import Foundation

public enum Transcript {
    /// Only known, freestanding model markers. Brackets can be part of a
    /// name, an index or an instruction, even when the speaker never closes one.
    private static let noise = try! NSRegularExpression(
        pattern: #"(?<!\S)(?:\[BLANK_AUDIO\]|\(keyboard\s+clicking\))(?!\S)"#)

    public static func clean(_ raw: String) -> String {
        let range = NSRange(raw.startIndex..., in: raw)
        let text = noise.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
