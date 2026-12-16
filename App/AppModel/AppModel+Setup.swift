import AVFoundation
import AppKit
import MorseContext
import MorseCore
import MorseInsert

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
        logGrants()
        guard !AppDefaults.snapshotting else { return false }
        let shown = AppDefaults.shared.bool(forKey: Self.setupShownKey)
        guard Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) else { return false }
        AppDefaults.shared.set(true, forKey: Self.setupShownKey)
        setupOpen = true
        log.notice("first launch: showing setup")
        return true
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

    /// Screen Recording, for pictures and Control: the page and the drag panel. True if
    /// it's already allowed.
    @discardableResult
    func openScreenRecording() -> Bool {
        if ScreenPicture.isAllowed { return true }
        showPrivacyPage(.screenRecording) { ScreenPicture.isAllowed }
        return false
    }

    /// The microphone page, when it was turned off: no drag there, only the switch.
    func openMicSettings() {
        showPrivacyPage(.microphone) { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    }

    /// Opens `page` with the panel beside System Settings, until `granted`. Morse's own old row
    /// in that list goes first: one switched on for a Morse signed differently (a development
    /// build) keeps saying no however often it's switched (`PrivacyEntry`).
    private func showPrivacyPage(_ page: PrivacyPage, granted: @escaping @MainActor () -> Bool) {
        var forgot = true
        if let list = page.list {
            forgot = PrivacyEntry.forget(list, bundleID: Bundle.main.bundleIdentifier)
            log.notice("\(list.rawValue, privacy: .public): old row forgotten: \(forgot, privacy: .public)")
        }
        NSWorkspace.shared.open(page.url)
        privacyHelper.show(page, line: page.line(forgotOld: forgot), granted: granted)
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
