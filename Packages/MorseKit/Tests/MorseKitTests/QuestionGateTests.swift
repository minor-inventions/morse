import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// What a question may do: get about, and change nothing.
@Suite struct QuestionGateTests {
    private struct Focus: TargetReader {
        var role = "", label = "", held: String?
        var under: ScreenReader.Hit?
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { under }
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
        ("switch", "Dark mode", "0"), ("button", "Save changes to profile", nil), ("button", "Orders", nil),
        ("button", "Report on the winter tides", nil), ("checkbox", "Share order updates", "0"),
        ("pop-up button", "Sort by", nil), ("menu button", "Send", nil),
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
        let waits = Mutex(0)
        var executor = GatedExecutor(
            DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil), targets: focus),
            confirm: { _ in
                waits.withLock { $0 += 1 }
                return !stopped
            })
        executor.answersOnly = true
        defer { #expect(waits.withLock { $0 } <= 1, "one countdown at most") }
        do { _ = try await executor.perform(try AgentCommand.parse(line), on: Self.sight) } catch is StepRefusal {
            return (false, waits.withLock { $0 } > 0)
        }
        return (true, waits.withLock { $0 } > 0)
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
            "click 5 5", "press #2", "press #4", "press #5", "press #13", #"type #8 "x""#, #"type #10 "x""#,
            #"type "x""#,
            "press cmd+x", "press cmd+c", "press cmd+r", "press f5", "press cmd+v", "press cmd+z", "press cmd+w",
            "press delete", "press cmd+return",
            "press return", "press #14", "drag 1 1 9 9", #"type #7 "leeds\tx""#, #"type #7 "leeds\nhello\n""#,
            #"open "https://mail.google.com/mail/u/0/?view=cm&fs=1&to=ana%40example.com""#,
            #"open "https://mail.google.com/mail/u/0/#inbox?compose=new""#, #"open "mailto:ana@example.com""#,
            #"calendar add "Trip" today"#, "volume mute", "volume 20",
            #"choose #18 "Delete all""#, #"choose #2 "Newest first""#, #"choose #19 "Newest first""#,
            #"choose #18 "Off""#,
        ])
    func changesNothing(_ line: String) async throws { #expect(try await ask(line) == (false, false)) }

    @Test(
        "What may only look risky waits on the countdown",
        arguments: [
            "press #3", "press #6", "press #11", "press #15", "press #16", "press #17",
            #"choose #18 "Newest first""#,
        ])
    func countsDown(_ line: String) async throws {
        #expect(try await ask(line) == (true, true))
        // Stopped there, the run ends: it doesn't look for another way.
        await #expect(throws: AgentError.stopped) { try await ask(line, stopped: true) }
    }

    @Test("A button's name says what it does, a link's mostly where it goes")
    func names() {
        let named: [(SafetyGate.Naming, String, [String])] = [
            (
                .change, "AXButton",
                [
                    "Send", "Save", "Yes, delete it", "Add to cart", "Mark as read", "Move to Trash", "Place order",
                    "Pay $84.20", "Don’t Save", "Don't save", "Post", "Post reply", "Shut Down", "Block sender",
                    "Sign out", "Save changes to profile", "Turn on Bluetooth",
                ]
            ),
            (.change, "AXLink", ["Unsubscribe", "Delete account", "Add to cart", "Sign out", "Star"]),
            (
                .unclear, "AXButton",
                ["Apply filters", "Clear filters", "Cancel booking", "Archive every message in this folder"]
            ),
            (.unclear, "AXLink", ["Accept the invitation from Ana", "Book reviews", "Mark all messages as read"]),
            (.unclear, "AXCheckBox", ["Under $20"]),
            (
                .place, "AXButton",
                [
                    "", "Next page", "Cancel", "Orders", "What happens if I delete my account?",
                    "How do I reset my password?",
                ]
            ),
            (.place, "AXLink", ["Do you deliver?", "Your order has shipped", "Privacy", "Settings"]),
        ]
        for (naming, role, labels) in named {
            for label in labels {
                #expect(SafetyGate.naming(role: role, label: label) == naming, "\(role) \(label)")
            }
        }
    }

    @Test("Back is a browser's own key, and an indent in what someone writes")
    func back() async throws {
        #expect(try await ask("press cmd+[", focus: Focus(role: "AXWebArea")) == (true, false))
        for key in ["cmd+[", "cmd+]", "tab", "shift+tab"] {
            #expect(try await ask("press \(key)", focus: Focus(role: "AXTextArea", held: "let x = 1")).ran == false)
        }
        #expect(try await ask("press tab", focus: Focus(role: "AXTextField", label: "Name")) == (true, false))
        #expect(try await ask(#"type #7 "leeds\n""#) == (true, false))
    }

    @Test("A Gmail search for a word like compose is no draft")
    func gmailSearch() async throws {
        #expect(try await ask(#"open "https://mail.google.com/mail/u/0/#search/composer""#) == (true, false))
    }

    @Test("A switch is refused by its place as by its number, and an arrow never sets a slider")
    func settings() async throws {
        let toggle = ScreenReader.Hit(role: "AXSwitch", label: "Dark mode", window: "", pid: 1)
        #expect(try await ask("click 5 5", focus: Focus(under: toggle)) == (false, false))
        for role in ["AXSlider", "AXRadioButton", "AXPopUpButton"] {
            #expect(try await ask("press right", focus: Focus(role: role, label: "Volume")).ran == false)
        }
        #expect(try await ask("press right", focus: Focus(role: "AXWebArea")) == (true, false))
        #expect(try await ask("press tab", focus: Focus(role: "AXSlider", label: "Volume")) == (true, false))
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
