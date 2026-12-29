import AppKit
import MorseContext

/// A window the driver can act in.
public struct CuaWindowRef: Sendable, Equatable {
    public var pid: Int32
    /// The window server's number, which the driver calls `window_id`.
    public var id: Int
    /// Global points.
    public var bounds: CGRect
    /// A password manager's or Morse's: never read, captured or acted on.
    public var isPrivate: Bool

    public init(pid: Int32, id: Int, bounds: CGRect, isPrivate: Bool = false) {
        self.pid = pid
        self.id = id
        self.bounds = bounds
        self.isPrivate = isPrivate
    }

    func arguments(_ more: CuaWire.Object) -> CuaWire.Object {
        CuaInput.background(more.merging(["pid": pid, "window_id": id]) { $1 })
    }
}

/// How a window's global points map into the driver's picture of it.
struct CuaFrame: Equatable {
    var bounds: CGRect
    var pixels: CGSize

    /// `point` in the picture's pixels, or nil outside the window. The far edges are outside.
    func pixel(_ point: CGPoint) -> CGPoint? {
        guard bounds.width > 0, bounds.height > 0, point.x >= bounds.minX, point.y >= bounds.minY,
            point.x < bounds.maxX, point.y < bounds.maxY
        else { return nil }
        return CGPoint(
            x: ((point.x - bounds.minX) * pixels.width / bounds.width).rounded(.down),
            y: ((point.y - bounds.minY) * pixels.height / bounds.height).rounded(.down))
    }
}

/// Finds the window under a point, or an app's front window.
public protocol WindowFinder: Sendable {
    /// The ordinary window under `point`, what Background mode acts in.
    func window(at point: CGPoint) -> CuaWindowRef?
    /// Whatever is on top at `point` at any level (a menu, the Dock, a panel), where real
    /// input lands.
    func topmost(at point: CGPoint) -> CuaWindowRef?
    func front(of pid: Int32) -> CuaWindowRef?
    func passesInput(_ window: CuaWindowRef) async -> Bool
}

extension WindowFinder {
    public func passesInput(_ window: CuaWindowRef) async -> Bool { false }
}

/// The window server's list, front to back: the first ordinary window (not a menu, the Dock
/// or this process's own) that contains the point. A password manager's or Morse's window
/// stays in the list, marked private, so nothing reaches the window behind it instead. On top
/// (`topmost`, where Drive's real clicks land) this process's own windows count too, as
/// private, all but those kept out of captures (the pill while Drive mode works, which
/// passes clicks through).
public struct MacWindows: WindowFinder {
    public init() {}

    public func passesInput(_ window: CuaWindowRef) async -> Bool {
        guard window.pid == getpid() else { return false }
        return await MainActor.run {
            NSApp?.window(withWindowNumber: window.id)?.ignoresMouseEvents == true
        }
    }

    public func window(at point: CGPoint) -> CuaWindowRef? {
        Self.window(at: point, in: Self.list, ours: getpid(), isPrivate: Self.isPrivate)
    }

    public func topmost(at point: CGPoint) -> CuaWindowRef? {
        Self.windows(in: Self.list, ours: getpid(), isPrivate: Self.isPrivate, anyLayer: true).first {
            $0.bounds.contains(point)
        }
    }

    var ordinary: [CuaWindowRef] {
        Self.windows(in: Self.list, ours: getpid(), isPrivate: Self.isPrivate)
    }

    public func front(of pid: Int32) -> CuaWindowRef? {
        ordinary.first { $0.pid == pid }
    }

    package func contains(_ target: CuaWindowRef) -> Bool {
        guard let id = CGWindowID(exactly: target.id),
            let entries = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
            entries.first?[kCGWindowIsOnscreen as String] as? Bool == true
        else { return false }
        return Self.windows(in: entries, ours: getpid(), isPrivate: Self.isPrivate).contains(target)
    }

    private static var list: [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
    }

    static func isPrivate(_ pid: Int32) -> Bool {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return ScreenPrivacy.passwordManagers.contains(id) || ScreenPrivacy.isMorse(id)
    }

    static func window(
        at point: CGPoint, in list: [[String: Any]], ours: Int32, isPrivate: (Int32) -> Bool = { _ in false }
    ) -> CuaWindowRef? {
        windows(in: list, ours: ours, isPrivate: isPrivate).first { $0.bounds.contains(point) }
    }

    /// Ordinary windows (or with `anyLayer`, every window), front to back, never a clear or
    /// empty one. This process's own are left out of ordinary ones (Background mode reaches
    /// the app behind them, as the picture shows it); with `anyLayer` they're private, but
    /// for those kept out of captures, which take no clicks.
    static func windows(
        in list: [[String: Any]], ours: Int32, isPrivate: (Int32) -> Bool = { _ in false }, anyLayer: Bool = false
    ) -> [CuaWindowRef] {
        list.compactMap { info in
            guard anyLayer || info[kCGWindowLayer as String] as? Int == 0,
                let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                pid != ours || anyLayer && info[kCGWindowSharingState as String] as? Int != 0,
                let id = info[kCGWindowNumber as String] as? Int,
                let bounds = info[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                // A clear or empty window (a browser's helper) gets no clicks: it isn't one.
                rect.width > 1, rect.height > 1, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            return CuaWindowRef(pid: pid, id: id, bounds: rect, isPrivate: pid == ours || isPrivate(pid))
        }
    }
}
