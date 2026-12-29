import MorseShell
import SwiftUI

/// Pixels under the glass, and on past its edge. A sound starts at the glass and rolls outward through them, moving
/// them a little and pulling red, green and blue apart; where the three agree they're white. In a pause they're a still, faint grid.
struct LitPixels: View {
    let size: CGSize
    let rise: CGFloat
    let corner: CGFloat
    let solid: CGFloat
    let lit: Double
    let frame: LitFrame
    /// The newest sound, 0...1.
    let sound: Double
    @State private var heard = HeardLately()
    @State private var quiet = true

    /// How far from the glass it can get.
    private static let away: CGFloat = 70

    var body: some View {
        let live = frame.still ? 0 : LitTuning.shared.answer(sound) * frame.mood.listening
        heard.voice = LitTuning.shared.answer(frame.voice)
        return Dots(
            size: size, rise: rise, corner: corner, solid: solid, lit: lit, mood: frame.mood, still: frame.still,
            paused: quiet || frame.still, heard: heard
        )
        .equatable()
        .onChange(of: live, initial: true) {
            heard.hear(live, at: .now)
            if live > 0.01 { quiet = false }
        }
        // Until the last sound has rolled out of sight; then nothing redraws.
        .task(id: live) {
            guard !quiet else { return }
            try? await Task.sleep(for: .seconds(HeardLately.span + HeardLately.tail + 0.2))
            if !Task.isCancelled { quiet = true }
        }
    }

    /// The voice eases on every frame of the screen, but the dots are drawn 30 times a second: they read it then.
    private struct Dots: View, Equatable {
        let size: CGSize
        let rise: CGFloat
        let corner: CGFloat
        let solid: CGFloat
        let lit: Double
        let mood: PillMood
        let still: Bool
        let paused: Bool
        let heard: HeardLately
        @Environment(\.displayScale) private var scale

        nonisolated static func == (one: Self, two: Self) -> Bool {
            one.size == two.size && one.rise == two.rise && one.corner == two.corner && one.solid == two.solid
                && one.lit == two.lit && one.mood == two.mood && one.still == two.still && one.paused == two.paused
        }

        var body: some View {
            let room = CGSize(width: size.width + 2 * LitPixels.away, height: size.height + LitPixels.away)
            let tuning = LitTuning.shared
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { tick in
                Rectangle()
                    .colorEffect(
                        ShaderLibrary.lit_pixels(
                            .float2(room), .float2(size), .float(rise), .float(corner), .float(solid),
                            .float(heard.voice),
                            .float4(mood.listening, mood.working, mood.finished, mood.trouble), .float(lit),
                            .float(scale),
                            .float4(tuning.split, tuning.ripple, tuning.reach, tuning.backing), .float(tuning.taper),
                            .float(tuning.strength), .float(tuning.dim), .float(tuning.veil), .float(tuning.rest),
                            .floatArray(
                                still ? HeardLately.silence : heard.samples(at: tick.date, linger: tuning.linger))))
            }
            .frame(width: room.width, height: room.height)
        }
    }
}

/// The last moments of a voice, so that a sound can be further out the older it is.
@MainActor private final class HeardLately {
    static let count = 32, step = 0.025
    static let span = Double(count) * step
    /// How much further back a lingering sound is looked for.
    static let tail = 0.8
    static let silence = [Float](repeating: 0, count: count)
    private var levels: [(at: Double, level: Double)] = []
    /// The voice as the light follows it, now.
    var voice = 0.0

    func hear(_ level: Double, at now: Date) {
        let now = now.timeIntervalSinceReferenceDate
        // After a gap with no change, the change itself still takes one level's time.
        if let last = levels.last, now - last.at > PillLight.sample {
            levels.append((now - PillLight.sample, last.level))
        }
        levels.append((now, level))
        let old = levels.firstIndex { now - $0.at <= Self.span + Self.tail + 0.3 } ?? 0
        levels.removeFirst(max(0, old - 1))
    }

    /// Newest first. A sound arrives in full and fades over `linger` seconds, so the light rides a phrase instead of
    /// blinking with its syllables. Levels come 20 times a second and each is eased into the next, so it's drawn one
    /// level late.
    func samples(at now: Date, linger: Double) -> [Float] {
        let now = now.timeIntervalSinceReferenceDate - PillLight.sample
        let fade = linger > 0.01 ? exp(-Self.step / linger) : 0
        var result = Self.silence, held = 0.0, next = 0
        // Oldest first, in one pass over the levels.
        for index in stride(from: Self.count + Int(Self.tail / Self.step) - 1, through: 0, by: -1) {
            let time = now - Double(index) * Self.step
            while next < levels.count, levels[next].at <= time { next += 1 }
            var level = next > 0 ? levels[next - 1].level : 0
            if next > 0, next < levels.count {
                let (from, to) = (levels[next - 1], levels[next])
                level += (to.level - from.level) * (time - from.at) / max(0.001, to.at - from.at)
            }
            held = max(level, held * fade)
            if index < Self.count { result[index] = Float(held) }
        }
        return result
    }
}
