import CoreGraphics
import MorseCore

/// Finds the thing among what Accessibility listed: exact frames from macOS. A label's
/// parts ("Export… — Export the document") are matched one by one; an element number the
/// brain gave counts for a lot, but not against a description that names something else.
public struct ElementResolver: Resolver {
    public let name = "elements"

    public init() {}

    /// A bare number, as v2 wrote: trusted this much (the brain read the list).
    static let numberOnly = 0.8
    /// A number and a description that agree.
    static let numberAgrees = 0.15

    public func locate(_ reference: Reference, in scene: Scene) async -> Located? {
        let elements = scene.elements
        let query = Matching.Query(reference.description)
        if query.isEmpty {
            guard let id = reference.element, let element = elements.first(where: { $0.id == id }) else { return nil }
            return Located(
                element.frame.standardized, confidence: Self.numberOnly, resolver: name, matched: element.label)
        }
        var guesses = Guesses()
        for element in elements {
            var score = Self.score(query, element)
            // The number backs a description that names the element, not a few words inside
            // a long one: a terminal's whole text is one element, and the line is better
            // found by the text resolver.
            if Self.match(query, element) >= 0.9, element.id == reference.element { score += Self.numberAgrees }
            guesses.add(element.frame.standardized, score, element.label)
            // "The Name field": the words are a label's, the thing is the field beside it.
            if score > 0, let control = Self.labelled(by: element, kinds: query.kinds, in: elements) {
                var named =
                    score - Matching.roleFit(element.role, kinds: query.kinds)
                    + Matching.roleFit(control.role, kinds: query.kinds)
                if control.id == reference.element { named += Self.numberAgrees }
                guesses.add(control.frame.standardized, named, element.label)
            }
        }
        return guesses.best(resolver: name)
    }

    /// The control a piece of text labels: the nearest one of the named kind on its right
    /// on the same row, or just under it, as forms lay them out. Nil when the description
    /// named no control, or the text is itself one.
    static func labelled(by label: Screen.Element, kinds: Set<Matching.Kind>, in elements: [Screen.Element])
        -> Screen.Element?
    {
        let wanted = kinds.filter(\.isControl)
        guard !wanted.isEmpty, label.role == "StaticText" || label.role == "Heading" else { return nil }
        let text = label.frame.standardized
        var best: (element: Screen.Element, distance: CGFloat)?
        for element in elements where element.id != label.id {
            guard wanted.contains(where: { $0.roles.contains(element.role) }) else { continue }
            let frame = element.frame.standardized
            let sameRow = abs(frame.midY - text.midY) <= max(frame.height, text.height) / 2
            let right = frame.minX - text.maxX
            let below = frame.minY - text.maxY
            var distance: CGFloat?
            if sameRow, right >= -4, right <= 400 { distance = right }
            if below >= -2, below <= 40, abs(frame.minX - text.minX) <= 40 {
                distance = min(distance ?? .infinity, below)
            }
            guard let distance, distance < (best?.distance ?? .infinity) else { continue }
            best = (element, distance)
        }
        return best?.element
    }

    static func score(_ query: Matching.Query, _ element: Screen.Element) -> Double {
        let best = match(query, element)
        guard best > 0 else { return 0 }
        return best + Matching.roleFit(element.role, kinds: query.kinds)
    }

    /// Roles whose label is a body of text rather than a name.
    static let holders: Set<String> = ["TextArea", "WebArea", "Group", "ScrollArea", "Unknown"]

    /// How well the words match the label's best part, before its role counts.
    static func match(_ query: Matching.Query, _ element: Screen.Element) -> Double {
        let base = holders.contains(element.role) ? 0.5 : 0.6
        var best = 0.0
        let parts = element.label.components(separatedBy: " — ")
        for part in parts {
            // A partial match can't box only those words here: it scores by how much of the
            // label it covers. In an element that holds text (a terminal's, an editor's) it
            // passes only when that's most of it: a few words in there are left to the text
            // resolver, which boxes just them.
            let words = Matching.words(part)
            best = max(
                best,
                Matching.score(query, against: words) { found, total in base + 0.3 * Double(found) / Double(total) })
        }
        return best
    }
}

/// Finds the thing in the text read off the picture: a line, or just the words inside one
/// ("Permission denied" in a terminal's line), boxed exactly.
public struct TextResolver: Resolver {
    public let name = "text"

    public init() {}

    public func locate(_ reference: Reference, in scene: Scene) async -> Located? {
        let query = Matching.Query(reference.description)
        guard !query.isEmpty, !scene.lines.isEmpty else { return nil }
        let secrets = scene.screen.elements.filter(Scene.isSecret).map(\.frame)
        var guesses = Guesses()
        for line in scene.lines where !secrets.contains(where: { $0.intersects(line.rect) }) {
            let words = line.words.map(\.text)
            // The words inside a longer line are boxed on their own, so they're nearly as
            // good as a line of only them.
            let score = Matching.score(query, against: words) { _, _ in 0.9 }
            guard score > 0 else { continue }
            guesses.add(Self.box(query, in: line) ?? line.rect, score, line.text)
        }
        return guesses.best(resolver: name)
    }

    /// Just the described words' boxes, when they run inside the line.
    static func box(_ query: Matching.Query, in line: TextLine) -> CGRect? {
        let words = line.words.map(\.text)
        for needle in [query.all, query.name] where !needle.isEmpty {
            guard let start = Matching.run(of: needle, in: words) else { continue }
            if needle.count == words.count { return line.rect }
            return line.words[start..<start + needle.count].map(\.rect).reduce(CGRect.null) { $0.union($1) }
        }
        return nil
    }
}

/// v2's `[[point @640,212]]`: a spot in the picture, snapped to the smallest element or
/// line of text under it. A spot on nothing is dropped: v2's misplaced arrows were spots
/// a little off their target.
/// The prompt no longer asks for spots, but a model still writes one now and then (they
/// were in v2's prompt), and snapping it costs nothing.
public struct SpotResolver: Resolver {
    public let name = "spot"

    public init() {}

    /// How sure a snapped spot is: enough to draw, less than a description.
    static let snapped = 0.72

    public func locate(_ reference: Reference, in scene: Scene) async -> Located? {
        guard let pixel = reference.pixel, let size = scene.screen.sentPictureSize, let window = scene.screen.window,
            !window.isEmpty, pixel.x < size.width, pixel.y < size.height
        else { return nil }
        let point = CGPoint(
            x: window.minX + pixel.x * window.width / size.width, y: window.minY + pixel.y * window.height / size.height
        )
        // Only things that aren't most of the window: a spot inside a big pane says little.
        let limit = window.width * window.height / 6
        let candidates =
            scene.elements.map { ($0.frame.standardized, $0.label) } + scene.lines.map { ($0.rect, $0.text) }
        let under = candidates.filter {
            $0.0.insetBy(dx: -4, dy: -4).contains(point) && $0.0.width * $0.0.height < limit
        }
        guard let smallest = under.min(by: { $0.0.width * $0.0.height < $1.0.width * $1.0.height }) else { return nil }
        return Located(smallest.0, confidence: Self.snapped, resolver: name, matched: smallest.1)
    }
}
