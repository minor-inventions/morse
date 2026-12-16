import MorseModels
import MorseOverlay

/// A capability that shows something and changes nothing (decision 2): its tags ride
/// in the spoken answer and play with the sentence they're in. Besides its prompt section and
/// availability, it reads its own tags: `MarkedSentences` asks each registered one in order, so
/// the parser knows only the names the modules declare.
public protocol ShowCapability: Capability {
    /// The tag names it reads (`[[name …]]`), which its prompt section teaches.
    var names: [String] { get }
    /// A tag's inside, read into what its stage plays, or nil when it isn't one of its tags
    /// or is malformed.
    func read(_ inside: String) -> MarkParser.Piece?
}

extension ShowCapability {
    public var channel: CapabilityChannel { .tags(names) }
}

/// Today's show capabilities, in prompt order: always-on first (marks), then the one that
/// depends on the brain (the board on this Mac, the canvas in the cloud), so local servers and
/// provider caches reuse the longest prefix.
public enum ShowCapabilities {
    public static let all: [any ShowCapability] = [
        MarksCapability(), GuidanceCapability(), BoardCapability(), CanvasCapability(),
    ]

    /// Reads a tag's inside with the first module that knows it. Every registered module reads,
    /// whatever this turn offers: a tag the brain wasn't offered is still never spoken, and the
    /// turn drops it.
    public static func read(_ inside: String) -> MarkParser.Piece? {
        for capability in all {
            if let piece = capability.read(inside) { return piece }
        }
        return nil
    }
}

extension Capabilities {
    /// What a turn offers: every registered module, for a cloud brain or one on this Mac.
    public static func standard(cloud: Bool) -> Capabilities {
        Capabilities(ShowCapabilities.all, cloud: cloud)
    }
}
