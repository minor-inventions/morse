import AppKit

/// Both live runners drive global keys. Refuse before even checking grants or
/// preferences, and check again after long waits before driving the next take.
enum AppUnderTest {
    static let id = "fyi.savi.morse.dev"
    static let process = "Morse Dev"

    static func audioEnvironment(speakers: Bool) -> [String] {
        ["--env", "MORSE_LIVE_TEST=1", "--env", "MORSE_LIVE_SPEAKERS=\(speakers ? 1 : 0)"]
    }

    static func requireDev(_ path: String) {
        guard let bundle = Bundle(path: path), bundle.bundleIdentifier == id,
            bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String == process
        else {
            print("Live tests require a Morse Dev app (\(id)).")
            exit(1)
        }
    }

    static func requireExclusive(onConflict: () -> Void = {}) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "fyi.savi.morse").isEmpty else {
            print("Installed Morse is running. Live tests need exclusive shortcuts. Run again when Morse is closed.")
            onConflict()
            exit(1)
        }
    }
}
