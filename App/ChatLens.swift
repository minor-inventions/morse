import AppKit
import SwiftUI

/// Keep native clear glass under the same contrast gradient if the system's
/// backdrop is unavailable, or if any of the optional settings fail.
@available(macOS 26, *)
struct ChatLens: View {
    let radius: CGFloat
    var profile = LensProfile.chat
    /// Keep the settings through every frame of a resize, for glass that is always changing shape.
    var fluid = false
    @State private var nativeOnly = false

    var body: some View {
        if nativeOnly || ProcessInfo.processInfo.operatingSystemVersion.majorVersion != 27 {
            Color.clear.glassEffect(.clear, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            LensBackdrop(radius: radius, profile: profile, fluid: fluid) { nativeOnly = true }
        }
    }
}

enum LensProfile {
    static let chat: [String: NSNumber] = [
        "inputRefractionOpacity": 1, "inputInnerRefractionAmount": -72, "inputInnerRefractionHeight": 23,
        "inputBlurRadius": 5,
        "inputBlurOpacity0": 0.16, "inputBlurOpacity1": 0.16, "inputBlurOpacity2": 0.16, "inputBlurOpacity3": 0.16,
    ]
    /// Clear glass with no white film. Past a strip's depth it bends harder, and softens a
    /// little so words over it stay readable. No color split: it tints redraw seams.
    static func notch(bend: CGFloat) -> [String: NSNumber] {
        let band = max(1, bend.rounded()), deep = band > 12
        let blur = NSNumber(value: deep ? 1 : 0)
        return [
            "inputRefractionOpacity": 1, "inputInnerRefractionHeight": NSNumber(value: band),
            "inputInnerRefractionAmount": NSNumber(value: -(deep ? 2 : 1.35) * band),
            "inputBlurRadius": NSNumber(value: max(0, (band - 12) * 0.12)),
            "inputBlurOpacity0": blur, "inputBlurOpacity1": blur, "inputBlurOpacity2": blur, "inputBlurOpacity3": blur,
            "inputFaceOpacity": 0, "inputAberrationAmount": 0,
        ]
    }
}

@available(macOS 26, *)
private struct LensBackdrop: NSViewRepresentable {
    let radius: CGFloat
    let profile: [String: NSNumber]
    let fluid: Bool
    let fallback: () -> Void

    func makeNSView(context: Context) -> LensView {
        let view = LensView()
        view.wantsLayer = true
        view.style = .clear
        view.cornerRadius = radius
        view.profile = profile
        view.fluid = fluid
        view.fallback = fallback
        return view
    }

    func updateNSView(_ view: LensView, context: Context) {
        if view.cornerRadius != radius { view.cornerRadius = radius }
        if view.profile != profile {
            view.profile = profile
            view.tune()
        }
    }
}

@available(macOS 26, *)
private final class LensView: NSGlassEffectView {
    var profile = LensProfile.chat
    var fallback: (() -> Void)?
    var fluid = false
    private var settling: Task<Void, Never>?
    private weak var held: CALayer?
    private var watching: NSKeyValueObservation?
    private var tuning = false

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

    /// AppKit puts its own filter back during every resize, in the same frame it draws. Write
    /// ours again as soon as it does, or moving glass turns gray.
    func hold() {
        guard fluid, window != nil, let layer, let lens = MorseFindLens(layer), lens !== held else { return }
        held = lens
        watching = lens.observe(\.filters) { [weak self] _, _ in
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated {
                guard let self, !self.tuning else { return }
                self.tune()
            }
        }
    }

    @discardableResult func tune() -> MorseLensResult {
        guard fallback != nil, let layer else { return .pending }
        tuning = true
        defer { tuning = false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        return MorseApplyChatLens(layer, profile)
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
                guard let self, !Task.isCancelled, self.window != nil else { return }
                self.hold()
                let result = self.tune()
                if result == .unsupported || (result == .pending && attempt == delays.count - 1) {
                    self.fallback?()
                    self.fallback = nil
                    return
                }
            }
        }
    }
}
