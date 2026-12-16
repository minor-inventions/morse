import Foundation
import MorseCore
import MorseModels

/// Where Morse keeps its preferences. Normally the user's own. A `MORSE_SNAPSHOTS` run
/// (debug builds) gets a copy instead, so the keys and models it switches to for its
/// pictures never reach the real preferences, even if the run is stopped halfway.
@MainActor
enum AppDefaults {
    #if DEBUG
        static let snapshotting = ProcessInfo.processInfo.environment["MORSE_SNAPSHOTS"] != nil
    #else
        static let snapshotting = false
    #endif

    /// Settings, Fix a Word and dictation must all use the same files. A snapshot
    /// can supply fixtures, otherwise it gets a fresh folder for this run.
    static let dictionary: UserWords = {
        #if DEBUG
            if let path = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WORDS"], !path.isEmpty {
                return UserWords(folder: URL(fileURLWithPath: path))
            }
            if snapshotting {
                return UserWords(
                    folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            }
        #endif
        return .standard
    }()

    static let shared: UserDefaults = {
        guard snapshotting, let copy = UserDefaults(suiteName: "fyi.savi.morse.snapshots") else { return .standard }
        let mine = Bundle.main.bundleIdentifier ?? "fyi.savi.morse"
        // Only fixture names may appear in provider screenshots.
        var fixture = UserDefaults.standard.persistentDomain(forName: mine) ?? [:]
        fixture = fixture.filter { !$0.key.hasPrefix("assistant") && !$0.key.hasPrefix("cleanup") }
        fixture["dictationDisabled"] = false
        fixture["assistantBrain"] = "claudeCode"
        fixture["assistantCloud"] = "claudeCode"
        fixture["assistantModels"] = ["claudeCode": "Sonnet", "antigravity": "Gemini Flash"]
        fixture["cleanupEnabled"] = true
        fixture["cleanupProvider"] = "openai"
        fixture["cleanupModels"] = ["openai": CleanupModel.gptLuna.id]
        copy.setPersistentDomain(fixture, forName: "fyi.savi.morse.snapshots")
        return copy
    }()
}

extension AppDefaults {
    static let providerKeys: any KeyStore = snapshotting ? SnapshotKeys() : Keychain()

    /// Synthetic presence only. Even if a preview asks for a credential it gets nothing.
    private struct SnapshotKeys: KeyStore {
        func contains(_ account: String) -> Bool {
            ["openai-compatible:api.openai.com", "fish-audio"].contains(account)
        }
        func key(for account: String) -> String? { nil }
        func setKey(_ key: String?, for account: String) throws { throw CleanupError.noKey }
    }
}
