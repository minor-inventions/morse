import CryptoKit
import Foundation

/// Both evaluation commands run from their own packages. Resolve input and output
/// paths relative to the caller, even when the working directory has changed.
public func evaluationURL(_ path: String) -> URL {
    if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
    let base = ProcessInfo.processInfo.environment["MORSE_CALLER_DIR"] ?? FileManager.default.currentDirectoryPath
    return URL(fileURLWithPath: base).appendingPathComponent(path).standardizedFileURL
}

/// A list of prompts with the text Morse should produce for each. The synthetic
/// set lives in `evals/synthetic.json`; recorded sets (issue #11) use the same shape.
public struct TestSet: Codable, Sendable {
    public var name: String
    /// macOS `say` voices. Prompts take turns: prompt 0 gets the first voice, and so on.
    public var voices: [String]
    public var prompts: [Prompt]
    /// Where the prompts are said: "terminal", "editor", "chat" or "prose".
    /// Missing means terminal, since most sets are about code.
    public var place: String?
    /// How fast `say` speaks, in words per minute (`say -r`). Missing means its default,
    /// about 180; `evals/fast.json` uses 300, as people talk to a computer they know.
    public var rate: Int?

    public init(name: String, voices: [String], prompts: [Prompt], place: String? = nil, rate: Int? = nil) {
        self.name = name
        self.voices = voices
        self.prompts = prompts
        self.place = place
        self.rate = rate
    }

    public static func load(_ url: URL) throws -> TestSet {
        try JSONDecoder().decode(TestSet.self, from: Data(contentsOf: url))
    }

    public func voice(for index: Int) -> String {
        voices[index % voices.count]
    }

    /// Where a prompt's recorded clip is, if it has one. `setURL` is this set's file.
    public func clipURL(for prompt: Prompt, in setURL: URL) -> URL? {
        prompt.audio.map { URL(fileURLWithPath: $0, relativeTo: setURL.deletingLastPathComponent()) }
    }

    /// Both tools prefer a real recording and use the same voice and rate for synthetic clips.
    public func prepareClip(at index: Int, in setURL: URL, scratch: URL, reuse: Bool) throws -> URL? {
        let prompt = prompts[index]
        if let audio = clipURL(for: prompt, in: setURL) { return audio }
        guard let text = prompt.say else { return nil }
        guard !voices.isEmpty else { throw Clip.Unreadable(description: "\(name) needs a voice for \(prompt.id)") }
        let voice = voice(for: index)
        var folder = scratch
        if reuse {
            // Replay needs the prompt ID as the filename. Keep different recordings in separate folders.
            let input = try JSONEncoder().encode([text, voice, rate.map(String.init)])
            let key = SHA256.hash(data: input).map { String(format: "%02x", $0) }.joined()
            folder = scratch.appendingPathComponent(key)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let wav = folder.appendingPathComponent("\(prompt.id).wav")
        if !reuse || !FileManager.default.fileExists(atPath: wav.path) {
            try Clip.synthesize(text, voice: voice, rate: rate, to: wav)
        }
        return wav
    }
}

public struct Prompt: Codable, Sendable {
    public var id: String
    /// What `say` speaks: the words as a person would say them out loud.
    public var say: String?
    /// A recorded clip instead of `say`, relative to the test set file.
    public var audio: String?
    /// What Morse should paste.
    public var expected: String
    /// Words that must come out spelled exactly like this.
    public var codeWords: [String]
    /// For cleanup sets: "skip" if the text needs no cleanup, "clean" if it does.
    public var cleanup: String?
    /// For spoken questions: the words said before a pause that isn't the end, as in
    /// "how do I… export this". The turn must not end in that pause (`turn-bench mine`).
    public var pauseAfter: String?

    public init(
        id: String, say: String?, audio: String?, expected: String, codeWords: [String], cleanup: String? = nil,
        pauseAfter: String? = nil
    ) {
        self.id = id
        self.say = say
        self.audio = audio
        self.expected = expected
        self.codeWords = codeWords
        self.cleanup = cleanup
        self.pauseAfter = pauseAfter
    }
}
