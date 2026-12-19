import Foundation

#if os(macOS)
    import CoreServices

    /// Directory events are batched by macOS. Never retain the event history or watch the entire home.
    final class FolderEvents {
        private let stream: FSEventStreamRef

        private final class Listener: Sendable {
            let receive: @Sendable ([URL]?) -> Void
            init(_ receive: @escaping @Sendable ([URL]?) -> Void) { self.receive = receive }
        }

        init?(_ folders: [URL], receive: @escaping @Sendable ([URL]?) -> Void) {
            let listener = Listener(receive)
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(listener).toOpaque(),
                retain: { info in
                    guard let info else { return nil }
                    _ = Unmanaged<Listener>.fromOpaque(info).retain()
                    return info
                },
                release: { info in
                    if let info { Unmanaged<Listener>.fromOpaque(info).release() }
                }, copyDescription: nil)
            let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
                guard let info else { return }
                let listener = Unmanaged<Listener>.fromOpaque(info).takeUnretainedValue()
                let lost = FSEventStreamEventFlags(
                    kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
                if (0..<count).contains(where: { flags[$0] & lost != 0 }) {
                    listener.receive(nil)
                    return
                }
                let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                listener.receive(
                    (0..<count).map {
                        URL(fileURLWithPath: String(cString: names[$0]), isDirectory: true).standardizedFileURL
                    })
            }
            let created = withExtendedLifetime(listener) {
                FSEventStreamCreate(
                    nil, callback, &context, folders.map(\.path) as CFArray,
                    FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.5,
                    FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot))
            }
            guard let created else { return nil }
            FSEventStreamSetDispatchQueue(created, .global(qos: .utility))
            guard FSEventStreamStart(created) else {
                FSEventStreamInvalidate(created)
                FSEventStreamRelease(created)
                return nil
            }
            stream = created
        }

        deinit {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
#endif
