import CoreGraphics
import Foundation
import MorseContext

/// Guide mode: asked how to do something, the planner shows the user where rather than doing
/// it, with a mark on screen (`point #N`, `circle X Y`, `arrow #N "then Export"`). A mark
/// posts no input; the app draws it with MorseOverlay.
public struct GuideMark: Sendable, Equatable {
    /// The same names MorseOverlay draws.
    public enum Kind: String, Sendable, CaseIterable {
        case point, circle, highlight, arrow
    }

    public enum Target: Sendable, Equatable {
        /// A control the planner was told about, `#N`.
        case control(Int)
        /// A spot in the picture, in its pixels.
        case pixel(PixelPoint)
    }

    public var kind: Kind
    public var target: Target
    /// An arrow's few words.
    public var text: String?

    public init(_ kind: Kind, _ target: Target, text: String? = nil) {
        self.kind = kind
        self.target = target
        self.text = text
    }
}

/// A guide mark found on screen, ready to be checked and drawn (MorseOverlay's `Placement`
/// and `MarkStage`). Global points, top-left origin, as Accessibility gives them.
public struct Pointing: Sendable, Equatable {
    public var kind: GuideMark.Kind
    public var rect: CGRect
    /// A picture coordinate has an exact centre, unlike a control with edges.
    public var isSpot = false
    public var text: String?
    /// The window the mark belongs to, as Morse saw it: the mark follows it, and goes when it
    /// changes size or closes.
    public var window: CGRect?
    /// Its app: the mark goes when another app comes to the front.
    public var pid: Int32?
    /// Password fields in the same look: no mark comes near them.
    public var secrets: [CGRect]
    /// The other controls: an arrow's words keep clear of those beside the target.
    public var others: [CGRect]

    /// The most characters an arrow's words show; longer ones are cut with "…".
    public static let longestText = 40

    /// Where `mark` goes on what `observation` saw. Refused, with why, for a password field, a
    /// control that isn't listed, or a spot outside the picture.
    public static func find(_ mark: GuideMark, on observation: Sight) throws(StepRefusal) -> Pointing {
        let rect: CGRect
        var isSpot = false
        var readingLabel: String?
        switch mark.target {
        case .control(let number):
            guard let control = observation.control(number) else { throw StepRefusal("there's no control #\(number)") }
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: Morse never marks those") }
            rect = control.frame
            if mark.kind == .highlight, rect.height <= 24,
                ["button", "link", "tab", "menu item", "checkbox", "radio button", "switch"].contains(control.role),
                let label = control.label, (1...18).contains(label.count), !label.contains(where: \.isNewline)
            {
                readingLabel = label
            }
        case .pixel(let pixel):
            guard mark.kind != .highlight else { throw StepRefusal("highlight takes #N") }
            guard let geometry = observation.geometry else { throw StepRefusal("no picture this turn, so no pixels") }
            guard let point = geometry.point(pixel) else { throw StepRefusal("that point is outside the picture") }
            rect = SafetyGate.spot(point)
            isSpot = true
        }
        let text =
            mark.kind == .arrow
            ? mark.text.map { $0.count > longestText ? String($0.prefix(longestText - 1)) + "…" : $0 }
            : readingLabel
        return Pointing(
            kind: mark.kind, rect: rect, isSpot: isSpot, text: text, window: observation.windowFrame,
            pid: observation.pid,
            secrets: observation.controls.filter(\.secure).map(\.frame),
            others: observation.controls.filter { !$0.secure }.map(\.frame))
    }

    /// What the step did, for the log: never the arrow's words.
    var effect: String {
        switch kind {
        case .point: "pointed at"
        case .circle: "circled"
        case .highlight: "highlighted"
        case .arrow: "drew an arrow to"
        }
    }
}

extension GuideMark {
    /// The step in the pill and the chat: "Circling “Share”".
    func described(_ observation: Sight?, preview: Bool) -> String {
        let verb =
            switch kind {
            case .point, .arrow: "Pointing at"
            case .circle: "Circling"
            case .highlight: "Highlighting"
            }
        guard case .control(let number) = target, let label = observation?.control(number)?.label else {
            return "Showing where"
        }
        return "\(verb) “\(StepWords.line(label, preview))”"
    }
}
