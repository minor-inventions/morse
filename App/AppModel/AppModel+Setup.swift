import AVFoundation
import AppKit
import MorseContext
import MorseCore
import MorseDictation
import MorseMacPaste
import MorseShell
import MorseSpeech

/// Setup and permissions: the setup screen, the microphone and Accessibility, and the
/// first-run hint.
extension AppModel {
    /// Preferences key: macOS's own Accessibility dialog has been shown for pasting.
    static let askedForAccessibilityKey = "askedForAccessibility"

    /// The first paste without Accessibility opens the page with the drag panel, once ever.
    /// After that the pill's Allow… does, without opening Settings on every dictation.
    func askForAccessibilityOnce() {
        guard !AppDefaults.shared.bool(forKey: Self.askedForAccessibilityKey) else { return }
        openAccessibility()
    }

    /// At launch: someone who has never dictated, and never seen setup, gets it once.
    func startSetupAtLaunch() -> Bool {
        guard AppDefaults.launch.acceptsInput else { return false }
        logGrants()
        removeLeftovers()
        if let resumed = Setup.resume(in: AppDefaults.shared) {
            log.notice("setup: resuming after permission restart")
            diagnostics.signal(
                .onboarding, resumed.recovered == .screenRecording ? .screen : .accessibility,
                .resumed, outcome: .passedThrough)
            if AppDefaults.shared.string(forKey: MainWindow.pageKey) == MainView.Page.settings.rawValue {
                MainWindow.settings.presentSetup()
            }
            beginSetup(resumed)
            return true
        }
        #if DEBUG
            if ProcessInfo.processInfo.environment["MORSE_TEST_REOPEN"] == "screen-setup" {
                // Exercise the actual termination checkpoint without changing any permissions.
                var interrupted = Setup(mode: .computer)
                interrupted.request(.screenRecording)
                beginSetup(interrupted)
                log.notice("test: reopening from Screen Recording setup")
                reopenWhenIdle()
                return true
            }
            if ProcessInfo.processInfo.environment["MORSE_SHOW_SETUP"] == "1" {
                beginSetup()
                return true
            }
        #endif
        let shown = AppDefaults.shared.bool(forKey: Self.setupShownKey)
        guard Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) else { return false }
        AppDefaults.shared.set(true, forKey: Self.setupShownKey)
        beginSetup()
        log.notice("first launch: showing setup")
        return true
    }

    func beginSetup(_ access: Setup? = nil) {
        setupStart = access == nil ? .welcome : nil
        if let access { setupAccess = access } else { setupAccess.select(.computer) }
        refreshSetup()
        setupOpen = true
    }

    private var setupAccessibility: Bool {
        // Trust can remain cached after revocation. Also verify that macOS accepts key events.
        Inserter.isAllowed(prompt: false)
    }

    func refreshSetup() {
        var access = setupAccess
        access.refresh(
            mic: micAccess, accessibility: setupAccessibility,
            screen: access.mode == .computer ? ScreenFrame.isAllowed : access.screen)
        if setupAccess != access { setupAccess = access }
    }

    func allowInSetup(_ page: PrivacyPage) {
        guard setupOpen, !AppDefaults.snapshotting else { return }
        refreshSetup()
        guard setupAccess.required.contains(page), !setupAccess.allowed(page) else { return }
        privacyHelper.close()
        if page.takesDrag && PrivacyEntry.isTranslocated(Bundle.main.bundlePath) {
            fail(.notInApplications)
            return
        }
        setupAccess.request(page)
        if page == .screenRecording {
            diagnostics.signal(.onboarding, .screen, .waiting, outcome: .passedThrough)
        } else {
            diagnostics.setupPage(page == .microphone ? .microphone : .accessibility)
        }
        if page == .microphone && micAccess == .notAsked {
            Task { await askForMic() }
            return
        }
        if page == .accessibility { AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey) }
        showPrivacyPage(
            page, inSetup: true,
            granted: { [weak self] in
                guard let self else { return false }
                switch page {
                case .accessibility: return setupAccessibility
                case .screenRecording: return ScreenFrame.isAllowed
                case .microphone: return micAccess == .allowed
                }
            }
        ) { [weak self] in
            self?.refreshSetup()
            guard !page.reopens, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == SettingsWindow.bundleID
            else { return }
            NSApp.activate()
            MainWindow.window?.makeKeyAndOrderFront(nil)
        }
    }

    /// Once ever: the keys and models of the assistant extras cut on 2026-12-16 (`Leftovers`),
    /// and an assistant saved as Codex moves to a signed-in ChatGPT plan (`moveCutBrain`).
    /// Qwen3 1.7B goes once nothing uses it, and Decider Flash and Ask's debug snapshots once,
    /// each behind its own flag.
    /// Not in snapshot or live-test runs, which must leave the Mac as they found it.
    private func removeLeftovers() {
        let testing = AppDefaults.snapshotting || ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1"
        guard !testing else { return }
        if Leftovers.removeReplacedText(inUse: providers.usesDownloadedText, defaults: AppDefaults.shared).removed > 0 {
            log.notice("launch: removed Qwen3 1.7B, which Gemma 4 E2B replaced")
        }
        if Leftovers.removeDecider(defaults: AppDefaults.shared).removed > 0 {
            log.notice("launch: removed Decider Flash, the decision model on this Mac that was cut")
        }
        if Leftovers.removeAskDebug(defaults: AppDefaults.shared).removed > 0 {
            log.notice("launch: removed the old assistant's debug snapshots")
        }
        Task.detached(priority: .utility) { [log] in
            let removed = Leftovers.removePartialDownloads()
            if removed > 0 { log.notice("launch: removed \(removed, privacy: .public) unfinished model downloads") }
        }
        guard !removingLeftovers, Leftovers.due(AppDefaults.shared) else { return }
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
        let grants = Inserter.grants
        recordGrants(trusted: grants.trusted, keys: grants.postEvents)
        let paste = grants.trusted && grants.postEvents ? "allowed" : "not allowed"
        log.notice(
            "launch: microphone \(mic, privacy: .public), accessibility \(paste, privacy: .public) (trusted \(grants.trusted, privacy: .public), keys \(grants.postEvents, privacy: .public))"
        )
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
        guard AppDefaults.launch.acceptsInput else { return }
        let allowed = await AVCaptureDevice.requestAccess(for: .audio)
        diagnostics.signal(
            .permissions, .microphone, allowed ? .granted : .denied, outcome: allowed ? .committed : .failed)
    }

    /// Setup's Open Accessibility, and the pill's Allow…: the page, with Morse's icon beside
    /// it to drag into the list. False when it said something else instead.
    @discardableResult
    func openAccessibility() -> Bool {
        AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
        if Inserter.isAllowed(prompt: false) {
            NSWorkspace.shared.open(PrivacyPage.accessibility.url)
            return true
        }
        if PrivacyEntry.isTranslocated(Bundle.main.bundlePath) {
            fail(.notInApplications)
            return false
        }
        showPrivacyPage(.accessibility) { Inserter.isAllowed(prompt: false) }
        return true
    }

    /// Screen Recording, for Do it: the page and the drag panel. True if
    /// it's already allowed.
    @discardableResult
    func openScreenRecording() -> Bool {
        if ScreenFrame.isAllowed { return true }
        if PrivacyEntry.isTranslocated(Bundle.main.bundlePath) {
            fail(.notInApplications)
            return false
        }
        showPrivacyPage(.screenRecording, granted: { ScreenFrame.isAllowed }) { [weak self] in
            self?.reopenWhenIdle()
        }
        return false
    }

    /// Screen Recording takes effect only in a new Morse. Once nothing is in progress (a take
    /// or a Do it request finishes first), Morse quits and opens itself again.
    /// Settings are already saved; macOS's own Quit & Reopen does the same if it comes first.
    func reopenWhenIdle(resumeSetup: Bool = false) {
        guard !AppDefaults.snapshotting else { return }
        Task { [weak self] in
            while let self, ![.idle, .problem, .loading].contains(phase) || doing.visible {
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard let self else { return }
            log.notice("reopening to refresh permissions")
            let path = Bundle.main.bundlePath
            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
            // Waits for this Morse to be gone, then opens the same copy again. `open` hands its
            // environment to the new copy: drop the test hook's, or it reopens forever.
            reopen.arguments = [
                "-c",
                "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.1; done; exec /usr/bin/env -u MORSE_TEST_REOPEN /usr/bin/open \"$0\"",
                path,
            ]
            do {
                try reopen.run()
            } catch {
                return log.error("couldn't reopen: \(error.localizedDescription, privacy: .public)")
            }
            if resumeSetup { Setup.requestResume(in: AppDefaults.shared) }
            // AppKit waits in a nested run loop for our delegate's async cleanup.
            // Leave this main-queue task first so the cleanup can run.
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        }
    }

    /// A pending grant may only become visible after relaunch. Leave the switch intact.
    private func showPrivacyPage(
        _ page: PrivacyPage, inSetup: Bool = false, granted: @escaping @MainActor () -> Bool,
        then: (@MainActor () -> Void)? = nil
    ) {
        NSWorkspace.shared.open(page.url)
        let stage: VisualDiagnostics.Stage =
            switch page {
            case .accessibility: .accessibility
            case .screenRecording: .screen
            case .microphone: .microphone
            }
        diagnostics.signal(.permissions, stage, .requested, outcome: .passedThrough)
        let reopen: (@MainActor () -> Void)? =
            if inSetup && setupAccess.offersReopen(for: page) {
                { [weak self] in self?.reopenWhenIdle() }
            } else { nil }
        privacyHelper.show(page, reopen: reopen, recovery: inSetup && setupAccess.recovered == page, granted: granted) {
            [weak self] in
            self?.diagnostics.signal(.permissions, stage, .granted, outcome: .committed)
            then?()
        }
    }

    /// Bring the real pill into the handoff, even when replaying setup.
    func highlightDictationPill() {
        guard phase == .idle else { return }
        setupReminder?.cancel()
        setupReminder = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.setupReminder = nil
            self?.showPill()
        }
        showPill()
    }

    var hint: String? {
        guard (!setupOpen && !hasDictated) || setupReminder != nil else { return nil }
        return holdKey ?? activeKeys.tapKey?.label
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
        guard AppDefaults.launch.acceptsInput else { return false }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            // Already asking: macOS's dialog is still up.
            guard currentProblem != .askedForMic else { return false }
            fail(.askedForMic)
            Task { [weak self] in
                let allowed = await AVCaptureDevice.requestAccess(for: .audio)
                self?.diagnostics.signal(
                    .permissions, .microphone, allowed ? .granted : .denied, outcome: allowed ? .committed : .failed)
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
