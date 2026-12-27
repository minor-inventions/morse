import CoreML
import Foundation

/// One actor owns all Core ML state. No app history, device state or network access.
actor IntentClassifier {
    static let shared = IntentClassifier(resource: "MorseIntent")
    static let macTask = IntentClassifier(resource: "MacTaskIntent")
    private let resource: String

    private init(resource: String) { self.resource = resource }

    struct Prediction: Sendable {
        let intent: TaskIntent
        let margin: Double
        let weakestHead: Double

        /// Reject competing interpretations. In particular, screen access,
        /// computer input and reuse of prior turns require all four heads to agree.
        var accepted: TaskIntent? {
            switch intent {
            case .answer, .createPicture, .unclear, .mixed:
                return margin >= 0.25 && weakestHead >= 0.45 ? intent : nil
            case .editPicture, .followUp:
                return margin >= 0.45 && weakestHead >= 0.80 ? intent : nil
            case .inspectComputer, .act, .continueAction, .createInApp:
                return margin >= 0.60 && weakestHead >= 0.90 ? intent : nil
            }
        }
    }

    private struct Schema: Decodable {
        let widths: [Int]
        let routes: [String]
        let indices: [[Int]]
        let size: Int

        func decode(_ logits: [Double]) -> Prediction? {
            guard widths.count == 4, widths.allSatisfy({ $0 > 0 }), logits.count == widths.reduce(0, +),
                logits.allSatisfy(\.isFinite), routes.count == indices.count, routes.count > 1
            else { return nil }
            var heads = [[Double]]()
            var offset = 0
            for width in widths {
                let values = logits[offset..<(offset + width)]
                guard let top = values.max() else { return nil }
                let normalizer = top + log(values.reduce(0) { $0 + exp($1 - top) })
                heads.append(values.map { $0 - normalizer })
                offset += width
            }
            // Only score valid combinations of goal, destination, format and continuity.
            var ranked = [(TaskIntent, Double, Double)]()
            for (name, row) in zip(routes, indices) {
                guard let intent = TaskIntent(rawValue: name), row.count == heads.count else { return nil }
                var total = 0.0
                var lowest = 0.0
                for (head, index) in zip(heads, row) {
                    guard head.indices.contains(index) else { return nil }
                    total += head[index]
                    lowest = min(lowest, head[index])
                }
                ranked.append((intent, total / Double(heads.count), exp(lowest)))
            }
            ranked.sort { $0.1 > $1.1 }
            return Prediction(intent: ranked[0].0, margin: ranked[0].1 - ranked[1].1, weakestHead: ranked[0].2)
        }
    }

    private struct Assets {
        let model: MLModel
        let schema: Schema
        let vocab: [String: Int]

        init?(resource: String) {
            guard let config = Bundle.module.url(forResource: "intent-schema", withExtension: "json"),
                let vocabURL = Bundle.module.url(forResource: "intent-vocab", withExtension: "txt"),
                let url = Bundle.module.url(forResource: resource, withExtension: "mlpackage"),
                let data = try? Data(contentsOf: config),
                let schema = try? JSONDecoder().decode(Schema.self, from: data), schema.size == 48,
                let vocabulary = try? String(contentsOf: vocabURL, encoding: .utf8)
            else { return nil }
            let options = MLModelConfiguration()
            options.computeUnits = .cpuOnly
            guard let compiled = try? MLModel.compileModel(at: url) else { return nil }
            defer { try? FileManager.default.removeItem(at: compiled) }
            guard let model = try? MLModel(contentsOf: compiled, configuration: options) else { return nil }
            self.model = model
            self.schema = schema
            var vocab = [String: Int]()
            for (i, line) in vocabulary.split(separator: "\n").enumerated() { vocab[String(line)] = i }
            guard vocab["[CLS]"] == 101, vocab["[SEP]"] == 102 else { return nil }
            self.vocab = vocab
        }
    }
    private lazy var assets = Assets(resource: resource)

    /// Loads the model while the user is still talking or typing, so the first request doesn't wait for
    /// it. Once loaded it stays, and calling this again does nothing.
    func load() { _ = assets }

    /// Uncased WordPiece, with the same context prefix as training. Decline
    /// unsupported input rather than silently cutting off an instruction.
    func tokens(_ request: String, context: AssistantIntent.Context) -> [Int]? {
        guard !request.isEmpty, request.utf8.count <= 1024, let assets else { return nil }
        let text = ("\(context) : " + request).lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "’", with: "'")
        guard text.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        var ids = [101]
        for match in text.matches(of: /[a-z0-9]+|[^\sa-z0-9]/) {
            var word = match.output
            var prefix = ""
            while !word.isEmpty {
                var end = word.endIndex
                while end > word.startIndex, assets.vocab[prefix + word[..<end]] == nil {
                    end = word.index(before: end)
                }
                guard end > word.startIndex, let id = assets.vocab[prefix + word[..<end]],
                    ids.count < assets.schema.size - 1
                else { return nil }
                ids.append(id)
                word = word[end...]
                prefix = "##"
            }
        }
        guard ids.count > 3 else { return nil }
        return ids + [102]
    }

    func predict(_ request: String, context: AssistantIntent.Context) throws -> Prediction? {
        guard !Task.isCancelled, let ids = tokens(request, context: context), let assets else { return nil }
        let shape = [NSNumber(value: 1), NSNumber(value: assets.schema.size)]
        let tokens = try MLMultiArray(shape: shape, dataType: .int32)
        let mask = try MLMultiArray(shape: shape, dataType: .int32)
        for i in 0..<assets.schema.size {
            tokens[i] = NSNumber(value: i < ids.count ? ids[i] : 0)
            mask[i] = NSNumber(value: i < ids.count ? 1 : 0)
        }
        let features = try MLDictionaryFeatureProvider(dictionary: ["tokens": tokens, "mask": mask])
        guard !Task.isCancelled,
            let logits = try assets.model.prediction(from: features).featureValue(for: "logits")?.multiArrayValue
        else { return nil }
        return assets.schema.decode((0..<logits.count).map { logits[$0].doubleValue })
    }
}
