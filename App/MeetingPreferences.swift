import MorseMeetings
import MorseModels
import SwiftUI

/// Who writes the summaries, and the way to change it.
struct SummaryRow: View {
    let model: AppModel
    let open: () -> Void

    var body: some View {
        let settings = model.providers
        VStack(spacing: 0) {
            SettingsRow(action: open) {
                Text("Meeting summaries").font(Look.rowTitle)
                Spacer(minLength: Look.Space.x8)
                Text(settings.problem(for: .summaries) ?? settings.label(model.current(.summaries)))
                    .foregroundStyle(Look.windowHint).multilineTextAlignment(.trailing)
            }
        }
    }
}

struct MeetingPreferences: View {
    let model: AppModel
    let notes: Meetings

    var body: some View {
        SummaryRow(model: model) { MainWindow.settings.push(.task(.summaries)) }
        Text("When a call starts").font(Look.section).accessibilityAddTraits(.isHeader)
        VStack(spacing: 0) {
            ForEach(Meetings.Start.allCases, id: \.self) { mode in
                Button {
                    notes.startMode = mode
                } label: {
                    HStack {
                        Text(mode.rawValue).font(Look.rowTitle)
                        Spacer()
                        if mode == notes.startMode {
                            Image(systemName: "checkmark").accessibilityHidden(true)
                        }
                    }.frame(minHeight: Look.Row.regular).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(mode == notes.startMode ? .isSelected : [])
                Hairline()
            }
        }
        Text(detail).settingsNote()
        Text(
            "Morse records your microphone and what your Mac plays, writes the transcript on this Mac, then deletes the audio. Get everyone’s agreement first."
        ).settingsNote()
    }

    private var detail: String {
        switch notes.startMode {
        case .manual: "In Meetings, choose Take notes now to start a recording."
        case .ask:
            "Morse asks before recording calls in Zoom, Google Meet and Microsoft Teams. For other apps, choose Take notes now."
        case .automatic:
            "Morse checks the call window in Zoom, Google Meet or Microsoft Teams and starts recording when you join. This requires Accessibility and the meeting app in English. If Morse can’t tell, it asks."
        }
    }
}
