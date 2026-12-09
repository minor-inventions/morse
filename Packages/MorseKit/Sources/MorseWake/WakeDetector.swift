import Foundation
import OnnxRuntimeBindings

/// Hears the wake phrase in a stream of audio. One stream at a time: calls must not overlap.
public protocol WakeDetector: AnyObject, Sendable {
    /// Feeds the next 16 kHz mono audio, any length. Returns the highest score among the
    /// steps it completed, 0 if none.
    func score(_ samples: [Float]) throws -> Float
    /// Forgets everything heard so far.
    func reset()
}

/// LiveKit WakeWord's streaming model (Apache-2.0; its runtime is in `LiveKit/`), on ONNX
/// Runtime's CPU provider, one thread: a step every 80 ms.
public final class LiveKitDetector: WakeDetector, @unchecked Sendable {
    // @unchecked: the classifier keeps streaming state. Callers never overlap calls (the
    // protocol's rule; `WakeListener` makes them all on its one queue).
    private let classifier: StreamingClassifier

    public init(_ model: WakeModel = .bundled) throws {
        let session = try ORTRuntime.wrap {
            try ORTSession(
                env: try ORTRuntime.sharedEnv(), modelPath: model.url.path,
                sessionOptions: try ORTRuntime.sessionOptions())
        }
        classifier = try StreamingClassifier(name: model.name, url: model.url, session: session)
    }

    public func score(_ samples: [Float]) throws -> Float {
        try classifier.feed(samples) ?? 0
    }

    public func reset() { classifier.reset() }
}

extension WakeDetector {
    /// Where in `samples` the phrase is heard, fed `step` samples at a time as a
    /// microphone would: the sample index just after each step that crossed
    /// `threshold`, once per crossing. For tests and the research bench.
    public func wakes(in samples: [Float], threshold: Float, step: Int = 1600) throws -> [Int] {
        reset()
        var found: [Int] = []
        var above = false
        for start in stride(from: 0, to: samples.count, by: step) {
            let end = min(samples.count, start + step)
            let score = try score(Array(samples[start..<end]))
            if score >= threshold, !above { found.append(end) }
            above = score >= threshold
        }
        return found
    }
}
