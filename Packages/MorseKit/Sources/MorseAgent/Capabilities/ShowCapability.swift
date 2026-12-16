import MorseModels
import MorseOverlay

/// A capability that shows something and changes nothing (decision 2): its tags ride
/// in the spoken answer and play with the sentence they're in, read by `MarkParser`.
public protocol ShowCapability: Capability {
    /// The tag names it uses (`[[name …]]`), which its prompt section teaches.
    var names: [String] { get }
}

extension ShowCapability {
    public var channel: CapabilityChannel { .tags(names) }
}

/// Today's show capabilities, in prompt order: marks.
public enum ShowCapabilities {
    public static let all: [any ShowCapability] = [MarksCapability()]
}

extension Capabilities {
    /// What a turn offers: every registered module, the same for every brain.
    public static var standard: Capabilities { Capabilities(ShowCapabilities.all) }
}
