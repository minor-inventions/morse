import Foundation
import MorseModels
import MorseShell
import Testing

@MainActor @Suite struct DiagnosticsTests {
    private func begin(_ store: Diagnostics) -> Diagnostics.Trace {
        store.begin(provider: "ChatGPT", model: "gpt-6-luna", feature: .dictation, initial: .cleanup)
    }

    @Test func retentionAndLateEvents() throws {
        let store = Diagnostics()
        let stale = begin(store)
        for _ in 0..<100 { begin(store).finish(.committed) }
        stale.finish(.failed)
        #expect(store.records.count == 100)
        #expect(store.records.allSatisfy { $0.outcome == .committed })
        let live = begin(store)
        for _ in 0..<150 { live.event(.cleanup, .backup) }
        live.finish(.stopped)
        live.finish(.failed)
        #expect(store.records.last?.events.count == 80)
        #expect(store.records.last?.outcome == .stopped)
        store.clear()
        live.event(.paste, .completed)
        #expect(store.records.isEmpty)
    }

    @Test func onboarding() {
        let store = Diagnostics()
        for page in [Setup.Page.welcome, .microphone, .accessibility, .practice, .goodbye] {
            store.setupPage(page)
        }
        #expect(store.records.map { $0.events.last?.code } == [.waiting, .waiting, .practice, .completed])
        #expect(store.records.allSatisfy { $0.outcome == .passedThrough && $0.feature == .onboarding })
    }

    @Test func systemSignals() {
        let store = Diagnostics()
        store.signal(.permissions, .accessibility, .blocked)
        #expect(store.records.map { $0.events.last?.code } == [.blocked])
        #expect(store.records.first?.outcome == .failed)
    }

    /// Versions with the Assistant saved a route, chat flag and format change with each record.
    @Test("Records saved before the Assistant was removed still load")
    func olderRecords() throws {
        let folder = TestFolder()
        let saved = """
            {"schema":1,"records":[
             {"id":"\(UUID())","started":0,"route":"draw","chat":true,"feature":"visual","provider":"ChatGPT",
              "model":"gpt-6-luna","outcome":"degraded","events":[{"ms":3,"stage":"spatial","code":"switchedFormat","attempt":2,"bytes":310}]},
             {"id":"\(UUID())","started":1,"route":"local","chat":false,"feature":"assistant","provider":"other",
              "model":"other","outcome":"failed","events":[{"ms":1,"stage":"planner","code":"inputUnconfirmed"}]},
             {"id":"\(UUID())","started":2,"route":"local","chat":false,"feature":"dictation","provider":"other",
              "model":"other","outcome":"committed","events":[]}]}
            """
        let store = Diagnostics(file: try folder.write("visual-diagnostics.json", saved), persist: true)
        #expect(store.records.map(\.outcome) == [.degraded, .failed, .committed])
        let exported = String(decoding: try store.report(), as: UTF8.self)
        #expect(exported.contains("\"attempt\" : 2") && exported.contains("\"bytes\" : 310"))
    }

    @Test func diskAndPrivacy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("record.json")
        let store = Diagnostics(file: url, persist: true)
        let secret = "sk-secret-DO-NOT-EXPORT"
        let trace = store.begin(provider: secret, model: secret, feature: .dictation, initial: .cleanup)
        trace.event(.cleanup, .notSetUp)
        trace.finish(.failed)
        _ = begin(store)
        store.flush()
        let bytes = try Data(contentsOf: url)
        #expect(!String(decoding: bytes, as: UTF8.self).contains(secret))
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let loaded = Diagnostics(file: url, persist: true)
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
        let store = Diagnostics(file: url, persist: true)
        let names = ["parakeet-clean", "parakeet-verbatim", "Parakeet Clean", "Parakeet Verbatim"]
        for _ in names + ["unknown"] {
            store.begin(model: "tinyasr", feature: .dictation, initial: .cleanup).finish(.committed)
        }
        store.flush()
        var archive = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var records = try #require(archive["records"] as? [[String: Any]])
        for (i, name) in (names + ["unknown"]).enumerated() { records[i]["model"] = name }
        archive["records"] = records
        try JSONSerialization.data(withJSONObject: archive).write(to: url)
        #expect(Diagnostics(file: url, persist: true).records.map(\.model) == names)
    }

    @Test func bundleRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("Diagnostic bundle.zip")
        let recorder = Diagnostics()
        let trace = begin(recorder)
        trace.event(.paste, .blocked)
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
}
