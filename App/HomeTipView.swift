import MorseCore
import SwiftUI

/// Home's one tip: a few quiet words where they don't cover the history, and a way to close it
/// for good (HomeTips).
struct HomeTipView: View {
    let tip: HomeTip
    let place: HomeTips.Place
    let close: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch place {
        case .column, .empty:
            HStack(alignment: .top, spacing: Look.Space.x4) {
                words(short: false).frame(maxWidth: .infinity, alignment: .leading)
                closeButton
            }
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.top, Look.Space.x16)
            .overlay(alignment: .top) { Hairline() }
        case .afterFirstDay:
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x4) {
                words(short: true).frame(maxWidth: .infinity, alignment: .leading)
                closeButton
            }
            .padding(.top, Look.Space.x16)
        }
    }

    private var closeButton: some View {
        Button("Close tip", systemImage: "xmark", action: close)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(Look.caption)
            .foregroundStyle(Look.windowHint)
            .frame(width: 20, height: 20)
            .help("Close tip")
    }

    private var openDictionary: some View {
        Button("Open Dictionary") { MainWindow.open(with: openWindow, at: .words) }
            .settingsLink()
            .font(Look.sectionLabel)
            .fixedSize()
    }

    /// The shortcut is already at the top of Home. Show one example here.
    private func words(short: Bool) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x6) {
            switch tip {
            case .askScreen:
                if short {
                    Text("Try asking “What does this error mean?”")
                } else {
                    Text("Ask about your screen").font(Look.sectionLabel).foregroundStyle(Look.ink)
                    Text("Try asking “What does this error mean?” Morse can point to the line as it answers.")
                }
            case .projectNames:
                if short {
                    HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
                        Text("Morse picks up names from your project in a terminal.")
                        openDictionary
                    }
                } else {
                    Text("Project names").font(Look.sectionLabel).foregroundStyle(Look.ink)
                    Text(
                        "In a terminal, Morse uses names from your project to write “app model dot swift” as AppModel.swift."
                    )
                    openDictionary
                }
            }
        }
        .font(Look.body)
        .lineSpacing(Look.Space.x2)
        .foregroundStyle(Look.windowHint)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }
}
