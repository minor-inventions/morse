import CoreGraphics
import Foundation
import ImageIO

/// What Morse saw in the front window for one assistant question
/// (docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md): the window's
/// elements, numbered, and its text, and one picture when the user allows pictures.
///
/// Lives in memory for one turn. Never logged, never kept in history: logs get `summary`,
/// which is counts only.
public struct Screen: Sendable, Equatable {
    /// One thing in the window, as Accessibility describes it.
    public struct Element: Sendable, Equatable {
        /// Its number in this look, from 1: what a model points at (v2).
        public var id: Int
        /// The Accessibility role without its "AX": "Button", "StaticText".
        public var role: String
        /// Its title, description or text. Never a secure field's value.
        public var label: String
        /// Points, top-left origin of the main display, as Accessibility gives it.
        public var frame: CGRect

        // A secure subrole can have an ordinary TextField role. The reader
        // keeps its frame and replaces its label so marks can keep clear.
        package static let passwordLabel = "(password field)"
        package var isPasswordField: Bool { role == "SecureTextField" || label == Self.passwordLabel }

        public init(id: Int, role: String, label: String, frame: CGRect = .zero) {
            self.id = id
            self.role = role
            self.label = label
            self.frame = frame
        }
    }

    /// The front app's name.
    public var app: String
    /// The window's title, if it has one.
    public var title: String?
    /// The window's frame, in the same points as each element's: where a picture's pixels
    /// land on screen, and how far the window moved before a mark is drawn (ADR 0028).
    public var window: CGRect?
    public var elements: [Element]
    /// One picture of the window, JPEG, when the user turned pictures on.
    public var picture: Data?
    /// The copy of `picture` that's sent, with each control's number drawn on it
    /// (Set-of-Mark, docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md), when that's
    /// on. `picture` stays clean for reading text off it.
    public var numbered: Data?
    /// The smaller copy the brain gets (`shrinkForBrain`). `picture` stays full size for
    /// reading text off it on this Mac.
    public var forBrain: Data?
    /// The picture the brain gets.
    public var sentPicture: Data? { forBrain ?? numbered ?? picture }
    /// A pointer or loop the user made while asking. Only visible element numbers, never a path.
    public var focusHint: String?
    /// Candidate from the focused text field. Only ScreenFocus may promote it to a target.
    public var selection: Element?
    /// The walk stopped early (time or size limit): there was more on screen.
    public var cut: Bool

    public init(
        app: String, title: String? = nil, window: CGRect? = nil, elements: [Element] = [], picture: Data? = nil,
        cut: Bool = false
    ) {
        self.app = app
        self.title = title
        self.window = window
        self.elements = elements
        self.picture = picture
        self.cut = cut
    }

    /// How much one look may hold. Enough for a long web page's visible part; little enough
    /// that a question with the screen stays a few thousand tokens.
    public enum Limits {
        /// The most elements kept.
        public static let elements = 300
        /// The most characters of labels in all, and in one label.
        public static let characters = 12_000
        public static let perLabel = 600
        /// How long the Accessibility walk may take before Morse uses what it has.
        public static let walk: Duration = .milliseconds(150)
    }

    /// `elements` held to `Limits`: blank labels dropped, each label trimmed to
    /// `perLabel`, and the list cut at `elements` or `characters`, renumbered from 1.
    public func limited(
        elements maxElements: Int = Limits.elements, characters: Int = Limits.characters,
        perLabel: Int = Limits.perLabel
    ) -> Screen {
        var kept: [Element] = []
        var total = 0
        var cut = self.cut
        for element in elements {
            var label = element.label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !label.isEmpty else { continue }
            if label.count > perLabel {
                label = String(label.prefix(perLabel)) + "…"
                cut = true
            }
            guard kept.count < maxElements, total + label.count <= characters else {
                cut = true
                break
            }
            total += label.count
            kept.append(Element(id: kept.count + 1, role: element.role, label: label, frame: element.frame))
        }
        var screen = self
        screen.elements = kept
        screen.cut = cut
        return screen
    }

    /// What the model reads: the app, the window, and one numbered line per element.
    public var described: String {
        var lines = ["App: \(app)"]
        if let title, !title.isEmpty { lines.append("Window: \(title)") }
        lines.append("What's in the window, outermost first:")
        for element in elements {
            lines.append("[\(element.id)] \(element.role): \(element.label)")
        }
        if cut { lines.append("(There was more in the window than this.)") }
        if numbered != nil {
            lines.append("In the picture, each control's number is drawn in a small orange tag at its top-left corner.")
        }
        if let focusHint { lines.append(focusHint) }
        return lines.joined(separator: "\n")
    }

    /// Makes `forBrain`: the picture with its longest side at most `longestSide`. Not with
    /// Set-of-Mark on: its number tags are drawn for the full size and would be too small.
    public mutating func shrinkForBrain(longestSide: Int = PictureSize.forBrain) {
        forBrain = numbered == nil ? picture.flatMap { PictureSize.shrunk($0, longestSide: longestSide) } : nil
    }

    /// The picture's size in pixels, read from its header. Nil without a picture.
    public var pictureSize: CGSize? { Self.size(of: picture) }

    /// The sent picture's size: what a spot the brain gives is measured in.
    public var sentPictureSize: CGSize? { Self.size(of: sentPicture) }

    static func size(of picture: Data?) -> CGSize? {
        guard let picture, let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        return CGSize(width: width, height: height)
    }

    /// For logs: sizes only, never what was on screen.
    public var summary: String {
        let characters = elements.reduce(0) { $0 + $1.label.count }
        return "\(elements.count) elements, \(characters) characters, picture \(picture?.count ?? 0) bytes, cut \(cut)"
    }
}
