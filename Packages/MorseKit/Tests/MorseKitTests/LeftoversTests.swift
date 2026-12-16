import Foundation
import MorseModels
import Testing

@testable import MorseSpeech

/// The one-time removal of what the cut assistant extras left on the Mac.
@Suite struct LeftoversTests {
    private let folder = TestFolder()
    private let defaults = UserDefaults(suiteName: "morse-leftovers-\(UUID())")!

    private func make(_ path: String) throws {
        let url = folder.url.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent("model.bin"))
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.url.appendingPathComponent(path).path)
    }

    @Test("Removes the Fish Audio and Exa keys and the Phonon and LocalVQE models, and nothing else, once")
    func removesOnce() throws {
        let keys = ProviderTestKeys()
        for account in ["fish-audio", "exa", "openai"] { try keys.setKey("k", for: account) }
        for path in ["pocket-tts/phonon/phonon-31m-en", "localvqe", "kokoro", "pocket-tts/other"] { try make(path) }

        #expect(Leftovers.remove(defaults: defaults, keys: keys, models: folder.url) == 4)
        #expect(keys.accounts == ["openai"])
        #expect(!exists("pocket-tts/phonon") && !exists("localvqe"))
        #expect(exists("kokoro") && exists("pocket-tts/other"))
        #expect(defaults.bool(forKey: Leftovers.doneKey))

        // Done: a later launch touches nothing, even if something reappears.
        try keys.setKey("k", for: "exa")
        #expect(Leftovers.remove(defaults: defaults, keys: keys, models: folder.url) == 0)
        #expect(keys.accounts == ["exa", "openai"])
    }

    @Test("Empty parents go, but never the models folder itself; nothing to remove is still done")
    func emptyParents() throws {
        try make("pocket-tts/phonon/phonon-31m-en")
        #expect(Leftovers.remove(defaults: defaults, keys: ProviderTestKeys(), models: folder.url) == 1)
        #expect(!exists("pocket-tts") && exists(""))

        let fresh = UserDefaults(suiteName: "morse-leftovers-\(UUID())")!
        #expect(Leftovers.remove(defaults: fresh, keys: ProviderTestKeys(), models: folder.url) == 0)
        #expect(fresh.bool(forKey: Leftovers.doneKey))
    }

    @Test("A removal that fails is tried again at the next launch")
    func retries() throws {
        let keys = FailingKeys()
        #expect(Leftovers.remove(defaults: defaults, keys: keys, models: folder.url) == 0)
        #expect(!defaults.bool(forKey: Leftovers.doneKey))
    }
}

/// A Keychain whose deletes fail, as a locked one can.
private struct FailingKeys: KeyStore {
    struct Locked: Error {}
    func key(for account: String) -> String? { "k" }
    func setKey(_ key: String?, for account: String) throws { throw Locked() }
}
