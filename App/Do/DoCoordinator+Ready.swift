import AppKit
import MorseContext
import MorseDo
import MorseModels
import os

/// Getting ready for a request: whether it can run, and, while the user talks, the planner's
/// connection and the first look, so the first step doesn't wait for them.
extension DoCoordinator {
    /// Whether a request can run now (a planner, the driver, Accessibility, Screen Recording
    /// asked once), or why not, said before the user speaks or sends.
    func ready(_ model: AppModel) -> Refusal? {
        // What can't work is said before the user speaks, not after.
        do {
            planner = try model.assistant.makePlanner()
        } catch let error as AssistantError {
            return Refusal(error.spoken(provider: model.assistant.cloud.name))
        } catch {
            return Refusal(
                "Pick a model for the assistant in Settings",
                detail: "Do it plans with ChatGPT, OpenAI or Anthropic: pick one in Settings → Assistant.")
        }
        drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        if !drive, !CuaHelper.bundledVerified {
            return Refusal(
                "Background mode needs Cua Driver",
                detail: "Background mode needs Morse's Cua Driver helper: turn on Drive mode instead.")
        }
        guard AXIsProcessTrusted() else {
            return Refusal("Allow Accessibility in System Settings")
        }
        // Asked once, before the first request, so no run overlaps System Settings. Without
        // it the planner works from the app's controls. Morse reopens once it's switched on.
        if !ScreenFrame.isAllowed, !AppDefaults.shared.bool(forKey: Self.askedScreenKey) {
            AppDefaults.shared.set(true, forKey: Self.askedScreenKey)
            model.openScreenRecording()
            return Refusal(
                "Allow Screen Recording, then try again",
                detail: "Allow Screen Recording so Morse can see the screen, then try again.")
        }
        return nil
    }

    /// While the user talks: the planner's connection opens and the first look starts, so
    /// neither waits until they let go.
    func getReady() {
        lookAhead?.cancel()
        lookAhead = LookAhead(MacObserver())
        guard let planner else { return }
        let log = log
        Task.detached {
            // A time only.
            if let took = await planner.warm() {
                log.info("do: planner connection open in \(Int(took / .milliseconds(1)), privacy: .public) ms")
            }
        }
    }

    func dropLook() {
        lookAhead?.cancel()
        lookAhead = nil
    }

    /// `just live-do` launches Morse with MORSE_LIVE_TRACE naming a file in its own temporary
    /// folder, for each request's steps in words (`LiveTrace`). Debug and live-test builds only.
    func liveTrace() -> LiveTrace? {
        #if DEBUG || LIVE_TEST
            let environment = ProcessInfo.processInfo.environment
            guard environment["MORSE_LIVE_TEST"] == "1", let path = environment["MORSE_LIVE_TRACE"], !path.isEmpty
            else { return nil }
            return LiveTrace(url: URL(fileURLWithPath: path))
        #else
            return nil
        #endif
    }
}
