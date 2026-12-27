import ApplicationServices
import Foundation
import MorseContext

/// A pop-up button's menu shows in a window of its own, which the planner's list of controls leaves out and
/// Cua Driver won't open in a page. So Morse opens it, reads it and picks from it in one step.
extension AccessibilityControls {
    /// Roles that open a menu of options.
    static let menuRoles: Set<String> = [kAXPopUpButtonRole, kAXMenuButtonRole]
    /// The most options named to the planner.
    static let mostOptions = 30

    static func opensMenu(_ control: AppControl) -> Bool {
        !control.secure && menuRoles.contains(AppControls.role(named: control.role))
    }

    public func options(_ number: Int, in observation: Sight) async throws -> [String]? {
        let button = try handle(number, observation)
        guard let items = try await opened(button) else { return nil }
        close(button)
        return items.map(\.name)
    }

    public func choose(_ number: Int, _ option: String, in observation: Sight) async throws {
        // Anything else would be pressed for a menu it hasn't got: a Send button sends.
        guard let control = observation.control(number), Self.opensMenu(control) else {
            throw StepRefusal("#\(number) isn't a pop-up button")
        }
        let button = try handle(number, observation)
        guard let kind = calls.kind(button), !kind.secure, Self.menuRoles.contains(kind.role) else {
            throw StepRefusal("#\(number) changed since the picture: look again")
        }
        if calls.menu(button) == nil {
            guard try await press(number, in: observation) else { throw StepRefusal("#\(number) doesn't open") }
        }
        guard let items = try await opened(button) else {
            throw StepRefusal("#\(number) opened no menu Morse can read: look again", inputPosted: true)
        }
        do {
            guard let index = Self.match(option, items.map(\.name)) else {
                throw StepRefusal("#\(number) has no one option of that name. " + Self.offer(items.map(\.name)))
            }
            // Chrome empties a page's menu when the option it already shows is picked again.
            if calls.value(button, kAXValueAttribute) as? String == items[index].name { return close(button) }
            try GatedExecutor.stillWanted()
            switch Delivery(calls.perform(items[index].item, kAXPressAction)) {
            case .delivered: break
            case .refused: throw StepRefusal("#\(number) didn't take that option")
            case .uncertain:
                throw StepRefusal(
                    "#\(number) may have taken that option: look before choosing again", inputPosted: true)
            }
        } catch {
            close(button)
            throw error
        }
        // A page's menu stays open after its item is pressed. An app's own closes itself.
        if calls.isWeb(button) { close(button) }
    }

    /// Whether a page's pop-up takes a press once Chrome was asked for all it knows: 2 s later (measured), so up to 4.
    func describedMenu(_ button: AXUIElement) async throws -> Bool {
        guard let role = calls.kind(button)?.role, Self.menuRoles.contains(role), calls.isWeb(button) else {
            return false
        }
        calls.describe(button)
        let deadline = calls.clock.now + .seconds(4)
        while calls.clock.now < deadline {
            if calls.offers(button, kAXPressAction) == true { return true }
            try await calls.clock.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// The open menu's options, once they're there: up to 600 ms. Without any, the menu is closed again.
    func opened(_ button: AXUIElement) async throws -> [(item: AXUIElement, name: String)]? {
        let deadline = calls.clock.now + .milliseconds(600)
        do {
            while true {
                if let items = calls.menu(button).map(calls.options), !items.isEmpty { return items }
                guard calls.clock.now < deadline else { break }
                try await calls.clock.sleep(for: .milliseconds(20))
            }
        } catch {
            close(button)
            throw error
        }
        close(button)
        return nil
    }

    /// Closes the menu if it's still open. In a page the button closes what it opened: cancelling the menu
    /// there leaves the next pick setting nothing.
    func close(_ button: AXUIElement) {
        guard let menu = calls.menu(button) else { return }
        _ = calls.isWeb(button) ? calls.perform(button, kAXPressAction) : calls.perform(menu, kAXCancelAction)
    }

    /// The one option of that name. Part of one won't do: the gate judged the words written, and "Del" isn't "Delete".
    package static func match(_ wanted: String, _ names: [String]) -> Int? {
        func plain(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines).folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }
        for same in [{ $0 == wanted }, { plain($0) == plain(wanted) }] as [(String) -> Bool] {
            let found = names.indices.filter { same(names[$0]) }
            if !found.isEmpty { return found.count == 1 ? found[0] : nil }
        }
        return nil
    }

    package static func offer(_ names: [String]) -> String {
        let shown = names.prefix(mostOptions).map { PlannerPrompt.quoted(String($0.prefix(60))) }
        return "It offers " + shown.joined(separator: ", ")
            + (names.count > shown.count ? " and \(names.count - shown.count) more" : "")
    }
}
