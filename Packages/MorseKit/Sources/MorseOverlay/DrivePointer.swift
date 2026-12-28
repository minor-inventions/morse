import CoreGraphics
import Foundation

/// Only suppress a system arrow that coincides with the visible Drive tip.
/// A successful hide owns exactly one show. Never renew by incrementing the
/// system's hide count, and never depend on a future planner reply to restore it.
@MainActor
final class DrivePointer {
    private let hide: () -> Bool
    private let show: () -> Void
    private var expiry: Task<Void, Never>?

    init(
        hide: @escaping () -> Bool = { CGDisplayHideCursor(CGMainDisplayID()) == .success },
        show: @escaping () -> Void = { _ = CGDisplayShowCursor(CGMainDisplayID()) }
    ) {
        self.hide = hide
        self.show = show
    }

    func cover(for duration: Duration = .milliseconds(900)) {
        guard expiry != nil || hide() else { return }
        expiry?.cancel()
        expiry = Task { [self] in
            do { try await Task.sleep(for: duration) } catch { return }
            restore()
        }
    }

    func restore() {
        guard let expiry else { return }
        self.expiry = nil
        expiry.cancel()
        show()
    }
}
