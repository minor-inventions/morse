import Foundation
import MorseCore
import MorseDictation

/// A Privacy & Security page Morse opens for the user, with the one line the panel beside
/// System Settings says there.
public enum PrivacyPage: Sendable, Equatable, CaseIterable {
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

    /// What the panel says. `forgotOld`: Morse cleared its own old row first. If it couldn't,
    /// that row (switched on for another copy of Morse) has to go before the new one can work.
    /// `app`: the name the list shows, "Morse Dev" for a build made on this Mac.
    public func line(forgotOld: Bool, app: String = AppIdentity.current.name) -> String {
        guard takesDrag else { return "Switch \(app) on." }
        let then = reopens ? " \(app) will reopen." : ""
        if !forgotOld { return "Remove \(app) with −, then drag it into the list above." + then }
        return reopens
            ? "Drag \(app) into the list above and switch it on." + then
            : "Drag \(app) into the list above, then switch it on."
    }
}
