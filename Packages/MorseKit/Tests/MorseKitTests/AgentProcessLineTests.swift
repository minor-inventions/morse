import Foundation
import Testing

@testable import MorseModels

@Suite struct AgentProcessLineTests {
    // MARK: Framing, without a process

    /// The framing before `LineBuffer`: search everything again after each read.
    private struct Rescanning {
        var pending = Data()

        mutating func next(limit: Int) throws -> Data? {
            if let end = pending.firstIndex(of: 10) {
                guard end - pending.startIndex <= limit else { throw AssistantError.cutOff }
                let frame = pending[..<end]
                pending.removeSubrange(...end)
                return frame
            }
            guard pending.count < limit else { throw AssistantError.cutOff }
            return nil
        }
    }

    private static func outcome(_ next: () throws -> Data?) -> Result<Data?, AssistantError> {
        Result(catching: next).mapError { $0 as! AssistantError }
    }

    private static func lines(_ reads: [String], limit: Int = 100) throws -> [String] {
        var buffer = LineBuffer()
        var lines: [String] = []
        for read in reads {
            buffer.append(Array(read.utf8)[...])
            while let line = try buffer.next(limit: limit) { lines.append(String(decoding: line, as: UTF8.self)) }
        }
        return lines
    }

    @Test(
        "Lines come out whole, wherever the reads fall",
        arguments: [
            (["one\n", "two\n"], ["one", "two"]),
            (["one", "\ntwo", "\n"], ["one", "two"]),
            (["one\ntwo\nthree\nfo", "ur\n"], ["one", "two", "three", "four"]),
            (["o", "n", "e", "\n", "t", "w", "o", "\n"], ["one", "two"]),
            (["\n\none\n", "\n"], ["", "", "one", ""]),
            (["one\nunfinished"], ["one"]),
        ])
    func framing(reads: [String], expected: [String]) throws {
        #expect(try Self.lines(reads) == expected)
    }

    @Test("A line may be as long as the limit, and no longer")
    func limit() throws {
        #expect(try Self.lines(["12345\n"], limit: 5) == ["12345"])
        #expect(try Self.lines(["1234", "5\n"], limit: 5) == ["12345"])
        #expect(throws: AssistantError.cutOff) { try Self.lines(["123456\n"], limit: 5) }
        #expect(throws: AssistantError.cutOff) { try Self.lines(["12345"], limit: 5) }
    }

    @Test("A long line is searched once, not again after every read")
    func searchedOnce() throws {
        var buffer = LineBuffer()
        let read = [UInt8](repeating: 97, count: 1000)
        for _ in 0..<100 {
            buffer.append(read[...])
            #expect(try buffer.next(limit: .max) == nil)
        }
        buffer.append([10, 98, 10])
        #expect(try buffer.next(limit: .max)?.count == 100 * read.count)
        #expect(try buffer.next(limit: .max) == Data([98]))
        #expect(buffer.examined == 100 * read.count + 3)
    }

    @Test("Random reads and limits give the same lines and refusals as searching everything again")
    func matchesRescanning() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<100 {
            var buffer = LineBuffer()
            var old = Rescanning()
            let newlines = Int.random(in: 2...40, using: &random)
            for _ in 0..<30 {
                let read = (0..<Int.random(in: 0...20, using: &random)).map { _ in
                    Int.random(in: 0..<newlines, using: &random) == 0 ? 10 : UInt8.random(in: 0...255, using: &random)
                }
                buffer.append(read[...])
                old.pending.append(contentsOf: read)
                // A refusal keeps the buffer, so a later call with another limit must agree too.
                for _ in 0..<4 {
                    let limit = Int.random(in: 0...60, using: &random)
                    let new = Self.outcome { try buffer.next(limit: limit) }
                    #expect(new == Self.outcome { try old.next(limit: limit) })
                }
            }
        }
    }

    // MARK: Through a real child's pipe

    /// Each step's line, or what it threw. Reading blocks, so it gets a thread of its own, as in
    /// the app: blocking a test's thread can starve every other test on a small Mac.
    private static func read(
        _ script: String, _ steps: @escaping @Sendable (AgentProcess, (() throws -> Data) -> Void) throws -> Void
    ) async throws -> [String] {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue(label: "AgentProcessLineTests").async {
                done.resume(
                    with: Result {
                        let child = Process()
                        child.executableURL = URL(filePath: "/bin/sh")
                        child.arguments = ["-c", script]
                        let pipe = try AgentProcess(helper: child, timeout: 30)
                        defer { pipe.close() }
                        var seen: [String] = []
                        try steps(pipe) { line in
                            do { seen.append(String(decoding: try line(), as: UTF8.self)) } catch {
                                seen.append("\(error)")
                            }
                        }
                        return seen
                    })
            }
        }
    }

    @Test("A timeout mid-line loses nothing, and a child dying mid-line ends the reading")
    func timeoutThenDeath() async throws {
        let seen = try await Self.read(
            "printf 'ready\\nfirst '; read -r go; printf 'half\\n\\nunfinished'; kill -9 $$"
        ) { pipe, note in
            note { try pipe.line() }
            try pipe.beginRequest(timeout: 0.05)
            note { try pipe.line() }
            try pipe.beginRequest(timeout: 30)
            try pipe.send([:])
            for _ in 0..<3 { note { try pipe.line() } }
        }
        #expect(seen == ["ready", "timeout", "first half", "", "cutOff"])
    }

    @Test("Cancelling mid-line stops the reading")
    func cancellation() async throws {
        let seen = try await Self.read("printf 'ready\\nhalf'; read -r go") { pipe, note in
            note { try pipe.line() }
            pipe.interrupt()
            note { try pipe.line() }
        }
        #expect(seen == ["ready", "CancellationError()"])
    }
}
