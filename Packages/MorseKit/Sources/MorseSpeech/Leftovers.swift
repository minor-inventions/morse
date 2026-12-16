import Foundation
import MorseModels

/// What earlier versions of Morse kept for the assistant extras cut on 2026-12-16, which
/// Settings no longer shows: the Fish Audio and Exa keys, and the Phonon voice and the
/// LocalVQE echo canceller downloads. Removed once, at launch. Only Morse's own items: its
/// Keychain accounts and the exact folders it pinned inside FluidAudio's model cache.
/// ponytail: delete this file once no supported version can have left them behind.
public enum Leftovers {
    /// Set once everything is gone, so later launches skip the work.
    public static let doneKey = "leftoversRemoved"
    static let accounts = ["fish-audio", "exa"]
    /// Inside `models`; emptied parents up to `models` go too.
    static let folders = ["pocket-tts/phonon/phonon-31m-en", "localvqe"]
    public static let models = KokoroVoice.models

    /// Removes the leftovers unless that's done. Marks it done only when every removal
    /// worked, so one that failed is tried again at the next launch. Returns how many
    /// items were removed, for the log.
    @discardableResult
    public static func remove(
        defaults: UserDefaults, keys: any KeyStore, models: URL = Leftovers.models, files: FileManager = .default
    ) -> Int {
        guard !defaults.bool(forKey: doneKey) else { return 0 }
        var removed = 0
        var failed = false
        for account in accounts where keys.contains(account) {
            do {
                try keys.setKey(nil, for: account)
                removed += 1
            } catch {
                failed = true
            }
        }
        for folder in folders {
            let url = models.appendingPathComponent(folder, isDirectory: true)
            guard files.fileExists(atPath: url.path) else { continue }
            do {
                try files.removeItem(at: url)
                removed += 1
                removeEmptyParents(of: url, below: models, files: files)
            } catch {
                failed = true
            }
        }
        if !failed { defaults.set(true, forKey: doneKey) }
        return removed
    }

    /// `pocket-tts/phonon` held only Phonon: its folders go once empty, never `models` itself.
    private static func removeEmptyParents(of url: URL, below models: URL, files: FileManager) {
        var parent = url.deletingLastPathComponent().standardizedFileURL
        let root = models.standardizedFileURL.path
        while parent.path.hasPrefix(root + "/"),
            (try? files.contentsOfDirectory(atPath: parent.path))?.isEmpty == true
        {
            try? files.removeItem(at: parent)
            parent = parent.deletingLastPathComponent().standardizedFileURL
        }
    }
}
