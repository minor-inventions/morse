import Foundation
import Synchronization
import Testing

@testable import MorseModels
@testable import MorseSpeech

@Suite(.timeLimit(.minutes(1))) @MainActor
struct AppIndexTests {
    @Test("Launch prepares an installed model once, independently of Settings and waiting searches")
    func launch() async throws {
        let started = AsyncStream<Void>.makeStream()
        let finish = AsyncStream<Void>.makeStream()
        defer { finish.continuation.finish() }
        let passes = Mutex(0)
        let index = AppIndex { progress in
            passes.withLock { $0 += 1 }
            await progress(0.25)
            started.continuation.finish()
            for await _ in finish.stream {}
        }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("Unexpected download") }
        await library.refresh { [] }
        #expect(index.state == .idle)
        await library.refresh { [.appSearch] }
        for await _ in started.stream {}
        #expect(index.state == .indexing(0.25))
        let search = Task { try await index.waitUntilReady() }
        search.cancel()
        await #expect(throws: CancellationError.self) { try await search.value }
        await library.refresh { [.appSearch] }
        #expect(index.state == .indexing(0.25))
        finish.continuation.finish()
        try await index.waitUntilReady()
        await library.refresh { [.appSearch] }
        #expect(index.state == .ready)
        #expect(passes.withLock { $0 } == 1)
    }

    @Test("A download must finish verification before indexing, and a failed index can retry locally")
    func download() async throws {
        let verified = AsyncStream<Void>.makeStream()
        let failed = AsyncStream<Void>.makeStream()
        defer { verified.continuation.finish() }
        let passes = Mutex(0)
        let index = AppIndex { _ in
            let first = passes.withLock { count in
                count += 1
                return count == 1
            }
            if first {
                failed.continuation.finish()
                throw CleanupError.localUnavailable
            }
        }
        let library = LocalLibrary(appIndex: index) { _, _ in
            for await _ in verified.stream {}
        }
        let transfer = try #require(library.download(.appSearch))
        await library.refresh { [.appSearch] }
        #expect(index.state == .idle)
        verified.continuation.finish()
        await transfer.value
        for await _ in failed.stream {}
        while case .indexing = index.state {
            try Task.checkCancellation()
            await Task.yield()
        }
        #expect(index.state == .failed)
        #expect(library.ready.contains(.appSearch))
        index.retry()
        index.retry()
        try await index.waitUntilReady()
        #expect(index.state == .ready)
        #expect(passes.withLock { $0 } == 2)
    }

    @Test("Each time search is turned on or the model arrives counts as a new run, and there's none in between")
    func runs() async throws {
        let index = AppIndex { _ in }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("Unexpected download") }
        library.searchEnabled = false
        await library.refresh { [.appSearch] }
        #expect(index.run == nil)
        library.searchEnabled = true
        let first = try #require(index.run)
        library.searchEnabled = false
        #expect(index.run == nil)
        library.searchEnabled = true
        let second = try #require(index.run)
        #expect(second != first)
        // Getting ready doesn't ask again: the search already waits for it.
        try await index.waitUntilReady()
        #expect(index.run == second)
    }

    @Test("Retrying by hand after a failed index is a new run. A search that retries by itself isn't")
    func retriedRuns() async throws {
        let failing = Mutex(true)
        let index = AppIndex { _ in if failing.withLock({ $0 }) { throw CleanupError.localUnavailable } }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("Unexpected download") }
        await library.refresh { [.appSearch] }
        let first = try #require(index.run)
        // Each search tries the index again. A new run here would have the window ask forever.
        for _ in 0..<3 {
            await #expect(throws: CleanupError.localUnavailable) { try await index.search { [1] } }
            #expect(index.state == .failed && index.run == first)
        }
        failing.withLock { $0 = false }
        index.retry()
        let second = try #require(index.run)
        #expect(second != first)
        #expect(try await index.search { [1] } == [1])
        index.retry()
        #expect(index.state == .ready && index.run == second)
    }

    @Test("A search that finds the index failed gets its answer when its own retry works")
    func searchRetries() async throws {
        let passes = Mutex(0)
        let index = AppIndex { _ in
            if passes.withLock({
                $0 += 1; return $0
            }) == 1 {
                throw CleanupError.localUnavailable
            }
        }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("Unexpected download") }
        await library.refresh { [.appSearch] }
        await #expect(throws: CleanupError.localUnavailable) { try await index.waitUntilReady() }
        let run = index.run
        #expect(try await index.search { [1] } == [1])
        #expect(index.run == run)
    }

    @Test("Turning search off invalidates a pending match even if it is back on when scoring finishes")
    func staleScore() async throws {
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        defer { release.continuation.finish() }
        let index = AppIndex { _ in }
        index.installed(true)
        let pending = Task {
            try await index.search {
                started.continuation.finish()
                for await _ in release.stream {}
                return [0.99]
            }
        }
        for await _ in started.stream {}
        index.installed(false)
        index.installed(true)
        try await index.waitUntilReady()
        release.continuation.finish()
        await #expect(throws: CleanupError.localUnavailable) { try await pending.value }
        let fresh = try await index.search { [0.8] }
        #expect(fresh == [0.8])
    }

    @Test("Removing a prepared model also detaches file search")
    func detached() async throws {
        let removed = Mutex(false)
        let index = AppIndex(onRemoval: { removed.withLock { $0 = true } }) { _ in }
        let library = LocalLibrary(appIndex: index) { _, _ in }
        await library.refresh { [.appSearch] }
        try await index.waitUntilReady()
        #expect(!removed.withLock { $0 })
        await library.refresh { [] }
        #expect(removed.withLock { $0 })
        #expect(index.state == .idle)
    }

    @Test("Removing the model cancels preparation and clears progress")
    func removal() async throws {
        let started = AsyncStream<Void>.makeStream()
        let hold = AsyncStream<Void>.makeStream()
        let cancelled = AsyncStream<Bool>.makeStream()
        defer { hold.continuation.finish() }
        let index = AppIndex { progress in
            started.continuation.finish()
            for await _ in hold.stream {}
            await progress(1)
            cancelled.continuation.yield(Task.isCancelled)
            cancelled.continuation.finish()
        }
        let library = LocalLibrary(appIndex: index) { _, _ in }
        await library.refresh { [.appSearch] }
        for await _ in started.stream {}
        await library.refresh { [] }
        for await stopped in cancelled.stream { #expect(stopped) }
        #expect(index.state == .idle)
        await #expect(throws: CleanupError.localUnavailable) { try await index.waitUntilReady() }
    }
}
