import CoreGraphics
import MorseCore

/// Everything the resolvers look at for one turn: what Accessibility listed, and the text
/// read off the picture. Made once, while the brain thinks.
public struct Scene: Sendable, Equatable {
    public var screen: Screen
    public var lines: [TextLine]

    public init(screen: Screen, lines: [TextLine] = []) {
        self.screen = screen
        self.lines = lines
    }

    /// The scene for `screen`: reads the text off its picture when there is one.
    public static func prepare(_ screen: Screen) async -> Scene {
        guard let picture = screen.picture, let window = screen.window, !window.isEmpty else {
            return Scene(screen: screen)
        }
        let lines = await Task.detached(priority: .userInitiated) {
            TextRecognizer.lines(in: picture, window: window)
        }.value
        return Scene(screen: screen, lines: lines)
    }

    /// Elements a mark may be drawn on: sized, inside the window, never a password field.
    var elements: [Screen.Element] {
        screen.elements.filter { element in
            let frame = element.frame.standardized
            guard frame.width >= 1, frame.height >= 1, !Self.isSecret(element) else { return false }
            if let window = screen.window, !window.isEmpty { return window.intersects(frame) }
            return true
        }
    }

    static func isSecret(_ element: Screen.Element) -> Bool {
        element.role == "SecureTextField" || element.label == "(password field)"
    }
}

/// One way of finding what a reference means on screen
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md). Each returns its best guess
/// with a confidence, even a low one, so the debug snapshot can show what it nearly
/// matched; the `Locator` decides what's good enough.
public protocol Resolver: Sendable {
    /// For the debug snapshot and logs: "elements", "text".
    var name: String { get }
    func locate(_ reference: Reference, in scene: Scene) async -> Located?
}

/// The resolvers, tried in order, and the line below which nothing is drawn.
public struct Locator: Sendable {
    public var resolvers: [any Resolver]
    /// The least confidence a mark is drawn with.
    public var threshold: Double

    /// Accessibility first (exact frames from macOS), then text read off the picture, then
    /// v2's pixel spots snapped to something real. No model fallback: the benchmark
    /// (docs/research/assistant-locator.md) didn't earn one a place.
    public static let standard = Locator(
        resolvers: [ElementResolver(), TextResolver(), SpotResolver()], threshold: 0.7)

    public init(resolvers: [any Resolver], threshold: Double) {
        self.resolvers = resolvers
        self.threshold = threshold
    }

    /// What one reference came to: where to draw, if anywhere, and what each resolver said.
    public struct Result: Sendable, Equatable {
        public var found: Located?
        /// Each resolver's best guess, confident or not, in the order tried.
        public var tried: [Located]

        public init(found: Located? = nil, tried: [Located] = []) {
            self.found = found
            self.tried = tried
        }
    }

    /// Tries each resolver until one is sure enough.
    public func locate(_ reference: Reference, in scene: Scene) async -> Result {
        var result = Result()
        for resolver in resolvers {
            guard let guess = await resolver.locate(reference, in: scene) else { continue }
            result.tried.append(guess)
            if guess.confidence >= threshold {
                result.found = guess
                break
            }
        }
        return result
    }
}

/// A list of scored guesses, cut down to one confidence: the best, made less sure when a
/// different thing scored nearly as well (two "Save" buttons: point at neither).
struct Guesses {
    private(set) var all: [(rect: CGRect, score: Double, matched: String)] = []

    mutating func add(_ rect: CGRect, _ score: Double, _ matched: String) {
        guard score > 0 else { return }
        all.append((rect, score, matched))
    }

    /// How close a different thing's score may come before the best one is doubted.
    static let margin = 0.06
    /// What a doubted best guess is worth: below any threshold worth drawing at.
    static let doubted = 0.5

    func best(resolver: String) -> Located? {
        let sorted = all.sorted { $0.score > $1.score }
        guard let top = sorted.first else { return nil }
        var confidence = min(top.score, 1)
        // The best different thing: one that isn't the same place (a button and its text).
        if let rival = sorted.dropFirst().first(where: { !Self.samePlace($0.rect, top.rect) }),
            top.score - rival.score < Self.margin
        {
            confidence = min(confidence, Self.doubted)
        }
        return Located(top.rect, confidence: confidence, resolver: resolver, matched: top.matched)
    }

    /// One inside the other, or mostly overlapping.
    static func samePlace(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = a.intersection(b)
        guard !overlap.isNull else { return false }
        let smaller = min(a.width * a.height, b.width * b.height)
        return smaller > 0 && overlap.width * overlap.height >= 0.6 * smaller
    }
}
