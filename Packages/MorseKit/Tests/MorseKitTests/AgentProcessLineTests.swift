import Foundation
import Testing

@testable import MorseModels

/// One at a time: other suites start their own processes against a real 5 s limit, and a burst
/// of children from here makes them miss it.
@Suite(.serialized) struct AgentProcessLineTests {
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
        let read = [UInt8](repeating: 97, count: 16_384)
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
        for _ in 0..<500 {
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

    private static func pipe(_ script: String, job: AgentJob = AgentJob()) throws -> AgentProcess {
        let child = Process()
        child.executableURL = URL(filePath: "/bin/sh")
        child.arguments = ["-c", script]
        child.environment = ["PATH": "/usr/bin:/bin"]
        return try AgentProcess(child, job: job, timeout: 60)
    }

    @Test(
        "Whole lines arrive before the end is reported, and a last line without its newline never does",
        arguments: [
            "printf 'one\\n\\n'", "printf 'one\\n\\nhalf'", "printf 'one\\n\\nhalf'; kill -9 $$",
        ])
    func end(script: String) throws {
        let pipe = try Self.pipe(script)
        defer { pipe.close() }
        #expect(try pipe.line() == Data("one".utf8))
        #expect(try pipe.line().isEmpty)
        #expect(throws: AssistantError.cutOff) { try pipe.line() }
    }

    @Test("After a timeout mid-line, the next request gets the whole line")
    func timeout() throws {
        let pipe = try Self.pipe("printf 'ready\\nfirst '; read -r go; printf 'half\\nnext\\n'; read -r go")
        defer { pipe.close() }
        #expect(try pipe.line() == Data("ready".utf8))
        try pipe.beginRequest(timeout: 0.1)
        #expect(throws: AssistantError.timeout) { try pipe.line() }
        try pipe.beginRequest(timeout: 60)
        try pipe.send([:])
        #expect(try pipe.line() == Data("first half".utf8))
        #expect(try pipe.line() == Data("next".utf8))
    }

    @Test("Cancelling stops a wait for the rest of a line")
    func cancellation() throws {
        let job = AgentJob()
        let pipe = try Self.pipe("printf 'ready\\nhalf'; read -r go", job: job)
        defer { pipe.close() }
        #expect(try pipe.line() == Data("ready".utf8))
        DispatchQueue.global().async { job.cancel() }
        #expect(throws: CancellationError.self) { try pipe.line() }
    }

    @Test("A picture near the 14 MB limit arrives whole, then the line after it")
    func longLine() throws {
        let limit = 14 * 1024 * 1024
        let pipe = try Self.pipe("head -c \(limit - 1) /dev/zero | tr '\\0' a; printf '\\nnext\\n'")
        defer { pipe.close() }
        let line = try pipe.line(limit: limit)
        #expect(line == Data(repeating: 97, count: limit - 1))
        #expect(try pipe.line() == Data("next".utf8))
    }

    @Test("A line over the limit is refused")
    func overLimit() throws {
        let pipe = try Self.pipe("head -c 100000 /dev/zero | tr '\\0' a; echo")
        defer { pipe.close() }
        #expect(throws: AssistantError.cutOff) { try pipe.line(limit: 50_000) }
    }

    @Test("100,000 short lines keep their order")
    func shortLines() throws {
        let pipe = try Self.pipe("jot 100000")
        defer { pipe.close() }
        var wrong = 0
        for number in 1...100_000 where try pipe.line() != Data("\(number)".utf8) { wrong += 1 }
        #expect(wrong == 0)
    }
}
