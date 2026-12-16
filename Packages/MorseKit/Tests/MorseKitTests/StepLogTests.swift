import Foundation
import Testing

@testable import MorseDo

@Suite struct StepLogTests {
    @Test("Past its size Morse's own log keeps its newer half, and an old file is made owner-only again")
    func logLimits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("steps.jsonl")
        let old = StepTiming(
            run: UUID(), date: Date(timeIntervalSince1970: 0), provider: "P", model: "m", live: false, turn: 1,
            step: .observe, at: 1)
        let line = String(decoding: try StepLog.encoder.encode(old), as: UTF8.self) + "\n"
        let lines = StepLog.largest / line.utf8.count + 2
        try String(repeating: line, count: lines).write(to: url, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)

        let log = StepLog(url: url, owned: true)
        var new = old
        new.at = 2
        try log.add(new)
        let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(size <= StepLog.largest / 2 + line.utf8.count)
        let kept = log.load()
        #expect(kept.count == size / line.utf8.count && kept.last == new)
        #expect(kept.dropLast().allSatisfy { $0 == old })
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("A file named with --log is only appended to: never trimmed, and its mode is left alone")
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
