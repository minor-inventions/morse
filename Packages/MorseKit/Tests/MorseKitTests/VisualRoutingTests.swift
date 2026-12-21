import MorseShell
import Testing

@Suite struct VisualRoutingTests {
    @Test func questionsAboutCurrentDrawing() {
        for entry in [VisualRoute.Entry.chat, .shortcut] {
            for question in [
                "Can you talk about the compressor in that drawing?",
                "Tell me more about server B", "What does that arrow mean?",
                "How does the piston work?", "Explain the diagram", "Why is the left wing blue?",
                "The drawing.", "Tell me what the third server does.",
                "Talk me through it", "What about the tail?", "Explain how the engine works in this drawing",
            ] {
                #expect(VisualRoute.choose(question, context: .drawing, entry: entry) == .explain)
                #expect(VisualRoute.choose(question, context: .fresh, entry: entry) != .explain)
                #expect(VisualRoute.choose(question, context: .ambiguous, entry: entry) != .explain)
            }
            #expect(VisualRoute.choose("Explain it then open Mail", context: .drawing, entry: entry) == .clarify)
            #expect(VisualRoute.choose("Where is the Save button?", context: .drawing, entry: entry) == .guide)
            #expect(VisualRoute.choose("Open Safari", context: .drawing, entry: entry) == .local)
        }
    }

    @Test func explanatoryDrawings() {
        for request in [
            "can you help me underatand and draw how an airplane works?",
            "Help me understand how an airplane works, and draw a clear labeled diagram.",
            "Explain flight with a diagram",
        ] {
            for entry in [VisualRoute.Entry.chat, .shortcut] {
                for context in [VisualRoute.Context.fresh, .drawing, .ambiguous] {
                    #expect(VisualRoute.choose(request, context: context, entry: entry) == .draw)
                }
            }
        }
    }

    @Test func frozenRequests() {
        let cases: [(VisualRoute, VisualRoute.Context, [String])] = [
            (
                .draw, .fresh,
                [
                    "Draw three servers behind a load balancer", "Sketch a family tree", "Diagram a water cycle",
                    "Draw a loop from A to B and back", "Chart 4, 0, −2 and 4 kg", "Sketch a request and response",
                    "Plot 7, 3 and 8 seconds", "Draw a diagram labelled “open Safari”",
                    "Map how a cache talks to a database", "Illustrate a fork and a join",
                ]
            ),
            (
                .edit, .drawing,
                [
                    "Take B offline", "Add a fourth server", "Rename A to West", "Reverse the arrows",
                    "Remove C from the picture", "Mark B healthy again", "Show traffic only to A",
                    "Label C “click Save”", "Put a cache before the balancer", "Swap A and C in the diagram",
                ]
            ),
            (
                .guide, .fresh,
                [
                    "Where is Export?", "Show me where to click Save", "Point at the share button",
                    "Highlight the Print button", "Circle the Downloads tab", "Draw attention to Export",
                    "Where do I change the font?", "Show me the sidebar toggle", "Which button starts recording?",
                    "Point to the chart menu",
                ]
            ),
            (
                .act, .fresh,
                [
                    "Draw this in Keynote", "Click Save", "Type the word diagram", "Make a new slide in Keynote",
                    "Paste the diagram into Pages", "Create a flowchart in Numbers", "Press Command S",
                    "Click the Draw tab", "Type “draw a server”", "Insert a chart in Numbers",
                ]
            ),
            (
                .local, .fresh,
                [
                    "Open Safari", "Open Notes", "Open Calculator", "Open Calendar", "Open Finder", "Open Mail",
                    "Open Preview", "Open Draw", "Open Maps", "Open Music",
                ]
            ),
            (
                .clarify, .ambiguous,
                [
                    "Take B down", "Restart B", "Delete B", "Disable B", "Move B to production", "Replace B",
                    "Disconnect B", "Remove B permanently", "Shut B off now", "Switch B to standby",
                ]
            ),
        ]
        for (route, context, prompts) in cases {
            for text in prompts {
                for entry in [VisualRoute.Entry.chat, .shortcut] {
                    #expect(VisualRoute.choose(text, context: context, entry: entry) == route)
                }
            }
        }
    }
}
