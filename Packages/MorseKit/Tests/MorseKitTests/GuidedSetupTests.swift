import Foundation
import MorseShell
import Testing

@testable import MorseDictation
@testable import MorseMacPaste

@Suite struct GuidedSetupTests {
    @Test func calculatorPracticeNeedsNoGrants() {
        var setup = Setup(mode: .computer)
        setup.refresh(mic: .denied, accessibility: false, screen: false)
        #expect(setup.nextPermission == .macPractice)
        #expect(!setup.justCompleted && setup.missing == .accessibility)
        setup.select(.dictation)
        #expect(setup.nextPermission == .microphone)
    }

    @Test func practiceOnlyAdvancesAfterALiveGrant() {
        var setup = Setup(mode: .computer)
        setup.refresh(mic: .notAsked, accessibility: false, screen: true)
        setup.request(.accessibility)
        setup.refresh(mic: .notAsked, accessibility: false, screen: true)
        #expect(!setup.justCompleted)
        setup.refresh(mic: .notAsked, accessibility: true, screen: true)
        #expect(setup.justCompleted)
        #expect(setup.nextPermission == .macPractice)
        setup.refresh(mic: .notAsked, accessibility: true, screen: false)
        #expect(!setup.justCompleted)
        setup.select(.dictation)
        setup.request(.microphone)
        setup.refresh(mic: .denied, accessibility: true, screen: false)
        #expect(!setup.justCompleted)
        setup.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(setup.justCompleted)
        setup.select(.computer)
        #expect(!setup.justCompleted)
    }

    @Test func legacyRestartAndAbandonedRequests() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        Setup.requestResume(in: defaults)
        var restored = try #require(Setup.resume(in: defaults))
        #expect(restored.mode == .dictation)
        #expect(restored.recovered == .accessibility)
        restored.request(.accessibility)
        restored.select(.computer)
        restored.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults) == nil)
    }

    @Test func separatePathsAndRevocation() {
        var setup = Setup(mode: .computer)
        #expect(setup.required == [.accessibility, .screenRecording])
        setup.refresh(mic: .denied, accessibility: true, screen: true)
        #expect(setup.nextPermission == .macPractice)
        setup.select(.dictation)
        #expect(setup.missing == .microphone)
        setup.request(.screenRecording)
        #expect(setup.pending == nil)
        setup.request(.microphone)
        setup.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(setup.pending == nil)
        #expect(setup.nextPermission == .practice)
        setup.refresh(mic: .allowed, accessibility: false, screen: false)
        #expect(setup.missing == .accessibility)
    }

    @Test func switchDoesNotGrantOrForgetRestart() {
        var setup = Setup(mode: .computer)
        setup.request(.screenRecording)
        setup.refresh(mic: .allowed, accessibility: false, screen: false)
        #expect(!setup.restartNeeded)
        setup.refresh(mic: .allowed, accessibility: false, screen: true)
        #expect(setup.restartNeeded)
        #expect(!setup.allowed(.screenRecording))
        setup.select(.dictation)
        #expect(setup.pending == nil)
        setup.refresh(mic: .allowed, accessibility: true, screen: true)
        #expect(setup.nextPermission == .practice)
        setup.select(.computer)
        #expect(setup.missing == .screenRecording)
        setup.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(!setup.restartNeeded)
    }

    @Test(arguments: [Setup.Mode.computer, .dictation])
    func interruptedAccess(mode: Setup.Mode) throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup(mode: mode)
        setup.request(.accessibility)
        setup.saveOnQuit(in: defaults)
        var restored = try #require(Setup.resume(in: defaults))
        #expect(restored.mode == mode)
        #expect(restored.recovered == .accessibility)
        restored.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults) == nil)
        restored.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(restored.recovered == nil)
        #expect(restored.missing == (mode == .computer ? .screenRecording : nil))
    }

    @Test(arguments: [false, true])
    func systemQuitBeforeOrAfterPreflight(observed: Bool) throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup(mode: .computer)
        setup.request(.screenRecording)
        setup.refresh(mic: .denied, accessibility: true, screen: observed)
        setup.saveOnQuit(in: defaults)
        var restored = try #require(Setup.resume(in: defaults))
        #expect(!restored.allowed(.accessibility))
        restored.refresh(mic: .denied, accessibility: true, screen: true)
        #expect(restored.nextPermission == .macPractice)
        #expect(!restored.restartNeeded)
        #expect(Setup.resume(in: defaults) == nil)
    }

    @Test(arguments: [false, true])
    func screenRestartSurvivesOpeningAccessibility(accessibility: Bool) throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup(mode: .computer)
        setup.request(.screenRecording)
        setup.request(.accessibility)
        setup.refresh(mic: .notAsked, accessibility: accessibility, screen: false)
        #expect(setup.pending == (accessibility ? nil : .accessibility))
        setup.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults)?.recovered == .screenRecording)

        setup.refresh(mic: .notAsked, accessibility: accessibility, screen: true)
        #expect(setup.restartNeeded)
        #expect(!setup.allowed(.screenRecording))
        #expect(!setup.justCompleted)
        setup.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults)?.recovered == .screenRecording)
    }

    @MainActor @Test(arguments: [Setup.Mode.computer, .dictation])
    func staleTrustDoesNotAllowPractice(mode: Setup.Mode) {
        var setup = Setup(mode: mode)
        setup.refresh(mic: .allowed, accessibility: true, screen: true)
        #expect(setup.missing == nil)
        let revoked = Inserter.canPaste(trusted: true, postEvents: false)
        setup.refresh(mic: .allowed, accessibility: revoked, screen: true)
        #expect(!setup.allowed(.accessibility))
        #expect(setup.missing == .accessibility)
        #expect(!setup.justCompleted)
    }

    @Test func recoveredScreenRetryCanReopenBeforePreflightChanges() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup(mode: .computer)
        setup.request(.screenRecording)
        setup.saveOnQuit(in: defaults)
        var restored = try #require(Setup.resume(in: defaults))
        restored.refresh(mic: .notAsked, accessibility: false, screen: false)
        #expect(!restored.offersReopen(for: .screenRecording))
        restored.request(.screenRecording)
        #expect(restored.recovered == .screenRecording)
        #expect(restored.offersReopen(for: .screenRecording))
        restored.request(.accessibility)
        restored.refresh(mic: .notAsked, accessibility: true, screen: false)
        #expect(restored.offersReopen(for: .screenRecording))
        #expect(!restored.restartNeeded)
        restored.saveOnQuit(in: defaults)
        var verified = try #require(Setup.resume(in: defaults))
        verified.refresh(mic: .notAsked, accessibility: true, screen: true)
        #expect(verified.missing == nil)
        #expect(verified.recovered == nil)
        #expect(!verified.offersReopen(for: .screenRecording))
    }

    @Test func screenRequestSurvivesModeChangeWithoutInterruptingDictation() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup(mode: .computer)
        setup.request(.screenRecording)
        setup.select(.dictation)
        setup.refresh(mic: .allowed, accessibility: true, screen: false)
        #expect(setup.nextPermission == .practice)
        setup.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults) == nil)
        setup.select(.computer)
        setup.refresh(mic: .allowed, accessibility: true, screen: true)
        #expect(setup.restartNeeded)
        #expect(setup.missing == .screenRecording)
    }
}
