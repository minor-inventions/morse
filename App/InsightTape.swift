import MorseShell
import SwiftUI

/// How big the tape is drawn: Home's column, or the Insights page's grid.
struct TapeScale {
    let cell: CGFloat
    let line: CGFloat
    let thickness: CGFloat
    /// The companion after this week's line: this many cells on, this many wide.
    let companionGap: Int
    let companionCells: Int

    static let home = TapeScale(
        cell: Look.Print.Tape.cell, line: Look.Print.Tape.line, thickness: Look.Print.Tape.thickness,
        companionGap: Look.Print.Tape.companionGap, companionCells: Look.Print.Tape.companionCells)
    static let page = TapeScale(
        cell: Look.Print.Page.cell, line: Look.Print.Page.row, thickness: Look.Print.Page.thickness,
        companionGap: Look.Print.Tape.companionGap, companionCells: Look.Print.Page.companionCells)
    /// The menu bar popover's strip: this week's line, no companion.
    static let strip = TapeScale(
        cell: Look.Print.Tape.stripCell, line: Look.Print.Tape.stripLine, thickness: Look.Print.Tape.thickness,
        companionGap: 0, companionCells: 0)

    /// Where the companion starts after a line `cells` long.
    func companionStart(after cells: Int) -> CGFloat { CGFloat(cells + companionGap) * cell }
}

/// Your days as Morse tape, one line per 7 days, today's mark in `Look.now`, and the
/// companion at the end of the last line looking back along it. `Tape` decides every mark;
/// this only draws them. Nothing moves: Home is seen many times a day.
struct InsightTape: View {
    let tape: Tape

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tape.lines.enumerated()), id: \.offset) { row, line in
                TapeLine(marks: line, scale: .home, companion: row == tape.lines.count - 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One line of tape: its marks, the one under the pointer lit, and the companion after
/// this week's.
struct TapeLine: View {
    let marks: [Tape.Mark]
    let scale: TapeScale
    var companion = false
    /// The line's length when it has no marks yet (the empty page).
    var blankCells = 0
    var color = Look.tapeMark
    var hovered: Int?
    /// The companion looks up at a milestone line above it (board P5) instead of back.
    var looksUp = false
    var celebration: Int?

    var body: some View {
        let cells = marks.last.map { $0.start + $0.cells } ?? blankCells
        let inset = (scale.cell - scale.thickness) / 2
        ZStack(alignment: .topLeading) {
            ForEach(marks, id: \.start) { mark in
                if mark.start == hovered {
                    RoundedRectangle(cornerRadius: Look.Radius.xs)
                        .fill(Look.hover)
                        .frame(width: CGFloat(mark.cells) * scale.cell + Look.Space.x6, height: scale.line * 0.8)
                        .offset(x: CGFloat(mark.start) * scale.cell - Look.Space.x6 / 2, y: scale.line * 0.1)
                }
                Capsule()
                    .fill(mark.isToday ? Look.now : color)
                    .frame(width: CGFloat(mark.cells) * scale.cell - 2 * inset, height: scale.thickness)
                    .offset(
                        x: CGFloat(mark.start) * scale.cell + inset, y: (scale.line - scale.thickness) / 2)
            }
            if companion {
                TapeCompanion(scale: scale, looksUp: looksUp, celebration: celebration)
                    .offset(x: scale.companionStart(after: cells), y: (scale.line - TapeCompanion.height(scale)) / 2)
                    .accessibilityHidden(true)
            }
        }
        .frame(
            width: companion
                ? scale.companionStart(after: cells) + CGFloat(scale.companionCells) * scale.cell
                : CGFloat(cells) * scale.cell,
            height: scale.line, alignment: .topLeading)
    }
}

/// The sidebar's dot and capsule at tape size, eyes turned back along the line. Under a
/// milestone they turn up to it once as it appears: 200 ms ease-out, none with Reduce Motion.
struct TapeCompanion: View {
    let scale: TapeScale
    var looksUp = false
    var celebration: Int?
    var color = Look.tapeMark
    @State private var turned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The mark is drawn on a 34 × 18 grid, scaled to the tape's cells.
    private static func factor(_ scale: TapeScale) -> CGFloat { CGFloat(scale.companionCells) * scale.cell / 34 }
    static func height(_ scale: TapeScale) -> CGFloat { 18 * factor(scale) }

    @State private var visible = false
    @State private var start: Date?

    @ViewBuilder var body: some View {
        if let celebration, !reduceMotion, !AppDefaults.snapshotting {
            TimelineView(.animation(paused: start == nil)) { tick in
                let elapsed = start.map { tick.date.timeIntervalSince($0) } ?? 0
                mark(at: elapsed, milestone: celebration)
            }
            .onScrollVisibilityChange { visible = $0 }
            .task(id: visible ? celebration : nil) {
                start = nil
                let key = "lastTapeCelebration"
                guard visible, celebration > AppDefaults.shared.integer(forKey: key) else { return }
                AppDefaults.shared.set(celebration, forKey: key)
                start = Date()
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { start = nil }
            }
        } else {
            mark(at: 0, milestone: 0)
        }
    }

    private func mark(at time: Double, milestone: Int) -> some View {
        // The dot lands on the crown, waits, then jumps back. At a million it does
        // a full lap around the face first. All offsets use the tape's 34-point grid.
        let lap = milestone >= 1_000_000
        let t = min(1, max(0, time / (lap ? 1.45 : 1.05)))
        let arc = min(1, min(t, 1 - t) / 0.32)
        let travel = milestone >= 100_000 ? 0.5 - 0.5 * cos(.pi * arc) : 0
        let angle = lap ? 2 * Double.pi * min(1, max(0, (t - 0.32) / 0.36)) : 0
        let hop = milestone == 10_000 ? sin(.pi * min(1, t * 1.8)) : 0
        let s = Self.factor(scale)
        return HStack(spacing: 2.5 * s) {
            Circle().frame(width: 6 * s, height: 6 * s)
                .offset(
                    x: s * (18 * travel + 16 * sin(angle)),
                    y: -s * (11 * travel * cos(angle) + 4 * sin(.pi * arc)))
            Capsule()
                .frame(width: 25 * s, height: 16 * s)
                .overlay {
                    HStack(spacing: 4 * s) {
                        Capsule().frame(width: 3 * s, height: 8 * s)
                        Capsule().frame(width: 3 * s, height: 8 * s)
                    }
                    // Back along the line, or up and a little ahead at the milestone.
                    .offset(x: (turned ? 1 : -2.2) * s, y: (turned ? -2.2 : 0) * s)
                    .animation(reduceMotion ? nil : .easeOut(duration: Look.Motion.enter), value: turned)
                    .blendMode(.destinationOut)
                }
                .compositingGroup()
                .rotationEffect(.degrees(9 * hop + 6 * travel))
                .offset(y: -5 * s * hop)
        }
        .padding(.leading, 0.5 * s)
        .frame(height: Self.height(scale))
        .foregroundStyle(color)
        // The page drops animations; the eyes' own `.animation` above sits inside that and wins.
        .onAppear { turned = looksUp }
        .onChange(of: looksUp) { _, up in turned = up }
    }
}
