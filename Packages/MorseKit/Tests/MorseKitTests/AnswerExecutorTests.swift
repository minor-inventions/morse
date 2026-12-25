import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// What a question may do: get about, and change nothing.
@Suite struct AnswerExecutorTests {
    private struct Focus: TargetReader {
        var role = "", label = "", held: String?
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
        func focus(pid: Int32) async -> ScreenReader.Hit? {
            role.isEmpty ? nil : ScreenReader.Hit(role: role, label: label, window: "", pid: pid, own: true)
        }
        func text(pid: Int32) async -> String? { held }
    }

    private static let area = CGRect(x: 0, y: 0, width: 100, height: 100)
    private static let controls: [(String, String?, String?)] = [
        ("button", "Your trip to Leeds", nil), ("button", "Send", nil), ("link", "Your order has shipped", nil),
        ("button", "Save", nil), ("link", "Delete account", nil), ("checkbox", "Only in stock", "0"),
        ("text field", "Search mail", "train"), ("text field", "Name", "Rosa"), ("text field", "Name", ""),
        ("text area", "Message", ""), ("tab", "Orders", nil), ("button", "Next page", nil),
        ("switch", "Dark mode", "0"),
    ]
    private static let sight = Sight(
        app: "Mail", pid: 1, picture: .init(jpeg: Data(), geometry: FrameGeometry(pixels: area.size, display: area)),
        controls: controls.enumerated().map { index, control in
            AppControl(number: index + 1, role: control.0, label: control.1, value: control.2, frame: area)
        })

    /// Whether the line ran, and whether it waited on the countdown.
    private func ask(_ line: String, focus: Focus = Focus(), stopped: Bool = false) async throws -> (
        ran: Bool, waited: Bool
    ) {
        let waited = Mutex(false)
        let executor = AnswerExecutor(
            GatedExecutor(
                DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil), targets: focus),
                confirm: { _ in
                    waited.withLock { $0 = true }
                    return !stopped
                }))
        do { _ = try await executor.perform(try AgentCommand.parse(line), on: Self.sight) } catch is StepRefusal {
            return (false, waited.withLock { $0 })
        }
        return (true, waited.withLock { $0 })
    }

    @Test(
        "It opens, scrolls, searches and moves around",
        arguments: [
            #"open "Mail""#, #"open "https://example.com""#, #"gmail search "Leeds""#, "press #1", "press #12",
            "scroll 5 5 0 9", #"type #7 "leeds""#, #"type #9 "leeds""#, "press cmd+f", "press cmd+down",
            "press pagedown", "press escape", #"done "At 7:42""#,
        ])
    func getsAbout(_ line: String) async throws { #expect(try await ask(line) == (true, false)) }

    @Test(
        "It refuses a step that would change something, with no countdown",
        arguments: [
            "press #2", "press #4", "press #5", "press #13", #"type #8 "x""#, #"type #10 "x""#, #"type "x""#,
            "press cmd+x", "press cmd+v", "press cmd+z", "press cmd+w", "press delete", "press cmd+return",
            "press return", "drag 1 1 9 9", #"open "mailto:ana@example.com""#, #"calendar add "Trip" today"#,
        ])
    func changesNothing(_ line: String) async throws { #expect(try await ask(line) == (false, false)) }

    @Test(
        "What may only look risky waits on the countdown",
        arguments: ["press #3", "press #6", "press #11", "click 5 5"])
    func countsDown(_ line: String) async throws {
        #expect(try await ask(line) == (true, true))
        // Stopped there, the run ends: it doesn't look for another way.
        await #expect(throws: AgentError.stopped) { try await ask(line, stopped: true) }
    }

    @Test("Typing goes where it searches, never into what the user wrote")
    func typing() async throws {
        let find = Focus(role: "AXTextField", label: "Find", held: "old")
        #expect(try await ask(#"type "train""#, focus: find) == (true, false))
        #expect(try await ask("press return", focus: Focus(role: "AXSearchField")).ran)
        #expect(
            try await ask(#"type "x""#, focus: Focus(role: "AXTextField", label: "Name", held: "Rosa")).ran == false)
        #expect(try await ask(#"type "x""#, focus: Focus(role: "AXTextArea", label: "Message", held: "")).ran == false)
        #expect(try await ask(#"type "x""#, focus: Focus(role: "AXTextField", label: "Name")).ran == false)
    }
}
