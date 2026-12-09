// Renders the benchmark's mock windows offscreen with real AppKit controls, and writes
// each window's picture (1568 px wide, what Morse sends), the elements Accessibility would
// list (role, label, frame in points), and the test references with their true rects.
// No window is shown, no screen is captured, no permission is asked for.
//
//   xcrun swiftc -O mocks/*.swift -o /tmp/locator-mocks && /tmp/locator-mocks data
//
// Writes data/mocks/<scene>.png and data/mocks.json (this benchmark's case format).
import AppKit


var scenes: [Scene] = []

// 1. A document app.
do {
    let s = Scene("document")
    s.fill(CGRect(x: 0, y: 0, width: 1280, height: 52), NSColor(white: 0.96, alpha: 1))
    s.fill(CGRect(x: 0, y: 52, width: 220, height: 748), NSColor(white: 0.93, alpha: 1))
    s.label("Quarterly report — Draft", 520, 16, 300, size: 14, bold: true)
    let share = s.button("Share", 980, 12)
    let export = s.button("Export…", 1078, 12)
    s.button("Save", 1176, 12, 90)
    let search = NSSearchField(frame: CGRect(x: 240, y: 13, width: 220, height: 26))
    search.placeholderString = "Search"
    let searchRect = s.add(search, "SearchField", "Search")
    s.label("Projects", 16, 70, 180, bold: true)
    var notes = CGRect.zero
    for (i, n) in ["morse", "website", "notes", "experiments"].enumerated() {
        let r = s.label(n, 28, 100 + CGFloat(i) * 26, 170)
        if n == "notes" { notes = r }
    }
    s.label("Q3 summary", 260, 80, 600, size: 22, bold: true)
    var churn = CGRect.zero
    for (i, t) in ["Revenue grew 18% over Q2, driven by the new team plan.", "Churn fell to 2.1%, the lowest since launch.",
        "Support tickets rose 30% after the September release."].enumerated() {
        let r = s.label("• " + t, 260, 130 + CGFloat(i) * 30, 600, size: 15)
        if i == 1 { churn = r }
    }
    s.label("Export settings", 940, 80, 300, size: 15, bold: true)
    let pop = NSPopUpButton(frame: CGRect(x: 940, y: 112, width: 220, height: 26))
    pop.addItems(withTitles: ["Format: PDF", "Format: Word"])
    let format = s.add(pop, "PopUpButton", "Format: PDF")
    let cb = NSButton(checkboxWithTitle: "Include comments", target: nil, action: nil)
    cb.frame = CGRect(x: 940, y: 152, width: 220, height: 22)
    let comments = s.add(cb, "CheckBox", "Include comments")
    s.label("Image quality", 940, 190, 200)
    let slider = NSSlider(value: 70, minValue: 0, maxValue: 100, target: nil, action: nil)
    slider.frame = CGRect(x: 940, y: 212, width: 220, height: 24)
    let quality = s.add(slider, "Slider", "Image quality")
    let delete = s.button("Delete draft", 260, 740, 120)
    s.test("Export button", "text", export)
    s.test("Share", "text", share)
    s.test("search field", "icon", searchRect)
    s.test("Include comments checkbox", "text", comments)
    s.test("Format menu", "text", format)
    s.test("Delete draft button", "text", delete)
    s.test("Churn fell to 2.1%", "text", churn)
    s.test("Image quality slider", "icon", quality)
    s.test("notes", "text", notes)
    s.test("Print button", "absent", nil)
    scenes.append(s)
}

// 2. A settings window: labels to the left of their fields.
do {
    let s = Scene("settings")
    var tabs: [String: CGRect] = [:]
    for (i, t) in ["General", "Accounts", "Advanced"].enumerated() {
        let b = NSButton(title: t, target: nil, action: nil)
        b.setButtonType(.pushOnPushOff)
        b.bezelStyle = .rounded
        b.state = i == 0 ? .on : .off
        b.frame = CGRect(x: 470 + CGFloat(i) * 115, y: 20, width: 110, height: 28)
        tabs[t] = s.add(b, "RadioButton", t)
    }
    func row(_ title: String, _ value: String, _ y: CGFloat) -> CGRect {
        s.label(title, 300, y + 4, 140)
        let f = NSTextField(string: value)
        f.frame = CGRect(x: 450, y: y, width: 360, height: 24)
        return s.add(f, "TextField", value)
    }
    let name = row("Name:", "Savi Singh", 90)
    let email = row("Email:", "savi@example.com", 130)
    s.label("Appearance:", 300, 184, 140)
    let pop = NSPopUpButton(frame: CGRect(x: 450, y: 180, width: 200, height: 26))
    pop.addItems(withTitles: ["Light", "Dark", "Auto"])
    let theme = s.add(pop, "PopUpButton", "Light")
    let cb = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    cb.frame = CGRect(x: 450, y: 226, width: 240, height: 22)
    let login = s.add(cb, "CheckBox", "Launch at login")
    let cb2 = NSButton(checkboxWithTitle: "Show in menu bar", target: nil, action: nil)
    cb2.frame = CGRect(x: 450, y: 256, width: 240, height: 22)
    s.add(cb2, "CheckBox", "Show in menu bar")
    let reset = s.button("Reset to Defaults", 300, 740, 160)
    let cancel = s.button("Cancel", 1040, 740, 100)
    let apply = s.button("Apply", 1150, 740, 100)
    s.test("Accounts tab", "text", tabs["Accounts"])
    s.test("Name field", "text", name)
    s.test("Email field", "text", email)
    s.test("Appearance menu", "text", theme)
    s.test("Launch at login checkbox", "text", login)
    s.test("Reset to Defaults", "text", reset)
    s.test("Apply button", "text", apply)
    s.test("Cancel", "text", cancel)
    s.test("Sign out button", "absent", nil)
    scenes.append(s)
}

// 3. A terminal: Accessibility gives one text area with everything in it.
do {
    let s = Scene("terminal", background: NSColor(white: 0.1, alpha: 1))
    let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    let lines = [
        "savi@mini morse % git push origin main",
        "git@github.com: Permission denied (publickey).",
        "fatal: Could not read from remote repository.",
        "",
        "Please make sure you have the correct access rights",
        "and the repository exists.",
        "savi@mini morse % swift build",
        "Building for debugging...",
        "Sources/App/Model.swift:42:17: error: cannot find 'recorder' in scope",
        "error: build failed",
        "savi@mini morse % ",
    ]
    var at: [CGPoint] = []
    for (i, line) in lines.enumerated() {
        let p = CGPoint(x: 16, y: 40 + CGFloat(i) * 20)
        at.append(p)
        let color: NSColor = line.contains("error") || line.contains("fatal") ? NSColor(red: 1, green: 0.45, blue: 0.4, alpha: 1) : NSColor(white: 0.9, alpha: 1)
        _ = s.drawn(line, at: p, font: font, color: color)
    }
    s.element("TextArea", String(lines.joined(separator: "\n").prefix(600)), CGRect(x: 0, y: 30, width: 1280, height: 770))
    s.label("morse — zsh — 120×40", 540, 6, 240, size: 12, role: "StaticText", color: NSColor(white: 0.7, alpha: 1))
    s.test("Permission denied", "text", s.part("Permission denied", of: lines[1], at: at[1], font: font))
    s.test("fatal: Could not read from remote repository", "text", s.part("fatal: Could not read from remote repository.", of: lines[2], at: at[2], font: font))
    s.test("cannot find 'recorder' in scope", "text", s.part("cannot find 'recorder' in scope", of: lines[8], at: at[8], font: font))
    s.test("Model.swift:42", "text", s.part("Model.swift:42", of: lines[8], at: at[8], font: font))
    s.test("error: build failed", "text", s.part("error: build failed", of: lines[9], at: at[9], font: font))
    s.test("git push origin main", "text", s.part("git push origin main", of: lines[0], at: at[0], font: font))
    s.test("Connection refused", "absent", nil)
    scenes.append(s)
}

// 4. A web page Accessibility doesn't expose: only the browser's own controls are listed.
do {
    let s = Scene("webpage", background: .white)
    s.fill(CGRect(x: 0, y: 0, width: 1280, height: 50), NSColor(white: 0.95, alpha: 1))
    let back = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")!, target: nil, action: nil)
    back.bezelStyle = .texturedRounded
    back.frame = CGRect(x: 16, y: 12, width: 32, height: 26)
    s.add(back, "Button", "Back")
    let reloadButton = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Reload")!, target: nil, action: nil)
    reloadButton.bezelStyle = .texturedRounded
    reloadButton.frame = CGRect(x: 56, y: 12, width: 32, height: 26)
    let reload = s.add(reloadButton, "Button", "Reload this page")
    let address = NSTextField(string: "acme.dev/pricing")
    address.frame = CGRect(x: 380, y: 12, width: 520, height: 26)
    let addressRect = s.add(address, "TextField", "acme.dev/pricing")
    let nav = NSFont.systemFont(ofSize: 15, weight: .medium)
    var links: [String: CGRect] = [:]
    for (i, t) in ["Product", "Pricing", "Docs", "Blog"].enumerated() {
        links[t] = s.drawn(t, at: CGPoint(x: 560 + CGFloat(i) * 100, y: 80), font: nav, color: NSColor(white: 0.2, alpha: 1))
    }
    s.fill(CGRect(x: 1120, y: 72, width: 100, height: 36), NSColor(white: 0.1, alpha: 1), radius: 8)
    let signIn = s.drawn("Sign in", at: CGPoint(x: 1143, y: 80), font: nav, color: .white)
    let heading = s.drawn("Ship faster with Acme", at: CGPoint(x: 120, y: 200), font: .boldSystemFont(ofSize: 48), color: .black)
    _ = s.drawn("Plans for teams of every size. Start free, upgrade when you need more seats.", at: CGPoint(x: 120, y: 280), font: .systemFont(ofSize: 19), color: NSColor(white: 0.3, alpha: 1))
    s.fill(CGRect(x: 120, y: 340, width: 200, height: 48), NSColor(red: 0.2, green: 0.4, blue: 0.95, alpha: 1), radius: 10)
    let trial = s.drawn("Start free trial", at: CGPoint(x: 156, y: 353), font: .systemFont(ofSize: 17, weight: .semibold), color: .white)
    for (i, (plan, price)) in [("Starter", "$0"), ("Team", "$12"), ("Business", "$29")].enumerated() {
        let x = 120 + CGFloat(i) * 360
        s.fill(CGRect(x: x, y: 460, width: 320, height: 240), NSColor(white: 0.96, alpha: 1), radius: 14)
        _ = s.drawn(plan, at: CGPoint(x: x + 24, y: 484), font: .boldSystemFont(ofSize: 22))
        let p = s.drawn(price + " per seat / month", at: CGPoint(x: x + 24, y: 524), font: .systemFont(ofSize: 17))
        if plan == "Team" { s.test("$12 per seat / month", "text", p) }
    }
    s.test("Pricing link", "text", links["Pricing"])
    s.test("Docs", "text", links["Docs"])
    s.test("Sign in button", "text", signIn)
    s.test("Ship faster with Acme", "text", heading)
    s.test("Start free trial button", "text", trial)
    s.test("Reload button", "icon", reload)
    s.test("address bar", "icon", addressRect)
    s.test("Download button", "absent", nil)
    scenes.append(s)
}

// 5. A save dialog: three buttons, two with "Save" in them.
do {
    let s = Scene("dialog")
    s.fill(CGRect(x: 390, y: 0, width: 500, height: 220), NSColor(white: 0.98, alpha: 1), radius: 12)
    let icon = NSImageView(image: NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Document")!)
    icon.frame = CGRect(x: 420, y: 30, width: 48, height: 48)
    s.add(icon, "Image", "Document")
    let question = s.label("Do you want to save the changes you made to “Report”?", 488, 30, 380, size: 13, bold: true)
    s.label("Your changes will be lost if you don't save them.", 488, 56, 380, size: 12)
    let dont = s.button("Don't Save", 420, 160, 110)
    let cancel = s.button("Cancel", 660, 160, 100)
    let save = s.button("Save", 770, 160, 100)
    s.test("Save button", "text", save)
    s.test("Don't Save", "text", dont)
    s.test("Cancel button", "text", cancel)
    s.test("Do you want to save the changes", "text", question)
    scenes.append(s)
}

// 6. A file list.
do {
    let s = Scene("files", background: .white)
    var headers: [String: CGRect] = [:]
    for (t, x) in [("Name", 220.0), ("Date Modified", 640.0), ("Size", 880.0), ("Kind", 1000.0)] {
        headers[t] = s.label(t, x, 20, 160, size: 12, bold: true, role: "Button")
    }
    let files = [("Invoice-2026-11.pdf", "Nov 30, 2026", "184 KB", "PDF document"), ("Budget.xlsx", "Nov 28, 2026", "56 KB", "Spreadsheet"),
        ("Photos", "Nov 20, 2026", "--", "Folder"), ("notes.md", "Nov 19, 2026", "4 KB", "Markdown"),
        ("Presentation.key", "Nov 12, 2026", "12.4 MB", "Keynote"), ("setup.sh", "Oct 30, 2026", "2 KB", "Shell script")]
    var rows: [String: CGRect] = [:]
    for (i, f) in files.enumerated() {
        let y = 52 + CGFloat(i) * 28
        if i % 2 == 1 { s.fill(CGRect(x: 200, y: y - 4, width: 1080, height: 28), NSColor(white: 0.96, alpha: 1)) }
        rows[f.0] = s.label(f.0, 220, y, 380, role: "Cell")
        s.label(f.1, 640, y, 220, role: "Cell")
        s.label(f.2, 880, y, 100, role: "Cell")
        s.label(f.3, 1000, y, 200, role: "Cell")
    }
    s.fill(CGRect(x: 0, y: 0, width: 200, height: 800), NSColor(white: 0.94, alpha: 1))
    var places: [String: CGRect] = [:]
    for (i, p) in ["Favorites", "Recents", "Applications", "Desktop", "Documents", "Downloads"].enumerated() {
        places[p] = s.label(p, 16, 20 + CGFloat(i) * 26, 170, size: 13, bold: i == 0, role: i == 0 ? "StaticText" : "Row")
    }
    s.test("Invoice-2026-11.pdf", "text", rows["Invoice-2026-11.pdf"])
    s.test("Budget.xlsx", "text", rows["Budget.xlsx"])
    s.test("Size column", "text", headers["Size"])
    s.test("Date Modified column header", "text", headers["Date Modified"])
    s.test("Downloads in the sidebar", "text", places["Downloads"])
    s.test("Archive.zip", "absent", nil)
    scenes.append(s)
}

// 7. Icon buttons: no words on screen, only what Accessibility calls them.
do {
    let s = Scene("icons")
    var icons: [String: CGRect] = [:]
    for (i, (symbol, name)) in [("plus", "Add"), ("trash", "Delete"), ("square.and.arrow.up", "Share"),
        ("gearshape", "Settings"), ("star", "Favorite"), ("info.circle", "Get Info")].enumerated() {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!, target: nil, action: nil)
        b.bezelStyle = .texturedRounded
        b.frame = CGRect(x: 760 + CGFloat(i) * 76, y: 12, width: 44, height: 28)
        icons[symbol] = s.add(b, "Button", name)
    }
    s.label("Library", 24, 16, 200, size: 15, bold: true)
    for (i, t) in ["Moodboard", "Wireframes", "Final assets"].enumerated() {
        s.fill(CGRect(x: 24 + CGFloat(i) * 300, y: 80, width: 270, height: 180), NSColor(white: 0.85, alpha: 1), radius: 10)
        s.label(t, 32 + CGFloat(i) * 300, 270, 250)
    }
    s.test("Settings button", "icon", icons["gearshape"])
    s.test("Get Info button", "icon", icons["info.circle"])
    s.test("trash icon", "icon", icons["trash"])
    s.test("plus button", "icon", icons["plus"])
    s.test("star icon", "icon", icons["star"])
    s.test("Share button", "icon", icons["square.and.arrow.up"])
    scenes.append(s)
}

// 8. A code editor with an error: Accessibility gives the whole file as one text area.
do {
    let s = Scene("code", background: NSColor(white: 0.12, alpha: 1))
    let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    let code = [
        "import Foundation", "", "struct User {", "    let id: Int", "    var name: String", "}", "",
        "func loadUser(id: String) -> User {", "    let user = User(id: id, name: \"Savi\")", "    return user", "}",
    ]
    var at: [CGPoint] = []
    for (i, line) in code.enumerated() {
        let y = 40 + CGFloat(i) * 20
        _ = s.drawn("\(i + 1)", at: CGPoint(x: 220, y: y), font: font, color: NSColor(white: 0.45, alpha: 1))
        let p = CGPoint(x: 260, y: y)
        at.append(p)
        _ = s.drawn(line, at: p, font: font, color: NSColor(white: 0.9, alpha: 1))
    }
    s.element("TextArea", code.joined(separator: "\n"), CGRect(x: 200, y: 30, width: 1080, height: 600))
    s.fill(CGRect(x: 640, y: 196, width: 600, height: 24), NSColor(red: 0.45, green: 0.12, blue: 0.12, alpha: 1), radius: 4)
    let message = "Cannot convert value of type 'String' to expected argument type 'Int'"
    let errorRect = s.drawn(message, at: CGPoint(x: 650, y: 199), font: .systemFont(ofSize: 12), color: .white)
    s.fill(CGRect(x: 0, y: 0, width: 200, height: 800), NSColor(white: 0.16, alpha: 1))
    var filesRects: [String: CGRect] = [:]
    for (i, f) in ["Package.swift", "User.swift", "Loader.swift", "Tests"].enumerated() {
        filesRects[f] = s.label(f, 16, 40 + CGFloat(i) * 24, 170, role: "Row", color: NSColor(white: 0.85, alpha: 1))
    }
    s.test("Cannot convert value of type 'String'", "text", errorRect)
    s.test("func loadUser(id: String) -> User", "text", s.part("func loadUser(id: String) -> User", of: code[7], at: at[7], font: font))
    s.test("return user", "text", s.part("return user", of: code[9], at: at[9], font: font))
    s.test("Loader.swift", "text", filesRects["Loader.swift"])
    s.test("struct User", "text", s.part("struct User", of: code[2], at: at[2], font: font))
    s.test("TODO comment", "absent", nil)
    scenes.append(s)
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "data")
try FileManager.default.createDirectory(at: out.appending(path: "mocks"), withIntermediateDirectories: true)
var all: [Case] = []
for scene in scenes {
    let root = scene.root
    root.layoutSubtreeIfNeeded()
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    // Scaled to what Morse sends: 1568 px on the longest side.
    let scale = longest / Double(max(window.width, window.height))
    let width = Int(window.width * scale), height = Int(window.height * scale)
    let small = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: small)
    NSGraphicsContext.current?.imageInterpolation = .high
    rep.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    let path = "data/mocks/\(scene.name).png"
    try small.representation(using: .png, properties: [:])!.write(to: out.appending(path: "mocks/\(scene.name).png"))
    for (i, c) in scene.cases.enumerated() {
        all.append(Case(id: "mock-\(scene.name)-\(i + 1)", image: path,
            window: [window.minX, window.minY, window.width, window.height], elements: scene.elements,
            reference: c.0, type: c.1, target: c.2.map { [$0.minX, $0.minY, $0.width, $0.height] }))
    }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted]
try encoder.encode(all).write(to: out.appending(path: "mocks.json"))
print("wrote \(scenes.count) mock windows and \(all.count) cases into \(out.path)")
