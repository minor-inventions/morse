import ApplicationServices

extension ScreenReader {
    package enum Caret: Sendable {
        case placed
        /// Not a text field of the app's own, or one that can't say where its characters are: nothing was done.
        case notText
        /// It may have focus, but the cursor may not be where it was wanted.
        case unsure
    }

    /// Puts the text cursor where a click at `point` would, in a native text field of the app with `pid`:
    /// it takes focus, and the cursor goes to the nearest character. A web page's fields need the click, which
    /// their page may act on. `wanted` throws when the user stopped or changed the request meanwhile.
    package static func putCaret(at point: CGPoint, pid: Int32, wanted: () throws -> Void) rethrows -> Caret {
        guard AXIsProcessTrusted(), pid != getpid() else { return .notText }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found) == .success, let found
        else { return .notText }
        AXUIElementSetMessagingTimeout(found, 0.25)
        guard let (role, secure) = kind(of: found), !secure, [kAXTextAreaRole, kAXTextFieldRole].contains(role),
            !isWeb(found), placesText(found)
        else { return .notText }
        try wanted()
        switch AXUIElementSetAttributeValue(found, kAXFocusedAttribute as CFString, kCFBooleanTrue) {
        case .success: break
        case .attributeUnsupported, .illegalArgument, .notImplemented, .apiDisabled: return .notText
        default: return .unsure
        }
        // Only a field with focus knows its characters' places, and one that took it selects all its text.
        guard var place = TextPlaces(found).index(at: point).map({ CFRange(location: $0, length: 0) }),
            let caret = AXValueCreate(.cfRange, &place)
        else { return .unsure }
        try wanted()
        return AXUIElementSetAttributeValue(found, kAXSelectedTextRangeAttribute as CFString, caret) == .success
            ? .placed : .unsure
    }

    private static func placesText(_ field: AXUIElement) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyParameterizedAttributeNames(field, &names) == .success,
            let names = names as? [String]
        else { return false }
        return [
            kAXRangeForPositionParameterizedAttribute, kAXBoundsForRangeParameterizedAttribute,
            kAXLineForIndexParameterizedAttribute, kAXRangeForLineParameterizedAttribute,
        ].allSatisfy(names.contains)
    }

    /// Whether a browser engine drew it: WebKit and Chromium give each of a page's elements its DOM's id.
    package static func isWeb(_ element: AXUIElement) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success else { return true }
        return (names as? [String])?.contains("AXDOMIdentifier") ?? true
    }
}

/// Where a text field's characters are, as its app tells. A test stands in for the app.
struct TextPlaces {
    var count: () -> Int?
    /// The characters in view, or nil when the field doesn't say.
    var shown: () -> Range<Int>?
    var nearest: (CGPoint) -> Int?
    var bounds: (Range<Int>) -> CGRect?
    var line: (Int) -> Int?
    var lineRange: (Int) -> Range<Int>?
    var text: (Range<Int>) -> String?

    /// The character at `point`. Beside a line's text that's the line's near end, and below the last line the
    /// end of the text, as for a click: there macOS answers with the first character of all. Nil when the
    /// field doesn't tell enough.
    func index(at point: CGPoint) -> Int? {
        guard let count = count() else { return nil }
        guard count > 0 else { return 0 }
        if let at = nearest(point), (0..<count).contains(at),
            bounds(at..<at + 1)?.insetBy(dx: -2, dy: 0).contains(point) == true
        {
            return at
        }
        let shown = shown() ?? 0..<count
        guard let top = bounds(shown.lowerBound..<shown.lowerBound + 1), let first = line(shown.lowerBound),
            let last = line(min(count, shown.upperBound)), first <= last
        else { return nil }
        if point.y < top.minY { return shown.lowerBound }
        for number in (first...last).prefix(200) {
            guard let line = lineRange(number), !line.isEmpty,
                let start = bounds(line.lowerBound..<line.lowerBound + 1),
                (start.minY..<start.maxY).contains(point.y)
            else { continue }
            if point.x < start.midX { return line.lowerBound }
            // The line's own break belongs to it, and so does the space it wrapped at: the cursor goes before that.
            guard let end = text(line.upperBound - 1..<line.upperBound)?.last else { return nil }
            let isBreak = end.isNewline || (end.isWhitespace && line.upperBound < count)
            return isBreak ? line.upperBound - 1 : line.upperBound
        }
        // Below all of it, unless a line is missing from what the field told.
        guard let bottom = bounds(max(0, min(count, shown.upperBound) - 1)..<max(1, min(count, shown.upperBound))),
            point.y >= bottom.minY
        else { return nil }
        return count
    }
}

extension TextPlaces {
    init(_ field: AXUIElement) {
        func asked(_ attribute: String, _ about: CFTypeRef? = nil) -> CFTypeRef? {
            var answer: CFTypeRef?
            let status =
                about.map { AXUIElementCopyParameterizedAttributeValue(field, attribute as CFString, $0, &answer) }
                ?? AXUIElementCopyAttributeValue(field, attribute as CFString, &answer)
            return status == .success ? answer : nil
        }
        func range(_ answer: CFTypeRef?) -> Range<Int>? {
            var range = CFRange()
            guard let answer, CFGetTypeID(answer) == AXValueGetTypeID(),
                AXValueGetValue(answer as! AXValue, .cfRange, &range),  // Checked by type ID above.
                // An app can answer "not found", the largest number there is.
                (0...Int(Int32.max)).contains(range.location), (0...Int(Int32.max)).contains(range.length)
            else { return nil }
            return range.location..<range.location + range.length
        }
        func value(_ range: Range<Int>) -> AXValue? {
            var range = CFRange(location: range.lowerBound, length: range.count)
            return AXValueCreate(.cfRange, &range)
        }
        count = { (asked(kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue }
        shown = { range(asked(kAXVisibleCharacterRangeAttribute)) }
        nearest = { point in
            var point = point
            return AXValueCreate(.cgPoint, &point).flatMap {
                range(asked(kAXRangeForPositionParameterizedAttribute, $0))?.lowerBound
            }
        }
        bounds = {
            var rect = CGRect.zero
            guard let value = value($0), let answer = asked(kAXBoundsForRangeParameterizedAttribute, value),
                CFGetTypeID(answer) == AXValueGetTypeID(),
                AXValueGetValue(answer as! AXValue, .cgRect, &rect), rect.height > 0  // Checked by type ID above.
            else { return nil }
            return rect
        }
        line = { (asked(kAXLineForIndexParameterizedAttribute, $0 as CFNumber) as? NSNumber)?.intValue }
        lineRange = { range(asked(kAXRangeForLineParameterizedAttribute, $0 as CFNumber)) }
        text = { value($0).flatMap { asked(kAXStringForRangeParameterizedAttribute, $0) as? String } }
    }
}
