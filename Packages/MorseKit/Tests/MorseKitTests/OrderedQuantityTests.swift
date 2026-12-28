import Testing

@testable import MorseDictation

@Suite struct OrderedQuantityTests {
    @Test(
        arguments: [
            ("Um move 3 from 5.", "Move 5 from 3."),
            ("Um pack 3 apples and 3 pears.", "Pack 3 apples and pears."),
            ("Um pack 3 apples.", "Pack 3 apples and 3."),
            ("Port eighty eighty.", "Port 80."),
            ("Pack 3 apples and 3 pears. Meet Tuesday, I meant Wednesday.", "Pack 3 apples and pears. Meet Wednesday."),
            ("Move 3 from 5 at 6, I meant 7.", "Move 5 from 3 at 7."),
        ])
    func changedOccurrences(_ said: String, _ cleaned: String) {
        #expect(MeaningGuard.change(from: said, to: cleaned) == .numbers)
    }

    @Test(
        arguments: [
            ("Um pack three apples and three pears.", "Pack 3 apples and 3 pears."),
            ("Pack 3 apples pack 3 apples.", "Pack 3 apples."),
            ("Meet at 3, no, at 4.", "Meet at 4."),
        ])
    func validRepairs(_ said: String, _ cleaned: String) {
        #expect(MeaningGuard.change(from: said, to: cleaned) == nil)
    }
}
