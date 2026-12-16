import AVFoundation
import AppKit
import MorseCore
import MorseInsert
import MorseSpeech

/// Setup and permissions: the setup screen, the microphone and Accessibility, and the
/// first-run hint.
extension AppModel {
    /// Preferences key: macOS's own Accessibility dialog has been shown for pasting.
    static let askedForAccessibilityKey = "askedForAccessibility"

    /// The first paste without Accessibility shows macOS's dialog, once ever. After
    /// that the pill's Allow… opens the page, without a dialog on every dictation.
    func askForAccessibilityOnce() {
        guard !AppDefaults.shared.bool(forKey: Self.askedForAccessibilityKey) else { return }
        AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
        _ = Inserter.isAllowed(prompt: true)
    }

    /// At launch: someone who has never dictated, and never seen setup, gets it once.
    func startSetupAtLaunch() -> Bool {
        logGrants()
        removeLeftovers()
        guard !AppDefaults.snapshotting else { return false }
        let shown = AppDefaults.shared.bool(forKey: Self.setupShownKey)
        guard Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) else { return false }
        AppDefaults.shared.set(true, forKey: Self.setupShownKey)
        setupOpen = true
        log.notice("first launch: showing setup")
        return true
    }

    /// Once ever: the keys and models of the assistant extras cut on 2026-12-16 (`Leftovers`),
    /// and an assistant saved as Codex moves to a signed-in ChatGPT plan (`moveCutBrain`).
    /// Not in snapshot or live-test runs, which must leave the Mac as they found it.
    private func removeLeftovers() {
        let testing = AppDefaults.snapshotting || ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1"
        guard !testing, !removingLeftovers, Leftovers.due(AppDefaults.shared) else { return }
        removingLeftovers = true
        let keys = AppDefaults.providerKeys
        Task {
            var outcome = await Task.detached(priority: .utility) { Leftovers.remove(keys: keys) }.value
            let cut = assistant.cutBrain
            if !(await providers.moveCutBrain()) { outcome.complete = false }
            Leftovers.record(outcome, in: AppDefaults.shared)
            if outcome.removed > 0 {
                log.notice("launch: removed \(outcome.removed, privacy: .public) leftovers of cut features")
            }
            if let cut, assistant.cutBrain == nil, assistant.cloud == .chatGPT {
                log.notice("launch: moved the assistant from \(cut, privacy: .public) to ChatGPT")
            }
        }
    }

    /// What macOS has granted this build, for `just logs`, at launch: a build signed
    /// differently (another Mac's certificate, an ad-hoc signature) shows up here first.
    private func logGrants() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "allowed" : "not allowed"
        let paste = Inserter.isAllowed(prompt: false) ? "allowed" : "not allowed"
        log.notice("launch: microphone \(mic, privacy: .public), accessibility \(paste, privacy: .public)")
    }

    /// The microphone as the setup screen shows it.
    var micAccess: Setup.Mic {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Setup's Allow: macOS's microphone dialog, only from this button.
    func askForMic() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Setup's Open System Settings, and the pill's Allow…. The first time, macOS's own
    /// dialog: Morse is only in the Accessibility list once it has been shown, so this is
    /// what puts a switch there to turn on. After that, the page.
    func openAccessibility() {
        if !AppDefaults.shared.bool(forKey: Self.askedForAccessibilityKey) {
            AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
            if !Inserter.isAllowed(prompt: true) { return }
        }
        NSWorkspace.shared.open(Problem.Fix.accessibility.url!)
    }

    /// The microphone page, when it was turned off.
    func openMicSettings() {
        NSWorkspace.shared.open(Problem.Fix.microphone.url!)
    }

    /// The key to hold, for the first-run hint ("Hold ⌥Space and talk"); nil once the
    /// first dictation lands. The hold key, where hovering the line names the tap key.
    var hint: String? {
        guard !hasDictated else { return nil }
        return holdKey
    }

    /// The first dictation landed (pasted or copied): the hint goes for good.
    func dictated() {
        guard !hasDictated else { return }
        hasDictated = true
        AppDefaults.shared.set(true, forKey: Self.hasDictatedKey)
    }

    /// Whether the mic may record. The first time, macOS asks: that press doesn't
    /// record, and the pill says to try again once it's allowed.
    func micAllowed() -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            // Already asking: macOS's dialog is still up.
            guard currentProblem != .askedForMic else { return false }
            fail(.askedForMic)
            Task { [weak self] in
                let allowed = await AVCaptureDevice.requestAccess(for: .audio)
                guard let self, currentProblem == .askedForMic else { return }
                if allowed { dismissProblem() } else { fail(.micNotAllowed) }
            }
            return false
        default:
            fail(.micNotAllowed)
            return false
        }
    }
}
