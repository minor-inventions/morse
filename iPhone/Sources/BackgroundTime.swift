@preconcurrency import BackgroundTasks
import UIKit

/// Keeps Morse running while another app is in front. iOS gives any app about 30 seconds. The testing
/// service can lift that. If it won't, a continued task lasts longer, and iOS shows it with its own stop button.
@MainActor final class BackgroundTime {
    private var lease = UIBackgroundTaskIdentifier.invalid
    private var task: BGContinuedProcessingTask?
    private var ended = false
    /// The testing service is keeping Morse running.
    var unlimited = false
    private let expired: (String) -> Void

    init(_ name: String = "Morse command", expired: @escaping (String) -> Void) {
        self.expired = expired
        lease = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.task == nil, !self.unlimited {
                    self.expired("iOS gave Morse only a short time in the background. Check how far it got.")
                }
                self.release()
            }
        }
    }

    /// Asks for a continued task. iOS accepts it before it starts it, and only while Morse is in front,
    /// so this waits for it to start.
    func extend(_ subtitle: String = "Working on your command") async {
        let id = "\(Bundle.main.bundleIdentifier ?? "").command.\(UUID().uuidString)"
        let known = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, !self.ended, let task = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: true)
                    return
                }
                self.task = task
                task.progress.totalUnitCount = 400
                task.expirationHandler = { [weak self] in
                    Task { @MainActor in self?.expired("Stopped before it finished. Check how far it got.") }
                }
            }
        }
        guard known else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: id, title: "Morse", subtitle: subtitle)
        request.strategy = .fail
        do {
            if #available(iOS 27, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
        } catch { return }
        for _ in 0..<40 where task == nil && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func show(_ step: String) { task?.updateTitle("Morse", subtitle: step) }

    /// iOS ends a continued task that doesn't report progress.
    func advance() {
        guard let progress = task?.progress, progress.completedUnitCount < progress.totalUnitCount - 1 else { return }
        progress.completedUnitCount += 1
    }

    func end() {
        ended = true
        task?.setTaskCompleted(success: true)
        task = nil
        release()
    }

    private func release() {
        if lease != .invalid { UIApplication.shared.endBackgroundTask(lease) }
        lease = .invalid
    }
}
