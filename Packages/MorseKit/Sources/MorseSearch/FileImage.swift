import Foundation

#if os(macOS)
    import Darwin
    import ImageIO
    import UniformTypeIdentifiers
    import Vision
#endif

extension FileItem {
    public var isImage: Bool { kind == "image" || kind == "screenshot" }
}

/// A bounded, upright image for local use. Never supply a file path to the embedding model.
public struct FileImage: Sendable {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "gif", "bmp"]
    static let byteLimit = 32 * 1024 * 1024

    static func isScreenshot(_ url: URL) -> Bool {
        #if os(macOS)
            if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 { return true }
        #endif
        let name = url.lastPathComponent.lowercased()
        return name.hasPrefix("screenshot") || name.hasPrefix("screen shot")
            || url.deletingLastPathComponent().lastPathComponent.lowercased() == "screenshots"
    }

    #if os(macOS)
        public let pixels: CGImage
    #endif

    static func read(_ item: FileItem, in scope: FileScope, maxSide: Int) async -> FileImage? {
        guard !Task.isCancelled, item.isImage, item.size > 0, item.size <= byteLimit, scope.valid(item.url),
            let values = FileTree.attributes(item.url), values.isRegularFile == true, values.fileSize == item.size
        else { return nil }
        #if os(macOS)
            return autoreleasepool {
                guard let source = CGImageSourceCreateWithURL(item.url as CFURL, nil),
                    let type = CGImageSourceGetType(source),
                    let ext = UTType(type as String)?.preferredFilenameExtension,
                    extensions.contains(ext),
                    let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                    let width = info[kCGImagePropertyPixelWidth] as? Int,
                    let height = info[kCGImagePropertyPixelHeight] as? Int,
                    width > 0, height > 0, width <= 100_000_000 / height
                else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxSide,
                    kCGImageSourceShouldCacheImmediately: true,
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                    return nil
                }
                return FileImage(pixels: image)
            }
        #else
            return nil
        #endif
    }

    /// Keep recognized words for exact search. Visual similarity uses only the pixels.
    static func screenshotText(_ item: FileItem, in scope: FileScope, photos: (any PhotoLibrary)?) async -> String? {
        #if os(macOS)
            let preview =
                item.isPhoto ? await photos?.image(item, maxSide: 3072) : await read(item, in: scope, maxSide: 3072)
            guard let image = preview, !Task.isCancelled else { return nil }
            return autoreleasepool {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                do {
                    try VNImageRequestHandler(cgImage: image.pixels, options: [:]).perform([request])
                } catch { return "" }
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                return String(lines.joined(separator: " ").prefix(65_536))
            }
        #else
            return ""
        #endif
    }
}
