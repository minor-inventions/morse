import CoreGraphics
import Foundation
import MorseContext
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseOverlay

/// The capability registry:
/// each module's prompt, tag names and the parser agree, and the prompt is built in a fixed
/// order from what's available.
@Suite struct CapabilityTests {
    /// A tag of each name that its module reads.
    static let samples: [String: String] = [
        "point": #"point "Export button""#, "circle": #"circle 12 "Export""#, "highlight": #"highlight "Denied""#,
        "underline": #"underline "Total""#, "arrow": #"arrow "Export" "then Export""#,
        "label": #"label "Format" "PDF""#, "clear": "clear",
    ]

    @Test("Each module's prompt teaches exactly the tags it reads")
    func promptMatchesGrammar() {
        let facts = TurnFacts()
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
                let read = MarkParser.marks(sample) != nil
                #expect(read == capability.names.contains(name), "\(capability.id) reading \(name)")
            }
        }
    }

    @Test("Every brain gets marks")
    func availability() {
        #expect(Question(text: "q", capabilities: .standard).available.map(\.id) == ["marks"])
        #expect(Question(text: "q").available.isEmpty)
        #expect(AssistantPrompt.instructions(Question(text: "q")) == AssistantPrompt.core)
    }

    @Test("The prompt starts with the core and the always-on sections, the same with or without a screen")
    func stablePrefix() {
        let screen = Screen(app: "Safari", title: "Pricing", elements: [])
        let bare = AssistantPrompt.instructions(Question(text: "q", capabilities: .standard))
        let seen = AssistantPrompt.instructions(Question(text: "q", screen: screen, capabilities: .standard))
        #expect(bare == seen)
        #expect(bare.hasPrefix(AssistantPrompt.core + "\n\n" + MarksCapability.section))
    }

    @Test("Two registries are the same when they hold the same modules")
    func equality() {
        #expect(Capabilities.standard == .standard)
        #expect(Capabilities.standard != Capabilities())
    }
}
