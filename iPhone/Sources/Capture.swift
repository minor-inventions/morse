import AVFoundation
import Accelerate
import Speech

enum VoiceFailure: LocalizedError {
    case microphone, speech, offline, input
    var errorDescription: String? {
        switch self {
        case .microphone: "Allow microphone access in Settings to talk to Morse."
        case .speech: "Allow speech recognition in Settings to talk to Morse."
        case .offline: "On-device English speech recognition is unavailable. Type a command instead."
        case .input: "No microphone is available. Type a command instead."
        }
    }
}

// Audio buffers stay off the main actor. Only transcript updates and loudness cross back.
final class Capture {
    private let engine = AVAudioEngine()
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var task: SFSpeechRecognitionTask?
    private var tapped = false
    private var audioActive = false

    func start(
        level: @escaping @MainActor @Sendable (Float, Double) -> Void,
        update: @escaping @MainActor @Sendable (String?, Bool, Bool) -> Void
    ) throws {
        guard let recognizer, recognizer.supportsOnDeviceRecognition else { throw VoiceFailure.offline }
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = PhoneApp.all.map { "Open \($0.name)" }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        audioActive = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceFailure.input }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [request] buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var rms: Float = 0
            vDSP_rmsqv(samples, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
            let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
            Task { @MainActor [rms] in level(rms, seconds) }
        }
        tapped = true
        try engine.start()
        task = recognizer.recognitionTask(with: request) { result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in update(words, final, failed) }
        }
    }

    func endAudio() {
        if tapped {
            tapped = false
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            request.endAudio()
        }
        guard audioActive else { return }
        audioActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stop() {
        endAudio()
        task?.cancel()
    }
}
