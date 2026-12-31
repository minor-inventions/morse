import Foundation
import MorseCore
import MorseText
import TinyASR
import zlib

/// A loaded recognizer is shared across takes. Only this actor accesses its native state.
actor TinySpeech: SpeechToText {
    nonisolated let name = SpeechModel.tinyASR.name
    nonisolated let language: String? = "en"
    private let boosting: Bool
    private let models: Models

    private final class Models {
        let pointer: OpaquePointer

        init(asr: Data, vad: Data) throws {
            let loaded = asr.withUnsafeBytes { a in
                vad.withUnsafeBytes { v in
                    tinyasr_load(
                        a.bindMemory(to: UInt8.self).baseAddress, a.count,
                        v.bindMemory(to: UInt8.self).baseAddress, v.count, nil, 0)
                }
            }
            guard let loaded else { throw Failure.load }
            pointer = loaded
            tinyasr_set_threads(loaded, 4)
        }

        deinit { tinyasr_free(pointer) }
    }

    enum Failure: LocalizedError {
        case load, decode

        var errorDescription: String? {
            switch self {
            case .load: "TinyASR couldn't open its model files."
            case .decode: "TinyASR couldn't transcribe this recording."
            }
        }
    }

    private init(folder: URL, boosting: Bool) throws {
        self.boosting = boosting
        models = try Models(
            asr: Self.unpack(folder.appending(path: "models/en-es-it-pt.tzf.gz"), size: 36_923_569),
            vad: Self.unpack(folder.appending(path: "models/silero_vad.onnx.gz"), size: 2_204_103))
    }

    /// Keep only the verified compressed files on disk. Bound expansion to the pinned sizes.
    static func unpack(_ url: URL, size: Int) throws -> Data {
        let input = try Data(contentsOf: url)
        var output = Data(count: size)
        try input.withUnsafeBytes { source in
            try output.withUnsafeMutableBytes { destination in
                var stream = z_stream()
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(source.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(size)
                guard inflateInit2_(&stream, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                    throw Failure.load
                }
                defer { inflateEnd(&stream) }
                guard inflate(&stream, Z_FINISH) == Z_STREAM_END, stream.avail_out == 0, stream.avail_in == 0 else {
                    throw Failure.load
                }
            }
        }
        return output
    }

    static func download(store: URL, progress: @escaping @Sendable (LoadStep) -> Void) async throws -> URL {
        let pin = PinnedModel.tinyASR
        let folder = store.appending(path: pin.folder, directoryHint: .isDirectory)
        try await CohereSpeech.prepare(pin, in: folder, model: SpeechModel.tinyASR.name, progress: progress) { plan in
            try await plan.run(into: folder) { progress(LoadStep(fraction: $0 * 0.9, downloading: true)) }
        }
        return folder
    }

    static func load(
        store: URL = CohereSpeech.store, boosting: Bool = true, progress: @escaping @Sendable (LoadStep) -> Void
    ) async throws -> TinySpeech {
        let folder = try await download(store: store, progress: progress)
        try Task.checkCancellation()
        let speech = try TinySpeech(folder: folder, boosting: boosting)
        progress(LoadStep(fraction: 1, downloading: false))
        return speech
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await transcribe(samples, words: .empty)
    }

    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { return "" }
        guard let file = tinyasr_file_new(models.pointer, "en", 0, nil, 0) else { throw Failure.decode }
        defer { tinyasr_file_free(file) }
        if boosting {
            let hints = ParakeetSpeech.boostTerms(for: words).joined(separator: "\n")
            if !hints.isEmpty { tinyasr_file_set_context(file, hints, nil, nil, 0) }
        }
        var text = ""
        func drain(_ file: OpaquePointer, into text: inout String) throws {
            while let result = tinyasr_file_next(file) {
                try Task.checkCancellation()
                try Self.append(Data(bytes: result, count: strlen(result)), to: &text)
            }
        }
        try samples.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: 16_000) {
                try Task.checkCancellation()
                tinyasr_file_push(file, buffer.baseAddress! + start, min(16_000, buffer.count - start))
                try drain(file, into: &text)
            }
        }
        tinyasr_file_finish(file)
        try drain(file, into: &text)
        try Task.checkCancellation()
        return Transcript.clean(text)
    }

    static func append(_ data: Data, to text: inout String) throws {
        struct Word: Decodable {
            let text: String
            let join: Bool?
        }
        guard let words = try? JSONDecoder().decode([Word].self, from: data) else { throw Failure.decode }
        for word in words {
            if !text.isEmpty && word.join != true { text += " " }
            text += word.text
        }
    }
}
