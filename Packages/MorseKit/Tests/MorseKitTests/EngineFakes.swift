import MorseSpeech

/// Gives its value out once, then holds nothing.
actor Handover<Value: Sendable> {
    private var value: Value?
    init(_ value: Value) { self.value = value }
    func take() -> Value? {
        defer { value = nil }
        return value
    }
}

/// An engine whose transcription waits until the test lets it finish.
actor HeldEngine: SpeechToText {
    nonisolated let name: String
    private var transcribing: CheckedContinuation<Void, Never>?
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var started = false

    init(name: String) { self.name = name }

    func transcribe(_ samples: [Float]) async throws -> String {
        started = true
        for waiter in waiting { waiter.resume() }
        waiting = []
        await withCheckedContinuation { transcribing = $0 }
        return name
    }

    func waitUntilTranscribing() async {
        if started { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func finish() {
        transcribing?.resume()
        transcribing = nil
    }
}
