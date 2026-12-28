import ApplicationServices
import Testing

@testable import MorseContext
@testable import MorseDo

struct LiveFieldKindTests {
    @Test func unlabeledFieldMustStillBeAnOrdinaryTextField() async {
        var sight = FakeApp.sight()
        let frame = sight.controls[1].frame
        sight.controls[1] = AppControl(number: 2, role: "text field", label: nil, value: "Hi", frame: frame)
        let kinds: [(role: String, secure: Bool)?] = [
            (kAXTextFieldRole, true), nil, (kAXButtonRole, false), (kAXTextAreaRole, false),
        ]
        for kind in kinds {
            let calls = AccessibilityCalls(
                frame: { _ in frame }, label: { _ in nil }, kind: { _ in kind },
                value: { _, _ in
                    Issue.record("Read a changed field")
                    return nil
                },
                set: { _, _, _ in
                    Issue.record("Edited a changed field")
                    return .attributeUnsupported
                })
            let controls = AccessibilityControls(calls: calls)
            await #expect(throws: StepRefusal.self) { try await controls.set(2, to: "Lunch", in: sight) }
            await #expect(throws: StepRefusal.self) { try await controls.focus(2, in: sight) }
            await #expect(throws: StepRefusal.self) { try await controls.selectAll(2, in: sight) }
        }
    }
}
