import AppKit
import MorseContext
import MorseCore
import MorseLocator
import MorseOverlay
import MorsePipeline

/// Sample only during one screen-aware question. Moving the mouse never takes a click
/// away from the user's app. A completed loop gets immediate feedback in Morse's ink.
@MainActor
final class AskPointer {
    private var gesture = ScreenGesture()
    private let feedback = OverlayCanvas()
    private var sampling: Task<Void, Never>?
    private var snapshot: Task<Void, Never>?
    private var preview: CGRect?

    func start(looking: Task<ScreenReader.Observation?, Never>, front: FrontApp, privacy: TakePrivacy) {
        cancel()
        guard let pid = front.pid else { return }
        sample()
        // A picture can take a moment. Start collecting the gesture before it arrives.
        snapshot = Task { [weak self] in
            let look = await looking.value
            if !Task.isCancelled { self?.observed = look }
        }
        sampling = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(32))
                guard !Task.isCancelled, let self else { return }
                if ticks.isMultiple(of: 8) {
                    privacy.refresh()
                    if let observed, let frame = observed.screen.window, !observed.window.isCurrent(at: frame) {
                        return cancel()
                    }
                }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, !privacy.privateScreen
                else { return cancel() }
                ticks += 1
                sample()
                if case .circle(let box) = gesture.focus, let observed, preview == nil {
                    guard ScreenFocus.allows(box, on: observed.screen) else { continue }
                    preview = box
                    feedback.draw([Placed(.circle, box)])
                } else if case .point = gesture.focus, preview != nil {
                    feedback.clear()
                    preview = nil
                }
            }
        }
    }

    private var observed: ScreenReader.Observation?

    private func sample() {
        if let point = CGEvent(source: nil)?.location { gesture.add(point) }
    }

    func cancel() {
        sampling?.cancel()
        sampling = nil
        snapshot?.cancel()
        snapshot = nil
        gesture = ScreenGesture()
        observed = nil
        if preview != nil { feedback.clear() }
        preview = nil
    }

    var focus: ScreenGesture.Focus? { gesture.focus }

    func focused(_ looking: Task<ScreenReader.Observation?, Never>?, final: Bool = false) -> Task<
        ScreenReader.Observation?, Never
    >? {
        guard let looking else { return nil }
        let focus = gesture.focus
        return Task.detached {
            await withTaskCancellationHandler {
                guard var look = await looking.value, !Task.isCancelled else { return nil }
                look.screen = ScreenFocus.applying(focus, to: look.screen)
                return look
            } onCancel: {
                // An early guess borrows the same look. Only the final take owns it.
                if final { looking.cancel() }
            }
        }
    }
}
