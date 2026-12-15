import AppKit
import MorseContext
import MorseControl

extension ControlCoordinator {
    func allowPictures(_ on: Bool) -> Bool {
        guard !on || (desktop.useCua && (ScreenPicture.isAllowed || ScreenPicture.askToAllow())) else {
            display.usesPictures = false
            desktop.pictures = false
            if visible {
                present(.problem(.edit), "Allow Screen Recording in System Settings, or type another command")
            }
            return false
        }
        guard visible else { return false }
        desktop.pictures = on
        display.usesPictures = on
        return true
    }
}

extension ControlStep {
    var activity: String {
        switch self {
        case .open(let app): "Opening \(app)"
        case .focus(let item): "Focusing \(item.name)"
        case .show(let item): item.name
        case .type: "Typing…"
        case .press(let item): "Clicking \(item.name)"
        case .set(let item, let desired): "Turning \(desired ? "on" : "off") \(item.name)"
        case .key: title
        case .scroll(let direction): "Scrolling \(direction.rawValue)"
        case .gesture(let gesture, let start, let end):
            switch gesture {
            case .drag: "Moving \(start.name) to \(end?.name ?? "target")"
            case .rightClick: "Opening \(start.name) menu"
            case .doubleClick: "Double-clicking \(start.name)"
            case .hover: "Hovering over \(start.name)"
            case .choose(let value): "Choosing \(value)"
            case .scroll: "Scrolling in \(start.name)"
            }
        case .window: "Arranging the window"
        case .menu: "Opening the menu"
        }
    }
}
