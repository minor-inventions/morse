import Foundation

public enum CodingError: LocalizedError, Equatable {
    case unsupported, stale, invalidProposal, noChange, tooLarge, notesTooLarge, emptyBrief, cannotSave

    public var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a UTF-8 source file inside this project. Hidden files and links are excluded."
        case .stale: "The file changed since review. Reload it before continuing."
        case .invalidProposal: "The proposed edits don’t match the file unambiguously. Nothing was changed."
        case .noChange: "No edit proposed. Refine the brief or choose another source file."
        case .tooLarge: "Choose a smaller file or remove some context. The review is limited to 128 KB."
        case .notesTooLarge: "Shorten your notes to 8 KB or less before saving."
        case .emptyBrief: "Describe the change you want."
        case .cannotSave: "Couldn’t save the change. Check the file’s permissions."
        }
    }
}

/// A file the user picked, snapshotted for review. The model never supplies a path.
/// No implicit project scan, directory expansion, environment files or links.
public struct CodingSource: Sendable {
    public static let limit = 128 * 1024
    public static let extensions = Set([
        "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "go", "rs", "py", "rb", "js", "jsx", "ts", "tsx",
        "java", "kt", "css", "html", "vue", "svelte", "php", "dart", "cs", "scala", "ex", "exs", "sql",
    ])

    public let project: URL
    public let file: URL
    public let path: String
    public let contents: String
    private let mode: mode_t

    public init(project: URL, file: URL) throws {
        guard project.isFileURL, file.isFileURL, Self.extensions.contains(file.pathExtension.lowercased()) else {
            throw CodingError.unsupported
        }
        let root = project.standardizedFileURL
        let prefix = root.path + "/"
        let chosen = file.standardizedFileURL.path
        guard chosen.hasPrefix(prefix) else { throw CodingError.unsupported }
        path = String(chosen.dropFirst(prefix.count))
        self.project = root.resolvingSymlinksInPath()
        self.file = self.project.appendingPathComponent(path)
        guard !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
            self.file.resolvingSymlinksInPath().path == self.file.path
        else { throw CodingError.unsupported }

        let descriptor = open(self.file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw CodingError.unsupported }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw CodingError.unsupported
        }
        guard info.st_size <= Self.limit else { throw CodingError.tooLarge }
        mode = info.st_mode & 0o777
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        guard let bytes = try handle.read(upToCount: Self.limit + 1), bytes.count == info.st_size,
            !bytes.contains(0), let source = String(data: bytes, encoding: .utf8)
        else { throw CodingError.unsupported }
        contents = source
    }

    public func verify() throws { try verify(contents) }

    @discardableResult fileprivate func verify(_ expected: String) throws -> CodingSource {
        guard let fresh = try? Self(project: project, file: file),
            fresh.file == file, fresh.mode == mode, fresh.contents.utf8.elementsEqual(expected.utf8)
        else { throw CodingError.stale }
        return fresh
    }

    /// Write next to the destination. Check its identity and all bytes immediately
    /// before replacing it. An interrupted write never leaves half a source file.
    fileprivate func replace(_ expected: String, with text: String) throws {
        try verify(expected)
        let original = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard original >= 0 else { throw CodingError.stale }
        defer { close(original) }
        var before = stat()
        guard fstat(original, &before) == 0, before.st_mode & S_IFMT == S_IFREG, before.st_nlink == 1,
            before.st_mode & 0o7777 == mode, mode & 0o222 != 0, access(file.path, W_OK) == 0
        else { throw CodingError.cannotSave }
        let temporary = file.deletingLastPathComponent().appendingPathComponent(".morse-\(UUID().uuidString)")
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CodingError.cannotSave }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: Data(text.utf8))
        // Keep the replacement private until its access rules and extended attributes
        // (including Finder tags) are in place. Never silently change the owner or group.
        var replacement = stat()
        guard fstat(fd, &replacement) == 0, replacement.st_uid == before.st_uid,
            replacement.st_gid == before.st_gid,
            fcopyfile(original, fd, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL)) == 0,
            fchmod(fd, mode) == 0
        else { throw CodingError.cannotSave }
        try handle.close()
        try verify(expected)
        var current = stat()
        guard lstat(file.path, &current) == 0, current.st_ino == before.st_ino, current.st_dev == before.st_dev,
            current.st_ctimespec.tv_sec == before.st_ctimespec.tv_sec,
            current.st_ctimespec.tv_nsec == before.st_ctimespec.tv_nsec
        else { throw CodingError.stale }
        guard rename(temporary.path, file.path) == 0 else { throw CodingError.cannotSave }
    }
}

/// An inert, exact patch for one approved source. The same replacements the user
/// reads are the only ones applied. Reject guesses, ambiguity and overlapping edits.
public struct CodingProposal: Sendable {
    public struct Edit: Sendable {
        public let line: Int
        public let before: String
        public let after: String
        fileprivate let range: Range<Int>
    }

    private struct Reply: Decodable {
        struct Replacement: Decodable { let before, after: String }
        let summary: String
        let edits: [Replacement]
    }

    public let source: CodingSource
    public let summary: String
    public let edits: [Edit]
    public let updated: String

    public init(answer: String, source: CodingSource) throws {
        var json = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```json\n"), json.hasSuffix("```") {
            json = String(json.dropFirst(8).dropLast(3))
        }
        guard json.utf8.count <= CodingSource.limit,
            let reply = try? JSONDecoder().decode(Reply.self, from: Data(json.utf8)), reply.edits.count <= 32
        else { throw CodingError.invalidProposal }
        guard !reply.edits.isEmpty else { throw CodingError.noChange }
        self.source = source
        summary = String(reply.summary.prefix(600))
        var bytes = Data(source.contents.utf8)
        edits = try reply.edits.map { change -> Edit in
            let search = Data(change.before.utf8)
            guard !search.isEmpty, !change.after.utf8.contains(0), !change.after.utf8.elementsEqual(search),
                let range = bytes.range(of: search),
                bytes.range(of: search, in: (range.lowerBound + 1)..<bytes.endIndex) == nil
            else { throw CodingError.invalidProposal }
            let line = bytes.prefix(range.lowerBound).count(where: { $0 == 10 }) + 1
            return Edit(line: line, before: change.before, after: change.after, range: range)
        }.sorted { $0.range.lowerBound < $1.range.lowerBound }
        var next = bytes.endIndex
        for edit in edits.reversed() {
            guard edit.range.upperBound <= next else { throw CodingError.invalidProposal }
            bytes.replaceSubrange(edit.range, with: edit.after.utf8)
            next = edit.range.lowerBound
        }
        guard bytes.count <= CodingSource.limit else { throw CodingError.tooLarge }
        guard let proposed = String(data: bytes, encoding: .utf8),
            !proposed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !proposed.utf8.elementsEqual(source.contents.utf8)
        else { throw CodingError.invalidProposal }
        updated = proposed
    }

    /// A follow-up brief can reuse exactly the bytes that were tested, without reopening the file.
    @discardableResult public func verifyApplied() throws -> CodingSource { try source.verify(updated) }
    public func apply(references: [CodingSource] = []) throws {
        try references.forEach { try $0.verify() }
        try source.replace(source.contents, with: updated)
    }
    public func undo() throws { try source.replace(updated, with: source.contents) }
}
