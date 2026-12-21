import Foundation
import MorseShell
import Testing

@MainActor @Suite struct VisualPacingTests {
    func sample(_ p: VisualPacing, ready: Int? = 35000, preview: Int? = 26000, valid: Bool = true) {
        p.record(
            provider: "provider", model: "custom", mode: mode(p), readyMS: ready, previewMS: preview,
            primaryValid: valid)
    }
    func mode(_ p: VisualPacing) -> VisualPacing.Mode { p.mode(provider: "provider", model: "custom") }

    @Test func slowAndRecovery() {
        let p = VisualPacing()
        for _ in 0..<4 { #expect(mode(p) == .standard); sample(p) }
        #expect(mode(p) == .early)
        #expect(p.mode(provider: "other", model: "custom") == .standard)
        #expect(p.mode(provider: "provider", model: "other") == .standard)
        for _ in 0..<4 { sample(p, preview: nil) }
        #expect(mode(p) == .standard)
        for _ in 0..<12 { sample(p, preview: 11000) }
        #expect(mode(p) == .standard)
    }

    @Test func usefulEarlyFrames() {
        let p = VisualPacing()
        for _ in 0..<4 { sample(p) }
        for _ in 0..<6 { sample(p, preview: 12000) }
        #expect(mode(p) == .early)
    }

    @Test func revertAfterDecisiveLossesOrLateFrames() {
        for loses in [true, false] {
            let p = VisualPacing()
            for _ in 0..<4 { sample(p) }
            for _ in 0..<(loses ? 2 : 4) {
                #expect(mode(p) == .early)
                p.record(
                    provider: "provider", model: "custom", mode: .early, readyMS: 21000,
                    previewMS: loses ? 9000 : 20000, primaryValid: true, lostReview: loses)
            }
            #expect(mode(p) == .standard)
        }
    }

    @Test func eviction() {
        let p = VisualPacing()
        for _ in 0..<4 { sample(p) }
        for i in 0..<12 {
            p.record(
                provider: "provider", model: String(i), mode: .standard, readyMS: 32000, previewMS: nil,
                primaryValid: true)
        }
        #expect(mode(p) == .standard)
    }

    @Test func fastOrUnreliable() {
        for fast in [true, false] {
            let p = VisualPacing()
            for _ in 0..<4 { sample(p, ready: fast ? 8000 : nil, preview: nil, valid: fast) }
            for _ in 0..<4 { #expect(mode(p) == .direct); sample(p, preview: nil) }
            #expect(mode(p) == .standard)
        }
    }

    @Test func persistenceAndClear() throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let p = VisualPacing(defaults: store)
        for _ in 0..<4 { sample(p) }
        #expect(mode(VisualPacing(defaults: store)) == .standard)
        p.clear()
        for _ in 0..<4 {
            p.record(
                provider: "provider", model: "custom", mode: .standard, readyMS: 34000, previewMS: 29000,
                primaryValid: true, persist: true)
        }
        #expect(mode(VisualPacing(defaults: store)) == .early)
        p.clear()
        #expect(mode(VisualPacing(defaults: store)) == .standard)
    }

    @Test func prompts() async throws {
        for m in [VisualPacing.Mode.standard, .early, .direct] {
            let planner = ScriptedPlanner(pieces: [
                #"// {"title":"A","summary":"A","control":"Tilt"}"#,
                "\nfunction build(T,s,c){\n// @view\n// @view\nreturn(t,u)=>{} }",
            ])
            var frames = 0
            _ = try await SpatialProgram.generate(
                "3D gear", prior: nil, planner: planner, previewMode: m, checkpoint: { _ in frames += 1 })
            #expect(frames == (m == .standard ? 2 : m == .early ? 1 : 0))
            let prompt = try #require(planner.asked.withLock { $0.first?.instructions })
            #expect(prompt.contains("Progressive drawing") == (m != .direct))
            #expect(prompt.contains("userData.part"))
        }
    }
}
