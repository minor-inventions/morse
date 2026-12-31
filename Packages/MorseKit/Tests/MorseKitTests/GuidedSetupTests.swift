import Foundation
import MorseShell
import Testing

@testable import MorseDictation
@testable import MorseMacPaste

@Suite struct GuidedSetupTests {
    @Test func practiceOnlyAdvancesAfterALiveGrant() {
        var setup = Setup()
        setup.refresh(mic: .notAsked, accessibility: true)
        setup.request(.microphone)
        setup.refresh(mic: .denied, accessibility: true)
        #expect(!setup.justCompleted && setup.waiting(for: .microphone))
        #expect(setup.nextPermission == .microphone)
        setup.refresh(mic: .allowed, accessibility: true)
        #expect(setup.justCompleted && setup.pending == nil)
        #expect(setup.nextPermission == .practice)
    }

    @Test func revocationAsksAgain() {
        var setup = Setup()
        setup.refresh(mic: .denied, accessibility: true)
        #expect(setup.missing == .microphone)
        setup.request(.accessibility)
        #expect(setup.pending == nil)
        setup.request(.microphone)
        setup.refresh(mic: .allowed, accessibility: true)
        #expect(setup.nextPermission == .practice)
        setup.refresh(mic: .allowed, accessibility: false)
        #expect(setup.missing == .accessibility && !setup.justCompleted)
    }

    @Test func interruptedAccess() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var setup = Setup()
        setup.request(.accessibility)
        #expect(setup.offersReopen(for: .accessibility))
        setup.saveOnQuit(in: defaults)
        var restored = try #require(Setup.resume(in: defaults))
        #expect(restored.recovered == .accessibility)
        #expect(!restored.offersReopen(for: .accessibility))
        restored.saveOnQuit(in: defaults)
        #expect(Setup.resume(in: defaults) == nil)
        restored.refresh(mic: .allowed, accessibility: true)
        #expect(restored.recovered == nil && restored.missing == nil)
    }

    @Test func legacyRestart() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        Setup.requestResume(in: defaults)
        #expect(Setup.resume(in: defaults)?.recovered == .accessibility)
        #expect(Setup.resume(in: defaults) == nil)
    }

    @Test(
        "A setup interrupted at Mac control in an earlier version just starts over", arguments: ["screen", "control"])
    func retiredCheckpoint(_ saved: String) throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(saved, forKey: "interruptedMacSetup")
        #expect(Setup.resume(in: defaults) == nil)
        #expect(defaults.string(forKey: "interruptedMacSetup") == nil)
    }

    @MainActor @Test func staleTrustDoesNotAllowPractice() {
        var setup = Setup()
        setup.refresh(mic: .allowed, accessibility: true)
        #expect(setup.missing == nil)
        let revoked = Inserter.canPaste(trusted: true, postEvents: false)
        setup.refresh(mic: .allowed, accessibility: revoked)
        #expect(!setup.allowed(.accessibility))
        #expect(setup.missing == .accessibility)
        #expect(!setup.justCompleted)
    }
}
