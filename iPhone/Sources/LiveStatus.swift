import ActivityKit
import MorseCompanion
import UIKit

/// Local display only. Listening and automation work even if Live Activities are disabled.
@MainActor
final class LiveStatus {
    typealias State = MorseActivity.ContentState
    var folds = false
    private var id: String?
    private var pending: Task<Void, Never>?

    init() {
        // A previous process may have exited during a command.
        for id in Activity<MorseActivity>.activities.map(\.id) {
            Task { await Self.finish(id, state: .stopped) }
        }
    }

    func show(_ state: State, staleAfter: TimeInterval = 60) {
        let content = ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(staleAfter))
        guard let id else {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            self.id = try? Activity.request(
                attributes: MorseActivity(folds: folds), content: content, pushType: nil
            ).id
            return
        }
        pending = Task { [pending] in
            await pending?.value
            guard !Task.isCancelled else { return }
            await Self.update(id, content: content)
        }
    }

    func updateMeter(_ levels: VoiceLevels) {
        guard id != nil else { return }
        // Skip superseded readings if the system is still applying an older update.
        pending?.cancel()
        show(.listening(levels))
    }

    func end(_ state: State = .stopped) {
        guard let id else { return }
        self.id = nil
        // In Morse the result is already on screen.
        var announcing: String?
        if UIApplication.shared.applicationState != .active {
            switch state {
            case .done(let text), .review(let text): announcing = text
            default: break
            }
        }
        // An app launch can background Morse immediately after this call.
        var lease = UIBackgroundTaskIdentifier.invalid
        func release() {
            guard lease != .invalid else { return }
            UIApplication.shared.endBackgroundTask(lease)
            lease = .invalid
        }
        let ending = Task { [pending] in
            defer { release() }
            await pending?.value
            await Self.finish(id, state: state, announcing: announcing)
        }
        lease = UIApplication.shared.beginBackgroundTask(withName: "Morse status") {
            ending.cancel()
            release()
        }
        pending = nil
    }

    // ActivityKit handles are non-Sendable. Resolve each on its own executor.
    private nonisolated static func update(_ id: String, content: ActivityContent<State>) async {
        let activity = Activity<MorseActivity>.activities.first { $0.id == id }
        await activity?.update(content)
    }

    private nonisolated static func finish(_ id: String, state: State, announcing: String? = nil) async {
        let activity = Activity<MorseActivity>.activities.first { $0.id == id }
        let content = ActivityContent(state: state, staleDate: nil)
        if let announcing, !Task.isCancelled {
            // An ended activity leaves the Dynamic Island at once. Open it with the result first.
            await activity?.update(
                content, alertConfiguration: AlertConfiguration(title: "Morse", body: "\(announcing)", sound: .default))
            try? await Task.sleep(for: .seconds(6))
        }
        let policy: ActivityUIDismissalPolicy = state == .stopped ? .immediate : .after(.now.addingTimeInterval(60))
        await activity?.end(content, dismissalPolicy: policy)
    }
}
