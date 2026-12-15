import MorseCore
import MorseKeys
import SwiftUI

/// The top of Home: how to talk to Morse, with the real keys drawn as key caps.
struct HomeHeader: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x6) {
            if let talk = Self.use(model.keys) {
                ShortcutPrompt(shortcut: talk, ending: "and talk.")
            } else {
                Text("Set a key to talk.")
                    .font(Look.display)
                    .accessibilityAddTraits(.isHeader)
                Button("Open Settings…") { MainWindow.openSettings(with: openWindow, at: .shortcuts) }
            }
            if model.assistant.isOn, let ask = Self.use(model.heardAskKeys, tapFirst: true) {
                let hint =
                    model.assistant.spokenQuestionsOnly ? "to ask a question." : "to ask about what’s on your screen."
                Text(
                    "\(ask.verb) \(Text(ask.key).foregroundStyle(Look.ink)) \(hint)"
                )
                .font(Look.body)
                .foregroundStyle(Look.windowHint)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Look.ink)
        .frame(minHeight: Look.headerHeight, alignment: .leading)
    }

    /// The key to name and what to do with it. Talking is held by default; asking is
    /// tapped, so Morse hears when the question ends (ADR 0035).
    static func use(_ keys: KeyBindings, tapFirst: Bool = false) -> (verb: String, key: String)? {
        let hold = keys.holdKey.map { ("Hold", $0.label) }
        let tap = keys.tapKey.map { ("Tap", $0.label) }
        return tapFirst ? tap ?? hold : hold ?? tap
    }
}

/// Keep the shortcut in one piece, even with a long custom binding in a narrow window.
struct ShortcutPrompt: View {
    let shortcut: (verb: String, key: String)
    let ending: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line.font(Look.display)
            line.font(Look.pageTitle)
            line.font(Look.section)
        }
        .foregroundStyle(Look.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
            Text(shortcut.verb)
            KeyCap(label: shortcut.key)
            Text(ending)
        }
        .tracking(Look.displayTracking)
        .lineLimit(1)
        .fixedSize()
    }
}
