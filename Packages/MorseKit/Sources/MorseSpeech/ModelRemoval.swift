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
                guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
                    PinnedModel.size(of: url) != nil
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
