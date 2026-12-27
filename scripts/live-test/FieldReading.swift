/// A missing Accessibility value is unknown, even when a clear was just requested.
/// Never request a password's value. Only its length is safe to report.
func fieldReading(secure: Bool, length: @autoclosure () -> Int?, value: @autoclosure () -> String?) -> String? {
    guard secure else { return value() }
    guard let count = length(), count >= 0 else { return nil }
    return String(repeating: "•", count: count)
}

/// Only an observed empty baseline lets us attribute the whole result to this take.
/// Subtracting a draft is ambiguous for insertions, replacements and repeated words.
func verifiedAddition(before: String?, now: String?) -> String? {
    guard before == "" else { return nil }
    return now
}
