import AppKit
import SwiftUI

/// Keep native clear glass under the same contrast gradient if the system's
/// backdrop is unavailable, or if any of the optional settings fail.
@available(macOS 26, *)
struct ChatLens: View {
    let radius: CGFloat
    @State private var nativeOnly = false

    var body: some View {
        if nativeOnly || ProcessInfo.processInfo.operatingSystemVersion.majorVersion != 27 {
            Color.clear.glassEffect(.clear, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            LensBackdrop(radius: radius) { nativeOnly = true }
        }
    }
}

@available(macOS 26, *)
private struct LensBackdrop: NSViewRepresentable {
    let radius: CGFloat
    let fallback: () -> Void

    func makeNSView(context: Context) -> LensView {
        let view = LensView()
        view.wantsLayer = true
        view.style = .clear
        view.cornerRadius = radius
        view.fallback = fallback
        return view
    }

    func updateNSView(_ view: LensView, context: Context) {
        if view.cornerRadius != radius { view.cornerRadius = radius }
    }
}

@available(macOS 26, *)
private final class LensView: NSGlassEffectView {
    private static let profile: [String: NSNumber] = [
        "inputRefractionOpacity": 1, "inputInnerRefractionAmount": -72, "inputInnerRefractionHeight": 23,
        "inputBlurRadius": 5,
        "inputBlurOpacity0": 0.16, "inputBlurOpacity1": 0.16, "inputBlurOpacity2": 0.16, "inputBlurOpacity3": 0.16,
    ]

    var fallback: (() -> Void)?
    private var settling: Task<Void, Never>?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed { refresh() }
    }

    // AppKit installs the filter asynchronously and may replace it during the
    // opening animation. Stop checking after the transition or on detachment.
    private func refresh() {
        settling?.cancel()
        guard window != nil, fallback != nil else { return }
        settling = Task { [weak self] in
            let delays = [0, 32, 80, 120, 160]
            for (attempt, delay) in delays.enumerated() {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard let self, !Task.isCancelled, self.window != nil, let layer = self.layer else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                let result = MorseApplyChatLens(layer, Self.profile)
                CATransaction.commit()
                if result == .unsupported || (result == .pending && attempt == delays.count - 1) {
                    self.fallback?()
                    self.fallback = nil
                    return
                }
            }
        }
    }
}
