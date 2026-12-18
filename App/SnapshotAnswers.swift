#if DEBUG
    import AppKit
    import MorseCore
    import os

    /// Check the saved chat-asks pixels, including clipping. A populated turn alone doesn't
    /// mean that either button or the field made it onto the card.
    enum SnapshotAnswers {
        static func check(_ url: URL, captured: Bool) {
            let name = url.lastPathComponent
            guard name.hasPrefix("pill-chat-asks") else { return }
            if !captured || !visible(in: url) {
                Log.make("snapshots").error(
                    "snapshot failed for \(name, privacy: .public) (missing answers or composer)")
            }
        }

        private static func visible(in url: URL) -> Bool {
            guard let data = try? Data(contentsOf: url), let image = NSBitmapImageRep(data: data)?.cgImage else {
                return false
            }
            // Normalize the full panel to points so 1× and Retina captures use the same regions.
            var pixels = [UInt8](repeating: 0, count: 520 * 500)
            return pixels.withUnsafeMutableBytes { bytes in
                guard
                    let context = CGContext(
                        data: bytes.baseAddress, width: 520, height: 500, bitsPerComponent: 8, bytesPerRow: 520,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: 520, height: 500))
                return controlsVisible(bytes)
            }
        }

        static func controlsVisible(_ pixels: UnsafeRawBufferPointer) -> Bool {
            // Count columns crossed by lettering, allowing for font smoothing and a blinking caret.
            func letters(_ x: Range<Int>, _ y: Range<Int>, above threshold: UInt8) -> Int {
                x.count { column in y.contains { pixels[$0 * 520 + column] > threshold } }
            }
            return letters(90..<182, 391..<403, above: 150) > 35  // Priya Raman
                && letters(211..<290, 391..<403, above: 150) > 30  // Priya Shah
                && letters(168..<216, 454..<471, above: 70) > 15  // Morse… in the composer
        }
    }
#endif
