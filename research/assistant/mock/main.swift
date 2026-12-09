// Renders a mock Mac window offscreen with real AppKit controls and writes
// mock.png plus elements.json (each control's label and frame, top-left origin, pixels).
// No window is shown and no screen is captured.
import AppKit
let W: CGFloat = 1440, H: CGFloat = 900
let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
root.appearance = NSAppearance(named: .aqua); NSAppearance.current = NSAppearance(named: .aqua); root.wantsLayer = true; root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
var elements: [[String: Any]] = []
func add(_ v: NSView, _ role: String, _ label: String) {
  root.addSubview(v)
  let f = v.frame
  elements.append(["role": role, "label": label, "x": Int(f.minX), "y": Int(H - f.maxY), "w": Int(f.width), "h": Int(f.height)])
}
func button(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 90) { let b = NSButton(title: t, target: nil, action: nil); b.bezelStyle = .rounded; b.frame = NSRect(x: x, y: H - y - 28, width: w, height: 28); add(b, "button", t) }
func label(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, size: CGFloat = 13, bold: Bool = false) { let l = NSTextField(labelWithString: t); l.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size); l.frame = NSRect(x: x, y: H - y - size*1.6, width: w, height: size*1.6); add(l, "text", t) }
// Sidebar
let side = NSBox(frame: NSRect(x: 0, y: 0, width: 220, height: H - 52)); side.boxType = .custom; side.fillColor = NSColor(white: 0.93, alpha: 1); side.borderWidth = 0; root.addSubview(side)
label("Projects", 16, 70, 180, bold: true)
for (i, n) in ["morse", "website", "notes", "experiments"].enumerated() { label(n, 28, 100 + CGFloat(i)*26, 170) }
label("Tags", 16, 230, 180, bold: true)
for (i, n) in ["design", "research", "bugs"].enumerated() { label(n, 28, 260 + CGFloat(i)*26, 170) }
// Toolbar
let bar = NSBox(frame: NSRect(x: 0, y: H - 52, width: W, height: 52)); bar.boxType = .custom; bar.fillColor = NSColor(white: 0.97, alpha: 1); bar.borderWidth = 0; root.addSubview(bar)
label("Quarterly report — Draft", 600, 14, 300, size: 14, bold: true)
button("Share", 1130, 12); button("Export…", 1230, 12); button("Save", 1330, 12, 90)
let search = NSSearchField(frame: NSRect(x: 240, y: H - 40, width: 220, height: 26)); search.placeholderString = "Search"; add(search, "search field", "Search")
// Document
label("Q3 summary", 260, 80, 600, size: 22, bold: true)
let body = ["Revenue grew 18% over Q2, driven by the new team plan.", "Churn fell to 2.1%, the lowest since launch.", "Support tickets rose 30% after the September release.", "Next quarter: ship offline mode and reduce ticket volume."]
for (i, t) in body.enumerated() { label("• " + t, 260, 130 + CGFloat(i)*30, 760, size: 15) }
// Settings panel
label("Export settings", 1100, 80, 300, size: 15, bold: true)
let pop = NSPopUpButton(frame: NSRect(x: 1100, y: H - 140, width: 220, height: 26)); pop.addItems(withTitles: ["Format: PDF", "Format: Word"]); add(pop, "popup", "Format: PDF")
let cb1 = NSButton(checkboxWithTitle: "Include comments", target: nil, action: nil); cb1.frame = NSRect(x: 1100, y: H - 180, width: 220, height: 22); add(cb1, "checkbox", "Include comments")
let cb2 = NSButton(checkboxWithTitle: "Password protect", target: nil, action: nil); cb2.frame = NSRect(x: 1100, y: H - 210, width: 220, height: 22); cb2.state = .on; add(cb2, "checkbox", "Password protect")
let slider = NSSlider(value: 70, minValue: 0, maxValue: 100, target: nil, action: nil); slider.frame = NSRect(x: 1100, y: H - 260, width: 220, height: 24); add(slider, "slider", "Image quality")
label("Image quality", 1100, 210, 200)
// A small bar chart drawn as boxes
label("Revenue by month", 260, 300, 300, size: 15, bold: true)
for (i, v) in [120, 160, 150, 210, 240, 260].enumerated() { let b = NSBox(frame: NSRect(x: 280 + CGFloat(i)*70, y: H - 600, width: 44, height: CGFloat(v))); b.boxType = .custom; b.fillColor = .systemBlue; b.borderWidth = 0; root.addSubview(b); label(["Apr","May","Jun","Jul","Aug","Sep"][i], 285 + CGFloat(i)*70, 604, 50) }
button("Delete draft", 260, 820, 120)
let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
root.cacheDisplay(in: root.bounds, to: rep)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "mock.png"))
let data = try! JSONSerialization.data(withJSONObject: elements, options: [.prettyPrinted])
try! data.write(to: URL(fileURLWithPath: "elements.json"))
print("wrote mock.png", rep.pixelsWide, "x", rep.pixelsHigh, "and", elements.count, "elements")
