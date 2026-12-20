import Observation

/// A practice recording belongs to this page even if focus changes before release.
/// It never uses the clipboard, history or the normal cleanup assignment.
@MainActor @Observable public final class SetupDraft {
    public internal(set) var text = ""
    public init() {}
}
