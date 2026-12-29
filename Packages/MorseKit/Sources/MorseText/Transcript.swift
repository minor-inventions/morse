import MorseTextCore

public enum Transcript {
    /// `raw` without the speech model's own markers ("[BLANK_AUDIO]"), and with single spaces.
    public static func clean(_ raw: String) -> String {
        var result = Core.with(raw) { text, size in
            Core.result("clean", room: size + 16) { morse_text_clean(text, size, $0, $1) }
        }
        return result?.string() ?? raw
    }
}
