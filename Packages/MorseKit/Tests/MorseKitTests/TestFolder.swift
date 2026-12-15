import Foundation

/// Checked-in fixtures are relative to the repository, regardless of the test runner's working directory.
let morseRepository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../..").standardizedFileURL

/// Swift Testing makes a fresh suite for each test. Keep one of these as
/// a stored property so a failed expectation also releases the test's files.
final class TestFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }
}
