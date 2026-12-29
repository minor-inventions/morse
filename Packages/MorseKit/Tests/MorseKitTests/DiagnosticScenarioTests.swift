import Foundation
import MorseContext
import MorseCore
import MorseModels
import MorseSpeech
import Testing

@testable import MorseDictation
@testable import MorseMacPaste
@testable import MorseShell

/// Only a closed set of synthetic inputs can cross from the diagnostics CLI.
@MainActor @Suite struct DiagnosticScenarioTests {
    enum Scenario: String, CaseIterable, Codable {
        case appChanged, appUnknown, postBlocked, accessibilityBlocked, focusMissing, retryAccess
        case digitalSilence, noWords, cleanupOffline, modelFailure
        case drawingQuestions
        case privacyBlock, providerTimeout, invalidDrawing, displayLoss, formatFallback, inputUnconfirmed
    }

    @Test func syntheticCases() async throws {
        let selection = ProcessInfo.processInfo.environment["MORSE_DIAGNOSTIC_CASES"]
        let cases =
            try selection.map { try JSONDecoder().decode([Scenario].self, from: Data($0.utf8)) }
            ?? Scenario.allCases
        #expect(!cases.isEmpty)
        for scenario in cases {
            try await run(scenario)
            if selection != nil { print("MORSE_CASE_RAN=\(scenario.rawValue)") }
        }
    }

    private func run(_ scenario: Scenario) async throws {
        let store = VisualDiagnostics()
        switch scenario {
        case .postBlocked, .accessibilityBlocked, .focusMissing:
            let focus: FocusedField.Focus = scenario == .focusMissing ? .missing : .role("AXTextField")
            let target = PasteTarget(pid: 41, secureInput: false, passwordField: false, focus: focus)
            let allowed = Inserter.canPaste(
                trusted: scenario != .accessibilityBlocked, postEvents: scenario != .postBlocked)
            let decision = target.decision(frontPID: 41, allowed: allowed)
            #expect(decision == (scenario == .focusMissing ? .copyForLater : .copy(.pasteNotAllowed)))
            #expect(
                DictationSession.pasteReason(decision)
                    == (scenario == .focusMissing ? .copyForLater : .permissionMissing))
        case .appChanged, .appUnknown:
            let target = PasteTarget(pid: 41, secureInput: false, passwordField: false)
            let decision = target.decision(frontPID: scenario == .appChanged ? 42 : nil, allowed: true)
            #expect(DictationSession.pasteReason(decision) == (scenario == .appChanged ? .appChanged : .appUnknown))
            #expect(target.decision(frontPID: 41, allowed: true) == .paste(41, concealed: false))
        case .retryAccess:
            var entry = PrivacyEntry()
            let first = entry.instructions(for: .accessibility, app: "Morse")
            #expect(entry.instructions(for: .accessibility, app: "Morse") != first)
            entry.granted(.accessibility)
            #expect(entry.instructions(for: .accessibility, app: "Morse") == first)
            #expect(Setup(mic: .allowed, accessibility: true).nextPermission == .practice)
        case .digitalSilence, .noWords:
            let samples = scenario == .digitalSilence ? [Float](repeating: 0, count: testTone.count) : testTone
            let result = try await Pipeline(speech: FixedSpeech(text: ""))
                .run(samples, context: Context(), mode: .dictate)
            #expect(result.outcome == .skip(scenario == .digitalSilence ? .micBlocked : .noWords))
        case .cleanupOffline:
            let text = "so um I think we should we should ship it today"
            let result = try await Pipeline(speech: FixedSpeech(text: text), cleanup: Offline())
                .run(testTone, context: Context(), mode: .clean)
            #expect(result.outcome == .paste(text))
            #expect(result.cleanup == .failed(.offline))
        case .modelFailure:
            let suite = "morse-synthetic-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let models = SpeechModels(defaults: defaults) { model, _ in
                if model == .verbatim { throw CleanupError.offline }
                return FixedSpeech(text: "")
            }
            await models.choose(.clean)
            await models.choose(.verbatim)
            #expect(models.active == .clean && models.failure != nil)
        case .drawingQuestions:
            var history = RecentDictations()
            let planner = ScriptedPlanner(pieces: ["The balancer sends requests to B."])
            let drawing = VisualAttachment(
                flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
            #expect(drawing.commit("Draw three servers behind a load balancer", into: &history))
            for question in ["Talk about server B", "What does that arrow mean?", "Explain the drawing"] {
                let context = VisualRoute.context(history: history.entries)
                #expect(VisualRoute.choose(question, context: context, entry: .chat) == .explain)
                let reply = await VisualSession.explainDrawing(
                    question, visual: drawing, revision: drawing.flow.revision, selected: nil, planner: planner,
                    allowed: { true })
                #expect(reply != nil)
            }
            #expect(planner.asked.withLock { $0.count == 3 && $0.allSatisfy { $0.frame == nil } })
        case .privacyBlock, .providerTimeout, .invalidDrawing:
            let trace = store.begin(route: .draw, chat: true)
            let planner = ScriptedPlanner { _ in
                AsyncThrowingStream { stream in
                    if scenario == .providerTimeout { stream.finish(throwing: AssistantError.timeout); return }
                    stream.yield("invalid")
                    stream.finish()
                }
            }
            let result = await VisualSession().respond(
                "Draw a diagram", entry: .chat, context: .fresh, history: .init(),
                planner: planner, allowed: { scenario != .privacyBlock }, trace: trace)
            guard case .fallback = result else { Issue.record("Expected fallback"); return }
            let events = try #require(store.records.first).events
            if scenario == .privacyBlock {
                #expect(events.last?.code == .blocked)
                #expect(!events.contains { $0.stage == .generation })
            } else if scenario == .providerTimeout {
                #expect(events.last?.code == .timeout)
            } else {
                #expect(events.filter { $0.stage == .validation }.count == 2)
            }
        case .displayLoss, .formatFallback:
            let trace = store.begin(route: .draw)
            if scenario == .formatFallback { trace.event(.spatial, .switchedFormat) }
            trace.finish(.committed)
            if scenario == .displayLoss { trace.displayFailed() }
            #expect(store.records.first?.outcome == .degraded)
        case .inputUnconfirmed:
            store.begin(feature: .assistant).assistantFailed("AgentError.inputUnconfirmed")
            #expect(store.records.first?.events.last?.code == .inputUnconfirmed)
            #expect(store.records.first?.outcome == .failed)
        }
    }

    private struct Offline: Cleanup {
        let name = "Synthetic"
        func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
            throw CleanupError.offline
        }
    }
}
