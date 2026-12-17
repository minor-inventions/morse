import CoreImage
import Foundation
import MLX
import MLXLMCommon
import MLXNN
import MLXVLM
import MorseModels
import Tokenizers

/// Perplexity's open decision model, pplx-decider-flash-v1.3 (Qwen3.5-4B with a readout head),
/// run with MLX from its pinned original weights. Nothing it reads leaves the Mac.
///
/// It isn't a chat model: each question is one pass over the picture, the state and that
/// question, and a readout head turns the hidden state at the question's last token into a
/// score per answer code (A, B, …). Its full-attention layers see the whole sequence, not
/// just what came before, so the cache below hands them no mask. The prompt is Perplexity's
/// protocol v4 (`DeciderPrompt`), the code that ships with the weights.
///
/// Every request prepares its own sequences; the weights load on first use, are checked
/// against Morse's hashes first, and are released when idle.
public actor DownloadedDecider: LocalDecisionEngine {
    /// How the weights are held in memory: their own bfloat16, float16, or quantized at load
    /// (the language model's linear layers and embedding; the vision tower and readout stay).
    public struct Precision: Sendable, Equatable, CustomStringConvertible {
        public var float: DType
        public var bits: Int?

        public static let original = Precision(float: .bfloat16, bits: nil)

        /// "bf16", "fp16", "bf16-q8", "fp16-q4".
        public init?(_ text: String) {
            let parts = text.split(separator: "-")
            switch parts.first {
            case "bf16": float = .bfloat16
            case "fp16": float = .float16
            default: return nil
            }
            switch parts.dropFirst().first {
            case nil: bits = nil
            case "q8": bits = 8
            case "q4": bits = 4
            default: return nil
            }
            guard parts.count <= 2 else { return nil }
        }

        init(float: DType, bits: Int?) {
            self.float = float
            self.bits = bits
        }

        public var description: String {
            (float == .float16 ? "fp16" : "bf16") + (bits.map { "-q\($0)" } ?? "")
        }
    }

    public static let name = "pplx-decider-flash-v1.3"

    private nonisolated let folder: URL
    private nonisolated let precision: Precision
    private nonisolated let weights: Weights
    private var loading: (id: UUID, task: Task<any DecisionPasses, any Error>)?
    private var unload: Task<Void, Never>?
    /// Loads and passes still running, whether or not anyone still waits for them: the weights
    /// are released only once none is left and `weights.idle` has passed.
    private var running = 0
    /// The pass running now, or the last one: passes run one at a time, in order.
    private var pass: Task<[[Double]], any Error>?
    private var quitting = false

    /// Each picture's cap, in pixels: a 1280×800 window goes in at about 800×500. The checkpoint
    /// allows 1.6 MP, but at full size a check took 4.3–4.9 s on an M1 Pro, past the decision
    /// model's 3 s; at this cap, 2.0 s (bf16, median), with the same answers on `evals/decisions`.
    public static let pictureCap = 409_600

    /// `maxPixels` caps each picture, between the processor's minimum and the checkpoint's own
    /// cap (1.6 MP).
    public init(store: URL = CohereSpeech.store, precision: Precision = .original, maxPixels: Int = pictureCap) {
        let folder = Self.folder(in: store)
        let weights = Weights(idle: .seconds(90), release: { MLX.Memory.clearCache() }) {
            let pinned = PinnedModel.decider
            guard pinned.isPresent(in: folder) else { throw LocalDecisionError.unavailable }
            try pinned.verify(folder, model: Self.name)
            MLX.Memory.cacheLimit = CohereSpeech.cacheLimit
            return try await LoadedDecider(folder: folder, precision: precision, maxPixels: maxPixels)
        }
        self.init(folder: folder, precision: precision, weights: weights)
    }

    init(folder: URL, precision: Precision = .original, weights: Weights) {
        self.folder = folder
        self.precision = precision
        self.weights = weights
    }

    /// How the weights load and are freed, and how long they stay unused: the model's own, or
    /// a stand-in in tests.
    struct Weights: Sendable {
        var idle: Duration
        var release: @Sendable () -> Void
        var load: @Sendable () async throws -> any DecisionPasses
    }

    static func folder(in store: URL) -> URL {
        store.appending(path: PinnedModel.decider.folder, directoryHint: .isDirectory)
    }

    public nonisolated var isInstalled: Bool { PinnedModel.decider.isPresent(in: folder) }

    /// "bf16", "fp16-q4": how the weights are held.
    public nonisolated var precisionName: String { precision.description }

    /// MLX's memory now and at its peak, in GB, for `just decide-eval`.
    public var memory: (active: Double, peak: Double) {
        (Double(MLX.Memory.activeMemory) / 1e9, Double(MLX.Memory.peakMemory) / 1e9)
    }

    /// Fetches the pinned files Morse doesn't have yet, checking each against its hash.
    public static func download(
        store: URL = CohereSpeech.store, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let folder = Self.folder(in: store)
        try await CohereSpeech.prepare(PinnedModel.decider, in: folder, model: name) { download in
            try await download.run(into: folder, progress: progress)
        }
    }

    public func prewarm() async {
        guard isInstalled, !Task.isCancelled else { return }
        // Restarts the idle time, so weights already loaded stay for the request it warms for.
        began()
        defer { ended() }
        _ = try? await waitForSharedModelWork(load())
    }

    /// Waits out a load or a pass under way, and starts no load after (quit cancels its run
    /// first, so no pass follows): quitting while MLX works on the GPU crashes it.
    public func drain() async {
        quitting = true
        _ = await loading?.task.result
        _ = await pass?.result
    }

    public func probabilities(_ request: LocalDecisionRequest) async throws -> [[Double]] {
        try Task.checkCancellation()
        // Counted as running from here, so the weights can't be released between the load and
        // the pass.
        began()
        let decider: any DecisionPasses
        do {
            decider = try await waitForSharedModelWork(load())
            try Task.checkCancellation()
        } catch {
            ended()
            throw error
        }
        // The GPU work can't stop halfway, so the caller doesn't wait for it: past its deadline
        // it returns at once, and the pass stops before its next question. The pass counts as
        // running until it ends, so the weights stay until then.
        let previous = pass
        let task = Task.detached {
            _ = await previous?.result
            let rows = Result { () throws -> [[Double]] in
                try Task.checkCancellation()
                return try decider.probabilities(request)
            }
            await self.ended()
            return try rows.get()
        }
        pass = task
        return try await withTaskCancellationHandler {
            try await waitForSharedModelWork(task)
        } onCancel: {
            task.cancel()
        }
    }

    /// The load owns failure recovery, as `DownloadedText`'s does: a cancelled caller doesn't
    /// cancel it, and a failed one lets the next request try again.
    private func load() -> Task<any DecisionPasses, any Error> {
        if let loading { return loading.task }
        if quitting { return Task { throw CancellationError() } }
        let id = UUID()
        began()
        let task = Task.detached { [weights] in
            do {
                let decider = try await weights.load()
                await self.ended()
                return decider
            } catch {
                await self.failed(id)
                throw LocalDecisionError.unavailable
            }
        }
        loading = (id, task)
        return task
    }

    private func failed(_ id: UUID) {
        if loading?.id == id { loading = nil }
        ended()
    }

    private func began() {
        running += 1
        unload?.cancel()
        unload = nil
    }

    private func ended() {
        running -= 1
        guard running == 0 else { return }
        unload = Task { [weak self, idle = weights.idle] in
            try? await Task.sleep(for: idle)
            guard !Task.isCancelled else { return }
            await self?.releaseWeights()
        }
    }

    private func releaseWeights() {
        // A timer cancelled while it waited for the actor leaves the weights to the newer one.
        guard running == 0, !Task.isCancelled else { return }
        loading = nil
        pass = nil
        weights.release()
    }
}

/// What answers once the weights are in memory.
protocol DecisionPasses: Sendable {
    /// One row per question, in order; an empty row for a question it couldn't ask.
    func probabilities(_ request: LocalDecisionRequest) throws -> [[Double]]
}

/// The weights in memory, with what reading a request needs. Used only from
/// `DownloadedDecider`, one request at a time.
final class LoadedDecider: DecisionPasses, @unchecked Sendable {
    // @unchecked: every property is a constant set in init; the model's arrays are used only
    // from the `DownloadedDecider` actor, one request at a time.
    let model: Qwen35
    let tokenizer: any Tokenizers.Tokenizer
    let processor: Qwen3VLProcessor
    let processing: UserInput.Processing
    let prompt: DeciderPrompt
    let markerID: Int
    let separatorID: Int
    let imageID: Int
    let mergeSize: Int
    let layers: Int
    let temperature: Float
    /// Rows in the readout head: the most options a question can have.
    let codes: Int

    init(folder: URL, precision: DownloadedDecider.Precision, maxPixels: Int) async throws {
        func json(_ name: String) throws -> [String: Any] {
            let data = try Data(contentsOf: folder.appending(path: name))
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw LocalDecisionError.unavailable
            }
            return object
        }

        // The readout replaces the language model's head, so the backbone keeps its own copy
        // of the embedding (no tying), and its next-token drafter isn't built.
        var config = try json("config.json")
        config["tie_word_embeddings"] = false
        if var text = config["text_config"] as? [String: Any] {
            text["tie_word_embeddings"] = false
            text["mtp_num_hidden_layers"] = 0
            config["text_config"] = text
        }
        let configuration = try JSONDecoder().decode(
            Qwen35Configuration.self, from: JSONSerialization.data(withJSONObject: config))
        let model = Qwen35(configuration)

        // The checkpoint is the bare backbone (`language_model.*`, `visual.*`); MLX's
        // sanitize expects the generation model's names under `model.`. It also converts the
        // norms, the convolution and the patch embedding from PyTorch's layout.
        var weights: [String: MLXArray] = [:]
        for shard in PinnedModel.decider.files.keys.sorted() where shard.hasPrefix("model-") {
            for (key, value) in try loadArrays(url: folder.appending(path: shard)) {
                // Converted before they're read, so memory never holds both copies.
                weights["model." + key] = value.dtype == .bfloat16 ? value.asType(precision.float) : value
            }
        }
        weights = try model.sanitize(weights: weights)
        guard let readout = try loadArrays(url: folder.appending(path: "readout.safetensors"))["weight"],
            readout.ndim == 2, readout.dim(1) == configuration.textConfiguration.hiddenSize
        else { throw LocalDecisionError.unavailable }
        weights["language_model.lm_head.weight"] = readout.asType(precision.float)
        try model.update(parameters: ModuleParameters.unflattened(weights), verify: [.noUnusedKeys, .allModelKeysSet])
        if let bits = precision.bits {
            quantize(
                model: model, groupSize: 64, bits: bits,
                filter: { path, module in
                    path.hasPrefix("language_model.model.") && (module is Linear || module is Embedding)
                })
        }
        try model.prepare()
        eval(model.parameters())

        let tokenizer = try await AutoTokenizer.from(modelFolder: folder)
        let decision = try json("decision_config.json")
        // The prompt below is protocol v4's; a checkpoint that declares another isn't read.
        let protocolVersion = try json("joint_config.json")
        guard protocolVersion["version"] as? Int == 4,
            protocolVersion["template"] as? String == "joint-chunked-readout-v1",
            protocolVersion["marker"] as? String == DeciderPrompt.marker,
            protocolVersion["separator"] as? String == DeciderPrompt.separator,
            let temperature = decision["temperature"] as? Double, temperature.isFinite, temperature > 0,
            let codes = decision["codes"] as? [String], codes.count == readout.dim(0),
            let checkpointPixels = decision["max_pixels"] as? Int,
            let imageProcessor = try json("processor_config.json")["image_processor"]
        else { throw LocalDecisionError.unavailable }
        let processorConfig = try JSONDecoder().decode(
            Qwen3VLProcessorConfiguration.self, from: JSONSerialization.data(withJSONObject: imageProcessor))

        // Literal special tokens in what's read are neutralized, as Perplexity's encoder does,
        // so the screen can't write a marker, a separator or a chat-template token.
        let vocabulary = try json("tokenizer.json")
        let special = (vocabulary["added_tokens"] as? [[String: Any]] ?? []).compactMap { token in
            token["special"] as? Bool == true ? token["content"] as? String : nil
        }
        guard let marker = tokenizer.convertTokenToId(DeciderPrompt.marker),
            let separator = tokenizer.convertTokenToId(DeciderPrompt.separator)
        else { throw LocalDecisionError.unavailable }

        self.model = model
        self.tokenizer = tokenizer
        processor = Qwen3VLProcessor(processorConfig, tokenizer: LocalTokenizer(base: tokenizer, closesThinking: false))
        processing = UserInput.Processing(
            minPixels: processorConfig.minPixels,
            maxPixels: max(processorConfig.minPixels, min(maxPixels, checkpointPixels)))
        prompt = DeciderPrompt(codes: codes, special: special)
        markerID = marker
        separatorID = separator
        imageID = configuration.imageTokenId
        mergeSize = processorConfig.mergeSize
        layers = configuration.textConfiguration.hiddenLayers
        self.temperature = Float(temperature)
        self.codes = codes.count
    }

    /// The longest sequence one pass may read, pictures included. A pass can't stop halfway and
    /// holds the passes behind it; at about 4 ms a token on an M1 Pro (a 1,100-token check took
    /// 4.3–4.9 s), this one takes about 16 s. Perplexity's own limit is 32,768.
    static let tokenLimit = 4_096

    /// One pass per question ("separate" mode, the one Perplexity evaluated): the pictures,
    /// the state and that question, so no question sees another. A question it can't ask (more
    /// options than answer codes, or too long with the state and pictures) gets an empty row;
    /// the others still go ahead. Throws for what fails them all: an unreadable picture.
    func probabilities(_ request: LocalDecisionRequest) throws -> [[Double]] {
        var pixels: [MLXArray] = []
        var frames: [THW] = []
        for data in request.images {
            guard let image = CIImage(data: data),
                let processed = try? processor.preprocess(images: [image], processing: processing)
            else { throw LocalDecisionError.unsupported }
            pixels.append(processed.0)
            frames.append(processed.1)
        }
        let context = self.context(request.state, frames: frames)
        let image = pixels.isEmpty ? nil : LMInput.ProcessedImage(pixels: concatenated(pixels), frames: frames)
        let prefill = PrefillParameters(stepSize: 1 << 30, chunking: .unchunked)

        return try request.questions.map { question in
            try Task.checkCancellation()
            let ids = context + tokenizer.encode(text: prompt.question(question), addSpecialTokens: false) + [markerID]
            guard (1...codes).contains(question.options.count), ids.count <= Self.tokenLimit else { return [] }
            let input = LMInput(
                text: .init(tokens: MLXArray(ids.map(Int32.init))[.newAxis, 0...]), image: image)
            let cache: [any KVCache] = (0..<layers).map { _ in WholeSequence() }
            guard case .logits(let output) = try model.prepare(input, cache: cache, state: nil, prefill: prefill)
            else { return [] }
            // The readout at the marker, the last token: the valid codes only, at the
            // calibrated temperature. `LocalDecider` checks every row.
            let last = output.logits.dim(1) - 1
            let logits = output.logits[0, last, 0..<question.options.count].asType(.float32) / temperature
            return softmax(logits, axis: -1).asArray(Float.self).map(Double.init)
        }
    }

    /// The context's tokens: the chat template up to the state, each picture's pad token
    /// repeated once per merged patch, then the separator.
    private func context(_ state: String, frames: [THW]) -> [Int] {
        var ids: [Int] = []
        var picture = 0
        for id in tokenizer.encode(text: prompt.context(state: state, images: frames.count), addSpecialTokens: false) {
            guard id == imageID, picture < frames.count else {
                ids.append(id)
                continue
            }
            let frame = frames[picture]
            ids += Array(repeating: imageID, count: frame.t * frame.h * frame.w / (mergeSize * mergeSize))
            picture += 1
        }
        return ids + [separatorID]
    }
}
