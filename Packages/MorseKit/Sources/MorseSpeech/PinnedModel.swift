import CryptoKit
import Foundation

/// A model downloaded from one fixed Hugging Face commit, never from `main`, and
/// the size and SHA-256 of every file in it, shipped with Morse. A model whose files
/// don't match is never loaded (docs/security/threat-model.md,
/// section 5).
///
/// The hashes come from Morse, not from the server the files come from, so someone who
/// changes the files on Hugging Face (or on the way) can't change the hashes with them.
public struct PinnedModel: Sendable, Equatable {
    public struct File: Sendable, Equatable {
        public let size: Int
        public let sha256: String

        init(_ size: Int, _ sha256: String) {
            self.size = size
            self.sha256 = sha256
        }
    }

    /// The Hugging Face repository, as FluidAudio names it ("FluidInference/bark-3.0-coreml").
    public let repo: String
    /// The commit every file comes from.
    public let revision: String
    /// The model's folder in FluidAudio's cache, `~/Library/Application Support/FluidAudio/Models`,
    /// or for `own` models in Morse's, `~/Library/Application Support/Morse/Models`.
    public let folder: String
    /// Every file the folder may hold, by path inside it.
    public let files: [String: File]

    /// Every model FluidAudio downloads: the Parakeet choices and the word checker.
    public static let all: [PinnedModel] = [
        .clean, .verbatim, .ultra, .wordChecker,
    ]
    /// Every model Morse downloads itself (`ModelDownload`): Parakeet Unified, the MLX models and TinyASR.
    public static let own: [PinnedModel] = [.unified, .cohereNano, .gemma4Small, .embeddingGemma, .tinyASR]

    /// The one file in `unified`.
    static let unifiedFile = "parakeet-unified-en-0.6b-Q8_0.gguf"

    /// Cheap inventory for Settings. Loading still verifies each digest off the main actor.
    func isPresent(in directory: URL) -> Bool {
        files.allSatisfy { path, file in Self.size(of: directory.appending(path: path)) == file.size }
    }

    /// The repositories and the commit to download each from, for FluidAudio's
    /// `ModelRegistry.revisionOverrides`.
    public static var revisions: [String: String] {
        Dictionary(all.map { ($0.repo, $0.revision) }, uniquingKeysWith: { first, _ in first })
    }

    /// The file FluidAudio keeps in a model's folder to say which commit its files came
    /// from. A folder without one predates pinning; one with another commit is replaced.
    static let revisionMarker = ".fluidaudio-revision"

    /// The files in `directory` that aren't what Morse shipped: unknown to it, a different
    /// size, or different bytes. Empty when every file matches. Hidden files (FluidAudio's
    /// revision marker) and an interrupted download's `.partial` files aren't model files
    /// and are skipped. An empty or missing folder is all wrong: there's nothing to load.
    public func mismatches(in directory: URL) -> [String] {
        mismatches(in: directory, digest: Self.sha256)
    }

    func mismatches(in directory: URL, digest: (URL) -> String?) -> [String] {
        let found = Self.modelFiles(in: directory)
        guard !found.isEmpty else { return ["(no files)"] }
        return found.filter { path in
            guard let expected = files[path] else { return true }
            let url = directory.appendingPathComponent(path)
            guard Self.size(of: url) == expected.size else { return true }
            return digest(url) != expected.sha256
        }
        .sorted()
    }

    /// Throws `ModelDidntMatch` unless every file matches. A folder that doesn't match is
    /// deleted, so the next try downloads it again from the pinned commit.
    public func verify(_ directory: URL, model: String) throws {
        try verify(directory, model: model, digest: Self.sha256)
    }

    func verify(_ directory: URL, model: String, digest: (URL) -> String?) throws {
        let wrong = mismatches(in: directory, digest: digest)
        guard !wrong.isEmpty else { return }
        try? FileManager.default.removeItem(at: directory)
        throw ModelDidntMatch(model: model, files: wrong)
    }

    /// A folder downloaded before pinning has no revision marker, so FluidAudio would ask
    /// Hugging Face about it again, and fail with no network. When every file in it matches
    /// this commit already, it's marked as this commit and used as it is, offline.
    /// Returns whether it was adopted. A folder that doesn't match is left for FluidAudio
    /// to replace from the pinned commit.
    @discardableResult
    public func adopt(_ directory: URL) -> Bool {
        let marker = directory.appendingPathComponent(Self.revisionMarker)
        guard !FileManager.default.fileExists(atPath: marker.path), mismatches(in: directory).isEmpty else {
            return false
        }
        return (try? Data((revision + "\n").utf8).write(to: marker, options: .atomic)) != nil
    }

    /// Files under `directory`, by path inside it, minus hidden and partial ones. A
    /// symbolic link counts as a file, and never matches: model files are never links.
    static func modelFiles(in directory: URL) -> [String] {
        let files = FileManager.default
        guard let paths = try? files.subpathsOfDirectory(atPath: directory.path) else { return [] }
        return paths.filter { path in
            let parts = path.split(separator: "/")
            guard !parts.contains(where: { $0.hasPrefix(".") }) else { return false }
            guard !path.hasSuffix(".partial"), !path.hasSuffix(".partial.etag") else { return false }
            // Not followed: a link is reported as one, never as what it points to.
            let type = try? files.attributesOfItem(atPath: directory.appendingPathComponent(path).path)[.type]
            return type as? FileAttributeType != .typeDirectory
        }
    }

    /// Nil for a link or anything that isn't a plain file.
    static func size(of url: URL) -> Int? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            attributes[.type] as? FileAttributeType == .typeRegular
        else { return nil }
        return (attributes[.size] as? NSNumber)?.intValue
    }

    /// Read in 4 MB pieces: a whole model is about 0.2 s on an M-series Mac.
    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return sha256 { try handle.read(upToCount: 4 << 20) }
    }

    /// The digest of the pieces `next` hands over, until nil, an empty piece or a read error.
    /// Foundation autoreleases each piece, so each gets its own pool. Without one, the whole
    /// file, 3.5 GB for Gemma, stays in memory until the caller's pool drains.
    static func sha256(pieces next: () throws -> Data?) -> String {
        var hasher = SHA256()
        func addPiece() -> Bool {
            guard let piece = try? next(), !piece.isEmpty else { return false }
            hasher.update(data: piece)
            return true
        }
        while autoreleasepool(invoking: addPiece) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// A downloaded speech model whose files aren't the ones Morse shipped hashes for. It
/// wasn't loaded, and its folder was deleted so the next try downloads it again.
public struct ModelDidntMatch: LocalizedError, Equatable {
    public let model: String
    /// The files that didn't match, for the log: paths inside the model's folder.
    public let files: [String]

    public var errorDescription: String? {
        "The \(model) download didn't match the copy Morse expects, so it wasn't used."
    }
}
