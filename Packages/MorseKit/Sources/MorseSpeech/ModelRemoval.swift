import Foundation

enum ModelRemoval {
    /// Only unlink the files shipped in the manifest. FluidAudio shares its cache with
    /// other clients, and a download can span more than one directory.
    static func delete(_ pins: [(PinnedModel, URL)]) throws {
        try delete(pins.map { (Array($0.files.keys), $1) })
    }

    static func delete(_ listed: [(paths: [String], folder: URL)]) throws {
        var files: [URL] = []
        var directories: Set<String> = []
        for (paths, folder) in listed {
            for path in paths {
                let url = folder.appending(path: path)
                // A retry may encounter files already removed by the first attempt.
                let attributes: [FileAttributeKey: Any]
                do {
                    attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                } catch CocoaError.fileReadNoSuchFile {
                    continue
                }
                guard attributes[.type] as? FileAttributeType == .typeRegular,
                    url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
                    FileManager.default.isDeletableFile(atPath: url.path)
                else { throw CocoaError(.fileWriteNoPermission) }
                files.append(url)
                var parent = url.deletingLastPathComponent()
                while parent.path.hasPrefix(folder.path + "/") {
                    directories.insert(parent.path)
                    parent.deleteLastPathComponent()
                }
            }
        }
        for file in files {
            guard unlink(file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        }
        // Only empty directories can be removed. Don't recursively delete unlisted files.
        for path in directories.sorted(by: >) { _ = rmdir(path) }
    }
}
