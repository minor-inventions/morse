import Foundation

extension UserDefaults {
    /// Calls `change` on the main actor soon after any setting changes. Never `queue: .main`: the thread that
    /// changed it would wait for the main one, which may be waiting for that thread (`HistoryWriter.invalidate`).
    public func onChange(_ change: @escaping @MainActor @Sendable () -> Void) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: self, queue: nil
        ) { _ in Task { @MainActor in change() } }
    }
}
