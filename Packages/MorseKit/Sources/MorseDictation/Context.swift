import Foundation
import MorseContext
import MorseCore
import MorseText
import Synchronization

/// What the user was looking at when they pressed the key. Read on keypress only.
public struct Context: Sendable, Equatable {
    public var frontApp: FrontApp?
    /// What kind of place the text goes to, which decides the rules that run.
    /// From `frontApp` unless set: evals and tests set it directly.
    public var place: Place
    /// Words from what's in front, like the names in the project Claude Code
    /// is working on. The pipeline's own word sources win where both say the same thing.
    public var words: WordList
    package private(set) var hasNearbyNames = false
    /// Exact spelling hints only. Other controls in the window should never drive fuzzy corrections.
    public internal(set) var windowWords: WordList = .empty

    public init(frontApp: FrontApp? = nil, place: Place? = nil, words: WordList = .empty) {
        self.frontApp = frontApp
        self.place = place ?? Place(frontApp)
        self.words = words
    }
}

extension Context {
    /// The host supplies no readers on private takes. Read during recording, alongside the project scan.
    public static func lookUp(
        _ front: FrontApp?, with lookup: ProjectLookup,
        nearby: (@Sendable () -> NearbyText?)? = nil
    ) async -> Context {
        var context = Context(frontApp: front)
        guard !Task.isCancelled else { return context }
        let code = Place.code.contains(context.place)
        async let reading: (WordList, WordList) = {
            guard !Task.isCancelled, let text = nearby?(), !Task.isCancelled else { return (.empty, .empty) }
            let hints = WordList.window(text.field + "\n" + text.labels)
            return (code ? NearbyNames.words(in: text.field) : .empty, hints)
        }()
        var project: WordList?
        if let front, ProjectLookup.looksUp(front) { project = await lookup.lookUp(front)?.words }
        let (names, hints) = await reading
        context.hasNearbyNames = !names.entries.isEmpty
        context.windowWords = hints
        context.words = Self.ranked(project: project ?? .empty, nearby: names)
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

/// True for the first caller only, from any thread.
private final class Once: Sendable {
    private let claimed = Mutex(false)

    func claim() -> Bool {
        claimed.withLock { claimed in
            defer { claimed = true }
            return !claimed
        }
    }
}
