import MorseCore
import SwiftUI

/// Your days as Morse tape, one line per 7 days, today's mark in `Look.now`, and the
/// companion at the end of the last line looking back along it. `Tape` decides every mark;
/// this only draws them. Nothing moves: Home is seen many times a day.
struct InsightTape: View {
    let tape: Tape

    private typealias Size = Look.Print.Tape
    /// A mark's ends sit this far inside its cells, so a dot is round and centered.
    private static let inset = (Size.cell - Size.thickness) / 2

    var body: some View {
        let lastCells = tape.lines.last?.last.map { $0.start + $0.cells } ?? 0
        let companionStart = CGFloat(lastCells + Size.companionGap) * Size.cell
        ZStack(alignment: .topLeading) {
            ForEach(Array(tape.lines.enumerated()), id: \.offset) { row, line in
                ForEach(line, id: \.start) { mark in
                    Capsule()
                        .fill(mark.isToday ? Look.now : Look.tapeMark)
                        .frame(
                            width: CGFloat(mark.cells) * Size.cell - 2 * Self.inset, height: Size.thickness
                        )
                        .offset(
                            x: CGFloat(mark.start) * Size.cell + Self.inset,
                            y: (CGFloat(row) + 0.5) * Size.line - Size.thickness / 2)
                }
            }
            TapeCompanion()
                .offset(
                    x: companionStart,
                    y: (CGFloat(tape.lines.count) - 0.5) * Size.line - TapeCompanion.height / 2)
        }
        .frame(
            width: companionStart + CGFloat(Size.companionCells) * Size.cell,
            height: CGFloat(tape.lines.count) * Size.line, alignment: .topLeading
        )
        .accessibilityHidden(true)
    }
}

/// The sidebar's dot and capsule at tape size, eyes turned back along the line.
private struct TapeCompanion: View {
    /// The mark is drawn on a 34 × 18 grid, scaled to the tape's cells.
    private static let scale = CGFloat(Look.Print.Tape.companionCells) * Look.Print.Tape.cell / 34
    static let height = 18 * scale

    var body: some View {
        let s = Self.scale
        HStack(spacing: 2.5 * s) {
            Circle().frame(width: 6 * s, height: 6 * s)
            Capsule()
                .frame(width: 25 * s, height: 16 * s)
                .overlay {
                    HStack(spacing: 4 * s) {
                        Capsule().frame(width: 3 * s, height: 8 * s)
                        Capsule().frame(width: 3 * s, height: 8 * s)
                    }
                    .offset(x: -2.2 * s)
                    .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
        .padding(.leading, 0.5 * s)
        .frame(height: Self.height)
        .foregroundStyle(Look.tapeMark)
    }
}
