import Foundation
import Testing

@testable import MorseDo

@Suite struct StepLogTests {
    @Test("Past its size Morse's own log moves to .old and starts again; an older readable one is locked")
    func logLimits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("steps.jsonl")
        let log = StepLog(url: url, owned: true)
        let step = StepTiming(
            run: UUID(), date: Date(timeIntervalSince1970: 0), provider: "P", model: "m", live: false, turn: 1,
            step: .observe, at: 1)
        func mode(_ path: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        }

        try Data("{}\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try log.add(step)
        #expect(try mode(url.path) == 0o600 && log.load() == [step])

        let full = Data(repeating: UInt8(ascii: "x"), count: StepLog.largest + 1)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: full)
        try handle.close()
        // As an older build would have left it: readable, and already past the limit.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        var next = step
        next.at = 2
        try log.add(next)
        #expect(log.load() == [next])
        let old = url.path + ".old"
        let first = try StepLog.encoder.encode(step).count + 1
        #expect(try Data(contentsOf: URL(fileURLWithPath: old)).count == 3 + first + full.count)
        #expect(try mode(old) == 0o600 && mode(url.path) == 0o600)
    }

    @Test("A file named with --log is only appended to: never moved, and its mode is left alone")
    func namedFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("notes.txt")
        let before = Data(repeating: UInt8(ascii: "x"), count: StepLog.largest + 10)
        try before.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        let step = StepTiming(
            run: UUID(), date: Date(timeIntervalSince1970: 0), provider: "P", model: "m", live: false, turn: 1,
            step: .observe, at: 1)
        try StepLog(url: url).add(step)
        let after = try Data(contentsOf: url)
        #expect(after.prefix(before.count) == before && after.count > before.count)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o644)
    }
}
