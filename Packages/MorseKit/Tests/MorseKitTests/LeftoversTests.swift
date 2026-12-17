import Foundation
import MorseDecide
import MorseModels
import Testing

@testable import MorseSpeech

/// The one-time removal of what the cut assistant extras left on the Mac.
@Suite struct LeftoversTests {
    private let folder = TestFolder()
    private var models: URL { folder.url.appendingPathComponent("Models", isDirectory: true) }

    private func make(_ path: String, file: String = "model.bin") throws {
        let url = models.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent(file))
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: models.appendingPathComponent(path).path)
    }

    /// Fresh preferences, removed when the test ends.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "morse-leftovers-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("Qwen3 1.7B goes once nothing uses the downloaded model, and only its own folder")
    func removesReplacedText() throws {
        try withDefaults { defaults in
            let qwen = TextWeights.qwen3.pinned.folder
            try make(qwen)
            try make(TextWeights.standard.pinned.folder)
            // Still cleaning with it (E2B not loaded yet, or its download cancelled): kept.
            #expect(Leftovers.removeReplacedText(inUse: true, defaults: defaults, store: models) == .init())
            #expect(exists(qwen) && !defaults.bool(forKey: Leftovers.replacedTextKey))
            #expect(
                Leftovers.removeReplacedText(inUse: false, defaults: defaults, store: models)
                    == .init(removed: 1, complete: true))
            #expect(!exists(qwen) && exists(TextWeights.standard.pinned.folder))
            #expect(defaults.bool(forKey: Leftovers.replacedTextKey))
            // Once done, never again, even if a later eval downloads Qwen3 back.
            try make(qwen)
            #expect(Leftovers.removeReplacedText(inUse: false, defaults: defaults, store: models) == .init())
            #expect(exists(qwen))
        }
    }

    @Test("Decider Flash goes once, and only its own folder; a saved On this Mac reads as None")
    func removesDecider() throws {
        try withDefaults { defaults in
            try make(Leftovers.deciderFolder)
            try make(TextWeights.standard.pinned.folder)
            #expect(Leftovers.removeDecider(defaults: defaults, store: models) == .init(removed: 1, complete: true))
            #expect(!exists(Leftovers.deciderFolder) && exists(TextWeights.standard.pinned.folder))
            try make(Leftovers.deciderFolder)
            #expect(Leftovers.removeDecider(defaults: defaults, store: models) == .init())
            #expect(exists(Leftovers.deciderFolder))
            defaults.set("local", forKey: DecisionModel.key)
            #expect(DecisionModel.saved(in: defaults) == .off)
        }
    }

    @Test("The old assistant's debug snapshots go once, and nothing else in Morse's folder")
    func removesAskDebug() throws {
        try withDefaults { defaults in
            try make("Debug/turn-1", file: "picture.jpg")
            try make("Logs")
            #expect(Leftovers.removeAskDebug(defaults: defaults, folder: models) == .init(removed: 1, complete: true))
            #expect(!exists("Debug") && exists("Logs"))
            try make("Debug")
            #expect(Leftovers.removeAskDebug(defaults: defaults, folder: models) == .init())
            #expect(exists("Debug"))
        }
    }

    @Test("Removes the Fish Audio and Exa keys and the Phonon and LocalVQE models, and nothing else")
    func removesOnlyLeftovers() throws {
        let keys = ProviderTestKeys()
        for account in ["fish-audio", "exa", "openai"] { try keys.setKey("k", for: account) }
        try make("pocket-tts/phonon/phonon-31m-en")
        try make("localvqe/localvqe-v1.2-1.3M-16ms.mlmodelc")
        try make("localvqe", file: "config.json")
        for path in ["kokoro", "pocket-tts/other"] { try make(path) }

        #expect(Leftovers.remove(keys: keys, models: models) == .init(removed: 4, complete: true))
        #expect(keys.accounts == ["openai"])
        #expect(!exists("pocket-tts/phonon") && !exists("localvqe"))
        #expect(exists("kokoro") && exists("pocket-tts/other"))
    }

    @Test("Another app's LocalVQE build keeps the shared folder and its config; emptied folders go, never Models")
    func sharedFolder() throws {
        try make("localvqe/localvqe-v1.2-1.3M-16ms.mlmodelc")
        try make("localvqe/localvqe-v1.3-4M-32ms.mlmodelc")
        try make("localvqe", file: "config.json")
        try make("pocket-tts/phonon/phonon-31m-en")
        #expect(Leftovers.remove(keys: ProviderTestKeys(), models: models).complete)
        #expect(!exists("localvqe/localvqe-v1.2-1.3M-16ms.mlmodelc"))
        #expect(exists("localvqe/localvqe-v1.3-4M-32ms.mlmodelc") && exists("localvqe/config.json"))
        #expect(!exists("pocket-tts") && exists(""))
    }

    @Test("A folder reached through a symbolic link is left alone")
    func symbolicLink() throws {
        let elsewhere = folder.url.appendingPathComponent("Elsewhere", isDirectory: true)
        let pack = elsewhere.appendingPathComponent("phonon/phonon-31m-en", isDirectory: true)
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: models.appendingPathComponent("pocket-tts"), withDestinationURL: elsewhere)
        #expect(Leftovers.remove(keys: ProviderTestKeys(), models: models) == .init(removed: 0, complete: true))
        #expect(FileManager.default.fileExists(atPath: pack.path))
    }

    @Test("A model store that is itself a symbolic link (a shared library) is left alone")
    func linkedStore() throws {
        try withDefaults { defaults in
            let shared = folder.url.appendingPathComponent("Shared", isDirectory: true)
            let decider = shared.appendingPathComponent(Leftovers.deciderFolder, isDirectory: true)
            try FileManager.default.createDirectory(at: decider, withIntermediateDirectories: true)
            let linked = folder.url.appendingPathComponent("Linked", isDirectory: true)
            try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: shared)
            #expect(Leftovers.removeDecider(defaults: defaults, store: linked).removed == 0)
            #expect(FileManager.default.fileExists(atPath: decider.path))
        }
    }

    @Test("Done once it works; a failure is tried at later launches, at most three")
    func onceAndRetries() {
        withDefaults { defaults in
            #expect(Leftovers.due(defaults))
            Leftovers.record(Leftovers.remove(keys: FailingKeys(), models: models), in: defaults)
            #expect(Leftovers.due(defaults))
            Leftovers.record(Leftovers.remove(keys: ProviderTestKeys(), models: models), in: defaults)
            #expect(!Leftovers.due(defaults))
        }
        withDefaults { defaults in
            for _ in 0..<Leftovers.maxAttempts {
                Leftovers.record(Leftovers.remove(keys: FailingKeys(), models: models), in: defaults)
            }
            #expect(!Leftovers.due(defaults))
            #expect(!defaults.bool(forKey: Leftovers.doneKey))
        }
    }

    @Test("A key whose removal fails leaves the run incomplete, and the folders still go")
    func partialFailure() throws {
        try make("pocket-tts/phonon/phonon-31m-en")
        let outcome = Leftovers.remove(keys: FailingKeys(), models: models)
        #expect(!outcome.complete && outcome.removed == 1)
        #expect(!exists("pocket-tts"))
    }
}

/// A Keychain whose deletes fail, as a locked one can.
private struct FailingKeys: KeyStore {
    struct Locked: Error {}
    func key(for account: String) -> String? { "k" }
    func setKey(_ key: String?, for account: String) throws { throw Locked() }
}
