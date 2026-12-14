/// Silent hints for native controls. These can never authorize a capture, edit or tool call.
public enum GuidanceCue: String, CaseIterable, Sendable {
    case guide, progressed, complete, handoff
}
