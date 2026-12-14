import MorseModels
import MorseOverlay

/// A spoken answer can offer a next step. Only Morse's own controls can start it.
public struct GuidanceCapability: ShowCapability {
    public let id = "guidance"
    public var names: [String] { GuidanceCue.allCases.map(\.rawValue) }

    public init() {}

    public func isAvailable(_ facts: TurnFacts) -> Bool { true }

    public func read(_ inside: String) -> MarkParser.Piece? {
        GuidanceCue(rawValue: inside).map(MarkParser.Piece.cue)
    }

    public func prompt(_ facts: TurnFacts) -> String {
        """
        When asked to walk the user through something on screen, offer [[guide]] and give only the next \
        concrete step. Point to its target and say what should change. On a walkthrough check, compare the \
        fresh window to that expected result. Use [[progressed]] only when you see it worked, then give one \
        next step. For a detour, point out what happened and how to get back. If you cannot tell, ask. Use \
        [[complete]] only when you can see the goal was met. A click alone proves nothing. When asked to \
        have a coding agent make a change, offer [[handoff]] with a short plan, constraints and tests for \
        the user to review. These tags show controls. They never do the work or authorize anything.
        """
    }
}
