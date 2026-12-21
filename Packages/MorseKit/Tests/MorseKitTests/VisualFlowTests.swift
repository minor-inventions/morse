import CoreGraphics
import Foundation
import MorseVisuals
import Testing

enum VisualFixture {
    static let header = #"{"op":"flow","version":"1","title":"Traffic","summary":"Traffic goes to three servers 🛰️"}"#
    static let end = #"{"op":"end"}"#
    static let drawing = [
        header,
        #"{"op":"node","id":"lb","label":"Balancer","state":"normal"}"#,
        #"{"op":"node","id":"A","label":"open Safari","state":"normal"}"#,
        #"{"op":"node","id":"B","label":"B","state":"normal"}"#,
        #"{"op":"node","id":"C","label":"C","state":"normal"}"#,
        #"{"op":"edge","from":"lb","to":"A"}"#,
        #"{"op":"edge","from":"lb","to":"B"}"#,
        #"{"op":"edge","from":"lb","to":"C"}"#, end,
    ].joined(separator: "\n")
    static func update(_ state: String) -> String {
        [header, #"{"op":"update","id":"B","label":"B","state":"\#(state)"}"#, end].joined(separator: "\n")
    }
    static func decode(_ text: String, base: Flow? = nil) throws -> Flow {
        var stream = FlowStream(base: base)
        try stream.append(Data(text.utf8))
        return try stream.finish()
    }
}

@Suite struct VisualFlowTests {
    typealias F = VisualFixture
    @Test func splits() throws {
        let bytes = Data(F.drawing.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        for i in 0...bytes.count {
            var stream = FlowStream()
            try stream.append(bytes.prefix(i))
            try stream.append(bytes.dropFirst(i))
            let flow = try stream.finish()
            #expect(flow.nodes.count == 4 && flow.edges.count == 3)
        }
    }

    @Test func rejectsBrokenStreams() throws {
        let base = try F.decode(F.drawing)
        for bad in [
            F.drawing + "\nopen Safari", F.drawing + "\n" + F.end, F.header, F.update("unknown"),
            F.drawing.replacingOccurrences(of: "\"to\":\"A\"", with: "\"to\":\"D\""),
            F.drawing.replacingOccurrences(of: "\"id\":\"A\"", with: "\"id\":\"B\""),
            F.drawing.replacingOccurrences(of: "open Safari", with: String(repeating: "x", count: 161)),
            String(repeating: " ", count: 8193), String(repeating: "\n", count: 65537),
        ] {
            #expect(throws: VisualError.self) { try F.decode(bad) }
        }
        for op in [
            #"{"op":"remove","id":"B"}"#, #"{"op":"remove","id":"unknown"}"#,
            #"{"op":"click","id":"B"}"#,
        ] {
            #expect(throws: VisualError.self) {
                try F.decode([F.header, op, F.end].joined(separator: "\n"), base: base)
            }
        }
    }

    @Test func geometry() throws {
        let original = try F.decode(F.drawing)
        let changed = try F.decode(F.update("offline"), base: original)
        let restored = try F.decode(F.update("normal"), base: changed)
        #expect(original.nodes == restored.nodes && original.revision != restored.revision)
        #expect(changed.nodes[2].state == .offline)
        let cycle = try F.decode(
            [F.header, #"{"op":"edge","from":"B","to":"lb"}"#, F.end].joined(separator: "\n"), base: original)
        var prior: FlowLayout?
        for flow in [original, changed, restored, cycle] {
            let scene = try FlowLayout(flow, viewport: CGSize(width: 100, height: 80), previous: prior) {
                CGSize(width: $0.label.count * 10, height: 24)
            }
            #expect(scene.needsExpansion && scene.paths.count == flow.edges.count)
            if let prior, flow != cycle { #expect(prior.frames == scene.frames) }
            for (id, rect) in scene.frames {
                for (other, box) in scene.frames where other != id { #expect(!rect.intersects(box)) }
            }
            prior = scene
        }
    }
    @Test func limits() throws {
        let name = String(repeating: "x", count: 160)
        let nodes = (0...32).map { #"{"op":"node","id":"\#($0)","label":"\#(name)","state":"normal"}"# }
        let edges = (0...64).map { #"{"op":"edge","from":"\#($0 / 16)","to":"\#(16 + $0 % 16)"}"# }
        func document(_ n: Int, _ e: Int) -> String {
            ([F.header] + nodes.prefix(n) + edges.prefix(e) + [F.end]).joined(separator: "\n")
        }
        let full = document(32, 64)
        let base = try F.decode(full)
        #expect(base.nodes.count == 32 && base.edges.count == 64)
        #expect(throws: VisualError.self) { try F.decode(document(33, 0)) }
        #expect(throws: VisualError.self) { try F.decode(document(31, 65)) }
        let padded = String(repeating: " ", count: 8192) + "\n" + full
        _ = try F.decode(padded + String(repeating: "\n", count: 65536 - padded.utf8.count))
        let removals = edges.prefix(64).map { $0.replacingOccurrences(of: "edge", with: "unlink") }
        let edits = ([F.header] + removals).joined(separator: "\n") + "\n"
        let empty = try F.decode(edits + F.end, base: base)
        #expect(empty.edges.isEmpty)
        #expect(throws: VisualError.self) { try F.decode(edits + edges[0] + "\n" + F.end, base: base) }
    }
}
