import ApplicationServices
import Foundation
import MorseCore

extension ScreenReader {
    package static func selectedRange(of element: AXUIElement) -> CFRange? {
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selected) == .success,
            let selected, CFGetTypeID(selected) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &range), range.location >= 0,
            range.length >= 0, range.location <= Int.max - range.length
        else { return nil }
        return range
    }

}
