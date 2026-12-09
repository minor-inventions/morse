import CoreGraphics
import MorseModels
import MorseOverlay

/// A page the brain writes in HTML and SVG for the canvas (ADR 0036, 0039, 0041, 0042):
/// `[[canvas "Title"]]`, a sentence or two, the page in one code block (`PageSplitter`), then
/// `[[step n]]` lighting up its parts. For cloud brains only. Played by `Page` (`PageStage`).
public struct CanvasCapability: ShowCapability {
    public let id = "canvas"
    public var names: [String] { ["canvas", "step"] }
    public var longAnswers: Bool { true }

    public init() {}

    public func isAvailable(_ facts: TurnFacts) -> Bool { facts.cloud }

    public func prompt(_ facts: TurnFacts) -> String { Self.brief(page: facts.page) }

    public func read(_ inside: String) -> MarkParser.Piece? {
        guard let tag = Visual.Tag(parsing: inside), tag.isCanvas else { return nil }
        return .visual(tag)
    }

    /// The brief for a page area.
    public static func brief(page: CGSize) -> String {
        template.replacingOccurrences(of: "{width}", with: String(Int(page.width)))
            .replacingOccurrences(of: "{height}", with: String(Int(page.height)))
    }
}
