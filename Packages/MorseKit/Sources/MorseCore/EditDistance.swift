/// Compare two words without building rows for strings that differ too much in length.
package func editDistance(_ left: String, _ right: String, isAtMost limit: Int) -> Bool {
    guard abs(left.count - right.count) <= limit else { return false }
    return editDistance(Array(left), Array(right), limit: limit) <= limit
}

/// Levenshtein distance in letters or words. Callers that only need a
/// match can stop as soon as every path costs more than their limit.
/// Inlinable so other modules get a version compiled for their element, several times faster.
@inlinable package func editDistance<Element: Equatable>(
    _ left: [Element], _ right: [Element], limit: Int = .max
) -> Int {
    var previous = Array(0...right.count)
    var row = previous
    for (i, x) in left.enumerated() {
        row[0] = i + 1
        var best = row[0]
        for (j, y) in right.enumerated() {
            row[j + 1] = min(previous[j] + (x == y ? 0 : 1), previous[j + 1] + 1, row[j] + 1)
            best = min(best, row[j + 1])
        }
        if best > limit { return limit + 1 }
        swap(&row, &previous)
    }
    return previous[right.count]
}
