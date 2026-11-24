import Foundation

/// Something that stopped a dictation, as the pill and the popover say it, with the
/// one thing that fixes it.
public enum Problem: Equatable, Sendable {
    /// Accessibility is off, so the text was copied instead of pasted.
    case pasteNotAllowed
    /// The microphone gave only silence: usually it's blocked in System Settings.
    case noSound
    case micWontStart
    case modelFailed
    case transcribeFailed
    /// Cleanup needs the user, with the provider's own words (a refused key, no key).
    case cleanup(String)

    /// Where the fix button goes.
    public enum Fix: Equatable, Sendable {
        /// A Privacy & Security page of System Settings, by its anchor.
        case systemSettings(String)
        /// A section of Morse Settings, by its id.
        case morseSettings(String)

        /// The address that opens a System Settings page; nil for Morse's own Settings.
        public var url: URL? {
            guard case .systemSettings(let anchor) = self else { return nil }
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
        }
    }

    public var message: String {
        switch self {
        case .pasteNotAllowed: "Copied, not pasted. Morse needs Accessibility to paste."
        case .noSound: "No sound from the microphone."
        case .micWontStart: "Couldn't start the microphone."
        case .modelFailed: "Couldn't load the speech model."
        case .transcribeFailed: "Couldn't transcribe that."
        case .cleanup(let message): message
        }
    }

    /// The button that fixes it, if there's one.
    public var fix: (label: String, action: Fix)? {
        switch self {
        case .pasteNotAllowed: ("Allow…", .systemSettings("Privacy_Accessibility"))
        case .noSound: ("Open Settings", .systemSettings("Privacy_Microphone"))
        case .modelFailed: ("Settings…", .morseSettings("speech"))
        case .cleanup: ("Settings…", .morseSettings("cleanup"))
        case .micWontStart, .transcribeFailed: nil
        }
    }
}
