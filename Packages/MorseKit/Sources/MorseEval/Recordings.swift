import Foundation
import MorseCore

/// Your own recorded test prompts (`just record-evals`). Clips and their list live in
/// Morse's Application Support folder, never in the repo. The list is a `TestSet`, so
/// `just eval --mine` scores it exactly like the synthetic set.
public struct Recordings: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// ~/Library/Application Support/Morse/Recordings: the dictation prompts, which
    /// `just eval --mine` scores.
    public static var standard: Recordings {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Recordings(folder: support.appendingPathComponent("Morse/Recordings", isDirectory: true))
    }

    /// Another set's recordings, in a folder of its own inside this one.
    public func part(_ name: String) -> Recordings {
        Recordings(folder: folder.appendingPathComponent(name, isDirectory: true))
    }

    /// The spoken questions (`evals/questions-mine.json`), which `turn-bench mine` replays.
    public static var questions: Recordings { standard.part("questions") }

    /// The messy dictations (`evals/mine-messy.json`), for the cleanup gate and guard.
    public static var messy: Recordings { standard.part("messy") }

    /// Requests that name apps (`evals/apps-mine.json`), for `just eval-assistant --mine apps`.
    public static var apps: Recordings { standard.part("apps") }

    public var listURL: URL { folder.appendingPathComponent("recordings.json") }

    public var exists: Bool { FileManager.default.fileExists(atPath: listURL.path) }

    public func clipURL(for id: String) -> URL { folder.appendingPathComponent("\(id).wav") }

    /// The recorded set, or an empty one if nothing has been recorded yet.
    public func load() throws -> TestSet {
        exists ? try TestSet.load(listURL) : TestSet(name: "mine", voices: [], prompts: [])
    }

    /// Whether a take is worth keeping. Checked before saving, so a mis-press or a
    /// blocked mic never ends up in the test set.
    public enum TakeProblem: Sendable, Equatable {
        /// Long enough, but exact zeros: macOS is blocking the microphone.
        case micBlocked
        /// Too quiet or too short to be speech.
        case tooQuietOrShort
    }

    public static func problem(with samples: [Float]) -> TakeProblem? {
        if samples.count < Audio.shortest { return .tooQuietOrShort }
        let level = Audio.loudness(samples)
        if level == 0 { return .micBlocked }
        return level < Audio.silence ? .tooQuietOrShort : nil
    }

    /// Prompts from `script` that don't have a clip yet, in script order.
    public func toRecord(from script: [Prompt]) throws -> [Prompt] {
        let done = Set(try load().prompts.map(\.id))
        return script.filter { !done.contains($0.id) }
    }

    /// Saves the clip for `prompt` and adds it to the list, replacing any earlier take.
    /// `place` is the source set's, so the recorded list is scored where it's said.
    public func save(_ samples: [Float], for prompt: Prompt, place: String? = nil) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Clip.write(samples, to: clipURL(for: prompt.id))

        var set = try load()
        if let place { set.place = place }
        let recorded = Prompt(
            id: prompt.id, say: nil, audio: clipURL(for: prompt.id).lastPathComponent,
            expected: prompt.expected, codeWords: prompt.codeWords, cleanup: prompt.cleanup,
            pauseAfter: prompt.pauseAfter)
        if let index = set.prompts.firstIndex(where: { $0.id == prompt.id }) {
            set.prompts[index] = recorded
        } else {
            set.prompts.append(recorded)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(set).write(to: listURL, options: .atomic)
    }
}
