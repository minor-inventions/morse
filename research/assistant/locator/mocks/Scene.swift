// The mock windows' building blocks: a flipped canvas, and a scene that records what
// Accessibility would list and each test's true rect (main.swift draws the scenes).
import AppKit

/// Where the window sits on screen, in points.
let window = CGRect(x: 120, y: 64, width: 1280, height: 800)
/// The picture Morse sends: this many pixels on its longest side.
let longest = 1568.0

/// A flipped view: frames are top-left like Accessibility's.
final class Canvas: NSView {
    var paint: [(CGRect) -> Void] = []
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { for p in paint { p(bounds) } }
}

struct Element: Codable { var id: Int; var role: String; var label: String; var frame: [Double] }
struct Case: Codable {
    var id: String; var source = "mock"; var image: String; var window: [Double]
    var elements: [Element]?; var reference: String; var type: String; var target: [Double]?
}

final class Scene {
    let name: String
    let root = Canvas(frame: CGRect(origin: .zero, size: window.size))
    var elements: [Element] = []
    var cases: [(String, String, CGRect?)] = []
    init(_ name: String, background: NSColor = .windowBackgroundColor) {
        self.name = name
        root.appearance = NSAppearance(named: .aqua)
        root.wantsLayer = true
        root.paint.append { bounds in background.setFill(); bounds.fill() }
    }
    /// Registers what Accessibility would list; returns the frame in screen points.
    @discardableResult func element(_ role: String, _ label: String, _ frame: CGRect) -> CGRect {
        let screen = frame.offsetBy(dx: window.minX, dy: window.minY)
        elements.append(Element(id: elements.count + 1, role: role, label: label,
            frame: [screen.minX, screen.minY, screen.width, screen.height]))
        return screen
    }
    @discardableResult func add(_ view: NSView, _ role: String, _ label: String) -> CGRect {
        root.addSubview(view)
        return element(role, label, view.frame)
    }
    @discardableResult func button(_ title: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 90) -> CGRect {
        let b = NSButton(title: title, target: nil, action: nil)
        b.bezelStyle = .rounded
        b.frame = CGRect(x: x, y: y, width: w, height: 28)
        return add(b, "Button", title)
    }
    @discardableResult func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, size: CGFloat = 13,
        bold: Bool = false, role: String? = "StaticText", color: NSColor = .labelColor) -> CGRect {
        let l = NSTextField(labelWithString: text)
        l.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        l.textColor = color
        let height = ceil(size * 1.3)
        l.frame = CGRect(x: x, y: y, width: w, height: height)
        if let role { return add(l, role, text) }
        root.addSubview(l)
        return l.frame.offsetBy(dx: window.minX, dy: window.minY)
    }
    /// Text drawn as pixels only, as in a web page or terminal Accessibility can't read
    /// line by line. Returns each line's rect in screen points.
    func drawn(_ text: String, at point: CGPoint, font: NSFont, color: NSColor = .labelColor) -> CGRect {
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = string.size()
        root.paint.append { _ in string.draw(at: point) }
        return CGRect(origin: point, size: size).offsetBy(dx: window.minX, dy: window.minY)
    }
    /// The rect of `part` inside a line drawn by `drawn`.
    func part(_ part: String, of line: String, at point: CGPoint, font: NSFont) -> CGRect {
        let range = (line as NSString).range(of: part)
        precondition(range.location != NSNotFound, "\(part) not in \(line)")
        let before = NSAttributedString(string: (line as NSString).substring(to: range.location), attributes: [.font: font]).size().width
        let size = NSAttributedString(string: part, attributes: [.font: font]).size()
        return CGRect(x: point.x + before, y: point.y, width: size.width, height: size.height)
            .offsetBy(dx: window.minX, dy: window.minY)
    }
    func test(_ reference: String, _ type: String, _ target: CGRect?) { cases.append((reference, type, target)) }
    func fill(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 0) {
        root.paint.append { _ in color.setFill(); NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill() }
    }
}

