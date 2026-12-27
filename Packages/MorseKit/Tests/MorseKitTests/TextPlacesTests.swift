import CoreGraphics
import Testing

@testable import MorseContext

/// Where a click in a text field puts the cursor: characters 10 wide, lines 20 high.
@Suite struct TextPlacesTests {
    /// A field whose lines are as given, each with the break or space it ends in.
    private static func field(_ lines: [String]) -> TextPlaces {
        let text = Array(lines.joined())
        let starts = lines.reduce(into: [0]) { $0.append($0.last! + $1.count) }
        func line(_ index: Int) -> Int { max(0, starts.dropLast().lastIndex { $0 <= index } ?? 0) }
        return TextPlaces(
            count: { text.count }, shown: { nil },
            nearest: { point in
                let row = Int(point.y / 20), column = Int(point.x / 10)
                // As macOS does: anywhere there's no character, the first of all.
                guard lines.indices.contains(row), (0..<lines[row].count).contains(column) else { return 0 }
                return starts[row] + column
            },
            bounds: { range in
                guard range.upperBound <= text.count else { return nil }
                let row = line(range.lowerBound), column = range.lowerBound - starts[row]
                return CGRect(x: column * 10, y: row * 20, width: 10 * range.count, height: 20)
            },
            line: { line($0) }, lineRange: { lines.indices.contains($0) ? starts[$0]..<starts[$0 + 1] : nil },
            text: { String(text[$0]) })
    }

    @Test(
        "It goes to the character under the click, or the near end of the line beside it",
        arguments: [
            (35.0, 5.0, 3), (500, 5, 5), (-5, 25, 6), (500, 25, 10), (500, 45, 14), (500, 65, 19), (5, 300, 19),
            (5, -9, 0),
        ])
    func lands(_ x: Double, _ y: Double, _ index: Int) {
        // A paragraph, a line that wrapped at a space, one that wrapped inside a long word, and the end.
        let field = Self.field(["bread\n", "milk ", "egg", "crate"])
        #expect(field.index(at: CGPoint(x: x, y: y)) == index)
    }

    @Test("An empty field takes the start; one that ends in a break, its last empty line")
    func ends() {
        #expect(Self.field([]).index(at: CGPoint(x: 5, y: 5)) == 0)
        #expect(Self.field(["one\n"]).index(at: CGPoint(x: 5, y: 25)) == 4)
        #expect(Self.field(["one\n"]).index(at: CGPoint(x: 90, y: 5)) == 3)
    }

    @Test("A field that doesn't tell where its lines are gives no place, never the end")
    func silent() {
        var field = Self.field(["one\n", "two\n", "six"])
        field.lineRange = { _ in nil }
        #expect(field.index(at: CGPoint(x: 90, y: 5)) == nil)
        field = Self.field(["one\n", "two"])
        field.line = { _ in nil }
        #expect(field.index(at: CGPoint(x: 90, y: 5)) == nil)
    }
}
