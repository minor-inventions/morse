import CoreGraphics
import Foundation

public enum ControlWindow: String, Equatable, Sendable, CaseIterable {
    case left, right, fill
    public func frame(in visible: CGRect) -> CGRect {
        let split = visible.midX.rounded(.down)
        switch self {
        case .left: return CGRect(x: visible.minX, y: visible.minY, width: split - visible.minX, height: visible.height)
        case .right: return CGRect(x: split, y: visible.minY, width: visible.maxX - split, height: visible.height)
        case .fill: return visible
        }
    }
    var title: String { self == .fill ? "Fill the screen" : "Move window to the \(rawValue) half" }
}

public enum ControlGesture: Sendable, Equatable {
    case doubleClick, rightClick, hover, drag, scroll(ControlDirection), choose(String)

    func title(_ target: String, to end: String?) -> String {
        switch self {
        case .doubleClick: "Double-click \(target)"
        case .rightClick: "Right-click \(target)"
        case .hover: "Hover over \(target)"
        case .scroll(let direction): "Scroll \(direction.rawValue) in \(target)"
        case .drag: "Drag \(target) to \(end ?? "")"
        case .choose(let choice): "Choose \(choice) from \(target)"
        }
    }
}

extension ControlTarget {
    func allowsChoice(_ value: String) -> Bool {
        role == .menu && enabled && !handOff && !value.isEmpty && value.count <= 80
            && ControlPolicy.printable(value) && !ControlPolicy.consequential(value)
    }
}

extension ControlCommand {
    var requiresCua: Bool {
        switch self {
        case .gesture, .window, .menu: true
        default: false
        }
    }

    var mayLook: Bool {
        switch self {
        case .gesture(.choose, _, _): false
        case .press, .show, .gesture, .browse: true
        default: false
        }
    }

    static func additional(_ input: String) -> Self? {
        let normalized = normalize(input)
        func without(_ prefix: String) -> String? {
            guard input.lowercased().hasPrefix(prefix) else { return nil }
            var name = input.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if name.lowercased().hasPrefix("the ") { name.removeFirst(4) }
            return name.isEmpty ? nil : name
        }
        func pair(_ string: String, _ token: String) -> (String, String)? {
            guard let match = string.range(of: token, options: [.caseInsensitive, .backwards]) else { return nil }
            let start = string[..<match.lowerBound].trimmingCharacters(in: .whitespaces)
            let end = string[match.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !start.isEmpty, !end.isEmpty, normalize(start) != normalize(end) else { return nil }
            return (start, end)
        }
        switch normalized {
        case "maximize this window", "maximize window", "fill the screen", "make this window bigger":
            return .window(.fill)
        case "tile left", "move window left", "move this window to the left half", "move window to the left half",
            "put this window on the left":
            return .window(.left)
        case "tile right", "move window right", "move this window to the right half", "move window to the right half",
            "put this window on the right":
            return .window(.right)
        default: break
        }
        if let key = without("press "), let shortcut = ControlKey(rawValue: normalize(key)) { return .key(shortcut) }
        for (verb, kind) in [
            ("double click ", ControlGesture.doubleClick), ("double-click ", .doubleClick),
            ("right click ", .rightClick), ("right-click ", .rightClick), ("hover over ", .hover), ("hover ", .hover),
        ] {
            if let query = without(verb) {
                let name = query.lowercased().hasPrefix("on ") ? String(query.dropFirst(3)) : query
                return .gesture(kind, name, nil)
            }
        }
        for dir in ControlDirection.allCases {
            if let name = without("scroll \(dir.rawValue) in ") { return .gesture(.scroll(dir), name, nil) }
        }
        if let body = without("drag "), let (name, end) = pair(body, " to ") {
            return .gesture(.drag, name, end)
        }
        if let body = without("choose ") ?? without("select ") ?? without("menu ") {
            if let (value, name) = pair(body, " from "), value.count <= 80, !ControlPolicy.consequential(value) {
                return .gesture(.choose(value), name, nil)
            }
            if body.contains(">") {
                let path = body.components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) }
                guard (2...5).contains(path.count),
                    path.allSatisfy({ !$0.isEmpty && $0.count <= 64 && !ControlPolicy.consequential($0) })
                else { return nil }
                return .menu(path)
            }
        }
        return nil
    }

    static func resolveGesture(_ kind: ControlGesture, name: String, end: String?, in items: [ControlTarget])
        -> ControlResolution
    {
        single(items.filter { $0.matches(name) }) { start in
            if start.handOff { return .ready(.show(start)) }
            if case .choose(let value) = kind, !start.allowsChoice(value) { return .missing }
            if kind == .drag {
                guard let end else { return .missing }
                return single(items.filter { $0.matches(end) }) { finish in
                    guard finish.id != start.id else { return .missing }
                    if finish.handOff { return .ready(.show(finish)) }
                    return .ready(.gesture(kind, start, finish))
                }
            }
            guard end == nil else { return .missing }
            return .ready(.gesture(kind, start, nil))
        }
    }
}

extension ControlStep {
    var focusedField: ControlTarget? {
        if case .focus(let field) = self { return field }
        return nil
    }

    var destination: ControlTarget? {
        if case .gesture(.drag, _, let end) = self { return end }
        return nil
    }

    var needsPicture: Bool {
        switch self {
        case .gesture(.hover, _, _), .gesture(.drag, _, _): true
        default: target?.role == .canvas || destination?.role == .canvas
        }
    }
}
