import MorseVisuals
import SwiftUI

/// Inspect the same native drawing that will be shown in chat. Keep pixels local.
@MainActor enum VisualReview {
    static func inspect(_ scene: VisualScene) -> String? {
        guard scene.kind == .canvas || scene.kind == .art else { return nil }
        func pixels(_ v: Double, _ t: Double, values: [String: Double] = [:], plain: Bool = false) -> Data? {
            var state = VisualFrame()
            state.paused = t
            state.values = values
            let renderer = ImageRenderer(
                content: SceneSurface(
                    scene: plain ? scene.withoutHighlight : scene, value: v, animate: false, frame: state))
            renderer.scale = 0.5
            guard let image = renderer.cgImage, let bytes = image.dataProvider?.data else { return nil }
            return bytes as Data
        }
        guard let base = pixels(scene.initial, 0), base.contains(where: { $0 != 0 }) else {
            return "The first frame is empty. Place visible shapes inside the artboard."
        }
        if scene.highlight != nil {
            guard let plain = pixels(scene.initial, 0, plain: true), plain != base else {
                return "Highlight is not visible in the rendered drawing."
            }
        }
        if scene.hasMotion {
            let duration = scene.document?.duration ?? 3
            if [0.27, 0.63].allSatisfy({ pixels(scene.initial, duration * $0) == base }) {
                return "Motion produced identical frames. Animate a visible asymmetrical layer."
            }
        }
        if let r = scene.range {
            if [0.19, 0.78].allSatisfy({ pixels(r.lowerBound + (r.upperBound - r.lowerBound) * $0, 0) == base }) {
                return "The primary slider changes no visible geometry. Connect it to a visible layer."
            }
        }
        if let controls = scene.document?.controls {
            for c in controls.dropFirst() {
                if [0.19, 0.78].allSatisfy({
                    pixels(scene.initial, 0, values: [c.id: c.min + (c.max - c.min) * $0]) == base
                }) {
                    return "Each slider must move a visible layer. Remove unused controls."
                }
            }
        }
        return nil
    }
}
