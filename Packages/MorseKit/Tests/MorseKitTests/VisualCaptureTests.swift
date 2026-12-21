import Foundation
import MorseShell
import MorseVisuals
import Testing

@MainActor @Suite struct VisualCaptureTests {
    @Test func optInExpiryAndIsolation() throws {
        let store = VisualDiagnostics()
        func begin() -> VisualDiagnostics.Trace {
            store.begin(route: .draw, chat: true, provider: "Test", model: "Test")
        }
        let flow = try VisualFixture.decode(VisualFixture.drawing)
        let before = begin()
        before.capture(flow)
        #expect(store.capture.items.isEmpty)
        let now = ContinuousClock.now
        store.capture.start(now: now)
        before.capture(flow)
        #expect(store.capture.items.isEmpty)
        let trace = begin()
        trace.capture(flow)
        #expect(store.capture.items.count == 1)
        #expect(store.capture.items.first?.id == store.records.last?.id)
        #expect(!String(decoding: try store.report(), as: UTF8.self).contains(flow.title))
        #expect(throws: VisualError.self) { try store.capture.data(now: now.advanced(by: .seconds(600))) }
        #expect(store.capture.items.isEmpty)
        store.capture.start()
        trace.capture(flow)
        #expect(store.capture.items.isEmpty)
        let current = begin()
        current.capture(flow)
        store.clear()
        current.capture(flow)
        #expect(store.capture.session == nil && store.capture.items.isEmpty)
    }

    @Test func boundedAndPrivate() throws {
        let store = VisualDiagnostics()
        store.capture.start()
        let proposal = try SpatialProgram(
            """
            // {"title":"Sensitive","summary":"Private scene","control":"Speed"}
            function build(T,s,c){return(t,u)=>{}}
            """)
        for _ in 0...20 {
            let trace = store.begin(route: .draw, chat: false, provider: "Test", model: "Test")
            trace.capture(proposal, attempt: 0)
        }
        #expect(store.capture.items.count == 20)
        #expect(store.capture.items.first?.id == store.records[1].id)
        let text = try #require(store.capture.items.first?.program)
        #expect(try SpatialProgram(text).source == proposal.source)
        let report = String(decoding: try store.report(), as: UTF8.self)
        #expect(!report.contains("Sensitive") && !report.contains("function build"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("capture.json")
        try store.capture.save(to: file)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("Sensitive"))
        store.capture.clear()
    }
}
