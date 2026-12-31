import AppKit
import ApplicationServices
import MorseContext
import ScreenCaptureKit

/// Reads the meeting app's window during a call: who is there and who is lit. It presses nothing,
/// and neither the text nor the picture is kept past the look they're for.
struct MeetingWindow: Sendable {
    let platform: MeetingPlatform
    let bundleID: String

    private static let mostNodes = 4_000

    /// The meeting platforms open in a browser's windows, by the address of each window's front tab.
    static func pages(of browser: String) -> Set<String> {
        guard AXIsProcessTrusted() else { return [] }
        var found: Set<String> = []
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: browser) {
            for window in windows(of: app.processIdentifier) {
                guard let address = ScreenReader.string(window, kAXDocumentAttribute), let url = URL(string: address),
                    let platform = MeetingPlatform.page(url)
                else { continue }
                found.insert(platform.id)
            }
        }
        return found
    }

    /// Whether a window shows this call under way, not its lobby. False without Accessibility.
    static func shows(_ call: Call) -> Bool {
        guard AXIsProcessTrusted(), let platform = MeetingPlatform.named(call.platform) else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: call.bundleID).contains { app in
            windows(of: app.processIdentifier).contains { window in
                (platform.isApp(call.bundleID) || shows(platform, window)) && platform.read(tree(of: window)) != nil
            }
        }
    }

    /// Nil when no window shows the call, or Accessibility is off.
    func look() async -> (view: CallView, speaking: [String])? {
        guard AXIsProcessTrusted() else { return nil }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            for window in Self.windows(of: app.processIdentifier) {
                if !platform.isApp(bundleID), !Self.shows(platform, window) { continue }
                guard let view = platform.read(Self.tree(of: window)) else { continue }
                if !view.speaking.isEmpty { return (view, view.speaking) }
                // With one other person there's nothing to tell apart, so no picture is taken.
                guard view.people.count > 2 || !view.people.contains(where: \.isMe), !view.labels.isEmpty,
                    let frame = ScreenReader.frame(of: window),
                    let picture = await Self.picture(pid: app.processIdentifier, frame: frame)
                else { return (view, []) }
                return (view, platform.ring.lit(view.labels, in: picture))
            }
        }
        return nil
    }

    private static func shows(_ platform: MeetingPlatform, _ window: AXUIElement) -> Bool {
        ScreenReader.string(window, kAXDocumentAttribute).flatMap(URL.init).map(platform.isCall) == true
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // A browser describes its pages only once something has asked for its role.
        _ = ScreenReader.string(app, kAXRoleAttribute)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static let keys = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXIdentifierAttribute, kAXURLAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
    ]

    private static func tree(of window: AXUIElement) -> InterfaceTree {
        var tree = InterfaceTree()
        var queue: [(element: AXUIElement, parent: Int?)] = [(window, nil)]
        var next = 0
        let deadline = ContinuousClock.now + .milliseconds(700)
        while next < queue.count, next < mostNodes, ContinuousClock.now < deadline {
            let (element, parent) = queue[next]
            next += 1
            var result: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
                let read = result as? [AnyObject], read.count == keys.count
            else { continue }
            let role = read[0] as? String ?? ""
            // Never what's typed: a chat being written, or a password.
            let typed = ["AXTextField", "AXTextArea", "AXComboBox"].contains(role)
            guard role != kAXSecureTextFieldSubrole, read[1] as? String != kAXSecureTextFieldSubrole else { continue }
            var node = InterfaceNode(parent: parent, role: role)
            node.title = read[2] as? String ?? ""
            node.detail = read[3] as? String ?? ""
            node.value = typed ? "" : read[4] as? String ?? ""
            node.identifier = read[5] as? String ?? ""
            node.url = read[6] as? URL
            node.frame = frame(read[7], read[8])
            let index = tree.add(node)
            if !typed, let children = read[9] as? [AXUIElement] { queue += children.map { ($0, index) } }
        }
        return tree
    }

    private static func frame(_ position: AnyObject, _ size: AnyObject) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
            AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    /// The call's window alone. Nil without Screen Recording, which this never asks for.
    private static func picture(pid: pid_t, frame: CGRect) async -> SpeakingRing.Picture? {
        guard CGPreflightScreenCaptureAccess(),
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
            let window = content.windows.first(where: {
                $0.owningApplication?.processID == pid && abs($0.frame.minX - frame.minX) < 2
                    && abs($0.frame.minY - frame.minY) < 2 && abs($0.frame.width - frame.width) < 2
            })
        else { return nil }
        let settings = SCStreamConfiguration()
        settings.width = Int(window.frame.width)
        settings.height = Int(window.frame.height)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
        else { return nil }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        return SpeakingRing.Picture(
            pixels: pixels, width: image.width, height: image.height,
            scale: Double(image.width) / window.frame.width, window: window.frame)
    }
}
