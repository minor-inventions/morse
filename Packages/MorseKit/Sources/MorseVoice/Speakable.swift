import Foundation

/// A sentence as a voice should say it. Models are told not to format answers, but some
/// do anyway: markdown marks, list bullets and links are read out literally by every voice.
public enum Speakable {
    public static func text(_ sentence: String) -> String {
        var text = sentence
        // [words](https://…) → words
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        // A bare link is said as "a link", not spelled out.
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: "a link", options: .regularExpression)
        // Headings, quotes and list markers at the start of the line.
        text = text.replacingOccurrences(
            of: #"^\s*(#{1,6}|>|[-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        // Emphasis and code marks.
        for mark in ["**", "__", "`", "~~"] { text = text.replacingOccurrences(of: mark, with: "") }
        text = text.replacingOccurrences(
            of: #"(?<!\w)[*_](\S[^*_]*\S|\S)[*_](?!\w)"#, with: "$1", options: .regularExpression)
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
