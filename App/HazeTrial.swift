#if DEBUG
    import AppKit
    import QuartzCore

    /// Throwaway, Debug builds only, never shipped: the haze with its blur's radius ramping
    /// (private CABackdropLayer and CAFilter "variableBlur") rather than only its strength, for
    /// Sree to compare with the public one. `just run MORSE_VARIABLE_BLUR=1` turns it on. If
    /// the public haze is picked, this file goes before the PR.
    enum HazeTrial {
        static let variable = ProcessInfo.processInfo.environment["MORSE_VARIABLE_BLUR"] == "1"
        /// The blur's radius where it's strongest, at the bottom.
        static let radius: CGFloat = 24

        /// Swaps the blur behind `view` for one whose radius follows `mask`: full at the
        /// bottom, none at the chat's top. Does nothing if this macOS has no such filter.
        @MainActor static func vary(_ view: NSVisualEffectView, mask: HazeMask) {
            guard let backdrop = backdrop(in: view.layer),
                let ramp = mask.image().cgImage(forProposedRect: nil, context: nil, hints: nil),
                let type = NSClassFromString("CAFilter") as AnyObject?,
                let filter = type.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?
                    .takeUnretainedValue() as? NSObject
            else { return }
            filter.setValue(radius, forKey: "inputRadius")
            filter.setValue(ramp, forKey: "inputMaskImage")
            filter.setValue(true, forKey: "inputNormalizeEdges")
            backdrop.filters = [filter]
        }

        /// The layer the effect view blurs the screen with.
        private static func backdrop(in layer: CALayer?) -> CALayer? {
            guard let layer else { return nil }
            if String(describing: type(of: layer)).contains("Backdrop") { return layer }
            for sublayer in layer.sublayers ?? [] {
                if let found = backdrop(in: sublayer) { return found }
            }
            return nil
        }
    }
#endif
