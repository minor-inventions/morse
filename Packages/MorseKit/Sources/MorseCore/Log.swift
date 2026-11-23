import os

/// Logs go to the unified log under Morse's bundle id. Read them with `just logs`.
/// Never log what the user said: transcripts stay out of logs.
public enum Log {
    public static let subsystem = "fyi.savi.morse"
    public static func make(_ category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }
}
