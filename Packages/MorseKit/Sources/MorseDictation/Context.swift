import Foundation
import MorseContext
import MorseCore
import MorseSpeech

/// What the user was looking at when they pressed the key. Read on keypress only.
public struct Context: Sendable, Equatable {
    public var frontApp: FrontApp?
    /// What kind of place the text goes to, which decides the rules that run.
    /// From `frontApp` unless set: evals and tests set it directly.
    public var place: Place
    /// Words from what's in front, like the names in the project Claude Code
    /// is working on. The pipeline's own word sources win where both say the same thing.
    public var words: WordList

    public init(frontApp: FrontApp? = nil, place: Place? = nil, words: WordList = .empty) {
        self.frontApp = frontApp
        self.place = place ?? Place(frontApp)
        self.words = words
    }
}

extension Context {
    /// What's in front, with the names in its project when it's a terminal
    /// (Claude Code's folder or a shell's repository) or the Claude app (its Code
    /// sessions' projects), and the code names around the cursor in a code
    /// place. `nearby` reads that text (`NearbyText.read`); the caller passes nil
    /// in a password field or under secure input. Takes up to a project scan,
    /// so it's started on key down.
    public static func lookUp(
        _ front: FrontApp?, with lookup: ProjectLookup, nearby: (@Sendable () -> String?)? = nil
    ) async -> Context {
        var context = Context(frontApp: front)  // its place, from the bundle ID
        guard !Task.isCancelled else { return context }
        // Only where code is typed: in Notes or Mail, Morse doesn't read the field at all.
        // Read alongside the project scan, so a slow app can't hold up the project's words.
        let reading = Place.code.contains(context.place) ? nearby : nil
        async let nearbyText = Task.isCancelled ? nil : reading?().map(NearbyNames.words(in:))
        var project: WordList?
        if let front, ProjectLookup.looksUp(front) { project = await lookup.lookUp(front)?.words }
        context.words = Self.ranked(project: project ?? .empty, nearby: await nearbyText ?? .empty)
        return context
    }

    /// The speech checker keeps the tail. Move visible names there while
    /// keeping the project's spelling on collisions. User entries come last
    /// when the pipeline combines these with the dictionary.
    static func ranked(project: WordList, nearby: WordList) -> WordList {
        guard !nearby.entries.isEmpty, !project.entries.isEmpty else { return project.adding(nearby) }
        var local = Dictionary(uniqueKeysWithValues: nearby.entries.map { ($0.said, $0) })
        var rest: [WordList.Entry] = []
        for entry in project.entries {
            if local[entry.said] != nil { local[entry.said] = entry } else { rest.append(entry) }
        }
        return WordList(entries: rest + nearby.entries.compactMap { local[$0.said] })
    }

    /// `lookup`'s result if it's ready within `limit`, else nil. After a quick
    /// tap the scan may still be running: the text is pasted without the
    /// project's words rather than late, and the scan finishes for next time.
    public static func ready<Value: Sendable>(
        _ lookup: Task<Value, Never>, within limit: Duration, sleeper: any Sleeper = .real
    ) async -> Value? {
        // Not a task group: a group waits for every child, so it would wait for the scan anyway.
        let once = Once()
        return await withCheckedContinuation { continuation in
            let timer = Task {
                try? await sleeper.sleep(for: limit)
                if once.claim() { continuation.resume(returning: nil) }
            }
            Task {
                let context = await lookup.value
                if once.claim() {
                    timer.cancel()
                    continuation.resume(returning: context)
                }
            }
        }
    }
}
