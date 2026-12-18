import MorseShell
import SwiftUI

/// A small, live version of the paper icon beside the selectable build number.
struct LivingIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var pointer: CGPoint?

    var body: some View {
        RoundedRectangle(cornerRadius: Look.Radius.md, style: .continuous)
            .fill(LinearGradient(colors: [Look.paper, Look.paper2], startPoint: .top, endPoint: .bottom))
            .overlay { RoundedRectangle(cornerRadius: Look.Radius.md, style: .continuous).strokeBorder(Look.rule) }
            .overlay {
                HStack(spacing: 2.25) {
                    Circle().frame(width: 6)
                    PlayHead(target: reduce ? nil : pointer)
                        .frame(width: 20.25, height: 15)
                        .offset(y: pointer == nil || reduce ? 0 : -1)
                }
                .foregroundStyle(Look.ink)
                .offset(x: -0.75)
                .animation(reduce ? nil : .smooth(duration: 0.16), value: pointer)
            }
            .frame(width: 44, height: 44)
            .onContinuousHover { phase in
                if case .active(let p) = phase {
                    pointer = CGPoint(x: p.x - 25, y: p.y - 22)
                } else {
                    pointer = nil
                }
            }
    }
}

private struct PlayHead: View {
    let target: CGPoint?

    var body: some View {
        GeometryReader { box in
            let unit = box.size.width / 27
            let point = target ?? .zero
            let reach = hypot(10 * unit, hypot(point.x, point.y))
            Capsule()
                .overlay {
                    HStack(spacing: 4.9 * unit) {
                        Capsule()
                        Capsule()
                    }
                    .frame(width: 10.1 * unit, height: (target == nil ? 5.8 : 7) * unit)
                    .offset(x: (1.25 + 3 * point.x / reach) * unit, y: 2.5 * unit * point.y / reach)
                    .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
    }
}

struct CompanionPlayground: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var play = CompanionPlay()
    @State private var flying = false
    @State private var touched = false

    var body: some View {
        let size = CompanionPlay.size
        let dot = play.dot
        let head =
            reduce || !touched
            ? CGPoint(x: 168, y: 100)
            : CGPoint(
                x: 160 + 0.54 * (dot.x - 160),
                y: 100 + 0.3 * (dot.y - 100) - 42 * exp(-pow((dot.x - 160) / 62, 2)))
        ZStack(alignment: .topLeading) {
            Look.paper
            PlayHead(target: reduce || !touched ? nil : CGPoint(x: dot.x - head.x, y: dot.y - head.y))
                .frame(width: 81, height: 60)
                .rotationEffect(.degrees(reduce || !touched ? 0 : (dot.x - head.x) / 9))
                .position(head)
                .animation(reduce ? nil : .spring(duration: 0.48, bounce: 0.16), value: head)
                .accessibilityHidden(true)
            if touched && !reduce {
                let proximity = dot.y / size.height
                Ellipse()
                    .fill(Look.ink.opacity(0.05 + 0.13 * proximity))
                    .frame(width: 38 - 16 * proximity, height: 4)
                    .position(x: dot.x, y: size.height - 2)
                    .allowsHitTesting(false)
            }
            Circle()
                .fill(Look.ink)
                .frame(width: 2 * CompanionPlay.radius, height: 2 * CompanionPlay.radius)
                .overlay { Circle().stroke(Look.paper, lineWidth: 2) }
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("play"))
                        .onChanged { event in
                            flying = false
                            touched = true
                            play.place(event.location)
                        }
                        .onEnded { event in
                            guard !reduce else { return }
                            play.toss(event.velocity)
                            flying = true
                        }
                )
                .position(dot)
                .accessibilityLabel("Morse’s dot")
                .accessibilityAction {
                    touched = true
                    play.place(CGPoint(x: dot.x < 160 ? 250 : 70, y: 85))
                    if !reduce {
                        play.toss(CGSize(width: dot.x < 160 ? -420 : 420, height: -360))
                        flying = true
                    }
                }
        }
        .foregroundStyle(Look.ink)
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: "play")
        .onChange(of: reduce) { flying = false }
        .task(id: flying) {
            guard flying else { return }
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, flying else { return }
                let now = ContinuousClock.now
                if !play.advance(seconds: (now - last) / .seconds(1)) {
                    flying = false
                    return
                }
                last = now
            }
        }
    }
}
