import MorseCore
import MorseKeys
import SwiftUI

/// The top of Home: how to talk to Morse, with the real keys drawn as key caps.
struct HomeHeader: View {
    let model: AppModel
    var tip: HomeTip?
    var closeTip: () -> Void = {}
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line
            tipCard
        }
    }

    @ViewBuilder private var tipCard: some View {
        if tip == .projectNames {
            TipCard(close: closeTip) {
                Text("Morse spells your project's names").fontWeight(.semibold)
                Text(
                    "In a terminal it reads the repo you're in, so “app model dot swift” comes out as AppModel.swift. Add any other word in Dictionary."
                )
                .foregroundStyle(Look.quiet)
                Button("Open Dictionary") { MainWindow.open(with: openWindow, at: .words) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Look.accent)
                    .fontWeight(.semibold)
                    .padding(.top, 6)
            }
            .padding(.top, 16)
        }
    }

    private var line: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let talk = Self.use(model.keys) {
                // Smaller rather than broken over two lines in a narrow window.
                ViewThatFits(in: .horizontal) {
                    ForEach([24, 19, 15], id: \.self) { size in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(talk.verb)
                            KeyCap(label: talk.key)
                            Text("and talk.")
                        }
                        .font(.system(size: CGFloat(size), weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            } else {
                Text("Set a key to talk.")
                    .font(Look.homeLine)
                    .accessibilityAddTraits(.isHeader)
                Button("Open Settings…") { SettingsWindow.open(with: openWindow, at: .shortcuts) }
            }
            if model.assistant.isOn, let ask = Self.use(model.heardAskKeys, tapFirst: true) {
                Text(
                    "\(ask.verb) \(Text(ask.key).fontWeight(.semibold).foregroundStyle(Look.ink)) to ask about what's on your screen."
                )
                .font(.title3)
                .foregroundStyle(Look.quiet)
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

/// A key drawn like the key on the keyboard, sitting in a line of text.
struct KeyCap: View {
    let label: String
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(label)
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
            .background(Look.paper2, in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(contrast == .increased ? Look.quiet : Look.rule, lineWidth: pixel)
            }
            .overlay(alignment: .bottom) {
                // The key's front edge.
                UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
                    .fill(Look.rule)
                    .frame(height: 2)
            }
            .accessibilityLabel(label)
    }
}

/// A tip on Home: a few words, one action, and a way to close it for good.
struct TipCard<Content: View>: View {
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button("Close tip", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Look.quiet)
                .frame(width: 22, height: 22)
                .help("Close tip")
        }
        .padding(.leading, 14)
        .padding([.vertical, .trailing], 10)
        .background(Look.paper2, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }
}
