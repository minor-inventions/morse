import MorseCompanion
import MorseShell
import SwiftUI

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
    @State private var greetings = 0
    @State private var signal: CompanionSignal?
    @State private var nextSignal = 0
    @State private var lit = false

    @State private var pressing = false
    @State private var held = false
    @State private var contented = false
    private enum WordReaction { case none, glance, nod }
    @State private var wordReaction = WordReaction.none

    private typealias Beat = CompanionBeat
    private static let hello = KeyframeTimeline(initialValue: Beat()) {
        Beat.greeting()
    }

    // Three clicks during one wink. Let the wobble finish even if the clicks keep coming.
    private static let dizzyDuration = 1.25

    private func greet() {
        gaze.wake()
        guard !copied, !held else { return }
        if NSEvent.modifierFlags.contains(.option), !reduceMotion {
            let signals = CompanionSignal.allCases
            greeting = nil
            signal = signals[nextSignal]
            nextSignal = (nextSignal + 1) % signals.count
            return
        }
        signal = nil
        if greeting == nil {
            greetings += 1
            clicks = 1
            greeting = Date()
        } else if clicks < 3 {
            clicks += 1
            if clicks == 3 { greeting = Date() }
        }
    }

    private var atRest: Bool {
        interactive && !pressing && !contented && !gaze.asleep && signal == nil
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
        .onChange(of: active && !reduceMotion && !copied) { signal = nil }
        .task(id: signal) {
            guard let signal else { return }
            lit = false
            try? await Task.sleep(for: .milliseconds(180))
            for unit in signal.units {
                guard !Task.isCancelled else { return }
                lit = unit
                try? await Task.sleep(for: .milliseconds(145))
            }
            guard !Task.isCancelled else { return }
            lit = false
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self.signal = nil }
        }
        .task(id: greeting) {
            guard greeting != nil else { return }
            let duration = clicks == 3 ? Self.dizzyDuration : Self.hello.duration
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { greeting = nil }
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
                .scaleEffect(signal == nil ? 1 : lit ? 1.24 : 0.65)
                .opacity(signal == nil || lit ? 1 : 0.2)
                .animation(.easeOut(duration: 0.05), value: lit)
                .offset(y: beat.dot + (squish ? -3 : sleepy ? 2 : 0))
            MorseFace(beat: beat, pose: pose, blinks: atRest)
                .animation(.spring(duration: 0.23, bounce: 0.25), value: gaze.lag)
                .animation(reduceMotion || !active ? nil : .smooth(duration: Look.Motion.hover), value: gaze.pose)
                .scaleEffect(x: squish ? 1.13 : 1, y: squish ? 0.63 : 1, anchor: .bottom)
                .rotationEffect(.degrees(lean * 7 + (sleepy ? -9 : happy ? 7 : 0)))
                .offset(y: interactive && wordReaction == .nod && selection == .words ? 2.5 : 0)
                .offset(x: lean * 2, y: sleepy ? 2 : happy ? -1.5 : 0)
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

    private var pose: CompanionPose {
        let pointer = active && !reduceMotion && !copied ? gaze.pose : nil
        var face = CompanionPose()
        face.smiling = copied || (interactive && contented)
        face.closed = interactive && (gaze.asleep || held)
        face.mirrored = greeting != nil && greetings.isMultiple(of: 7)
        face.openness = pointer?.openness ?? 1
        if signal != nil {
            face.gaze = CGSize(width: -2.8, height: 0)
        } else if face.closed {
            face.gaze = .zero
        } else if interactive && wordReaction != .none && selection == .words {
            face.gaze = CGSize(width: 2.6, height: 1.5)
        } else {
            face.gaze = interactive && gaze.lag != .zero ? gaze.lag : pointer?.offset ?? resting
        }
        return face
    }

    /// Navigation itself is instant. Rest just above the selected page's icon.
    private var resting: CGSize {
        guard !reduceMotion else { return .zero }
        switch selection {
        case .home: return CompanionExpression.rest.gaze
        case .assistant: return CGSize(width: -0.7, height: 0.75)
        case .meetings: return CGSize(width: -0.8, height: 0.9)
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
