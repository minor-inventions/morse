import Foundation

/// Owner-only from creation. Rename the complete file in one operation.
enum PrivateFile {
    static func write(_ data: Data, to url: URL) throws {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        if !files.fileExists(atPath: folder.path) {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let temporary = folder.appendingPathComponent(".morse-\(UUID().uuidString).json")
        // open(2) with the mode, not FileManager: that writes first and sets permissions after.
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
            guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
        // A file from before this check, or one copied in, is made owner-only too.
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {}
    }
}
