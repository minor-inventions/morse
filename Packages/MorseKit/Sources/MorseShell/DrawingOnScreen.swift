import Foundation

/// What the drawing window holds at one moment. Slow work that finishes later checks it to learn
/// whether its result still belongs there.
public struct DrawingOnScreen: Equatable, Sendable {
    /// Nil when no drawing is up.
    public var revision: UUID?
    public var part: Int?
    /// The simulation's inputs, which an answer can quote.
    public var inputs: [Double]
    /// New whenever the user touches the drawing, even to turn it.
    public var cue: UUID
    /// A question is being typed, answered or read beside the drawing.
    public var asking: Bool
    public var inLesson: Bool
    /// A walkthrough step is playing.
    public var touring: Bool
    /// Goes up each time a walkthrough step starts, even one shown before.
    public var stepsStarted: Int
    /// The user put a picture over the drawing.
    public var illustrated: Bool

    public init(
        revision: UUID?, part: Int? = nil, inputs: [Double] = [], cue: UUID, asking: Bool = false,
        inLesson: Bool = false, touring: Bool = false, stepsStarted: Int = 0, illustrated: Bool = false
    ) {
        self.revision = revision
        self.part = part
        self.inputs = inputs
        self.cue = cue
        self.asking = asking
        self.inLesson = inLesson
        self.touring = touring
        self.stepsStarted = stepsStarted
        self.illustrated = illustrated
    }

    /// Whether a background improvement may replace `drawing`, in history and on screen alike.
    /// `cue` is the one from when `drawing` was first shown.
    public func mayImprove(_ drawing: VisualAttachment, since cue: UUID) -> Bool {
        if revision == drawing.flow.revision, asking || inLesson || illustrated { return false }
        return drawing.flow.scene?.program == nil || self.cue == cue
    }

    /// Whether an answer about what was on screen at `asked` still applies. Turning, zooming or
    /// scrubbing the drawing only changes `cue`, so it does.
    public func stillAnswers(_ asked: Self) -> Bool {
        revision != nil && revision == asked.revision && part == asked.part && inputs == asked.inputs
            && touring == asked.touring
    }
}
