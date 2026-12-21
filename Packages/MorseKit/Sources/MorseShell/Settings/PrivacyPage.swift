import Foundation
import MorseCore
import MorseDictation

/// A Privacy & Security page Morse opens for the user, with the one line the panel beside
/// System Settings says there.
public enum PrivacyPage: Sendable, Hashable, CaseIterable {
    case accessibility, screenRecording, microphone

    /// The address that opens it.
    public var url: URL {
        let anchor =
            switch self {
            case .accessibility: "Privacy_Accessibility"
            case .screenRecording: "Privacy_ScreenCapture"
            case .microphone: "Privacy_Microphone"
            }
        return Problem.Fix.systemSettings(anchor).url!
    }

    /// The list Morse is added to by hand. The microphone has no + button and takes no drop:
    /// macOS adds Morse there itself when it first asks.
    public var list: PrivacyList? {
        switch self {
        case .accessibility: .accessibility
        case .screenRecording: .screenRecording
        case .microphone: nil
        }
    }

    /// Whether Morse's icon can be dragged into this list.
    public var takesDrag: Bool { list != nil }

    /// Whether Morse has to reopen before the switch takes effect. On macOS 26 Accessibility
    /// and the microphone work in the running app; Screen Recording only after it reopens,
    /// and macOS offers to Quit & Reopen.
    public var reopens: Bool { self == .screenRecording }

    public func line(retry: Bool, app: String = AppIdentity.current.name) -> String {
        guard takesDrag else { return "Switch \(app) on." }
        if retry {
            return "Already on? Quit and reopen \(app). If it still asks, remove it with − and add it again."
        }
        let next = reopens ? " Choose Quit & Reopen if asked." : ""
        return "Turn on \(app). If missing, drag it into the list above." + next
    }
}
