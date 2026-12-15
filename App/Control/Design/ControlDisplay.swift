import AppKit
import Observation
import SwiftUI

/// The bar has no authority to inspect a window. A review carries just one
/// opaque identifier, so a stale click can't approve the next step.
@MainActor
@Observable
final class ControlDisplay {
    enum Phase: Equatable {
        case entry, listening, busy
        case choosing(UUID)
        case review(UUID, continues: Bool)
        case checking(UUID, plan: Bool)
        case success, point, notice
        case problem(Recovery)
    }

    enum Recovery {
        case edit, permission, plan, suggest, type, look
    }

    enum Action {
        case close, stop, edit, submit, speak, finish, plan, permission, approve(UUID)
        case example(String), driver(Bool), expand, follow
        case choose(UUID, Int), page(UUID, forward: Bool)
        case confirm(UUID), suggest, look, pictures(Bool)

        func help(_ label: String) -> String {
            switch self {
            case .stop: "Stop this task and keep Control open"
            case .finish: "Finish speaking and use this command"
            default: label
            }
        }
    }

    var phase = Phase.entry {
        didSet { if phase != oldValue { expanded = false } }
    }
    var expanded = false
    var needsExpansion: Bool {
        guard case .review = phase else { return false }
        return title.count > 56 || title.contains(where: \.isNewline)
    }
    var draft = ""
    var title = ""
    var context = "On this Mac"
    var app = ""
    var shortcut = ""
    var levels = Array(repeating: 0.0, count: 22)
    var focus = 0
    var hasCua = false
    var useCua = false
    var usesPictures = false
    var offersPicture = false
    var sharePicture = false
    var detached = false
    var automatic = true
    var submitLabel: String { automatic ? "Run command (Return)" : "Review command (Return)" }
    var hasLocalModel = false
    var useLocalModel = false
    var canFollow = false
    struct Choice: Equatable {
        let name: String
        let frame: CGRect
    }
    var options: [Choice] = []
    var hasNext = false
    var hasPrevious = false
    @ObservationIgnored var send: (Action) -> Void = { _ in }

    var empty: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var listening: Bool { phase == .listening }
    var busy: Bool { phase == .busy }
    var closeHelp: String {
        if listening { return "Discard recording and close Control (Esc)" }
        if busy { return "Stop the task and close Control (Esc)" }
        return "Close Control (Esc)"
    }
    var recentLevel: Double { levels.suffix(4).max() ?? 0 }

    func startLevels() {
        levels = levels.map { _ in 0 }
    }

    func level(_ value: Double) {
        levels.removeFirst()
        levels.append(min(1, max(0, value)))
    }
}

struct ControlPalette {
    let dark: Bool
    var surface: Color { Look.paper }
    var ink: Color { Look.ink }
    var muted: Color { Look.ink.opacity(0.85) }
    var record: Color { Look.recording }
    var focus: Color { Look.accentText }
}
