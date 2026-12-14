import CoreGraphics
import Foundation
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseOverlay

/// The capability registry (docs/adr/0038-the-brain-picks-what-to-do-inside-a-turn-from-a.md):
/// each module's prompt, tag names and reader agree, and the prompt is built in a fixed order
/// from what's available.
@Suite struct CapabilityTests {
    /// A tag of each name that its module reads.
    static let samples: [String: String] = [
        "guide": "guide", "progressed": "progressed", "complete": "complete", "handoff": "handoff",
        "point": #"point "Export button""#, "circle": #"circle 12 "Export""#, "highlight": #"highlight "Denied""#,
        "underline": #"underline "Total""#, "arrow": #"arrow "Export" "then Export""#,
        "label": #"label "Format" "PDF""#, "clear": "clear", "board": #"board flow "How""#,
        "node": #"node a "Tokens""#, "edge": "edge a b", "event": #"event 1957 "Sputnik""#,
        "columns": #"columns "A" "B""#, "row": #"row "Setup" "a file" "a server""#, "bar": #"bar "2024" 12.5"#,
        "focus": "focus a", "canvas": #"canvas "A title""#, "step": "step 2",
    ]

    @Test("Each module's prompt teaches exactly the tags it reads")
    func promptMatchesGrammar() {
        let facts = TurnFacts(cloud: true)
        for capability in ShowCapabilities.all {
            let prompt = capability.prompt(facts)
            let taught = Set(prompt.matches(of: /\[\[([a-z]+)/).map { String($0.1) })
            #expect(taught == Set(capability.names), "\(capability.id)")
        }
    }

    @Test("Each tag name belongs to one module, which reads it and nothing else's")
    func namesAreOwned() {
        let names = ShowCapabilities.all.flatMap(\.names)
        #expect(Set(names).count == names.count)
        #expect(Set(names) == Set(Self.samples.keys))
        for capability in ShowCapabilities.all {
            for (name, sample) in Self.samples {
                let read = capability.read(sample) != nil
                #expect(read == capability.names.contains(name), "\(capability.id) reading \(name)")
            }
        }
    }

    @Test("The registry reads every tag as the parser's own reader did")
    func sameReader() {
        for sample in Self.samples.values + ["nonsense here", "circle", #"board pie "x""#, "step 0", "pass"] {
            #expect(ShowCapabilities.read(sample) == MarkParser.marksAndTags(sample), "\(sample)")
        }
    }

    @Test("A brain on this Mac gets marks and the board; a cloud brain marks and the canvas")
    func availability() {
        let local = Question(text: "q", capabilities: .standard(cloud: false))
        let cloud = Question(text: "q", capabilities: .standard(cloud: true))
        #expect(local.available.map(\.id) == ["marks", "guidance", "board"])
        #expect(cloud.available.map(\.id) == ["marks", "guidance", "canvas"])
        #expect(cloud.offers("canvas") && !local.offers("canvas"))
        #expect(Question(text: "q").available.isEmpty)
        #expect(AssistantPrompt.instructions(Question(text: "q")) == AssistantPrompt.core)
    }

    @Test("The prompt starts with the core and the always-on sections, the same with or without a screen")
    func stablePrefix() {
        let screen = Screen(app: "Safari", title: "Pricing", elements: [])
        for cloud in [false, true] {
            let bare = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard(cloud: cloud)))
            let seen = AssistantPrompt.instructions(
                Question(text: "q", screen: screen, capabilities: .standard(cloud: cloud)))
            #expect(bare == seen)
            #expect(bare.hasPrefix(AssistantPrompt.core + "\n\n" + MarksCapability.section + "\n\n"))
        }
    }

    @Test("Only a question that may write a page gets room for one")
    func longAnswers() {
        let assistant = AnthropicAssistant(model: "m", key: "k")
        let local = assistant.body(Question(text: "q", capabilities: .standard(cloud: false)))
        let cloud = assistant.body(Question(text: "q", capabilities: .standard(cloud: true)))
        #expect(local["max_tokens"] as? Int == 1024)
        #expect(cloud["max_tokens"] as? Int == 4096)
    }

    @Test("Two registries are the same when they hold the same modules for the same brain")
    func equality() {
        #expect(Capabilities.standard(cloud: true) == .standard(cloud: true))
        #expect(Capabilities.standard(cloud: true) != .standard(cloud: false))
        #expect(Capabilities.standard(cloud: true) != Capabilities([MarksCapability()], cloud: true))
    }
}
