import AppKit

/// The window Morse works in, as the window server has it now: its frame and the windows
/// above it. Read from the window list, which names and places windows and never their
/// content. Global points, top-left origin.
public struct TrackedWindow: Equatable, Sendable {
    public var id: Int
    public var frame: CGRect
    /// Ordinary windows of any app (not Morse's own) in front of it, overlapping it or not.
    public var covers: [CGRect]

    public init(id: Int, frame: CGRect, covers: [CGRect] = []) {
        self.id = id
        self.frame = frame
        self.covers = covers
    }
}

public enum WindowList {
    /// One ordinary on-screen window, front to back.
    public struct Entry: Equatable, Sendable {
        public var id: Int
        public var pid: Int32
        public var frame: CGRect

        public init(id: Int, pid: Int32, frame: CGRect) {
            self.id = id
            self.pid = pid
            self.frame = frame
        }
    }

    /// The window of `pid` at `frame` (as Accessibility gave it), else that app's window
    /// overlapping it most, else its front window.
    public static func find(pid: Int32, frame: CGRect?, in list: [Entry]) -> Int? {
        let own = list.filter { $0.pid == pid }
        guard let frame else { return own.first?.id }
        if let same = own.first(where: { close($0.frame, frame) }) { return same.id }
        let overlaps = own.map { ($0.id, ArrowGeometry.area($0.frame.intersection(frame))) }.filter { $0.1 > 0 }
        return overlaps.max { $0.1 < $1.1 }?.0 ?? own.first?.id
    }

    /// The window a pointer step at `point` lands in when that's outside `planned`, the window
    /// it was planned on: the front one under it (a second window in the same picture).
    public static func landing(_ point: CGPoint, outside planned: CGRect?, in list: [Entry]) -> Entry? {
        guard let planned, !planned.insetBy(dx: -2, dy: -2).contains(point) else { return nil }
        return list.first { $0.frame.contains(point) }
    }

    /// Window `id` and what's in front of it, or nil when it's no longer on screen (closed,
    /// minimised, on another Space).
    public static func track(_ id: Int, in list: [Entry]) -> TrackedWindow? {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        return TrackedWindow(id: id, frame: list[index].frame, covers: list[..<index].map(\.frame))
    }

    static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 4 && abs(a.minY - b.minY) <= 4 && abs(a.width - b.width) <= 4
            && abs(a.height - b.height) <= 4
    }

    /// Ordinary windows on screen now, front to back: layer 0, not clear, not Morse's own.
    public static func now() -> [Entry] {
        let raw =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return entries(raw, ours: getpid())
    }

    static func entries(_ raw: [[String: Any]], ours: Int32) -> [Entry] {
        raw.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != ours,
                let id = info[kCGWindowNumber as String] as? Int,
                let bounds = info[kCGWindowBounds as String] as? [String: Any],
                let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                frame.width > 1, frame.height > 1, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            return Entry(id: id, pid: pid, frame: frame)
        }
    }
}
