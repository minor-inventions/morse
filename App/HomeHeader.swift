import MorseCore
import MorseKeys
import SwiftUI

/// The top of Home: how to talk to Morse, with the real keys drawn as key caps.
struct HomeHeader: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View { line }

    private var line: some View {
        VStack(alignment: .leading, spacing: Look.Space.x6) {
            if let talk = Self.use(model.keys) {
                // Smaller rather than broken over two lines in a narrow window.
                ViewThatFits(in: .horizontal) {
                    ForEach(Self.lineStyles.indices, id: \.self) { index in
                        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
                            Text(talk.verb)
                            KeyCap(label: talk.key)
                            Text("and talk.")
                        }
                        .font(Self.lineStyles[index])
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            } else {
                Text("Set a key to talk.")
                    .font(Look.display)
                    .accessibilityAddTraits(.isHeader)
                Button("Open Settings…") { SettingsWindow.open(with: openWindow, at: .shortcuts) }
            }
            if model.assistant.isOn, let ask = Self.use(model.heardAskKeys, tapFirst: true) {
                Text(
                    "\(ask.verb) \(Text(ask.key).fontWeight(.semibold).foregroundStyle(Look.ink)) to ask about what's on your screen."
                )
                .font(Look.body)
                .foregroundStyle(Look.quiet)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Look.ink)
        .frame(minHeight: Look.headerHeight, alignment: .leading)

    }

    /// The line's style, then smaller ones for a narrow window.
    static let lineStyles = [Look.display, Look.pageTitle, Look.section]

    /// The key to name and what to do with it. Talking is held by default; asking is
    /// tapped, so Morse hears when the question ends (ADR 0035).
    static func use(_ keys: KeyBindings, tapFirst: Bool = false) -> (verb: String, key: String)? {
        let hold = keys.holdKey.map { ("Hold", $0.label) }
        let tap = keys.tapKey.map { ("Tap", $0.label) }
        return tapFirst ? tap ?? hold : hold ?? tap
    }
}
