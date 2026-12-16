import Foundation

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

    /// What the panel says. `forgotOld`: Morse cleared its own old row first. If it couldn't,
    /// that row (switched on for another copy of Morse) has to go before the new one can work.
    public func line(forgotOld: Bool) -> String {
        guard takesDrag else { return "Switch Morse on." }
        return forgotOld
            ? "Drag Morse into the list, then switch it on." : "Remove Morse with −, then drag it in again."
    }
}
