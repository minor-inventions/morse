import AppKit
import Carbon
import MorseCore

/// Something went wrong: say so, offer the fix, and watch for secure input.
extension AppModel {
    /// Something stopped a dictation: say so in the pill and the popover. `detail`
    /// (an error's own words) goes to the log only.
    func fail(_ problem: Problem, detail: String? = nil) {
        endConversation(.failed)
        currentProblem = problem
        phase = .problem
        status = problem.message
        // `detail` is an error's own description (never what the user said), public
        // so the log says why. Callers must keep it that way.
        log.error("\(problem.message, privacy: .public) \(detail ?? "", privacy: .public)")
        showPill()
    }

    /// Checks once a second whether secure input is on (a yes/no flag from macOS; it
    /// needs no permission and says nothing about what's typed), for the pill's lock,
    /// and whether a lone dictation key can still be heard.
    func watchSecureInput() {
        // AppModel lives as long as the app, so this loop does too.
        Task { [weak self] in
            while let self {
                // Only while idle: during a dictation the pill shows that instead.
                guard phase == .idle || phase == .problem || phase == .loading else {
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                let blocked = IsSecureEventInputEnabled()
                let now = blocked ? (NSWorkspace.shared.frontmostApplication?.localizedName ?? "") : nil
                if now != blockedBy {
                    log.notice("dictation key blocked by secure input: \(now != nil, privacy: .public)")
                    blockedBy = now
                    showPill()
                }
                checkKeyAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The fix button, in the pill or the popover: open the page that fixes it, and
    /// clear the problem.
    func fixProblem() {
        guard let fix = currentProblem?.fix?.action else { return }
        switch fix {
        case .systemSettings("Privacy_Accessibility"):
            // Morse is only in that page's list once macOS's own dialog has been shown.
            openAccessibility()
        case .systemSettings:
            if let url = fix.url { NSWorkspace.shared.open(url) }
        case .morseSettings(let section):
            // MorseCore names the section; an unknown name opens the first one.
            let known = SettingsView.Section(rawValue: section) ?? .shortcuts
            AppDefaults.shared.set(known.rawValue, forKey: "settingsSection")
            openSettings()
        }
        dismissProblem()
    }

    /// The pill's ✕: back to ready. The menu bar and popover clear too.
    func dismissProblem() {
        guard phase == .problem else { return }
        if speechModels.engine == nil {
            // Nothing to dictate with yet: say so, rather than "Ready".
            phase = .loading
            status = "No speech model loaded. Pick one in Settings → Speech."
        } else {
            phase = .idle
            status = "Ready. \(howTo)"
        }
    }
}
