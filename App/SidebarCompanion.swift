import MorseShell
import SwiftUI

/// The window supplies local hover events. Only the companion observes this state.
/// Keep a bounded direction, never a trail of pointer locations.
@MainActor @Observable final class SidebarGaze {
    nonisolated static let space = "Morse sidebar"
    @ObservationIgnored var center: CGPoint?
    private(set) var pose: Pose?

    @ObservationIgnored private var motion = CompanionMotion()
    @ObservationIgnored private var lastActivity = ContinuousClock.now
    private(set) var asleep = false
    private(set) var scratched: ContinuousClock.Instant?
    private(set) var lag: CGSize = .zero
    private(set) var moved: ContinuousClock.Instant?

    private(set) var learned: ContinuousClock.Instant?

    func learnedWord() {
        wake()
        learned = lastActivity
    }

    func wake() {
        lastActivity = .now
        if asleep { asleep = false }
    }

    func dozeWhenQuiet() async {
        wake()
        while !Task.isCancelled {
            let bedtime = lastActivity + .seconds(30)
            try? await Task.sleep(until: bedtime, clock: .continuous)
            guard !Task.isCancelled else { return }
            if ContinuousClock.now >= lastActivity + .seconds(30) {
                asleep = true
                return
            }
        }
    }

    func dragged(to origin: CGPoint) {
        wake()
        lag = motion.inertia(origin: origin, at: lastActivity)
        moved = lastActivity
    }

    func settle() { lag = .zero }

    func reset() {
        wake()
        scratched = nil
        learned = nil
        motion = CompanionMotion()
        lag = .zero
        pose = nil
    }

    struct Pose: Equatable {
        let offset: CGSize
        let openness: CGFloat
        let lean: CGFloat
    }

    func follow(_ phase: HoverPhase) {
        guard case .active(let point) = phase, let center else {
            reset()
            return
        }
        let dx = point.x - center.x
        let dy = point.y - center.y
        wake()
        if motion.stroke(x: dx, y: dy, at: lastActivity) { scratched = lastActivity }
        let distance = hypot(dx, dy)
        // Ease through the middle instead of flipping at the tip of the pointer.
        // Looking right at the companion opens its eyes a little wider.
        let reach = hypot(distance, 64)
        pose = Pose(
            offset: CGSize(width: 2.8 * dx / reach, height: 2 * dy / reach),
            openness: 1 + 0.24 * max(0, 1 - distance / 32),
            lean: max(0, 1 - distance / 90) * dx / hypot(20, dx))
    }
}

/// The same upright dot and capsule as the idle mark. The cutouts reveal
/// whatever material is behind the head, even in a high-contrast appearance.
struct SidebarCompanion: View {
    let gaze: SidebarGaze
    let selection: MainView.Page
    let copied: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    @State private var greeting: Date?
    @State private var clicks = 0
    @State private var blinking = false

    @State private var pressing = false
    @State private var held = false
    @State private var contented = false
    private enum WordReaction { case none, glance, nod }
    @State private var wordReaction = WordReaction.none

    private struct Beat {
        var dot: CGFloat = 0
        var lift: CGFloat = 0
        var tilt: Double = 0
        var wink: CGFloat = 1
        var spin: Double?
    }

    // The dot goes first. The face dips, follows it up, then holds the wink through landing.
    private static let hello = KeyframeTimeline(initialValue: Beat()) {
        KeyframeTrack(\.dot) {
            CubicKeyframe(1.5, duration: 0.07)
            CubicKeyframe(-7, duration: 0.15)
            CubicKeyframe(0.6, duration: 0.15)
            CubicKeyframe(-1.5, duration: 0.08)
            CubicKeyframe(0, duration: 0.11)
        }
        KeyframeTrack(\.lift) {
            CubicKeyframe(1.5, duration: 0.13)
            CubicKeyframe(-3, duration: 0.17)
            CubicKeyframe(0.5, duration: 0.16)
            CubicKeyframe(0, duration: 0.13)
        }
        KeyframeTrack(\.tilt) {
            CubicKeyframe(3, duration: 0.13)
            CubicKeyframe(-11, duration: 0.19)
            CubicKeyframe(-8, duration: 0.21)
            CubicKeyframe(0, duration: 0.21)
        }
        KeyframeTrack(\.wink) {
            LinearKeyframe(1, duration: 0.18)
            LinearKeyframe(0, duration: 0.07)
            LinearKeyframe(0, duration: 0.26)
            CubicKeyframe(1, duration: 0.13)
        }
    }

    // Three clicks during one wink. Let the wobble finish even if the clicks keep coming.
    private static let dizzyDuration = 1.25

    private func greet() {
        gaze.wake()
        guard !copied, !held else { return }
        if greeting == nil {
            clicks = 1
            greeting = Date()
        } else if clicks < 3 {
            clicks += 1
            if clicks == 3 { greeting = Date() }
        }
    }

    private var atRest: Bool {
        interactive && !pressing && !contented && !gaze.asleep
    }

    private var interactive: Bool {
        active && !reduceMotion && !copied && greeting == nil
    }

    var body: some View {
        Button(action: greet) {
            TimelineView(.animation(paused: greeting == nil || reduceMotion)) { tick in
                mark(beat(at: tick.date))
            }
            .frame(height: Look.Row.navigation)
            .contentShape(Rectangle())
        }
        .buttonStyle(CompanionPress(pressing: $pressing))
        .modifier(CompanionActivity(gaze: gaze, enabled: active && !reduceMotion, selection: selection))
        .task(id: pressing && interactive) {
            guard pressing && interactive else {
                // The button action and release can arrive in either order.
                await Task.yield()
                if !Task.isCancelled { held = false }
                return
            }
            gaze.wake()
            contented = false
            try? await Task.sleep(for: .milliseconds(240))
            if !Task.isCancelled && interactive { held = true }
        }
        .task(id: gaze.learned) {
            wordReaction = .none
            guard gaze.learned != nil, interactive, selection == .words else { return }
            withAnimation(.easeOut(duration: 0.12)) { wordReaction = .glance }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.11)) { wordReaction = .nod }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.17)) {
                wordReaction = .none
            }
        }
        .task(id: gaze.scratched) {
            guard gaze.scratched != nil, interactive, !pressing else {
                contented = false
                return
            }
            contented = true
            try? await Task.sleep(for: .milliseconds(850))
            if !Task.isCancelled { contented = false }
        }
        .task(id: atRest) {
            if atRest { await gaze.dozeWhenQuiet() }
        }
        .accessibilityLabel("Say hello to Morse")
        .onChange(of: active) { greeting = nil }
        .onChange(of: copied) { greeting = nil }
        .task(id: greeting) {
            guard greeting != nil else { return }
            let duration = clicks == 3 ? Self.dizzyDuration : Self.hello.duration
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { greeting = nil }
        }
        .task(id: atRest) {
            blinking = false
            guard atRest else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 5...10)))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.065)) { blinking = true }
                try? await Task.sleep(for: .milliseconds(85))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.11)) { blinking = false }
            }
        }
    }

    private func beat(at date: Date) -> Beat {
        guard let greeting, active, !copied else { return Beat() }
        let elapsed = max(0, date.timeIntervalSince(greeting))
        guard clicks == 3 else {
            return reduceMotion ? Beat(wink: 0) : Self.hello.value(time: elapsed)
        }
        if reduceMotion { return Beat(spin: 0) }

        // Two turns, slowing to a stop. The dot bobs against the tilt of the head.
        let t = min(1, elapsed / Self.dizzyDuration)
        let angle = 4 * Double.pi * t * (2 - t)
        let wobble = sin(angle) * (1 - t)
        return Beat(dot: 5 * wobble, tilt: 17 * wobble, spin: t < 0.84 ? angle : nil)
    }

    private func mark(_ beat: Beat) -> some View {
        let lean = interactive && !gaze.asleep && !held && !contented ? gaze.pose?.lean ?? 0 : 0
        let sleepy = interactive && gaze.asleep
        let squish = interactive && held
        let happy = interactive && contented
        return HStack(spacing: Look.Companion.gap) {
            Circle().frame(width: Look.Companion.dot, height: Look.Companion.dot)
                .offset(y: beat.dot + (squish ? -3 : sleepy ? 2 : 0))
            Capsule()
                .frame(width: Look.Companion.head.width, height: Look.Companion.head.height)
                .overlay { eyes(beat).blendMode(.destinationOut) }
                .compositingGroup()
                .scaleEffect(x: squish ? 1.13 : 1, y: squish ? 0.63 : 1, anchor: .bottom)
                .rotationEffect(.degrees(beat.tilt + lean * 7 + (sleepy ? -9 : happy ? 7 : 0)))
                .offset(y: interactive && wordReaction == .nod && selection == .words ? 2.5 : 0)
                .offset(x: lean * 2, y: beat.lift + (sleepy ? 2 : happy ? -1.5 : 0))
                .onGeometryChange(for: CGPoint.self) { geometry in
                    let rect = geometry.frame(in: .named(SidebarGaze.space))
                    return CGPoint(x: rect.midX, y: rect.midY)
                } action: {
                    gaze.center = $0
                }
        }
        .foregroundStyle(Look.ink)
        .animation(.smooth(duration: 0.22), value: lean)
        .animation(.smooth(duration: 0.18), value: happy)
        .animation(squish ? .easeOut(duration: 0.14) : .spring(duration: 0.48, bounce: 0.48), value: squish)
        .animation(sleepy ? .easeInOut(duration: 1.2) : .spring(duration: 0.45, bounce: 0.4), value: sleepy)
        .transaction { if reduceMotion || !active { $0.animation = nil } }
    }

    private func eyes(_ beat: Beat) -> some View {
        let pose = active && !reduceMotion && !copied ? gaze.pose : nil
        return Group {
            if copied || (interactive && contented) {
                Path { path in
                    for x: CGFloat in [4, 11] {
                        path.move(to: CGPoint(x: x - 2, y: 6))
                        path.addQuadCurve(to: CGPoint(x: x + 2, y: 6), control: CGPoint(x: x, y: 1.5))
                    }
                }
                .stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                .frame(width: 15, height: 10)
            } else if let spin = beat.spin {
                HStack(spacing: 2) {
                    ForEach(0..<2) { _ in
                        Path { path in
                            path.move(to: CGPoint(x: 3, y: 3))
                            for step in 1...40 {
                                let angle = Double(step) * .pi / 16
                                let radius = Double(step) * 0.075
                                path.addLine(to: CGPoint(x: 3 + radius * cos(angle), y: 3 + radius * sin(angle)))
                            }
                        }
                        .stroke(style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
                        .frame(width: 6, height: 6)
                        .rotationEffect(.radians(spin))
                    }
                }
            } else {
                let closed = interactive && (gaze.asleep || held)
                let width = closed ? 4.5 : 2.5
                let height = closed || (interactive && blinking) ? 1.6 : 5.75 * (pose?.openness ?? 1)
                let towardWord = interactive && wordReaction != .none && selection == .words
                let looking = interactive && gaze.lag != .zero ? gaze.lag : pose?.offset ?? resting
                HStack(spacing: 0) {
                    Capsule().frame(width: width, height: height).frame(width: 7)
                    Capsule()
                        .frame(
                            width: 4.5 + (width - 4.5) * beat.wink,
                            height: 1.7 + (height - 1.7) * beat.wink
                        )
                        .frame(width: 7)
                }
                .offset(closed ? .zero : towardWord ? CGSize(width: 2.6, height: 1.5) : looking)
                .animation(.spring(duration: 0.23, bounce: 0.25), value: gaze.lag)
                .animation(reduceMotion || !active ? nil : .smooth(duration: Look.Motion.hover), value: pose)
            }
        }
    }

    /// Navigation itself is instant. Rest just above the selected page's icon.
    private var resting: CGSize {
        guard !reduceMotion else { return .zero }
        switch selection {
        case .home: return CGSize(width: -0.5, height: 0.5)
        case .words: return CGSize(width: -0.9, height: 1)
        case .insights: return CGSize(width: -1.15, height: 1.35)
        case .settings: return CGSize(width: -1.25, height: 1.55)
        }
    }
}

private struct CompanionPress: ButtonStyle {
    @Binding var pressing: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { pressing = configuration.isPressed }
    }
}

private struct CompanionActivity: ViewModifier {
    let gaze: SidebarGaze
    let enabled: Bool
    let selection: MainView.Page

    func body(content: Content) -> some View {
        content
            .onChange(of: selection) { gaze.wake() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMoveNotification)) { note in
                guard enabled, let window = note.object as? NSWindow, window === MainWindow.window else { return }
                gaze.dragged(to: window.frame.origin)
            }
            .task(id: gaze.moved) {
                guard gaze.moved != nil else { return }
                try? await Task.sleep(for: .milliseconds(70))
                if !Task.isCancelled { gaze.settle() }
            }
    }
}
