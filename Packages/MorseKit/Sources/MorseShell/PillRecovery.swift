import MorseDictation

/// The desktop pill leads with the outcome. The underlying problem still owns the fix.
public struct PillRecovery: Equatable, Sendable {
    public let title: String
    public let detail: String?
    public let action: Problem.Fix?
    public let pasteHint: Bool

    public init(_ problem: Problem, hold: String? = nil, tap: String? = nil) {
        action = problem.fix?.action
        pasteHint = problem == .pasteAppChanged || problem == .pasteAppUnknown
        let retry: String
        if let hold, !hold.isEmpty {
            retry = "Hold \(hold) to dictate again."
        } else if let tap, !tap.isEmpty {
            retry = "Tap \(tap) to dictate again."
        } else {
            retry = "Start a new dictation."
        }
        switch problem {
        case .pasteAppChanged, .pasteAppUnknown:
            title = "Copied instead"
            detail = nil
        case .transcribeFailed:
            title = "Couldn’t transcribe that"
            detail = retry
        case .pasteNotAllowed:
            title = "Copied instead"
            detail = "Press ⌘V to paste. Allow Morse in Accessibility for automatic pasting."
        case .privatePasteNotAllowed:
            title = "Nothing copied or pasted"
            detail = "Allow Morse in Accessibility, then dictate again."
        case .privatePasteStopped:
            title = "Nothing copied or pasted"
            detail = "Morse couldn’t verify the original app. Return to it and dictate again."
        case .micInterrupted(true):
            title = "Partial text copied"
            detail = "The mic disconnected. Press ⌘V and check where the text ends."
        case .micInterrupted(false):
            title = "Nothing copied"
            detail = "The mic disconnected. Reconnect it and dictate again."
        case .keyNeedsAccessibility(let key):
            title = "Shortcut unavailable"
            detail = "Allow Morse in Accessibility to use \(key)."
        case .micNotAllowed:
            title = "Microphone access needed"
            detail = "Allow Morse in Microphone, then dictate again."
        case .noSound:
            title = "No sound detected"
            detail = "Check your microphone and its access in Settings."
        case .micWontStart:
            title = "Couldn’t start the microphone"
            detail = "Check your input device and dictate again."
        case .modelFailed, .modelDidntMatch:
            title = problem.message
            detail = "Choose a speech model in Morse Settings."
        case .cleanup(let message):
            title = "Cleanup unavailable"
            detail = message
        case .askedForMic, .notInApplications, .copyFailed, .replacementFailed, .noEdit, .editFailed:
            title = problem.message
            detail = nil
        }
    }
}
