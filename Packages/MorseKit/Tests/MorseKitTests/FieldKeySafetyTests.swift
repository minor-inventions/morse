import Testing

@testable import MorseDo

struct FieldKeySafetyTests {
    @Test func anotherFieldInTheSameApp() async {
        let app = FakeApp(setting: .refused, countable: false)
        let sight = FakeApp.sight()
        var calls = app.system
        calls.focusedElement = { _ in sight.handles?.element(3) }
        let mac = MacExecutor(
            input: app, controls: AccessibilityControls(calls: calls), targets: app,
            front: { 42 }, prompted: { false }, say: { _ in })
        await #expect(throws: StepRefusal.self) { try await mac.perform(.typeInto(2, "Lunch"), on: sight) }
        #expect(app.posted == ["set Lunch", "focus"])
    }

    @Test func missingFocusStopsShortcutAndTyping() async {
        for nth in [1, 2] {
            let app = FakeApp(setting: .refused, countable: false, silent: [.activeField: nth])
            await #expect(throws: StepRefusal.self) { try await app.perform(.typeInto(2, "Lunch")).get() }
            #expect(app.posted == ["set Lunch", "focus"] + (nth == 1 ? [] : ["cmd+a"]))
        }
    }

    @Test func lostSelectionOrChangedContentsStopReplacement() async {
        for app in [
            FakeApp(setting: .refused, dropped: [.select]),
            FakeApp(setting: .refused, grows: .selection),
            FakeApp(setting: .refused, silent: [.selection: 1]),
        ] {
            await #expect(throws: StepRefusal.self) { try await app.perform(.typeInto(2, "Lunch")).get() }
            #expect(app.posted == ["set Lunch", "focus", "select"])
        }
    }
}
