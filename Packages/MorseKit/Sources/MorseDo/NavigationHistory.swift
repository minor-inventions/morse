import CryptoKit
import Foundation
import MorseContext

/// Only consecutive looks with one successful navigation step count. Two complete
/// passes through a route must agree before we question the start of a third.
struct NavigationHistory {
    private static let longestRoute = 4
    private var recent: [Step] = []

    mutating func finishTurn(_ tally: ReplyTally) {
        guard tally.performed == 1, let candidate = tally.navigation else {
            recent.removeAll()
            return
        }
        recent.append(candidate)
        if recent.count > 2 * Self.longestRoute { recent.removeFirst() }
    }

    func repeats(_ next: Step) -> Bool {
        for length in 1...Self.longestRoute where recent.count >= 2 * length {
            let route = recent.suffix(length)
            if route.first == next, route.elementsEqual(recent.dropLast(length).suffix(length)) { return true }
        }
        return false
    }

    /// Keep the frame digest, never the image or live Accessibility handles.
    struct Step: Equatable {
        let command: AgentCommand
        let app: String
        let pid: Int32?
        let window: String?
        let bounds: CGRect?
        let front: String?
        let geometry: FrameGeometry
        let frame: SHA256.Digest
        let controls: [AppControl]
        let words: [AppControls.Word]

        init?(_ command: AgentCommand, on sight: Sight) {
            switch command {
            case .click, .double, .scroll: break
            case .pressControl(let number):
                guard sight.control(number) != nil else { return nil }
            case .press(let chord):
                guard chord.modifiers.isEmpty,
                    ["left", "right", "up", "down", "home", "end", "pageup", "pagedown"].contains(chord.key)
                else { return nil }
            default: return nil
            }
            guard let app = sight.app, !app.isEmpty, let picture = sight.picture, !picture.jpeg.isEmpty,
                !sight.partial, sight.gaps.isEmpty, !sight.stillLoading, sight.page?.loading(since: .init()) != true
            else { return nil }
            self.command = command
            self.app = app
            pid = sight.pid
            window = sight.window
            bounds = sight.windowFrame
            front = sight.front
            geometry = picture.geometry
            frame = SHA256.hash(data: picture.jpeg)
            controls = sight.controls
            words = sight.words
        }
    }
}
