import Foundation

/// Something that stopped a dictation, as the pill and the popover say it, with the
/// one thing that fixes it.
public enum Problem: Equatable, Sendable {
    /// Accessibility is off, so the text was copied instead of pasted.
    case pasteNotAllowed
    case pasteAppChanged
    case pasteAppUnknown
    case copyFailed
    case privatePasteStopped
    case privatePasteNotAllowed
    /// Morse is running from where it was downloaded (macOS runs it from a random folder),
    /// so a permission given to it won't last.
    case notInApplications
    /// The dictation key is a lone modifier (named) and Morse doesn't have Accessibility,
    /// so macOS doesn't pass the key on: holding it does nothing.
    case keyNeedsAccessibility(String)
    /// The microphone gave only silence: usually it's blocked in System Settings.
    case noSound
    /// macOS is asking for the microphone for the first time; that press didn't record.
    case askedForMic
    /// The microphone was turned off for Morse in System Settings.
    case micNotAllowed
    case micWontStart
    /// The mic stopped delivering frames. Only ordinary dictation can be recovered.
    case micInterrupted(copied: Bool)
    case modelFailed
    /// A downloaded speech model's files didn't match the hashes Morse ships, so it wasn't
    /// loaded.
    case modelDidntMatch
    case replacementFailed
    case noEdit
    case editFailed
    case transcribeFailed
    /// Cleanup needs the user, with the provider's own words (a refused key, no key).
    case cleanup(String)

    /// Where the fix button goes.
    public enum Fix: Equatable, Sendable {
        /// A Privacy & Security page of System Settings, by its anchor.
        case systemSettings(String)
        /// A section of Morse Settings, by its id.
        case morseSettings(String)

        /// Privacy & Security → Accessibility, which pasting and a lone modifier key need.
        public static let accessibility = Fix.systemSettings("Privacy_Accessibility")
        /// Privacy & Security → Microphone.
        public static let microphone = Fix.systemSettings("Privacy_Microphone")

        /// The address that opens a System Settings page; nil for Morse's own Settings.
        public var url: URL? {
            guard case .systemSettings(let anchor) = self else { return nil }
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
        }
    }

    public var message: String {
        switch self {
        case .pasteNotAllowed: "Copied, not pasted. Morse needs Accessibility to paste."
        case .pasteAppChanged: "Copied: you switched apps."
        case .copyFailed: "Couldn’t copy the dictation to the clipboard."
        case .pasteAppUnknown: "Copied. Couldn't verify the app."
        case .privatePasteStopped: "Couldn't verify the original app. Nothing copied or pasted."
        case .privatePasteNotAllowed: "Nothing copied or pasted. Morse needs Accessibility."
        case .notInApplications: "Move Morse to Applications, then open it from there."
        case .keyNeedsAccessibility(let key): "Allow Accessibility so \(key) reaches Morse."
        case .noSound: "No sound from the microphone."
        case .askedForMic: "Allow the microphone, then try again."
        case .micNotAllowed: "Morse isn't allowed to use the microphone."
        case .micWontStart: "Couldn't start the microphone."
        case .micInterrupted(true): "Microphone disconnected. Partial text copied."
        case .micInterrupted(false): "Microphone disconnected. Nothing copied."
        case .modelFailed: "Couldn't load the speech model."
        case .modelDidntMatch: "The speech model download didn't match, so it wasn't used."
        case .replacementFailed: "No unique match. Try a longer phrase."
        case .noEdit: "No recent voice edit to undo."
        case .editFailed: "Couldn’t verify the edit. Your text is unchanged."
        case .transcribeFailed: "Couldn't transcribe that."
        case .cleanup(let message): message
        }
    }

    /// The button that fixes it, if there's one.
    public var fix: (label: String, action: Fix)? {
        switch self {
        case .pasteNotAllowed, .privatePasteNotAllowed, .keyNeedsAccessibility: ("Allow…", .accessibility)
        case .noSound, .micNotAllowed: ("Open Settings", .microphone)
        case .modelFailed, .modelDidntMatch: ("Settings…", .morseSettings("speech"))
        case .cleanup: ("Settings…", .morseSettings("cleanup"))
        case .replacementFailed, .noEdit, .editFailed, .notInApplications, .askedForMic, .micWontStart, .micInterrupted,
            .transcribeFailed,
            .pasteAppChanged,
            .pasteAppUnknown, .copyFailed,
            .privatePasteStopped:
            nil
        }
    }
}
