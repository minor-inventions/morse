import SwiftUI

/// The mark at work: the dash broken into three dots, fading (decision record 11).
struct WorkingDots: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach([1.0, 0.6, 0.3], id: \.self) { opacity in
                Circle().fill(.white.opacity(opacity)).frame(width: 5, height: 5)
            }
        }
    }
}

/// The dark capsule behind every active state.
struct HUD: View {
    var body: some View {
        Capsule()
            .fill(Color(white: 0.12, opacity: 0.9))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
    }
}

/// The live voice level: one bar per recent reading, newest on the right, after the
/// mark's dot. The dash has come alive, as in the menu bar (decision record 11).
struct LevelBars: View {
    let levels: [Double]

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.white).frame(width: 5, height: 5)
            HStack(spacing: 2) {
                ForEach(levels.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(.white)
                        .frame(width: 3, height: 3 + 13 * levels[index])
                }
            }
        }
        .frame(height: 16)
    }
}

/// The assistant at work: the working dots while it looks and waits for the model, then
/// the mark, steady, while it speaks. Both with a stop button, as hands-free has its
/// finish button (docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md).
struct AnswerPill: View {
    let answering: Bool
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if answering {
                Mark.idle.view(height: 10).foregroundStyle(.white).padding(.horizontal, -2)
            } else {
                WorkingDots()
            }
            Button(action: stop) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.white)
                    .frame(width: 7, height: 7)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(.white.opacity(0.16)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop")
        }
        .padding(.leading, 12)
        .padding(.trailing, 5)
        .frame(height: 30)
        .background(HUD())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(answering ? "Morse is answering" : "Morse is looking")
    }
}
