import MorseMeetings
import MorseModels
import MorseShell
import SwiftUI

/// Who wrote a meeting's notes, and having another model write them again.
struct MeetingWriterRow: View {
    static let pickerTitle = "Write these notes again with"
    let model: AppModel
    let meeting: Meeting
    let notes: Meetings
    private var settings: ProviderSettings { model.providers }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack(spacing: Look.Space.x12) {
                if let name = notes.rewriting[meeting.id]?.name {
                    ProgressView().controlSize(.small)
                    Text("Writing with \(name)…")
                    Button("Cancel") { notes.cancelRewrite(meeting.id) }.morseButton()
                } else {
                    if meeting.notes != nil, let writer = meeting.writtenBy { Text("Written by \(writer)") }
                    picker
                }
            }
            if let problem = notes.rewriteProblem[meeting.id] {
                Text(problem + (meeting.notes == nil ? "" : " Your notes are unchanged."))
                    .foregroundStyle(Look.warning)
            } else if let fallback = meeting.fallback {
                Text(fallback.sentence)
            }
        }
        .font(Look.callout).foregroundStyle(Look.quiet)
        .fixedSize(horizontal: false, vertical: true)
        .task { await loadPlans() }
        .onChange(of: notes.rewriteProblem[meeting.id]) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    @ViewBuilder private var picker: some View {
        let options = settings.rewriteWriters
        if !options.isEmpty {
            PaperPicker(
                title: Self.pickerTitle, rows: options.map { .choice(id: $0.id, name: $0.title) }, current: nil,
                search: PaperSearch(prompt: "Search models", noun: "models"),
                note: options.contains { $0.provider != nil }
                    ? "Choosing a provider’s model sends it this meeting’s text, with what everyone said and their names. The audio is never sent."
                    : nil
            ) { pick in
                if case .choice(let id) = pick, let writer = settings.rewriteWriters.first(where: { $0.id == id }) {
                    rewrite(with: writer)
                }
            } label: { open in
                PaperTrigger(open: open) {
                    HStack(spacing: Look.Space.x6) {
                        Text(meeting.notes == nil ? "Write with…" : "Write again with…").underline()
                        Image(systemName: "chevron.down").font(Look.caption)
                    }.foregroundStyle(Look.windowLink)
                }
            }
            .accessibilityLabel(Self.pickerTitle)
        }
    }

    private func rewrite(with writer: NotesWriter) {
        guard let task = notes.rewrite(meeting.id, with: writer) else { return }
        Task {
            await task.value
            guard !task.isCancelled, notes.rewriteProblem[meeting.id] == nil else { return }
            AccessibilityNotification.Announcement("Notes updated").post()
        }
    }

    /// A plan's models are only known once its list loads. Nothing about the meeting goes with that.
    private func loadPlans() async {
        guard !AppDefaults.snapshotting else { return }
        for id in model.accounts.chatGPTIDs
        where settings.profile(.chatGPT(id))?.status == .ready && settings.catalogs[.chatGPT(id)] == nil {
            try? await settings.load(.chatGPT(id))
        }
    }
}
