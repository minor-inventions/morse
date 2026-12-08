import AppKit
import Synchronization

/// What happens to the clipboard after a password paste (docs/security/threat-model.md,
/// section 2). An ordinary dictation stays on the clipboard, so ⌘V pastes it again. A
/// password never does: what was there before goes back.
///
/// Putting it back too early is the danger: an app that reads the clipboard late, after
/// the old contents are back, pastes those instead. So the password goes on the clipboard
/// as a promise (`PromisedText`), and Morse learns the moment something first reads it.
/// The old clipboard goes back a little after that read, never sooner than `earliest`, and
/// after `latest` if nothing reads it at all. When the old clipboard is itself a password
/// (an item marked concealed), the clipboard is cleared instead, so a late read can never
/// paste one password where another was meant to go.
public enum ClipboardRestore {
    /// Never sooner than this after ⌘V.
    public static let earliest: Duration = .milliseconds(500)
    /// After the first read, room for the app to finish with the clipboard.
    public static let afterRead: Duration = .milliseconds(250)
    /// When nothing has read it by now, the paste didn't land anywhere that reads
    /// the clipboard: the password comes off anyway.
    public static let latest: Duration = .seconds(3)

    public enum Decision: Equatable, Sendable {
        /// Check again after this long.
        case wait(Duration)
        /// Put the user's clipboard from before back now.
        case restore
        /// Empty the clipboard now: what was there before was a password.
        case clear
        /// Leave it: the user copied something new since.
        case leave
    }

    /// - Parameters:
    ///   - sincePaste: time since ⌘V was sent.
    ///   - firstRead: when, after ⌘V, something first read the password; nil if nothing has.
    ///   - savedConcealed: the clipboard from before holds an item marked concealed.
    ///   - changed: the clipboard changed since Morse wrote the password.
    public static func decide(
        sincePaste: Duration, firstRead: Duration?, savedConcealed: Bool, changed: Bool
    ) -> Decision {
        if changed { return .leave }
        let due = firstRead.map { max(earliest, $0 + afterRead) } ?? latest
        guard sincePaste >= due else { return .wait(due - sincePaste) }
        return savedConcealed ? .clear : .restore
    }

    /// Whether a saved clipboard holds something a password manager marked concealed.
    public static func isConcealed(_ saved: [[NSPasteboard.PasteboardType: Data]]) -> Bool {
        saved.contains { $0[Inserter.concealed] != nil }
    }
}

/// A password on the clipboard as a promise: macOS asks Morse for the text when an app
/// reads it, so Morse knows when that happened. Holds the text until then. Safe from any
/// thread: the text never changes, and the read time is behind a lock.
final class PromisedText: NSObject, NSPasteboardItemDataProvider, Sendable {
    let text: String
    private let pasted: ContinuousClock.Instant
    private let read = Mutex<ContinuousClock.Instant?>(nil)

    init(_ text: String, pasted: ContinuousClock.Instant = .now) {
        self.text = text
        self.pasted = pasted
    }

    /// How long after ⌘V something first read the text, or nil if nothing has.
    var firstRead: Duration? {
        read.withLock { $0.map { pasted.duration(to: $0) } }
    }

    func pasteboard(
        _ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
    ) {
        read.withLock { if $0 == nil { $0 = .now } }
        item.setString(text, forType: type)
    }
}
