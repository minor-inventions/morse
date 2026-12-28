import CryptoKit
import Foundation
import Testing

@testable import MorseSpeech

/// How a model file is read and hashed: every byte, one 4 MB piece in memory at a time.
@Suite("Model file hashing")
struct ModelHashTests {
    private static let piece = 4 << 20
    private let scratch = TestFolder()

    private func file(_ data: Data) throws -> URL {
        let url = try scratch.write("weight.bin")
        try data.write(to: url)
        return url
    }

    private static func bytes(_ count: Int) -> Data {
        var random = SystemRandomNumberGenerator()
        var data = Data(capacity: count + 8)
        while data.count < count { withUnsafeBytes(of: random.next()) { data.append(contentsOf: $0) } }
        return data.prefix(count)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Test(
        "The digest covers every byte, whatever the size",
        arguments: [0, 1, piece - 1, piece, piece + 1, 2 * piece, 2 * piece + 12_345])
    func digests(size: Int) throws {
        let data = Self.bytes(size)
        let url = try file(data)
        #expect(PinnedModel.sha256(of: url) == Self.digest(data))
        guard size > 0 else { return }
        // The last byte counts too.
        var changed = data
        changed[size - 1] ^= 1
        try changed.write(to: url)
        #expect(PinnedModel.sha256(of: url) == Self.digest(changed))
        #expect(PinnedModel.sha256(of: url) != Self.digest(data))
    }

    @Test("A missing or unreadable file has no digest, so it never matches")
    func unreadable() throws {
        #expect(PinnedModel.sha256(of: scratch.url.appendingPathComponent("missing")) == nil)
        let url = try file(Data("weights".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        #expect(PinnedModel.sha256(of: url) == nil)
    }

    @Test("A read error or an early end partway through never gives the whole file's digest")
    func cutShort() throws {
        let pieces = (0..<3).map { _ in Self.bytes(1000) }
        let whole = Self.digest(pieces.reduce(Data(), +))
        func hash(stopAt stop: Int, with ending: () throws -> Data?) -> String {
            var next = 0
            return PinnedModel.sha256 {
                defer { next += 1 }
                return next == stop ? try ending() : next < pieces.count ? pieces[next] : nil
            }
        }
        #expect(hash(stopAt: 3) { nil } == whole)
        for stop in 0..<3 {
            #expect(hash(stopAt: stop) { throw CocoaError(.fileReadUnknown) } != whole)
            #expect(hash(stopAt: stop) { nil } != whole)
            #expect(hash(stopAt: stop) { Data() } != whole)
        }
    }

    @Test("A file cut short after its size was checked, while it's being read, is refused")
    func truncatedWhileReading() throws {
        let data = Self.bytes(3 * Self.piece)
        let url = try file(data)
        let pinned = PinnedModel(
            repo: "test", revision: "a", folder: "test",
            files: ["weight.bin": .init(data.count, Self.digest(data))])
        #expect(pinned.mismatches(in: scratch.url).isEmpty)
        let reader = try FileHandle(forReadingFrom: url)
        let writer = try FileHandle(forWritingTo: url)
        defer {
            try? reader.close()
            try? writer.close()
        }
        #expect(throws: ModelDidntMatch(model: "Test", files: ["weight.bin"])) {
            try pinned.verify(scratch.url, model: "Test") { _ in
                PinnedModel.sha256 {
                    let piece = try reader.read(upToCount: Self.piece)
                    try writer.truncate(atOffset: UInt64(Self.piece))
                    return piece
                }
            }
        }
    }

    /// Counts live pieces instead of measuring the process, which other tests share.
    @Test("Each piece is let go before the next is read")
    func onePieceAtATime() {
        final class Alive {
            var now = 0
            var most = 0
        }
        final class Piece: NSObject {
            let alive: Alive
            init(_ alive: Alive) {
                self.alive = alive
                alive.now += 1
                alive.most = max(alive.most, alive.now)
            }
            deinit { alive.now -= 1 }
        }
        let alive = Alive()
        var reads = 0
        _ = PinnedModel.sha256 {
            reads += 1
            // Autoreleased, as Foundation does with the data it reads.
            _ = Unmanaged.passRetained(Piece(alive)).autorelease()
            return reads <= 50 ? Data([1]) : nil
        }
        #expect(reads == 51)
        #expect(alive.most == 1)
        #expect(alive.now == 0)
    }
}
