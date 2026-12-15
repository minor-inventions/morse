import MorseCore
import Testing

@Suite("How the pill moves between states")
struct PillMotionTests {
    @Test(
        "Each state wears one face; states that share a face keep their content",
        arguments: [
            (Pill.idle, false, Pill.Face.mark, Pill.Surface.faint),
            (.idle, true, .key, .solid),
            (.locked("Ghostty"), false, .lock, .frosted),
            (.locked(nil), true, .lockNote, .solid),
            (.listening, false, .voice, .solid),
            (.handsFree, false, .voice, .solid),
            (.followUp, false, .voice, .solid),
            (.working, false, .dots, .solid),
            (.looking, false, .dots, .solid),
            (.answering, false, .speaking, .solid),
            (.cleaning("Groq"), false, .dots, .solid),
            (.problem(.noSound), false, .problem, .solid),
            (.hint("⌥Space"), false, .hint, .solid),
            (.download(.downloading(0.4)), false, .download, .solid),
            (.download(.preparing), false, .download, .solid),
        ])
    func faces(pill: Pill, hovering: Bool, face: Pill.Face, surface: Pill.Surface) {
        #expect(pill.face(hovering: hovering) == face)
        #expect(pill.surface(hovering: hovering) == surface)
    }

    @Test("The idle dot and both voices keep the same companion during interruptions")
    func companion() {
        var stage = PillStage()
        let idle = stage.face.transitionID
        for pill in [Pill.listening, .handsFree, .answering, .followUp, .answering, .listening, .idle] {
            _ = stage.show(pill)
            #expect(stage.face.transitionID == idle)
        }
        _ = stage.hover(true)
        #expect(stage.face.transitionID != idle)
        for face in [Pill.Face.key, .lock, .lockNote, .dots, .problem, .hint, .download] {
            #expect(face.transitionID == face)
            #expect(face.transitionID != idle)
        }
    }

    @Test("Only playback permits the voice glow")
    func voiceCues() {
        var stage = PillStage()
        for pill in [
            Pill.idle, .listening, .handsFree, .working, .looking, .answering, .followUp, .answering, .listening,
            .problem(.noSound), .idle,
        ] {
            _ = stage.show(pill)
            #expect(stage.playback == (pill == .answering))
            #expect(stage.showsGlow(solid: false) == stage.playback)
            #expect(!stage.showsGlow(solid: true))
        }
    }

    @Test(
        "A click to start hands-free keeps the bars until the pointer re-enters",
        arguments: [Pill.idle, .locked(nil), .hint("⌥Space")])
    func finish(from source: Pill) {
        var stage = PillStage()
        _ = stage.show(source)
        _ = stage.hover(true)
        _ = stage.show(.handsFree)
        _ = stage.hover(true)
        #expect(!stage.showsFinish)
        _ = stage.hover(false)
        _ = stage.hover(true)
        #expect(stage.showsFinish)
        _ = stage.show(.working)
        #expect(!stage.showsFinish)
        _ = stage.show(.handsFree)
        _ = stage.hover(true)
        #expect(stage.showsFinish)
    }

    @Test("A dictation grows out of the mark, changes shape, then shrinks back into it")
    func dictation() {
        var stage = PillStage()
        #expect(stage.show(.listening) == .expand)
        #expect(stage.show(.working) == .morph)
        #expect(stage.show(.cleaning("Groq")) == .morph)
        #expect(stage.show(.idle) == .contract)
        #expect(stage.surface == .faint)
    }

    @Test("After a paste the dark capsule comes back to the mark's size, then dims")
    func landed() {
        var stage = PillStage()
        _ = stage.show(.listening)
        _ = stage.show(.working)
        // Dots to the bright mark on the same dark capsule: a change of shape, not a shrink.
        #expect(stage.show(.idle, landed: true) == .morph)
        #expect(stage.face == .mark)
        #expect(stage.surface == .solid)
        #expect(stage.settle() == .settle)
        #expect(stage.surface == .faint)
        #expect(stage.settle() == .none)
    }

    @Test("Talking again during the moment after a paste just changes shape")
    func talkWhileLanded() {
        var stage = PillStage()
        _ = stage.show(.working)
        _ = stage.show(.idle, landed: true)
        #expect(stage.show(.listening) == .morph)
        #expect(!stage.landed)
        // The dim-down that was waiting does nothing now.
        #expect(stage.settle() == .none)
        #expect(stage.surface == .solid)
    }

    @Test("Cancelling or hearing nothing goes straight back to the faint mark")
    func cancelled() {
        var stage = PillStage()
        _ = stage.show(.handsFree)
        #expect(stage.show(.idle) == .contract)
        #expect(!stage.landed)
        #expect(stage.surface == .faint)
    }

    @Test("A quick tap of the key, mid-grow, ends in hands-free with the bars kept")
    func quickTap() {
        var stage = PillStage()
        #expect(stage.show(.listening) == .expand)
        let face = stage.face
        #expect(stage.show(.handsFree) == .morph)
        #expect(stage.face == face)
        #expect(stage.pill == .handsFree)
    }

    @Test("Tapping on and off and on quickly ends in the last state asked for")
    func rapidTaps() {
        var stage = PillStage()
        for pill in [Pill.listening, .handsFree, .working, .idle, .listening, .handsFree] {
            _ = stage.show(pill)
        }
        #expect(stage.pill == .handsFree)
        #expect(stage.face == .voice)
        #expect(stage.surface == .solid)
    }

    @Test("Hover grows only the idle mark and the lock, and ends when dictation starts")
    func hover() {
        var stage = PillStage()
        #expect(stage.hover(true) == .hover)
        #expect(stage.face == .key)
        #expect(stage.hover(true) == .none)
        #expect(stage.show(.listening) == .morph)
        #expect(!stage.hovering)
        #expect(stage.hover(true) == .none)
        _ = stage.show(.locked("Ghostty"))
        #expect(stage.hover(true) == .hover)
        #expect(stage.face == .lockNote)
    }

    @Test("A problem from idle grows; from a dictation it changes shape; ✕ shrinks it")
    func problems() {
        var stage = PillStage()
        #expect(stage.show(.problem(.keyNeedsAccessibility("Left ⌥"))) == .expand)
        _ = stage.show(.idle)
        _ = stage.show(.listening)
        #expect(stage.show(.problem(.noSound)) == .morph)
        #expect(stage.show(.idle) == .contract)
    }

    @Test("Showing the lock while idle changes shape without growing")
    func lock() {
        var stage = PillStage()
        #expect(stage.show(.locked("1Password")) == .morph)
        #expect(stage.show(.idle) == .morph)
        #expect(stage.show(.idle) == .none)
    }

    @Test(
        "Every move is quick, starts moving at once, and never starts from nothing",
        arguments: [Pill.Move.expand, .morph, .contract, .hover, .settle, .none])
    func timings(move: Pill.Move) throws {
        let motion = Pill.Motion.of(move, reduceMotion: false)
        let shape = try #require(motion.shape)
        #expect(shape.duration <= 0.3)
        #expect(motion.content.duration <= 0.3)
        #expect(motion.leave.duration < motion.content.duration)
        #expect(motion.scale >= 0.9 && motion.scale < 1)
        // Never ease-in: every curve leaves the start faster than a straight line, so
        // the shape is seen to answer on the first frame. (Settling is a colour fade.)
        if move != .settle { #expect(shape.curve.y1 > shape.curve.x1) }
        switch move {
        case .expand, .contract, .hover: #expect(shape.curve == .easeOut)
        case .morph, .none: #expect(shape.curve == .drawer)
        case .settle: #expect(shape.curve == .ease)
        }
    }

    @Test("Reduce Motion: no change of size or scale, only a short fade")
    func reduceMotion() {
        for move in [Pill.Move.expand, .morph, .contract, .hover, .settle] {
            let motion = Pill.Motion.of(move, reduceMotion: true)
            #expect(motion.shape == nil)
            #expect(motion.scale == 1)
            #expect(motion.blur == 0)
            #expect(motion.content.duration <= 0.2)
        }
    }
}
