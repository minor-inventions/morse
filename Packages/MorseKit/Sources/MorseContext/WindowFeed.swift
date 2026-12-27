import AppKit
import ScreenCaptureKit
import Synchronization

/// A live picture of one window, for the Do peek (docs/design/marks.md, "The live peek").
///
/// The rules it keeps (docs/guide.md, Privacy): it captures only the window it's given
/// (`SCContentFilter(desktopIndependentWindow:)`), never a password manager's or Morse's own,
/// only while a Do run asks for it, and stops the moment `stop()` is called. Each frame is
/// handed to the main thread as the IOSurface the window server drew it into, at the size the
/// peek shows it, and nothing else holds it: it's never converted, written to disk, logged,
/// traced or sent to a model. The planner's own picture (`ScreenFrame`) is separate.
/// Needs Screen Recording, which this never asks for.
public final class WindowFeed: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private struct State {
        var stream: Running?
        var stopped = false
        /// A frame is on its way to the main thread: newer ones are dropped until it lands.
        var pending = false
    }
    private let state = Mutex(State())
    private let deliver: @MainActor @Sendable (IOSurfaceRef) -> Void
    private let queue = DispatchQueue(label: "fyi.savi.morse.peek", qos: .userInitiated)

    /// How often the peek's picture can change. A glance, not a video: fast enough to follow
    /// the cursor's work, slow enough to cost little.
    public static let framesPerSecond = 15

    private init(deliver: @escaping @MainActor @Sendable (IOSurfaceRef) -> Void) {
        self.deliver = deliver
    }

    /// Starts a feed of window `id` (owned by `pid`) at `pixels`, calling `frame` on the main
    /// thread with each new picture. Returns at once; frames start when ScreenCaptureKit is
    /// ready, or never: without Screen Recording, for a private app's window, or for a window
    /// ScreenCaptureKit can't find.
    @MainActor
    public static func start(
        window id: Int, pid: Int32, pixels: CGSize, frame: @escaping @MainActor @Sendable (IOSurfaceRef) -> Void
    ) -> WindowFeed {
        let feed = WindowFeed(deliver: frame)
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        guard ScreenFrame.isAllowed, let bundle, !ScreenFrame.excludesFromCapture(bundle) else {
            feed.stop()
            return feed
        }
        Task.detached(priority: .userInitiated) { await feed.open(id: id, pid: pid, pixels: pixels) }
        return feed
    }

    /// Stops capturing now. No frame reaches the main thread after this returns.
    public func stop() {
        let stream = state.withLock { state -> SCStream? in
            state.stopped = true
            defer { state.stream = nil }
            return state.stream?.stream
        }
        stream?.stopCapture { _ in }
    }

    private func open(id: Int, pid: Int32, pixels: CGSize) async {
        // Windows on another Space are in the list too, though they may send no frames.
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false),
            let window = content.windows.first(where: {
                Int($0.windowID) == id && $0.owningApplication?.processID == pid
            }),
            !state.withLock({ $0.stopped })
        else { return }
        let config = SCStreamConfiguration()
        config.width = max(1, Int(pixels.width.rounded()))
        config.height = max(1, Int(pixels.height.rounded()))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.capturesAudio = false
        config.preservesAspectRatio = true
        config.queueDepth = 3
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
        let stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: self)
        do { try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue) } catch { return }
        let started = state.withLock { state -> Bool in
            guard !state.stopped else { return false }
            state.stream = Running(stream: stream)
            return true
        }
        guard started else { return }
        do {
            try await stream.startCapture()
        } catch {
            stop()
            return
        }
        // Stopped while it started: stop the stream that just began.
        if state.withLock({ $0.stopped }) { try? await stream.stopCapture() }
    }

    public func stream(_ stream: SCStream, didStopWithError error: any Error) {
        state.withLock {
            $0.stopped = true
            $0.stream = nil
        }
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
            let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], info.first?[.status] as? Int == SCFrameStatus.complete.rawValue,
            let buffer = sample.imageBuffer, CVPixelBufferGetIOSurface(buffer) != nil
        else { return }
        let send = state.withLock { state -> Bool in
            guard !state.stopped, !state.pending else { return false }
            state.pending = true
            return true
        }
        guard send else { return }
        let frame = Surface(buffer)
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                let live = state.withLock { state -> Bool in
                    state.pending = false
                    return !state.stopped
                }
                // The buffer stays held until the layer has the surface, which then keeps it out
                // of ScreenCaptureKit's pool until the next frame replaces it.
                if live, let surface = CVPixelBufferGetIOSurface(frame.buffer)?.takeUnretainedValue() {
                    deliver(surface)
                }
            }
        }
    }

    /// The stream, shared between the start and `stop()` under the lock.
    private struct Running: @unchecked Sendable {
        // @unchecked: SCStream isn't Sendable; `state`'s Mutex guards it, and only its
        // thread-safe start and stop calls are made, never under the lock.
        let stream: SCStream
    }

    /// A frame's pixel buffer, carried to the main thread. Holding the buffer, not just its
    /// surface, keeps ScreenCaptureKit from drawing a newer frame into it on the way.
    private struct Surface: @unchecked Sendable {
        // @unchecked: handed over once, from the sample queue to the main queue; the sample
        // queue keeps no reference, and nothing writes the pixels after the frame completes.
        let buffer: CVPixelBuffer
        init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
    }
}
