import Foundation

/// The local identifier belongs to PhotoKit. Never resolve it as a path or pass it to Finder.
extension FileItem {
    public var isPhoto: Bool { url.scheme == "morse-photo" }
    var photoID: String? {
        guard isPhoto else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
    }

    static func photo(id: String, name: String, screenshot: Bool, video: Bool = false, modified: Double, taken: Double)
        -> FileItem?
    {
        var components = URLComponents()
        components.scheme = "morse-photo"
        components.path = "/" + (name as NSString).lastPathComponent
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        guard let url = components.url else { return nil }
        return FileItem(
            url: url, kind: video ? "video" : screenshot ? "screenshot" : "image", modified: modified, size: 0,
            used: taken)
    }

    // Photos has no public reveal API on macOS. Use its album link only for a verified asset.
    func photoLink(album: String) -> URL? {
        func uuid(_ id: String) -> String? {
            UUID(uuidString: String(id.prefix { $0 != "/" }))?.uuidString
        }
        guard let photoID, let asset = uuid(photoID), let library = uuid(album) else { return nil }
        return URL(string: "photos:albums?albumUuid=\(library)&assetUuid=\(asset)")
    }
}

protocol PhotoLibrary: Sendable {
    var authorized: Bool { get }
    func requestAccess() async
    func items() async throws -> [FileItem]
    func current(_ item: FileItem) -> Bool
    func image(_ item: FileItem, maxSide: Int) async -> FileImage?
    #if os(macOS)
        func video(_ item: FileItem) async -> LocalMedia?
    #endif
    func link(_ item: FileItem) async -> URL?
    func observe(_ changed: @escaping @Sendable () -> Void) -> AnyObject?
}

#if os(macOS)
    import AppKit
    import AVFoundation
    import Photos
    import Synchronization

    struct SystemPhotos: PhotoLibrary {
        var authorized: Bool {
            switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
            case .authorized, .limited: true
            default: false
            }
        }

        func requestAccess() async {
            // PhotoKit offers add-only or read/write access. Morse never submits changes.
            guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined else { return }
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }

        var options: PHFetchOptions {
            let options = PHFetchOptions()
            options.includeHiddenAssets = false
            return options
        }

        func items() async throws -> [FileItem] {
            guard authorized else { return [] }
            let assets = PHAsset.fetchAssets(with: options)
            var result: [FileItem] = []
            for i in 0..<assets.count {
                try Task.checkCancellation()
                autoreleasepool {
                    let asset = assets.object(at: i)
                    guard !asset.isHidden, asset.mediaType == .image || asset.mediaType == .video else { return }
                    let screen = asset.mediaSubtypes.contains(.photoScreenshot)
                    let name =
                        PHAssetResource.assetResources(for: asset).first?.originalFilename
                        ?? (asset.mediaType == .video ? "Video" : screen ? "Screenshot" : "Photo")
                    let modified = asset.modificationDate?.timeIntervalSince1970 ?? 0
                    if let item = FileItem.photo(
                        id: asset.localIdentifier, name: name, screenshot: screen, video: asset.mediaType == .video,
                        modified: modified,
                        taken: asset.creationDate?.timeIntervalSince1970 ?? modified)
                    {
                        result.append(item)
                    }
                }
            }
            return authorized ? result : []
        }

        private func asset(_ item: FileItem) -> PHAsset? {
            guard authorized, let id = item.photoID,
                let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject,
                asset.mediaType == (item.isMedia ? .video : .image), !asset.isHidden,
                (asset.modificationDate?.timeIntervalSince1970 ?? 0) == item.modified
            else { return nil }
            return asset
        }

        func current(_ item: FileItem) -> Bool { asset(item) != nil }

        var videoOptions: PHVideoRequestOptions {
            let request = PHVideoRequestOptions()
            request.isNetworkAccessAllowed = false
            request.version = .current
            return request
        }

        func video(_ item: FileItem) async -> LocalMedia? {
            guard let asset = asset(item), asset.mediaType == .video else { return nil }
            return await withCheckedContinuation { continuation in
                PHImageManager.default().requestAVAsset(forVideo: asset, options: videoOptions) { result, _, _ in
                    continuation.resume(returning: result.map { LocalMedia(asset: $0) })
                }
            }
        }

        var imageOptions: PHImageRequestOptions {
            let request = PHImageRequestOptions()
            request.isNetworkAccessAllowed = false
            request.isSynchronous = true
            request.deliveryMode = .fastFormat
            request.resizeMode = .exact
            return request
        }

        /// Synchronous PhotoKit requests run off the main actor and yield one local rendition.
        func image(_ item: FileItem, maxSide: Int) async -> FileImage? {
            guard !Task.isCancelled, let asset = asset(item) else { return nil }
            return autoreleasepool {
                let result = Mutex<FileImage?>(nil)
                let size = CGSize(width: maxSide, height: maxSide)
                PHImageManager.default().requestImage(
                    for: asset, targetSize: size, contentMode: .aspectFit, options: imageOptions
                ) { image, _ in
                    guard let pixels = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                    result.withLock { $0 = FileImage(pixels: pixels) }
                }
                return result.withLock { $0 }
            }
        }

        func link(_ item: FileItem) async -> URL? {
            guard current(item),
                let album = PHAssetCollection.fetchAssetCollections(
                    with: .smartAlbum, subtype: .smartAlbumUserLibrary, options: nil
                ).firstObject
            else { return nil }
            return item.photoLink(album: album.localIdentifier)
        }

        func observe(_ changed: @escaping @Sendable () -> Void) -> AnyObject? {
            authorized ? PhotoChanges(changed) : nil
        }
    }

    private final class PhotoChanges {
        private final class Listener: NSObject, PHPhotoLibraryChangeObserver {
            let changed: @Sendable () -> Void
            init(_ changed: @escaping @Sendable () -> Void) { self.changed = changed }
            func photoLibraryDidChange(_ changeInstance: PHChange) { changed() }
        }

        private let listener: Listener
        init(_ changed: @escaping @Sendable () -> Void) {
            listener = Listener(changed)
            PHPhotoLibrary.shared().register(listener)
        }
        deinit { PHPhotoLibrary.shared().unregisterChangeObserver(listener) }
    }
#endif
