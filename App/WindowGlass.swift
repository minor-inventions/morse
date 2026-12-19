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
                Look.paper.opacity(scheme == .dark ? 0.56 : 0.2)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct DesktopMaterial: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            // Popover lets the desktop's color through. Under-window material is
            // close to opaque, and the window looked solid beige.
            view.material = .popover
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
    func sidebarGlass() -> some View {
        modifier(SidebarGlass())
            .padding([.leading, .vertical], Look.Space.x8)
    }
}

private struct SidebarGlass: ViewModifier {
    @Environment(\.solidAssistantControls) private var solid

    func body(content: Content) -> some View {
        if #available(macOS 27, *), !solid, ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 {
            content.background(InspectorGlass().allowsHitTesting(false).accessibilityHidden(true))
        } else {
            content.assistantGlass(in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
        }
    }
}

@available(macOS 27, *)
private struct InspectorGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = MorseMakeInspectorGlass()
        view.cornerRadius = Look.Radius.lg
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}
