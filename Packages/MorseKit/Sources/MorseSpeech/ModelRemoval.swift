import Foundation

enum ModelRemoval {
    /// Only unlink the files shipped in the manifest. FluidAudio shares its cache with
    /// other clients, and a download (Kokoro) can span more than one directory.
    static func delete(_ pins: [(PinnedModel, URL)]) throws {
        var files: [URL] = []
        var directories: Set<String> = []
        for (pin, folder) in pins {
            for path in pin.files.keys {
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
