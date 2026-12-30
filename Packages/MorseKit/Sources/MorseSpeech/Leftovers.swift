import Foundation
import MorseModels

/// What earlier versions of Morse kept for the assistant extras cut on 2026-12-16, which
/// Settings no longer shows: the Fish Audio and Exa keys, and the Phonon voice and the
/// LocalVQE echo canceller downloads. Removed once, at launch. Only Morse's own items: its
/// Keychain accounts, and the exact model it pinned in FluidAudio's shared model cache.
/// ponytail: delete this file once no supported version can have left them behind.
public enum Leftovers {
    /// Set once everything is gone.
    public static let doneKey = "leftoversRemoved"
    /// Launches that tried. A removal that keeps failing stops being retried after `maxAttempts`.
    public static let attemptsKey = "leftoversAttempts"
    public static let maxAttempts = 3
    static let accounts = ["fish-audio", "exa"]

    /// A model to delete inside `models`, and files beside it that go too only when nothing
    /// else is left there: another app's LocalVQE build shares `localvqe/` and its config.
    struct Target {
        let path: String
        let alsoIfAlone: Set<String>
    }

    static let targets = [
        Target(path: "pocket-tts/phonon/phonon-31m-en", alsoIfAlone: []),
        Target(
            path: "localvqe/localvqe-v1.2-1.3M-16ms.mlmodelc", alsoIfAlone: ["config.json", ".fluidaudio-revision"]),
    ]
    public static let models = URL.applicationSupportDirectory.appendingPathComponent(
        "FluidAudio/Models", isDirectory: true)

    public struct Outcome: Sendable, Equatable {
        /// Items found and removed, for the log.
        public var removed = 0
        /// Every removal worked, or there was nothing to remove.
        public var complete = true
    }

    /// Set once Qwen3 1.7B, which Gemma 4 E2B replaced, is gone or was never here. Its own flag:
    /// most Macs ran the first pass before E2B came.
    public static let replacedTextKey = "replacedTextRemoved"

    /// Qwen3 1.7B's folder, once cleanup doesn't use the downloaded model: Local models no
    /// longer lists it, so nothing else would remove it. While cleanup does use it,
    /// it stays until Gemma 4 E2B loads, and `DownloadedText` removes it then.
    public static func removeReplacedText(
        inUse: Bool, defaults: UserDefaults, store: URL = CohereSpeech.store, files: FileManager = .default
    ) -> Outcome {
        guard !inUse else { return Outcome() }
        return removeOnce(
            TextWeights.qwen3.pinned.folder, key: replacedTextKey, defaults: defaults, store: store, files: files)
    }

    /// Set once Perplexity's Decider Flash, the decision model on this Mac cut on 2026-12-17, is
    /// gone or was never here. Nothing uses it any more.
    public static let removedDeciderKey = "deciderRemoved"
    static let deciderFolder = "pplx-decider-flash-v1.3"

    public static func removeDecider(
        defaults: UserDefaults, store: URL = CohereSpeech.store, files: FileManager = .default
    ) -> Outcome {
        removeOnce(deciderFolder, key: removedDeciderKey, defaults: defaults, store: store, files: files)
    }

    /// Set once Parakeet Clean and Verbatim, the speech models cut on 2026-12-30, are gone or were never here.
    public static let removedParakeetKey = "oldParakeetRemoved"
    static let parakeetFolders = ["bark-3.0-clean", "bark-3.0"]
    /// The commit Morse downloaded both from. Another commit's files, or unmarked ones, aren't Morse's.
    static let parakeetRevision = "73b0c0da665d29ea0332e9f0d32da8e26a4cdb38"
    /// Every file Morse downloaded into each.
    static let parakeetFiles =
        ["Decoder", "Encoder", "JointDecisionv3", "Preprocessor"].flatMap { part in
            ["analytics/coremldata.bin", "coremldata.bin", "model.mil", "weights/weight.bin"].map {
                "\(part).mlmodelc/\($0)"
            }
        } + ["Decoder", "JointDecisionv3", "Preprocessor"].map { "\($0).mlmodelc/metadata.json" }
        + ["parakeet_vocab.json"]

    /// Once `active`, the model that replaced them, has loaded. The files go off the main thread.
    @MainActor public static func removeOldParakeet(
        active: SpeechModel?, defaults: UserDefaults, models: URL = Leftovers.models
    ) async -> Outcome {
        guard active != nil, !defaults.bool(forKey: removedParakeetKey) else { return Outcome() }
        let outcome = await Task.detached(priority: .utility) { deleteOldParakeet(models) }.value
        if outcome.complete { defaults.set(true, forKey: removedParakeetKey) }
        return outcome
    }

    /// File by file: other apps share FluidAudio's cache and can keep other files in the same folders.
    private static func deleteOldParakeet(_ models: URL) -> Outcome {
        let files = FileManager.default
        var outcome = Outcome()
        for name in parakeetFolders {
            let folder = models.appendingPathComponent(name, isDirectory: true)
            let marker = folder.appendingPathComponent(PinnedModel.revisionMarker)
            guard exists(folder, below: models, files: files), PinnedModel.size(of: marker) != nil,
                let revision = try? String(contentsOf: marker, encoding: .utf8),
                revision.trimmingCharacters(in: .whitespacesAndNewlines) == parakeetRevision
            else { continue }
            // With what an interrupted download leaves beside a file.
            let listed = parakeetFiles.flatMap { [$0, $0 + ".partial", $0 + ".partial.etag"] }
            do {
                try ModelRemoval.delete([(listed, folder)])
                try tidy(folder, alsoIfAlone: [PinnedModel.revisionMarker], below: models, files: files)
                outcome.removed += 1
            } catch {
                outcome.complete = false
            }
        }
        return outcome
    }

    /// Set once the old Ask assistant's debug snapshots are gone or were never here: screen
    /// pictures and what was sent, kept only behind a hidden switch. Do it replaced Ask.
    public static let removedAskDebugKey = "askDebugRemoved"
    /// `~/Library/Application Support/Morse`, where Ask kept `Debug/`.
    public static var askFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Morse", directoryHint: .isDirectory)
    }

    public static func removeAskDebug(
        defaults: UserDefaults, folder: URL = askFolder, files: FileManager = .default
    ) -> Outcome {
        removeOnce("Debug", key: removedAskDebugKey, defaults: defaults, store: folder, files: files)
    }

    /// Model downloads that failed and weren't tried again, or whose model Morse no longer
    /// downloads: up to 3.55 GB each in the temporary folder. Every launch, not once.
    public static func removePartialDownloads() -> Int {
        ModelDownload.removeLeftovers(keeping: Set(PinnedModel.own.map(\.revision)))
    }

    /// One folder in `store`, until `key` says it's gone.
    private static func removeOnce(
        _ folder: String, key: String, defaults: UserDefaults, store: URL, files: FileManager
    ) -> Outcome {
        var outcome = Outcome()
        guard !defaults.bool(forKey: key) else { return outcome }
        let url = store.appendingPathComponent(folder, isDirectory: true)
        if exists(url, below: store, files: files) {
            do {
                try files.removeItem(at: url)
                outcome.removed = 1
            } catch {
                outcome.complete = false
            }
        }
        if outcome.complete { defaults.set(true, forKey: key) }
        return outcome
    }

    /// Whether this launch should try.
    public static func due(_ defaults: UserDefaults) -> Bool {
        !defaults.bool(forKey: doneKey) && defaults.integer(forKey: attemptsKey) < maxAttempts
    }

    /// Counts this launch's try, and marks it done when it worked.
    public static func record(_ outcome: Outcome, in defaults: UserDefaults) {
        defaults.set(defaults.integer(forKey: attemptsKey) + 1, forKey: attemptsKey)
        if outcome.complete { defaults.set(true, forKey: doneKey) }
    }

    /// Removes the keys and models. Touches no preferences: `record` does that, on the caller's side.
    public static func remove(
        keys: any KeyStore, models: URL = Leftovers.models, files: FileManager = .default
    ) -> Outcome {
        var outcome = Outcome()
        for account in accounts {
            // Deleted whether or not the lookup saw it: a missing item is not an error.
            let had = keys.contains(account)
            do {
                try keys.setKey(nil, for: account)
                if had { outcome.removed += 1 }
            } catch {
                outcome.complete = false
            }
        }
        for target in targets {
            let url = models.appendingPathComponent(target.path, isDirectory: true)
            guard exists(url, below: models, files: files) else { continue }
            do {
                try files.removeItem(at: url)
                outcome.removed += 1
                try tidy(url.deletingLastPathComponent(), alsoIfAlone: target.alsoIfAlone, below: models, files: files)
            } catch {
                outcome.complete = false
            }
        }
        return outcome
    }

    /// Present, and reached only through real folders: a symbolic link anywhere below
    /// `models`, or `models` (or the folder it's in) being one, pointing at a model library
    /// shared with other apps, say, is left alone.
    private static func exists(_ url: URL, below models: URL, files: FileManager) -> Bool {
        func isFolder(_ path: URL) -> Bool {
            (try? files.attributesOfItem(atPath: path.path)[.type] as? FileAttributeType) == .typeDirectory
        }
        guard isFolder(models.deletingLastPathComponent()), isFolder(models) else { return false }
        let parts = url.pathComponents.dropFirst(models.pathComponents.count)
        var path = models
        for part in parts {
            path.appendPathComponent(part)
            guard isFolder(path) else { return false }
        }
        return !parts.isEmpty
    }

    /// The folder the model was in: its companions go if they're all that's left, then
    /// every folder emptied up to `models`, never `models` itself.
    private static func tidy(_ folder: URL, alsoIfAlone: Set<String>, below models: URL, files: FileManager) throws {
        var folder = folder
        var companions = alsoIfAlone
        while folder.pathComponents.count > models.pathComponents.count,
            let left = try? files.contentsOfDirectory(atPath: folder.path),
            Set(left).isSubset(of: companions)
        {
            for name in left { try files.removeItem(at: folder.appendingPathComponent(name)) }
            try files.removeItem(at: folder)
            folder.deleteLastPathComponent()
            companions = []
        }
    }
}
