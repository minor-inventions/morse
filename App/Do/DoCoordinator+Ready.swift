import AppKit
import MorseContext
import MorseDo
import MorseModels
import MorseShell
import os

extension DoCoordinator {
    func ready(_ model: AppModel, computer: Bool = true) -> Refusal? {
        do {
            planner = try model.assistant.makePlanner()
        } catch let error as AssistantError {
            model.diagnostics.signal(.assistant, .planner, .failure(error))
            return Refusal(error.spoken(provider: model.assistant.cloud.name))
        } catch {
            model.diagnostics.signal(.assistant, .planner, .notSetUp)
            return Refusal(
                "Pick a model for the assistant in Settings",
                detail: "Pick a model in Settings → Assistant before using Do it.")
        }
        drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        return computer ? computerReady(model) : nil
    }

    /// `input` is false for a question, whose answer may be on screen: without the driver it still looks.
    func computerReady(_ model: AppModel, input: Bool = true) -> Refusal? {
        if input, !drive, !CuaHelper.bundledVerified {
            model.diagnostics.signal(.assistant, .control, .unavailable)
            return Refusal(
                "Background mode needs Cua Driver",
                detail: "Background mode needs Morse's Cua Driver helper: turn on Drive mode instead.")
        }
        guard AXIsProcessTrusted() else {
            model.diagnostics.signal(.assistant, .accessibility, .blocked)
            return Refusal("Allow Accessibility in System Settings")
        }
        // Asked once, before the first request, so no run overlaps System Settings. Without
        // it the planner works from the app's controls. Morse reopens once it's switched on.
        if !ScreenFrame.isAllowed, !AppDefaults.shared.bool(forKey: Self.askedScreenKey) {
            AppDefaults.shared.set(true, forKey: Self.askedScreenKey)
            model.diagnostics.signal(.assistant, .screen, .blocked)
            model.openScreenRecording()
            return Refusal(
                "Allow Screen Recording, then try again",
                detail: "Allow Screen Recording so Morse can see the screen, then try again.")
        }
        return nil
    }

    /// Warm only the provider connection and the on-device classifier. The words decide whether we need a screen.
    func getReady() {
        AssistantIntent.getReady()
        guard let planner else { return }
        let log = log
        Task.detached {
            // A time only.
            if let took = await planner.warm() {
                log.info("do: planner connection open in \(Int(took / .milliseconds(1)), privacy: .public) ms")
            }
        }
    }

    /// Debug and live-test traces only.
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
