import AppKit
import MorseCore
import MorseDictation
import MorseModels

/// Where Morse keeps its preferences. Normally the user's own. A `MORSE_SNAPSHOTS` run
/// (debug builds) gets a copy instead, so the keys and models it switches to for its
/// pictures never reach the real preferences, even if the run is stopped halfway.
@MainActor
enum AppDefaults {
    /// Fixed for this process. Changing a fixture, shortcut or grant cannot turn input on.
    static let launch: AppLaunch = {
        #if DEBUG || LIVE_TEST
            let testingBuild = true
        #else
            let testingBuild = false
        #endif
        let capture = captureRequested
        return AppLaunch(
            bundleID: Bundle.main.bundleIdentifier, testingBuild: testingBuild, snapshot: capture,
            releaseRunning: !capture
                && !NSRunningApplication.runningApplications(
                    withBundleIdentifier: AppIdentity.release.bundleID
                ).isEmpty)
    }()

    static let captureRequested: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["MORSE_SNAPSHOTS"] != nil || environment["MORSE_SNAPSHOT_FILM"] != nil
            || staging
    }()
    /// `MORSE_PILL_STAGE`: made-up states on the real screen, wherever Morse would show there.
    static let staging = ProcessInfo.processInfo.environment["MORSE_PILL_STAGE"] == "1"

    static let snapshotting = launch == .snapshot
    /// A Debug film without an output folder checks signed startup without showing the pill or loading speech.
    static var startupCheck: Bool {
        #if DEBUG
            snapshotting && WindowTrace.snapshotsFolder == nil
                && ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_FILM"] == "only"
        #else
            false
        #endif
    }
    static let companionStatus = "Shortcuts are off in this copy."

    /// Settings, Fix a Word and dictation must all use the same files. A snapshot
    /// can supply fixtures, otherwise it gets a fresh folder for this run.
    static let dictionary: UserWords = {
        #if DEBUG
            if snapshotting, let path = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WORDS"], !path.isEmpty {
                return UserWords(folder: URL(fileURLWithPath: path))
            }
        #endif
        if snapshotting {
            return UserWords(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        }
        return .standard
    }()

    static let shared: UserDefaults = {
        guard snapshotting, let copy = UserDefaults(suiteName: "fyi.savi.morse.snapshots") else { return .standard }
        let mine = Bundle.main.bundleIdentifier ?? AppIdentity.dev.bundleID
        // Only fixture names may appear in provider screenshots.
        var fixture = startupCheck ? [:] : (UserDefaults.standard.persistentDomain(forName: mine) ?? [:])
        fixture = fixture.filter {
            !$0.key.hasPrefix("assistant") && !$0.key.hasPrefix("cleanup")
                && !$0.key.hasPrefix("meetingSummary")
        }
        fixture["dictationDisabled"] = false
        fixture["cleanupEnabled"] = true
        fixture["cleanupProvider"] = "openai"
        fixture["cleanupModels"] = ["openai": CleanupModel.gptLuna.id]
        if snapshotsSummaries {
            fixture["cleanupEnabled"] = false
            fixture["cleanupProvider"] = nil
            fixture["assistantChatGPTIDs"] = [snapshotAccount.uuidString]
        }
        copy.setPersistentDomain(fixture, forName: "fyi.savi.morse.snapshots")
        return copy
    }()
}

extension AppDefaults {
    /// Pictures of choosing a model for summaries, just after connecting a made-up account.
    static let snapshotsSummaries =
        snapshotting && ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SUMMARIES"] == "1"
    static let snapshotAccount = UUID(uuidString: "5A3C1F0E-0000-4000-8000-000000000001")!
    static let snapshotSecondAccount = UUID(uuidString: "B71D20AC-0000-4000-8000-000000000002")!

    static let providerKeys: any KeyStore =
        snapshotting
        ? SnapshotKeys(
            signedIn: snapshotsSummaries
                ? [
                    "chatgpt." + snapshotAccount.uuidString: "alex@example.com",
                    "chatgpt." + snapshotSecondAccount.uuidString: "alex@work.example",
                ] : [:]) : Keychain()

    /// Synthetic presence only. Even if a preview asks for a credential it gets nothing.
    private struct SnapshotKeys: KeyStore {
        /// Made-up ChatGPT accounts' items and emails, for pictures that need them.
        let signedIn: [String: String]

        func contains(_ account: String) -> Bool {
            if !signedIn.isEmpty { return account == "anthropic" || signedIn[account] != nil }
            return ["openai-compatible:api.openai.com"].contains(account)
        }
        func key(for account: String) -> String? {
            guard let email = signedIn[account] else { return nil }
            return
                #"{"clientID":"-","subject":"-","email":"\#(email)","tokens":{"access":"-","refresh":"-","identity":"-","scopes":["chatgpt.tokens.use.direct"],"expires":4000000000}}"#
        }
        func setKey(_ key: String?, for account: String) throws { throw CleanupError.noKey }
    }
}
