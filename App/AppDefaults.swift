import Foundation
import MorseCore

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
    private static let wordFolder: URL? = {
        #if DEBUG
            if let path = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WORDS"], !path.isEmpty {
                return URL(fileURLWithPath: path)
            }
            if snapshotting {
                return FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            }
        #endif
        return nil
    }()

    static let words = wordFolder.map { WordFile(url: $0.appendingPathComponent("words.txt")) } ?? .standard
    static let learned = wordFolder.map { LearnedWords(url: $0.appendingPathComponent("learned.txt")) } ?? .standard

    static let shared: UserDefaults = {
        guard snapshotting, let copy = UserDefaults(suiteName: "fyi.savi.morse.snapshots") else { return .standard }
        let mine = Bundle.main.bundleIdentifier ?? "fyi.savi.morse"
        copy.setPersistentDomain(
            UserDefaults.standard.persistentDomain(forName: mine) ?? [:], forName: "fyi.savi.morse.snapshots")
        return copy
    }()
}
