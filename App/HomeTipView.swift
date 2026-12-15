import MorseCore
import SwiftUI

/// Home's one tip: a few quiet words where they don't cover the history, and a way to close it
/// for good (HomeTips).
struct HomeTipView: View {
    let tip: HomeTip
    let place: HomeTips.Place
    /// "Tap ⌥⇧Space": how to ask.
    let askKey: String?
    let close: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch place {
        case .column:
            HStack(alignment: .top, spacing: Look.Space.x4) {
                words(short: false).frame(maxWidth: .infinity, alignment: .leading)
                closeButton
            }
            .padding(.top, Look.Space.x16)
            .overlay(alignment: .top) { Hairline() }
        case .afterFirstDay:
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x4) {
                words(short: true).frame(maxWidth: .infinity, alignment: .leading)
                closeButton
            }
            .padding(.top, Look.Space.x16)
        case .empty:
            words(short: false)
                .font(Look.reading)
                .lineSpacing(Look.readingLeading)
                .frame(maxWidth: 420, alignment: .leading)
        }
    }

    private var closeButton: some View {
        Button("Close tip", systemImage: "xmark", action: close)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(Look.caption)
            .foregroundStyle(Look.quiet)
            .frame(width: 20, height: 20)
            .help("Close tip")
    }

    private var openDictionary: some View {
        Button("Open Dictionary") { MainWindow.open(with: openWindow, at: .words) }
            .buttonStyle(.plain)
            .foregroundStyle(Look.accent)
            .fontWeight(.semibold)
            .fixedSize()
    }

    /// Bold lead, quiet rest, one action at most. `short` fits the line under a day.
    private func words(short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch tip {
            case .askScreen:
                let key = askKey ?? "Ask"
                Text(
                    "\(Text("Ask about your screen.").fontWeight(.semibold).foregroundStyle(Look.ink)) \(key) and ask “what does this error mean?”\(short ? "" : " Morse answers out loud and points at the line.")"
                )
            case .projectNames:
                let lead = Text("Morse spells your project's names.").fontWeight(.semibold).foregroundStyle(Look.ink)
                if short {
                    // One line under the day: the action sits at its end.
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(lead) In a terminal it reads the repo you're in.")
                        openDictionary
                    }
                } else {
                    Text(
                        "\(lead) In a terminal it reads the repo you're in, so “app model dot swift” comes out as AppModel.swift."
                    )
                    openDictionary
                }
            }
        }
        .foregroundStyle(Look.quiet)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }
}
