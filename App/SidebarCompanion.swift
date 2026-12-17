import SwiftUI

/// The window supplies local hover events. Only the eyes observe this state.
/// Keep a bounded direction, never a trail of pointer locations.
@MainActor @Observable final class SidebarGaze {
    nonisolated static let space = "Morse sidebar"
    @ObservationIgnored var center: CGPoint?
    private(set) var pose: Pose?

    struct Pose: Equatable {
        let offset: CGSize
        let openness: CGFloat
    }

    func follow(_ phase: HoverPhase) {
        guard case .active(let point) = phase, let center else {
            pose = nil
            return
        }
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        // Ease through the middle instead of flipping at the tip of the pointer.
        // Looking right at the companion opens its eyes a little wider.
        let reach = hypot(distance, 64)
        pose = Pose(
            offset: CGSize(width: 2.8 * dx / reach, height: 2 * dy / reach),
            openness: 1 + 0.24 * max(0, 1 - distance / 32))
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

    var body: some View {
        HStack(spacing: Look.Companion.gap) {
            Circle().frame(width: Look.Companion.dot, height: Look.Companion.dot)
            Capsule()
                .frame(width: Look.Companion.head.width, height: Look.Companion.head.height)
                .onGeometryChange(for: CGPoint.self) { geometry in
                    let rect = geometry.frame(in: .named(SidebarGaze.space))
                    return CGPoint(x: rect.midX, y: rect.midY)
                } action: {
                    gaze.center = $0
                }
                .overlay { eyes.blendMode(.destinationOut) }
                .compositingGroup()
        }
        .foregroundStyle(Look.ink)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var eyes: some View {
        let pose = active && !reduceMotion && !copied ? gaze.pose : nil
        return Group {
            if copied {
                Path { path in
                    for x: CGFloat in [4, 11] {
                        path.move(to: CGPoint(x: x - 2, y: 6))
                        path.addQuadCurve(to: CGPoint(x: x + 2, y: 6), control: CGPoint(x: x, y: 1.5))
                    }
                }
                .stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                .frame(width: 15, height: 10)
            } else {
                HStack(spacing: 4.5) {
                    Capsule().frame(width: 2.5, height: 5.75)
                    Capsule().frame(width: 2.5, height: 5.75)
                }
                .scaleEffect(x: 1, y: pose?.openness ?? 1)
                .offset(pose?.offset ?? resting)
                .animation(reduceMotion || !active ? nil : .smooth(duration: Look.Motion.hover), value: pose)
            }
        }
    }

    /// Navigation itself is instant. Rest just above the selected page's icon.
    private var resting: CGSize {
        guard !reduceMotion else { return .zero }
        switch selection {
        case .home: return CGSize(width: -0.5, height: 0.5)
        case .questions: return CGSize(width: -0.9, height: 1)
        case .words: return CGSize(width: -1.15, height: 1.35)
        case .insights: return CGSize(width: -1.25, height: 1.55)
        case .settings: return CGSize(width: -1.35, height: 1.8)
        }
    }
}
