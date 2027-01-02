import Foundation
import MorseContext
import MorseCore
import MorseText
import Testing

@testable import MorseDictation

@Suite struct FollowUpTests {
    @Test func verifyBeforeActing() throws {
        let last = "Meet Thursday at three."
        let spoken = "Actually, make that Friday at four."
        let intent = try #require(FollowUp.Intent.parse(spoken))
        let revised = try #require(FollowUp.correction(previous: last, intent: intent))
        #expect(FollowUp.plan(previous: last, spoken: spoken, intent: intent, verified: false) == .copy(revised.text))
        #expect(FollowUp.plan(previous: last, spoken: spoken, intent: intent, verified: true) == .replace(revised))
        #expect(
            FollowUp.plan(previous: last, spoken: spoken, intent: nil, verified: true)
                == .insert(prefix: " ", body: spoken))
        #expect(
            FollowUp.plan(previous: last, spoken: "Next", intent: nil, verified: false)
                == .insert(prefix: "", body: "Next"))
        #expect(
            FollowUp.plan(
                previous: last, spoken: "Morse new paragraph Next", intent: .paragraph("Next"), verified: true)
                == .insert(prefix: "\n\n", body: "Next"))
    }

    @Test func meeting() {
        let correction = FollowUp.correction(
            previous: "Let's meet Thursday at three.", spoken: "Actually, make that Friday at four.")
        #expect(correction?.text == "Let's meet Friday at four.")
        #expect(correction?.spelling == nil)
        #expect(
            FollowUp.correction(previous: " Meet at 3:00 PM!", spoken: "Actually make that 4:30 PM.")?.text
                == " Meet at 4:30 PM!")
        #expect(
            FollowUp.correction(previous: "See you tomorrow.", spoken: "Actually make that Monday.")?.text
                == "See you Monday.")
    }

    @Test func explicitLearning() throws {
        let folder = TestFolder()
        let words = UserWords(folder: folder.url)
        let change = try #require(
            FollowUp.correction(previous: " Ask Sara about café.", spoken: "Morse, replace Sara with Sarah."))
        #expect(change.text == " Ask Sarah about café.")
        let fix = try #require(change.spelling)
        #expect(words.load().entries.isEmpty)
        try words.learn(heard: fix.heard, written: fix.written, replacing: fix.heard)
        #expect(words.load().revise("Ask Sara").text == "Ask Sarah")
        try words.forget(heard: fix.heard)
        #expect(words.load().revise("Ask Sara").text == "Ask Sara")
    }

    @Test(arguments: [
        ("Ask Sara and Sara.", "Morse replace Sara with Sarah"),
        ("Ask Sarah.", "Morse replace Sara with Sam"),
        ("Save 3.", "Actually make that 4"),
        ("Meet Thursday.", "Actually make that shorter"),
        ("Meet Thursday.", "Make that Friday."),
        ("Please replace Sara.", "Replace Sara with Sarah."),
        ("Ask Sam.", "Morse replace Sam with Alex with Robin"),
    ])
    func ambiguous(previous: String, spoken: String) {
        #expect(FollowUp.correction(previous: previous, spoken: spoken) == nil)
    }

    @Test(arguments: [
        ("Hi.", "Next", " "), ("Hi ", "there", ""), ("a", ",", ""), ("(", "one", ""),
        ("café", "now", " "), ("你", "好", ""), ("🗓", "Tomorrow", " "),
    ])
    func spacing(previous: String, next: String, expected: String) {
        #expect(FollowUp.separator(after: previous, before: next) == expected)
    }

    @Test func contextualWords() async {
        let t3 = FrontApp(name: "T3 Code (Beta)", bundleID: "com.t3tools.t3code")
        let lookup = ProjectLookup(window: { _ in nil })
        let context = await Context.lookUp(
            t3, with: lookup, nearby: { NearbyText(field: "Review ClipboardRestore.swift") })
        #expect(context.place == .codeEditor)
        #expect(context.words.entries.contains { $0.written == "ClipboardRestore.swift" })
    }

    @Test func preserveCue() async throws {
        let command = "Actually, make that Friday at four."
        let pipeline = Pipeline(speech: FixedSpeech(text: command))
        let result = try await pipeline.run(
            [Float](repeating: 0.1, count: Audio.shortest),
            prepared: PreparedContext(Context()), mode: .clean, followUp: true)
        #expect(result.outcome == .paste(command))
        #expect(result.intent == .reschedule("Friday at four"))
        let first = try await pipeline.run(
            [Float](repeating: 0.1, count: Audio.shortest),
            prepared: PreparedContext(Context()), mode: .dictate)
        #expect(first.intent == nil)
        #expect(
            FollowUp.Intent.parse("Morse, new paragraph. Here’s the second point.")
                == .paragraph("Here’s the second point."))
        if case .failed = result.cleanup { Issue.record("Cue reached cleanup") }
    }

    @Test func safeReplacement() {
        let command = "Morse, replace Sara with Sarah."
        #expect(FollowUp.correction(previous: "- Sara\n- Sarasota", spoken: command)?.text == "- Sarah\n- Sarasota")
        #expect(FollowUp.correction(previous: "Sara\nSara", spoken: command) == nil)
        #expect(FollowUp.correction(previous: "Call Sarah.", spoken: "Morse replace Sarah with Sarah") == nil)
        #expect(FollowUp.Intent.route("Morse replace Sarah", in: .codeEditor) == .invalidReplacement)
        #expect(FollowUp.Intent.invalidReplacement.editsPrevious)
    }

    @Test(arguments: [Place.codeEditor, .aiChat])
    func promptsStayPrompts(_ place: Place) async throws {
        for text in [
            "Make it more reliable.", "Make this more accessible.", "Remove the last line of the file.",
            "Change the first sentence in the README.", "Can you turn this into a PR?", "Undo that.",
        ] {
            let result = try await Pipeline(speech: FixedSpeech(text: text)).run(
                [Float](repeating: 0.1, count: Audio.shortest), prepared: PreparedContext(Context(place: place)),
                mode: .dictate, followUp: true, allowInlineEdit: true)
            #expect(result.intent == nil)
            #expect(result.inlineRequest == nil)
            #expect(result.outcome == .paste(text))
        }
        #expect(FollowUp.Intent.route("Morse make that shorter.", in: place) == .request("make that shorter."))
        #expect(FollowUp.Intent.route("Morse, undo that.", in: place) == .undo)
    }

    @Test func undo() {
        #expect(FollowUp.Intent.route("Undo that.", in: .prose) == .undo)
        #expect(FollowUp.Intent.route("Morse undo my last edit.", in: .terminal) == nil)
        #expect(FollowUp.Intent.route("Undo that deployment.", in: .prose) == nil)
        let restore = FollowUp.Intent.revision(" Original.")
        #expect(
            FollowUp.plan(previous: " Edited.", spoken: "Undo that", intent: restore, verified: false)
                == .copy(" Original."))
        #expect(
            FollowUp.plan(previous: " Edited.", spoken: "Undo that", intent: restore, verified: true)
                == .replace(FollowUp(text: " Original.", spelling: nil)))
    }
}

extension FollowUpTests {
    @Test(arguments: [
        "Let's have our team meeting on Friday. Replace Friday with Monday.",
        "Let's have our team meeting on Friday, replace Friday with Monday.",
        "Let's have our team meeting on Friday replace Friday with Monday.",
        "Let's have our team meeting on Friday. Morse replace Friday with Monday.",
        "Let's have our team meeting on Friday. Morse, replace Friday with Monday.",
        "Let's have our team meeting on Friday, actually, make that Monday.",
        "Let's have our team meeting on Friday actually make that Monday.",
        "Let's have our team meeting on Friday. More replace Friday with Monday.",
        "Let's have our team meeting on Friday. Make that Monday.",
        "Let's have our team meeting on Friday. Actually, make that Monday.",
        "Let's have our team meeting on Friday Morse replace Friday with Monday.",
    ])
    func inlineCorrection(_ text: String) async throws {
        for place in [Place.prose, .codeEditor, .aiChat] {
            for previous in [false, true] {
                let result = try await Pipeline(speech: FixedSpeech(text: text)).run(
                    [Float](repeating: 0.1, count: Audio.shortest),
                    prepared: PreparedContext(Context(place: place)), mode: .clean,
                    followUp: previous, allowInlineEdit: true)
                #expect(result.outcome == .paste("Let's have our team meeting on Monday."))
                #expect(result.beforeCorrection == "Let's have our team meeting on Friday.")
                #expect(result.intent == nil)
                #expect(result.cleanup == nil)
            }
        }
    }

    @Test func bareReplacementScope() {
        let change = FollowUp.trailingCorrection("Email the red team. Replace red with blue.")
        #expect(change?.draft == "Email the red team.")
        #expect(change?.intent == .replace("red", with: "blue"))
        for place in [Place.prose, .codeEditor, .aiChat] {
            #expect(FollowUp.Intent.route("Replace Friday with Monday.", in: place) == nil)
        }
    }

    @Test func inlineBoundaries() async throws {
        for text in [
            "Morse, replace Friday with Monday.", "Actually, make that Monday.",
            "Friday and Friday. Morse replace Friday with Monday.",
            "Replace Friday with Monday.", "Friday and Friday. Replace Friday with Monday.",
            "Meet Friday. Replace Tuesday with Monday.", "Meet Friday. Can you replace Friday with Monday?",
            "Review Friday and replace Friday with Monday.", "Friday. Replace Friday with Monday. Then call me.",
            "Friday. Morse replace Friday with Monday. Then call me.",
            "He said “Morse, replace Friday with Monday.”", "Can Morse replace Friday with Monday?",
            "Friday more replace Friday with Monday.", "Friday. Make that more reliable.",
            "Meet Friday, actually make that more reliable.",
        ] {
            #expect(FollowUp.trailingCorrection(text) == nil)
        }
        let text = "Meet Friday. Morse replace Friday with Monday."
        for (place, allowed) in [(Place.terminal, true), (.prose, false), (.codeEditor, false)] {
            let result = try await Pipeline(speech: FixedSpeech(text: text)).run(
                [Float](repeating: 0.1, count: Audio.shortest),
                prepared: PreparedContext(Context(place: place)), mode: .dictate, allowInlineEdit: allowed)
            #expect(result.outcome == .paste(text))
            #expect(result.beforeCorrection == nil)
        }
    }
}
