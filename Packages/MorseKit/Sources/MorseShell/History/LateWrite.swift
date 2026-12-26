/// A history write that waits for the event under way to finish. Encoding a full history takes long
/// enough to hold up the mic when dictation interrupts a task.
/// `write` reads history when it runs, so whatever was cleared in between stays cleared.
@MainActor
public final class LateWrite {
    private var write: (@MainActor () -> Void)?

    public init() {}

    public func schedule(_ write: @escaping @MainActor () -> Void) {
        let waiting = self.write != nil
        self.write = write
        if !waiting { Task { flush() } }
    }

    /// Writes now if a write is waiting: the app is about to quit.
    public func flush() {
        let due = write
        write = nil
        due?()
    }
}
