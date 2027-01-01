import MorseMeetings
import MorseSearch
import SwiftUI

/// An app that matches.
struct AppMatch: View {
    let app: InstalledApp
    /// What Return opens.
    let chosen: Bool
    let open: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: Look.Space.x12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().scaledToFit()
                    .frame(width: Look.Row.regular, height: Look.Row.regular).accessibilityHidden(true)
                Text(app.name).font(Look.rowTitle).lineLimit(1)
                Spacer(minLength: 0)
                if chosen { Text("↩ Open").font(Look.callout).foregroundStyle(Look.windowHint) }
            }
            .padding(Look.Space.x6)
            .background(chosen ? Look.selected : hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("Open " + app.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// What was said in meetings, under the meeting it's from.
struct MeetingMatches: View {
    let finder: MeetingFinder

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            ForEach(finder.lines) { line in
                if line.leads {
                    HStack(spacing: Look.Space.x6) {
                        Text(line.title).font(Look.bodyStrong).lineLimit(1)
                        Text(line.started, format: .dateTime.day().month().year().hour().minute())
                            .font(Look.callout).foregroundStyle(Look.quiet).lineLimit(1).layoutPriority(1)
                    }
                    .padding(.horizontal, Look.Space.x6)
                    .padding(.top, line == finder.lines.first ? 0 : Look.Space.x6)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                MeetingMatch(line: line, chosen: line == finder.chosenLine) { finder.open(line) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension MeetingFinder.Line {
    /// For a screen reader.
    var aloud: String {
        text.isEmpty
            ? "Open \(title)"
            : [at.map(Meeting.clock), "\(speaker): \(text)"].compactMap(\.self).joined(separator: ", ")
    }
}

private struct MeetingMatch: View {
    let line: MeetingFinder.Line
    let chosen: Bool
    let open: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
                if line.text.isEmpty {
                    Text("Open this meeting")
                } else {
                    if let at = line.at {
                        Text(Meeting.clock(at)).font(Look.callout, tabular: true).foregroundStyle(Look.quiet)
                    }
                    Text("\(line.speaker): \(line.text)").lineLimit(2)
                }
                Spacer(minLength: 0)
                if chosen { Text("↩ Open").font(Look.callout).foregroundStyle(Look.windowHint) }
            }
            .padding(Look.Space.x6)
            .background(chosen ? Look.selected : hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(line.aloud)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
