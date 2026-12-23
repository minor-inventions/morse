#if DEBUG
    import AppKit
    import MorseOverlay

    extension SnapshotDriver {
        /// Do mode's lit window, companion states and Drive takeover over light, dark and busy
        /// sample desktops (`WorkOverlay.stills`), as `do-*.png`.
        func shootDoCursor(into folder: URL) {
            for shot in WorkOverlay.stills() {
                guard let data = NSBitmapImageRep(cgImage: shot.image).representation(using: .png, properties: [:])
                else { continue }
                try? data.write(to: folder.appendingPathComponent("\(shot.name).png"))
            }
        }
    }
#endif
