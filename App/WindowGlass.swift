import AppKit
import SwiftUI

/// Let WindowServer supply the blurred desktop. Keep a continuous layer of Morse's
/// paper under long passages, with a stronger tint in dark mode.
struct WindowGlass: View {
    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if solid {
                Look.paper
            } else {
                DesktopMaterial()
                Look.paper.opacity(Trial.tint ?? (scheme == .dark ? 0.56 : 0.36))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // TRIAL ONLY, removed before merge: MORSE_GLASS_MATERIAL and MORSE_GLASS_TINT.
    enum Trial {
        static let env = ProcessInfo.processInfo.environment
        static let material: NSVisualEffectView.Material = switch env["MORSE_GLASS_MATERIAL"] {
        case "sidebar": .sidebar
        case "hudWindow": .hudWindow
        case "fullScreenUI": .fullScreenUI
        case "popover": .popover
        case "menu": .menu
        default: .underWindowBackground
        }
        static let tint = env["MORSE_GLASS_TINT"].flatMap(Double.init)
    }

    private struct DesktopMaterial: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = Trial.material
            view.blendingMode = .behindWindow
            // Settings often stays open while the next dictation goes to another app.
            // Keep the same backdrop when the window stops being key.
            view.state = .active
            return view
        }

        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

extension View {
    /// The existing assistant surface handles macOS 15, contrast, motion and transparency.
    func sidebarGlass() -> some View {
        assistantGlass(in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
            .padding([.leading, .vertical], Look.Space.x8)
    }

}
