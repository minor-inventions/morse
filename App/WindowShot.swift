#if DEBUG
    import AppKit

    /// Debug only: a picture of one of Morse's own windows, with the child windows over it
    /// (an open paper sheet), for `just snapshots`.
    @MainActor enum WindowShot {
        /// `CGWindowListCreateImage` is marked unavailable from macOS 15, but still works for an
        /// app's own windows without Screen Recording permission, which ScreenCaptureKit would need.
        static func image(_ window: NSWindow, framing: Bool = true) -> CGImage? {
            typealias CreateImage =
                @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
            guard window.windowNumber > 0,
                let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
            else { return nil }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            return create(
                .null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                framing ? [.bestResolution] : [.bestResolution, .boundsIgnoreFraming])?
                .takeRetainedValue()
        }

        /// Writes the window as a PNG, its visible child windows drawn over it in place.
        @discardableResult static func write(_ window: NSWindow, to url: URL) -> Bool {
            let children = (window.childWindows ?? []).filter { $0.isVisible }
            // With children, leave the shadow out so the window's frame is the whole picture.
            guard var image = image(window, framing: children.isEmpty) else { return false }
            if !children.isEmpty, let combined = combine(image, window, children) { image = combined }
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                return false
            }
            return (try? png.write(to: url)) != nil
        }

        /// The children land relative to the window's frame, at the picture's scale. A sheet that
        /// hangs past the window's edge is cut off there.
        private static func combine(_ base: CGImage, _ window: NSWindow, _ children: [NSWindow]) -> CGImage? {
            let scale = window.backingScaleFactor
            let frame = window.frame
            guard
                let context = CGContext(
                    data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
            for child in children {
                guard let picture = image(child) else { continue }
                let x = (child.frame.minX - frame.minX) * scale
                let y = (child.frame.minY - frame.minY) * scale
                context.draw(
                    picture, in: CGRect(x: x, y: y, width: CGFloat(picture.width), height: CGFloat(picture.height)))
            }
            return context.makeImage()
        }
    }
#endif
