import Observation
import SwiftUI

enum CompanionPose: Equatable {
    case gone, dot, blink, awake, sleeping
    var folded: Bool { self == .dot || self == .gone }
    var eyesClosed: Bool { folded || self == .blink || self == .sleeping }
}

/// Motion lives separately from task state. An interrupted exit cannot close
/// a new session or keep a microphone, picture or action alive for a frame.
@MainActor @Observable final class CompanionMotion {
    var pose = CompanionPose.gone
    var lookLeft = true
    var leaving = false
    var departing: ControlDisplay.Phase?
    @ObservationIgnored private var transition: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var sleepAt = ContinuousClock.now

    func appear(reduced: Bool) {
        transition?.cancel()
        rest?.cancel()
        rest = nil
        leaving = false
        departing = nil
        pose = reduced ? .awake : .dot
        guard !reduced else { return }
        transition = Task { [weak self] in
            guard await Self.after(60) else { return }
            self?.pose = .blink
            guard await Self.after(123) else { return }
            self?.pose = .awake
        }
    }

    func activity(idle: Bool, reduced: Bool) {
        guard !leaving else { return }
        if pose == .sleeping { pose = .awake }
        guard idle, !reduced else {
            rest?.cancel()
            rest = nil
            return
        }
        sleepAt = .now + .milliseconds(2200)
        guard rest == nil else { return }
        rest = Task { [weak self] in
            while let deadline = self?.sleepAt {
                do { try await Task.sleep(until: deadline, tolerance: .milliseconds(32), clock: .continuous) } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                if self?.sleepAt == deadline {
                    self?.rest = nil
                    if self?.pose == .awake { self?.pose = .sleeping }
                    return
                }
            }
        }
    }

    func leave(reduced: Bool, from phase: ControlDisplay.Phase? = nil, completion: @escaping @MainActor () -> Void) {
        transition?.cancel()
        rest?.cancel()
        rest = nil
        leaving = true
        departing = phase
        transition = Task { [weak self] in
            guard !Task.isCancelled else { return }
            if !reduced, self?.pose.folded == false {
                self?.pose = .blink
                guard await Self.after(96) else { return }
                self?.pose = .dot
                guard await Self.after(246) else { return }
            }
            self?.pose = .gone
            guard await Self.after(85) else { return }
            completion()
        }
    }

    private static func after(_ milliseconds: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(milliseconds))
        return !Task.isCancelled
    }
}

struct ControlCompanion: View {
    let display: ControlDisplay
    let motion: CompanionMotion
    @Environment(\.reducedControlMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    private var palette: ControlPalette { ControlPalette(dark: scheme == .dark) }
    static let size = CGSize(width: 258, height: 96)

    private var scale: CGFloat {
        guard !reduced else { return 1 }
        switch motion.pose {
        case .gone: return 0.58
        case .dot: return 1.15
        case .sleeping: return 0.78
        default:
            let phase = motion.departing ?? display.phase
            return phase == .entry ? 0.9 : phase == .listening ? 1.43 : 1.23
        }
    }

    private var feedback: String? {
        motion.leaving ? nil : Self.caption(display)
    }

    static func caption(_ display: ControlDisplay) -> String? {
        switch display.phase {
        case .busy, .success: return display.title.isEmpty ? nil : display.title
        case .listening: return "Listening"
        case .point: return display.canFollow ? "Here it is" : "Over to you"
        case .checking: return "Did that work?"
        default: return nil
        }
    }

    private var pose: CompanionPose {
        reduced ? .awake : motion.pose
    }

    var body: some View {
        VStack(spacing: 0) {
            ControlMark(
                display: display, palette: palette, pose: pose, floating: true, lookLeft: motion.lookLeft,
                departing: motion.departing, magnification: 1.5
            )
            .scaleEffect(scale / 1.5)
            .rotationEffect(.degrees(pose == .sleeping ? 7 : pose == .blink ? -5 : 0))
            .offset(y: pose == .sleeping ? 3 : 0)
            .shadow(color: palette.surface.opacity(0.9), radius: 1.3)
            .shadow(color: .black.opacity(0.21), radius: 3, y: 2)
            .frame(height: 55)
            .animation(
                reduced ? nil : .spring(duration: Look.Motion.settle + Look.Motion.swap, bounce: 0.12), value: scale)
            if let feedback {
                Text(feedback)
                    .font(Look.label)
                    .contentTransition(.opacity)
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, Look.Space.x12)
                    .frame(minHeight: 27)
                    .foregroundStyle(palette.ink)
                    .background { CompanionGlass(palette: palette) }
                    .padding(.horizontal, Look.Space.x8)
                    .shadow(color: .black.opacity(0.13), radius: 5, y: 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .top)))
            }
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(reduced ? nil : .spring(duration: Look.Motion.move, bounce: 0.02), value: feedback)
        .animation(reduced ? nil : .spring(duration: Look.Motion.settle, bounce: 0.09), value: pose)
        .opacity(motion.pose == .gone ? 0 : 1)
        .animation(.easeOut(duration: Look.Motion.swap), value: motion.pose == .gone)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct CompanionGlass: View {
    let palette: ControlPalette
    @Environment(\.solidControlBar) private var solid

    var body: some View {
        if solid {
            Capsule().fill(palette.surface)
                .overlay(Capsule().strokeBorder(palette.ink.opacity(0.58), lineWidth: 1))
        } else if #available(macOS 26, *) {
            Capsule().inset(by: 1).fill(palette.surface.opacity(palette.dark ? 0.66 : 0.59))
                .glassEffect(.regular, in: Capsule())
                .environment(\.appearsActive, true)
        } else {
            Capsule().fill(.regularMaterial).overlay(Capsule().fill(palette.surface.opacity(0.75)))
        }
    }
}
