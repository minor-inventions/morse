import Foundation
import MorseVisuals
import Testing

@Suite struct CanvasDocumentTests {
    let source = ##"""
        {"version":1,"duration":4,"controls":[{"id":"angle","label":"Pitch","min":-4,"max":12,"initial":4}],
        "layers":[{"id":"wing","shape":"cubic","points":[0,0,40,10,50,15,80,2],"colors":["#55FFBB","#112233"],
        "motion":{"input":"angle","dx":0,"dy":0,"degrees":16}},
        {"id":"particle","shape":"ellipse","points":[700,35,4,4],"colors":["#FFFFFF"],
        "motion":{"input":"time","dx":-720,"dy":60,"degrees":0}}]}
        """##
    @Test func animation() throws {
        let doc = try CanvasDocument.decode(Data(source.utf8))
        let frame = doc.frame(seconds: 2, values: [:])
        #expect(frame[0].degrees == 8)
        #expect(frame[1].dx == -360)
        let still = doc.frame(seconds: 2, values: ["angle": 100], reducedMotion: true)
        #expect(still[0].degrees == 16 && still[1].dx == 0)
        #expect(doc.frame(seconds: 4, values: ["angle": .nan])[1].dy == 0)
    }
    @Test func sharedPivotAndOscillation() throws {
        let hinged = source.replacingOccurrences(
            of: #""input":"time""#, with: #""input":"time","curve":"swing","pivot":[25,30]"#)
        let doc = try CanvasDocument.decode(Data(hinged.utf8))
        #expect(doc.frame(seconds: 2, values: [:])[1].dx == -720)
        #expect(doc.frame(seconds: 4, values: [:])[1].dx == 0)
        #expect(doc.layers[1].motion?.pivot == [25, 30])
        #expect(throws: VisualError.self) {
            try CanvasDocument.decode(Data(hinged.replacingOccurrences(of: "[25,30]", with: "[25]").utf8))
        }
    }

    @Test func rejects() {
        for (a, b) in [
            ("particle", "wing"), ("cubic", "script"), ("#55FFBB", "invalid"), ("80,2", "80"), ("time", "missing"),
            ("duration\":4", "duration\":0"),
        ] {
            #expect(throws: VisualError.self) {
                try CanvasDocument.decode(Data(source.replacingOccurrences(of: a, with: b).utf8))
            }
        }
        #expect(throws: VisualError.self) { try CanvasDocument.decode(Data(count: 65537)) }
    }
}
