import Foundation
import Testing

@testable import MorseModels
@testable import MorseSpeech

@MainActor @Suite struct ModelSettingsTests {
    let store = TestFolder()

    @Test("One download supports two separately selectable speech modes")
    func modes() {
        let multi = LocalModelOption.speech(.multilingual)
        let ultra = LocalModelOption.speech(.ultra)
        #expect(multi != ultra)
        #expect(multi.choice == .speech(.multilingual))
        #expect(ultra.choice == .speech(.ultra))
        #expect(multi.asset == ultra.asset)
        #expect(multi.asset.bytes > 0)
        #expect(LocalAsset.all.filter { $0 == ultra.asset }.count == 1)
        #expect(Set(LocalModelOption.speechOptions.compactMap(\.choice?.id)) == Set(SpeechModel.all.map(\.id)))
        #expect(LocalAsset.text(.apple).source == nil)
        #expect(ultra.asset.source == multi.asset.source)
    }

    @Test("Removal rechecks shared files, active, loading and selected models")
    func protectedDownloads() async throws {
        let library = LocalLibrary { _, _ in Issue.record("unexpected download") }
        let use = LocalModelUse(
            chosen: .ultra, active: .clean, loading: .verbatim,
            cleanup: .localCleanup(.downloaded), assistantOn: true, loadingVoice: false)
        let protected: Set<LocalAsset> = [
            .speech(.clean), .speech(.verbatim), .speech(.multilingual),
            .text(.downloaded), .voice(.kokoro),
        ]
        #expect(use.protected == protected)
        await library.refresh { [.text(.apple)] }
        #expect(throws: CocoaError.self) { try library.remove(.text(.apple), inUse: use) }
        let loading = LocalModelUse(
            chosen: .clean, active: nil, loading: .ultra,
            cleanup: .off(.cleanup), assistantOn: false, loadingVoice: true)
        #expect(loading.protected.contains(.speech(.multilingual)))
        #expect(loading.protected.contains(.voice(.kokoro)))
    }

    @Test("Deleting a download removes only its pinned files, even for multi-folder models")
    func files() throws {
        let a = try store.write("Voice/ANE/weights/model", "one")
        let b = try store.write("Pronunciation/model", "two")
        let keep = try store.write("Voice/ANE/unrelated", "keep")
        try ModelRemoval.delete([
            (pin("weights/model"), keep.deletingLastPathComponent()), (pin("model"), b.deletingLastPathComponent()),
        ])
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(!FileManager.default.fileExists(atPath: b.path))
        #expect(try String(contentsOf: keep, encoding: .utf8) == "keep")
    }

    @Test("A symlinked folder rejects the entire removal before any file is deleted")
    func linkedFolder() throws {
        let a = try store.write("A/model", "one")
        let b = try store.write("Other/model", "two")
        let link = store.url.appending(path: "B")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: b.deletingLastPathComponent())
        #expect(throws: CocoaError.self) {
            try ModelRemoval.delete([(pin("model"), a.deletingLastPathComponent()), (pin("model"), link)])
        }
        #expect(try String(contentsOf: a, encoding: .utf8) == "one")
        #expect(try String(contentsOf: b, encoding: .utf8) == "two")
    }

    private func pin(_ path: String) -> PinnedModel {
        PinnedModel(repo: "test", revision: "fixture", folder: "test", files: [path: .init(3, "")])
    }

    @Test("An installed model stays idle until enabled and detaches immediately on disable")
    func toggle() async throws {
        var events = 0
        let index = AppIndex(onRemoval: { events += 1 }) { _ in }
        let library = LocalLibrary(appIndex: index) { _, _ in Issue.record("unexpected download") }
        library.searchEnabled = false
        await library.refresh { [.appSearch] }
        #expect(index.state == .idle)
        library.searchEnabled = true
        try await index.waitUntilReady()
        library.searchEnabled = false
        #expect(index.state == .idle)
        #expect(events == 1)
        #expect(library.ready.contains(.appSearch))
        library.searchEnabled = true
        try await index.waitUntilReady()
        #expect(index.state == .ready)
    }
}
