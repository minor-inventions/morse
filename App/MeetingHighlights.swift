import MorseMeetings
import SwiftUI

struct AllMeetingHighlights: View {
    let notes: Meetings
    @Binding var query: String

    private struct Matches: Identifiable {
        let meeting: Meeting
        let marks: [MeetingHighlight]
        var id: Meeting.ID { meeting.id }
    }

    private var results: [Matches] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.all.compactMap { meeting in
            guard !meeting.highlights.isEmpty else { return nil }
            let matchesTitle = term.isEmpty || meeting.title.localizedStandardContains(term)
            let marks = meeting.highlights.filter { mark in
                matchesTitle || meeting.excerpt(mark)?.text.localizedStandardContains(term) == true
            }
            return marks.isEmpty ? nil : Matches(meeting: meeting, marks: marks)
        }
    }

    var body: some View {
        let matches = results
        TextField("Search meeting titles and highlighted words", text: $query).textFieldStyle(.roundedBorder)
        if matches.isEmpty {
            Text(query.isEmpty ? "No highlights yet." : "No matching highlights.").foregroundStyle(Look.quiet)
        }
        LazyVStack(alignment: .leading, spacing: Look.Space.x20) {
            ForEach(matches) { group in
                let meeting = group.meeting
                VStack(alignment: .leading, spacing: Look.Space.x12) {
                    VStack(alignment: .leading, spacing: Look.Space.x2) {
                        Text(meeting.title).font(Look.section).accessibilityAddTraits(.isHeader)
                        Text(meeting.started.formatted(date: .abbreviated, time: .shortened))
                            .font(Look.callout).foregroundStyle(Look.quiet)
                    }
                    ForEach(group.marks) { mark in
                        Button {
                            notes.show(meeting.id, line: mark.line)
                        } label: {
                            HighlightExcerpt(meeting: meeting, mark: mark)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Open meeting")
                    }
                }
            }
        }
    }
}

private extension Meeting {
    func excerpt(_ mark: MeetingHighlight) -> Said? {
        guard let line = mark.line, transcript.indices.contains(line) else { return nil }
        return transcript[line]
    }
}

struct MeetingHighlights: View {
    let meeting: Meeting
    let notes: Meetings

    var body: some View {
        if !meeting.highlights.isEmpty {
            Hairline()
            Text("Your highlights").font(Look.section).accessibilityAddTraits(.isHeader)
            ForEach(meeting.highlights) { mark in
                VStack(alignment: .leading, spacing: Look.Space.x6) {
                    if meeting.excerpt(mark) != nil {
                        Button {
                            notes.show(meeting.id, line: mark.line)
                        } label: {
                            HighlightExcerpt(meeting: meeting, mark: mark)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Go to transcript")
                    } else {
                        HighlightExcerpt(meeting: meeting, mark: mark)
                    }
                    HighlightActions(notes: notes, meeting: meeting, mark: mark)
                }
            }
        }
    }
}

private struct HighlightExcerpt: View {
    let meeting: Meeting
    let mark: MeetingHighlight

    var body: some View {
        let line = meeting.excerpt(mark)
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack(spacing: Look.Space.x6) {
                if let line { Text(line.speaker).font(Look.bodyStrong) }
                Text(Meeting.clock(line?.start ?? mark.time)).font(Look.callout, tabular: true)
                    .foregroundStyle(Look.quiet)
                if line != nil { Image(systemName: "arrow.up.right").font(Look.callout).accessibilityHidden(true) }
            }
            if let line {
                TranscriptText(text: line.text, emphasis: mark.emphasis)
                    .font(Look.reading).lineSpacing(Look.readingLeading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(meeting.stage == .done ? "No nearby speech." : "Waiting for transcript.")
                    .font(Look.callout).foregroundStyle(Look.quiet)
            }
        }
    }
}

private struct TranscriptText: View {
    let text: String
    let emphasis: Double?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let emphasis {
            Text(marked(emphasis))
        } else {
            Text(text)
        }
    }

    private func marked(_ emphasis: Double) -> AttributedString {
        var value = AttributedString(text)
        value.backgroundColor = Look.setupGold.opacity((scheme == .dark ? 0.28 : 0.65) * (0.4 + 0.6 * emphasis))
        return value
    }
}

private struct HighlightActions: View {
    let notes: Meetings
    let meeting: Meeting
    let mark: MeetingHighlight
    var showTime = false

    var body: some View {
        if !mark.note.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
                Label("Only you", systemImage: "lock").font(Look.callout).foregroundStyle(Look.quiet)
                    .fixedSize()
                Text(verbatim: mark.note).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        let spoken = meeting.voiceNotes(for: mark.id)
        if !spoken.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x6) {
                Label("Voice note", systemImage: "lock").font(Look.callout).foregroundStyle(Look.quiet)
                    .fixedSize()
                Text(verbatim: spoken.map(\.text).joined(separator: "\n")).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: Look.Space.x8) {
            if showTime {
                Text(Meeting.clock(mark.time)).font(Look.callout, tabular: true).foregroundStyle(Look.quiet)
            }
            HighlightNoteButton(notes: notes, meeting: meeting, mark: mark)
            RemoveHighlight(notes: notes, meeting: meeting, mark: mark)
        }
        .disabled(notes.isPending(meeting.id) || notes.rewriting[meeting.id] != nil)
    }
}

private struct HighlightNoteButton: View {
    let notes: Meetings
    let meeting: Meeting
    let mark: MeetingHighlight
    @State private var editing = false
    @State private var draft = ""
    @State private var line: Int?
    @State private var failed = false
    @State private var clearing = false

    @ViewBuilder private var passage: some View {
        HStack(spacing: Look.Space.x8) {
            Text("Highlighted speech").font(Look.section)
            Spacer()
            if let line, meeting.transcript.indices.contains(line) {
                Button("Previous") { self.line = line - 1 }.morseButton().disabled(line == 0)
                Button("Next") { self.line = line + 1 }.morseButton()
                    .disabled(line + 1 >= meeting.transcript.count)
            } else {
                Button("Choose closest line") {
                    line = meeting.transcript.indices.min {
                        abs(meeting.transcript[$0].start - mark.time) < abs(meeting.transcript[$1].start - mark.time)
                    }
                }.morseButton()
            }
        }
        if let line, meeting.transcript.indices.contains(line) {
            let said = meeting.transcript[line]
            Text("\(said.speaker) · \(Meeting.clock(said.start))").font(Look.callout).foregroundStyle(Look.quiet)
            ScrollView {
                Text(verbatim: said.text).font(Look.reading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 90)
        }
    }

    private func save(_ text: String) {
        failed = !notes.editHighlight(meeting.id, highlight: mark.id, note: text, line: line)
        if !failed { editing = false }
    }

    var body: some View {
        Button(mark.note.isEmpty ? "Add note" : "Edit note") {
            draft = mark.note
            line = mark.line
            failed = false
            editing = true
        }
        .morseButton()
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: Look.Space.x12) {
                if !meeting.transcript.isEmpty {
                    passage
                    Hairline()
                }
                Text("Private note").font(Look.section)
                TextField("Add a note", text: $draft, axis: .vertical)
                    .lineLimit(2...8).font(Look.reading).textFieldStyle(.roundedBorder)
                if failed { Text("Couldn’t save your note. Try again.").foregroundStyle(Look.danger) }
                HStack(spacing: Look.Space.x8) {
                    if !mark.note.isEmpty {
                        Button("Delete note…") { clearing = true }
                            .morseButton()
                            .confirmationDialog(
                                "Delete this private note?", isPresented: $clearing, titleVisibility: .visible
                            ) {
                                Button("Delete note", role: .destructive) { save("") }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("The highlight stays in the meeting.")
                            }
                    }
                    Spacer(minLength: 0)
                    Button("Cancel") { editing = false }.morseButton().keyboardShortcut(.cancelAction)
                    Button("Save") { save(draft) }
                        .morseButton(primary: true).keyboardShortcut(.defaultAction)
                        .disabled(
                            (draft == mark.note && line == mark.line)
                                || (!mark.note.isEmpty && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        )
                }
            }
            .font(Look.body)
            .foregroundStyle(Look.ink)
            .padding(Look.Space.x20)
            .frame(width: Look.formWidth - Look.pageInset * 2)
        }
    }
}

private struct RemoveHighlight: View {
    let notes: Meetings
    let meeting: Meeting
    let mark: MeetingHighlight
    @State private var confirming = false

    var body: some View {
        Button("Remove highlight") {
            if mark.note.isEmpty {
                notes.removeHighlight(meeting.id, highlight: mark.id)
            } else {
                confirming = true
            }
        }
        .morseButton()
        .confirmationDialog("Remove highlight and private note?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Remove both", role: .destructive) {
                notes.removeHighlight(meeting.id, highlight: mark.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The transcript stays unchanged.")
        }
    }
}

struct MeetingTranscriptRow: View {
    let notes: Meetings
    let meeting: Meeting
    let index: Int
    let marks: [MeetingHighlight]

    var body: some View {
        let line = meeting.transcript[index]
        let found = index == notes.line
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack(spacing: Look.Space.x6) {
                Text(line.speaker).font(Look.bodyStrong)
                Text(Meeting.clock(line.start)).font(Look.callout, tabular: true)
                    .foregroundStyle(Look.quiet)
                Spacer(minLength: 0)
                if marks.isEmpty {
                    Button {
                        notes.addHighlight(meeting.id, line: index)
                    } label: {
                        Label("Highlight", systemImage: "highlighter")
                            .frame(minHeight: Look.hitTarget)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Look.quiet)
                    .disabled(notes.isPending(meeting.id) || notes.rewriting[meeting.id] != nil)
                }
            }
            TranscriptText(text: line.text, emphasis: marks.map(\.emphasis).max())
                .font(Look.reading).lineSpacing(Look.readingLeading).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(marks) { mark in
                HighlightActions(notes: notes, meeting: meeting, mark: mark, showTime: marks.count > 1)
            }
        }
        .background {
            if found {
                RoundedRectangle(cornerRadius: Look.Radius.sm).fill(Look.selected)
                    .padding(-Look.Space.x6)
            }
        }
        .accessibilityAddTraits(found ? .isSelected : [])
    }
}
