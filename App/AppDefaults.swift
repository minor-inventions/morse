import Foundation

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

    static let shared: UserDefaults = {
        guard snapshotting, let copy = UserDefaults(suiteName: "fyi.savi.morse.snapshots") else { return .standard }
        let mine = Bundle.main.bundleIdentifier ?? "fyi.savi.morse"
        copy.setPersistentDomain(
            UserDefaults.standard.persistentDomain(forName: mine) ?? [:], forName: "fyi.savi.morse.snapshots")
        return copy
    }()
}
