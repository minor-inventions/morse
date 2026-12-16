import AppKit
import Foundation
import MorseContext

@testable import MorseCore

/// Six made-up windows, drawn offscreen at the size Morse captures (1,568 × 980 pixels, a
/// 784 × 490 point window on a Retina screen), each with the element list Accessibility
/// would give, which leaves out what only the picture shows: bar heights, slice sizes,
/// colours, icons without labels, a selection, a banner drawn as an image, a chart's label.
/// For `LivePictureSizeTests`: does a smaller picture still answer these right?
enum PictureScenes {
    struct Case: Sendable {
        var scene: String
        var question: String
        /// Lowercased; the answer is right if it has any of them.
        var right: [String]
        /// Answerable from the element list alone: a smaller picture must not break it.
        var textOnly = false
        /// Read off text drawn at 11 pt (22 pixels), a window's usual small print.
        var small = false
    }

    struct Scene: Sendable {
        var name: String
        var app: String
        var title: String
        var elements: [String]
        var draw: @Sendable () -> Void
    }

    static let width = 1568.0
    static let height = 980.0

    static let cases: [Case] = [
        Case(scene: "revenue", question: "which month had the highest revenue", right: ["april", "apr"]),
        Case(
            scene: "revenue", question: "did revenue go up or down from May to June",
            right: ["down", "fell", "decreas", "dropped", "declin", "lower"]),
        Case(scene: "spending", question: "which category is the biggest slice", right: ["rent"]),
        Case(scene: "spending", question: "what colour is travel in this chart", right: ["green"]),
        Case(scene: "status", question: "which service is failing", right: ["worker"]),
        Case(scene: "status", question: "how many of these services are green", right: ["3", "three"]),
        Case(
            scene: "toolbar", question: "what's the icon on the far right of the toolbar",
            right: ["trash", "bin", "garbage", "delete"]),
        Case(scene: "files", question: "which file is selected", right: ["budget"]),
        Case(scene: "files", question: "what does the red banner say", right: ["disk full", "disk is full"]),
        Case(scene: "weather", question: "what's the highest temperature on this chart", right: ["84"]),
        Case(scene: "files", question: "when did this last sync", right: ["3 min", "three min"], small: true),
        Case(
            scene: "status", question: "what's the worker's response time",
            right: ["412", "four hundred twelve", "four hundred and twelve"], small: true),
        Case(scene: "files", question: "how many files are in this list", right: ["4", "four"], textOnly: true),
        Case(scene: "weather", question: "which city is this weather for", right: ["lisbon"], textOnly: true),
    ]

    static let scenes: [String: Scene] = Dictionary(
        uniqueKeysWithValues: [revenue, spending, status, toolbar, files, weather].map { ($0.name, $0) })

    /// The scene as Morse would send it: a JPEG at quality 0.7, and its element list.
    static func screen(_ name: String) -> Screen {
        let scene = scenes[name]!
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            NSColor(white: 0.97, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            // Title bar.
            NSColor(white: 0.9, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: width, height: 56).fill()
            for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: 24 + Double(i) * 40, y: 16, width: 24, height: 24)).fill()
            }
            text(scene.title, at: NSPoint(x: width / 2 - 140, y: 14), size: 26, weight: .semibold)
            scene.draw()
            return true
        }
        var rect = NSRect(x: 0, y: 0, width: width, height: height)
        let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        let jpeg = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        let elements = ([scene.title] + scene.elements).enumerated().map { index, label in
            let role = label.isEmpty ? "Button" : index == 0 ? "Heading" : "StaticText"
            return Screen.Element(id: index + 1, role: role, label: label)
        }
        return Screen(app: scene.app, title: scene.title, elements: elements, picture: jpeg)
    }

    static func text(
        _ string: String, at point: NSPoint, size: Double, weight: NSFont.Weight = .regular,
        color: NSColor = .labelColor
    ) {
        (string as NSString).draw(
            at: point,
            withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }

    static func symbol(_ name: String, in rect: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height, weight: .regular)
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)?
            .draw(in: rect)
    }

    static let revenue = Scene(
        name: "revenue", app: "Numbers", title: "Revenue.numbers", elements: ["Revenue by month", "Share", "Format"]
    ) {
        text("Revenue by month", at: NSPoint(x: 120, y: 100), size: 34, weight: .bold)
        let values = [40.0, 55, 48, 90, 72, 60]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
        NSColor.secondaryLabelColor.setFill()
        NSRect(x: 120, y: 860, width: 1300, height: 2).fill()
        for (i, value) in values.enumerated() {
            let x = 160 + Double(i) * 210
            NSColor.systemBlue.setFill()
            NSRect(x: x, y: 860 - value * 7, width: 120, height: value * 7).fill()
            text(months[i], at: NSPoint(x: x + 36, y: 876), size: 22, color: .secondaryLabelColor)
        }
    }

    static let spending = Scene(
        name: "spending", app: "Numbers", title: "Budget.numbers",
        elements: ["Spending", "Rent", "Food", "Travel", "Other"]
    ) {
        text("Spending", at: NSPoint(x: 120, y: 100), size: 34, weight: .bold)
        let center = NSPoint(x: 520, y: 540)
        var start = 90.0
        let slices: [(String, Double, NSColor)] = [
            ("Rent", 0.45, .systemBlue), ("Food", 0.25, .systemOrange), ("Travel", 0.20, .systemGreen),
            ("Other", 0.10, .systemGray),
        ]
        for (index, (name, share, color)) in slices.enumerated() {
            let path = NSBezierPath()
            path.move(to: center)
            path.appendArc(
                withCenter: center, radius: 300, startAngle: start, endAngle: start - share * 360, clockwise: true)
            path.close()
            color.setFill()
            path.fill()
            start -= share * 360
            let y = 380 + Double(index) * 70
            color.setFill()
            NSRect(x: 980, y: y, width: 36, height: 36).fill()
            text(name, at: NSPoint(x: 1036, y: y), size: 28)
        }
    }

    static let status = Scene(
        name: "status", app: "Safari", title: "Status — Deploys",
        elements: ["Services", "api", "web", "worker", "docs"]
    ) {
        text("Services", at: NSPoint(x: 120, y: 100), size: 34, weight: .bold)
        let rows: [(String, NSColor)] = [
            ("api", .systemGreen), ("web", .systemGreen), ("worker", .systemRed), ("docs", .systemGreen),
        ]
        for (i, (name, color)) in rows.enumerated() {
            let y = 200 + Double(i) * 90
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 130, y: y + 6, width: 28, height: 28)).fill()
            text(name, at: NSPoint(x: 180, y: y), size: 30)
            text(
                ["38 ms", "52 ms", "412 ms", "41 ms"][i], at: NSPoint(x: 420, y: y + 6), size: 22,
                color: .secondaryLabelColor)
        }
    }

    static let toolbar = Scene(
        name: "toolbar", app: "Mail", title: "Inbox",
        elements: ["Inbox", "", "", "", "Welcome to the team", "Your receipt"]
    ) {
        for (i, name) in ["magnifyingglass", "gearshape", "trash"].enumerated() {
            symbol(name, in: NSRect(x: 1300 + Double(i) * 80, y: 72, width: 44, height: 44))
        }
        text("Welcome to the team", at: NSPoint(x: 120, y: 200), size: 28)
        text("Your receipt", at: NSPoint(x: 120, y: 280), size: 28)
    }

    static let files = Scene(
        name: "files", app: "Finder", title: "Documents",
        elements: ["notes.txt", "budget.xlsx", "photo.jpg", "report.pdf"]
    ) {
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 56, width: width, height: 60).fill()
        text("Sync failed: disk full", at: NSPoint(x: 120, y: 72), size: 24, weight: .semibold, color: .white)
        for (i, name) in ["notes.txt", "budget.xlsx", "photo.jpg", "report.pdf"].enumerated() {
            let y = 160 + Double(i) * 70
            if i == 1 {
                NSColor.systemBlue.setFill()
                NSRect(x: 100, y: y - 10, width: 1368, height: 60).fill()
            }
            text(name, at: NSPoint(x: 130, y: y), size: 28, color: i == 1 ? .white : .labelColor)
        }
        text("Last synced 3 minutes ago", at: NSPoint(x: 120, y: 920), size: 22, color: .secondaryLabelColor)
    }

    static let weather = Scene(
        name: "weather", app: "Weather", title: "Weather — Lisbon", elements: ["Lisbon", "This week"]
    ) {
        text("This week", at: NSPoint(x: 120, y: 100), size: 34, weight: .bold)
        let values = [61.0, 66, 72, 84, 70, 65, 63]
        let path = NSBezierPath()
        for (i, value) in values.enumerated() {
            let point = NSPoint(x: 160 + Double(i) * 200, y: 900 - (value - 40) * 14)
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
            if value == values.max() {
                text(
                    "\(Int(value))°", at: NSPoint(x: point.x - 16, y: point.y - 40), size: 22,
                    color: .secondaryLabelColor)
            }
        }
        NSColor.systemOrange.setStroke()
        path.lineWidth = 5
        path.stroke()
    }
}
