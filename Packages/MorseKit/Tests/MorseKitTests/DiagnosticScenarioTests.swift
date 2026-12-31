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
        }
    }

    private struct Offline: Cleanup {
        let name = "Synthetic"
        func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
            throw CleanupError.offline
        }
    }
}
