import Foundation

/// Checked-in fixtures are relative to the repository, regardless of the test runner's working directory.
let morseRepository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../..").standardizedFileURL

/// Swift Testing makes a fresh suite for each test. Keep one of these as
/// a stored property so a failed expectation also releases the test's files.
final class TestFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-tests-\(UUID().uuidString)")

    @discardableResult func write(_ path: String, _ text: String = "") throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func executable(_ path: String, _ script: String) throws -> URL {
        let file = try write(path, script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
