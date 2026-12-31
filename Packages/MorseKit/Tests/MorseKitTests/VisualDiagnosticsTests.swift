import Foundation
import MorseModels
import MorseShell
import Testing

@MainActor @Suite struct VisualDiagnosticsTests {
    private func begin(_ store: VisualDiagnostics) -> VisualDiagnostics.Trace {
        store.begin(route: .draw, chat: true, provider: "ChatGPT", model: "gpt-6-luna")
    }

    @Test func retentionAndLateEvents() throws {
        let store = VisualDiagnostics()
        let stale = begin(store)
        for _ in 0..<100 { begin(store).finish(.committed) }
        stale.finish(.failed)
        #expect(store.records.count == 100)
        #expect(store.records.allSatisfy { $0.outcome == .committed })
        let live = begin(store)
        for _ in 0..<150 { live.event(.renderer, .preview) }
        live.finish(.stopped)
        live.finish(.failed)
        #expect(store.records.last?.events.count == 80)
        #expect(store.records.last?.outcome == .stopped)
        store.clear()
        live.event(.selection, .replaced)
        #expect(store.records.isEmpty)
    }

    @Test func onboarding() {
        let store = VisualDiagnostics()
        for page in [Setup.Page.welcome, .microphone, .accessibility, .practice, .draft, .goodbye] {
            store.setupPage(page)
        }
        #expect(store.records.map { $0.events.last?.code } == [.waiting, .waiting, .practice, .completed])
        #expect(store.records.allSatisfy { $0.outcome == .passedThrough && $0.feature == .onboarding })
    }

    @Test func systemSignals() throws {
        let store = VisualDiagnostics()
        store.signal(.permissions, .accessibility, .blocked)
        store.begin(feature: .assistant).assistantFailed("AgentError.inputUnconfirmed")
        store.begin(feature: .assistant).assistantFailed("AssistantError.timeout")
        store.begin(feature: .assistant).assistantFailed("private request text")
        store.begin(feature: .assistant).assistantFailed(nil)
        #expect(
            store.records.map { $0.events.last?.code } == [.blocked, .inputUnconfirmed, .timeout, .unknown, .limit])
        #expect(!String(decoding: try store.report(), as: UTF8.self).contains("private request"))
    }

    @Test func diskAndPrivacy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("record.json")
        let store = VisualDiagnostics(file: url, persist: true)
        let secret = "sk-secret-DO-NOT-EXPORT"
        let trace = store.begin(route: .edit, chat: false, provider: secret, model: secret)
        trace.event(.generation, .failure(AssistantError.notSetUp(secret)))
        trace.finish(.failed)
        _ = begin(store)
        store.flush()
        let bytes = try Data(contentsOf: url)
        #expect(!String(decoding: bytes, as: UTF8.self).contains(secret))
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let loaded = VisualDiagnostics(file: url, persist: true)
        #expect(loaded.records.map(\.outcome) == [.failed, .interrupted])
        #expect(loaded.records.first?.events.last?.code == .notSetUp)
        #expect(loaded.records.last?.model == "gpt-6-luna")
        #expect(!String(decoding: try loaded.report(), as: UTF8.self).contains(secret))
        loaded.clear(persist: false)
        begin(loaded).finish(.committed)
        loaded.flush()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Records that name a speech model Morse removed still load; an unknown name doesn't")
    func removedModels() throws {
        let folder = TestFolder()
        let url = folder.url.appendingPathComponent("record.json")
        let store = VisualDiagnostics(file: url, persist: true)
        let names = ["parakeet-clean", "parakeet-verbatim", "Parakeet Clean", "Parakeet Verbatim"]
        for _ in names + ["unknown"] { store.begin(model: "tinyasr").finish(.committed) }
        store.flush()
        var archive = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var records = try #require(archive["records"] as? [[String: Any]])
        for (i, name) in (names + ["unknown"]).enumerated() { records[i]["model"] = name }
        archive["records"] = records
        try JSONSerialization.data(withJSONObject: archive).write(to: url)
        #expect(VisualDiagnostics(file: url, persist: true).records.map(\.model) == names)
    }

    @Test func bundleRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("Diagnostic bundle.zip")
        let recorder = VisualDiagnostics()
        let trace = begin(recorder)
        trace.event(.privacy, .blocked)
        trace.finish(.failed)
        let report = try recorder.report()
        try DiagnosticBundle.write(report: report, to: archive)
        let mode = try FileManager.default.attributesOfItem(atPath: archive.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        func unzip(_ arguments: [String]) throws -> Data {
            let command = Process()
            let output = Pipe()
            command.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            command.environment = [:]
            command.arguments = arguments
            command.standardOutput = output
            try command.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            command.waitUntilExit()
            try #require(command.terminationStatus == 0)
            return data
        }
        let names = String(decoding: try unzip(["-Z1", archive.path]), as: UTF8.self)
        #expect(names.split(separator: "\n").sorted() == ["manifest.json", "traces.json"])
        #expect(try unzip(["-p", archive.path, "traces.json"]) == report)
        let manifest = try JSONDecoder().decode(
            [String: String].self, from: unzip(["-p", archive.path, "manifest.json"]))
        #expect(manifest["schema"] == "1")
        #expect(Set(manifest.keys) == ["schema", "version", "build", "macOS", "architecture", "ramGiB"])
    }

    @Test func displayLossAndAlternate() throws {
        let store = VisualDiagnostics()
        let trace = begin(store)
        trace.event(.generation, .repair, attempt: 1)
        trace.event(.renderer, .accepted, attempt: 2)
        trace.finish(.committed)
        #expect(store.records.first?.outcome == .committed)
        trace.displayFailed()
        trace.displayFailed()
        #expect(store.records.first?.outcome == .degraded)
        #expect(store.records.first?.events.filter { $0.code == .displayFailed }.count == 1)
        let repaired = begin(store)
        repaired.event(.renderer, .accepted, attempt: 1)
        repaired.finish(.committed)
        #expect(store.records.last?.outcome == .recovered)
    }

    @Test func pipeline() async throws {
        let store = VisualDiagnostics()
        let session = VisualSession()
        for test in 0...3 {
            let trace = begin(store)
            let planner = ScriptedPlanner { turn in
                AsyncThrowingStream { stream in
                    if test == 1 { stream.finish(throwing: AssistantError.timeout); return }
                    stream.yield(
                        test == 2 && turn.instructions.contains("Retry:") ? VisualFixture.drawing : "private-invalid")
                    stream.finish()
                }
            }
            let result = await session.respond(
                "Draw a private-prompt", entry: .chat, context: .fresh, history: .init(),
                planner: planner, allowed: { test != 0 }, trace: trace)
            switch result {
            case .answer: trace.finish(.committed)
            case .fallback: trace.finish(.failed)
            default: Issue.record("Unexpected route")
            }
        }
        #expect(store.records.map(\.outcome) == [.failed, .failed, .recovered, .failed])
        #expect(store.records[0].events.last?.code == .blocked)
        #expect(store.records[1].events.last?.code == .timeout)
        #expect(store.records[3].events.filter { $0.stage == .validation }.count == 2)
        let text = String(decoding: try store.report(), as: UTF8.self)
        #expect(!text.contains("private-"))
        #expect(!text.contains("open Safari"))
    }
}
