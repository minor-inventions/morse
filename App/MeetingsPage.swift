import MorseMeetings
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

/// Meeting notes: turning them on, taking them, and reading them back.
struct MeetingsPage: View {
    let model: AppModel
    let notes: Meetings
    @State var highlightsOnly = false
    @State private var query = ""
    @State private var deleting: Meeting?

    var body: some View {
        @Bindable var notes = notes
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            let meeting = notes.all.first { $0.id == notes.shown }
            VStack(alignment: .leading, spacing: 0) {
                PageBar(title: MainView.Page.meetings.title, compact: inset == Look.formMargin) {
                    Spacer(minLength: Look.Space.x12)
                    recordButton
                }
                .padding(.horizontal, inset)
                if meeting == nil {
                    Picker("Show", selection: $highlightsOnly) {
                        Text("All meetings").tag(false)
                        Text("All highlights").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                    .padding(.horizontal, inset)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Look.Space.x16) {
                        if let problem = notes.problem { self.problem(problem) }
                        if let meeting {
                            MeetingDetail(
                                model: model, meeting: meeting, notes: notes,
                                backTitle: highlightsOnly ? "All highlights" : "All meetings",
                                back: { notes.shown = nil }, delete: { deleting = meeting })
                        } else if highlightsOnly {
                            AllMeetingHighlights(notes: notes, query: $query)
                        } else {
                            SummaryRow(model: model) {
                                MainWindow.settings.show(.summaries, returningTo: .meetings)
                                AppDefaults.shared.set(MainView.Page.settings.rawValue, forKey: MainWindow.pageKey)
                            }
                            SwitchRow("Offer to take notes when a call starts", isOn: $notes.watching)
                            Text(
                                "Notices calls in Zoom, Google Meet and Microsoft Teams. For any other app, choose Take notes now. While it takes notes, Morse records your microphone and what your Mac plays. It writes the transcript on this Mac, then deletes the audio."
                            )
                            .font(Look.callout).foregroundStyle(Look.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                            if notes.watching {
                                SwitchRow("Start without asking", isOn: $notes.automatic)
                                Text(
                                    "Starts once you’ve joined. If Morse can’t tell, it asks. Let people know you’re taking notes."
                                )
                                .font(Look.callout).foregroundStyle(Look.quiet)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            SwitchRow("Add a note whenever I’m muted", isOn: $notes.notesWhenMuted)
                            Text(
                                (notes.notesWhenMuted
                                    ? "Morse keeps everything you say while muted under Your notes, even to someone in the room."
                                    : "Morse leaves out what you say while muted, unless you choose Voice note.")
                                    + " When he isn’t busy with something else, his red dot shows a crossed-out microphone while you’re muted, or a pencil during a note. If it doesn’t, Morse can’t tell you’re muted, and your words go in the transcript."
                            )
                            .font(Look.callout).foregroundStyle(Look.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                            if !(model.speechModels.active ?? model.speechModels.chosen).handlesMeetings,
                                !model.ready(.speech(.ultra))
                            {
                                betterModel
                            }
                            Hairline()
                            list
                        }
                    }
                    .frame(maxWidth: Look.pageWidth, alignment: .leading)
                    .padding(.vertical, Look.Space.x16)
                    .padding(.horizontal, inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(highlightsOnly)
                .id(meeting?.id)
                .modifier(GoesToLine(meeting: meeting, line: notes.line, visit: notes.visit))
            }
        }
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .toolbar { ToolbarSteady() }
        .confirmationDialog(
            "Delete these notes?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { meeting in
            Button("Delete notes", role: .destructive) {
                notes.shown = nil
                notes.delete(meeting.id)
            }
        } message: {
            Text("The notes and transcript of “\($0.title)” are deleted from this Mac.")
        }
    }

    @ViewBuilder private var recordButton: some View {
        if notes.recording != nil {
            Button("Stop") { notes.stop() }.morseButton(primary: true)
        } else {
            Button("Take notes now") { Task { await notes.record() } }.morseButton().disabled(notes.starting)
        }
    }

    /// Parakeet Ultra, for someone whose dictation model isn't good at meetings.
    private var betterModel: some View {
        let ultra = LocalAsset.speech(.ultra)
        return HStack(spacing: Look.Space.x12) {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text("Better meeting transcripts").font(Look.rowTitle)
                Text(
                    model.library.failure == ultra
                        ? model.detail(for: ultra)
                        : "Parakeet Ultra catches more when people talk over each other, in 25 languages. \(ultra.size). Dictation keeps its own model."
                )
                .font(Look.callout).foregroundStyle(Look.quiet)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            DownloadControl(model: model, asset: ultra)
        }
    }

    private func problem(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
            Text(text).foregroundStyle(Look.danger).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Dismiss") { notes.dismissProblem() }.morseButton()
        }
    }

    @ViewBuilder private var list: some View {
        if notes.all.isEmpty {
            Text("No meetings yet.").foregroundStyle(Look.quiet)
        }
        ForEach(notes.all) { meeting in
            Button {
                notes.shown = meeting.id
            } label: {
                VStack(alignment: .leading, spacing: Look.Space.x4) {
                    Text(meeting.title).font(Look.rowTitle).lineLimit(1)
                    Text(MeetingDetail.summary(meeting, in: notes))
                        .font(Look.callout).foregroundStyle(Look.quiet).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Look.Space.x6)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu { Button("Delete…", role: .destructive) { deleting = meeting } }
        }
    }
}

/// One meeting: its notes, then who said what.
private struct MeetingDetail: View {
    let model: AppModel
    let meeting: Meeting
    let notes: Meetings
    let backTitle: String
    let back: () -> Void
    let delete: () -> Void
    @State private var visit = SummaryVisit()

    static func summary(_ meeting: Meeting, in notes: Meetings) -> String {
        var parts = [meeting.started.formatted(date: .abbreviated, time: .shortened)]
        parts.append("\(max(1, Int((meeting.seconds / 60).rounded()))) min")
        if notes.writing == meeting.id {
            parts.append("Writing it up…")
        } else if notes.isPending(meeting.id) {
            parts.append("Waiting to be written up")
        } else if meeting.stage == .recorded {
            parts.append("Not written up yet")
        } else if !meeting.people.isEmpty {
            parts.append(meeting.people.map(\.name).joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            Button(backTitle, action: back).morseButton()
            Spacer(minLength: 0)
            if meeting.stage == .done {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(meeting.markdown, forType: .string)
                }.morseButton()
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([notes.library.notes(meeting.id)])
                }.morseButton()
            }
            Button("Delete…", action: delete).morseButton()
        }
        Text(meeting.title).font(Look.pageTitle).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        Text(Self.summary(meeting, in: notes)).font(Look.callout).foregroundStyle(Look.quiet)
            .fixedSize(horizontal: false, vertical: true)
        if meeting.stage == .done, !meeting.transcript.isEmpty, !notes.isPending(meeting.id) {
            MeetingWriterRow(model: model, meeting: meeting, notes: notes, visit: visit)
        }
        if meeting.missedCall {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                Text("Morse only heard your side. Turn on System Audio Recording for Morse, then try your next call.")
                    .foregroundStyle(Look.warning).fixedSize(horizontal: false, vertical: true)
                Button("Open Settings") { NSWorkspace.shared.open(PrivacyPage.screenRecording) }.morseButton()
            }
        }
        if meeting.cutShort == true {
            Text("The recording was cut short, so the end of the call is missing.")
                .foregroundStyle(Look.warning).fixedSize(horizontal: false, vertical: true)
        }
        if !notes.isPending(meeting.id), notes.rewriting[meeting.id] == nil,
            meeting.stage == .recorded || meeting.notes == nil
        {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                Text(
                    meeting.stage == .recorded
                        ? "The recording is saved but not transcribed yet."
                        : meeting.transcript.isEmpty
                            ? "No speech was transcribed, so there’s no summary."
                            : notes.canWriteNotes(meeting)
                                ? "Morse couldn’t write a summary."
                                : model.providers.rewriteWriters.isEmpty
                                    ? "No summary. It needs Apple Intelligence, Gemma from Settings → Local models, or a provider you choose."
                                    : "No summary. Choose a model for it in “Write with…”."
                )
                .foregroundStyle(Look.quiet).fixedSize(horizontal: false, vertical: true)
                if notes.canRetry(meeting) {
                    Button("Try again") { notes.retry(meeting.id) }.morseButton()
                }
            }
        }
        if let text = meeting.notes { NotesText(text: text) }
        MeetingHighlights(meeting: meeting, notes: notes)
        if let asides = meeting.asides, !asides.isEmpty {
            Hairline()
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                Text("Your notes").font(Look.section).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Copy your notes") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(asides.map(\.text).joined(separator: "\n"), forType: .string)
                }.morseButton()
            }
            Text("Notes you added while muted. They aren’t in the summary, the transcript or the file.")
                .font(Look.callout).foregroundStyle(Look.quiet).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(asides.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
                    Text(Meeting.clock(line.start)).font(Look.callout, tabular: true).foregroundStyle(Look.quiet)
                    Text(line.text).font(Look.reading).lineSpacing(Look.readingLeading).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if !meeting.transcript.isEmpty {
            Hairline()
            Text("Transcript").font(Look.section).accessibilityAddTraits(.isHeader)
            let marks = Dictionary(grouping: meeting.highlights, by: \.line)
            LazyVStack(alignment: .leading, spacing: Look.Space.x12) {
                ForEach(meeting.transcript.indices.map { TranscriptLine(index: $0) }) { place in
                    MeetingTranscriptRow(
                        notes: notes, meeting: meeting, index: place.index, marks: marks[place.index] ?? [])
                }
            }
        }
    }
}

/// A line of the transcript, to scroll to. The page numbers other lines too.
private struct TranscriptLine: Identifiable {
    let index: Int
    var id: String { "line \(index)" }
}

/// Scrolls to the line a search found.
private struct GoesToLine: ViewModifier {
    let meeting: Meeting?
    let line: Int?
    let visit: Int

    private struct Place: Equatable {
        let meeting: Meeting.ID?
        let line: Int?
        let visit: Int
    }

    func body(content: Content) -> some View {
        ScrollViewReader { scroll in
            content.task(id: Place(meeting: meeting?.id, line: line, visit: visit)) {
                guard let meeting, let line, meeting.transcript.indices.contains(line) else { return }
                // Lines are laid out as they come into view, so the first try can land short of it.
                for _ in 0..<3 {
                    scroll.scrollTo(TranscriptLine(index: line).id, anchor: .center)
                    do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                }
            }
        }
    }
}

/// The notes' Markdown: headings, bullets and plain lines are all it has.
private struct NotesText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x6) {
            ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                let line = line.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("#") {
                    Text(line.drop { $0 == "#" || $0 == " " }).font(Look.section).padding(.top, Look.Space.x8)
                        .accessibilityAddTraits(.isHeader)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
                        Text("•").accessibilityHidden(true)
                        styled(String(line.dropFirst(2)))
                    }
                } else {
                    styled(line)
                }
            }
        }
        .font(Look.reading)
        .textSelection(.enabled)
    }

    private func styled(_ line: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: line, options: options)) ?? AttributedString(line))
            .lineSpacing(Look.readingLeading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
