import AppKit
import MorseContext
import MorseCore
import ScreenCaptureKit
import Synchronization
import VideoToolbox

/// A short window stream for the gap between action and observation. Only its latest grey
/// grid survives the callback. The planner still gets a fresh, filtered display and controls
/// from MacObserver, so a menu, a sheet or a different app is visible on the next turn.
final class WindowWatch: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private struct State {
        var last: Glance?
        var stopped = false
    }
    private let state = Mutex(State())
    private var latest: Glance? { state.withLock { $0.stopped ? nil : $0.last } }

    /// A selection panel can sit above TextEdit's focused document at the same window level.
    /// Only for settling, match the unique window at the focused Accessibility frame.
    static func focused(
        pid: Int32, frame: CGRect, among windows: [CuaWindowRef] = MacWindows().visible
    ) -> CuaWindowRef? {
        let matches = windows.filter { $0.pid == pid && $0.bounds == frame }
        guard matches.count == 1, let window = matches.first, !window.isPrivate else { return nil }
        // The reference crop includes panels above the document. An isolated frame
        // would mistake their absence for the change we are waiting to see.
        let above = windows.prefix { $0.id != window.id }
        return above.contains { $0.bounds.intersects(frame) } ? nil : window
    }

    static func settle(
        _ target: CuaWindowRef, after seen: Sight, observer: MacObserver, since start: ContinuousClock.Instant
    ) async -> Bool {
        guard !Task.isCancelled, !target.isPrivate, target.pid == seen.pid, ScreenFrame.isAllowed,
            let jpeg = seen.frame, let geometry = seen.geometry, geometry.display.contains(target.bounds),
            let crop = geometry.pixelRect(of: target.bounds), let before = Glance(jpeg: jpeg, crop: crop),
            (try? await observer.check()) != nil,
            let available = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
            !Task.isCancelled, ContinuousClock.now - start < Settle.longest,
            let window = available.windows.first(where: {
                $0.windowID == target.id && $0.owningApplication?.processID == target.pid && $0.frame == target.bounds
            }), focused(pid: target.pid, frame: target.bounds) == target,
            await Self.current(target, observer), !Task.isCancelled
        else { return false }

        let watch = WindowWatch()
        let config = SCStreamConfiguration()
        let scale = min(1, 256 / max(target.bounds.width, target.bounds.height))
        config.width = max(1, Int((target.bounds.width * scale).rounded()))
        config.height = max(1, Int((target.bounds.height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.minimumFrameInterval = CMTime(value: 1, timescale: 20)
        let stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: watch)
        do {
            try stream.addStreamOutput(
                watch, type: .screen, sampleHandlerQueue: DispatchQueue(label: "fyi.savi.morse.watch"))
            guard !Task.isCancelled, ContinuousClock.now - start < Settle.longest else { return false }
        } catch { return false }

        let capture = Mutex(stream)
        return await watch.capturing(
            start: { ready in
                capture.withLock { stream in
                    // Cancellation may have already stopped the idle stream under this lock.
                    guard !Task.isCancelled else { return ready(false) }
                    stream.startCapture { ready($0 == nil) }
                }
            },
            stop: { done in capture.withLock { $0.stopCapture { _ in done() } } }
        ) {
            await watch.sample(target, observer, before, start)
        }
    }

    /// Cancel even when capture startup or an Accessibility read is suspended. A late
    /// successful start needs a second stop if the first came before the stream was ready.
    func capturing(
        start: (@escaping @Sendable (Bool) -> Void) -> Void,
        stop: @Sendable (@escaping @Sendable () -> Void) -> Void,
        sample: () async -> Bool
    ) async -> Bool {
        let (stopped, completion) = AsyncStream<Void>.makeStream()
        let stopping = Mutex(false)
        @Sendable func finish() {
            discard()
            if stopping.withLock({ already in
                defer { already = true }
                return !already
            }) {
                stop { completion.finish() }
            }
        }
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return false }
            let started = await withCheckedContinuation { ready in
                start { ready.resume(returning: $0) }
            }
            guard started else { return false }
            guard !Task.isCancelled else {
                stop {}
                return false
            }
            let used = await sample()
            finish()
            // Allow Window Server to restore ordering within the same settling budget.
            for await _ in stopped {}
            return used
        } onCancel: {
            finish()
        }
    }

    private func sample(
        _ target: CuaWindowRef, _ observer: MacObserver, _ before: Glance, _ start: ContinuousClock.Instant
    ) async -> Bool {
        // A missing first frame, a stopped stream or a change of target falls back to
        // display glances with whatever remains of the same settling budget.
        let ready = min(start + Settle.longest, ContinuousClock.now + .milliseconds(200))
        while latest == nil && !Task.isCancelled && ContinuousClock.now < ready {
            do { try await Task.sleep(for: .milliseconds(10)) } catch { break }
        }
        var valid = latest != nil && !Task.isCancelled
        if valid {
            // End the capture immediately when validation fails. Only the display fallback
            // may wait for missing glances after the stream has stopped.
            await Settle.wait(from: before, clock: RealSleeper(), since: start, missingDelay: .zero) {
                guard !Task.isCancelled, await Self.current(target, observer), let frame = latest else {
                    valid = false
                    return nil
                }
                return frame
            }
        }
        return valid
    }

    private static func current(_ target: CuaWindowRef, _ observer: MacObserver) async -> Bool {
        guard (try? await observer.check()) != nil, await FrontApp.current()?.pid == target.pid,
            ScreenReader.windowFrame(pid: target.pid) == target.bounds
        else { return false }
        // ScreenCaptureKit can put another layer-zero window above the one it captures.
        // Match the original ID, owner and frame, independent of that temporary ordering.
        return MacWindows().contains(target)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        discard()
    }

    private func discard() {
        state.withLock { $0 = State(last: nil, stopped: true) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !state.withLock({ $0.stopped }) else { return }
        var image: CGImage?
        guard
            let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], info.first?[.status] as? Int == SCFrameStatus.complete.rawValue,
            let buffer = sample.imageBuffer,
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) == noErr,
            let image, let grid = Glance(image)
        else { return }
        state.withLock { if !$0.stopped { $0.last = grid } }
    }
}
