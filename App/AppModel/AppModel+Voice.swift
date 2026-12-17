import MorseCore
import MorseSpeech
import MorseVoice

/// The assistant's voice on this Mac.
extension AppModel {
    /// The picked voice on this Mac once it's ready, Apple's voice until then.
    var macVoice: any TextToSpeech { localVoice?.voice ?? appleVoice }

    /// Loads the voice on this Mac (Kokoro) in the background while the assistant is on,
    /// downloading it the first time from its pinned commit. The first sentence after loading
    /// is slow, so one is said silently. Called again when the pick changes; the old voice
    /// speaks until then.
    func loadVoice() {
        let pick = assistant.localVoice
        guard assistant.isOn, localVoice?.pick != pick, loadingVoice == nil, !AppDefaults.snapshotting else {
            return
        }
        let log = log
        loadingVoice = Task { [weak self] in
            do {
                // Kokoro is the only voice on this Mac (`LocalVoice`).
                let voice = try await KokoroVoice.load()
                _ = try? await voice.speak("Morse is ready.")
                self?.localVoice = (voice, pick)
            } catch {
                log.error("\(pick.name, privacy: .public) didn't load: \(error.localizedDescription, privacy: .public)")
            }
            self?.loadingVoice = nil
            // Picked again while this one loaded.
            if self?.assistant.localVoice != pick { self?.loadVoice() }
        }
    }
}
