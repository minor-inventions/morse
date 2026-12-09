# LiveKit WakeWord's streaming runtime

From [livekit/livekit-wakeword](https://github.com/livekit/livekit-wakeword) v2.1.4
(commit 4254d1cd), `client/swift/Sources/LiveKitWakeWord`, Apache-2.0. Its `LICENSE` and
`NOTICE` ship in the app next to the model (`Resources/WakeWord/`).
Kept here rather than used as a package so ONNX Runtime can run on one thread
(docs/adr/0020-wake-word-in-the-app.md). Changes:

- `ORTRuntime.sessionOptions()`: CPU provider only, one intra-op thread, no spinning. Upstream
  takes the defaults and offers no way to change them.
- `WakeWordError`: internal, without the resampler and listener cases. `cachedEnv` is
  marked `nonisolated(unsafe)` for Swift 6 (it was already only touched under the lock).
- Not copied: `WakeWordModel` (replaced by `LiveKitDetector`, which feeds 16 kHz audio
  straight in), `WakeWordListener` (Morse has its own, `WakeListener`), `AudioResampler`.

`StreamingClassifier.swift` and `ONNXInputs.swift` are unchanged apart from this note in
their headers.
