import Foundation
import OnnxRuntimeBindings

/// Hears whether someone has finished their turn, from the sound of it: the words, the
/// pitch falling or not, a trailing "um".
public protocol TurnDetector: AnyObject, Sendable {
    /// The chance the turn is over, 0 to 1, from the turn's audio so far (16 kHz mono,
    /// ending at the pause). Calls may come from any thread.
    func finished(_ samples: [Float]) throws -> Float
    /// At or above this, the turn is over.
    var threshold: Float { get }
}

/// Pipecat's Smart Turn v3.2 (BSD-2-Clause, Daily), the CPU build: Whisper Tiny's encoder
/// and a small head, about 8M weights, int8, 8.7 MB, shipped inside the app. Reads the last
/// 8 s. Runs on ONNX Runtime's CPU provider on one thread.
public final class SmartTurn: TurnDetector, @unchecked Sendable {
    // @unchecked: the session and features are used only under `lock`.
    private let lock = NSLock()
    private let session: ORTSession
    private let features = WhisperFeatures(seconds: 8)
    public let threshold: Float

    /// The file in the app: `smart-turn-v3.2-cpu.onnx` from huggingface.co/pipecat-ai/smart-turn-v3
    /// at commit f766f81d, SHA-256 2bb02631…967e4f.
    /// Nil if the file is missing from the bundle; then `init` throws and hands-free questions
    /// keep the 2 s rule instead of the app crashing.
    public static let bundled = Bundle.module.url(
        forResource: "smart-turn-v3.2-cpu", withExtension: "onnx", subdirectory: "TurnEnd")

    public struct MissingModel: Error {}
    /// The model gave no `logits`.
    public struct MissingOutput: Error {}

    /// 0.9, tuned on Savi's own recorded questions with `DictationEnd.speakingFloor` at
    /// 0.004: 27 of 29 finished questions ended at the first pause, and 2 of 10 thinking
    /// pauses cut, against 3 at 0.7 (research/turn-taking `mine`). It was
    /// 0.7, above Pipecat's 0.5, on `say` voices.
    public static let defaultThreshold: Float = 0.9

    public init(url: URL? = SmartTurn.bundled, threshold: Float = SmartTurn.defaultThreshold) throws {
        guard let url else { throw MissingModel() }
        self.threshold = threshold
        session = try ORTSession(env: try Self.environment(), modelPath: url.path, sessionOptions: try Self.options())
    }

    public func finished(_ samples: [Float]) throws -> Float {
        try lock.withLock {
            let input = features(samples)
            let data = input.withUnsafeBufferPointer { NSMutableData(bytes: $0.baseAddress!, length: $0.count * 4) }
            let tensor = try ORTValue(
                tensorData: data, elementType: .float,
                shape: [1, NSNumber(value: WhisperFeatures.bands), NSNumber(value: features.frames)])
            let outputs = try session.run(
                withInputs: ["input_features": tensor], outputNames: ["logits"], runOptions: nil)
            guard let value = outputs["logits"] else { throw MissingOutput() }
            // Named "logits", but the graph ends in a sigmoid: already a probability.
            return try value.tensorData().bytes.assumingMemoryBound(to: Float.self).pointee
        }
    }

    private static let lock = NSLock()
    // Swift 6: only touched under `lock`.
    nonisolated(unsafe) private static var shared: ORTEnv?

    /// One ONNX Runtime environment for the process.
    private static func environment() throws -> ORTEnv {
        try lock.withLock {
            if let shared { return shared }
            let env = try ORTEnv(loggingLevel: .warning)
            shared = env
            return env
        }
    }

    /// The CPU provider on one thread that never spins while it waits. ONNX Runtime's
    /// defaults (a thread per core, spinning between steps) cost the wake word's small model
    /// about 35% of a core in real time, against about 2% on one thread
    /// (docs/research/wake-word.md); Smart Turn wasn't measured apart.
    private static func options() throws -> ORTSessionOptions {
        let options = try ORTSessionOptions()
        // ONNX Runtime 1.27.0 on arm64 runs batch-1 convolutions through KleidiAI kernels that
        // return wrong results; older versions accept the entry and ignore it.
        try options.addConfigEntry(withKey: "mlas.disable_kleidiai", value: "1")
        try options.setIntraOpNumThreads(1)
        try options.addConfigEntry(withKey: "session.intra_op.allow_spinning", value: "0")
        try options.addConfigEntry(withKey: "session.inter_op.allow_spinning", value: "0")
        return options
    }
}
