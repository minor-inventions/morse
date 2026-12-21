import Foundation
import MorseDo
import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualIntegrationTests {
    @Test func conversation() throws {
        var history = RecentDictations()
        let request = "Can you draw that?"
        #expect(VisualRoute.choose(request, context: .fresh, entry: .chat) == .draw)
        let drawing = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Fixture", model: "Test")
        let now = Date.now
        #expect(drawing.commit(request, into: &history, at: now))
        let context = VisualRoute.context(history: history.entries, now: now)
        #expect(context == .drawing)
        for words in ["What if B goes down?", "Bring it back", "What happens if B goes offline?", "Remove server C"] {
            #expect(VisualRoute.choose(words, context: context, entry: .chat) == .edit)
        }
        let stale = VisualRoute.context(history: history.entries, now: now.addingTimeInterval(601))
        #expect(VisualRoute.choose("Take B offline", context: stale, entry: .shortcut) == .clarify)
        #expect(VisualRoute.choose("Open Safari", context: context, entry: .shortcut) == .local)
        #expect(VisualRoute.choose("Draw the flow then click Send", context: context, entry: .chat) == .clarify)
        #expect(VisualRoute.choose("Draw this in Keynote", context: .fresh, entry: .chat) == .act)
        #expect(VisualRoute.choose("Create a diagram of a queue", context: .fresh, entry: .shortcut) == .draw)
    }

    @Test func exportDoesNotOverwriteOrFollowPaths() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        for i: UInt8 in [1, 2] { try VisualFile.save(Data([i]), title: "../../Traffic: B", in: folder) }
        #expect(try Data(contentsOf: folder.appendingPathComponent("Traffic B.png")) == Data([1]))
        #expect(try Data(contentsOf: folder.appendingPathComponent("Traffic B 2.png")) == Data([2]))
        try VisualFile.save(Data([3]), title: "../.", in: folder)
        #expect(try Data(contentsOf: folder.appendingPathComponent("Morse drawing.png")) == Data([3]))
    }

    @MainActor @Test func cancelledAnswerCannotFinish() async throws {
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let (events, output) = AsyncStream<String>.makeStream()
        let (gate, release) = AsyncStream<Void>.makeStream()
        session.answer("Draw traffic") {
            output.yield("started")
            for await _ in gate { break }
            output.yield("cancelled")
            return "stale"
        }
        var reader = events.makeAsyncIterator()
        #expect(await reader.next() == "started")
        let id = try #require(session.runningID)
        #expect(!session.reply("click Send", to: id))
        session.stop()
        release.finish()
        #expect(await reader.next() == "cancelled")
        #expect(session.phase == .stopped("Stopped"))
    }

    @Test func forkCentresSource() throws {
        let flow = try VisualFixture.decode(VisualFixture.drawing)
        let scene = try FlowLayout(flow, viewport: .zero) { _ in CGSize(width: 80, height: 40) }
        #expect(scene.frames["lb"]?.midY == scene.frames["B"]?.midY)
    }
}
