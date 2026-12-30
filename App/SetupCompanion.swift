import MorseShell
import SwiftUI

struct SetupCompanion: View {
    let page: Setup.Page
    let listening: Bool
    let levels: [Double]
    let small: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var gaze = CGSize.zero
    @State private var pressed = false
    @State private var pleased = false
    @State private var wink = false
    @State private var reaction = 0
    @State private var lastX = 0.0
    @State private var direction = 0.0
    @State private var turns = 0

    private var smile: Bool { pleased || page == .draft || page == .result || page == .finish || page == .goodbye }

    var body: some View {
        GeometryReader { box in
            let unit = box.size.width / 250
            HStack(spacing: 16 * unit) {
                ZStack {
                    if listening {
                        HStack(spacing: 4 * unit) {
                            ForEach(levels.indices, id: \.self) { i in
                                Capsule().frame(width: 5 * unit, height: unit * (20 + (reduced ? 25 : levels[i] * 78)))
                            }
                        }
                    } else {
                        Circle().frame(width: 48 * unit)
                    }
                }.frame(width: 56 * unit)
                Capsule()
                    .overlay {
                        HStack(spacing: unit * 26) {
                            ForEach(0..<2) { index in
                                Group {
                                    if smile {
                                        Path { path in
                                            path.move(to: CGPoint(x: 0, y: unit * 16))
                                            path.addQuadCurve(
                                                to: CGPoint(x: unit * 24, y: unit * 16),
                                                control: CGPoint(x: unit * 12, y: -unit * 12))
                                        }
                                        .stroke(style: StrokeStyle(lineWidth: unit * 14, lineCap: .round))
                                        .frame(width: unit * 24, height: unit * 20)
                                    } else {
                                        Capsule().frame(width: unit * 18, height: unit * 48)
                                    }
                                }.scaleEffect(y: wink && index == 1 ? 0.15 : 1)
                            }
                        }
                        .foregroundStyle(Look.setupPaper)
                        .offset(x: unit * (listening ? -9 : 4 + gaze.width), y: unit * gaze.height)
                    }
                    .scaleEffect(x: pressed ? 1.06 : 1, y: pressed ? 0.78 : 1)
                    .rotationEffect(.degrees(reduced ? 0 : page == .welcome ? -7 : smile ? 4 : 0))
            }
            .foregroundStyle(Look.ink)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard !reduced, !small else { return }
                switch phase {
                case .active(let point):
                    gaze = CGSize(width: 18 * point.x / box.size.width - 9, height: 16 * point.y / box.size.height - 8)
                    let delta = point.x - lastX
                    guard abs(delta) > 12 else { return }
                    if delta * direction < 0 { turns += 1 }
                    if turns >= 3 { pleased = true; reaction += 1; turns = 0 }
                    direction = delta
                    lastX = point.x
                case .ended: gaze = .zero; turns = 0
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in pressed = !reduced }
                    .onEnded { _ in
                        pressed = false; wink = true; reaction += 1
                    })
        }
        .aspectRatio(2.05, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Morse")
        .accessibilityAction {
            wink = true; reaction += 1
        }
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: pressed)
        .animation(reduced ? nil : .easeOut(duration: 0.1), value: wink)
        .onChange(of: page) {
            if !reduced && page == .microphone { wink = true; reaction += 1 }
        }
        .task(id: reaction) {
            guard reaction > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(pleased ? 750 : 180)) } catch { return }
            wink = false; pleased = false
        }
    }
}
