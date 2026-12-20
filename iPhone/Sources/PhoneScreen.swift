import Foundation

/// One accessibility element as the driver read it, parents before children.
struct PhoneNode: Equatable, Sendable {
    var type: Int
    var label = ""
    var value = ""
    var hint = ""
    var identifier = ""
    var x = 0.0, y = 0.0, width = 10.0, height = 10.0
    var enabled = true
    var selected = false
    var focused = false
    var parent: Int?
}

/// What's on screen as a numbered list. Nothing here knows about any particular app.
struct PhoneScreen: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let number: Int
        let kind: String
        let label: String
        let value: String
        let node: PhoneNode

        var secure: Bool { node.type == 50 }
        var editable: Bool { [45, 49, 50, 52, 15].contains(node.type) }
        var adjustable: Bool { [33, 39].contains(node.type) }
        /// As the user would name it. Never includes what's typed in a field.
        var name: String { label.isEmpty ? "an unlabelled \(kind)" : "“\(label)”" }
    }

    let app: String
    let items: [Item]
    let omitted: Int
    /// In points, the same as the picture's pixels.
    let width, height: Double
    private let left, top: Double
    // Include the app in equality even when two screens have the same title and no controls.
    private let appIdentifier: String?

    static let most = 120

    // XCUIElementType values. Calculator's controls are keys, web pages use links, and many
    // apps draw their own controls, so accept anything a person could name and press.
    private static let controls: [Int: String] = [
        9: "button", 10: "option", 12: "checkbox", 14: "menu button", 15: "field", 16: "menu button",
        17: "button", 20: "key", 33: "slider", 39: "picker", 40: "switch", 41: "switch", 42: "link",
        44: "icon", 45: "search field", 49: "field", 50: "password field", 52: "text area", 54: "menu item",
        75: "row", 79: "stepper", 80: "tab",
    ]
    private static let keyboard = 19
    private static let switches = [40, 41]

    init(app: String, nodes: [PhoneNode]) {
        let root = nodes.first
        let application = root?.type == 2 ? root : nil
        self.app = application.flatMap { $0.label.isEmpty ? nil : $0.label } ?? app
        appIdentifier = application?.identifier
        left = root?.x ?? 0
        top = root?.y ?? 0
        width = root?.width ?? 0
        height = root?.height ?? 0
        let keys = nodes.first { $0.type == Self.keyboard && $0.height > 0 }
        func ancestors(_ index: Int) -> [Int] {
            var found: [Int] = []
            var next = nodes[index].parent
            while let parent = next, parent < index, found.count < 100 {
                found.append(parent)
                next = nodes[parent].parent
            }
            return found
        }
        func visible(_ node: PhoneNode) -> Bool {
            guard node.width > 1, node.height > 1 else { return false }
            let x = node.x + node.width / 2, y = node.y + node.height / 2
            if let root, root.width > 1, root.height > 1 {
                guard x >= root.x, x <= root.x + root.width, y >= root.y, y <= root.y + root.height else {
                    return false
                }
            }
            if let keys, y >= keys.y, y <= keys.y + keys.height, x >= keys.x, x <= keys.x + keys.width { return false }
            return true
        }
        // A list keeps rows below the screen, with made-up places for what's in them.
        func below(_ row: PhoneNode) -> Bool {
            guard let root, row.type == 75, row.width > 1, row.height > 1 else { return false }
            return row.y >= root.y + root.height || row.y + row.height <= root.y
        }
        let above = nodes.indices.map(ancestors)
        let shown = nodes.indices.map { index in
            visible(nodes[index]) && !above[index].contains { below(nodes[$0]) }
        }
        // A row or custom button often has no label of its own. Name it by the text inside it.
        var inside: [Int: [String]] = [:]
        var hasControl = Set<Int>()
        var active: [Int: Set<String>] = [:]
        for index in nodes.indices where shown[index] {
            if nodes[index].type == 48, !nodes[index].label.isEmpty {
                for parent in above[index] { inside[parent, default: []].append(nodes[index].label) }
            }
            if Self.controls[nodes[index].type] != nil { hasControl.formUnion(above[index]) }
            if Self.controls[nodes[index].type] != nil, nodes[index].enabled {
                for parent in above[index] { active[parent, default: []].insert(nodes[index].label) }
            }
        }
        var found: [Item] = []
        for index in nodes.indices where shown[index] {
            let node = nodes[index]
            var label = node.label.isEmpty ? node.hint : node.label
            let kind: String
            if let control = Self.controls[node.type] {
                kind = control
                if label.isEmpty { label = (inside[index] ?? []).joined(separator: ", ") }
                // Lists wrap a row around a button around a switch. List each thing once: the outer
                // switch, and the button instead of its row, without the arrow at the end.
                if node.type == 75, label.isEmpty || active[index]?.contains(label) == true { continue }
                if above[index].contains(where: { parent in
                    Self.switches.contains(nodes[parent].type)
                        || (!node.enabled && nodes[parent].type == 75 && active[parent] != nil)
                }) {
                    continue
                }
            } else if node.type == 48 || ((node.type == 1 || node.type == 43) && !hasControl.contains(index)) {
                guard !label.isEmpty || !node.value.isEmpty else { continue }
                // Text that names the control around it is already in the list.
                let covered = above[index].contains { parent in
                    Self.controls[nodes[parent].type] != nil
                        && (nodes[parent].label.isEmpty || nodes[parent].label.contains(label))
                }
                if covered { continue }
                kind = node.type == 48 ? "text" : node.type == 43 ? "image" : "item"
                if let last = found.last, last.label == label, last.value == node.value { continue }
            } else {
                continue
            }
            let value = node.type == 50 || node.value == label ? "" : node.value
            found.append(
                Item(
                    number: found.count + 1, kind: kind, label: Self.short(label, 80), value: Self.short(value, 200),
                    node: node))
        }
        omitted = max(0, found.count - Self.most)
        items = Array(found.prefix(Self.most))
    }

    private static func short(_ text: String, _ most: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > most ? line.prefix(most - 1) + "…" : line
    }

    func item(_ number: Int) -> Item? { items.indices.contains(number - 1) ? items[number - 1] : nil }

    /// The smallest thing on the list at a spot in the picture.
    func item(x: Int, y: Int) -> Item? {
        let x = left + Double(x), y = top + Double(y)
        return items.filter {
            let node = $0.node
            return x >= node.x && x <= node.x + node.width && y >= node.y && y <= node.y + node.height
        }.min { $0.node.width * $0.node.height < $1.node.width * $1.node.height }
    }

    /// The first enabled control with one of these labels, ignoring case.
    func control(_ labels: [String]) -> Item? {
        items.first { item in
            item.kind != "text" && item.node.enabled
                && labels.contains { $0.caseInsensitiveCompare(item.label) == .orderedSame }
        }
    }

    var list: String {
        var lines = items.map { item in
            var line = "#\(item.number) \(item.kind)"
            if !item.label.isEmpty { line += " \"\(Self.quoted(item.label))\"" }
            if !item.value.isEmpty { line += " = \"\(Self.quoted(item.value))\"" }
            if item.node.focused { line += " (focused)" }
            if item.node.selected { line += " (selected)" }
            if !item.node.enabled { line += " (off)" }
            return line
        }
        if omitted > 0 { lines.append("… and \(omitted) more") }
        return lines.isEmpty ? "Nothing readable." : lines.joined(separator: "\n")
    }

    private static func quoted(_ text: String) -> String { text.replacingOccurrences(of: "\"", with: "'") }
}
