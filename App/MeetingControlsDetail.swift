import AppKit
import MorseMeetings
import MorseShell
import SwiftUI

/// The detail stays inside the recording surface until the user detaches the pad.
struct MeetingControlsDetail: View {
    let meet: Pill.Meet
    let model: PillPanel.Model
    @State private var field = NoteField(frame: .zero)

    var body: some View {
        Group {
            if meet.stopping {
                HStack(spacing: Look.Space.x8) {
                    Text("Stop recording?").font(Look.bodyMedium)
                    Spacer(minLength: 0)
                    Button("Cancel") { model.meet(.cancelStop) }
                    Button("Stop") { model.meet(.confirmStop) }
                        .foregroundStyle(Look.recordingDot)
                }
                .font(Look.bodyStrong)
                .frame(height: 46)
            } else if meet.panel == .speaking {
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    let elapsed = elapsed(clock.date)
                    let start = model.meetingNotes?.voiceStart ?? elapsed
                    HStack(spacing: Look.Space.x12) {
                        Image(systemName: "waveform").foregroundStyle(Look.recordingDot)
                        VStack(alignment: .leading, spacing: Look.Space.x4) {
                            Text("Recording voice note").font(Look.bodyMedium)
                            Text("Transcribed after the call").font(Look.caption)
                        }
                        Spacer(minLength: 0)
                        Text(Meeting.clock(max(0, elapsed - start))).font(Look.callout, tabular: true)
                        save("Finish voice note") { model.meet(.endNote) }
                    }
                }
                .frame(height: 80)
            } else if let notes = model.meetingNotes {
                editor(notes)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Look.capsuleInk)
        .environment(\.colorScheme, .dark)
    }

    private func elapsed(_ date: Date) -> Double {
        guard case .recording(let since, _) = meet.state else { return 0 }
        return max(0, date.timeIntervalSince(since))
    }

    private func editor(_ notes: Meetings) -> some View {
        let ready = meet.panel == .ready
        let hint = ready ? "Record a voice note" : "Mute your call to enable voice notes"
        return VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack {
                Text("Quick note").font(Look.bodyMedium)
                Text(Meeting.clock(notes.draftTime ?? elapsed(.now))).font(Look.caption, tabular: true)
                    .opacity(0.72)
                Spacer()
                Button {
                    notes.expandNotes()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(
                        width: Look.Space.x24, height: Look.Space.x24)
                }
                .accessibilityLabel("Open floating notepad")
                .help("Open floating notepad")
            }
            HStack(spacing: Look.Space.x8) {
                NoteInput(field: field, draft: notes.highlightDraft, inline: notes)
                    .overlay(alignment: .topLeading) {
                        if notes.highlightDraft.isEmpty {
                            Text("Add a note…").font(Look.reading).opacity(0.6)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                Button {
                    model.meet(.addNote)
                } label: {
                    Image(systemName: "waveform").frame(width: Look.Row.compact, height: Look.Row.compact)
                }
                .disabled(!ready)
                .opacity(ready ? 1 : 0.45)
                .help(hint)
                .accessibilityLabel(hint)
                save("Save note") { notes.saveNote() }
                    .disabled(notes.highlightDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .frame(height: Look.Space.x32)
            Text(ready ? "Voice note available" : hint).font(Look.caption).opacity(0.78)
        }
        .frame(height: 96)
    }

    private func save(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "checkmark").font(Look.bodyStrong)
                .foregroundStyle(Look.capsule)
                .frame(width: Look.Row.compact, height: Look.Row.compact)
                .background(Look.capsuleInk, in: Circle())
        }
        .accessibilityLabel(label)
        .help(label)
    }
}
