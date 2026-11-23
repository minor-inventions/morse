import Foundation

public enum Transcript {
    /// Drops the markers speech models emit for silence or noise, like
    /// "[BLANK_AUDIO]" or "(keyboard clicking)", and tidies spacing.
    public static func clean(_ raw: String) -> String {
        var out = ""
        var depth = 0
        for character in raw {
            if character == "[" || character == "(" {
                depth += 1
            } else if (character == "]" || character == ")") && depth > 0 {
                depth -= 1
            } else if depth == 0 {
                out.append(character)
            }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
