import AppKit
import Carbon
import MorseDictation
import MorseShell

/// Something went wrong: say so, offer the fix, and watch for secure input.
extension AppModel {
    /// Something stopped a dictation: say so in the pill and the popover. `detail`
    /// (an error's own words) goes to the log only.
    func fail(_ problem: Problem, detail: String? = nil) {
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
        case Problem.Fix.accessibility:
            // It may have said something else instead: leave that showing.
            guard openAccessibility() else { return }
        case .systemSettings:
            if let url = fix.url { NSWorkspace.shared.open(url) }
        case .morseSettings(let section):
            // MorseDictation names the section; an unknown name opens the first one.
            openSettings(SettingsView.Section(rawValue: section) ?? .shortcuts)
        }
        dismissProblem()
    }

    /// The pill's ✕: back to ready. The menu bar and popover clear too.
    func dismissProblem() {
        apply(.dismissed)
    }

    /// Every finished load counts, whoever asked for it: launch, Setup, Settings or a retry.
    func followModelLoads() {
        let trace = speechModels.onLoad
        speechModels.onLoad = { [weak self] model in
            let finish = trace?(model)
            return { result in
                finish?(result)
                if let event = DictationReadiness.Event(result) { self?.apply(event) }
            }
        }
    }

    private func apply(_ event: DictationReadiness.Event) {
        let now = DictationReadiness(phase: phase, problem: currentProblem, hasModel: speechModels.engine != nil)
        let next = now.after(event)
        guard next != now else { return }
        if let problem = next.problem { return fail(problem, detail: speechModels.failure) }
        phase = next.phase
        // Nothing to dictate with yet: say so, rather than "Ready".
        status =
            next.hasModel
            ? "Ready. \(howTo)"
            : "No speech model loaded. Pick one in Settings → Dictation → Speech recognition."
    }
}
